// fish-tap: reads the game's own catch weight through VISE's native tracer.
//
// Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
//
// This file is the whole behaviour of the plugin and has no Windows code in it, so the
// same logic runs in the unit test (tests/tap_test.cpp) against a fake tracer.
//
// What it does, in order:
//   1. Does nothing until a Luau script asks for it ("arm") with a lease in milliseconds.
//   2. While the lease is live, it turns the VISE tracer on with an allow-list of two
//      natives and reads new hits a few times a second.
//   3. Each hit is sent to Luau as a VISE event.
//   4. When the lease runs out it turns the tracer off and puts its settings back.
//
// It never patches the game. The only hook involved is VISE's own tracer hook, which
// VISE installs while the tracer is on and removes when it is off.
#pragma once

#include <vise/native_tracer.hpp>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>
#include <string_view>

namespace fishtap {

inline constexpr const char* kVersion = "0.1.0";

// STATS::_STAT_FISH_CAUGHT, signature h,u32,f32-> (fish ped, size-class hash, weight lb).
// A handle is two 64-bit cells, so the call has four argument cells:
//   args[0] handle lo, args[1] handle hi, args[2] size class, args[3] weight.
inline constexpr uint64_t kStatFishCaught = 0x214712413F4F66B0ull;
// STATS::_STAT_FISH_WEIGHED, listed by VISE as u32,i32,f32->. Meaning unconfirmed.
// Forwarded raw so we can learn what it carries. Nothing depends on it.
inline constexpr uint64_t kStatFishWeighed = 0xF43F1E4BF0A2108Cull;

inline constexpr const char* kEventStatus = "reel_leonida.fish_tap.status";
inline constexpr const char* kEventCatch = "reel_leonida.fish_tap.catch";
inline constexpr const char* kEventWeighed = "reel_leonida.fish_tap.weighed";
inline constexpr const char* kEventArm = "reel_leonida.fish_tap.arm";
inline constexpr const char* kEventQuery = "reel_leonida.fish_tap.query";

inline constexpr double kMaxLeaseMs = 60000.0;
inline constexpr double kPollIntervalMs = 50.0;
inline constexpr double kClaimRetryMs = 1000.0;
inline constexpr uint32_t kMaxEventsPerPoll = 32;

enum class State {
    Idle,        // loaded, tracer untouched, waiting for an arm request
    Armed,       // we turned the tracer on and are reading it
    Busy,        // someone else is using the tracer right now; we keep our hands off
    Yielded,     // someone else took the tracer while we had it; off for this session
    Unavailable, // this VISE build has no usable tracer; off for this session
};

inline const char* state_name(State s) noexcept
{
    switch (s) {
    case State::Idle: return "idle";
    case State::Armed: return "armed";
    case State::Busy: return "busy";
    case State::Yielded: return "yielded";
    case State::Unavailable: return "unavailable";
    }
    return "unknown";
}

// Where the plugin's output goes. The real plugin sends to the VISE host; the test records.
struct Sink {
    virtual ~Sink() = default;
    virtual void emit(std::string_view name, std::string_view json) = 0;
    virtual void log(bool warning, std::string_view message) = 0;
};

// Returns true and fills *out when the tracer bridge exists.
using TracerResolver = bool (*)(vise_native_tracer_api_v1* out);

class Tap {
public:
    Tap(Sink& sink, TracerResolver resolver) noexcept : sink_(&sink), resolve_(resolver) {}

    [[nodiscard]] State state() const noexcept { return state_; }
    [[nodiscard]] bool owns_tracer() const noexcept { return owned_; }

    // A Luau script asks for exact weights for the next lease_ms milliseconds.
    // Zero or less ends the lease now. The script repeats the request while a rod is out,
    // so a script that stops or reloads lets the lease run out on its own.
    void arm(double lease_ms) noexcept
    {
        if (!(lease_ms > 0.0)) {
            lease_ms_ = 0.0;
            return;
        }
        lease_ms_ = std::min(lease_ms, kMaxLeaseMs);
        claim_wait_ms_ = 0.0; // try on the next tick, not up to a second later
    }

    void publish_status() noexcept
    {
        char json[256];
        std::snprintf(json, sizeof json,
                      "{\"plugin\":\"fish-tap\",\"version\":\"%s\",\"state\":\"%s\",\"reason\":\"%s\"}",
                      kVersion, state_name(state_), reason_);
        sink_->emit(kEventStatus, json);
    }

