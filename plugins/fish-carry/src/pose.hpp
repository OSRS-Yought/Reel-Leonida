// fish-carry, second part: shift and turn what is carried.
//
// Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
// RESEARCH BUILD: unproven in game. See README.md.
//
// Background (research/carry-internals/README.md, "Shifting what is carried"): a carry
// config points at an "action set" (the animations of that carry). An action set has six
// slots, and each slot holds a position (metres) and a rotation (degrees) for the carried
// thing. The game's own data uses them for 18 slots; for the big-animal carries they are
// zero. A fish on a carry made for a caiman or a bobcat sits a little wrong, so this lets
// a script try other values while the game runs.
//
// UNLIKE THE LOOKUP HOOK, THIS WRITES INTO THE GAME'S OWN DATA (24 bytes per slot, in the
// loaded copy of the carry data; never the files on disk). The action set is shared with
// the animal it belongs to, so that animal is carried with the same shift until the values
// are put back. Every slot's first values are remembered and written back on "pose_reset"
// and when the plugin stops. Nothing is written unless a script sends "pose".
//
// No Windows code here: the unit test runs it against a fake game.
#pragma once

#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <string_view>

namespace fishcarry {

// In the carry manager: the action-set map. Rows are 16 bytes: u32 key, u32 unused, pointer.
inline constexpr uint64_t kActionMapPtr = 0x20, kActionMapCount = 0x28;
// In an action-set object: its own key, then six slots of 0xD0 bytes from +0x10. In a slot:
// position x y z (and a fourth float) at +0x10, rotation x y z (and a fourth) at +0x20.
inline constexpr uint64_t kActionKey = 0x08, kSlotFirst = 0x10, kSlotSize = 0xD0, kSlotPose = 0x10;
inline constexpr unsigned kSlots = 6;
inline constexpr float kMaxShift = 2.0f;   // metres
inline constexpr float kMaxTurn = 360.0f;  // degrees
// What a slot may hold before this plugin will touch it: anything else means the layout is
// not what was read from build 1.0.2.1.
inline constexpr float kSaneShift = 5.0f, kSaneTurn = 720.0f;
// 32 animation sets of six slots: the mod poses one set per kind of hold (seen in game
// 2026-12-19: a cap of 32 slots ran out on the sixth set).
inline constexpr std::size_t kMaxPoses = 192;

inline constexpr const char* kEventPose = "reel_leonida.fish_carry.pose";
inline constexpr const char* kEventPoseReset = "reel_leonida.fish_carry.pose_reset";
inline constexpr const char* kEventPoseStatus = "reel_leonida.fish_carry.pose_status";

// The game's memory, as far as this file needs it. Reads and writes must never fault: a
// bad address is a false.
struct Memory {
    virtual ~Memory() = default;
    virtual uint64_t manager() = 0; // the carry manager's address; 0 = wrong build or not ready
    virtual bool read(uint64_t address, void* out, std::size_t size) = 0;
    virtual bool write(uint64_t address, const void* data, std::size_t size) = 0;
};

struct PoseRequest {
    uint32_t action = 0;
    unsigned slot = 0;
    float v[6]{}; // x y z in metres, then rotation x y z in degrees
};

// Reads "0x<action set> <slot> <x> <y> <z> <rx> <ry> <rz>" (spaces, commas or quotes
// between). False when anything is missing, malformed or extra.
inline bool parse_pose(std::string_view text, PoseRequest* out) noexcept
{
    if (text.size() > 200)
        return false;
    char copy[201];
    std::memcpy(copy, text.data(), text.size());
    copy[text.size()] = '\0';
    for (std::size_t i = 0; i < text.size(); ++i)
        if (copy[i] == ',' || copy[i] == '"' || copy[i] == '\'' || copy[i] == '\t')
            copy[i] = ' ';
    char* p = copy;
    const auto skip = [&p] { while (*p == ' ') ++p; };
    skip();
    if (p[0] != '0' || (p[1] != 'x' && p[1] != 'X'))
        return false;
    char* end = nullptr;
    const unsigned long long action = std::strtoull(p + 2, &end, 16);
    if (end == p + 2 || end - (p + 2) > 8 || (*end != ' ' && *end != '\0') || action == 0)
        return false;
    out->action = static_cast<uint32_t>(action);
    p = end;
    skip();
    const unsigned long slot = std::strtoul(p, &end, 10);
    if (end == p || (*end != ' ' && *end != '\0') || *p == '-' || slot >= kSlots)
        return false;
    out->slot = static_cast<unsigned>(slot);
    p = end;
    for (float& value : out->v) {
        skip();
        const double d = std::strtod(p, &end);
        if (end == p || (*end != ' ' && *end != '\0') || !std::isfinite(d))
            return false;
        value = static_cast<float>(d);
        p = end;
    }
    skip();
    return *p == '\0';
}

class Pose {
public:
    // Script thread. Returns "" when the values were written, else a short reason.
    const char* set(Memory& game, const PoseRequest& want) noexcept
    {
        for (int i = 0; i < 6; ++i) {
            const float limit = i < 3 ? kMaxShift : kMaxTurn;
            if (!std::isfinite(want.v[i]) || std::fabs(want.v[i]) > limit)
                return "out_of_range";
        }
        if (want.slot >= kSlots)
            return "bad_slot";
        const uint64_t object = find(game, want.action);
        if (object == 0)
            return "unknown_action_set";
        const uint64_t at = object + kSlotFirst + kSlotSize * want.slot + kSlotPose;
        float now[8]{};
        if (!game.read(at, now, sizeof now))
            return "unreadable";
        for (int i = 0; i < 8; ++i) {
            const float limit = i < 4 ? kSaneShift : kSaneTurn;
            if (!std::isfinite(now[i]) || std::fabs(now[i]) > limit)
                return "unexpected_layout";
        }
        Saved* row = nullptr;
        for (std::size_t i = 0; i < count_; ++i)
            if (saved_[i].action == want.action && saved_[i].slot == want.slot)
                row = &saved_[i];
        if (!row) {
            if (count_ >= kMaxPoses)
                return "too_many_poses";
            row = &saved_[count_];
            row->action = want.action;
            row->slot = want.slot;
            std::memcpy(row->first, now, sizeof now);
        }
        // Position x y z, then rotation x y z: the fourth float of each stays as it is.
        if (!game.write(at, want.v, 3 * sizeof(float)) ||
            !game.write(at + 4 * sizeof(float), want.v + 3, 3 * sizeof(float)))
            return "unwritable";
        if (row == &saved_[count_])
            ++count_;
        return "";
    }

