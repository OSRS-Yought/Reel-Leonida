// fish-carry.asi: the VISE plugin wrapper around carry.hpp.
//
// Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
// RESEARCH BUILD. See README.md.
//
// Everything here is glue: check the host and the game build, pass the Luau events and
// ticks to the Carry and the Pose, and hold the hook function. It opens no files, starts no
// threads and makes no network calls. It calls two of the game's own read-only lookups, and
// only when a script sends "resolve" (see on_resolve). Two things change the game:
// the hook VISE installs when a script first sends "set" (VISE takes it out when the plugin
// stops), and, only when a script sends "pose", 24 bytes per slot of the loaded carry data
// (pose.hpp; put back on "pose_reset" and when the plugin stops).
#include "carry.hpp"
#include "pose.hpp"

#include <vise.h>

#include <cstddef>
#include <cstdio>
#include <cstring>
#include <string>

#ifdef _WIN32
#  ifndef WIN32_LEAN_AND_MEAN
#    define WIN32_LEAN_AND_MEAN
#  endif
#  ifndef NOMINMAX
#    define NOMINMAX
#  endif
#  include <windows.h>
#endif

namespace {

// The newest host function this plugin calls is register_hook, added in ABI 1.6.
constexpr uint16_t kRequiredAbiMinor = 6;

vise_str_view_t view(std::string_view s) noexcept { return {s.data(), s.size()}; }

// The game's function, as the game declares it (Windows x64 has one calling convention).
using LookupFn = bool(void* manager, uint32_t* out_config, uint64_t model, uint32_t kind, bool alt);
LookupFn* g_original = nullptr;
bool on_lookup(void* manager, uint32_t* out_config, uint64_t model, uint32_t kind, bool alt);

// Reads the game's memory without ever faulting: a bad address is a false, not a crash.
bool read_game(uint64_t address, void* out, std::size_t size) noexcept
{
#ifdef _WIN32
    SIZE_T got = 0;
    return address != 0 &&
           ::ReadProcessMemory(::GetCurrentProcess(), reinterpret_cast<LPCVOID>(address), out, size,
                               &got) != 0 &&
           got == size;
#else
    (void)address; (void)out; (void)size;
    return false;
#endif
}

// As read_game, for the few bytes pose.hpp changes.
bool write_game(uint64_t address, const void* data, std::size_t size) noexcept
{
#ifdef _WIN32
    SIZE_T done = 0;
    return address != 0 &&
           ::WriteProcessMemory(::GetCurrentProcess(), reinterpret_cast<LPVOID>(address), data, size,
                                &done) != 0 &&
           done == size;
#else
    (void)address; (void)data; (void)size;
    return false;
#endif
}

class HostGame final : public fishcarry::Game, public fishcarry::Memory {
public:
    void bind(const vise_host_api_v1* host) noexcept { host_ = host; }

    bool build_ok() override
    {
        vise_target_image_info_v1 info{};
        info.size = sizeof info;
        if (!host_ || host_->target_image(host_->ctx, &info) != VISE_OK)
            return false;
        base_ = info.base_address;
        return info.image_size == fishcarry::kImageSize &&
               info.coff_timestamp == fishcarry::kCoffTimestamp;
    }

    fishcarry::HookResult install_hook() override
    {
        if (!host_)
            return fishcarry::HookResult::Refused;
        int32_t hooks = 0;
        if (host_->query_capability(host_->ctx, view("hooks"), &hooks) != VISE_OK || hooks == 0) {
            log(true, "fish-carry: this VISE has no hook support here");
            return fishcarry::HookResult::Refused;
        }
        vise_hook_desc_v1 desc{};
        desc.size = sizeof desc;
        desc.target_rva = fishcarry::kLookupRva;
        desc.detour = reinterpret_cast<void*>(&on_lookup);
        desc.original = reinterpret_cast<void**>(&g_original);
        desc.expected = fishcarry::kLookupStart;
        desc.expected_len = sizeof fishcarry::kLookupStart;
        const vise_status_t status = host_->register_hook(host_->ctx, &desc, &hook_);
        if (status == VISE_OK)
            return fishcarry::HookResult::Ok;
        log(true, std::string("fish-carry: hook not placed: ") + vise_status_name(status));
        return status == VISE_ERR_UNAVAILABLE ? fishcarry::HookResult::Later
                                               : fishcarry::HookResult::Refused;
    }

