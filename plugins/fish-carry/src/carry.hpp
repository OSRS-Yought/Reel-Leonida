// fish-carry: lets the mod choose how the game carries a fish.
//
// Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
// RESEARCH BUILD: the idea is unproven in game. See README.md.
//
// Background (research/carry-internals/README.md): GTA VI keeps a table of animal models,
// each with a "carry config" (how a dead one is picked up and held). Every land animal,
// bird and reptile is in it. No fish is, so a dead fish falls through to a generic rule and
// is slung over the shoulder like a deer. The game reads that table through one small
// function. This plugin puts a function of its own in front of it (through VISE's hook
// API) that answers for the models the mod names and passes every other question on.
//
// This file is the whole behaviour and has no Windows code in it, so the same logic runs
// in the unit test (tests/carry_test.cpp) against a fake game.
//
// What it does, in order:
//   1. Nothing at all until a Luau script sends "set" with a model and a carry config.
//   2. On the first accepted "set" it asks VISE to hook the table lookup.
//   3. While hooked, a lookup for a named model in the animal table gets the named config.
//   4. "clear" forgets rows. The hook stays (it only passes calls on) until VISE removes
//      it when the plugin stops.
#pragma once

#include <atomic>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <string_view>

namespace fishcarry {

inline constexpr const char* kVersion = "0.0.36-research";

// The one game build this was read from: GTA VI 1.0.2.1, game_scarlett_master.exe.
inline constexpr uint64_t kImageSize = 184995840ull;
inline constexpr uint32_t kCoffTimestamp = 0x6AF783D4u;

// bool lookup(manager*, uint32_t* out_config, uint64_t model_key, uint32_t kind, bool alt)
// kind 0 = props, 1 = animals and people, 2 = a third table that is empty in this build.
inline constexpr uint64_t kLookupRva = 0xA35100ull;
inline constexpr uint8_t kLookupStart[16] = {0x41, 0x57, 0x41, 0x56, 0x56, 0x57, 0x53, 0x48,
                                             0x83, 0xEC, 0x30, 0xC7, 0x02, 0x00, 0x00, 0x00};
inline constexpr uint32_t kKindAnimal = 1;

// The carry manager: a pointer at this offset in the image. Its first map (pointer at +8,
// 16-bit count at +0x10, 16-byte rows that start with the config's hash) lists every carry
// config the game has loaded. Only read, to refuse a config the game does not know.
inline constexpr uint64_t kManagerRva = 0xAB7F988ull;
inline constexpr uint64_t kConfigMapPtr = 0x08, kConfigMapCount = 0x10;

inline constexpr const char* kEventSet = "reel_leonida.fish_carry.set";
inline constexpr const char* kEventClear = "reel_leonida.fish_carry.clear";
inline constexpr const char* kEventQuery = "reel_leonida.fish_carry.query";
inline constexpr const char* kEventStatus = "reel_leonida.fish_carry.status";

inline constexpr const char* kEventKinds = "reel_leonida.fish_carry.kinds";

// "resolve": a script handle to the character's address. Two game functions, both read-only:
// CPed* from_handle(const uint64_t handle[2]) and void* skeleton_state_of(CPed*). Addresses
// and first bytes as VISE 0.9.0 has them for this build (core_dll.cpp, AnimPoseBridge).
inline constexpr const char* kEventResolve = "reel_leonida.fish_carry.resolve";
inline constexpr const char* kEventResolved = "reel_leonida.fish_carry.resolved";
inline constexpr uint64_t kPedFromHandleRva = 0x0526E340ull;
inline constexpr uint8_t kPedFromHandleStart[16] = {0x56, 0x48, 0x83, 0xEC, 0x20, 0xE8, 0x86, 0x8F,
                                                    0x1C, 0xFB, 0x48, 0x85, 0xC0, 0x74, 0x1E, 0x48};
inline constexpr uint64_t kPedSkeletonOfRva = 0x04E258A0ull;
inline constexpr uint8_t kPedSkeletonOfStart[16] = {0x56, 0x48, 0x83, 0xEC, 0x20, 0x48, 0x89, 0xCE,
                                                    0xE8, 0x43, 0x00, 0x00, 0x00, 0x48, 0x85, 0xC0};

inline constexpr std::size_t kMaxRows = 64;
inline constexpr std::size_t kMaxAsks = 16;
inline constexpr double kHookRetrySeconds = 1.0;
inline constexpr int kHookRetries = 10;

// Reads up to `want` numbers written as 0x… (1 to 16 hex digits) out of any text, in order.
// Returns how many it found, or 0 when a number is malformed.
inline std::size_t parse_hex(std::string_view text, uint64_t* out, std::size_t want) noexcept
{
    std::size_t found = 0;
    for (std::size_t i = 0; i + 1 < text.size() && found < want; ++i) {
        if (text[i] != '0' || (text[i + 1] != 'x' && text[i + 1] != 'X'))
            continue;
        uint64_t value = 0;
        std::size_t digits = 0, j = i + 2;
        for (; j < text.size(); ++j) {
            const char c = text[j];
            unsigned d = 0;
            if (c >= '0' && c <= '9') d = static_cast<unsigned>(c - '0');
            else if (c >= 'a' && c <= 'f') d = static_cast<unsigned>(c - 'a') + 10u;
            else if (c >= 'A' && c <= 'F') d = static_cast<unsigned>(c - 'A') + 10u;
            else break;
            if (++digits > 16)
                return 0;
            value = (value << 4) | d;
        }
        if (digits == 0)
            return 0;
        out[found++] = value;
        i = j;
    }
    return found;
}

// model -> config rows. find() is called by the game on whatever thread asks, with no
// lock; set() and clear() are only called on the script thread. A row counts only while
// both its model and its config are non-zero, and a new row is filled in before the count
// that makes it visible goes up, so a reader never sees a half-made row as a match.
class Rows {
public:
    [[nodiscard]] std::size_t size() const noexcept { return count_.load(std::memory_order_acquire); }

