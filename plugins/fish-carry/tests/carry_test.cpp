// Unit test for carry.hpp against a fake game. Runs on the build machine (no game needed).
#include "../src/carry.hpp"

#include <cstdio>
#include <string>
#include <vector>

namespace {

int g_failed = 0;
#define CHECK(cond) \
    do { if (!(cond)) { std::printf("FAIL %s:%d  %s\n", __FILE__, __LINE__, #cond); ++g_failed; } } while (0)

constexpr uint64_t kMackerel = 0xC70D3751ADB2F360ull;
constexpr uint64_t kSnapper = 0x16F688DD327AB1AFull;
constexpr uint32_t kIguanaCarry = 0xF0B34B1Bu;
constexpr uint32_t kSnakeCarry = 0xAAD2B3EDu;

struct FakeGame final : fishcarry::Game {
    bool build = true;
    fishcarry::HookResult hook_answer = fishcarry::HookResult::Ok;
    int known_answer = 1; // 1 known, 0 unknown, -1 cannot tell
    int hook_calls = 0;
    std::vector<std::string> events, logs;

    bool build_ok() override { return build; }
    fishcarry::HookResult install_hook() override { ++hook_calls; return hook_answer; }
    int config_known(uint32_t) override { return known_answer; }
    void emit(std::string_view name, std::string_view json) override
    {
        events.push_back(std::string(name) + " " + std::string(json));
    }
    void log(bool, std::string_view message) override { logs.emplace_back(message); }
};

bool has(const std::string& text, const char* part) { return text.find(part) != std::string::npos; }

void test_parse()
{
    uint64_t v[2]{};
    CHECK(fishcarry::parse_hex("\"0xC70D3751ADB2F360 0xF0B34B1B\"", v, 2) == 2);
    CHECK(v[0] == kMackerel && v[1] == kIguanaCarry);
    CHECK(fishcarry::parse_hex("{\"model\":\"0x16F688DD327AB1AF\",\"config\":\"0xaad2b3ed\"}", v, 2) == 2);
    CHECK(v[0] == kSnapper && v[1] == kSnakeCarry);
    CHECK(fishcarry::parse_hex("", v, 2) == 0);
    CHECK(fishcarry::parse_hex("12 0x", v, 2) == 0);                    // no digits after 0x
    CHECK(fishcarry::parse_hex("0x12345678901234567", v, 2) == 0);      // 17 digits: too long
    CHECK(fishcarry::parse_hex("0x1 0x2 0x3", v, 2) == 2);              // extra tokens ignored
}

void test_rows()
{
    fishcarry::Rows rows;
    uint32_t out = 0;
    CHECK(!rows.find(kMackerel, &out));
    CHECK(rows.set(kMackerel, kIguanaCarry));
    CHECK(rows.find(kMackerel, &out) && out == kIguanaCarry);
    CHECK(rows.set(kMackerel, kSnakeCarry)); // same model: the row is changed, not added
    CHECK(rows.size() == 1 && rows.find(kMackerel, &out) && out == kSnakeCarry);
    CHECK(rows.set(kSnapper, kIguanaCarry));
    CHECK(rows.size() == 2);
    CHECK(rows.clear(kMackerel));
    CHECK(rows.size() == 1 && !rows.find(kMackerel, &out));
    CHECK(rows.find(kSnapper, &out) && out == kIguanaCarry); // the moved row still answers
    CHECK(!rows.clear(kMackerel));
    CHECK(!rows.set(0, kIguanaCarry) && !rows.set(kMackerel, 0)); // zero means "no row"
    for (uint64_t i = 1; rows.size() < fishcarry::kMaxRows; ++i)
        CHECK(rows.set(0x1000 + i, kIguanaCarry));
    CHECK(!rows.set(0x9999, kIguanaCarry)); // full
    CHECK(rows.set(kSnapper, kSnakeCarry)); // a change still works when full
    rows.clear_all();
    CHECK(rows.size() == 0 && !rows.find(kSnapper, &out));
}

void test_set_installs_hook_once_and_answers()
{
    FakeGame game;
    fishcarry::Carry carry(game);
    uint32_t out = 0;
    CHECK(!carry.lookup(kMackerel, fishcarry::kKindAnimal, &out)); // nothing until asked
    CHECK(game.hook_calls == 0);                                  // and no hook until asked

    CHECK(carry.set(kMackerel, kIguanaCarry));
    CHECK(game.hook_calls == 1);
    CHECK(carry.lookup(kMackerel, fishcarry::kKindAnimal, &out) && out == kIguanaCarry);
    CHECK(!carry.lookup(kMackerel, 0, &out)); // only the animal table is answered for
    CHECK(!carry.lookup(kMackerel, 2, &out));
    CHECK(!carry.lookup(kSnapper, fishcarry::kKindAnimal, &out));

    CHECK(carry.set(kSnapper, kSnakeCarry));
    CHECK(game.hook_calls == 1); // already in place
    CHECK(has(game.events.back(), "\"state\":\"ready\""));
    CHECK(has(game.events.back(), "\"rows\":2"));
    CHECK(has(game.events.back(), "\"hits\":1"));

    carry.clear(kMackerel);
    CHECK(!carry.lookup(kMackerel, fishcarry::kKindAnimal, &out));
    carry.clear_all();
    CHECK(!carry.lookup(kSnapper, fishcarry::kKindAnimal, &out));
    CHECK(has(game.events.back(), "\"rows\":0"));
}

void test_refusals()
{
    {
        FakeGame game;
        game.build = false;
        fishcarry::Carry carry(game);
        CHECK(!carry.set(kMackerel, kIguanaCarry));
        CHECK(game.hook_calls == 0);
        CHECK(has(game.events.back(), "\"state\":\"off\"") && has(game.events.back(), "wrong_game_build"));
    }
    {
        FakeGame game;
        game.known_answer = 0;
        fishcarry::Carry carry(game);
        CHECK(!carry.set(kMackerel, 0x12345678u));
        CHECK(game.hook_calls == 0);
        CHECK(has(game.events.back(), "unknown_config"));
        game.known_answer = -1;
        CHECK(!carry.set(kMackerel, kIguanaCarry));
        CHECK(has(game.events.back(), "game_not_ready"));
        game.known_answer = 1;
        CHECK(carry.set(kMackerel, kIguanaCarry)); // a refusal is not final
    }
    {
        FakeGame game;
        game.hook_answer = fishcarry::HookResult::Refused;
        fishcarry::Carry carry(game);
        uint32_t out = 0;
        CHECK(!carry.set(kMackerel, kIguanaCarry));
        CHECK(has(game.events.back(), "\"state\":\"off\"") && has(game.events.back(), "hook_refused"));
        CHECK(!carry.set(kSnapper, kIguanaCarry));
        CHECK(game.hook_calls == 1); // refused once: not asked again this session
        CHECK(!carry.lookup(kMackerel, fishcarry::kKindAnimal, &out));
    }
}

void test_hook_retry()
{
    FakeGame game;
    game.hook_answer = fishcarry::HookResult::Later;
    fishcarry::Carry carry(game);
    CHECK(carry.set(kMackerel, kIguanaCarry)); // accepted: the row waits for the hook
    CHECK(has(game.events.back(), "\"state\":\"waiting\""));
    carry.tick(0.5);
    CHECK(game.hook_calls == 1); // not every tick
    carry.tick(0.6);
    CHECK(game.hook_calls == 2);
    game.hook_answer = fishcarry::HookResult::Ok;
    carry.tick(1.1);
    CHECK(game.hook_calls == 3);
    CHECK(has(game.events.back(), "\"state\":\"ready\""));
    carry.tick(5.0);
    CHECK(game.hook_calls == 3);

    FakeGame stuck;
    stuck.hook_answer = fishcarry::HookResult::Later;
    fishcarry::Carry never(stuck);
    CHECK(never.set(kMackerel, kIguanaCarry));
    for (int i = 0; i < 100; ++i)
        never.tick(1.1);
    CHECK(stuck.hook_calls == 1 + fishcarry::kHookRetries); // gives up
    CHECK(has(stuck.events.back(), "\"state\":\"off\"") && has(stuck.events.back(), "hook_busy"));
}

} // namespace

int main()
{
    test_parse();
    test_rows();
    test_set_installs_hook_once_and_answers();
    test_refusals();
    test_hook_retry();
    if (g_failed == 0)
        std::printf("carry_test: all checks passed\n");
    return g_failed == 0 ? 0 : 1;
}
