// Unit test for tap.hpp against a fake tracer. Runs on the build machine (no game needed).
#include "../src/tap.hpp"

#include <cstdio>
#include <string>
#include <vector>

namespace {

int g_failed = 0;
#define CHECK(cond) \
    do { if (!(cond)) { std::printf("FAIL %s:%d  %s\n", __FILE__, __LINE__, #cond); ++g_failed; } } while (0)

// Behaves like VISE's NativeTracer as far as the plugin can tell.
struct FakeTracer {
    bool enabled = false, hook_ok = true;
    uint32_t unnamed = 0, game = 1, mods = 1, dedupe = 0;
    std::vector<uint64_t> allow;
    std::vector<vise_native_trace_event_v1> ring;
    uint64_t emitted = 0, unique = 0;
    int set_enabled_calls = 0, clear_filter_calls = 0;

    void game_call(uint64_t hash, uint64_t a0, uint64_t a1, uint64_t a2, uint64_t a3, uint32_t argc)
    {
        if (!enabled)
            return;
        if (!allow.empty() && std::find(allow.begin(), allow.end(), hash) == allow.end())
            return;
        vise_native_trace_event_v1 e{};
        e.seq = ++emitted;
        e.hash = hash;
        e.source = VISE_NATIVE_TRACE_GAME_SCRIPT;
        e.arg_count = argc;
        e.args[0] = a0; e.args[1] = a1; e.args[2] = a2; e.args[3] = a3;
        ring.push_back(e);
        unique = std::max<uint64_t>(unique, 1);
    }

    vise_native_tracer_api_v1 api()
    {
        vise_native_tracer_api_v1 a{};
        a.size = sizeof a;
        a.version = VISE_NATIVE_TRACER_API_VERSION;
        a.ctx = this;
        a.is_enabled = [](void* p) -> uint32_t { return self(p).enabled; };
        a.set_enabled = [](void* p, uint32_t on) { self(p).enabled = on != 0; ++self(p).set_enabled_calls; };
        a.set_flags = [](void* p, uint32_t u, uint32_t g, uint32_t m, uint32_t d) {
            self(p).unnamed = u; self(p).game = g; self(p).mods = m; self(p).dedupe = d;
        };
        a.add_allow = [](void* p, uint64_t h) { self(p).allow.push_back(h); return VISE_OK; };
        a.add_block = [](void*, uint64_t) { return VISE_OK; };
        a.clear_filters = [](void* p) { self(p).allow.clear(); ++self(p).clear_filter_calls; };
        a.clear_records = [](void* p) { self(p).ring.clear(); self(p).emitted = 0; self(p).unique = 0; };
        a.stats = [](void* p, vise_native_trace_stats_v1* out) {
            auto& t = self(p);
            *out = {t.emitted, t.unique, t.emitted, t.ring.size(), t.enabled, t.enabled && t.hook_ok};
        };
        a.snapshot_recent = [](void* p, vise_native_trace_event_v1* out, uint32_t n) -> uint32_t {
            auto& t = self(p);
            n = static_cast<uint32_t>(std::min<size_t>(n, t.ring.size()));
            for (uint32_t i = 0; i < n; ++i)
                out[i] = t.ring[t.ring.size() - n + i];
            return n;
        };
        return a;
    }
    static FakeTracer& self(void* p) { return *static_cast<FakeTracer*>(p); }
};

FakeTracer* g_tracer = nullptr;
bool resolve(vise_native_tracer_api_v1* out)
{
    if (!g_tracer)
        return false;
    *out = g_tracer->api();
    return true;
}

struct Recorder final : fishtap::Sink {
    std::vector<std::pair<std::string, std::string>> events;
    void emit(std::string_view n, std::string_view j) override { events.emplace_back(n, j); }
    void log(bool, std::string_view) override {}
    int count(const char* name) const
    {
        int n = 0;
        for (auto& e : events) n += e.first == name;
        return n;
    }
    std::string last(const char* name) const
    {
        for (auto it = events.rbegin(); it != events.rend(); ++it)
            if (it->first == name) return it->second;
        return {};
    }
};

uint64_t f32_cell(float f)
{
    uint32_t bits;
    std::memcpy(&bits, &f, sizeof bits);
    return bits;
}

bool has(const std::string& s, const char* part) { return s.find(part) != std::string::npos; }

void run(fishtap::Tap& tap, double seconds)
{
    for (double t = 0; t < seconds; t += 1.0 / 60.0)
        tap.tick(1.0 / 60.0);
}

void test_idle_until_armed()
{
    FakeTracer tr; g_tracer = &tr;
    Recorder rec; fishtap::Tap tap{rec, &resolve};
    run(tap, 5);
    CHECK(tap.state() == fishtap::State::Idle);
    CHECK(tr.set_enabled_calls == 0 && tr.clear_filter_calls == 0); // tracer never touched
}

void test_catch_forwarded_and_released()
{
    FakeTracer tr; g_tracer = &tr;
    Recorder rec; fishtap::Tap tap{rec, &resolve};
    tap.arm(3000);
    run(tap, 0.1);
    CHECK(tap.state() == fishtap::State::Armed);
    CHECK(tr.enabled && tr.allow.size() == 2 && tr.mods == 0 && tr.game == 1);

    tr.game_call(0x1111, 1, 2, 3, 4, 4); // filtered out by the allow-list
    tr.game_call(fishtap::kStatFishCaught, 0xAABBCCDD00112233ull, 0x0000000000000042ull,
                 0xDEADBEEFull, f32_cell(16.0625f), 4); // permit, 16 lb 1 oz
    run(tap, 0.2);
    CHECK(rec.count(fishtap::kEventCatch) == 1);
    const auto json = rec.last(fishtap::kEventCatch);
    CHECK(has(json, "\"handle_lo\":\"0xAABBCCDD00112233\""));
    CHECK(has(json, "\"handle_hi\":\"0x0000000000000042\""));
    CHECK(has(json, "\"size_class\":\"0xDEADBEEF\""));
    CHECK(has(json, "\"weight_lb\":16.0625"));
    CHECK(has(json, "\"shape_ok\":true"));

    tr.game_call(fishtap::kStatFishWeighed, 7, 0xFFFFFFFFull, f32_cell(2.5f), 0, 3);
    run(tap, 0.2);
    CHECK(rec.count(fishtap::kEventWeighed) == 1);
    CHECK(has(rec.last(fishtap::kEventWeighed), "\"i32_1\":-1"));
    CHECK(has(rec.last(fishtap::kEventWeighed), "\"f32_2\":2.5"));
    CHECK(rec.count(fishtap::kEventCatch) == 1); // no repeats

    run(tap, 4); // lease runs out
    CHECK(tap.state() == fishtap::State::Idle);
    CHECK(!tr.enabled && tr.allow.empty() && tr.emitted == 0 && tr.mods == 1 && tr.unnamed == 0);
}

void test_lease_renewal_keeps_it_on()
{
    FakeTracer tr; g_tracer = &tr;
    Recorder rec; fishtap::Tap tap{rec, &resolve};
    for (int i = 0; i < 10; ++i) { tap.arm(3000); run(tap, 2); }
    CHECK(tap.state() == fishtap::State::Armed);
    CHECK(tr.set_enabled_calls == 1); // turned on once, not toggled
    tap.arm(0);
    run(tap, 0.1);
    CHECK(tap.state() == fishtap::State::Idle && !tr.enabled);
}

void test_busy_when_someone_else_has_it()
{
    FakeTracer tr; g_tracer = &tr;
    tr.enabled = true; // e.g. vise.ini [tracer] enabled = true
    tr.game_call(0x2222, 0, 0, 0, 0, 0);
    Recorder rec; fishtap::Tap tap{rec, &resolve};
    tap.arm(5000);
    run(tap, 3);
    CHECK(tap.state() == fishtap::State::Busy);
    CHECK(tr.enabled && tr.set_enabled_calls == 0 && tr.clear_filter_calls == 0 && tr.emitted == 1);

    tr.enabled = false; // they stop, but their capture is still there to dump
    tap.arm(5000);
    run(tap, 3);
    CHECK(tap.state() == fishtap::State::Busy && tr.emitted == 1 && tr.set_enabled_calls == 0);

    tr.ring.clear(); tr.emitted = 0; tr.unique = 0; // they clear it: now it is free
    tap.arm(5000);
    run(tap, 2);
    CHECK(tap.state() == fishtap::State::Armed);
}

void test_yield_when_taken_over()
{
    {   // another tool clears the filters and starts capturing everything
        FakeTracer tr; g_tracer = &tr;
        Recorder rec; fishtap::Tap tap{rec, &resolve};
        tap.arm(60000); run(tap, 0.1);
        tr.allow.clear();
        const int toggles = tr.set_enabled_calls, clears = tr.clear_filter_calls;
        tr.game_call(0x3333, 0, 0, 0, 0, 0);
        run(tap, 0.2);
        CHECK(tap.state() == fishtap::State::Yielded);
        CHECK(tr.enabled && tr.set_enabled_calls == toggles && tr.clear_filter_calls == clears);
        CHECK(tr.emitted == 1); // their record is untouched
        tap.arm(60000); run(tap, 3);
        CHECK(tap.state() == fishtap::State::Yielded); // stays off for the session
        tap.shutdown();
        CHECK(tr.enabled && tr.emitted == 1); // shutdown leaves their tracer alone too
    }
    {   // another tool turns the tracer off
        FakeTracer tr; g_tracer = &tr;
        Recorder rec; fishtap::Tap tap{rec, &resolve};
        tap.arm(60000); run(tap, 0.1);
        tr.enabled = false;
        const int clears = tr.clear_filter_calls;
        run(tap, 0.2);
        CHECK(tap.state() == fishtap::State::Yielded && tr.clear_filter_calls == clears);
    }
    {   // another tool clears the records
        FakeTracer tr; g_tracer = &tr;
        Recorder rec; fishtap::Tap tap{rec, &resolve};
        tap.arm(60000); run(tap, 0.1);
        tr.game_call(fishtap::kStatFishCaught, 1, 0, 2, f32_cell(1.0f), 4);
        run(tap, 0.2);
        tr.ring.clear(); tr.emitted = 0; tr.unique = 0;
        run(tap, 0.2);
        CHECK(tap.state() == fishtap::State::Yielded);
    }
}

void test_unavailable()
{
    {   // VISE without a tracer
        g_tracer = nullptr;
        Recorder rec; fishtap::Tap tap{rec, &resolve};
        tap.arm(5000); run(tap, 0.1);
        CHECK(tap.state() == fishtap::State::Unavailable);
        CHECK(has(rec.last(fishtap::kEventStatus), "no_tracer_in_this_vise"));
    }
    {   // tracer exists but VISE cannot hook this game build
        FakeTracer tr; tr.hook_ok = false; g_tracer = &tr;
        Recorder rec; fishtap::Tap tap{rec, &resolve};
        tap.arm(5000); run(tap, 0.1);
        CHECK(tap.state() == fishtap::State::Unavailable);
        CHECK(!tr.enabled && tr.allow.empty() && tr.mods == 1); // put back
    }
}

void test_shutdown_releases()
{
    FakeTracer tr; g_tracer = &tr;
    Recorder rec; fishtap::Tap tap{rec, &resolve};
    tap.arm(60000); run(tap, 0.1);
    CHECK(tr.enabled);
    tap.shutdown();
    CHECK(!tr.enabled && tr.allow.empty() && tr.mods == 1);
}

void test_bad_float_is_null()
{
    FakeTracer tr; g_tracer = &tr;
    Recorder rec; fishtap::Tap tap{rec, &resolve};
    tap.arm(60000); run(tap, 0.1);
    tr.game_call(fishtap::kStatFishCaught, 1, 0, 2, 0x7FC00000ull, 3); // NaN, wrong arg count
    run(tap, 0.2);
    CHECK(has(rec.last(fishtap::kEventCatch), "\"weight_lb\":null"));
    CHECK(has(rec.last(fishtap::kEventCatch), "\"shape_ok\":false"));
}

} // namespace

int main()
{
    test_idle_until_armed();
    test_catch_forwarded_and_released();
    test_lease_renewal_keeps_it_on();
    test_busy_when_someone_else_has_it();
    test_yield_when_taken_over();
    test_unavailable();
    test_shutdown_releases();
    test_bad_float_is_null();
    std::printf(g_failed ? "%d check(s) failed\n" : "all fish-tap tests passed\n", g_failed);
    return g_failed ? 1 : 0;
}