    [[nodiscard]] bool find(uint64_t model, uint32_t* out) const noexcept
    {
        const std::size_t n = count_.load(std::memory_order_acquire);
        for (std::size_t i = 0; i < n; ++i) {
            if (model_[i].load(std::memory_order_acquire) != model)
                continue;
            const uint32_t config = config_[i].load(std::memory_order_acquire);
            if (config == 0)
                continue;
            *out = config;
            return true;
        }
        return false;
    }

    bool set(uint64_t model, uint32_t config) noexcept
    {
        if (model == 0 || config == 0)
            return false;
        const std::size_t n = size();
        for (std::size_t i = 0; i < n; ++i) {
            if (model_[i].load(std::memory_order_relaxed) == model) {
                config_[i].store(config, std::memory_order_release);
                return true;
            }
        }
        if (n >= kMaxRows)
            return false;
        config_[n].store(config, std::memory_order_release);
        model_[n].store(model, std::memory_order_release);
        count_.store(n + 1, std::memory_order_release);
        return true;
    }

    bool clear(uint64_t model) noexcept
    {
        const std::size_t n = size();
        for (std::size_t i = 0; i < n; ++i) {
            if (model_[i].load(std::memory_order_relaxed) != model)
                continue;
            const std::size_t last = n - 1;
            // Blank the row, then move the last row into it, then shorten the list.
            config_[i].store(0, std::memory_order_release);
            if (i != last) {
                model_[i].store(model_[last].load(std::memory_order_relaxed), std::memory_order_release);
                config_[i].store(config_[last].load(std::memory_order_relaxed), std::memory_order_release);
            }
            count_.store(last, std::memory_order_release);
            config_[last].store(0, std::memory_order_release);
            model_[last].store(0, std::memory_order_release);
            return true;
        }
        return false;
    }

    void clear_all() noexcept
    {
        const std::size_t n = size();
        count_.store(0, std::memory_order_release);
        for (std::size_t i = 0; i < n; ++i) {
            config_[i].store(0, std::memory_order_release);
            model_[i].store(0, std::memory_order_release);
        }
    }

private:
    std::atomic<uint64_t> model_[kMaxRows]{};
    std::atomic<uint32_t> config_[kMaxRows]{};
    std::atomic<std::size_t> count_{0};
};

enum class HookResult {
    Ok,      // in place
    Later,   // could not be written just now; ask again
    Refused, // not this game build, no hook support, or the function is not hookable
};

// Everything the logic needs from outside. The real plugin talks to VISE and reads the
// game's memory; the test fakes it.
struct Game {
    virtual ~Game() = default;
    virtual bool build_ok() = 0;
    virtual HookResult install_hook() = 0;
    // 1 = the game has this carry config, 0 = it does not, -1 = cannot tell yet.
    virtual int config_known(uint32_t config) = 0;
    virtual void emit(std::string_view name, std::string_view json) = 0;
    virtual void log(bool warning, std::string_view message) = 0;
};

class Carry {
public:
    explicit Carry(Game& game) noexcept : game_(&game) {}

    // Called by the hook, on any thread. True = answered here; false = ask the game.
    [[nodiscard]] bool lookup(uint64_t model, uint32_t kind, uint32_t* out) noexcept
    {
        if (!hooked_.load(std::memory_order_acquire))
            return false;
        if (kind != kKindAnimal && !all_kinds_.load(std::memory_order_relaxed))
            return false;
        if (!rows_.find(model, out))
            return false;
        hits_.fetch_add(1, std::memory_order_relaxed);
        return true;
    }

    // Called by the hook, on any thread, after the GAME answered a lookup. Remembers each
    // different way the game asked about a model this plugin has a row for (research: a
    // sprint or a jump makes the game pick another carry). tick() writes them to the log.
    void note(uint64_t model, uint32_t kind, bool alt, bool found, uint32_t config) noexcept
    {
        uint32_t ours = 0;
        if (!hooked_.load(std::memory_order_acquire) || !rows_.find(model, &ours))
            return;
        const uint64_t key = (1ull << 63) | (static_cast<uint64_t>(kind & 0xFFFFu) << 40) |
                             (alt ? 1ull << 33 : 0) | (found ? 1ull << 32 : 0) | config;
        for (std::size_t i = 0; i < kMaxAsks; ++i) {
            uint64_t seen = asks_[i].load(std::memory_order_acquire);
            if (seen == 0 && asks_[i].compare_exchange_strong(seen, key)) {
                asked_.fetch_add(1, std::memory_order_release);
                return;
            }
            if (seen == key)
                return;
        }
    }

