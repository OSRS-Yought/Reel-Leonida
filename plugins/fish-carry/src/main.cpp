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
#include "species_gen.hpp"

#include <vise.h>

#include <atomic>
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
#  include <tlhelp32.h>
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
// RESEARCH (crash watch): the memory this plugin hands to the game, so that a crash report
// can say whether the game tripped over one of these blocks.
struct OwnBlock { uint64_t at, size; const char* what; };
OwnBlock g_own_blocks[64];
std::size_t g_own_block_n = 0;
void own_block(const void* at, std::size_t size, const char* what) noexcept
{
    if (at && g_own_block_n < 64)
        g_own_blocks[g_own_block_n++] = {reinterpret_cast<uint64_t>(at), size, what};
}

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

    // RESEARCH: one more hook, at `rva`, on a function that starts with `expected`.
    vise_status_t hook_at(uint64_t rva, void* detour, void** original, const uint8_t* expected,
                          std::size_t expected_len, vise_handle_t* handle)
    {
        if (!host_ || !build_ok())
            return VISE_ERR_UNAVAILABLE;
        vise_hook_desc_v1 desc{};
        desc.size = sizeof desc;
        desc.target_rva = rva;
        desc.detour = detour;
        desc.original = original;
        desc.expected = expected;
        desc.expected_len = expected_len;
        return host_->register_hook(host_->ctx, &desc, handle);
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
vise_handle_t g_resolve{}, g_ped_row{}, g_ui_row{};

// Runs on whichever game thread asks, outside VISE's fault guard: keep it this small.
bool on_lookup(void* manager, uint32_t* out_config, uint64_t model, uint32_t kind, bool alt)
{
    if (out_config && g_carry.lookup(model, kind, out_config))
        return true;
    const bool found = g_original(manager, out_config, model, kind, alt);
    g_carry.note(model, kind, alt, found, out_config ? *out_config : 0);
    return found;
}

void item_set_tick() noexcept;
void trace_live_tick() noexcept;
void restore_watch_tick(double dt) noexcept;
void text_tick(double dt) noexcept;
void crash_watch_tick(double dt) noexcept;
void launch_items_tick() noexcept;
uint32_t joaat_lower(const char* text) noexcept;
void loot_tick(double dt) noexcept;
void VISE_CALL on_tick(void*, double dt_seconds)
{
    g_carry.tick(dt_seconds);
    item_set_tick();
    restore_watch_tick(dt_seconds);
    trace_live_tick();
    text_tick(dt_seconds);
    loot_tick(dt_seconds);
    launch_items_tick();
    crash_watch_tick(dt_seconds);
}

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

// RESEARCH (ped_row). The game's ped table (metapeds) gives every huntable animal one value
// that every fish has as zero; an animal with it gets a row in a trunk's storage list, a
// fish does not. In the file the value sits 200 bytes after the model key; in memory the
// table has another shape (2026-12-20: no entry of the file's shape in 22 GB). So the shape
// is read from the animal: payload "0x<animal model> 0x<value> 0x<mark> 0x<fish model> ...",
// where <mark> is a second value that the animal and every fish share in the file. Wherever
// the animal's key is followed (or preceded) by both the value and the mark, those two
// distances describe an entry; a fish key with the mark at the same distance and zero where
// the value goes is given the value. What it changed is put back when the plugin stops.
// Runs on the script tick and takes a few seconds.
struct RowWrite { uint64_t address; };
RowWrite g_row_writes[512];
std::size_t g_row_written = 0;

void VISE_CALL on_ped_row(void*, vise_str_view_t, vise_str_view_t payload)
{
#ifdef _WIN32
    static uint64_t args[84];
    std::size_t given = 0;
    if (payload.data && payload.len <= 4096)
        given = fishcarry::parse_hex({payload.data, payload.len}, args, 84);
    if (given < 4 || args[1] == 0 || args[1] > 0xFFFFFFFFull || args[2] > 0xFFFFFFFFull) {
        g_game.log(true, "fish-carry: ped_row needs \"0x<animal> 0x<value> 0x<mark> 0x<fish> ...\"");
        return;
    }
    const uint32_t value = static_cast<uint32_t>(args[1]), mark = static_cast<uint32_t>(args[2]);
    // keys[0] = the animal, the rest fish
    static uint64_t keys[84];
    std::size_t count = 0;
    keys[count++] = args[0];
    for (std::size_t i = 3; i < given; ++i) keys[count++] = args[i];
    static uint8_t filter[65536];
    std::memset(filter, 0, sizeof filter);
    for (std::size_t i = 0; i < count; ++i)
        filter[keys[i] & 0xFFFF] = 1;
    static uint64_t hits[4096];
    static uint8_t hit_key[4096];
    std::size_t found = 0;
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
                        if (found < 4096) {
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
    // The shapes: around each sighting of the animal, where the value and the mark are.
    constexpr int kBefore = 512, kAfter = 1536, kWindow = kBefore + kAfter;
    struct Shape { int value_at, mark_at; unsigned seen; };
    Shape shapes[8]{};
    std::size_t shape_count = 0;
    unsigned animal = 0;
    char line[320];
    static uint8_t window[kWindow];
    for (std::size_t i = 0; i < found; ++i) {
        if (hit_key[i] != 0)
            continue;
        ++animal;
        if (!read_game(hits[i] - kBefore, window, kWindow))
            continue;
        int value_at[4], mark_at[4];
        unsigned values = 0, marks = 0;
        for (int o = 0; o + 4 <= kWindow; o += 4) {
            uint32_t v;
            std::memcpy(&v, window + o, 4);
            if (v == value && values < 4) value_at[values++] = o - kBefore;
            if (v == mark && marks < 4) mark_at[marks++] = o - kBefore;
        }
        if (animal <= 16) {
            std::snprintf(line, sizeof line,
                          "fish-carry: ped_row animal at 0x%llX: value at %d %d (%u), mark at %d %d (%u)",
                          static_cast<unsigned long long>(hits[i]), values > 0 ? value_at[0] : 0,
                          values > 1 ? value_at[1] : 0, values, marks > 0 ? mark_at[0] : 0,
                          marks > 1 ? mark_at[1] : 0, marks);
            g_game.log(false, line);
        }
        if (values == 0 || marks == 0)
            continue;
        std::size_t s = 0;
        for (; s < shape_count; ++s)
            if (shapes[s].value_at == value_at[0] && shapes[s].mark_at == mark_at[0])
                break;
        if (s == shape_count) {
            if (shape_count == 8)
                continue;
            shapes[shape_count++] = {value_at[0], mark_at[0], 0};
        }
        ++shapes[s].seen;
    }
    std::snprintf(line, sizeof line,
                  "fish-carry: ped_row looked through %llu MB: %u key sightings, %u of the animal, "
                  "%u shape(s)",
                  scanned >> 20, static_cast<unsigned>(found), animal,
                  static_cast<unsigned>(shape_count));
    g_game.log(false, line);
    unsigned wrote = 0, already = 0, other = 0;
    for (std::size_t s = 0; s < shape_count; ++s) {
        for (std::size_t i = 0; i < found; ++i) {
            if (hit_key[i] == 0)
                continue;
            uint32_t m = 0, v = 0;
            const uint64_t value_address = hits[i] + static_cast<int64_t>(shapes[s].value_at);
            if (!read_game(hits[i] + static_cast<int64_t>(shapes[s].mark_at), &m, 4) || m != mark ||
                !read_game(value_address, &v, 4))
                continue;
            if (v == value) { ++already; continue; }
            if (v != 0) { ++other; continue; }
            if (g_row_written < 512 && write_game(value_address, &value, 4)) {
                g_row_writes[g_row_written++] = {value_address};
                ++wrote;
            }
        }
        std::snprintf(line, sizeof line,
                      "fish-carry: ped_row shape value %d mark %d seen %u time(s): so far %u fish "
                      "entries given the value, %u had it, %u had another",
                      shapes[s].value_at, shapes[s].mark_at, shapes[s].seen, wrote, already, other);
        g_game.log(false, line);
    }
    if (shape_count == 0)
        g_game.log(true, "fish-carry: ped_row changed nothing (the animal's value was not found near its key)");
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

// RESEARCH (ui_row). The game's trunk list draws a row from an item's display entry (the
// "looks" table: sorted by item key, 0x30 bytes a row, key at +0 and +8). The item every
// fish answers to has none, which is the presumed reason a stowed fish is counted but not
// listed. This gives one item a display entry copied from another item's, by publishing a
// new sorted table with the extra row. The game's own table is left as it was and put back
// when the plugin stops.
constexpr uint64_t kItemOwnerRva = 0x0ABB75A0;
constexpr uint64_t kLooksHeader = 0x110;
constexpr std::size_t kLooksRow = 0x30;
uint64_t g_looks_header = 0, g_looks_data = 0;
uint16_t g_looks_count = 0;
bool g_looks_changed = false;

void VISE_CALL on_ui_row(void*, vise_str_view_t, vise_str_view_t payload)
{
#ifdef _WIN32
    uint64_t v[2]{};
    if (!payload.data || payload.len > 256 ||
        fishcarry::parse_hex({payload.data, payload.len}, v, 2) != 2 || v[0] == 0 ||
        v[0] > 0xFFFFFFFFull || v[1] > 0xFFFFFFFFull) {
        g_game.log(true, "fish-carry: ui_row needs \"0x<item> 0x<template item>\"");
        return;
    }
    const uint32_t item = static_cast<uint32_t>(v[0]), from = static_cast<uint32_t>(v[1]);
    const uint64_t base = g_game.base();
    uint64_t owner = 0, data = 0;
    uint16_t count = 0, cap = 0;
    char line[224];
    if (base == 0 || !read_game(base + kItemOwnerRva, &owner, 8) || owner == 0 ||
        !read_game(owner + kLooksHeader, &data, 8) || data == 0 ||
        !read_game(owner + kLooksHeader + 8, &count, 2) ||
        !read_game(owner + kLooksHeader + 10, &cap, 2) || count == 0) {
        g_game.log(true, "fish-carry: ui_row could not read the display table");
        return;
    }
    const std::size_t bytes = (static_cast<std::size_t>(count) + 1) * kLooksRow;
    auto* rows = static_cast<unsigned char*>(
        ::VirtualAlloc(nullptr, bytes, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE));
    own_block(rows, bytes, "ui_row table");
    if (!rows || !read_game(data, rows, static_cast<std::size_t>(count) * kLooksRow)) {
        g_game.log(true, "fish-carry: ui_row could not copy the display table");
        return;
    }
    const auto key_at = [&](std::size_t i) {
        uint32_t k;
        std::memcpy(&k, rows + i * kLooksRow, 4);
        return k;
    };
    std::size_t place = count, source = count;
    bool sorted = true, present = false;
    for (std::size_t i = 0; i < count; ++i) {
        const uint32_t k = key_at(i);
        if (i > 0 && key_at(i - 1) >= k) sorted = false;
        if (k == item) present = true;
        if (k == from) source = i;
        if (place == count && k > item) place = i;
    }
    std::snprintf(line, sizeof line,
                  "fish-carry: ui_row table at 0x%llX: %u rows (room %u), sorted %d, item 0x%08X "
                  "there %d, template 0x%08X at row %d",
                  static_cast<unsigned long long>(data), static_cast<unsigned>(count),
                  static_cast<unsigned>(cap), sorted ? 1 : 0, item, present ? 1 : 0, from,
                  source == count ? -1 : static_cast<int>(source));
    g_game.log(false, line);
    if (!sorted || present || source == count || count == 0xFFFF) {
        g_game.log(true, "fish-carry: ui_row changed nothing");
        ::VirtualFree(rows, 0, MEM_RELEASE);
        return;
    }
    unsigned char row[kLooksRow];
    std::memcpy(row, rows + source * kLooksRow, kLooksRow);
    std::memcpy(row, &item, 4);
    std::memcpy(row + 8, &item, 4);
    std::memmove(rows + (place + 1) * kLooksRow, rows + place * kLooksRow,
                 (count - place) * kLooksRow);
    std::memcpy(rows + place * kLooksRow, row, kLooksRow);
    if (!g_looks_changed) {
        g_looks_header = owner + kLooksHeader;
        g_looks_data = data;
        g_looks_count = count;
    }
    const uint64_t fresh = reinterpret_cast<uint64_t>(rows);
    const uint16_t more = static_cast<uint16_t>(count + 1);
    // Pointer first: with the old count the new table is still sorted and only misses its
    // last row for the moment between the two writes.
    const bool ok = write_game(owner + kLooksHeader, &fresh, 8) &&
                    write_game(owner + kLooksHeader + 8, &more, 2);
    g_looks_changed = g_looks_changed || ok;
    std::snprintf(line, sizeof line,
                  "fish-carry: ui_row gave item 0x%08X a display entry at row %u of %u: %s", item,
                  static_cast<unsigned>(place), static_cast<unsigned>(more),
                  ok ? "published" : "NOT published");
    g_game.log(!ok, line);
#else
    (void)payload;
#endif
}

// Puts the game's own table back. The copies are never freed: the game may be reading one.
void ui_row_reset() noexcept
{
    if (!g_looks_changed)
        return;
    write_game(g_looks_header + 8, &g_looks_count, 2);
    write_game(g_looks_header, &g_looks_data, 8);
    g_looks_changed = false;
}

// RESEARCH (item_set). The game ties an inventory item to an entity (an iguana carcass has
// one, a fish has none) through one small function, image+0x05DE4A50 (component, inventory
// id, item id). This watches it: each call is noted with the return addresses above it, so
// the code that makes a carcass item can be found. Changes nothing.
constexpr uint64_t kSetItemRva = 0x05DE4A50;
constexpr uint8_t kSetItemStart[] = {0x48, 0x83, 0xEC, 0x28, 0x89, 0x91, 0x30, 0x10, 0x00, 0x00};
using SetItemFn = void*(void* component, uint32_t inventory, const void* item_id);
SetItemFn* g_set_item_original = nullptr;
vise_handle_t g_set_item_hook{};
int g_set_item_state = 0; // 0 not tried, 1 placed, 2 given up
int g_set_item_tries = 0;
struct ItemCall {
    uint64_t component, owner, id[2], frames[12];
    uint32_t inventory, count;
};
constexpr uint32_t kItemCalls = 64;
ItemCall g_item_calls[kItemCalls];
std::atomic<uint32_t> g_item_written{0};
uint32_t g_item_logged = 0, g_item_lines = 0;

void* on_set_item(void* component, uint32_t inventory, const void* item_id)
{
#ifdef _WIN32
    const uint32_t slot = g_item_written.fetch_add(1, std::memory_order_relaxed);
    ItemCall& c = g_item_calls[slot % kItemCalls];
    c.component = reinterpret_cast<uint64_t>(component);
    c.inventory = inventory;
    c.owner = 0;
    c.id[0] = c.id[1] = 0;
    read_game(c.component + 8, &c.owner, 8);
    read_game(reinterpret_cast<uint64_t>(item_id), c.id, 16);
    void* frames[12]{};
    c.count = ::RtlCaptureStackBackTrace(0, 12, frames, nullptr);
    for (uint32_t i = 0; i < 12; ++i)
        c.frames[i] = reinterpret_cast<uint64_t>(frames[i]);
#endif
    return g_set_item_original(component, inventory, item_id);
}

void item_set_tick() noexcept
{
    if (g_set_item_state == 0) {
        const vise_status_t status =
            g_game.hook_at(kSetItemRva, reinterpret_cast<void*>(&on_set_item),
                           reinterpret_cast<void**>(&g_set_item_original), kSetItemStart,
                           sizeof kSetItemStart, &g_set_item_hook);
        if (status == VISE_OK) {
            g_set_item_state = 1;
            g_game.log(false, "fish-carry: item_set watch placed");
        } else if (status != VISE_ERR_UNAVAILABLE || ++g_set_item_tries > 600) {
            g_set_item_state = 2;
            g_game.log(true, std::string("fish-carry: item_set watch not placed: ") +
                                 vise_status_name(status));
        }
        return;
    }
    const uint32_t written = g_item_written.load(std::memory_order_relaxed);
    if (written - g_item_logged > kItemCalls)
        g_item_logged = written - kItemCalls;
    const uint64_t base = g_game.base();
    for (int n = 0; n < 2 && g_item_logged != written && g_item_lines < 400; ++n, ++g_item_logged) {
        const ItemCall& c = g_item_calls[g_item_logged % kItemCalls];
        char line[512];
        int at = std::snprintf(line, sizeof line,
                               "fish-carry: item_set #%u owner 0x%llX inventory %d id %016llX%016llX from",
                               g_item_logged, static_cast<unsigned long long>(c.owner & ~0xFull),
                               static_cast<int>(c.inventory), static_cast<unsigned long long>(c.id[0]),
                               static_cast<unsigned long long>(c.id[1]));
        for (uint32_t i = 0; i < c.count && i < 12 && at > 0 && at < 480; ++i) {
            const uint64_t f = c.frames[i];
            if (base != 0 && f >= base && f < base + fishcarry::kImageSize)
                at += std::snprintf(line + at, sizeof line - at, " %llX",
                                    static_cast<unsigned long long>(f - base));
            else
                at += std::snprintf(line + at, sizeof line - at, " ?");
        }
        g_game.log(false, line);
        ++g_item_lines;
    }
}

// RESEARCH (trace). Drives VISE's own native call tracer (docs/native-tracer.md, VISE 0.9.1+)
// to list which game natives the game's scripts call during one action, e.g. stowing an
// animal in a trunk. Payload "start" clears and starts; "stop <name>" stops and writes
// _research-logs/trace-<name>.txt (one line per native: hits, last arguments, last result)
// and trace-<name>-recent.jsonl (the last calls in order) beside the runner. Changes nothing.
struct TraceEvent {
    uint64_t seq, timestamp_us, hash;
    uint32_t source, arg_count;
    uint64_t args[4], result;
    uint32_t is_unnamed;
    char name[96];
};
struct TraceSummary {
    uint64_t hash, hit_count;
    uint32_t arg_count, is_unnamed;
    uint64_t last_args[4], last_result;
    char name[96];
};
struct TraceStats {
    uint64_t total_hits, unique_hashes, recorded_events, retained_events;
    uint32_t enabled, game_hook_active;
};
struct TraceApi {
    uint32_t size, version;
    void* ctx;
    uint32_t (VISE_CALL* is_enabled)(void*);
    void (VISE_CALL* set_enabled)(void*, uint32_t);
    void (VISE_CALL* set_flags)(void*, uint32_t, uint32_t, uint32_t, uint32_t);
    vise_status_t (VISE_CALL* add_allow)(void*, uint64_t);
    vise_status_t (VISE_CALL* add_block)(void*, uint64_t);
    void (VISE_CALL* clear_filters)(void*);
    void (VISE_CALL* clear_records)(void*);
    void (VISE_CALL* stats)(void*, TraceStats*);
    uint32_t (VISE_CALL* snapshot_recent)(void*, TraceEvent*, uint32_t);
    uint32_t (VISE_CALL* snapshot_summary)(void*, TraceSummary*, uint32_t);
    vise_status_t (VISE_CALL* dump_to_file)(void*, const char*, uint32_t);
    void (VISE_CALL* record_event)(void*, const TraceEvent*);
};
TraceApi g_trace{};
vise_handle_t g_trace_event{};
vise_handle_t g_loot_like{};
vise_handle_t g_carcass{};
vise_handle_t g_grade{};
vise_handle_t g_text_event{};

// The tracer keeps the order of only its last 4096 calls, some ten seconds of play, and a
// 25 s recording lost the moment it was made for three times running (2026-12-21). So
// while a recording runs, every tick the calls not yet written are appended to
// _research-logs/trace-live.jsonl: the whole recording in order, however long it is.
std::FILE* g_trace_live = nullptr;
std::atomic<bool> g_trace_on{false};
uint64_t g_trace_live_seq = 0, g_trace_live_rows = 0;
TraceEvent* g_trace_live_buf = nullptr;
constexpr uint32_t kTraceLiveRows = 4096;

std::string research_dir() noexcept
{
    std::string dir;
#ifdef _WIN32
    // Beside the runner: <runner>\plugins\fish-carry.asi -> <runner>\_research-logs\.
    char self[MAX_PATH]{};
    HMODULE me = nullptr;
    ::GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                         reinterpret_cast<LPCSTR>(&research_dir), &me);
    ::GetModuleFileNameA(me, self, sizeof self - 1);
    dir = self;
    for (int cut = 0; cut < 2; ++cut) {
        const std::size_t slash = dir.find_last_of("\\/");
        if (slash == std::string::npos) break;
        dir.resize(slash);
    }
    dir += "\\_research-logs";
    ::CreateDirectoryA(dir.c_str(), nullptr);
#endif
    return dir;
}

// LAUNCH ITEMS. A fish stowed in a vehicle is saved as an item hash; when the save loads,
// the game's loader (image+0x00CEE290) looks the hash up (0x00B1ED80: a binary search over
// the item table, manager *(image+0x0ABB75A0): records +0x58, u16 count +0x60, u16 capacity
// +0x62, 0x68 a record, sorted by the u32 at +0) and drops an item it does not know. Scripts
// run after the first load, so the fish records made on demand came too late and a fish
// left in a trunk was gone after a restart (seen 2026-12-21).
// So the records of every fish (three grades each) go into the game's own table before the
// first saved item is looked up: a hook on the loader does it on the loader's thread, and
// the first tick does it when no hook could be placed. One new sorted array from the game's
// allocator, pointer first, then the counts; the old array is left alone.
// A record (seen 2026-12-22, the green iguana's): +0 key, +8 pointer, +0x10 hash, +0x14
// category, +0x28 model, +0x30 loot key, +0x38 list (u16 count +0x40, capacity +0x42),
// +0x48 list (count +0x50, capacity +0x52). A fish record is its grade's iguana record with
// the fish's hash and model; its two lists are the iguana's, with capacity 0 so that the
// game never frees them through the copy.
#ifdef _WIN32
constexpr uint64_t kItemLoadRva = 0x00CEE290;
constexpr uint8_t kItemLoadStart[] = {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54,
                                      0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xEC, 0x68};
constexpr uint64_t kGameAllocRva = 0x04D9C140; // (align, size) -> block
constexpr uint8_t kGameAllocStart[] = {0x48, 0x89, 0xC8, 0x48, 0x89, 0xD1, 0x48, 0x89, 0xC2, 0xE9};
constexpr uint64_t kItemManagerRva = 0x0ABB75A0;
constexpr std::size_t kItemRecord = 0x68;
constexpr uint32_t kGradeLike[3] = {0x194E64E7, 0x81A7F37E, 0x4CF15671};
constexpr uint32_t kGradeMark[3] = {0x5EA51DE1, 0x5EA51DE2, 0x5EA51DE3};
using ItemLoadFn = uint64_t(void* inv, void* a2, void* a3, void* desc);
using GameAllocFn = void*(uint64_t align, uint64_t size);
ItemLoadFn* g_item_load_original = nullptr;
vise_handle_t g_item_load_hook{};
std::atomic<int> g_launch_items{0}; // 0 not tried, 1 being made, 2 in the table, 3 given up
char g_launch_said[200] = "";

void launch_outfits() noexcept;
// Makes the records. Runs once, on whichever thread gets here first.
void launch_items(const char* from) noexcept
{
    int none = 0;
    if (!g_launch_items.compare_exchange_strong(none, 1))
        return;
    const uint64_t base = g_game.base();
    uint64_t mgr = 0, table = 0;
    uint16_t n = 0;
    uint8_t alloc_start[sizeof kGameAllocStart]{};
    const std::size_t fish_n = sizeof fishcarry::kFishModels / sizeof fishcarry::kFishModels[0];
    const std::size_t add = fish_n * 3;
    auto give_up = [&](const char* why) {
        std::snprintf(g_launch_said, sizeof g_launch_said, "fish-carry: launch items: not made (%s, from %s)", why, from);
        g_launch_items.store(3);
    };
    if (base == 0 || !read_game(base + kItemManagerRva, &mgr, 8) || mgr == 0 || !read_game(mgr + 0x58, &table, 8) ||
        !read_game(mgr + 0x60, &n, 2) || table == 0 || n < 1000) {
        // the table is not there yet: the next caller tries again
        g_launch_items.store(0);
        return;
    }
    if (!read_game(base + kGameAllocRva, alloc_start, sizeof alloc_start) ||
        std::memcmp(alloc_start, kGameAllocStart, sizeof alloc_start) != 0)
        return give_up("the game's allocator is not where it was read");
    if (n + add > 60000)
        return give_up("no room in the table");
    auto* old = reinterpret_cast<const uint8_t*>(table);
    auto find = [&](uint32_t key) -> const uint8_t* {
        std::size_t lo = 0, hi = n;
        while (lo < hi) {
            const std::size_t mid = (lo + hi) / 2;
            uint32_t k = 0;
            std::memcpy(&k, old + mid * kItemRecord, 4);
            if (k < key)
                lo = mid + 1;
            else
                hi = mid;
        }
        uint32_t k = 0;
        if (lo < n)
            std::memcpy(&k, old + lo * kItemRecord, 4);
        return lo < n && k == key ? old + lo * kItemRecord : nullptr;
    };
    const uint8_t* like[3] = {find(kGradeLike[0]), find(kGradeLike[1]), find(kGradeLike[2])};
    if (!like[0] || !like[1] || !like[2]) {
        // the table is still being filled
        g_launch_items.store(0);
        return;
    }
    // A fish's own tags: its grade's iguana tags (record +0x38: 8 bytes a tag, the hash first;
    // u16 count +0x40) without the one the hunting buyer collects by (0xD41A2951: with it he
    // took a stowed snook from the truck as an iguana, seen 2026-12-23).
    constexpr uint32_t kHunterTag = 0xD41A2951;
    static uint8_t tags[3][16 * 8];
    uint16_t tags_n[3] = {0, 0, 0};
    for (int q = 0; q < 3; ++q) {
        uint64_t list = 0;
        uint16_t count = 0;
        std::memcpy(&list, like[q] + 0x38, 8);
        std::memcpy(&count, like[q] + 0x40, 2);
        if (list == 0 || count > 16)
            return give_up("an animal's tags are not laid out as read");
        for (uint16_t i = 0; i < count; ++i) {
            uint8_t tag[8];
            uint32_t hash = 0;
            if (!read_game(list + i * 8ull, tag, 8))
                return give_up("an animal's tags could not be read");
            std::memcpy(&hash, tag, 4);
            if (hash != kHunterTag)
                std::memcpy(tags[q] + 8 * tags_n[q]++, tag, 8);
        }
    }
    // the new records, sorted by key
    static uint8_t made[sizeof fishcarry::kFishModels / sizeof fishcarry::kFishModels[0] * 3][kItemRecord];
    std::size_t made_n = 0;
    for (std::size_t f = 0; f < fish_n; ++f)
        for (int q = 0; q < 3; ++q) {
            const uint64_t model = fishcarry::kFishModels[f];
            const uint32_t item = static_cast<uint32_t>(model) ^ kGradeMark[q];
            if (find(item))
                continue; // the game (or an earlier run of this) has it
            uint8_t rec[kItemRecord];
            std::memcpy(rec, like[q], sizeof rec);
            const uint16_t not_owned = 0;
            // The animal the record names: the hash of the fish's model name, as the iguana's
            // record holds the hash of the iguana's. It is the fish's loot key too.
            const uint32_t name_key = fishcarry::kFishNames[f];
            std::memcpy(rec, &item, 4);
            std::memcpy(rec + 0x10, &item, 4);
            std::memcpy(rec + 0x28, &model, 8);
            std::memcpy(rec + 0x30, &name_key, 4);
            const uint64_t own_tags = reinterpret_cast<uint64_t>(tags[q]);
            std::memcpy(rec + 0x38, &own_tags, 8);
            std::memcpy(rec + 0x40, &tags_n[q], 2);
            std::memcpy(rec + 0x42, &not_owned, 2);
            std::memcpy(rec + 0x52, &not_owned, 2);
            std::size_t at = made_n;
            while (at > 0) {
                uint32_t k = 0;
                std::memcpy(&k, made[at - 1], 4);
                if (k <= item)
                    break;
                std::memcpy(made[at], made[at - 1], kItemRecord);
                --at;
            }
            std::memcpy(made[at], rec, kItemRecord);
            ++made_n;
        }
    if (made_n == 0) {
        std::snprintf(g_launch_said, sizeof g_launch_said, "fish-carry: launch items: all there already (from %s)", from);
        g_launch_items.store(2);
        return;
    }
    const std::size_t total = n + made_n;
    auto* fresh = static_cast<uint8_t*>(reinterpret_cast<GameAllocFn*>(base + kGameAllocRva)(16, total * kItemRecord));
    if (!fresh)
        return give_up("no memory");
    std::size_t a = 0, b = 0, o = 0;
    while (a < n || b < made_n) {
        uint32_t ka = 0xFFFFFFFFu, kb = 0xFFFFFFFFu;
        if (a < n)
            std::memcpy(&ka, old + a * kItemRecord, 4);
        if (b < made_n)
            std::memcpy(&kb, made[b], 4);
        if (b >= made_n || (a < n && ka <= kb))
            std::memcpy(fresh + o++ * kItemRecord, old + a++ * kItemRecord, kItemRecord);
        else
            std::memcpy(fresh + o++ * kItemRecord, made[b++], kItemRecord);
    }
    // the table must not have moved meanwhile
    uint64_t table_now = 0;
    uint16_t n_now = 0;
    if (!read_game(mgr + 0x58, &table_now, 8) || !read_game(mgr + 0x60, &n_now, 2) || table_now != table || n_now != n)
        return give_up("the table changed while the records were made");
    const uint64_t fresh_at = reinterpret_cast<uint64_t>(fresh);
    const uint16_t counts[2] = {static_cast<uint16_t>(total), static_cast<uint16_t>(total)};
    if (!write_game(mgr + 0x58, &fresh_at, 8) || !write_game(mgr + 0x60, counts, 4))
        return give_up("the table could not be written");
    std::snprintf(g_launch_said, sizeof g_launch_said,
                  "fish-carry: launch items: %u fish records in the game's item table (%u -> %u records, from %s; tags %u %u %u)",
                  static_cast<unsigned>(made_n), n, static_cast<unsigned>(total), from, tags_n[0], tags_n[1], tags_n[2]);
    g_launch_items.store(2);    launch_outfits();
}

// The outfit rows of the launch items. When a vehicle with stored animals comes back into the
// world, the game makes each animal's body again and asks for the outfit of its item
// (image+0x03E9B4C0: a binary search over manager +0xC8, u16 count +0xD0, 12 bytes a row
// sorted by the u32 at +0, answering the u32 at +8, and -1 for an item with no row). With -1
// no body is made, the trunk list opens empty and the game drops the stored item (seen
// 2026-12-23: two fish were 2/2 after a restart and gone once the list was opened). A fish
// row holds the outfit the iguana's row names.
std::atomic<int> g_launch_outfits{0}; // 0 not made, 1 in the table, 2 given up, 3 being made
char g_outfit_said[200] = "";
void launch_outfits() noexcept
{
    constexpr std::size_t kRow = 12;
    int none = 0;
    if (!g_launch_outfits.compare_exchange_strong(none, 3))
        return;
    const uint64_t base = g_game.base();
    uint64_t mgr = 0, table = 0;
    uint16_t counts[2] = {0, 0};
    uint8_t alloc_start[sizeof kGameAllocStart]{};
    auto give_up = [&](const char* why) {
        std::snprintf(g_outfit_said, sizeof g_outfit_said,
                      "fish-carry: launch outfits: not made (%s; table 0x%llX, %u rows, capacity %u)", why,
                      static_cast<unsigned long long>(table), counts[0], counts[1]);
        g_launch_outfits = 2;
    };
    if (base == 0 || !read_game(base + kItemManagerRva, &mgr, 8) || mgr == 0 || !read_game(mgr + 0xC8, &table, 8) ||
        !read_game(mgr + 0xD0, counts, 4) || table == 0 || counts[0] == 0) {
        g_launch_outfits = 0; // not there yet: looked at again
        return;
    }
    const uint16_t n = counts[0];
    if (counts[1] < n || n > 60000)
        return give_up("the table is not laid out as read");
    if (!read_game(base + kGameAllocRva, alloc_start, sizeof alloc_start) ||
        std::memcmp(alloc_start, kGameAllocStart, sizeof alloc_start) != 0)
        return give_up("the game's allocator is not where it was read");
    auto* old = reinterpret_cast<const uint8_t*>(table);
    auto find = [&](uint32_t key) -> const uint8_t* {
        std::size_t lo = 0, hi = n;
        while (lo < hi) {
            const std::size_t mid = (lo + hi) / 2;
            uint32_t k = 0;
            std::memcpy(&k, old + mid * kRow, 4);
            if (k < key)
                lo = mid + 1;
            else
                hi = mid;
        }
        uint32_t k = 0;
        if (lo < n)
            std::memcpy(&k, old + lo * kRow, 4);
        return lo < n && k == key ? old + lo * kRow : nullptr;
    };
    // what the animal the fish items are modelled on holds, for the log
    uint32_t like_row[3] = {0, 0xFFFFFFFFu, 0xFFFFFFFFu};
    const uint8_t* like = find(kGradeLike[0]);
    if (like)
        std::memcpy(like_row, like, sizeof like_row);
    const std::size_t fish_n = sizeof fishcarry::kFishModels / sizeof fishcarry::kFishModels[0];
    static uint8_t made[sizeof fishcarry::kFishModels / sizeof fishcarry::kFishModels[0] * 3][kRow];
    std::size_t made_n = 0;
    for (std::size_t f = 0; f < fish_n; ++f)
        for (int q = 0; q < 3; ++q) {
            const uint32_t item = static_cast<uint32_t>(fishcarry::kFishModels[f]) ^ kGradeMark[q];
            if (find(item))
                continue;
            // as the iguana's row reads (seen 2026-12-23): the key twice, then the outfit's name
            // hash; a fish takes the same outfit name, "outfit_00"
            const uint32_t row[3] = {item, item, like ? like_row[2] : 0x31979DC0u};
            std::size_t at = made_n;
            while (at > 0) {
                uint32_t k = 0;
                std::memcpy(&k, made[at - 1], 4);
                if (k <= item)
                    break;
                std::memcpy(made[at], made[at - 1], kRow);
                --at;
            }
            std::memcpy(made[at], row, kRow);
            ++made_n;
        }
    if (made_n == 0) {
        g_launch_outfits = 1;
        return;
    }
    if (n + made_n > 60000)
        return give_up("no room in the table");
    const std::size_t total = n + made_n;
    auto* fresh = static_cast<uint8_t*>(reinterpret_cast<GameAllocFn*>(base + kGameAllocRva)(16, total * kRow));
    if (!fresh)
        return give_up("no memory");
    std::size_t a = 0, b = 0, o = 0;
    while (a < n || b < made_n) {
        uint32_t ka = 0xFFFFFFFFu, kb = 0xFFFFFFFFu;
        if (a < n)
            std::memcpy(&ka, old + a * kRow, 4);
        if (b < made_n)
            std::memcpy(&kb, made[b], 4);
        if (b >= made_n || (a < n && ka <= kb))
            std::memcpy(fresh + o++ * kRow, old + a++ * kRow, kRow);
        else
            std::memcpy(fresh + o++ * kRow, made[b++], kRow);
    }
    uint64_t table_now = 0;
    uint16_t n_now = 0;
    if (!read_game(mgr + 0xC8, &table_now, 8) || !read_game(mgr + 0xD0, &n_now, 2) || table_now != table || n_now != n)
        return give_up("the table changed while the rows were made");
    const uint64_t fresh_at = reinterpret_cast<uint64_t>(fresh);
    const uint16_t now[2] = {static_cast<uint16_t>(total), static_cast<uint16_t>(total)};
    if (!write_game(mgr + 0xC8, &fresh_at, 8) || !write_game(mgr + 0xD0, now, 4))
        return give_up("the table could not be written");
    g_launch_outfits = 1;
    std::snprintf(g_outfit_said, sizeof g_outfit_said,
                  "fish-carry: launch outfits: %u fish rows (%u -> %u rows); the iguana's row: %s %08X %08X",
                  static_cast<unsigned>(made_n), n, static_cast<unsigned>(total), like ? "there" : "none", like_row[1],
                  like_row[2]);
}

// The display entries of the launch items: what the game's lists draw a row from (manager
// +0x110: rows, u16 count +0x118, capacity +0x11A; 0x30 a row, sorted by the u32 at +0, the
// key again at +8; +0x10 labels (count +0x18, capacity +0x1A; a label is 0x18: type, values
// +8, count +0x10, capacity +0x12); +0x20 records (count +0x28, capacity +0x2A; 0x18 each),
// as VISE 0.9.7 reads them in core/src/native_items.cpp). A fish item's entry is its grade's
// iguana entry with every list copied into the game's memory and the name labels set to the
// text joaat("vise_item_<item>"), whose words the script sends when it first meets the
// species. All 150 go in with one new table, on the script thread.
constexpr uint32_t kLabelName = 0x73186832, kLabelAltName = 0x00DCA6E6;
int g_launch_ui = 0; // 0 not made, 1 in the table, 2 given up
uint32_t g_launch_ui_probe = 0;
bool launch_ui_has(uint64_t mgr, uint32_t key, uint64_t* at) noexcept
{
    uint64_t rows = 0;
    uint16_t n = 0;
    if (!read_game(mgr + 0x110, &rows, 8) || !read_game(mgr + 0x118, &n, 2) || rows == 0)
        return false;
    std::size_t lo = 0, hi = n;
    while (lo < hi) {
        const std::size_t mid = (lo + hi) / 2;
        uint32_t k = 0;
        if (!read_game(rows + mid * 0x30, &k, 4))
            return false;
        if (k < key)
            lo = mid + 1;
        else
            hi = mid;
    }
    uint32_t k = 0;
    if (lo >= n || !read_game(rows + lo * 0x30, &k, 4) || k != key)
        return false;
    if (at)
        *at = rows + lo * 0x30;
    return true;
}
void launch_ui() noexcept
{
    const uint64_t base = g_game.base();
    uint64_t mgr = 0, rows = 0, like[3]{};
    uint16_t n = 0;
    char line[200];
    if (base == 0 || !read_game(base + kItemManagerRva, &mgr, 8) || mgr == 0 || !read_game(mgr + 0x110, &rows, 8) ||
        !read_game(mgr + 0x118, &n, 2) || rows == 0 || n == 0)
        return; // not there yet
    for (int q = 0; q < 3; ++q)
        if (!launch_ui_has(mgr, kGradeLike[q], &like[q]))
            return; // still being filled
    auto* alloc = reinterpret_cast<GameAllocFn*>(base + kGameAllocRva);
    const std::size_t fish_n = sizeof fishcarry::kFishModels / sizeof fishcarry::kFishModels[0];
    static uint8_t made[sizeof fishcarry::kFishModels / sizeof fishcarry::kFishModels[0] * 3][0x30];
    std::size_t made_n = 0;
    bool bad = false;
    for (std::size_t f = 0; f < fish_n && !bad; ++f)
        for (int q = 0; q < 3 && !bad; ++q) {
            const uint32_t item = static_cast<uint32_t>(fishcarry::kFishModels[f]) ^ kGradeMark[q];
            if (launch_ui_has(mgr, item, nullptr))
                continue;
            if (g_launch_ui_probe == 0)
                g_launch_ui_probe = item;
            char label[32];
            std::snprintf(label, sizeof label, "vise_item_%08x", static_cast<unsigned>(item));
            const uint32_t text = joaat_lower(label);
            uint8_t row[0x30]{};
            uint64_t labels = 0, records = 0;
            uint16_t labels_n = 0, records_n = 0;
            bad = !read_game(like[q], row, sizeof row);
            std::memcpy(&labels, row + 0x10, 8);
            std::memcpy(&labels_n, row + 0x18, 2);
            std::memcpy(&records, row + 0x20, 8);
            std::memcpy(&records_n, row + 0x28, 2);
            if (bad || labels_n > 64 || records_n > 512) {
                bad = true;
                break;
            }
            std::memcpy(row, &item, 4);
            std::memcpy(row + 8, &item, 4);
            // labels: one more when the entry has no name label of its own
            static uint8_t old_labels[65 * 0x18];
            bool has_name = false;
            if (labels_n != 0 && !read_game(labels, old_labels, labels_n * 0x18ull)) {
                bad = true;
                break;
            }
            for (uint16_t i = 0; i < labels_n; ++i) {
                uint32_t type = 0;
                std::memcpy(&type, old_labels + i * 0x18, 4);
                has_name = has_name || type == kLabelName;
            }
            const uint16_t total = static_cast<uint16_t>(labels_n + (has_name ? 0 : 1));
            auto* fresh = static_cast<uint8_t*>(alloc(16, total * 0x18ull));
            if (!fresh) {
                bad = true;
                break;
            }
            std::memset(fresh, 0, total * 0x18ull);
            for (uint16_t i = 0; i < total; ++i) {
                uint8_t* d = fresh + i * 0x18;
                uint32_t type = kLabelName;
                uint64_t vals = 0;
                uint16_t nv = 0;
                if (i < labels_n) {
                    std::memcpy(d, old_labels + i * 0x18, 0x18);
                    std::memcpy(&type, d, 4);
                    std::memcpy(&vals, d + 8, 8);
                    std::memcpy(&nv, d + 0x10, 2);
                } else {
                    std::memcpy(d, &type, 4);
                }
                const bool is_name = type == kLabelName || type == kLabelAltName;
                const uint16_t keep = is_name ? 1 : nv;
                uint8_t* mine = nullptr;
                if (keep != 0) {
                    mine = static_cast<uint8_t*>(alloc(16, keep * 4ull));
                    if (!mine || keep > 512 || (!is_name && !read_game(vals, mine, keep * 4ull))) {
                        bad = true;
                        break;
                    }
                    if (is_name)
                        std::memcpy(mine, &text, 4);
                }
                const uint16_t counts[2] = {keep, keep};
                std::memcpy(d + 8, &mine, 8);
                std::memcpy(d + 0x10, counts, 4);
            }
            if (bad)
                break;
            const uint16_t label_counts[2] = {total, total};
            std::memcpy(row + 0x10, &fresh, 8);
            std::memcpy(row + 0x18, label_counts, 4);
            uint8_t* recs = nullptr;
            if (records_n != 0) {
                recs = static_cast<uint8_t*>(alloc(16, records_n * 0x18ull));
                if (!recs || !read_game(records, recs, records_n * 0x18ull)) {
                    bad = true;
                    break;
                }
            }
            const uint16_t record_counts[2] = {records_n, records_n};
            std::memcpy(row + 0x20, &recs, 8);
            std::memcpy(row + 0x28, record_counts, 4);
            std::size_t at = made_n;
            while (at > 0) {
                uint32_t k = 0;
                std::memcpy(&k, made[at - 1], 4);
                if (k <= item)
                    break;
                std::memcpy(made[at], made[at - 1], 0x30);
                --at;
            }
            std::memcpy(made[at], row, 0x30);
            ++made_n;
        }
    if (bad) {
        g_launch_ui = 2;
        g_game.log(true, "fish-carry: launch items: a display entry could not be copied; no fish rows made");
        return;
    }
    if (made_n == 0) {
        g_launch_ui = 1;
        return;
    }
    const std::size_t total = n + made_n;
    auto* table = static_cast<uint8_t*>(alloc(16, total * 0x30ull));
    static uint8_t old_row[0x30];
    if (!table || total > 60000) {
        g_launch_ui = 2;
        return;
    }
    std::size_t a = 0, b = 0, o = 0;
    while (a < n || b < made_n) {
        uint32_t ka = 0xFFFFFFFFu, kb = 0xFFFFFFFFu;
        if (a < n && !read_game(rows + a * 0x30ull, old_row, sizeof old_row)) {
            g_launch_ui = 2;
            return;
        }
        if (a < n)
            std::memcpy(&ka, old_row, 4);
        if (b < made_n)
            std::memcpy(&kb, made[b], 4);
        if (b >= made_n || (a < n && ka <= kb)) {
            std::memcpy(table + o++ * 0x30, old_row, 0x30);
            ++a;
        } else {
            std::memcpy(table + o++ * 0x30, made[b++], 0x30);
        }
    }
    const uint64_t table_at = reinterpret_cast<uint64_t>(table);
    const uint16_t counts[2] = {static_cast<uint16_t>(total), static_cast<uint16_t>(total)};
    const bool out = write_game(mgr + 0x110, &table_at, 8) && write_game(mgr + 0x118, counts, 4);
    g_launch_ui = out ? 1 : 2;
    std::snprintf(line, sizeof line, "fish-carry: launch items: %u display entries (%u -> %u rows), written %d",
                  static_cast<unsigned>(made_n), n, static_cast<unsigned>(total), out);
    g_game.log(!out, line);
}

uint64_t on_item_load(void* inv, void* a2, void* a3, void* desc)
{
    if (g_launch_items.load() == 0)
        launch_items("the save loader");
    return g_item_load_original(inv, a2, a3, desc);
}

void launch_items_start() noexcept
{
    const vise_status_t status =
        g_game.hook_at(kItemLoadRva, reinterpret_cast<void*>(&on_item_load),
                       reinterpret_cast<void**>(&g_item_load_original), kItemLoadStart, sizeof kItemLoadStart,
                       &g_item_load_hook);
    char line[160];
    std::snprintf(line, sizeof line, "fish-carry: launch items: save loader watch %s (status %d)",
                  status == VISE_OK ? "placed" : "not placed, the first tick makes the records", static_cast<int>(status));
    g_game.log(status != VISE_OK, line);
}

void launch_items_tick() noexcept
{
    if (g_launch_items.load() == 0)
        launch_items("the first tick");
    if (g_launch_said[0]) {
        g_game.log(g_launch_items.load() != 2, g_launch_said);
        g_launch_said[0] = '\0';
    }
    if (g_launch_items.load() == 2 && g_launch_outfits.load() == 0)
        launch_outfits();
    if (g_outfit_said[0]) {
        g_game.log(g_launch_outfits.load() != 1, g_outfit_said);
        g_outfit_said[0] = '\0';
    }
    // RESEARCH (pool watch): the game stopped itself after six hours of play when one of its
    // fixed pools had no free slot left (image+0x00D3BBEF, the pool at *(image+0x098F84A0),
    // 2026-12-24). Once a minute the number of slots in use (u32 at +0x10) goes to the log, to
    // see whether it climbs and with what. Remove with the crash watch.
    static uint64_t pool_said_at = 0;
    const uint64_t now_ms = GetTickCount64();
    if (now_ms - pool_said_at >= 60000) {
        pool_said_at = now_ms;
        uint64_t pool = 0;
        uint32_t used = 0, size = 0;
        uint64_t head = 0;
        if (read_game(g_game.base() + 0x098F84A0, &pool, 8) && pool != 0 && read_game(pool + 0x10, &used, 4) &&
            read_game(pool + 0x08, &size, 4) && read_game(pool + 0x20, &head, 8)) {
            char line[160];
            std::snprintf(line, sizeof line, "fish-carry: research: pool 98F84A0 in use %u, slot size %u, next free %06X",
                          used, size, static_cast<unsigned>(head & 0xFFFFFF));
            g_game.log(false, line);
        }
    }
    // the display entries, once the records are in; looked at again every few seconds in
    // case another mod's table copy left them out
    static int look = 0;
    if (g_launch_items.load() == 2 && g_launch_ui != 2 && ++look >= 150) {
        look = 0;
        uint64_t mgr = 0;
        if (g_launch_ui == 0 || (g_launch_ui_probe != 0 && read_game(g_game.base() + kItemManagerRva, &mgr, 8) &&
                                 mgr != 0 && !launch_ui_has(mgr, g_launch_ui_probe, nullptr)))
            launch_ui();
    }
}
#else
void launch_items_start() noexcept {}
void launch_items_tick() noexcept {}
#endif

// RESEARCH (crash watch): the game crashed on a load from the pause menu with this plugin's
// table entries in place (2026-12-21), with no trace of where. This writes every access
// violation the process raises to _research-logs/crash.txt as it happens: the faulting
// code (as an image offset), the address it touched, the registers, the callers, and
// whether any of them points into this plugin or into a block it gave the game. Reads only.
#ifdef _WIN32
std::atomic<int> g_crash_notes{0};
const char* crash_whose(uint64_t v, char* buf, std::size_t n) noexcept
{
    HMODULE me = nullptr;
    ::GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                         reinterpret_cast<LPCSTR>(&research_dir), &me);
    const uint64_t mine = reinterpret_cast<uint64_t>(me);
    if (mine && v >= mine && v < mine + 0x200000) {
        std::snprintf(buf, n, " [plugin+%llX]", static_cast<unsigned long long>(v - mine));
        return buf;
    }
    for (std::size_t i = 0; i < g_own_block_n; ++i)
        if (v >= g_own_blocks[i].at && v < g_own_blocks[i].at + g_own_blocks[i].size) {
            std::snprintf(buf, n, " [%s+%llX]", g_own_blocks[i].what,
                          static_cast<unsigned long long>(v - g_own_blocks[i].at));
            return buf;
        }
    buf[0] = '\0';
    return buf;
}
void crash_where(uint64_t v, char* buf, std::size_t n) noexcept
{
    HMODULE mod = nullptr;
    char name[MAX_PATH]{};
    if (::GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                             reinterpret_cast<LPCSTR>(v), &mod) && mod) {
        ::GetModuleFileNameA(mod, name, sizeof name - 1);
        const char* leaf = name;
        for (const char* c = name; *c; ++c)
            if (*c == '\\' || *c == '/') leaf = c + 1;
        std::snprintf(buf, n, "%s+%llX", leaf, static_cast<unsigned long long>(v - reinterpret_cast<uint64_t>(mod)));
    } else {
        std::snprintf(buf, n, "%llX", static_cast<unsigned long long>(v));
    }
}
LONG CALLBACK crash_note(EXCEPTION_POINTERS* info)
{
    if (!info || !info->ExceptionRecord || !info->ContextRecord)
        return EXCEPTION_CONTINUE_SEARCH;
    const EXCEPTION_RECORD& r = *info->ExceptionRecord;
    // every error-class code and the C++ throw code: the load crash of 2026-12-21 raised
    // none of the four codes this first looked for
    // 0x80000003 is the breakpoint the game stops itself with (the runner reported it)
    if ((r.ExceptionCode & 0xF0000000u) != 0xC0000000u && r.ExceptionCode != 0xE06D7363u &&
        r.ExceptionCode != 0x80000003u)
        return EXCEPTION_CONTINUE_SEARCH;
    if (g_crash_notes.fetch_add(1) >= 200)
        return EXCEPTION_CONTINUE_SEARCH;
    std::FILE* f = std::fopen((research_dir() + "\\crash.txt").c_str(), "ab");
    if (!f)
        return EXCEPTION_CONTINUE_SEARCH;
    const CONTEXT& c = *info->ContextRecord;
    char a[96], b[64];
    SYSTEMTIME now{};
    ::GetSystemTime(&now);
    crash_where(c.Rip, a, sizeof a);
    std::fprintf(f, "%02u:%02u:%02u.%03u UTC code %08lX at %s", now.wHour, now.wMinute, now.wSecond,
                 now.wMilliseconds, r.ExceptionCode, a);
    if (r.ExceptionCode == EXCEPTION_ACCESS_VIOLATION && r.NumberParameters >= 2) {
        const uint64_t addr = r.ExceptionInformation[1];
        std::fprintf(f, " %s %llX%s", r.ExceptionInformation[0] == 0 ? "read" : r.ExceptionInformation[0] == 1 ? "write" : "exec",
                     static_cast<unsigned long long>(addr), crash_whose(addr, b, sizeof b));
    }
    const uint64_t regs[] = {c.Rax, c.Rcx, c.Rdx, c.Rbx, c.Rsi, c.Rdi, c.R8, c.R9, c.R10, c.R11, c.R12, c.R13, c.R14, c.R15};
    const char* names[] = {"rax", "rcx", "rdx", "rbx", "rsi", "rdi", "r8", "r9", "r10", "r11", "r12", "r13", "r14", "r15"};
    std::fprintf(f, "\n  ");
    for (int i = 0; i < 14; ++i)
        std::fprintf(f, "%s %llX%s ", names[i], static_cast<unsigned long long>(regs[i]), crash_whose(regs[i], b, sizeof b));
    std::fprintf(f, "\n  stack:");
    // return addresses found on the stack: every value that points into a loaded module
    const uint64_t* sp = reinterpret_cast<const uint64_t*>(c.Rsp);
    int shown = 0;
    for (int i = 0; i < 400 && shown < 24; ++i) {
        uint64_t v = 0;
        if (!read_game(reinterpret_cast<uint64_t>(sp + i), &v, 8))
            break;
        HMODULE mod = nullptr;
        if (v > 0x10000 && ::GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                                               reinterpret_cast<LPCSTR>(v), &mod) && mod) {
            crash_where(v, a, sizeof a);
            std::fprintf(f, " %s", a);
            ++shown;
        } else if (crash_whose(v, b, sizeof b)[0]) {
            std::fprintf(f, " %llX%s", static_cast<unsigned long long>(v), b);
        }
    }
    std::fprintf(f, "\n");
    std::fclose(f);
    return EXCEPTION_CONTINUE_SEARCH;
}
// RESEARCH (exit watch): the load crash left no fault at all (2026-12-21, 0.0.24): the
// process simply ended. This notes who asks Windows to end the process, with the callers.
uint8_t g_exit_saved[12]{};
void* g_exit_fn = nullptr;
void stack_note(std::FILE* f, const uint64_t* sp, int count) noexcept
{
    char a[96], b[64];
    int shown = 0;
    for (int i = 0; i < count && shown < 32; ++i) {
        const uint64_t v = sp[i];
        HMODULE mod = nullptr;
        if (v > 0x10000 && ::GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                                               reinterpret_cast<LPCSTR>(v), &mod) && mod) {
            crash_where(v, a, sizeof a);
            std::fprintf(f, " %s", a);
            ++shown;
        } else if (crash_whose(v, b, sizeof b)[0]) {
            std::fprintf(f, " %llX%s", static_cast<unsigned long long>(v), b);
        }
    }
    std::fprintf(f, "\n");
}
LONG NTAPI exit_note(HANDLE process, LONG status)
{
    const bool self = process == nullptr || process == ::GetCurrentProcess() ||
                      ::GetProcessId(process) == ::GetCurrentProcessId();
    if (self) {
        if (std::FILE* f = std::fopen((research_dir() + "\\crash.txt").c_str(), "ab")) {
            SYSTEMTIME now{};
            ::GetSystemTime(&now);
            std::fprintf(f, "%02u:%02u:%02u.%03u UTC PROCESS END asked, status %08lX, thread %lu\n  callers:",
                         now.wHour, now.wMinute, now.wSecond, now.wMilliseconds, static_cast<unsigned long>(status),
                         ::GetCurrentThreadId());
            void* frames[40]{};
            const USHORT n = ::RtlCaptureStackBackTrace(0, 40, frames, nullptr);
            char a[96];
            for (USHORT i = 0; i < n; ++i) {
                crash_where(reinterpret_cast<uint64_t>(frames[i]), a, sizeof a);
                std::fprintf(f, " %s", a);
            }
            std::fprintf(f, "\n  stack:");
            uint64_t raw[600]{};
            volatile uint64_t here = 0;
            int got = 0;
            for (; got < 600; ++got)
                if (!read_game(reinterpret_cast<uint64_t>(&here) + 8ull * got, &raw[got], 8))
                    break;
            stack_note(f, raw, got);
            std::fclose(f);
        }
    }
    DWORD old = 0;
    ::VirtualProtect(g_exit_fn, sizeof g_exit_saved, PAGE_EXECUTE_READWRITE, &old);
    std::memcpy(g_exit_fn, g_exit_saved, sizeof g_exit_saved);
    ::VirtualProtect(g_exit_fn, sizeof g_exit_saved, old, &old);
    ::FlushInstructionCache(::GetCurrentProcess(), g_exit_fn, sizeof g_exit_saved);
    using Fn = LONG(NTAPI*)(HANDLE, LONG);
    return reinterpret_cast<Fn>(g_exit_fn)(process, status);
}
void exit_watch() noexcept
{
    HMODULE nt = ::GetModuleHandleA("ntdll.dll");
    g_exit_fn = nt ? reinterpret_cast<void*>(::GetProcAddress(nt, "NtTerminateProcess")) : nullptr;
    if (!g_exit_fn)
        return;
    std::memcpy(g_exit_saved, g_exit_fn, sizeof g_exit_saved);
    uint8_t jump[12] = {0x48, 0xB8, 0, 0, 0, 0, 0, 0, 0, 0, 0xFF, 0xE0}; // mov rax, imm64; jmp rax
    const uint64_t to = reinterpret_cast<uint64_t>(&exit_note);
    std::memcpy(jump + 2, &to, 8);
    DWORD old = 0;
    if (!::VirtualProtect(g_exit_fn, sizeof jump, PAGE_EXECUTE_READWRITE, &old)) {
        g_exit_fn = nullptr;
        return;
    }
    std::memcpy(g_exit_fn, jump, sizeof jump);
    ::VirtualProtect(g_exit_fn, sizeof jump, old, &old);
    ::FlushInstructionCache(::GetCurrentProcess(), g_exit_fn, sizeof jump);
}
// RESEARCH (alive watch): a second thread writes the time to alive.txt once a second, so the
// moment the process died is known to the second, and notes when the game's own tick has
// stood still for 5 s (a hang, or a loading screen), with what the tick thread was doing.
std::atomic<uint64_t> g_tick_at{0};
std::atomic<DWORD> g_tick_thread{0};
extern std::atomic<bool> g_trace_on;
DWORD WINAPI alive_watch(LPVOID)
{
    bool stalled = false;
    int notes = 0;
    for (;;) {
        ::Sleep(1000);
        SYSTEMTIME now{};
        ::GetSystemTime(&now);
        const uint64_t at = g_tick_at.load();
        const uint64_t quiet = at ? ::GetTickCount64() - at : 0;
        if (std::FILE* f = std::fopen((research_dir() + "\\alive.txt").c_str(), "wb")) {
            std::fprintf(f, "%02u:%02u:%02u UTC alive, tick quiet for %llu ms\n", now.wHour, now.wMinute, now.wSecond,
                         static_cast<unsigned long long>(quiet));
            std::fclose(f);
        }
        if (quiet < 5000) {
            if (stalled) {
                stalled = false;
                if (std::FILE* f = std::fopen((research_dir() + "\\crash.txt").c_str(), "ab")) {
                    std::fprintf(f, "%02u:%02u:%02u UTC tick running again\n", now.wHour, now.wMinute, now.wSecond);
                    std::fclose(f);
                }
            }
            continue;
        }
        if (stalled || notes >= 12)
            continue;
        stalled = true;
        ++notes;
        // copy the tick thread's registers and stack while it is held, write after it runs again
        CONTEXT c{};
        c.ContextFlags = CONTEXT_CONTROL | CONTEXT_INTEGER;
        static uint64_t raw[600];
        int got = 0;
        bool have = false;
        if (HANDLE t = ::OpenThread(THREAD_SUSPEND_RESUME | THREAD_GET_CONTEXT, FALSE, g_tick_thread.load())) {
            if (::SuspendThread(t) != static_cast<DWORD>(-1)) {
                have = ::GetThreadContext(t, &c) != 0;
                if (have)
                    for (; got < 600; ++got)
                        if (!read_game(c.Rsp + 8ull * got, &raw[got], 8))
                            break;
                ::ResumeThread(t);
            }
            ::CloseHandle(t);
        }
        if (std::FILE* f = std::fopen((research_dir() + "\\crash.txt").c_str(), "ab")) {
            char a[96];
            crash_where(c.Rip, a, sizeof a);
            std::fprintf(f, "%02u:%02u:%02u UTC TICK STOOD STILL 5 s; tick thread %s at %s\n  stack:", now.wHour,
                         now.wMinute, now.wSecond, have ? "is" : "could not be read", a);
            stack_note(f, raw, got);
            std::fclose(f);
        }
        // A stall while a Num 3 recording runs (2026-12-24: the game stood still half a second
        // into one, and its own watchdog ended it 30 s later): what every thread is doing, so
        // the one that holds the others up has a name. Copied while held, written afterwards;
        // nothing is allocated while a thread is held.
        if (g_trace_on.load()) {
            struct Held { DWORD id; uint64_t rip; int got; uint64_t raw[160]; };
            static Held held[192];
            static DWORD ids[192];
            int n = 0, m = 0;
            const DWORD me = ::GetCurrentThreadId(), pid = ::GetCurrentProcessId();
            if (HANDLE snap = ::CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0); snap != INVALID_HANDLE_VALUE) {
                THREADENTRY32 te{};
                te.dwSize = sizeof te;
                for (BOOL ok = ::Thread32First(snap, &te); ok && n < 192; ok = ::Thread32Next(snap, &te))
                    if (te.th32OwnerProcessID == pid && te.th32ThreadID != me)
                        ids[n++] = te.th32ThreadID;
                ::CloseHandle(snap);
            }
            for (int i = 0; i < n; ++i) {
                HANDLE t = ::OpenThread(THREAD_SUSPEND_RESUME | THREAD_GET_CONTEXT, FALSE, ids[i]);
                if (!t)
                    continue;
                if (::SuspendThread(t) != static_cast<DWORD>(-1)) {
                    CONTEXT tc{};
                    tc.ContextFlags = CONTEXT_CONTROL;
                    if (::GetThreadContext(t, &tc)) {
                        Held& h = held[m++];
                        h.id = ids[i];
                        h.rip = tc.Rip;
                        for (h.got = 0; h.got < 160; ++h.got)
                            if (!read_game(tc.Rsp + 8ull * h.got, &h.raw[h.got], 8))
                                break;
                    }
                    ::ResumeThread(t);
                }
                ::CloseHandle(t);
            }
            if (std::FILE* f = std::fopen((research_dir() + "\\crash.txt").c_str(), "ab")) {
                std::fprintf(f, "  a recording was running; %d of %d threads read\n", m, n);
                for (int i = 0; i < m; ++i) {
                    char a[96];
                    crash_where(held[i].rip, a, sizeof a);
                    std::fprintf(f, "  thread %lu at %s\n  stack:", static_cast<unsigned long>(held[i].id), a);
                    stack_note(f, held[i].raw, held[i].got);
                }
                std::fclose(f);
            }
        }
    }
}
void crash_watch() noexcept
{
    static bool on = false;
    if (on)
        return;
    on = true;
    if (std::FILE* f = std::fopen((research_dir() + "\\crash.txt").c_str(), "ab")) {
        SYSTEMTIME now{};
        ::GetSystemTime(&now);
        std::fprintf(f, "---- fish-carry %s, game image %llX, %04u-%02u-%02u %02u:%02u UTC\n", fishcarry::kVersion,
                     static_cast<unsigned long long>(g_game.base()), now.wYear, now.wMonth, now.wDay, now.wHour, now.wMinute);
        std::fclose(f);
    }
    ::AddVectoredExceptionHandler(1, &crash_note);
    exit_watch();
    ::CloseHandle(::CreateThread(nullptr, 0, &alive_watch, nullptr, 0, nullptr));
}
// at most 200 notes in any ten seconds of play, so that a game that raises such faults as
// a matter of course cannot use the allowance up before the one that matters
void crash_watch_tick(double dt) noexcept
{
#ifdef _WIN32
    g_tick_at.store(::GetTickCount64());
    g_tick_thread.store(::GetCurrentThreadId());
#endif
    static double left = 10.0;
    left -= dt;
    if (left <= 0) {
        left = 10.0;
        g_crash_notes.store(0);
    }
}
#else
void crash_watch() noexcept {}
void crash_watch_tick(double) noexcept {}
#endif