    int config_known(uint32_t config) override
    {
        uint64_t manager = 0, rows = 0;
        uint16_t count = 0;
        if (base_ == 0 || !read_game(base_ + fishcarry::kManagerRva, &manager, sizeof manager) ||
            !read_game(manager + fishcarry::kConfigMapPtr, &rows, sizeof rows) ||
            !read_game(manager + fishcarry::kConfigMapCount, &count, sizeof count) || count == 0 ||
            count > 4096)
            return -1;
        for (uint16_t i = 0; i < count; ++i) {
            uint32_t hash = 0;
            if (!read_game(rows + 16ull * i, &hash, sizeof hash))
                return -1;
            if (hash == config)
                return 1;
        }
        return 0;
    }

    // fishcarry::Memory. The manager's address, or 0 on another game build or before the
    // game has made it.
    uint64_t manager() override
    {
        uint64_t address = 0;
        if (!build_ok() || base_ == 0 ||
            !read_game(base_ + fishcarry::kManagerRva, &address, sizeof address))
            return 0;
        return address;
    }
    bool read(uint64_t address, void* out, std::size_t size) override
    {
        return read_game(address, out, size);
    }
    bool write(uint64_t address, const void* data, std::size_t size) override
    {
        return write_game(address, data, size);
    }

    void emit(std::string_view name, std::string_view json) override
    {
        // Deferred: delivered on the next script tick, never from inside our own callback.
        if (host_)
            host_->emit_event(host_->ctx, view(name), view(json), VISE_EVENT_EMIT_DEFERRED);
    }

    void log(bool warning, std::string_view message) override
    {
        if (host_)
            host_->log(host_->ctx, warning ? VISE_LOG_WARN : VISE_LOG_INFO, view(message));
    }