    // Script thread. True = answer every kind of lookup for a named model, not only the
    // animal kind (research).
    void set_all_kinds(bool all) noexcept
    {
        all_kinds_.store(all, std::memory_order_relaxed);
        game_->log(false, all ? "fish-carry: answering every kind of lookup"
                              : "fish-carry: answering the animal kind only");
    }

    // Script thread. Makes the game carry `model` the way `config` says.
    bool set(uint64_t model, uint32_t config) noexcept
    {
        if (off_) {
            publish_status();
            return false;
        }
        if (!game_->build_ok()) {
            turn_off("wrong_game_build");
            return false;
        }
        const int known = model != 0 && config != 0 ? game_->config_known(config) : 0;
        if (known != 1) {
            reason_ = known == 0 ? "unknown_config" : "game_not_ready";
            publish_status();
            return false;
        }
        if (!rows_.set(model, config)) {
            reason_ = "too_many_rows";
            publish_status();
            return false;
        }
        reason_ = "";
        if (!hooked_.load(std::memory_order_relaxed) && !waiting_) {
            waiting_ = true;
            retries_ = 0;
            retry_wait_ = kHookRetrySeconds;
            try_hook();
        }
        if (off_)
            return false;
        publish_status();
        return true;
    }

    void clear(uint64_t model) noexcept
    {
        rows_.clear(model);
        publish_status();
    }

    void clear_all() noexcept
    {
        rows_.clear_all();
        publish_status();
    }

    void tick(double dt_seconds) noexcept
    {
        report_asks();
        if (!waiting_ || off_)
            return;
        retry_wait_ -= (dt_seconds > 0.0 && dt_seconds < 60.0) ? dt_seconds : 0.0;
        if (retry_wait_ > 0.0)
            return;
        retry_wait_ = kHookRetrySeconds;
        if (retries_ >= kHookRetries) {
            turn_off("hook_busy");
            return;
        }
        ++retries_;
        try_hook();
        if (!waiting_ && !off_)
            publish_status();
    }

    void publish_status() noexcept
    {
        const char* state = off_ ? "off" : waiting_ ? "waiting" : hooked_.load() ? "ready" : "idle";
        char json[256];
        std::snprintf(json, sizeof json,
                      "{\"plugin\":\"fish-carry\",\"version\":\"%s\",\"state\":\"%s\",\"reason\":\"%s\","
                      "\"rows\":%u,\"hits\":%llu}",
                      kVersion, state, reason_, static_cast<unsigned>(rows_.size()),
                      static_cast<unsigned long long>(hits_.load(std::memory_order_relaxed)));
        game_->emit(kEventStatus, json);
    }

private:
    void report_asks() noexcept
    {
        const std::size_t have = asked_.load(std::memory_order_acquire);
        for (; reported_ < have && reported_ < kMaxAsks; ++reported_) {
            const uint64_t a = asks_[reported_].load(std::memory_order_acquire);
            if (a == 0)
                return; // being written just now: next tick
            char line[128];
            std::snprintf(line, sizeof line,
                          "fish-carry: the game asked kind %u alt %u about a fish -> %s 0x%08X",
                          static_cast<unsigned>((a >> 40) & 0xFFFFu),
                          static_cast<unsigned>((a >> 33) & 1u),
                          ((a >> 32) & 1u) ? "found" : "not found",
                          static_cast<unsigned>(a & 0xFFFFFFFFu));
            game_->log(false, line);
        }
    }

    void try_hook() noexcept
    {
        switch (game_->install_hook()) {
        case HookResult::Ok:
            waiting_ = false;
            hooked_.store(true, std::memory_order_release);
            game_->log(false, "fish-carry: carry table lookup hooked");
            break;
        case HookResult::Later:
            break;
        case HookResult::Refused:
            turn_off("hook_refused");
            break;
        }
    }

    // Off for the rest of the session: forgets its rows and answers nothing.
    void turn_off(const char* reason) noexcept
    {
        off_ = true;
        waiting_ = false;
        rows_.clear_all();
        reason_ = reason;
        char line[96];
        std::snprintf(line, sizeof line, "fish-carry: off for this session (%s)", reason);
        game_->log(true, line);
        publish_status();
    }

    Game* game_;
    Rows rows_;
    std::atomic<bool> hooked_{false};
    std::atomic<uint64_t> hits_{0};
    std::atomic<bool> all_kinds_{false};
    std::atomic<uint64_t> asks_[kMaxAsks]{};
    std::atomic<std::size_t> asked_{0};
    std::size_t reported_ = 0;
    bool waiting_ = false, off_ = false;
    int retries_ = 0;
    double retry_wait_ = 0.0;
    const char* reason_ = "";
};

} // namespace fishcarry