void restore_body_row(const TraceEvent& e, std::FILE* out) noexcept;
void trace_live_tick() noexcept
{
    if (!g_trace_live || !g_trace_live_buf || !g_trace.snapshot_recent)
        return;
    const uint32_t got = g_trace.snapshot_recent(g_trace.ctx, g_trace_live_buf, kTraceLiveRows);
    uint64_t newest = g_trace_live_seq;
    for (uint32_t i = 0; i < got && i < kTraceLiveRows; ++i) {
        const TraceEvent& e = g_trace_live_buf[i];
        if (e.seq <= g_trace_live_seq)
            continue;
        if (e.seq > newest)
            newest = e.seq;
        char nm[97]{};
        std::memcpy(nm, e.name, 96);
        for (char& ch : nm)
            if (ch == '"' || ch == '\\' || (ch != 0 && static_cast<unsigned char>(ch) < 0x20))
                ch = '?';
        std::fprintf(g_trace_live,
                     "{\"seq\":%llu,\"us\":%llu,\"name\":\"%s\",\"hash\":\"%016llX\",\"n\":%u,"
                     "\"args\":[\"%016llX\",\"%016llX\",\"%016llX\",\"%016llX\"],\"result\":\"%016llX\"}\n",
                     static_cast<unsigned long long>(e.seq), static_cast<unsigned long long>(e.timestamp_us),
                     nm, static_cast<unsigned long long>(e.hash), e.arg_count,
                     static_cast<unsigned long long>(e.args[0]), static_cast<unsigned long long>(e.args[1]),
                     static_cast<unsigned long long>(e.args[2]), static_cast<unsigned long long>(e.args[3]),
                     static_cast<unsigned long long>(e.result));
        restore_body_row(e, g_trace_live);
        ++g_trace_live_rows;
    }
    g_trace_live_seq = newest;
    std::fflush(g_trace_live); // a stall or a stop of the game loses nothing already seen
}

