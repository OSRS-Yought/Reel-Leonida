// Unit test for carry.hpp against a fake game. Runs on the build machine (no game needed).
#include "../src/carry.hpp"
#include "../src/pose.hpp"

#include <cstdio>
#include <cstring>
#include <map>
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

// A fake game memory: bytes at made-up addresses, laid out like build 1.0.2.1.
struct FakeMemory final : fishcarry::Memory {
    static constexpr uint64_t kManager = 0x10000, kRows = 0x20000, kObjects = 0x30000;
    std::map<uint64_t, uint8_t> bytes;
    bool ready = true, read_only = false;
    int writes = 0;

    template <class T> void put(uint64_t at, T value)
    {
        uint8_t raw[sizeof(T)];
        std::memcpy(raw, &value, sizeof(T));
        for (std::size_t i = 0; i < sizeof(T); ++i) bytes[at + i] = raw[i];
    }
    template <class T> T get(uint64_t at)
    {
        T value{};
        read(at, &value, sizeof(T));
        return value;
    }
    // Makes an action-set map of these keys, every slot zeroed, each object 0x510 apart.
    void make(std::initializer_list<uint32_t> keys)
    {
        put<uint64_t>(kManager + fishcarry::kActionMapPtr, kRows);
        put<uint16_t>(kManager + fishcarry::kActionMapCount, static_cast<uint16_t>(keys.size()));
        uint64_t i = 0;
        for (uint32_t key : keys) {
            const uint64_t object = kObjects + 0x510 * i;
            put<uint32_t>(kRows + 16 * i, key);
            put<uint64_t>(kRows + 16 * i + 8, object);
            for (uint64_t b = 0; b < 0x510; ++b) bytes[object + b] = 0;
            put<uint32_t>(object + fishcarry::kActionKey, key);
            ++i;
        }
    }
    uint64_t object(unsigned index) const { return kObjects + 0x510ull * index; }
    uint64_t pose_at(unsigned index, unsigned slot) const
    {
        return object(index) + fishcarry::kSlotFirst + fishcarry::kSlotSize * slot + fishcarry::kSlotPose;
    }

    uint64_t manager() override { return ready ? kManager : 0; }
    bool read(uint64_t address, void* out, std::size_t size) override
    {
        for (std::size_t i = 0; i < size; ++i) {
            const auto it = bytes.find(address + i);
            if (it == bytes.end()) return false;
            static_cast<uint8_t*>(out)[i] = it->second;
        }
        return true;
    }
    bool write(uint64_t address, const void* data, std::size_t size) override
    {
        if (read_only) return false;
        for (std::size_t i = 0; i < size; ++i)
            if (bytes.find(address + i) == bytes.end()) return false;
        for (std::size_t i = 0; i < size; ++i) bytes[address + i] = static_cast<const uint8_t*>(data)[i];
        ++writes;
        return true;
    }
};

constexpr uint32_t kCaimanSet = 0x66EB7C7Du, kBobcatSet = 0xE4520714u;

void test_kinds_and_asks()
{
    FakeGame game;
    fishcarry::Carry carry{game};
    CHECK(carry.set(kMackerel, kIguanaCarry));
    uint32_t out = 0;
    CHECK(!carry.lookup(kMackerel, 0, &out));          // props kind: the game answers
    carry.note(kMackerel, 0, false, true, 0x89406FF3u);
    carry.note(kMackerel, 0, false, true, 0x89406FF3u); // same ask: logged once
    carry.note(kSnapper, 0, false, true, 0x89406FF3u);  // not a named model: ignored
    carry.note(kMackerel, 2, true, false, 0);
    const std::size_t before = game.logs.size();
    carry.tick(0.016);
    CHECK(game.logs.size() == before + 2);
    CHECK(has(game.logs[before], "kind 0 alt 0 about a fish -> found 0x89406FF3"));
    CHECK(has(game.logs[before + 1], "kind 2 alt 1 about a fish -> not found 0x00000000"));
    carry.tick(0.016);
    CHECK(game.logs.size() == before + 2);
    carry.set_all_kinds(true);
    CHECK(carry.lookup(kMackerel, 0, &out) && out == kIguanaCarry);
    CHECK(!carry.lookup(kSnapper, 0, &out));
    carry.set_all_kinds(false);
    CHECK(!carry.lookup(kMackerel, 0, &out));
}

void test_parse_pose()
{
    fishcarry::PoseRequest r;
    CHECK(fishcarry::parse_pose("0x66EB7C7D 0 0.1 -0.2 0.3 10 -20 180", &r));
    CHECK(r.action == kCaimanSet && r.slot == 0);
    CHECK(r.v[0] == 0.1f && r.v[1] == -0.2f && r.v[2] == 0.3f && r.v[3] == 10.0f && r.v[4] == -20.0f && r.v[5] == 180.0f);
    CHECK(fishcarry::parse_pose("\"0xe4520714, 5, 0, 0, 0, 0, 0, 0\"", &r) && r.action == kBobcatSet && r.slot == 5);
    CHECK(!fishcarry::parse_pose("", &r));
    CHECK(!fishcarry::parse_pose("66EB7C7D 0 0 0 0 0 0 0", &r));          // no 0x
    CHECK(!fishcarry::parse_pose("0x66EB7C7D 6 0 0 0 0 0 0", &r));        // slot 6 does not exist
    CHECK(!fishcarry::parse_pose("0x66EB7C7D -1 0 0 0 0 0 0", &r));
    CHECK(!fishcarry::parse_pose("0x66EB7C7D 0 0 0 0 0 0", &r));          // one number short
    CHECK(!fishcarry::parse_pose("0x66EB7C7D 0 0 0 0 0 0 0 0", &r));      // one too many
    CHECK(!fishcarry::parse_pose("0x66EB7C7D 0 0 0 x 0 0 0", &r));
    CHECK(!fishcarry::parse_pose("0x66EB7C7D 0 0 0 nan 0 0 0", &r));
    CHECK(!fishcarry::parse_pose("0x166EB7C7D 0 0 0 0 0 0 0", &r));       // nine hex digits
    CHECK(!fishcarry::parse_pose(std::string(300, '0'), &r));
}