    void tick(double dt_seconds) noexcept
    {
        const double dt_ms = (dt_seconds > 0.0 && dt_seconds < 60.0) ? dt_seconds * 1000.0 : 0.0;
        if (lease_ms_ > 0.0)
            lease_ms_ = std::max(0.0, lease_ms_ - dt_ms);
        const bool wanted = lease_ms_ > 0.0;

        if (state_ == State::Yielded || state_ == State::Unavailable)
            return;

        if (owned_) {
            poll_wait_ms_ -= dt_ms;
            if (poll_wait_ms_ <= 0.0 || !wanted) {
                poll_wait_ms_ = kPollIntervalMs;
                if (!poll())
                    return; // yielded inside poll()
            }
            if (!wanted) {
                release();
                set_state(State::Idle, "lease_ended");
            }
            return;
        }

        if (!wanted) {
            if (state_ == State::Busy)
                set_state(State::Idle, "lease_ended");
            return;
        }
        claim_wait_ms_ -= dt_ms;
        if (claim_wait_ms_ > 0.0)
            return;
        claim_wait_ms_ = kClaimRetryMs;
        try_claim();
    }

    // Plugin unload. Puts the tracer back only if it is still ours.
    void shutdown() noexcept
    {
        lease_ms_ = 0.0;
        if (owned_ && still_ours(nullptr))
            release();
        owned_ = false;
    }

private:
    void set_state(State s, const char* reason) noexcept
    {
        if (state_ == s && std::strcmp(reason_, reason) == 0)
            return;
        state_ = s;
        reason_ = reason;
        char line[160];
        std::snprintf(line, sizeof line, "fish-tap: %s (%s)", state_name(s), reason);
        sink_->log(s == State::Yielded || s == State::Unavailable, line);
        publish_status();
    }

    void try_claim() noexcept
    {
        if (!have_api_) {
            vise_native_tracer_api_v1 api{};
            if (!resolve_ || !resolve_(&api))
                return set_state(State::Unavailable, "no_tracer_in_this_vise");
            if (api.version != VISE_NATIVE_TRACER_API_VERSION || api.size < sizeof api ||
                !api.is_enabled || !api.set_enabled || !api.set_flags || !api.add_allow ||
                !api.clear_filters || !api.clear_records || !api.stats || !api.snapshot_recent)
                return set_state(State::Unavailable, "tracer_version_mismatch");
            api_ = api;
            have_api_ = true;
        }

        // Someone else has it on (vise.ini [tracer] enabled = true, or another tool).
        if (api_.is_enabled(api_.ctx))
            return set_state(State::Busy, "tracer_in_use");
        // Off, but holding someone's capture that they may still want to dump.
        vise_native_trace_stats_v1 st{};
        api_.stats(api_.ctx, &st);
        if (st.recorded_events != 0 || st.unique_hashes != 0)
            return set_state(State::Busy, "tracer_holds_records");

        api_.set_flags(api_.ctx, 0, 1, 0, 0); // named natives too, game calls only, no throttle
        api_.clear_filters(api_.ctx);
        const bool allowed = api_.add_allow(api_.ctx, kStatFishCaught) == VISE_OK &&
                             api_.add_allow(api_.ctx, kStatFishWeighed) == VISE_OK;
        api_.clear_records(api_.ctx);
        if (allowed)
            api_.set_enabled(api_.ctx, 1);
        owned_ = true;
        last_seq_ = 0;
        poll_wait_ms_ = kPollIntervalMs;

        st = {};
        api_.stats(api_.ctx, &st);
        if (!allowed || !st.enabled || !st.game_hook_active) {
            // VISE could not hook the game's native dispatch on this build.
            release();
            return set_state(State::Unavailable,
                             allowed ? "game_hook_unavailable" : "allow_list_failed");
        }
        set_state(State::Armed, "ok");
    }

    void release() noexcept
    {
        if (!have_api_)
            return;
        api_.set_enabled(api_.ctx, 0);
        api_.clear_filters(api_.ctx);
        api_.clear_records(api_.ctx);
        api_.set_flags(api_.ctx, 0, 1, 1, 0); // VISE's own defaults
        owned_ = false;
    }

    // True while the tracer still looks the way we left it.
    bool still_ours(vise_native_trace_stats_v1* out) noexcept
    {
        vise_native_trace_stats_v1 st{};
        api_.stats(api_.ctx, &st);
        if (out)
            *out = st;
        if (!st.enabled)
            return fail_reason("tracer_turned_off_by_other");
        if (st.recorded_events < last_seq_)
            return fail_reason("records_cleared_by_other");
        if (st.unique_hashes > 2)
            return fail_reason("filters_changed_by_other");
        return true;
    }

    bool fail_reason(const char* reason) noexcept
    {
        yield_reason_ = reason;
        return false;
    }

    // Another tool is now using the tracer. Leave every setting as that tool has it.
    bool yield() noexcept
    {
        owned_ = false;
        lease_ms_ = 0.0;
        set_state(State::Yielded, yield_reason_);
        return false;
    }