void trace_live_stop() noexcept
{
    trace_live_tick();
    if (g_trace_live)
        std::fclose(g_trace_live);
    g_trace_live = nullptr;
}

bool trace_ready() noexcept
{
#ifdef _WIN32
    if (g_trace.set_enabled)
        return true;
    const HMODULE core = ::GetModuleHandleA("vise_core.dll");
    using Bridge = int VISE_CALL(void*, uint32_t);
    auto* bridge = core ? reinterpret_cast<Bridge*>(reinterpret_cast<void*>(
                              ::GetProcAddress(core, "vise_core_get_native_tracer_bridge")))
                        : nullptr;
    TraceApi api{};
    if (!bridge || !bridge(&api, sizeof api) || api.version != 1 || api.size < sizeof api ||
        !api.set_enabled || !api.snapshot_summary) {
        g_game.log(true, "fish-carry: trace: this VISE has no native tracer to drive");
        return false;
    }
    g_trace = api;
    return true;
#else
    return false;
#endif
}

// Which run of the game this is: the moment the game's process was started, as one number.
// The script keeps it in its save; a save read back under another number was written before
// the game was restarted (every vehicle handle in it names nothing now).
vise_handle_t g_session_event{};
void VISE_CALL on_session(void*, vise_str_view_t, vise_str_view_t)
{
    FILETIME made{}, gone{}, kernel{}, user{};
    if (!GetProcessTimes(GetCurrentProcess(), &made, &gone, &kernel, &user)) return;
    const unsigned long long at = (static_cast<unsigned long long>(made.dwHighDateTime) << 32) | made.dwLowDateTime;
    char json[64];
    std::snprintf(json, sizeof json, "{\"started\":\"%llu\"}", at);
    g_game.emit("reel_leonida.fish_carry.session_is", json);
}

