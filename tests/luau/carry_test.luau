-- Which carry a fish gets, and the pose messages for the plugin.
local Carry = require("reel_leonida/data/carry")
local GAR, SNAPPER, MORAY, EEL = "0xB6E532E2CA5A44DB", "0x150551C453EA7AF1", "0x3483B991545EB8C3", "0xA6DA38950FE0CD06"
local p = Carry.pick("0x0000000000000001", 0.17, 0.05)
check(p.config == Carry.FROG and p.kind == "small" and p.action == 0x9EBE199A, "a 17 cm fish gets the frog's hold")
p = Carry.pick("0x0000000000000001", 0.42, 0.15)
check(p.config == Carry.IGUANA and p.kind == "hand" and p.pose[1] == 0, "a 42 cm fish gets the iguana's hold, unshifted")
p = Carry.pick("0x0000000000000001", 0.30, 0.1)
check(p.config == Carry.IGUANA, "30 cm is on the iguana side of the line")
p = Carry.pick("0x0000000000000001", 1.2, 0.5)
check(p.config == Carry.TURTLE and p.kind == "front", "a 1.2 m fish goes on two arms")
check(p.pose[1] == -0.19 and p.pose[2] == 0.04 and p.pose[3] == 0.13 and p.pose[5] == 15, "with the cobia's fitted shift")
p = Carry.pick(GAR, 1.1, 0.4)
check(p.config == Carry.RAT and p.kind == "own", "a long gar still gets its own hold")
check(Carry.pick(SNAPPER, 0.51, 0.2).config == Carry.SOFTSHELL, "the red snapper lies in the softshell turtle's hold")
check(Carry.pick(EEL, 0.6, 0.3).config == Carry.ARMADILLO, "a short eel hangs from the armadillo's hold")
p = Carry.pick(MORAY, 1.74, 0.8)
check(p.config == Carry.CAIMAN and p.kind == "neck" and p.pose[5] == 40, "a long eel goes around the neck")
p.pose[1] = 9
check(Carry.pick(MORAY, 1.74, 0.8).pose[1] == -0.09, "a pick's pose is its own copy")
local msgs = Carry.pose_messages(0x7118F0A1, Carry.pick(GAR, 1.0, 0.4).pose)
check(#msgs == 6, "one message per slot")
check(msgs[1] == "0x7118F0A1 0 0.030 -0.140 -0.080 -15 0 19", "the right hand gets the mirror, 2 cm further out: " .. msgs[1])
check(msgs[2] == "0x7118F0A1 1 -0.050 -0.140 -0.080 -15 0 -19", "the left hand gets the values as written: " .. msgs[2])
msgs = Carry.pose_messages(0xCEB30912, { 0, 0, 0, -59, -54, 26 })
check(msgs[1] == "0xCEB30912 0 0.000 0.000 0.000 -59 -54 26", "a two-hand set is not mirrored: " .. msgs[1])
check(Carry.flag_mask(1) == "0x0000000000000002" and Carry.flag_mask(25) == "0x0000000002000000"
    and Carry.flag_mask(32) == "0x0000000100000000", "flag masks")
local len, nose = Carry.measure({ { 0, 0, 0 }, { 0.3, 0, 0 }, { -0.7, 0, 0 }, { 0, 0.1, 0 } })
check(math.abs(len - 1.0) < 1e-9 and math.abs(nose - 0.3) < 1e-9, "length is the farthest pair, the nose the nearer end")
len, nose = Carry.measure({})
check(len == 0 and nose == 0, "no bones measures as nothing")

-- holds fitted per species from the sweeps
local BASS, GROUPER, SALT = "0x31A72D634EE06CFC", "0x6BF3296CA050F086", "0x9C2151090FF80B2A"
p = Carry.pick(BASS, 0.72, 0.3)
check(p.kind == "hand" and p.config == Carry.IGUANA, "a striped bass under 80 cm hangs from the iguana's hold (the fitted bird holds are gone)")
check(Carry.pick(BASS, 0.85, 0.35).config == Carry.TURTLE, "a bigger one goes on two arms")
p = Carry.pick(GROUPER, 0.6, 0.25)
check(p.config == 0xFBC1556C and p.action == 0xC7B0CB9D, "a black grouper goes under the arm on the pelican's carry")
check(Carry.pick(SALT, 0.5, 0.2).config == 0x1AFF408D, "the salt fish on the heron's")
check(Carry.pick("0x7EFE132328B8A025", 0.18, 0.07).config == Carry.FROG, "a small bluegill is on the frog's hold")
p = Carry.pick(GROUPER, 0.6, 0.25)
msgs = Carry.pose_messages(p.action, { 0.01, 0.02, 0.03, 0, 0, 0 })
check(msgs[1] == msgs[2]:gsub(" 1 ", " 0 ", 1), "a fitted pose is sent the same to every slot")

-- big fish fitted one by one on the two-arm carry
do
    local NURSE, RAY, GOLIATH = "0x4014084A72F4F532", "0x16D9C21E0562FBFB", "0x5BA85D8A8C5DF8FF" -- vise-validate: model-hash
    local n = Carry.pick(NURSE, 1.54, 0.6)
    check(n.config == Carry.TURTLE and n.kind == "front" and n.pose[1] == 0.536 and n.pose[4] == -84, "a nurse shark at a fitted length gets that fit")
    n = Carry.pick(NURSE, 1.635, 0.6)
    check(math.abs(n.pose[1] - 0.608) < 0.001 and n.pose[4] == -85, "between two fits: the pose between them")
    n = Carry.pick(NURSE, 2.4, 0.6)
    check(n.pose[1] == 0.680 and n.pose[6] == -61, "longer than every fit: the longest one's")
    n = Carry.pick(GOLIATH, 0.9, 0.3)
    check(n.pose[2] == 0.382, "shorter than every fit: the shortest one's")
    n = Carry.pick(NURSE, 0.7, 0.3)
    check(n.config == Carry.IGUANA, "a small nurse shark hangs from the hand like any small fish")
    n = Carry.pick(RAY, 0.45, 0.2)
    check(n.config == Carry.TURTLE and n.pose[1] == 0.157, "a stingray lies on both palms at any size")
end