    bool poll() noexcept
    {
        vise_native_trace_stats_v1 st{};
        if (!still_ours(&st))
            return yield();
        if (st.recorded_events == last_seq_)
            return true;

        const uint64_t fresh = st.recorded_events - last_seq_;
        if (fresh > kMaxEventsPerPoll) {
            // Two natives that fire once per catch cannot do this. Something else is writing.
            yield_reason_ = "unexpected_event_volume";
            return yield();
        }
        vise_native_trace_event_v1 events[kMaxEventsPerPoll]{};
        const uint32_t got = api_.snapshot_recent(api_.ctx, events, static_cast<uint32_t>(fresh));
        for (uint32_t i = 0; i < got; ++i) {
            const auto& e = events[i];
            if (e.seq <= last_seq_)
                continue;
            if (e.hash == kStatFishCaught)
                emit_catch(e);
            else if (e.hash == kStatFishWeighed)
                emit_weighed(e);
            else {
                yield_reason_ = "filters_changed_by_other";
                return yield();
            }
            last_seq_ = e.seq;
        }
        last_seq_ = std::max(last_seq_, st.recorded_events);
        return true;
    }

    static float cell_f32(uint64_t cell) noexcept
    {
        const auto bits = static_cast<uint32_t>(cell);
        float value = 0.0f;
        std::memcpy(&value, &bits, sizeof value);
        return value;
    }

    // JSON has no NaN or infinity, so a float that is not finite goes out as null.
    static void number(char* out, std::size_t cap, float value) noexcept
    {
        if (std::isfinite(value))
            std::snprintf(out, cap, "%.9g", static_cast<double>(value));
        else
            std::snprintf(out, cap, "null");
    }

    void emit_catch(const vise_native_trace_event_v1& e) noexcept
    {
        // 64-bit values go out as hex strings: a JSON number is a double and would lose bits.
        char weight[32];
        number(weight, sizeof weight, cell_f32(e.args[3]));
        char json[512];
        std::snprintf(json, sizeof json,
                      "{\"seq\":%llu,\"t_us\":%llu,\"arg_count\":%u,"
                      "\"handle_lo\":\"0x%016llX\",\"handle_hi\":\"0x%016llX\","
                      "\"size_class\":\"0x%08X\",\"weight_lb\":%s,\"shape_ok\":%s,"
                      "\"args\":[\"0x%016llX\",\"0x%016llX\",\"0x%016llX\",\"0x%016llX\"]}",
                      static_cast<unsigned long long>(e.seq),
                      static_cast<unsigned long long>(e.timestamp_us), e.arg_count,
                      static_cast<unsigned long long>(e.args[0]),
                      static_cast<unsigned long long>(e.args[1]),
                      static_cast<unsigned>(static_cast<uint32_t>(e.args[2])), weight,
                      e.arg_count == 4 ? "true" : "false",
                      static_cast<unsigned long long>(e.args[0]),
                      static_cast<unsigned long long>(e.args[1]),
                      static_cast<unsigned long long>(e.args[2]),
                      static_cast<unsigned long long>(e.args[3]));
        sink_->emit(kEventCatch, json);
    }

    void emit_weighed(const vise_native_trace_event_v1& e) noexcept
    {
        char f2[32];
        number(f2, sizeof f2, cell_f32(e.args[2]));
        char json[512];
        std::snprintf(json, sizeof json,
                      "{\"seq\":%llu,\"t_us\":%llu,\"arg_count\":%u,"
                      "\"u32_0\":\"0x%08X\",\"i32_1\":%d,\"f32_2\":%s,"
                      "\"args\":[\"0x%016llX\",\"0x%016llX\",\"0x%016llX\",\"0x%016llX\"]}",
                      static_cast<unsigned long long>(e.seq),
                      static_cast<unsigned long long>(e.timestamp_us), e.arg_count,
                      static_cast<unsigned>(static_cast<uint32_t>(e.args[0])),
                      static_cast<int>(static_cast<int32_t>(static_cast<uint32_t>(e.args[1]))), f2,
                      static_cast<unsigned long long>(e.args[0]),
                      static_cast<unsigned long long>(e.args[1]),
                      static_cast<unsigned long long>(e.args[2]),
                      static_cast<unsigned long long>(e.args[3]));
        sink_->emit(kEventWeighed, json);
    }

    Sink* sink_;
    TracerResolver resolve_ = nullptr;
    vise_native_tracer_api_v1 api_{};
    bool have_api_ = false;
    bool owned_ = false;
    State state_ = State::Idle;
    const char* reason_ = "loaded";
    const char* yield_reason_ = "";
    double lease_ms_ = 0.0;
    double poll_wait_ms_ = 0.0;
    double claim_wait_ms_ = 0.0;
    uint64_t last_seq_ = 0;
};

} // namespace fishtap