void test_pose_writes_and_restores()
{
    FakeMemory game;
    game.make({0x11111111u, kCaimanSet, kBobcatSet});
    // The game's own values in the caiman's slot 2, with a fourth float that must survive.
    const uint64_t at = game.pose_at(1, 2);
    const float first[8] = {0.0f, -0.1f, 0.2f, -0.05f, 0.0f, 0.0f, 180.0f, 9.0f};
    for (int i = 0; i < 8; ++i) game.put<float>(at + 4 * i, first[i]);

    fishcarry::Pose pose;
    fishcarry::PoseRequest r{kCaimanSet, 2, {0.05f, 0.1f, -0.3f, 15.0f, 0.0f, -90.0f}};
    CHECK(std::string(pose.set(game, r)).empty());
    CHECK(pose.changed() == 1);
    CHECK(game.get<float>(at) == 0.05f && game.get<float>(at + 4) == 0.1f && game.get<float>(at + 8) == -0.3f);
    CHECK(game.get<float>(at + 12) == -0.05f);                              // fourth float untouched
    CHECK(game.get<float>(at + 16) == 15.0f && game.get<float>(at + 24) == -90.0f);
    CHECK(game.get<float>(at + 28) == 9.0f);
    // The neighbours are untouched: the slot before, the slot after, the other objects.
    CHECK(game.get<float>(game.pose_at(1, 1)) == 0.0f && game.get<float>(game.pose_at(1, 3)) == 0.0f);
    CHECK(game.get<float>(game.pose_at(0, 2)) == 0.0f && game.get<float>(game.pose_at(2, 2)) == 0.0f);

    // A second change of the same slot keeps the FIRST values as what to put back.
    r.v[0] = 0.5f;
    CHECK(std::string(pose.set(game, r)).empty() && pose.changed() == 1);
    CHECK(game.get<float>(at) == 0.5f);
    fishcarry::PoseRequest other{kBobcatSet, 0, {0.0f, 0.0f, 0.1f, 0.0f, 0.0f, 0.0f}};
    CHECK(std::string(pose.set(game, other)).empty() && pose.changed() == 2);

    CHECK(pose.reset(game) == 0 && pose.changed() == 0);
    for (int i = 0; i < 8; ++i) CHECK(game.get<float>(at + 4 * i) == first[i]);
    CHECK(game.get<float>(game.pose_at(2, 0) + 8) == 0.0f);
}

void test_pose_refusals()
{
    FakeMemory game;
    game.make({kCaimanSet});
    fishcarry::Pose pose;
    const fishcarry::PoseRequest ok{kCaimanSet, 0, {0.1f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f}};

    fishcarry::PoseRequest far = ok;
    far.v[1] = 2.5f;                                                       // more than 2 m
    CHECK(std::string(pose.set(game, far)) == "out_of_range");
    far = ok;
    far.v[4] = 400.0f;
    CHECK(std::string(pose.set(game, far)) == "out_of_range");
    fishcarry::PoseRequest missing = ok;
    missing.action = kBobcatSet;
    CHECK(std::string(pose.set(game, missing)) == "unknown_action_set");

    game.ready = false;                                                    // wrong build / too early
    CHECK(std::string(pose.set(game, ok)) == "unknown_action_set");
    game.ready = true;

    // An object that does not name itself is not an action set: nothing is written.
    game.put<uint32_t>(game.object(0) + fishcarry::kActionKey, 0x12345678u);
    CHECK(std::string(pose.set(game, ok)) == "unknown_action_set");
    game.put<uint32_t>(game.object(0) + fishcarry::kActionKey, kCaimanSet);

    // Values that cannot be a position mean the layout is different: nothing is written.
    game.put<float>(game.pose_at(0, 0) + 4, 12345.0f);
    CHECK(std::string(pose.set(game, ok)) == "unexpected_layout");
    game.put<float>(game.pose_at(0, 0) + 4, 0.0f);

    game.read_only = true;
    CHECK(std::string(pose.set(game, ok)) == "unwritable");
    CHECK(pose.changed() == 0 && game.writes == 0);
    game.read_only = false;
    CHECK(std::string(pose.set(game, ok)).empty() && pose.changed() == 1);
}

int main()
{
    test_parse();
    test_rows();
    test_set_installs_hook_once_and_answers();
    test_refusals();
    test_hook_retry();
    test_kinds_and_asks();
    test_parse_pose();
    test_pose_writes_and_restores();
    test_pose_refusals();
    if (g_failed == 0)
        std::printf("carry_test: all checks passed\n");
    return g_failed == 0 ? 0 : 1;
}