    // Puts back every slot this plugin changed. Returns how many could not be put back.
    std::size_t reset(Memory& game) noexcept
    {
        std::size_t failed = 0;
        for (std::size_t i = 0; i < count_; ++i) {
            const Saved& row = saved_[i];
            const uint64_t object = find(game, row.action);
            if (object == 0 ||
                !game.write(object + kSlotFirst + kSlotSize * row.slot + kSlotPose, row.first,
                            sizeof row.first))
                ++failed;
        }
        count_ = 0;
        return failed;
    }

    [[nodiscard]] std::size_t changed() const noexcept { return count_; }

private:
    struct Saved {
        uint32_t action = 0;
        unsigned slot = 0;
        float first[8]{};
    };

    // The action-set object with this key, or 0. Checks that the object names itself.
    static uint64_t find(Memory& game, uint32_t action) noexcept
    {
        const uint64_t manager = game.manager();
        uint64_t rows = 0;
        uint16_t count = 0;
        if (manager == 0 || !game.read(manager + kActionMapPtr, &rows, sizeof rows) ||
            !game.read(manager + kActionMapCount, &count, sizeof count) || rows == 0 ||
            count == 0 || count > 4096)
            return 0;
        for (uint16_t i = 0; i < count; ++i) {
            uint32_t key = 0;
            if (!game.read(rows + 16ull * i, &key, sizeof key))
                return 0;
            if (key != action)
                continue;
            uint64_t object = 0;
            uint32_t own = 0;
            if (!game.read(rows + 16ull * i + 8, &object, sizeof object) || object == 0 ||
                !game.read(object + kActionKey, &own, sizeof own) || own != action)
                return 0;
            return object;
        }
        return 0;
    }

    Saved saved_[kMaxPoses]{};
    std::size_t count_ = 0;
};

} // namespace fishcarry