// RESEARCH (restore watch). When a vehicle with stored animals comes back after a restart, the
// game makes each body again: it asks for the item's outfit, asks for the outfit of the model,
// makes the ped, and deletes it when the vehicle has gone meanwhile. For a stored fish no
// body comes back (2026-12-23). From the first tick of a launch this records only those few
// natives (an allow list: every other call is turned away before the tracer's costly part),
// for five minutes or until a Num 3 recording takes over, into
// _research-logs/trace-restore.jsonl.
// The bodies the game makes while the restore watch runs. `_CREATE_PED_OUTFIT` answers with a
// small work record whose +0x20 holds the 16-byte handle of the body once it is made (read in
// the game's own vehicle storage script). Each body is then looked up every tick, read only,
// so the log says how long it lived and which recorded call came just before it went.
struct RestoreBody {
    uint64_t work = 0, model = 0, handle[2]{}, made_seq = 0;
    double age = 0;
    int state = 0; // 0 waiting for the handle, 1 there, 2 gone or never seen
    uint8_t last[0x60]{};
    int dumps = 0;
};
RestoreBody g_restore_bodies[16];
unsigned g_restore_body_n = 0;
int g_restore_watch = 0; // 0 not begun, 1 running, 2 over

void restore_body_row(const TraceEvent& e, std::FILE* out) noexcept
{
    if (g_restore_watch != 1)
        return;
    char nm[97]{};
    std::memcpy(nm, e.name, 96);
    if (std::strstr(nm, "_CREATE_PED_OUTFIT")) {
        if (g_restore_body_n < 16) {
            RestoreBody& b = g_restore_bodies[g_restore_body_n++];
            b = RestoreBody{};
            b.work = e.result;
            b.model = e.args[0];
            b.made_seq = e.seq;
        }
        return;
    }
    if (out && (std::strstr(nm, "DELETE_") || std::strstr(nm, "NO_LONGER_NEEDED"))) {
        // These take the address of a handle. What stands there now (the game clears it once
        // the entity is deleted, so zeros are expected for a delete that went through).
        uint64_t h[2]{};
        const bool ok = read_game(e.args[0], h, sizeof h);
        std::fprintf(out, "{\"note\":\"at_arg0\",\"seq\":%llu,\"read\":%s,\"lo\":\"%016llX\",\"hi\":\"%016llX\"}\n",
                     static_cast<unsigned long long>(e.seq), ok ? "true" : "false",
                     static_cast<unsigned long long>(h[0]), static_cast<unsigned long long>(h[1]));
    }
}