    // The image base, or 0 when this is not the game build the addresses were read from.
    uint64_t base() { return build_ok() ? base_ : 0; }

private:
    const vise_host_api_v1* host_ = nullptr;
    uint64_t base_ = 0;
    vise_handle_t hook_{};
};

// Never destroyed on purpose: a game thread may still be inside on_lookup when the plugin
// stops, and VISE keeps a module that has hooked loaded for the life of the process.
HostGame g_game;
fishcarry::Carry g_carry{g_game};
fishcarry::Pose g_pose;
vise_handle_t g_tick{}, g_set{}, g_clear{}, g_query{}, g_pose_set{}, g_pose_reset{}, g_kinds{};
vise_handle_t g_resolve{}, g_ped_row{};

// Runs on whichever game thread asks, outside VISE's fault guard: keep it this small.
bool on_lookup(void* manager, uint32_t* out_config, uint64_t model, uint32_t kind, bool alt)
{
    if (out_config && g_carry.lookup(model, kind, out_config))
        return true;
    const bool found = g_original(manager, out_config, model, kind, alt);
    g_carry.note(model, kind, alt, found, out_config ? *out_config : 0);
    return found;
}

void VISE_CALL on_tick(void*, double dt_seconds) { g_carry.tick(dt_seconds); }

// Payload: text holding two numbers, the model key then the carry config, each as 0x….
void VISE_CALL on_set(void*, vise_str_view_t, vise_str_view_t payload)
{
    uint64_t v[2]{};
    if (!payload.data || payload.len > 256 ||
        fishcarry::parse_hex({payload.data, payload.len}, v, 2) != 2 || v[1] > 0xFFFFFFFFull) {
        g_game.log(true, "fish-carry: set needs \"0x<model> 0x<config>\"");
        return;
    }
    char line[96];
    const bool ok = g_carry.set(v[0], static_cast<uint32_t>(v[1]));
    std::snprintf(line, sizeof line, "fish-carry: set 0x%016llX -> 0x%08X %s",
                  static_cast<unsigned long long>(v[0]), static_cast<unsigned>(v[1]),
                  ok ? "ok" : "refused");
    g_game.log(!ok, line);
}

// Payload: one model key as 0x… to forget that row; anything else forgets every row.
void VISE_CALL on_clear(void*, vise_str_view_t, vise_str_view_t payload)
{
    uint64_t model = 0;
    if (payload.data && payload.len <= 256 &&
        fishcarry::parse_hex({payload.data, payload.len}, &model, 1) == 1)
        g_carry.clear(model);
    else
        g_carry.clear_all();
}

// Payload containing "all" = answer every kind of lookup; anything else = animals only.
void VISE_CALL on_kinds(void*, vise_str_view_t, vise_str_view_t payload)
{
    const std::string_view text = payload.data ? std::string_view{payload.data, payload.len} : "";
    g_carry.set_all_kinds(text.find("all") != std::string_view::npos);
}

void VISE_CALL on_query(void*, vise_str_view_t, vise_str_view_t) { g_carry.publish_status(); }

void publish_pose(const char* reason)
{
    char json[160];
    std::snprintf(json, sizeof json, "{\"plugin\":\"fish-carry\",\"ok\":%s,\"reason\":\"%s\",\"changed\":%u}",
                  reason[0] == '\0' ? "true" : "false", reason,
                  static_cast<unsigned>(g_pose.changed()));
    g_game.emit(fishcarry::kEventPoseStatus, json);
}

// Payload: "0x<action set> <slot> <x> <y> <z> <rx> <ry> <rz>" (metres, then degrees).
void VISE_CALL on_pose(void*, vise_str_view_t, vise_str_view_t payload)
{
    fishcarry::PoseRequest want;
    if (!payload.data || !fishcarry::parse_pose({payload.data, payload.len}, &want)) {
        g_game.log(true, "fish-carry: pose needs \"0x<action set> <slot 0-5> x y z rx ry rz\"");
        publish_pose("bad_request");
        return;
    }
    const char* reason = g_pose.set(g_game, want);
    char line[192];
    std::snprintf(line, sizeof line, "fish-carry: pose 0x%08X slot %u = %.3f %.3f %.3f / %.1f %.1f %.1f %s%s",
                  static_cast<unsigned>(want.action), want.slot, static_cast<double>(want.v[0]),
                  static_cast<double>(want.v[1]), static_cast<double>(want.v[2]),
                  static_cast<double>(want.v[3]), static_cast<double>(want.v[4]),
                  static_cast<double>(want.v[5]), reason[0] == '\0' ? "ok" : "refused: ", reason);
    g_game.log(reason[0] != '\0', line);
    publish_pose(reason);
}

void VISE_CALL on_pose_reset(void*, vise_str_view_t, vise_str_view_t)
{
    const std::size_t had = g_pose.changed();
    const std::size_t failed = g_pose.reset(g_game);
    char line[96];
    std::snprintf(line, sizeof line, "fish-carry: pose reset, %u slot(s) put back, %u failed",
                  static_cast<unsigned>(had - failed), static_cast<unsigned>(failed));
    g_game.log(failed != 0, line);
    publish_pose(failed == 0 ? "" : "reset_failed");
}

// The game function at `rva`, or null unless its first 16 bytes are the ones we read.
void* game_function(uint64_t base, uint64_t rva, const uint8_t (&start)[16]) noexcept
{
    uint8_t now[16]{};
    if (base == 0 || !read_game(base + rva, now, sizeof now) ||
        std::memcmp(now, start, sizeof now) != 0)
        return nullptr;
    return reinterpret_cast<void*>(base + rva);
}

// Payload: "0x<low half> 0x<high half>" of a 16-byte script handle. Answers with the
// address of that character and of its skeleton state, so a script can hand VISE's pose
// service the character directly (VISE 0.9.0 looks handles up with the high half zeroed,
// which finds nobody in this build). Both game functions only read. Runs on the script tick.
void VISE_CALL on_resolve(void*, vise_str_view_t, vise_str_view_t payload)
{
    uint64_t handle[2]{};
    const char* reason = "";
    uint64_t ped = 0, skeleton = 0;
    if (!payload.data || payload.len > 256 ||
        fishcarry::parse_hex({payload.data, payload.len}, handle, 2) != 2) {
        reason = "bad_request";
    } else {
        const uint64_t base = g_game.base();
        using FromHandle = void* (*)(const uint64_t*);
        using SkeletonOf = void* (*)(void*);
        const auto from_handle = reinterpret_cast<FromHandle>(
            game_function(base, fishcarry::kPedFromHandleRva, fishcarry::kPedFromHandleStart));
        const auto skeleton_of = reinterpret_cast<SkeletonOf>(
            game_function(base, fishcarry::kPedSkeletonOfRva, fishcarry::kPedSkeletonOfStart));
        uint8_t probe[0x100];
        if (!from_handle || !skeleton_of) {
            reason = "wrong_build";
        } else {
            ped = reinterpret_cast<uint64_t>(from_handle(handle));
            if (ped == 0 || !read_game(ped, probe, sizeof probe)) {
                ped = 0;
                reason = "not_found";
            } else {
                skeleton = reinterpret_cast<uint64_t>(skeleton_of(reinterpret_cast<void*>(ped)));
                if (skeleton == 0 || !read_game(skeleton, probe, sizeof probe)) {
                    skeleton = 0;
                    reason = "no_skeleton";
                }
            }
        }
    }
    char json[256];
    std::snprintf(json, sizeof json,
                  "{\"plugin\":\"fish-carry\",\"ok\":%s,\"reason\":\"%s\",\"lo\":\"0x%016llx\","
                  "\"hi\":\"0x%016llx\",\"ped\":\"0x%016llx\",\"skeleton\":\"0x%016llx\"}",
                  reason[0] == '\0' ? "true" : "false", reason,
                  static_cast<unsigned long long>(handle[0]),
                  static_cast<unsigned long long>(handle[1]), static_cast<unsigned long long>(ped),
                  static_cast<unsigned long long>(skeleton));
    g_game.log(reason[0] != '\0', std::string("fish-carry: resolve ") + json);
    g_game.emit(fishcarry::kEventResolved, json);
}

// RESEARCH (ped_row). The game's ped table (metapeds) has, per model, a 384-byte entry with
// the model key at +0 and again at +16, and at +200 a value that is the same on every
// huntable animal and zero on every fish. An animal with it gets a row in a trunk's storage
// list; a fish does not. Payload: "0x<an animal's model> 0x<fish model> ...". Looks through
// the game's writable memory for entries of that shape, and gives each named fish the
// animal's value. What it changed is put back when the plugin stops. Runs on the script tick
// and takes a few seconds, once.
constexpr std::size_t kRowKeyAgain = 16, kRowValue = 200;
struct RowWrite { uint64_t address; };
RowWrite g_row_writes[512];
std::size_t g_row_written = 0;

void VISE_CALL on_ped_row(void*, vise_str_view_t, vise_str_view_t payload)
{
#ifdef _WIN32
    static uint64_t keys[80];
    std::size_t count = 0;
    if (payload.data && payload.len <= 4096)
        count = fishcarry::parse_hex({payload.data, payload.len}, keys, 80);
    if (count < 2) {
        g_game.log(true, "fish-carry: ped_row needs \"0x<animal model> 0x<fish model> ...\"");
        return;
    }
    static uint8_t filter[65536];
    std::memset(filter, 0, sizeof filter);
    for (std::size_t i = 0; i < count; ++i)
        filter[keys[i] & 0xFFFF] = 1;
    static uint64_t hits[2048];
    static uint8_t hit_key[2048];
    std::size_t found = 0, raw = 0;
    unsigned long long scanned = 0;
    static uint8_t chunk[1 << 20];
    MEMORY_BASIC_INFORMATION mbi{};
    uint64_t at = 0x10000;
    const uint64_t self_lo = reinterpret_cast<uint64_t>(&chunk[0]);
    while (at < 0x00007FFFFFFF0000ull &&
           ::VirtualQuery(reinterpret_cast<LPCVOID>(at), &mbi, sizeof mbi) == sizeof mbi) {
        const uint64_t lo = reinterpret_cast<uint64_t>(mbi.BaseAddress);
        const uint64_t hi = lo + mbi.RegionSize;
        if (mbi.State == MEM_COMMIT && mbi.Protect == PAGE_READWRITE &&
            (mbi.Type == MEM_PRIVATE || mbi.Type == MEM_MAPPED) &&
            !(self_lo >= lo && self_lo < hi)) {
            for (uint64_t pos = lo; pos < hi; pos += sizeof chunk) {
                const std::size_t want = static_cast<std::size_t>(
                    hi - pos < sizeof chunk ? hi - pos : sizeof chunk);
                if (!read_game(pos, chunk, want))
                    continue;
                scanned += want;
                for (std::size_t o = 0; o + 8 <= want; o += 8) {
                    uint64_t v;
                    std::memcpy(&v, chunk + o, 8);
                    if (!filter[v & 0xFFFF])
                        continue;
                    for (std::size_t k = 0; k < count; ++k) {
                        if (keys[k] != v)
                            continue;
                        ++raw;
                        uint64_t again = 0;
                        if (read_game(pos + o + kRowKeyAgain, &again, 8) && again == v &&
                            found < 2048) {
                            hits[found] = pos + o;
                            hit_key[found] = static_cast<uint8_t>(k);
                            ++found;
                        }
                        break;
                    }
                }
            }
        }
        at = hi;
    }
    // The animal's value: every entry of the animal must agree on one that is not zero.
    uint32_t value = 0;
    std::size_t animal = 0;
    bool agree = true;
    for (std::size_t i = 0; i < found; ++i) {
        if (hit_key[i] != 0)
            continue;
        uint32_t v = 0;
        if (!read_game(hits[i] + kRowValue, &v, 4))
            continue;
        ++animal;
        if (value == 0) value = v;
        else if (v != value) agree = false;
    }
    char line[256];
    std::snprintf(line, sizeof line,
                  "fish-carry: ped_row looked through %llu MB: %u key sightings, %u entries, "
                  "%u of the animal, its value 0x%08X%s",
                  scanned >> 20, static_cast<unsigned>(raw), static_cast<unsigned>(found),
                  static_cast<unsigned>(animal), static_cast<unsigned>(value),
                  agree ? "" : " (entries disagree)");
    g_game.log(false, line);
    for (std::size_t i = 0; i < found && i < 6; ++i) {
        uint32_t v = 0;
        read_game(hits[i] + kRowValue, &v, 4);
        std::snprintf(line, sizeof line, "fish-carry: ped_row entry at 0x%llX key #%u value 0x%08X",
                      static_cast<unsigned long long>(hits[i]), static_cast<unsigned>(hit_key[i]),
                      static_cast<unsigned>(v));
        g_game.log(false, line);
    }
    if (animal == 0 || value == 0 || !agree) {
        g_game.log(true, "fish-carry: ped_row changed nothing (no clear animal entry)");
        return;
    }
    unsigned wrote = 0, already = 0, other = 0;
    for (std::size_t i = 0; i < found; ++i) {
        if (hit_key[i] == 0)
            continue;
        uint32_t v = 0;
        if (!read_game(hits[i] + kRowValue, &v, 4))
            continue;
        if (v == value) { ++already; continue; }
        if (v != 0) { ++other; continue; }
        if (g_row_written < 512 && write_game(hits[i] + kRowValue, &value, 4)) {
            g_row_writes[g_row_written++] = {hits[i] + kRowValue};
            ++wrote;
        }
    }
    std::snprintf(line, sizeof line,
                  "fish-carry: ped_row gave %u fish entries the value, %u had it, %u had another",
                  wrote, already, other);
    g_game.log(false, line);
#else
    (void)payload;
#endif
}

void ped_row_reset() noexcept
{
    const uint32_t zero = 0;
    for (std::size_t i = 0; i < g_row_written; ++i)
        write_game(g_row_writes[i].address, &zero, 4);
    g_row_written = 0;
}

bool host_usable(const vise_host_api_v1* host) noexcept
{
    const std::size_t needed =
        offsetof(vise_host_api_v1, register_hook) + sizeof(host->register_hook);
    return host && host->abi_major == VISE_ABI_MAJOR && host->abi_minor >= kRequiredAbiMinor &&
           host->size >= needed && host->log && host->register_tick && host->unregister_tick &&
           host->query_capability && host->target_image && host->subscribe_event &&
           host->unsubscribe_event && host->emit_event && host->register_hook;
}

void unsubscribe_all(const vise_host_api_v1* host) noexcept
{
    if (vise_handle_valid(g_ped_row)) host->unsubscribe_event(host->ctx, g_ped_row);
    if (vise_handle_valid(g_resolve)) host->unsubscribe_event(host->ctx, g_resolve);
    if (vise_handle_valid(g_kinds)) host->unsubscribe_event(host->ctx, g_kinds);
    if (vise_handle_valid(g_pose_reset)) host->unsubscribe_event(host->ctx, g_pose_reset);
    if (vise_handle_valid(g_pose_set)) host->unsubscribe_event(host->ctx, g_pose_set);
    if (vise_handle_valid(g_query)) host->unsubscribe_event(host->ctx, g_query);
    if (vise_handle_valid(g_clear)) host->unsubscribe_event(host->ctx, g_clear);
    if (vise_handle_valid(g_set)) host->unsubscribe_event(host->ctx, g_set);
    if (vise_handle_valid(g_tick)) host->unregister_tick(host->ctx, g_tick);
    g_tick = g_set = g_clear = g_query = g_pose_set = g_pose_reset = g_kinds = g_resolve = g_ped_row = {};
}

} // namespace