void restore_body_tick(double dt) noexcept
{
    if (g_restore_body_n == 0)
        return;
    using FromHandle = void* (*)(const uint64_t*);
    const auto from_handle = reinterpret_cast<FromHandle>(
        game_function(g_game.base(), fishcarry::kPedFromHandleRva, fishcarry::kPedFromHandleStart));
    if (!from_handle)
        return;
    char line[400];
    for (unsigned i = 0; i < g_restore_body_n; ++i) {
        RestoreBody& b = g_restore_bodies[i];
        if (b.state == 2)
            continue;
        b.age += dt;
        if (b.state == 0) {
            uint64_t h[2]{};
            uint8_t probe[0x40];
            void* ped = nullptr;
            // Where the handle stands in the work record is not known (+0x20 read zeros for
            // every body on 2026-12-24), so the record is written out whenever it changes and
            // every 16-byte pair shaped like a ped handle (wide low half, small high half) is
            // looked up; one another body already has is an older body's.
            uint8_t rec[0x60]{};
            if (read_game(b.work, rec, sizeof rec)) {
                if (b.dumps < 6 && std::memcmp(rec, b.last, sizeof rec) != 0) {
                    std::memcpy(b.last, rec, sizeof rec);
                    ++b.dumps;
                    char hex[sizeof rec * 2 + 1];
                    for (unsigned k = 0; k < sizeof rec; ++k)
                        std::snprintf(hex + k * 2, 3, "%02X", rec[k]);
                    std::snprintf(line, sizeof line, "fish-carry: research: restore body #%u work record at %.2f s: %s", i, b.age, hex);
                    g_game.log(false, line);
                }
                for (unsigned off = 0; off + 16 <= sizeof rec && !ped; off += 8) {
                    std::memcpy(h, rec + off, 16);
                    if ((h[0] >> 48) == 0 || h[1] == 0 || (h[1] >> 52) != 0)
                        continue;
                    bool taken = false;
                    for (unsigned k = 0; k < g_restore_body_n; ++k)
                        if (k != i && g_restore_bodies[k].handle[0] == h[0] && g_restore_bodies[k].handle[1] == h[1])
                            taken = true;
                    if (!taken)
                        ped = from_handle(h);
                }
            }
            if (ped && read_game(reinterpret_cast<uint64_t>(ped), probe, sizeof probe)) {
                b.handle[0] = h[0];
                b.handle[1] = h[1];
                b.state = 1;
                std::snprintf(line, sizeof line,
                              "fish-carry: research: restore body #%u model %016llX made (call %llu): handle %016llX %016llX after %.2f s",
                              i, static_cast<unsigned long long>(b.model),
                              static_cast<unsigned long long>(b.made_seq),
                              static_cast<unsigned long long>(h[0]), static_cast<unsigned long long>(h[1]), b.age);
                g_game.log(false, line);
            } else if (b.age > 6.0) {
                b.state = 2;
                std::snprintf(line, sizeof line,
                              "fish-carry: research: restore body #%u model %016llX (call %llu): no body seen in 6 s, work record held %016llX %016llX",
                              i, static_cast<unsigned long long>(b.model),
                              static_cast<unsigned long long>(b.made_seq),
                              static_cast<unsigned long long>(h[0]), static_cast<unsigned long long>(h[1]));
                g_game.log(true, line);
            }
            continue;
        }
        if (!from_handle(b.handle)) {
            b.state = 2;
            std::snprintf(line, sizeof line,
                          "fish-carry: research: restore body #%u model %016llX GONE %.2f s after it was made; last recorded call %llu",
                          i, static_cast<unsigned long long>(b.model), b.age,
                          static_cast<unsigned long long>(g_trace_live_seq));
            g_game.log(true, line);
        }
    }
}
double g_restore_left = 300.0;
void restore_watch_tick(double dt) noexcept
{
#ifdef _WIN32
    if (g_restore_watch == 2)
        return;
    if (g_restore_watch == 0) {
        g_restore_watch = 2;
        if (!trace_ready())
            return;
        static const uint64_t take[] = {
        0x2D409706ACA59955ull, 0xC4A66B60B1AB2291ull, 0xFE3B247C095DE5E5ull, 0x01905CE10F8F2159ull,
        0xB50C7619AE6B8700ull, 0xC3A8018F37C83A00ull, 0x84FAC91ED5FE7B56ull, 0x28E82D6395957260ull,
        0x96E960A6566F49B5ull, 0x99AD1AF85893C271ull, 0x7CB2C44217AD78A0ull, 0x28C06A9D385C0DAEull,
        0xA490361132B4E30Aull, 0xE8D8030504D180D3ull, 0x445E49C55E96BD9Eull, 0x191BF9A5317725A0ull,
        0xAFA09F8BEEEE7FB7ull, 0x9FB536C1F4096ED3ull, 0x279EBA5C6B88DD2Full, 0xF58B6C49DED21EFBull,
        0xC876053467457493ull, 0x0E21C2761D0FB0EBull, 0xEC3033DE5262205Eull, 0x8213FCAC2369AA2Bull,
        0x10C356DB91BC37FEull, 0x6D33F1CC8C1FB6A6ull, 0xFCB8DFE9665755DBull, 0x702229C7017811F7ull,
        0x3E3C457F9E0D201Bull, 0x01668BE528FB3042ull, 0xB31A695CA55825E5ull, 0x8D7FC24751107432ull,
        0x73D9CF64D8561193ull, 0x24B7F84B4D189D25ull, 0x015459341C6A1F83ull, 0xE046A2B252AF148Full,
        0xE9714D059B583460ull, 0xE5F19E66941F1B31ull, 0xD91AA37E72B91618ull, 0x115D54F1C14FDA93ull,
        0xF3C87E2F9F2FF6B1ull, 0x3917CCB414B4228Dull, 0xAAB1DA038E5C18C0ull, 0xF5232E6708E87849ull,
        0x0D705C30D6E46F42ull, 0xAC4EF8F92E5C040Cull, 0x9E4F889A82485E21ull, 0xF2713A2FA9ED06ECull,
        0xA70D7ED4A603BE28ull, 0x18BF4B8DCC2DA693ull, 0xD6F4C201E1AFE58Eull, 0xC564DBE7301F124Cull,
        0xBCDD1890C94DD6E5ull, 0x93CA7214A2F6FBF2ull, 0xF035151831499B64ull, 0x12E2F421D207632Dull,
        0x047A20AA90AD25A6ull, 0x5DEA1F1A979DE4FBull, 0xF33E27C8D1F03DC0ull, 0x07B8F9CD43E93C89ull,
        0xE06C2F161AC98A65ull, 0x0EDEAC7A7A8ED961ull, 0xC3A8018F37C83A00ull, 0x84FAC91ED5FE7B56ull,
        0x066C9A3A33F10EBFull, 0x42E65B68B32C7387ull, 0x18DF83E9A16B15F6ull, 0xE9D4698BB68E2D07ull,
        0xC9AB631CDA6A22BDull,
        };
        g_trace.set_enabled(g_trace.ctx, 0);
        g_trace.clear_filters(g_trace.ctx);
        for (const uint64_t h : take)
            g_trace.add_allow(g_trace.ctx, h);
        g_trace.set_flags(g_trace.ctx, 0, 1, 0, 0);
        g_trace.clear_records(g_trace.ctx);
        trace_live_stop();
        if (!g_trace_live_buf)
            g_trace_live_buf = static_cast<TraceEvent*>(::VirtualAlloc(
                nullptr, sizeof(TraceEvent) * kTraceLiveRows, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE));
        g_trace_live_seq = 0;
        g_trace_live_rows = 0;
        g_trace_live = std::fopen((research_dir() + "\\trace-restore.jsonl").c_str(), "wb");
        g_trace.set_enabled(g_trace.ctx, 1);
        g_restore_watch = 1;
        g_game.log(false, "fish-carry: research: restore watch on (outfit, make and delete ped natives, 5 minutes)");
        return;
    }
    restore_body_tick(dt);
    g_restore_left -= dt;
    if (g_restore_left > 0)
        return;
    for (unsigned i = 0; i < g_restore_body_n; ++i)
        if (g_restore_bodies[i].state == 1) {
            char still[160];
            std::snprintf(still, sizeof still, "fish-carry: research: restore body #%u model %016llX still there at the end of the watch",
                          i, static_cast<unsigned long long>(g_restore_bodies[i].model));
            g_game.log(false, still);
        }
    g_restore_watch = 2;
    g_trace.set_enabled(g_trace.ctx, 0);
    g_trace.clear_filters(g_trace.ctx);
    char line[160];
    std::snprintf(line, sizeof line, "fish-carry: research: restore watch over, %llu calls in trace-restore.jsonl",
                  static_cast<unsigned long long>(g_trace_live_rows));
    trace_live_stop();
    g_game.log(false, line);
#else
    (void)dt;
#endif
}

void VISE_CALL on_trace(void*, vise_str_view_t, vise_str_view_t payload)
{
#ifdef _WIN32
    // The text may arrive wrapped (quotes): keep only the letters, digits, spaces and dashes.
    std::string text;
    for (std::size_t i = 0; payload.data && i < payload.len && i < 96; ++i) {
        const char ch = payload.data[i];
        if ((ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9') || ch == '-' || (ch == ' ' && !text.empty()))
            text += ch;
    }
    if (!trace_ready())
        return;
    char line[256];
    if (text == "start") {
        g_restore_watch = 2; // a recording takes the tracer over from the restore watch
        // Natives the game calls every frame (60+ times in a 25 s recording on 2026-12-21,
        // none of them inventory, item or HUD calls) are left out, so that the 4096 calls the
        // tracer keeps in order reach back seconds, not one.
        static const uint64_t skip[] = {
            0x433592D1FAC6828Full, 0x4449261FC4102397ull, 0x5E0BCBEB228DF00Bull, 0x41BD4E31917C5AEFull,
            0xAE4D2A87E110B846ull, 0x6471F11FF69D8A77ull, 0x7640533B8ABF1655ull, 0xD1F0E9882BD42914ull,
            0xE3C343F66DED7D96ull, 0x6C660BB25792A0F9ull, 0x25FF7C675A285834ull, 0x1CF8044161B109EAull,
            0xEF69383F9A5F5FECull, 0x35AC71F2B30D834Bull, 0xABF30063C8C9F685ull, 0xC8A929793818F6BFull,
            0x53DA6DDBC0DADAA4ull, 0x26A8372BB81C7A4Full, 0xD0D3FDB70A5FEE95ull, 0xFE9AEBD6F9FD3B0Eull,
            0xCFF4391AEED220A9ull, 0x20D007B80AB8D37Full, 0xA05C61368D6F8DCAull, 0x6DEF2C9A2589560Cull,
            0xB228F1A9A107367Full, 0x7736AFC7CCE82124ull, 0xD619914E19AA62DDull, 0x9351E011CE38F58Eull,
            0x582C0998B0981713ull, 0x6C00D67ECAB9054Dull, 0x2DFE46C8D8A0DAA1ull, 0x2E7315027B8AAD03ull,
            0x6E175F50E7EE34E6ull, 0x210599E39B0BDC4Bull, 0x69186B2E7BEB8A53ull, 0xA9FF9AF6F33C92BEull,
            0xBD108B2F2E5D5F55ull, 0xEEBC537984918413ull, 0xB89853B7B9903B39ull, 0xFC796020E2D4594Full,
            0x27059BE8B91651C9ull, 0x57CD9BE02CC675FCull, 0x8EF2A9CC2B86553Bull, 0xF6740262543ACD06ull,
            0x0E3B205C046D5EFDull, 0x1D0555307B605F8Aull, 0xA7E3A4AAB81B1688ull, 0xB43C52820BB931FCull,
            0xE2DA35F466854298ull, 0x594E7932095759ADull, 0x996762451A138FFAull, 0x8B7745B99260A055ull,
            0x48F1C0CF13BC3D00ull, 0x4EF42D5028285F5Full, 0x9959D871B7A60E03ull, 0xDA47D31E9BE29968ull,
            0x7D27C5CF626B8C34ull, 0xE391F2AC5DB3E2CBull, 0x153112DE9E89808Cull, 0x9410969FAAADA3CBull,
            0xE5D157829F6B52FEull, 0xEDFEB46DCCEAAF4Dull, 0x21B255C247FD2A6Aull, 0x3893EDB145357016ull,
            0x4CA90C91B5999C20ull, 0x9AD9ECF1F2C77EEDull, 0x6FBAC3921B05138Full, 0xC7E07B7D44331FF4ull,
            0x1BAF6545A8D34CFDull, 0x2D6C7D8A73506B74ull, 0x3A50DE2EA1CAA9DDull, 0x46FD9602CCD0A14Eull,
            0xEADD6B39D749F8B8ull, 0xF9B42C6F01A39E88ull, 0xFC24FC11F934CD75ull, 0x25AB2756110D7FD8ull,
            0xE81CA5834180DDABull, 0x5342057DE5A227FDull, 0x455AEFACDC8EA909ull, 0xDEFC528DB7C473ABull,
            0x3D4E6E6637D30DF7ull, 0x3ABB7F5A20D02869ull, 0x47DC2440B1E9DDCEull, 0x484E801B01B4B2DFull,
            0x73B5B7451EC9235Dull, 0x86154E53D2BB1703ull, 0x9D4A0F7F49EFE541ull, 0xBF3452B158BC08F6ull,
            0xE152AEA6B1DF64D3ull, 0x5C5835CC943D0D9Bull, 0xE220C2324E227F3Cull, 0xE6BEECFBD2FD1986ull,
            0x030EFF3E882056A7ull, 0x4566E7F729CA9638ull, 0xED1BC94D87027417ull, 0x9C3A7C8B37E7C516ull,
            0xC4B8BF0E06733F78ull, 0x6BB683FC651CCE47ull, 0xC2AFEF69CD5E1C47ull, 0xC50B713D7C403882ull,
            0xD27A19DCD53DA5DBull,
            // The look-ups a shop screen makes by the thousand each second (inventory and item
            // table reads; 2026-12-24, the gun counter: 89867 calls in one recording, nine in
            // ten of them these). Each call the tracer takes costs the game close to a
            // millisecond, so with these in, the screen ran at one frame a second.
            0x0AAC99DD4E228B5Eull, 0x2E5B68EBD9A750A6ull, 0x3B546F7668FF1710ull, 0x3BCD389ECE902BE9ull,
            0x3D4A679EFA8D90BCull, 0x4C1CEDAD1A068D83ull, 0x4DA0A53541FEDA8Eull, 0x4FC0409EFDA5E4E0ull,
            0x516AB3462C14431Dull, 0x59AA21A0E6CDE74Eull, 0x60C53ABAFCC11B47ull, 0x6D2FBEBBFE02252Cull,
            0x75D7EF05B2C9D30Bull, 0x77CCC02E92A2AE4Eull, 0x816B3FF0E9A2B799ull, 0x81850B13F1D13E85ull,
            0x8654F3B7B14C8554ull, 0x8DF3D1BE78AF0965ull, 0x966C9177B27F5C85ull, 0x985DA88A988D57C3ull,
            0x989C88F1B5DBE932ull, 0xA30CCB4C6C838EE9ull, 0xA827E8BD9BAD4E2Cull, 0xCB42F8FF25FC62F2ull,
            0xCEE738C70BBAD317ull, 0xD4C7C4BB3265B7A0ull, 0xD60FBEFE15804600ull, 0xDD3CEDB4D0457EDDull,
            0xDFD713058BEEB473ull, 0xE7A37576779202C1ull, 0xFFE079C8E451C6C2ull,
        };
        const std::size_t skips = sizeof skip / sizeof skip[0];
        g_trace.set_enabled(g_trace.ctx, 0);
        g_trace.clear_filters(g_trace.ctx);
        for (std::size_t i = 0; i < skips; ++i)
            g_trace.add_block(g_trace.ctx, skip[i]);
        g_trace.set_flags(g_trace.ctx, 0, 1, 0, 0); // every game native, not the mods' own
        g_trace.clear_records(g_trace.ctx);
        trace_live_stop();
        if (!g_trace_live_buf)
            g_trace_live_buf = static_cast<TraceEvent*>(::VirtualAlloc(
                nullptr, sizeof(TraceEvent) * kTraceLiveRows, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE));
        g_trace_live_seq = 0;
        g_trace_live_rows = 0;
        g_trace_live = std::fopen((research_dir() + "\\trace-live.jsonl").c_str(), "wb");
        g_trace_on.store(true);
        g_trace.set_enabled(g_trace.ctx, 1);
        TraceStats st{};
        g_trace.stats(g_trace.ctx, &st);
        std::snprintf(line, sizeof line, "fish-carry: trace started (on %u, game hook %u, %u natives left out)",
                      st.enabled, st.game_hook_active, static_cast<unsigned>(skips));
        g_game.log(false, line);
        return;
    }
    if (text.rfind("stop ", 0) != 0 || text.size() < 6) {
        g_game.log(true, "fish-carry: trace needs \"start\" or \"stop <name>\"");
        return;
    }
    std::string name = text.substr(5);
    for (char& ch : name)
        if (!((ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9') || ch == '-'))
            ch = '-';
    g_trace.set_enabled(g_trace.ctx, 0);
    trace_live_stop();
    g_trace_on.store(false);
    TraceStats st{};
    g_trace.stats(g_trace.ctx, &st);
    const std::string dir = research_dir();
    const std::string summary_path = dir + "\\trace-" + name + ".txt";
    const std::string recent_path = dir + "\\trace-" + name + "-recent.jsonl";
    constexpr uint32_t kRows = 8192;
    auto* rows = static_cast<TraceSummary*>(
        ::VirtualAlloc(nullptr, sizeof(TraceSummary) * kRows, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE));
    uint32_t got = 0, wrote = 0;
    if (rows) {
        got = g_trace.snapshot_summary(g_trace.ctx, rows, kRows);
        if (std::FILE* f = std::fopen(summary_path.c_str(), "wb")) {
            for (uint32_t i = 0; i < got && i < kRows; ++i) {
                const TraceSummary& r = rows[i];
                char nm[97]{};
                std::memcpy(nm, r.name, 96);
                std::fprintf(f, "%016llX %8llu args %u %016llX %016llX %016llX %016llX -> %016llX %s\n",
                             static_cast<unsigned long long>(r.hash),
                             static_cast<unsigned long long>(r.hit_count), r.arg_count,
                             static_cast<unsigned long long>(r.last_args[0]),
                             static_cast<unsigned long long>(r.last_args[1]),
                             static_cast<unsigned long long>(r.last_args[2]),
                             static_cast<unsigned long long>(r.last_args[3]),
                             static_cast<unsigned long long>(r.last_result), nm);
                ++wrote;
            }
            std::fclose(f);
        }
        ::VirtualFree(rows, 0, MEM_RELEASE);
    }
    const vise_status_t dumped = g_trace.dump_to_file(g_trace.ctx, recent_path.c_str(), 1);
    std::snprintf(line, sizeof line,
                  "fish-carry: trace stopped: %llu calls (%llu in order in trace-live.jsonl), %llu natives, %u rows written to trace-%s.txt, recent calls %s",
                  static_cast<unsigned long long>(st.total_hits),
                  static_cast<unsigned long long>(g_trace_live_rows),
                  static_cast<unsigned long long>(st.unique_hashes), wrote, name.c_str(),
                  vise_status_name(dumped));
    g_game.log(wrote == 0, line);
#else
    (void)payload;
#endif
}

// RESEARCH (loot_like). The game's trunk script asks MISC::_CHECK_LOOT_TABLE_FOR_ENTITY
// (impl image+0x03EB8AA0) what a carried animal becomes when stowed. That native looks the
// model up (image+0x000BF810: model key -> the game's record of that model), reads the key
// of the model's loot table at +0x68 and asks the loot manager (*(image+0x099A9F98)) for it.
// The iguana's key leads to a table whose leaves are its carcass items; a fish has a key of
// its own that is in no map of the manager, so a stowed fish gets no item and no list row.
// This adds an entry for each fish key to the map that holds the animal's, pointing at the
// ANIMAL's rows (a proof: a stowed fish should then become the animal's carcass item), and
// takes the entries out again when the plugin stops.
// Manager: +0 pointer to extra maps (0x18 each), +8 u16 count, +0x10 the base map.
// Map: +8 u32 group count (a power of two), +0xC u32 entries, +0x10 pointer to groups.
// Group (0x290): 16 control bytes (key & 0x7F; top bit set = free) then 16 slots of 0x28.
// Slot: +0 u32 key, +0x10 rows, +0x18 u16 row count, +0x20 mode, +0x24 flags.
// Payload "0x<animal model> 0x<fish model> ...".
constexpr uint64_t kModelLookupRva = 0x000BF810;
constexpr uint8_t kModelLookupStart[] = {0x56, 0x57, 0x55, 0x53, 0x48, 0x85, 0xC9, 0x74, 0x4B};
constexpr uint64_t kLootKeyAt = 0x68;
constexpr uint64_t kLootManagerRva = 0x099A9F98;
constexpr uint64_t kLootGroup = 0x290;
constexpr uint64_t kLootSlot = 0x28;
using ModelLookupFn = void*(uint64_t model, uint32_t* out_index, bool any);
struct LootAdd {
    uint64_t control;
    uint64_t slot;
    uint64_t count;
    uint8_t was;
    uint32_t key;        // the fish's loot key
    uint32_t beside;     // the animal's key: the map that holds it is this entry's home
    uint8_t bytes[0x28]; // the slot as written, to write again after the game rebuilds its maps
};
LootAdd g_loot_adds[160];
std::size_t g_loot_added = 0;

struct LootMap {
    uint64_t at = 0;
    uint32_t groups_n = 0;
    uint32_t entries = 0;
    uint64_t groups = 0;
};

bool loot_map(uint64_t at, LootMap& map) noexcept
{
    uint8_t head[0x18]{};
    if (!read_game(at, head, sizeof head))
        return false;
    map.at = at;
    std::memcpy(&map.groups_n, head + 8, 4);
    std::memcpy(&map.entries, head + 0xC, 4);
    std::memcpy(&map.groups, head + 0x10, 8);
    return map.groups_n != 0 && (map.groups_n & (map.groups_n - 1)) == 0 && map.groups_n <= 0x10000 &&
           map.groups != 0;
}

// The slot of `key`, or 0. When it is absent and `free_control` is given, that receives the
// address of the control byte the game's own insert would take (first free one on the way).
uint64_t loot_find(const LootMap& map, uint32_t key, uint64_t* free_control) noexcept
{
    static uint8_t group[kLootGroup];
    uint32_t g = (key >> 7) & (map.groups_n - 1);
    for (uint32_t n = 0; n < map.groups_n; ++n) {
        const uint64_t at = map.groups + static_cast<uint64_t>(g) * kLootGroup;
        if (!read_game(at, group, sizeof group))
            return 0;
        int free_at = -1;
        for (int i = 0; i < 16; ++i) {
            uint32_t have = 0;
            std::memcpy(&have, group + 0x10 + i * kLootSlot, 4);
            if (group[i] == (key & 0x7F) && have == key)
                return at + 0x10 + i * kLootSlot;
            if ((group[i] & 0x80) != 0 && free_at < 0)
                free_at = i;
        }
        if (free_at >= 0) {
            if (free_control)
                *free_control = at + static_cast<uint64_t>(free_at);
            return 0;
        }
        g = (g + 1) & (map.groups_n - 1);
    }
    return 0;
}

void VISE_CALL on_loot_like(void*, vise_str_view_t, vise_str_view_t payload)
{
#ifdef _WIN32
    static uint64_t models[84];
    std::size_t given = 0;
    if (payload.data && payload.len <= 4096)
        given = fishcarry::parse_hex({payload.data, payload.len}, models, 84);
    const uint64_t base = g_game.base();
    uint8_t start[sizeof kModelLookupStart]{};
    if (given < 2 || base == 0 || !read_game(base + kModelLookupRva, start, sizeof start) ||
        std::memcmp(start, kModelLookupStart, sizeof start) != 0) {
        g_game.log(true, "fish-carry: loot_like needs \"0x<animal> 0x<fish> ...\" on the known game build");
        return;
    }
    auto* lookup = reinterpret_cast<ModelLookupFn*>(base + kModelLookupRva);
    char line[240];
    const uint64_t animal = reinterpret_cast<uint64_t>(lookup(models[0], nullptr, false));
    uint32_t key = 0;
    uint64_t manager = 0;
    uint8_t head[0x10]{};
    if (animal == 0 || !read_game(animal + kLootKeyAt, &key, 4) || key == 0 ||
        !read_game(base + kLootManagerRva, &manager, 8) || manager == 0 ||
        !read_game(manager, head, sizeof head)) {
        std::snprintf(line, sizeof line, "fish-carry: loot_like: animal record 0x%llX key 0x%08X manager 0x%llX: cannot go on",
                      static_cast<unsigned long long>(animal), key, static_cast<unsigned long long>(manager));
        g_game.log(true, line);
        return;
    }
    // every map of the manager: the base one, then the extra ones
    static LootMap maps[17];
    std::size_t maps_n = 0;
    uint64_t extra = 0;
    uint16_t extra_n = 0;
    std::memcpy(&extra, head, 8);
    std::memcpy(&extra_n, head + 8, 2);
    if (loot_map(manager + 0x10, maps[maps_n]))
        ++maps_n;
    for (uint16_t i = 0; i < extra_n && i < 16; ++i)
        if (loot_map(extra + i * 0x18ull, maps[maps_n]))
            ++maps_n;
    int home = -1;
    uint64_t animal_slot = 0;
    for (std::size_t m = 0; m < maps_n && home < 0; ++m) {
        animal_slot = loot_find(maps[m], key, nullptr);
        if (animal_slot != 0)
            home = static_cast<int>(m);
    }
    uint8_t slot[kLootSlot]{};
    if (home < 0 || !read_game(animal_slot, slot, sizeof slot)) {
        std::snprintf(line, sizeof line, "fish-carry: loot_like: the animal's key 0x%08X is in none of %u maps",
                      key, static_cast<unsigned>(maps_n));
        g_game.log(true, line);
        return;
    }
    unsigned found = 0, had = 0, blank = 0, added = 0, failed = 0;
    for (std::size_t i = 1; i < given; ++i) {
        const uint64_t fish = reinterpret_cast<uint64_t>(lookup(models[i], nullptr, false));
        uint32_t fkey = 0;
        if (fish == 0 || fish == animal || !read_game(fish + kLootKeyAt, &fkey, 4))
            continue;
        ++found;
        if (fkey == 0) {
            ++blank;
            continue;
        }
        bool known = false;
        for (std::size_t m = 0; m < maps_n && !known; ++m)
            known = loot_find(maps[m], fkey, nullptr) != 0;
        if (known) {
            ++had;
            continue;
        }
        LootMap& map = maps[home];
        uint64_t control = 0;
        // leave the map at least a quarter free: the game's own inserts must never be the
        // ones to find it full
        if (g_loot_added >= 160 || map.entries + 1 > map.groups_n * 12 ||
            loot_find(map, fkey, &control) != 0 || control == 0) {
            ++failed;
            continue;
        }
        const uint64_t group = control - ((control - map.groups) % kLootGroup);
        const uint64_t at = group + 0x10 + (control - group) * kLootSlot;
        uint8_t was = 0;
        uint8_t mine[kLootSlot];
        std::memcpy(mine, slot, sizeof mine);
        std::memcpy(mine, &fkey, 4);
        // capacity 0: these rows are the animal's, the game must not free them a second
        // time when it destroys the map (see loot_tick)
        std::memset(mine + 0x1A, 0, 2);
        const uint8_t mark = static_cast<uint8_t>(fkey & 0x7F);
        const uint32_t entries = map.entries + 1;
        // slot first, control byte last: a lookup only sees the slot once it is whole
        if (!read_game(control, &was, 1) || (was & 0x80) == 0 || !write_game(at, mine, sizeof mine) ||
            !write_game(control, &mark, 1)) {
            ++failed;
            continue;
        }
        write_game(map.at + 0xC, &entries, 4);
        map.entries = entries;
        g_loot_adds[g_loot_added] = {control, at, map.at + 0xC, was, fkey, key, {}};
        std::memcpy(g_loot_adds[g_loot_added++].bytes, mine, sizeof mine);
        ++added;
    }
    std::snprintf(line, sizeof line,
                  "fish-carry: loot_like: animal key 0x%08X in map %d of %u (%u entries, %u groups); %u of %u fish records found: "
                  "%u given the animal's table, %u already had one, %u have no key, %u failed",
                  key, home, static_cast<unsigned>(maps_n), maps[home].entries, maps[home].groups_n, found,
                  static_cast<unsigned>(given - 1), added, had, blank, failed);
    g_game.log(false, line);
#else
    (void)payload;
#endif
}

// RESEARCH (carcass). The real thing after loot_like's proof: every fish gets carcass items of
// its own, so the trunk's STORAGE list names the fish. The script made the items already with
// VISE::_ITEM_INFO_ADD (copies of one of the animal's carcass items, answered by VISE from the
// game's record lookup image+0x00B1ED80). This does the rest, the way the game's data has it
// for the animal:
//  - the item's record gets the fish's model (+0x28) and loot key (+0x30) in place of the
//    animal's;
//  - the fish's loot key gets a table of three rows (the animal's leaf table: one carcass item
//    for each of three conditions), the rows being the fish's three items;
//  - each item gets an award pool of its own (pool table: *(image+0x0ABB81F8)+0x30, rows of
//    0x48 sorted by key, u16 count +0x38; a row: key +0 and +8, elements +0x18 (12 bytes:
//    item, f32 1, 0), u16 count +0x20);
//  - the carcass award (0xE60B22ED, awards at manager+0x18, rows of 0x70) lists those pools
//    (u32 keys, row+0x60, u16 count +0x68) and has an entry for each item (0x30 bytes sorted
//    by item, row+0x20, u16 count +0x28; +0x28 of an entry points at a slot holding the
//    address of the item's pool row + 8). The trunk script walks the award's pools to find
//    the one holding the item the loot table gave.
// The game's own arrays are never written: bigger copies are published and the old ones are
// put back when the plugin stops.
// Payload "0x<animal model> then for each fish 0x<fish model> 0x<item> 0x<item> 0x<item>".
constexpr uint64_t kRecordManagerRva = 0x0ABB75A0;
constexpr uint64_t kRecordLookupRva = 0x00B1ED80;
constexpr uint64_t kAwardManagerRva = 0x0ABB81F8;
constexpr uint32_t kCarcassAward = 0xE60B22ED;
constexpr std::size_t kAwardRow = 0x70, kPoolRow = 0x48, kAwardEntry = 0x30, kLootRow = 0x28;
using RecordLookupFn = void*(void* manager, uint32_t item);

// Items a loot row may name. The row test (exe 0x140B48D50) asks, for a row of kind 0x0B,
// fn 0x1406132B0(*(image+0x0A922F90), item, 0x10): an open-addressed table of 16-byte
// entries {u32 key, u64 pointer to a flags byte} (u32 capacity at +0, i32 count at +4,
// entries at +8, linear probing, key 0 = free), and passes the row only when the flags byte
// has bit 0x10. Items made through VISE are not in it, so a fish's row gave nothing (read in
// the log 2026-12-21: carcass items hold 0x96, the generic items 0x00, the fish items absent).
constexpr uint64_t kItemFlagsRva = 0x0A922F90;
struct FlagAdd {
    uint64_t entry;
    uint64_t count;
};
FlagAdd g_flag_adds[200];
uint8_t g_flag_bytes[200];
std::size_t g_flag_added = 0;

bool flag_entry(uint64_t rows, uint32_t cap, uint32_t item, uint64_t* at, bool* there) noexcept
{
    uint32_t i = item & (cap - 1);
    for (uint32_t step = 0; step < cap; ++step, i = (i + 1) & (cap - 1)) {
        uint32_t key = 0;
        if (!read_game(rows + i * 16ull, &key, 4))
            return false;
        if (key == item || key == 0) {
            *at = rows + i * 16ull;
            *there = key == item;
            return true;
        }
    }
    return false;
}

// 1 = added, 2 = was there already, 0 = could not
int flag_add(uint64_t base, uint32_t item, uint32_t like) noexcept
{
    uint64_t obj = 0, rows = 0, at = 0, like_at = 0, like_flags = 0;
    uint32_t cap = 0;
    int32_t count = 0;
    bool there = false;
    uint8_t flags = 0;
    if (item == 0 || !read_game(base + kItemFlagsRva, &obj, 8) || obj == 0 || !read_game(obj, &cap, 4) ||
        !read_game(obj + 4, &count, 4) || !read_game(obj + 8, &rows, 8) || rows == 0 || cap < 16 ||
        (cap & (cap - 1)) != 0 || count <= 0 || static_cast<uint32_t>(count) + 1 > cap / 4 * 3)
        return 0;
    if (!flag_entry(rows, cap, like, &like_at, &there) || !there || !read_game(like_at + 8, &like_flags, 8) ||
        !read_game(like_flags, &flags, 1) || (flags & 0x10) == 0)
        return 0;
    if (!flag_entry(rows, cap, item, &at, &there))
        return 0;
    if (there)
        return 2;
    if (g_flag_added >= 200)
        return 0;
    g_flag_bytes[g_flag_added] = flags;
    const uint64_t mine = reinterpret_cast<uint64_t>(&g_flag_bytes[g_flag_added]);
    const int32_t more = count + 1;
    // the pointer first, the key last: a reader sees a free entry or a whole one
    if (!write_game(at + 8, &mine, 8) || !write_game(at, &item, 4))
        return 0;
    write_game(obj + 4, &more, 4);
    g_flag_adds[g_flag_added++] = {at, obj + 4};
    return 1;
}

void flag_reset() noexcept
{
    while (g_flag_added > 0) {
        const FlagAdd& a = g_flag_adds[--g_flag_added];
        const uint64_t mine = reinterpret_cast<uint64_t>(&g_flag_bytes[g_flag_added]);
        uint64_t now = 0;
        int32_t count = 0;
        if (read_game(a.entry + 8, &now, 8) && now == mine) {
            const uint64_t zero = 0;
            write_game(a.entry, &zero, 4);
            write_game(a.entry + 8, &zero, 8);
            if (read_game(a.count, &count, 4) && count > 0) {
                --count;
                write_game(a.count, &count, 4);
            }
        }
    }
}

// Names for the fish items. VISE's _ITEM_SET_NAME points an item's name labels at the text
// hash joaat("vise_item_<8 hex>") and answers that hash only on the plain text lookup
// (0x0375D280). The game's lists and prompt lines build a LocalizedText, which goes straight
// to the text store find 0x037580D0 and found nothing: the row read "TAKE" with no name
// (seen 2026-12-21). So the words go into the game's own text table, where every path looks.
// Read from the exe (0x1404FFE10 / 0x1404FFEF0 / 0x14003B530): the loaded text blocks are in
// a pool at image+0x0AB44380 (elements at +0x38, u32 element size +0x40, u32 count +0x44,
// in-use bits +0x60); element -> pointer -> table header {u32 groups (power of 2), groups
// pointer at +8}; a group is 16 control bytes (hash & 0x7F, top bit = free) then 16 slots of
// {u32 hash, u64 text object at +8}, 0x110 bytes; group index (hash >> 7) & (groups - 1), on
// to the next group while a group has no free byte. A plain text object is {vtable, words}.
constexpr uint64_t kTextPoolRva = 0x0AB44380;
constexpr uint32_t kTextLike = 0x194E64E7; // a carcass item's name label (= its item hash)
constexpr std::size_t kTextGroup = 0x110, kTextMax = 160, kTextWords = 96;
struct TextAdd {
    uint32_t hash;
    uint64_t control; // 0 = not in the game's table now
    uint8_t old_control;
};
// The game's text object frees its words when its block is unloaded (its first virtual
// function, exe 0x143756740: free [this+8], then the object when asked). A load from the
// pause menu unloads the block, and with the game's own function on our objects that freed
// memory inside this plugin: the game crashed on Load (2026-12-21). So our objects carry a
// copy of the game's function table whose first entry does nothing, and tick puts the
// names back into the table the load built.
constexpr std::size_t kTextVtable = 8;
uint64_t g_text_vtable[kTextVtable]{};
void* text_keep(void* self, uint32_t) noexcept { return self; }
TextAdd g_text_adds[kTextMax];
uint8_t g_text_objects[kTextMax][0x20];
char g_text_words[kTextMax][kTextWords];
std::size_t g_text_added = 0;

// the slot of `hash` in a table (0 when absent); *free_control = the first free control byte
// on its way
uint64_t text_find(uint64_t groups, uint32_t n, uint32_t hash, uint64_t* free_control) noexcept
{
    const uint8_t mark = static_cast<uint8_t>(hash & 0x7F);
    uint32_t g = (hash >> 7) & (n - 1);
    for (uint32_t step = 0; step < n; ++step, g = (g + 1) & (n - 1)) {
        uint8_t group[kTextGroup];
        const uint64_t at = groups + static_cast<uint64_t>(g) * kTextGroup;
        if (!read_game(at, group, sizeof group))
            return 0;
        int free_at = -1;
        for (int i = 0; i < 16; ++i) {
            uint32_t key = 0;
            std::memcpy(&key, group + 16 + i * 16, 4);
            if (group[i] == mark && key == hash)
                return at + 16 + i * 16ull;
            if ((group[i] & 0x80) != 0 && free_at < 0)
                free_at = i;
        }
        if (free_at >= 0) {
            if (free_control)
                *free_control = at + static_cast<uint64_t>(free_at);
            return 0;
        }
    }
    return 0;
}

// the text table that holds `hash`: its groups and group count
bool text_table_of(uint64_t base, uint32_t hash, uint64_t* groups, uint32_t* n, uint64_t* slot) noexcept
{
    uint64_t elements = 0, bits = 0;
    uint32_t size = 0, count = 0;
    if (!read_game(base + kTextPoolRva + 0x38, &elements, 8) || !read_game(base + kTextPoolRva + 0x40, &size, 4) ||
        !read_game(base + kTextPoolRva + 0x44, &count, 4) || !read_game(base + kTextPoolRva + 0x60, &bits, 8) ||
        elements == 0 || bits == 0 || size < 8 || size > 0x400 || count == 0 || count > 4096)
        return false;
    for (uint32_t i = 0; i < count; ++i) {
        uint8_t used = 0;
        uint64_t p = 0, header = 0, g = 0;
        uint32_t gn = 0;
        if (!read_game(bits + i / 8, &used, 1) || (used >> (i % 8) & 1) == 0 ||
            !read_game(elements + static_cast<uint64_t>(i) * size, &p, 8) || p == 0 || !read_game(p, &header, 8) ||
            header == 0 || !read_game(header, &gn, 4) || !read_game(header + 8, &g, 8) || g == 0 || gn == 0 ||
            (gn & (gn - 1)) != 0 || gn > (1u << 20))
            continue;
        const uint64_t at = text_find(g, gn, hash, nullptr);
        if (at != 0) {
            *groups = g;
            *n = gn;
            *slot = at;
            return true;
        }
    }
    return false;
}

uint32_t joaat_lower(const char* text) noexcept
{
    uint32_t h = 0;
    for (; *text; ++text) {
        char c = *text;
        if (c >= 'A' && c <= 'Z')
            c = static_cast<char>(c - 'A' + 'a');
        h += static_cast<uint8_t>(c);
        h += h << 10;
        h ^= h >> 6;
    }
    h += h << 3;
    h ^= h >> 11;
    h += h << 15;
    return h;
}

// whether our entry is still where it was put: control byte and slot both ours
bool text_in_place(const TextAdd& a) noexcept
{
    if (a.control == 0)
        return false;
    uint8_t now = 0;
    return read_game(a.control, &now, 1) && now == static_cast<uint8_t>(a.hash & 0x7F);
}

// puts our text object i into the table; the slot first, the control byte last: a reader
// sees a free slot or a whole one
bool text_place(std::size_t i, uint64_t groups, uint32_t n) noexcept
{
    TextAdd& a = g_text_adds[i];
    uint64_t control = 0;
    const uint64_t there = text_find(groups, n, a.hash, &control);
    if (there != 0 || control == 0)
        return false;
    const uint64_t object = reinterpret_cast<uint64_t>(g_text_objects[i]);
    // group base = control & ~0x10F does not hold (groups are 0x110 apart): work it out
    const uint64_t group = groups + (control - groups) / kTextGroup * kTextGroup;
    const uint64_t slot = group + 16 + (control - group) * 16;
    const uint8_t mark = static_cast<uint8_t>(a.hash & 0x7F);
    uint8_t old = 0;
    if (!read_game(control, &old, 1) || !write_game(slot + 8, &object, 8) || !write_game(slot, &a.hash, 4) ||
        !write_game(control, &mark, 1))
        return false;
    a.control = control;
    a.old_control = old;
    return true;
}

// "0x<item> <words>": the words every text lookup gives for that VISE item's name label
void VISE_CALL on_text(void*, vise_str_view_t, vise_str_view_t payload)
{
    uint64_t v[1]{};
    char line[300];
    const uint64_t base = g_game.base();
    if (!payload.data || payload.len < 4 || payload.len > 160 || base == 0)
        return;
    std::size_t from = 0;
    while (from < payload.len && payload.data[from] != ' ')
        ++from;
    if (fishcarry::parse_hex({payload.data, from}, v, 1) != 1 || v[0] == 0 || v[0] > 0xFFFFFFFFull)
        return;
    while (from < payload.len && payload.data[from] == ' ')
        ++from;
    std::size_t len = payload.len - from;
    // a script's text arrives in quotes
    if (payload.data[0] == '"' && len > 0 && payload.data[payload.len - 1] == '"')
        --len;
    if (len == 0 || len >= kTextWords)
        return;
    char label[32];
    std::snprintf(label, sizeof label, "vise_item_%08x", static_cast<unsigned>(v[0]));
    const uint32_t hash = joaat_lower(label);
    uint64_t groups = 0, like_slot = 0, like_object = 0, like_words = 0;
    uint32_t n = 0;
    uint8_t probe[4];
    if (!text_table_of(base, kTextLike, &groups, &n, &like_slot) || !read_game(like_slot + 8, &like_object, 8) ||
        like_object == 0 || !read_game(like_object + 8, &like_words, 8) || !read_game(like_words, probe, sizeof probe)) {
        std::snprintf(line, sizeof line, "fish-carry: text: no table holds 0x%08X as plain words; 0x%08X not named",
                      kTextLike, hash);
        g_game.log(true, line);
        return;
    }
    // ours already: new words in place
    for (std::size_t i = 0; i < g_text_added; ++i)
        if (g_text_adds[i].hash == hash) {
            std::memcpy(g_text_words[i], payload.data + from, len);
            g_text_words[i][len] = '\0';
            return;
        }
    if (g_text_added >= kTextMax)
        return;
    uint64_t like_vtable = 0;
    if (g_text_vtable[0] == 0) {
        uint64_t game[kTextVtable]{};
        if (!read_game(like_object, &like_vtable, 8) || !read_game(like_vtable, game, sizeof game))
            return;
        std::memcpy(g_text_vtable, game, sizeof game);
        g_text_vtable[0] = reinterpret_cast<uint64_t>(&text_keep);
    }
    const std::size_t i = g_text_added;
    std::memset(g_text_objects[i], 0, sizeof g_text_objects[i]);
    std::memcpy(g_text_words[i], payload.data + from, len);
    g_text_words[i][len] = '\0';
    const uint64_t table = reinterpret_cast<uint64_t>(g_text_vtable);
    const uint64_t words = reinterpret_cast<uint64_t>(g_text_words[i]);
    std::memcpy(g_text_objects[i], &table, 8);
    std::memcpy(g_text_objects[i] + 8, &words, 8);
    g_text_adds[g_text_added++] = {hash, 0, 0};
    const bool placed = text_place(i, groups, n);
    std::snprintf(line, sizeof line, "fish-carry: text: item 0x%08X label 0x%08X = \"%s\" (table of %u groups, entry %u, placed %d)",
                  static_cast<unsigned>(v[0]), hash, g_text_words[i], n, static_cast<unsigned>(g_text_added), placed);
    g_game.log(!placed, line);
}

// Every two seconds: a name whose entry is no longer in the game's table (the table was
// built anew by a load) is put back.
void text_tick(double dt) noexcept
{
    static double wait = 0;
    wait -= dt;
    if (wait > 0 || g_text_added == 0)
        return;
    wait = 2.0;
    std::size_t gone = 0;
    for (std::size_t i = 0; i < g_text_added; ++i)
        if (!text_in_place(g_text_adds[i])) {
            g_text_adds[i].control = 0;
            ++gone;
        }
    if (gone == 0)
        return;
    const uint64_t base = g_game.base();
    uint64_t groups = 0, like_slot = 0;
    uint32_t n = 0;
    if (base == 0 || !text_table_of(base, kTextLike, &groups, &n, &like_slot))
        return; // the table is not loaded just now: again in two seconds
    std::size_t back = 0;
    for (std::size_t i = 0; i < g_text_added; ++i)
        if (g_text_adds[i].control == 0 && text_place(i, groups, n))
            ++back;
    char line[160];
    std::snprintf(line, sizeof line, "fish-carry: text: %u of %u names were out of the game's table, %u put back",
                  static_cast<unsigned>(gone), static_cast<unsigned>(g_text_added), static_cast<unsigned>(back));
    g_game.log(back != gone, line);
}

void text_reset() noexcept
{
    while (g_text_added > 0) {
        const TextAdd& a = g_text_adds[--g_text_added];
        if (text_in_place(a))
            write_game(a.control, &a.old_control, 1);
    }
}

struct Published {
    uint64_t at = 0;       // where the game keeps the pointer; the u16 count is at `at + 8`
    uint64_t was = 0;      // the game's own array
    uint16_t was_n = 0, was_cap = 0;
    uint64_t mine = 0;
};
Published g_pub_pools, g_pub_entries, g_pub_keys;

bool publish(Published& p, uint64_t at, uint64_t mine, uint16_t count) noexcept
{
    uint8_t head[12]{};
    if (!read_game(at, head, sizeof head))
        return false;
    Published now;
    now.at = at;
    now.mine = mine;
    std::memcpy(&now.was, head, 8);
    std::memcpy(&now.was_n, head + 8, 2);
    std::memcpy(&now.was_cap, head + 10, 2);
    // Pointer, then count. The new array holds every old row among the new ones, so it is
    // only right together with its count: this runs on the script thread, the one reader of
    // these tables (the trunk script's natives).
    const uint16_t counts[2] = {count, count};
    if (!write_game(at, &mine, 8) || !write_game(at + 8, counts, 4))
        return false;
    if (p.at == 0)
        p = now;       // remember the game's own array once
    else
        p.mine = mine;
    return true;
}

void unpublish(Published& p) noexcept
{
    uint64_t now = 0;
    if (p.at != 0 && read_game(p.at, &now, 8) && now == p.mine) {
        const uint16_t counts[2] = {p.was_n, p.was_cap};
        write_game(p.at + 8, counts, 4);
        write_game(p.at, &p.was, 8);
    }
    p = {};
}

// The loot row of each fish made by `carcass`, so the script can say which of the fish's
// three items the next stow gives: event `grade`, payload "0x<fish model> 0x<1, 2 or 3>".
struct Grade {
    uint64_t model;
    uint64_t row;
    uint32_t items[3];
};
Grade g_grades[64];
std::size_t g_grade_n = 0;

void VISE_CALL on_grade(void*, vise_str_view_t, vise_str_view_t payload)
{
    uint64_t v[2]{};
    if (!payload.data || payload.len > 64 || fishcarry::parse_hex({payload.data, payload.len}, v, 2) != 2 ||
        v[1] < 1 || v[1] > 3)
        return;
    for (std::size_t i = 0; i < g_grade_n; ++i)
        if (g_grades[i].model == v[0])
            write_game(g_grades[i].row, &g_grades[i].items[v[1] - 1], 4);
}

void VISE_CALL on_carcass(void*, vise_str_view_t, vise_str_view_t payload)
{
#ifdef _WIN32
    static uint64_t v[1 + 4 * 60];
    std::size_t given = 0;
    if (payload.data && payload.len <= 8192)
        given = fishcarry::parse_hex({payload.data, payload.len}, v, sizeof v / sizeof v[0]);
    const uint64_t base = g_game.base();
    uint8_t start[sizeof kModelLookupStart]{};
    char line[300];
    if (given < 5 || (given - 1) % 4 != 0 || base == 0 ||
        !read_game(base + kModelLookupRva, start, sizeof start) ||
        std::memcmp(start, kModelLookupStart, sizeof start) != 0) {
        g_game.log(true, "fish-carry: carcass needs \"0x<animal> (0x<fish> 0x<item> 0x<item> 0x<item>)...\" on the known game build");
        return;
    }
    const std::size_t fish_n = (given - 1) / 4;
    auto* model_of = reinterpret_cast<ModelLookupFn*>(base + kModelLookupRva);
    auto* record_of = reinterpret_cast<RecordLookupFn*>(base + kRecordLookupRva);
    const uint64_t animal = reinterpret_cast<uint64_t>(model_of(v[0], nullptr, false));
    uint32_t key = 0;
    uint64_t loot = 0, awards = 0, records = 0;
    uint8_t head[0x40]{};
    if (animal == 0 || !read_game(animal + kLootKeyAt, &key, 4) || key == 0 ||
        !read_game(base + kLootManagerRva, &loot, 8) || !read_game(loot, head, 0x10) ||
        !read_game(base + kRecordManagerRva, &records, 8) || records == 0 ||
        !read_game(base + kAwardManagerRva, &awards, 8)) {
        g_game.log(true, "fish-carry: carcass: the animal or a manager cannot be read");
        return;
    }
    // ---- the animal's leaf table: down the first rows until they are items (kind 0x0B)
    static LootMap maps[17];
    std::size_t maps_n = 0;
    uint64_t extra = 0;
    uint16_t extra_n = 0;
    std::memcpy(&extra, head, 8);
    std::memcpy(&extra_n, head + 8, 2);
    if (loot_map(loot + 0x10, maps[maps_n]))
        ++maps_n;
    for (uint16_t i = 0; i < extra_n && i < 16; ++i)
        if (loot_map(extra + i * 0x18ull, maps[maps_n]))
            ++maps_n;
    auto slot_of = [&](uint32_t k, int* home) -> uint64_t {
        for (std::size_t m = 0; m < maps_n; ++m)
            if (const uint64_t at = loot_find(maps[m], k, nullptr)) {
                if (home)
                    *home = static_cast<int>(m);
                return at;
            }
        return 0;
    };
    int home = -1;
    uint8_t leaf_slot[kLootSlot]{};
    uint8_t leaf_rows[3 * kLootRow]{};
    bool leaf = false;
    uint32_t walk = key;
    for (int depth = 0; depth < 5 && !leaf; ++depth) {
        int m = -1;
        const uint64_t at = slot_of(walk, &m);
        uint64_t rows = 0;
        uint16_t n = 0;
        uint32_t kind = 0;
        if (at == 0 || !read_game(at, leaf_slot, sizeof leaf_slot))
            break;
        if (depth == 0)
            home = m;
        std::memcpy(&rows, leaf_slot + 0x10, 8);
        std::memcpy(&n, leaf_slot + 0x18, 2);
        if (n == 0 || !read_game(rows, leaf_rows, kLootRow))
            break;
        std::memcpy(&kind, leaf_rows + 0x18, 4);
        if (kind == 0x0B) {
            leaf = n >= 3 && read_game(rows, leaf_rows, sizeof leaf_rows);
            break;
        }
        std::memcpy(&walk, leaf_rows, 4);
    }
    uint32_t template_item = 0;
    std::memcpy(&template_item, leaf_rows, 4);
    if (!leaf || home < 0) {
        g_game.log(true, "fish-carry: carcass: the animal's loot table has no three-item leaf");
        return;
    }
    // RESEARCH (launch-time items): the template's record and the item table's head, once,
    // to see which fields of a record are pointers before the plugin makes records itself.
    {
        static bool dumped = false;
        uint8_t rec[0x68]{}, mgr_head[0x18]{};
        const uint64_t info = reinterpret_cast<uint64_t>(record_of(reinterpret_cast<void*>(records), template_item));
        if (!dumped && info != 0 && read_game(info - 8, rec, sizeof rec) && read_game(records + 0x58, mgr_head, sizeof mgr_head)) {
            dumped = true;
            char hex[0x68 * 2 + 1];
            for (std::size_t i = 0; i < sizeof rec; ++i)
                std::snprintf(hex + i * 2, 3, "%02X", rec[i]);
            uint64_t table = 0;
            uint16_t n = 0, cap = 0;
            std::memcpy(&table, mgr_head, 8);
            std::memcpy(&n, mgr_head + 8, 2);
            std::memcpy(&cap, mgr_head + 10, 2);
            std::snprintf(line, sizeof line, "fish-carry: research: item table 0x%llX, %u records, capacity %u; record of 0x%08X at 0x%llX:",
                          static_cast<unsigned long long>(table), n, cap, template_item,
                          static_cast<unsigned long long>(info - 8));
            g_game.log(false, line);
            g_game.log(false, std::string("fish-carry: research: record ") + hex);
            // The record's two lists (the item's tags, by the look of them): read only, to
            // see which of the animal's tags a fish item shares.
            for (int which = 0; which < 2; ++which) {
                uint64_t list = 0;
                uint16_t count = 0;
                std::memcpy(&list, rec + (which == 0 ? 0x38 : 0x48), 8);
                std::memcpy(&count, rec + (which == 0 ? 0x40 : 0x50), 2);
                uint8_t bytes[64]{};
                const std::size_t want = count > 8 ? 64 : static_cast<std::size_t>(count) * 8;
                if (list == 0 || count == 0 || !read_game(list, bytes, want))
                    continue;
                char lhex[64 * 2 + 1];
                for (std::size_t i = 0; i < want; ++i)
                    std::snprintf(lhex + i * 2, 3, "%02X", bytes[i]);
                std::snprintf(line, sizeof line, "fish-carry: research: record list %d (%u entries, 8 bytes each shown): ", which, count);
                g_game.log(false, std::string(line) + lhex);
            }
        }
    }
    // ---- the award's row, the pools, and the template's pool row and award entry
    uint64_t award_rows = 0, pools = 0;
    uint16_t award_n = 0, pools_n = 0;
    if (!read_game(awards, head, sizeof head))
        return;
    std::memcpy(&award_rows, head + 0x18, 8);
    std::memcpy(&award_n, head + 0x20, 2);
    std::memcpy(&pools, head + 0x30, 8);
    std::memcpy(&pools_n, head + 0x38, 2);
    uint64_t award = 0;
    uint8_t arow[kAwardRow]{};
    for (uint32_t lo = 0, hi = award_n; lo < hi;) {
        const uint32_t mid = (lo + hi) / 2;
        uint32_t k = 0;
        if (!read_game(award_rows + mid * kAwardRow, &k, 4))
            break;
        if (k == kCarcassAward) {
            award = award_rows + mid * kAwardRow;
            break;
        }
        if (k < kCarcassAward)
            lo = mid + 1;
        else
            hi = mid;
    }
    uint64_t entries = 0, keys = 0;
    uint16_t entries_n = 0, keys_n = 0;
    if (award == 0 || !read_game(award, arow, sizeof arow) || pools_n == 0 || pools_n > 4000) {
        g_game.log(true, "fish-carry: carcass: the carcass award or the pools cannot be read");
        return;
    }
    std::memcpy(&entries, arow + 0x20, 8);
    std::memcpy(&entries_n, arow + 0x28, 2);
    std::memcpy(&keys, arow + 0x60, 8);
    std::memcpy(&keys_n, arow + 0x68, 2);
    const std::size_t add = fish_n * 3;
    const std::size_t pools_total = pools_n + add, entries_total = entries_n + add, keys_total = keys_n + add;
    const std::size_t bytes = pools_total * kPoolRow + entries_total * kAwardEntry + keys_total * 4 +
                              add * (12 + 8) + fish_n * 3 * kLootRow + 64;
    auto* mem = static_cast<uint8_t*>(::VirtualAlloc(nullptr, bytes, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE));
    own_block(mem, bytes, "carcass tables");
    if (!mem || entries_n == 0 || entries_n > 2000 || keys_n > 2000 || entries_total > 60000) {
        g_game.log(true, "fish-carry: carcass: no memory, or the award's lists are not as expected");
        return;
    }
    uint8_t* my_pools = mem;
    uint8_t* my_entries = my_pools + pools_total * kPoolRow;
    uint8_t* my_keys = my_entries + entries_total * kAwardEntry;
    uint8_t* my_elements = my_keys + ((keys_total * 4 + 15) & ~std::size_t{15});
    uint8_t* my_slots = my_elements + ((add * 12 + 15) & ~std::size_t{15});
    uint8_t* my_rows = my_slots + add * 8;
    if (!read_game(pools, my_pools, pools_n * kPoolRow) || !read_game(entries, my_entries, entries_n * kAwardEntry) ||
        !read_game(keys, my_keys, keys_n * 4ull)) {
        g_game.log(true, "fish-carry: carcass: the game's lists cannot be copied");
        return;
    }
    uint8_t pool_like[kPoolRow]{}, entry_like[kAwardEntry]{};
    bool have_pool = false, have_entry = false;
    for (std::size_t i = 0; i < pools_n && !have_pool; ++i) {
        uint64_t list = 0;
        uint32_t item = 0;
        std::memcpy(&list, my_pools + i * kPoolRow + 0x18, 8);
        if (read_game(list, &item, 4) && item == template_item) {
            std::memcpy(pool_like, my_pools + i * kPoolRow, kPoolRow);
            have_pool = true;
        }
    }
    for (std::size_t i = 0; i < entries_n && !have_entry; ++i) {
        uint32_t item = 0;
        std::memcpy(&item, my_entries + i * kAwardEntry, 4);
        if (item == template_item) {
            std::memcpy(entry_like, my_entries + i * kAwardEntry, kAwardEntry);
            have_entry = true;
        }
    }
    if (!have_pool || !have_entry) {
        std::snprintf(line, sizeof line, "fish-carry: carcass: template item 0x%08X has pool %d, award entry %d",
                      template_item, have_pool, have_entry);
        g_game.log(true, line);
        return;
    }
    // sorted inserts into my copies (rows sorted by their first u32)
    auto insert = [](uint8_t* rows, std::size_t& n, std::size_t size, const uint8_t* row) {
        uint32_t k = 0;
        std::memcpy(&k, row, 4);
        std::size_t at = 0;
        for (; at < n; ++at) {
            uint32_t have = 0;
            std::memcpy(&have, rows + at * size, 4);
            if (have >= k)
                break;
        }
        std::memmove(rows + (at + 1) * size, rows + at * size, (n - at) * size);
        std::memcpy(rows + at * size, row, size);
        ++n;
    };
    auto has_key = [](const uint8_t* rows, std::size_t n, std::size_t size, uint32_t k) {
        for (std::size_t i = 0; i < n; ++i) {
            uint32_t have = 0;
            std::memcpy(&have, rows + i * size, 4);
            if (have == k)
                return true;
        }
        return false;
    };
    std::size_t pn = pools_n, en = entries_n, kn = keys_n, made = 0;
    unsigned fish_done = 0, no_record = 0, no_room = 0, records_set = 0, flagged = 0;
    static uint32_t pool_keys[3 * 60];
    static uint32_t pool_items[3 * 60];
    void* record_manager = reinterpret_cast<void*>(records);
    for (std::size_t f = 0; f < fish_n; ++f) {
        const uint64_t model = v[1 + f * 4];
        const uint64_t record = reinterpret_cast<uint64_t>(model_of(model, nullptr, false));
        uint32_t fkey = 0;
        uint64_t infos[3]{};
        bool ok = record != 0 && record != animal && read_game(record + kLootKeyAt, &fkey, 4) && fkey != 0 &&
                  slot_of(fkey, nullptr) == 0;
        for (int q = 0; q < 3 && ok; ++q) {
            const uint32_t item = static_cast<uint32_t>(v[2 + f * 4 + q]);
            infos[q] = reinterpret_cast<uint64_t>(record_of(record_manager, item));
            uint32_t have = 0;
            // VISE's copy of the template's record: entry = info - 8, key at entry + 0
            ok = infos[q] != 0 && read_game(infos[q] - 8, &have, 4) && have == item &&
                 !has_key(my_entries, en, kAwardEntry, item);
        }
        if (!ok) {
            ++no_record;
            continue;
        }
        // the loot table of this fish: the animal's leaf rows with the fish's items
        LootMap& map = maps[home];
        uint64_t control = 0;
        if (g_loot_added >= 160 || map.entries + 1 > map.groups_n * 12 || loot_find(map, fkey, &control) != 0 ||
            control == 0) {
            ++no_room;
            continue;
        }
        // One row and no condition (the animal's rows ask for a quality, which a fish does
        // not have: with them the table gave nothing). The row's item is the fish's first
        // one until the script names another with the `grade` event.
        uint8_t* rows = my_rows + f * 3 * kLootRow;
        std::memcpy(rows, leaf_rows, 3 * kLootRow);
        const uint32_t no_condition = 0;
        std::memcpy(rows + 0x10, &no_condition, 4);
        if (g_grade_n < 64)
            g_grades[g_grade_n++] = {model, reinterpret_cast<uint64_t>(rows),
                                     {static_cast<uint32_t>(v[2 + f * 4]), static_cast<uint32_t>(v[3 + f * 4]),
                                      static_cast<uint32_t>(v[4 + f * 4])}};
        for (int q = 0; q < 3; ++q) {
            const uint32_t item = static_cast<uint32_t>(v[2 + f * 4 + q]);
            if (q == 0)
                std::memcpy(rows, &item, 4);
            // the record: this fish's model and loot key where the animal's are
            uint64_t was_model = 0;
            // (a record made at launch already names the fish; its loot key is set here)
            if (read_game(infos[q] - 8 + 0x28, &was_model, 8) && (was_model == v[0] || was_model == model)) {
                write_game(infos[q] - 8 + 0x28, &model, 8);
                write_game(infos[q] - 8 + 0x30, &fkey, 4);
                ++records_set;
            }
            if (flag_add(base, item, template_item) != 0)
                ++flagged;
            // a pool of its own
            uint32_t pkey = item ^ 0x5EE1F15Bu;
            while (pkey == 0 || has_key(my_pools, pn, kPoolRow, pkey))
                ++pkey;
            uint8_t* element = my_elements + made * 12;
            const float one = 1.0f;
            std::memcpy(element, &item, 4);
            std::memcpy(element + 4, &one, 4);
            uint8_t prow[kPoolRow];
            std::memcpy(prow, pool_like, sizeof prow);
            std::memcpy(prow, &pkey, 4);
            std::memcpy(prow + 8, &pkey, 4);
            const uint64_t element_at = reinterpret_cast<uint64_t>(element);
            std::memcpy(prow + 0x18, &element_at, 8);
            insert(my_pools, pn, kPoolRow, prow);
            std::memcpy(my_keys + kn * 4, &pkey, 4);
            ++kn;
            pool_keys[made] = pkey;
            pool_items[made] = item;
            ++made;
        }
        uint8_t mine[kLootSlot];
        std::memcpy(mine, leaf_slot, sizeof mine);
        std::memcpy(mine, &fkey, 4);
        const uint64_t rows_at = reinterpret_cast<uint64_t>(rows);
        // One row, capacity 0. The game destroys its loot maps on every load from the pause
        // menu and frees each slot's rows when the capacity (+0x1A) is not 0 (0x14300E400).
        // With capacity 1 it handed this plugin's memory to its own allocator, which stops
        // the game (breakpoint 0x80000003 at image+0x3BF4, seen 2026-12-21).
        const uint16_t one[2] = {1, 0};
        std::memcpy(mine + 0x10, &rows_at, 8);
        std::memcpy(mine + 0x18, one, 4);
        const uint64_t group = control - ((control - map.groups) % kLootGroup);
        const uint64_t at = group + 0x10 + (control - group) * kLootSlot;
        uint8_t was = 0;
        const uint8_t mark = static_cast<uint8_t>(fkey & 0x7F);
        const uint32_t count = map.entries + 1;
        if (!read_game(control, &was, 1) || (was & 0x80) == 0 || !write_game(at, mine, sizeof mine) ||
            !write_game(control, &mark, 1)) {
            ++no_room;
            continue;
        }
        write_game(map.at + 0xC, &count, 4);
        map.entries = count;
        g_loot_adds[g_loot_added] = {control, at, map.at + 0xC, was, fkey, key, {}};
        std::memcpy(g_loot_adds[g_loot_added++].bytes, mine, sizeof mine);
        ++fish_done;
    }
    // the award's entries, now that every pool row has its final place
    for (std::size_t i = 0; i < made; ++i) {
        uint64_t pool_at = 0;
        for (std::size_t r = 0; r < pn; ++r) {
            uint32_t have = 0;
            std::memcpy(&have, my_pools + r * kPoolRow, 4);
            if (have == pool_keys[i]) {
                pool_at = reinterpret_cast<uint64_t>(my_pools + r * kPoolRow) + 8;
                break;
            }
        }
        std::memcpy(my_slots + i * 8, &pool_at, 8);
        uint8_t erow[kAwardEntry];
        std::memcpy(erow, entry_like, sizeof erow);
        std::memcpy(erow, &pool_items[i], 4);
        const uint64_t slot_at = reinterpret_cast<uint64_t>(my_slots + i * 8);
        std::memcpy(erow + 0x28, &slot_at, 8);
        insert(my_entries, en, kAwardEntry, erow);
    }
    bool out = made != 0;
    if (out) {
        out = publish(g_pub_pools, awards + 0x30, reinterpret_cast<uint64_t>(my_pools), static_cast<uint16_t>(pn)) &&
              publish(g_pub_keys, award + 0x60, reinterpret_cast<uint64_t>(my_keys), static_cast<uint16_t>(kn)) &&
              publish(g_pub_entries, award + 0x20, reinterpret_cast<uint64_t>(my_entries), static_cast<uint16_t>(en));
    }
    std::snprintf(line, sizeof line,
                  "fish-carry: carcass: template item 0x%08X, loot map %d; %u of %u fish given a table, %u without items or key, "
                  "%u no room; %u records set, %u items flagged lootable; pools %u -> %u, award entries %u -> %u, published %d",
                  template_item, home, fish_done, static_cast<unsigned>(fish_n), no_record, no_room, records_set, flagged,
                  pools_n, static_cast<unsigned>(pn), entries_n, static_cast<unsigned>(en), out);
    g_game.log(!out, line);
#else
    (void)payload;
#endif
}

void carcass_reset() noexcept
{
    text_reset();
    flag_reset();
    unpublish(g_pub_entries);
    unpublish(g_pub_keys);
    unpublish(g_pub_pools);
    g_grade_n = 0;
}

// The loot maps as they are now. False while the game has no manager (during a load).
bool loot_maps_now(LootMap* maps, std::size_t& maps_n) noexcept
{
    maps_n = 0;
    uint64_t manager = 0, extra = 0;
    uint16_t extra_n = 0;
    uint8_t head[0x10]{};
    if (!read_game(g_game.base() + kLootManagerRva, &manager, 8) || manager == 0 ||
        !read_game(manager, head, sizeof head))
        return false;
    std::memcpy(&extra, head, 8);
    std::memcpy(&extra_n, head + 8, 2);
    if (loot_map(manager + 0x10, maps[maps_n]))
        ++maps_n;
    for (uint16_t i = 0; i < extra_n && i < 16; ++i)
        if (loot_map(extra + i * 0x18ull, maps[maps_n]))
            ++maps_n;
    return maps_n != 0;
}
uint64_t loot_slot_now(const LootMap* maps, std::size_t maps_n, uint32_t key, int* home) noexcept
{
    for (std::size_t m = 0; m < maps_n; ++m)
        if (const uint64_t at = loot_find(maps[m], key, nullptr)) {
            if (home)
                *home = static_cast<int>(m);
            return at;
        }
    return 0;
}

// The game destroys its loot manager and builds a new one on every load from the pause menu
// (0x14302A570, mode 0x20): the fish entries go with the old maps. Once a second this looks
// for them in the maps of the moment and, when the animal's own entry is back and the home
// map has stopped growing, writes the fish entries again. Nothing is written to old maps.
void loot_tick(double dt) noexcept
{
    static double wait = 1.0;
    static uint32_t settled_at = 0;
    wait -= dt;
    if (wait > 0 || g_loot_added == 0)
        return;
    wait = 1.0;
    static LootMap maps[17];
    std::size_t maps_n = 0;
    if (!loot_maps_now(maps, maps_n)) {
        settled_at = 0;
        return;
    }
    unsigned missing = 0;
    for (std::size_t i = 0; i < g_loot_added; ++i)
        if (loot_slot_now(maps, maps_n, g_loot_adds[i].key, nullptr) == 0)
            ++missing;
    if (missing == 0) {
        settled_at = 0;
        return;
    }
    int home = -1;
    if (loot_slot_now(maps, maps_n, g_loot_adds[0].beside, &home) == 0 || home < 0) {
        settled_at = 0;
        return;
    }
    // the same number of entries on two looks a second apart: the game is done filling it
    if (settled_at != maps[home].entries) {
        settled_at = maps[home].entries;
        return;
    }
    settled_at = 0;
    unsigned back = 0;
    for (std::size_t i = 0; i < g_loot_added; ++i) {
        LootAdd& a = g_loot_adds[i];
        int at_home = -1;
        if (loot_slot_now(maps, maps_n, a.key, nullptr) != 0 ||
            loot_slot_now(maps, maps_n, a.beside, &at_home) == 0 || at_home < 0)
            continue;
        LootMap& map = maps[at_home];
        uint64_t control = 0;
        if (map.entries + 1 > map.groups_n * 12 || loot_find(map, a.key, &control) != 0 || control == 0)
            continue;
        const uint64_t group = control - ((control - map.groups) % kLootGroup);
        const uint64_t at = group + 0x10 + (control - group) * kLootSlot;
        uint8_t was = 0;
        const uint8_t mark = static_cast<uint8_t>(a.key & 0x7F);
        const uint32_t count = map.entries + 1;
        if (!read_game(control, &was, 1) || (was & 0x80) == 0 || !write_game(at, a.bytes, sizeof a.bytes) ||
            !write_game(control, &mark, 1))
            continue;
        write_game(map.at + 0xC, &count, 4);
        map.entries = count;
        a.control = control;
        a.slot = at;
        a.count = map.at + 0xC;
        a.was = was;
        ++back;
    }
    char line[160];
    std::snprintf(line, sizeof line, "fish-carry: the game rebuilt its loot maps (a load): %u of %u fish tables were gone, %u put back",
                  missing, static_cast<unsigned>(g_loot_added), back);
    g_game.log(back != missing, line);
}

void loot_like_reset() noexcept
{
    const uint8_t blank[kLootSlot]{};
    static LootMap maps[17];
    std::size_t maps_n = 0;
    const bool have = loot_maps_now(maps, maps_n);
    for (std::size_t i = g_loot_added; i-- > 0;) {
        const LootAdd& a = g_loot_adds[i];
        // only an entry that is in the maps of the moment: after a load the old place is
        // freed memory
        if (!have || loot_slot_now(maps, maps_n, a.key, nullptr) != a.slot)
            continue;
        write_game(a.control, &a.was, 1);
        write_game(a.slot, blank, sizeof blank);
        uint32_t entries = 0;
        if (read_game(a.count, &entries, 4) && entries > 0) {
            --entries;
            write_game(a.count, &entries, 4);
        }
    }
    g_loot_added = 0;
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
    if (vise_handle_valid(g_text_event)) host->unsubscribe_event(host->ctx, g_text_event);
    if (vise_handle_valid(g_session_event)) host->unsubscribe_event(host->ctx, g_session_event);
    g_session_event = {};
    if (vise_handle_valid(g_grade)) host->unsubscribe_event(host->ctx, g_grade);
    if (vise_handle_valid(g_carcass)) host->unsubscribe_event(host->ctx, g_carcass);
    if (vise_handle_valid(g_loot_like)) host->unsubscribe_event(host->ctx, g_loot_like);
    if (vise_handle_valid(g_trace_event)) host->unsubscribe_event(host->ctx, g_trace_event);
    if (vise_handle_valid(g_ui_row)) host->unsubscribe_event(host->ctx, g_ui_row);
    if (vise_handle_valid(g_ped_row)) host->unsubscribe_event(host->ctx, g_ped_row);
    if (vise_handle_valid(g_resolve)) host->unsubscribe_event(host->ctx, g_resolve);
    if (vise_handle_valid(g_kinds)) host->unsubscribe_event(host->ctx, g_kinds);
    if (vise_handle_valid(g_pose_reset)) host->unsubscribe_event(host->ctx, g_pose_reset);
    if (vise_handle_valid(g_pose_set)) host->unsubscribe_event(host->ctx, g_pose_set);
    if (vise_handle_valid(g_query)) host->unsubscribe_event(host->ctx, g_query);
    if (vise_handle_valid(g_clear)) host->unsubscribe_event(host->ctx, g_clear);
    if (vise_handle_valid(g_set)) host->unsubscribe_event(host->ctx, g_set);
    if (vise_handle_valid(g_tick)) host->unregister_tick(host->ctx, g_tick);
    g_tick = g_set = g_clear = g_query = g_pose_set = g_pose_reset = g_kinds = g_resolve = g_ped_row = g_ui_row = g_trace_event = {};
    g_loot_like = {};
    g_carcass = {};
    g_grade = {};
    g_text_event = {};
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
    if (status == VISE_OK)
        status = host->subscribe_event(host->ctx, view("reel_leonida.fish_carry.ui_row"),
                                       &on_ui_row, nullptr, &g_ui_row);
    if (status == VISE_OK)
        status = host->subscribe_event(host->ctx, view("reel_leonida.fish_carry.trace"), &on_trace,
                                       nullptr, &g_trace_event);
    if (status == VISE_OK)
        status = host->subscribe_event(host->ctx, view("reel_leonida.fish_carry.loot_like"),
                                       &on_loot_like, nullptr, &g_loot_like);
    if (status == VISE_OK)
        status = host->subscribe_event(host->ctx, view("reel_leonida.fish_carry.carcass"), &on_carcass,
                                       nullptr, &g_carcass);
    if (status == VISE_OK)
        status = host->subscribe_event(host->ctx, view("reel_leonida.fish_carry.grade"), &on_grade, nullptr,
                                       &g_grade);
    if (status == VISE_OK)
        status = host->subscribe_event(host->ctx, view("reel_leonida.fish_carry.text"), &on_text, nullptr,
                                       &g_text_event);
    if (status == VISE_OK)
        status = host->subscribe_event(host->ctx, view("reel_leonida.fish_carry.session"), &on_session, nullptr,
                                       &g_session_event);
    if (status != VISE_OK) {
        unsubscribe_all(host);
        g_game.bind(nullptr);
        return status;
    }

    crash_watch();
    launch_items_start();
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
    ui_row_reset();
    carcass_reset();
    loot_like_reset();
    g_game.bind(nullptr); // nothing below reaches the host any more
    g_carry.clear_all();
}