VISE_PLUGIN_ENTRY(const vise_host_api_v1* host, vise_plugin_info_v1* info)
{
    if (!host || !info)
        return VISE_ERR_INVALID_ARG;
    if (!host_usable(host))
        return VISE_ERR_ABI_MISMATCH;

    info->size = sizeof *info;
    info->abi_major = VISE_ABI_MAJOR;
    info->abi_minor = kRequiredAbiMinor;
    info->name = view("fish-carry");
    info->version = view(fishcarry::kVersion);
    info->author = view("Reel Leonida (OSRS-Yought, built with Claude)");

    g_game.bind(host);

    vise_status_t status = host->register_tick(host->ctx, &on_tick, nullptr, &g_tick);
    if (status == VISE_OK)
        status = host->subscribe_event(host->ctx, view(fishcarry::kEventSet), &on_set, nullptr, &g_set);
    if (status == VISE_OK)
        status = host->subscribe_event(host->ctx, view(fishcarry::kEventClear), &on_clear, nullptr,
                                       &g_clear);
    if (status == VISE_OK)
        status = host->subscribe_event(host->ctx, view(fishcarry::kEventQuery), &on_query, nullptr,
                                       &g_query);
    if (status == VISE_OK)
        status = host->subscribe_event(host->ctx, view(fishcarry::kEventPose), &on_pose, nullptr,
                                       &g_pose_set);
    if (status == VISE_OK)
        status = host->subscribe_event(host->ctx, view(fishcarry::kEventPoseReset), &on_pose_reset,
                                       nullptr, &g_pose_reset);
    if (status == VISE_OK)
        status = host->subscribe_event(host->ctx, view(fishcarry::kEventKinds), &on_kinds, nullptr,
                                       &g_kinds);
    if (status == VISE_OK)
        status = host->subscribe_event(host->ctx, view(fishcarry::kEventResolve), &on_resolve,
                                       nullptr, &g_resolve);
    if (status == VISE_OK)
        status = host->subscribe_event(host->ctx, view("reel_leonida.fish_carry.ped_row"),
                                       &on_ped_row, nullptr, &g_ped_row);
    if (status != VISE_OK) {
        unsubscribe_all(host);
        g_game.bind(nullptr);
        return status;
    }

    g_game.log(false, std::string("fish-carry ") + fishcarry::kVersion +
                          " loaded; does nothing until a script names a fish");
    g_carry.publish_status();
    return VISE_OK;
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1* host)
{
    // VISE has already taken the hook out. Forget the rows so a call still inside
    // on_lookup falls through to the game.
    if (host)
        unsubscribe_all(host);
    // Put the carry data back the way the game loaded it (needs the host for the build check).
    g_pose.reset(g_game);
    ped_row_reset();
    g_game.bind(nullptr); // nothing below reaches the host any more
    g_carry.clear_all();
}
