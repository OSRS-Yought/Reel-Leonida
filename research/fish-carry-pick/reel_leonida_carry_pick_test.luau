-- reel_leonida_carry_pick_test.luau: RESEARCH TEST, not part of the mod.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Question: if the game is told "carry a mackerel the way you carry animal X", does a dead
-- mackerel get that animal's own pick-up and carry (and does the trunk give it back)?
-- Found 2026-12-19 by reading the running game (research/carry-internals/README.md): the
-- game has a table of 161 animal models, each with its own carry; no fish is in it, so a
-- dead fish gets the generic shoulder carry. The fish-carry plugin (plugins/fish-carry)
-- answers for the models this script names. Needs fish-carry.asi in VISE's plugins folder.
--
-- Num 9: a dead mackerel appears at your feet (carriable after about 5 s), carried the way
--        the current choice says.
-- Num 3 / Num 2: next / previous animal carry. Drop the fish and pick it up again to see it.
-- Num 6: next kind of fish for Num 9 (mackerel, porgy, red snapper, cobia, tarpon).
-- Num 5: next big-animal (shoulder) carry, long-bodied animals first: for the big fish.
-- Shift and turn the carried fish (needs fish-carry 0.0.2; changes the current carry's own
-- values in the running game, so the animal it belongs to is carried the same way until
-- Num . or a game restart):
--   Num 4: next value to change (shift X, Y, Z in metres; turn X, Y, Z in degrees).
--   Num + / Num -: that value up / down one step.     Num /: set a cooler down / store the held fish.
--   Num .: every changed carry back to the game's own values.
-- Num 8: asks the game which carry it would use for the last fish right now (shown on the
--        subtitle line: it should name the current choice).
-- Num 0: mark the current fish as looking wrong (review pass; goes to the log).
-- Num 7: remove what this test made.
-- End: hold sweep (every hold in SWEEP, hands-free, bones to the log as "sw" lines); End again stops.
-- The choice is shown on the subtitle line. Log lines start with [reel-pick].

local NpcDirector = require("npc_director")
local CoolerProp = require("reel_leonida/game/cooler_prop")
local CoolerStore = require("reel_leonida/game/cooler_store")

-- The fish Num 6 steps through: the five tested first, then every species the mod knows
-- (from scripts/lib/reel_leonida/data/species.luau). Every one gets the current carry choice.
local FISHES: { { string } } = {
    { "0xC70D3751ADB2F360", "Atlantic Spanish mackerel" }, -- vise-validate: model-hash
    { "0x4B600D7CC43F914B", "Littlehead porgy" }, -- vise-validate: model-hash
    { "0x150551C453EA7AF1", "Northern red snapper" }, -- vise-validate: model-hash
    { "0x14DD6EE78894DBED", "Cobia" }, -- vise-validate: model-hash
    { "0x00A7CA802D95CF65", "Atlantic tarpon" }, -- vise-validate: model-hash
    { "0x7F9C9A53448B095E", "Great barracuda" }, -- vise-validate: model-hash
    { "0x763AEC56FEF02612", "Largemouth bass" }, -- vise-validate: model-hash
    { "0x394D5729078711DB", "Rock sea bass" }, -- vise-validate: model-hash
    { "0x31A72D634EE06CFC", "Striped bass" }, -- vise-validate: model-hash
    { "0x7EFE132328B8A025", "Bluegill" }, -- vise-validate: model-hash
    { "0x7EB1764F767D6DB6", "Koi carp" }, -- vise-validate: model-hash
    { "0x7DB8AF74BA896E37", "Channel catfish" }, -- vise-validate: model-hash
    { "0xF2ECFE4F3DADC788", "Lake chubsucker" }, -- vise-validate: model-hash
    { "0xF91F69A1FA7E3482", "Yellowtail damselfish" }, -- vise-validate: model-hash
    { "0x7443A70527844EB4", "Common dolphinfish" }, -- vise-validate: model-hash
    { "0x590C4FEC573771A1", "Black drum" }, -- vise-validate: model-hash
    { "0xA6DA38950FE0CD06", "American eel" }, -- vise-validate: model-hash
    { "0x3483B991545EB8C3", "Green moray eel" }, -- vise-validate: model-hash
    { "0xE07715A62483A78F", "Spotted moray eel" }, -- vise-validate: model-hash
    { "0x9C2151090FF80B2A", "Saltwater fish" }, -- vise-validate: model-hash
    { "0x0B135E2D42816BCB", "Sugar fish" }, -- vise-validate: model-hash
    { "0x0D8BB09A64DBF5F9", "Frankenfish" }, -- vise-validate: model-hash
    { "0xB6E532E2CA5A44DB", "Florida gar" }, -- vise-validate: model-hash
    { "0x6BF3296CA050F086", "Black grouper" }, -- vise-validate: model-hash
    { "0x5BA85D8A8C5DF8FF", "Atlantic goliath grouper" }, -- vise-validate: model-hash
    { "0xB6A3DAC55A48CBAF", "Tiger grouper" }, -- vise-validate: model-hash
    { "0x20A01E0A3DFB74DF", "Bluestriped grunt" }, -- vise-validate: model-hash
    { "0xD2EB9FFBE65A59E4", "Atlantic thread herring" }, -- vise-validate: model-hash
    { "0xF9E6D0D00315F95F", "Hogfish" }, -- vise-validate: model-hash
    { "0x5768F373FBEB1D09", "Greater amberjack" }, -- vise-validate: model-hash
    { "0x43593B465A4CAEE5", "Red lionfish" }, -- vise-validate: model-hash
    { "0x55583DCC6F7F4F4D", "Stoplight parrotfish" }, -- vise-validate: model-hash
    { "0x8D8BB9C60CC63D76", "Permit" }, -- vise-validate: model-hash
    { "0x04739EA95782A9C9", "Redfin pickerel" }, -- vise-validate: model-hash
    { "0x69013EA33CA9D767", "Spotted eagle ray" }, -- vise-validate: model-hash
    { "0x44C11C94F8351E3F", "Giant oceanic manta ray" }, -- vise-validate: model-hash
    { "0x04018E13211264C8", "Atlantic sailfish" }, -- vise-validate: model-hash
    { "0x3C01CDE11F3550CE", "Blacktip shark" }, -- vise-validate: model-hash
    { "0x849096680F879F41", "Bull shark" }, -- vise-validate: model-hash
    { "0x617DEE7EADF9B4E4", "Great hammerhead shark" }, -- vise-validate: model-hash
    { "0x4014084A72F4F532", "Nurse shark" }, -- vise-validate: model-hash
    { "0xCBA36F16F60127AB", "Tiger shark" }, -- vise-validate: model-hash
    { "0x16F688DD327AB1AF", "Yellowtail snapper" }, -- vise-validate: model-hash
    { "0x8B19306E7F81E808", "Snook" }, -- vise-validate: model-hash
    { "0xC141C11066A12B8F", "Atlantic spadefish" }, -- vise-validate: model-hash
    { "0x16D9C21E0562FBFB", "Atlantic stingray" }, -- vise-validate: model-hash
    { "0xA7CF530F0F0C474F", "Redbreast sunfish" }, -- vise-validate: model-hash
    { "0xA81503572F836490", "North Atlantic swordfish" }, -- vise-validate: model-hash
    { "0x60484B4C8192A3B9", "Atlantic bluefin tuna" }, -- vise-validate: model-hash
    { "0xE3B9AC6FEE19E020", "Yellowfin tuna" }, -- vise-validate: model-hash
}
-- Every carry in the game's animal table, by the animal it belongs to ("+2" = two more
-- animals share it). The word in front is the family the carry's settings put it in (hang =
-- one hand, like an ibis by the neck; small = in the hand; underarm = like a pelican; mix =
-- parts of two families; shoulder = big animals). One of each family first.
local CARRIES: { { any } } = {
    { 0xF0B34B1B, "hang: iguana green" },
    { 0xFDF3060A, "small: rat brown" },
    { 0xFBC1556C, "underarm: pelican browneastern +1" },
    { 0x3FBC1CBF, "hang: ibis glossy +1" },
    { 0xAAD2B3ED, "hang: snake corn +3" },
    { 0x0962D042, "small: frog leopardsouthern +2" },
    { 0xF816092B, "hang: armadillo ninebanded" },
    { 0x438F4541, "hang: cat feral +1" },
    { 0xFBDEF3E9, "hang: chicken cubalaya +3" },
    { 0x8502106A, "hang: dog bulldogfrench +2" },
    { 0xB2E23069, "hang: dog chihuahua +2" },
    { 0x615B0536, "hang: dog maltese +1" },
    { 0x66A10376, "hang: dog terrieryorkshire +1" },
    { 0xE902D8B2, "hang: duck mottled" },
    { 0x08A1FF62, "hang: duck mutated +1" },
    { 0x92759321, "hang: duck pekinamerican" },
    { 0xB65BEFEC, "hang: fox gray" },
    { 0xA32A9CC8, "hang: frigatebird magnificent" },
    { 0x773EDD3D, "hang: gannet northern" },
    { 0x4DA19F0D, "hang: gull herringamerican +1" },
    { 0x2D59FEF2, "hang: muskrat roundtailed" },
    { 0xD4F0F170, "hang: nutria" },
    { 0xB8FCB106, "hang: opossum virginia" },
    { 0x39CAF067, "hang: otter riveramericannorth" },
    { 0xD882F2B0, "hang: rabbit cottontaileastern" },
    { 0xBBEE7284, "hang: rabbit marsh" },
    { 0xE08A174F, "hang: raccoon northern" },
    { 0x4BF58241, "small: bat brownbig" },
    { 0x16B70FFE, "small: cardinal northern +5" },
    { 0xC6B38CC8, "small: crab landcuban +1" },
    { 0xC639EC5E, "small: crow american" },
    { 0x1C4F3C61, "small: frog bullamerican" },
    { 0x14D4652D, "small: gallinule purpleamerican" },
    { 0xA54D5E73, "small: iguana green 01" },
    { 0x42C055F4, "small: jay blueflorida +5" },
    { 0x25E20C4C, "small: killdeer generic +1" },
    { 0xDE3A201F, "small: mouse house" },
    { 0x44B16C54, "small: owl barnamerican" },
    { 0x4815950F, "small: parakeet monk" },
    { 0x7C533385, "small: parrot amazonredcrowned" },
    { 0xC758F6C8, "small: pigeon rock" },
    { 0x2ACBC2B7, "small: sanderling generic" },
    { 0xF8C0105D, "small: skunk spottedeastern" },
    { 0x3A4AB651, "small: snake coraleastern" },
    { 0x9CF069A8, "small: squirrel grayeastern" },
    { 0xBA2F6C21, "small: toad cane" },
    { 0xEEAF25A2, "small: turtle boxflorida" },
    { 0x4C92799A, "small: woodpecker cockadedred +1" },
    { 0x95FB3C8D, "mix: caracara crestednorthern +1" },
    { 0x16B8676E, "mix: cockatoo crestedyellow +2" },
    { 0xB2D0B7AF, "mix: cormorant doublecrested" },
    { 0x6671D3CD, "mix: gull laughing" },
    { 0xEB63B037, "mix: hawk shoulderedred" },
    { 0x29654FF5, "mix: tern caspian" },
    { 0x98FCBFD7, "mix: tortoise gopher" },
    { 0xF5C4C2BD, "mix: turtle softshellflorida" },
    { 0xC7445053, "underarm: anhinga anhinga" },
    { 0x0F8B6A61, "underarm: crane whooping" },
    { 0x21EB5712, "underarm: eagle bald +3" },
    { 0x27410E6A, "underarm: egret great" },
    { 0x52CB9773, "underarm: flamingo american" },
    { 0x35682464, "underarm: goose canada" },
    { 0x1AFF408D, "underarm: heron bluegreat" },
    { 0xD1AC0160, "underarm: heron tricolored" },
    { 0xEC93DC6F, "underarm: owl hornedgreateastern" },
    { 0xD5B6FA97, "underarm: pelican whiteamerican" },
    { 0x8E5EAE76, "underarm: spoonbill roseate" },
    { 0x0E74D6D1, "underarm: stork wood" },
    { 0x394DBA2A, "underarm: swan trumpeter" },
    { 0xE3C03FAC, "underarm: turkey wildflorida" },
    { 0x65CC43C2, "underarm: turkey wildflorida" },
    { 0x4CC5B20B, "underarm: vulture black" },
    { 0x7A708B76, "underarm: vulture turkey" },
    { 0xF2A77870, "shoulder: alligator american 01 +1" },
    { 0xE83F79E9, "shoulder: bobcat florida" },
    { 0x4EB07709, "shoulder: caiman spectacled" },
    { 0x13F70153, "shoulder: coyote legendary +3" },
    { 0x74C5B60D, "shoulder: deer whitetailed" },
    { 0xB54D8591, "shoulder: deer whitetailed" },
    { 0x17CAC286, "shoulder: dog boxer +2" },
    { 0x3EECDE34, "shoulder: dog carolina +2" },
    { 0xA9FF0616, "shoulder: dog catahoulacur +2" },
    { 0x29A561B7, "shoulder: dog collieborder +2" },
    { 0x741C871B, "shoulder: dog foxhoundamerican +1" },
    { 0xA94AD656, "shoulder: dog malinoisbelgian +1" },
    { 0xE6B31BA6, "shoulder: dog pinscherdoberman +1" },
    { 0x72B36B31, "shoulder: dog poodlestandard +1" },
    { 0xEBC10A7D, "shoulder: dog retrieverlabrador +2" },
    { 0x47EE0692, "shoulder: dog rottweiler +2" },
    { 0xAE94DED8, "shoulder: dog shepherdaustralian" },
    { 0x050F3C3C, "shoulder: dog shepherdgerman +2" },
    { 0x67A75642, "shoulder: dog terrierbullpitamerican +2" },
    { 0xBE1DD0AA, "shoulder: goat alpine" },
    { 0xBCF85291, "shoulder: monitor nile" },
    { 0xC4C6E604, "shoulder: panther black +1" },
    { 0x8FAA317B, "shoulder: sheep coastgulf" },
    { 0x5FC9153D, "shoulder: turtle snappingflorida" },
}
-- Num 5 steps through these: the shoulder carries, each with its own animations. Long-bodied
-- animals first, since a big fish is closest to those.
-- Holds made for small animals, to try on small fish (Num 5 when the fish is small).
local SMALL: { number } = {
    0x0962D042, -- leopard frog
    0xFDF3060A, -- brown rat
    0x9CF069A8, -- gray squirrel
    0xC6B38CC8, -- land crab
    0xA54D5E73, -- green iguana, second carry
    0xDE3A201F, -- house mouse
}
local small = 1
local BIG: { number } = {
    0xF2A77870, -- alligator
    0xBCF85291, -- Nile monitor
    0x4EB07709, -- caiman
    0xC4C6E604, -- panther
    0xE83F79E9, -- bobcat
    0x5FC9153D, -- snapping turtle
    0xB54D8591, -- deer (second deer carry)
    0xBE1DD0AA, -- goat
    0x8FAA317B, -- sheep
    0x050F3C3C, -- German shepherd
}
-- Each carry's animation set (from the game's carry data, the default one where a carry has
-- two): the shift and turn values live there. Generated from carrydata.
local ACTION: { [number]: number } = {
    [0xF0B34B1B] = 0x4BABDBCD,
    [0xFDF3060A] = 0x7118F0A1,
    [0xFBC1556C] = 0xC7B0CB9D,
    [0x3FBC1CBF] = 0xAFC68846,
    [0xAAD2B3ED] = 0x0FE7754A,
    [0x0962D042] = 0x9EBE199A,
    [0xF816092B] = 0x500000F4,
    [0x438F4541] = 0xCEEC3716,
    [0xFBDEF3E9] = 0xDFED8246,
    [0x8502106A] = 0x3AF23558,
    [0xB2E23069] = 0xB5BF603C,
    [0x615B0536] = 0xD5C863B6,
    [0x66A10376] = 0x2DFB2130,
    [0xE902D8B2] = 0x2088B873,
    [0x08A1FF62] = 0x2088B873,
    [0x92759321] = 0x70F70758,
    [0xB65BEFEC] = 0xB1998B12,
    [0xA32A9CC8] = 0xBF891ED0,
    [0x773EDD3D] = 0xD12726A8,
    [0x4DA19F0D] = 0xBB74205B,
    [0x2D59FEF2] = 0xAD4495D3,
    [0xD4F0F170] = 0x961D40C1,
    [0xB8FCB106] = 0x9C72E02D,
    [0x39CAF067] = 0x313C948C,
    [0xD882F2B0] = 0x520D6ECC,
    [0xBBEE7284] = 0x37FF4E16,
    [0xE08A174F] = 0x7CFEEC01,
    [0x4BF58241] = 0x959B9287,
    [0x16B70FFE] = 0x959B9287,
    [0xC6B38CC8] = 0x959B9287,
    [0xC639EC5E] = 0x0C901201,
    [0x1C4F3C61] = 0xFBC3F5A5,
    [0x14D4652D] = 0x50EBB4BF,
    [0xA54D5E73] = 0xBB74205B,
    [0x42C055F4] = 0x959B9287,
    [0x25E20C4C] = 0x959B9287,
    [0xDE3A201F] = 0x2D0307BA,
    [0x44B16C54] = 0xBB74205B,
    [0x4815950F] = 0x6025B894,
    [0x7C533385] = 0xE246A4FE,
    [0xC758F6C8] = 0xCE2CCCA9,
    [0x2ACBC2B7] = 0x959B9287,
    [0xF8C0105D] = 0x57639FDE,
    [0x3A4AB651] = 0xBB74205B,
    [0x9CF069A8] = 0xE26EEE8A,
    [0xBA2F6C21] = 0xFBC3F5A5,
    [0xEEAF25A2] = 0xDAFBD985,
    [0x4C92799A] = 0x959B9287,
    [0x95FB3C8D] = 0x3C89D825,
    [0x16B8676E] = 0x759AC0A3,
    [0xB2D0B7AF] = 0x77B46E7B,
    [0x6671D3CD] = 0x25A5B7EB,
    [0xEB63B037] = 0x49F4A57F,
    [0x29654FF5] = 0xD1E9D4EE,
    [0x98FCBFD7] = 0x80409DAD,
    [0xF5C4C2BD] = 0xCEB30912,
    [0xC7445053] = 0x9C29551F,
    [0x0F8B6A61] = 0xC5322EF9,
    [0x21EB5712] = 0x0BE66C27,
    [0x27410E6A] = 0x225BAFA8,
    [0x52CB9773] = 0x2B653119,
    [0x35682464] = 0x55C1BDBD,
    [0x1AFF408D] = 0xBB68EBC3,
    [0xD1AC0160] = 0x8C60F376,
    [0xEC93DC6F] = 0xC8468864,
    [0xD5B6FA97] = 0x40A68A91,
    [0x8E5EAE76] = 0xFC5ED7DA,
    [0x0E74D6D1] = 0xDB6E8D21,
    [0x394DBA2A] = 0x7D805310,
    [0xE3C03FAC] = 0xFFA5CAB8,
    [0x65CC43C2] = 0x356D850D,
    [0x4CC5B20B] = 0xACDD2C05,
    [0x7A708B76] = 0x4A47FC5A,
    [0xF2A77870] = 0x5B9AE242,
    [0xE83F79E9] = 0xE4520714,
    [0x4EB07709] = 0x66EB7C7D,
    [0x13F70153] = 0x4335F046,
    [0x74C5B60D] = 0x86304320,
    [0xB54D8591] = 0x4305ADA2,
    [0x17CAC286] = 0xF85C91A8,
    [0x3EECDE34] = 0x4038E773,
    [0xA9FF0616] = 0xF9995FC5,
    [0x29A561B7] = 0x16DAF0EC,
    [0x741C871B] = 0xC847AB48,
    [0xA94AD656] = 0x8117682C,
    [0xE6B31BA6] = 0xE1643AD4,
    [0x72B36B31] = 0xA7911051,
    [0xEBC10A7D] = 0x11AAF9EC,
    [0x47EE0692] = 0xD9DB1E04,
    [0xAE94DED8] = 0x306676E0,
    [0x050F3C3C] = 0x0AD378BF,
    [0x67A75642] = 0xA6F3BDEA,
    [0xBE1DD0AA] = 0x9FFF5A06,
    [0xBCF85291] = 0x476F47A5,
    [0xC4C6E604] = 0x03BD5534,
    [0x8FAA317B] = 0xEE4AEB54,
    [0x5FC9153D] = 0x471542B8,
}
local VALUES = { "shift X", "shift Y", "shift Z", "turn X", "turn Y", "turn Z" }
-- An animation set has six slots, each with its own shift and turn. Which slot the game
-- uses while standing is not known yet, so all six get the same values.
local SLOTS = 6
-- The carrying flags a script-made iguana, seagull and pelican all have (proven 2026-12-19:
-- with these a dead mackerel is a carriable animal to the game).
local FLAGS = { 1, 2, 3, 4, 8, 9, 10, 25, 32 }

local EV_SET = "reel_leonida.fish_carry.set"
local EV_CLEAR = "reel_leonida.fish_carry.clear"
local EV_KINDS = "reel_leonida.fish_carry.kinds"
local all_kinds = false
local EV_QUERY = "reel_leonida.fish_carry.query"
local EV_STATUS = "reel_leonida.fish_carry.status"
local EV_POSE = "reel_leonida.fish_carry.pose"
local EV_POSE_RESET = "reel_leonida.fish_carry.pose_reset"
local EV_POSE_STATUS = "reel_leonida.fish_carry.pose_status"
local EV_RESOLVE = "reel_leonida.fish_carry.resolve"
local EV_RESOLVED = "reel_leonida.fish_carry.resolved"

-- Storing a fish in the cooler is the mod's own module now (game/cooler_store); this test
-- only sets a cooler down and starts a store. The clips are written for the coolbox_02
-- coolers; the earlier candidates (beer and meth cooler reach clips, other props) are in
-- this file's history and in the project notes.
local AUTO_HAND = true   -- hand a new fish to the player by script once it is carriable
local BOXES = { "prop_am_coolbox_02b" }   -- Yought's pick of the two (02a fits the clips too)
local box_kind = 0

local function log(s: string) vise.log("[reel-pick] " .. s) end
local function say(s: string)
    log(s)
    pcall(vise.subtitle.show, s, 6000)
end
local function native(name: string, sig: string, ...: any): (boolean, any, any, any)
    local ok, a, b, c = pcall(vise.native.call, name, sig, ...)
    if not ok then log("call FAILED: " .. name .. " (" .. tostring(a) .. ")") end
    return ok, a, b, c
end
local function valid(h: any): boolean
    return type(h) == "string" and vise.native.handle_valid(h)
end
local function player(): string?
    local ok, ped = native("PLAYER::PLAYER_PED_ID", "->h")
    return if ok and valid(ped) then ped else nil
end
local function bit(i: number): string
    local digits = table.create(16, "0")
    digits[16 - i // 4] = string.format("%X", 2 ^ (i % 4))
    return "0x" .. table.concat(digits)
end

local choice = 1
local big = 0
local fish = 3 -- review pass resumes at the Florida gar (2026-12-19); 1 = from the start
local on = true
local plugin_state: string? = nil
local plugin_seen = false
local plugin_version = ""
local waited = 0.0
local told_missing = false

-- Shift and turn per animation set, as last sent: { x, y, z, turn x, turn y, turn z }.
local poses: { [number]: { number } } = {}
local value = 1
local big_steps = false

local function pose_line(a: number): string
    local v = poses[a] or { 0, 0, 0, 0, 0, 0 }
    return string.format("shift %.2f %.2f %.2f m, turn %d %d %d", v[1], v[2], v[3], v[4], v[5], v[6])
end

local function nudge(dir: number)
    local c = CARRIES[choice]
    local a = ACTION[c[1]]
    if not a then say("No animation set known for this carry") return end
    if plugin_version == "0.0.1-research" then
        say("Shift needs the new plugin: restart the game once")
        return
    end
    local v = poses[a] or { 0, 0, 0, 0, 0, 0 }
    poses[a] = v
    local step = if value <= 3 then (if big_steps then 0.10 else 0.02) else (if big_steps then 30 else 5)
    local limit = if value <= 3 then 2 else 360
    v[value] = math.clamp(math.round((v[value] + dir * step) * 100) / 100, -limit, limit)
    for slot = 0, SLOTS - 1 do
        vise.events.emit(EV_POSE, string.format("0x%08X %d %.2f %.2f %.2f %.0f %.0f %.0f", a, slot,
            v[1], v[2], v[3], v[4], v[5], v[6]))
    end
    say(string.format("%s: %s (%s, set 0x%08X)", VALUES[value], pose_line(a), c[2], a))
end

vise.events.on(EV_POSE_STATUS, function(payload: any)
    if type(payload) == "table" and payload.ok == false then
        say("Shift refused by the plugin: " .. tostring(payload.reason))
    end
end)

local function carry_name(config: number): string
    for i, c in CARRIES do
        if c[1] == config then return string.format("%d %s", i, c[2]) end
    end
    return "not an animal carry"
end

local function apply()
    local c = CARRIES[choice]
    if on then
        -- Only the fish in play: the plugin holds 64 rows and logs each one.
        vise.events.emit(EV_SET, string.format("%s 0x%08X", FISHES[fish][1], c[1]))
        local ped = player()
        -- Ask the game to load that carry's animations ahead of the pick-up.
        if ped then native("TASK::_REQUEST_CARRIABLE_CONFIG", "u32,h->", c[1], ped) end
        say(string.format("Carry %d of %d: %s", choice, #CARRIES, c[2]))
    else
        vise.events.emit(EV_CLEAR, "all")
        say("Plugin answer OFF: the game's own carry")
    end
end

vise.events.on(EV_STATUS, function(payload: any)
    if type(payload) ~= "table" then return end
    plugin_seen = true
    plugin_version = tostring(payload.version)
    local line = string.format("plugin %s: state=%s reason=%s rows=%s hits=%s", tostring(payload.version),
        tostring(payload.state), tostring(payload.reason), tostring(payload.rows), tostring(payload.hits))
    if plugin_state ~= payload.state then
        plugin_state = payload.state
        if payload.state == "off" then
            say("fish-carry plugin is OFF: " .. tostring(payload.reason))
            return
        end
    end
    log(line)
end)

local director = NpcDirector.Director.new({ default_cleanup_mode = "delete" })
local made: { string } = {}
type Job = { e: string, t: number, killed: boolean, said: boolean, f: number, hand: number? }
local jobs: { Job } = {}
local last_fish: string? = nil

local function best_carry(e: string): number?
    local ok, v = pcall(vise.native.call, "ENTITY::_GET_CURRENT_OPTIMAL_CARRY_CONFIG", "h,i32->i32", e, 1)
    return if ok and type(v) == "number" then v % 4294967296 else nil
end

local function spawn_fish()
    local ped = player()
    if not ped then return end
    local ok_c, x, y, z = native("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    local ok_f, fx, fy = native("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    if not ok_c or type(x) ~= "number" then return end
    if not ok_f or type(fx) ~= "number" then fx, fy = 0, 1 end
    apply()
    director:spawn_async({ model = FISHES[fish][1], x = x + fx * 1.2, y = y + fy * 1.2, z = z, snap_ground = false, search_radius = 3.0, timeout_ms = 8000 },
        function(h: string?, err: string?)
            if not h then log("fish did NOT appear: " .. tostring(err)) return end
            table.insert(made, h)
            last_fish = h
            for _, i in FLAGS do
                native("ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,u64,b->", h, bit(i), true)
            end
            table.insert(jobs, { e = h, t = 0.0, killed = false, said = false, f = fish })
            log("fish made")
        end)
end

-- Num 1: a real animal (green iguana), killed the same way as the fish, to compare how a
-- carried animal's body moves with how a carried fish's does. No flags, no carry change:
-- the game treats it as it treats any dead iguana.
local function spawn_animal()
    local ped = player()
    if not ped then return end
    local ok_c, x, y, z = native("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    local ok_f, fx, fy = native("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    if not ok_c or type(x) ~= "number" then return end
    if not ok_f or type(fx) ~= "number" then fx, fy = 0, 1 end
    local iguana = "0xF5AFAB9D3DC3D199" -- vise-validate: model-hash
    director:spawn_async({ model = iguana, x = x + fx * 1.2, y = y + fy * 1.2, z = z, snap_ground = false, search_radius = 3.0, timeout_ms = 8000 },
        function(h: string?, err: string?)
            if not h then log("animal did NOT appear: " .. tostring(err)) return end
            table.insert(made, h)
            table.insert(jobs, { e = h, t = 0.0, killed = false, said = true, f = fish })
            log("animal made")
            say("Iguana: pick it up once it is dead and walk a few steps")
        end)
end

local measure: (ped: string, f: string, label: string) -> ()
local function ask_game()
    local f = last_fish
    local ped = player()
    if ped then
        local ok, e = pcall(vise.native.call, "PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", ped)
        if ok and valid(e) then f = e end
    end
    if not f or not valid(f) then say("No fish yet: press Num 9 first") return end
    local v = best_carry(f)
    if not v then say("The game did not answer") return end
    say(string.format("Game's pick for this fish: %s (0x%08X)", carry_name(v), v))
    log("carriable=" .. tostring(select(2, pcall(vise.native.call, "TASK::GET_IS_CARRIABLE_ENTITY", "h->b", f)))
        .. " state=" .. tostring(select(2, pcall(vise.native.call, "ENTITY::GET_CARRIABLE_ENTITY_STATE", "h->u32", f))))
    vise.events.emit(EV_QUERY)
    if ped then
        local c = CARRIES[choice]
        measure(ped, f, FISHES[fish][2] .. "; " .. tostring(c[2]) .. "; " .. pose_line(ACTION[c[1]] or 0))
    end
end

-- Measuring (Num 8 while a fish is carried): where every bone of the player and of the fish
-- is, as side / forward / up from the player, so the shift values can be worked out from
-- numbers. The lines go to the log a few per tick (VISE drops more than 16 a tick).
local out_lines: { string } = {}
local BONE_AT = "ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE"
local TO_LOCAL = "ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS"

local function measure_bones(tag: string, e: string, ped: string): number
    local line, n, on_line, missing = "", 0, 0, 0
    for i = 0, 399 do
        local ok, x, y, z = native(BONE_AT, "h,i32->v3", e, i)
        if not ok or type(x) ~= "number" or (x == 0 and y == 0 and z == 0) then
            missing += 1
            if missing >= 8 then break end
            continue
        end
        missing = 0
        local ok2, lx, ly, lz = native(TO_LOCAL, "h,v3->v3", ped, x, y, z)
        if not ok2 or type(lx) ~= "number" then continue end
        line ..= string.format(" %d:%.3f,%.3f,%.3f", i, lx, ly, lz)
        n += 1
        on_line += 1
        if on_line == 8 then
            table.insert(out_lines, "m " .. tag .. line)
            line, on_line = "", 0
        end
    end
    if on_line > 0 then table.insert(out_lines, "m " .. tag .. line) end
    return n
end

-- Auto-fit for a two-arm carry, from one measurement: moves the fish so that the middle
-- between the two hands sits under the stiff part of its body (a fifth of the way from its
-- origin to its nose), 5 cm ahead of the hands
-- (Yought's hand-tuned cobia: closer to the body the hands pass through the fish). The hands are the two dense
-- groups of finger bones (indices read from the player's skeleton on 2026-12-19; they are
-- this player model's). Applies from the next pick-up.
local HAND_R, HAND_L = { 327, 389 }, { 119, 181 }
local function local_bone(e: string, ped: string, i: number): { number }?
    local ok, x, y, z = native(BONE_AT, "h,i32->v3", e, i)
    if not ok or type(x) ~= "number" or (x == 0 and y == 0 and z == 0) then return nil end
    local ok2, lx, ly, lz = native(TO_LOCAL, "h,v3->v3", ped, x, y, z)
    if not ok2 or type(lx) ~= "number" then return nil end
    return { lx, ly, lz }
end
local function middle(e: string, ped: string, range: { number }): { number }?
    local sx, sy, sz, n = 0, 0, 0, 0
    for i = range[1], range[2] do
        local v = local_bone(e, ped, i)
        if v then sx += v[1]; sy += v[2]; sz += v[3]; n += 1 end
    end
    if n < 10 then return nil end
    return { sx / n, sy / n, sz / n }
end
local function autofit(ped: string, f: string)
    local c = CARRIES[choice]
    local a = ACTION[c[1]]
    local r, l = middle(ped, ped, HAND_R), middle(ped, ped, HAND_L)
    local o = local_bone(f, ped, 0)
    if not a or not r or not l or not o then log("autofit: could not measure") return end
    -- Only the two-arm front carry is fitted this way. (A gar in one hand passed the distance
    -- test below and got a front-carry shift written into the rat's set, 2026-12-19.)
    if c[1] ~= 0x5FC9153D then log("autofit: skipped, not the front carry") return end
    local dist = function(p: { number }, q: { number }): number
        return math.sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2 + (p[3] - q[3]) ^ 2)
    end
    if dist(r, o) > 0.6 or dist(l, o) > 0.6 then
        log(string.format("autofit: not a two-arm carry (hands %.2f and %.2f m from the fish)", dist(r, o), dist(l, o)))
        return
    end
    -- The nose: the bone farthest from the origin that does not hang (within 15 cm of its height).
    local nose, far = o, 0
    for i = 1, 60 do
        local v = local_bone(f, ped, i)
        if v and math.abs(v[3] - o[3]) < 0.15 and dist(v, o) > far then nose, far = v, dist(v, o) end
    end
    local grip = { o[1] + (nose[1] - o[1]) * 0.2, o[2] + (nose[2] - o[2]) * 0.2, o[3] + (nose[3] - o[3]) * 0.2 }
    -- Height and tilt, one hand at a time. The body is thick in the middle and thin under the
    -- chin: the spine should pass 9% of the fish's length above the tail-side hand and 5%
    -- above the head-side hand (cobia, 2026-12-19: with one height for both, one hand sat
    -- inside the body and the other hung under the chin). The fish turns about its origin;
    -- turn Y is the tilt, positive = nose down (calibration, 2026-12-19).
    local length = far / 0.37
    local head_hand, tail_hand = r, l
    if dist(l, nose) < dist(r, nose) then head_hand, tail_hand = l, r end
    local want_head, want_tail = head_hand[3] + 0.05 * length, tail_hand[3] + 0.09 * length
    local span = math.sqrt((head_hand[1] - tail_hand[1]) ^ 2 + (head_hand[2] - tail_hand[2]) ^ 2)
    local flat = math.sqrt((nose[1] - o[1]) ^ 2 + (nose[2] - o[2]) ^ 2)
    local tilt_now = math.atan2(nose[3] - o[3], flat)
    local tilt_want = math.atan2(want_head - want_tail, span)
    local origin_z = (want_head + want_tail) / 2 - 0.2 * far * math.sin(tilt_want)
    local d = { (r[1] + l[1]) / 2 - grip[1], (r[2] + l[2]) / 2 + 0.05 - grip[2], origin_z - o[3] }
    local v = poses[a] or { 0, 0, 0, 0, 0, 0 }
    poses[a] = v
    for k = 1, 3 do v[k] = math.clamp(math.round((v[k] + d[k]) * 100) / 100, -2, 2) end
    v[5] = math.clamp(math.round(v[5] + math.deg(tilt_now - tilt_want)), -360, 360)
    for slot = 0, SLOTS - 1 do
        vise.events.emit(EV_POSE, string.format("0x%08X %d %.2f %.2f %.2f %.0f %.0f %.0f", a, slot,
            v[1], v[2], v[3], v[4], v[5], v[6]))
    end
    log(string.format("autofit: hands R %.2f %.2f %.2f L %.2f %.2f %.2f, fish origin %.2f %.2f %.2f nose %.2f %.2f %.2f (%.2f m), moved by %.2f %.2f %.2f",
        r[1], r[2], r[3], l[1], l[2], l[3], o[1], o[2], o[3], nose[1], nose[2], nose[3], far, d[1], d[2], d[3]))
    say(string.format("Auto-fit: %s. Drop the fish and pick it up again", pose_line(a)))
end

measure = function(ped: string, f: string, label: string)
    table.insert(out_lines, "measure begin: " .. label)
    local ids = ""
    for _, id in { 57005, 18905, 28422, 60309, 24818, 31086 } do
        local ok, v = native("PED::GET_PED_BONE_INDEX", "h,i32->i32", ped, id)
        ids ..= string.format(" %d=%s", id, if ok then tostring(v) else "?")
    end
    table.insert(out_lines, "m ids" .. ids)
    local ok, x, y, z = native("ENTITY::GET_ENTITY_COORDS", "h,b->v3", f, true)
    if ok and type(x) == "number" then
        local ok2, lx, ly, lz = native(TO_LOCAL, "h,v3->v3", ped, x, y, z)
        if ok2 and type(lx) == "number" then
            table.insert(out_lines, string.format("m fish_origin %.3f,%.3f,%.3f", lx, ly, lz))
        end
    end
    autofit(ped, f)
    local np = measure_bones("ped", ped, ped)
    local nf = measure_bones("fish", f, ped)
    -- Every other fish of this test too (a second fish in the other hand): origin and bone 4.
    for _, h in made do
        if h ~= f and valid(h) then
            local line = "m other"
            for _, i in { 0, 4 } do
                local okb, bx, by, bz = native(BONE_AT, "h,i32->v3", h, i)
                if okb and type(bx) == "number" then
                    local okl, lx, ly, lz = native(TO_LOCAL, "h,v3->v3", ped, bx, by, bz)
                    if okl and type(lx) == "number" then
                        line ..= string.format(" %d:%.3f,%.3f,%.3f", i, lx, ly, lz)
                    end
                end
            end
            table.insert(out_lines, line)
        end
    end
    table.insert(out_lines, string.format("measure end: %d player bones, %d fish bones", np, nf))
end

-- Watcher: one log line whenever what the game says about the fish changes, so a sprint or
-- a jump that breaks the carry leaves a timeline (no key needed).
local watch_fish: string? = nil
local watch_last = ""
local watch_t = 0
local function q(name: string, sig: string, ...: any): string
    local ok, v = native(name, sig, ...)
    if not ok then return "?" end
    if type(v) == "boolean" then return if v then "1" else "0" end
    return tostring(v)
end
-- Calibration (Num 1): finds out what each turn value does without any nudging. It measures
-- the fish as carried, then turns it 30 degrees on one axis at a time; each turn shows from
-- the next pick-up, so the player only drops the fish and picks it up again three times.
-- Every measurement goes to the log ("calib ..." lines) for working out the axes.
local calib: { step: number, base: { number }, a: number }? = nil
local carry_t = 0
local carry_measured = false
-- Which pose slot serves which hand, measured on the rat hold with a gar in each hand:
-- slot 0 = RIGHT hand, slot 1 = LEFT hand (the newest fish is always in the left hand).
-- A one-hand pose is written for the LEFT hand; the right hand gets its mirror image
-- (x, turn y and turn z change sign). The hands are not exact mirrors, so SLOT_ADD holds
-- what was measured on top: on the rat hold the right hand's fish sits 2 cm further out.
-- What the gar's five passes showed (2026-12-19; the steps are in the git history of this
-- file): the ring to aim at is the one made by the index
-- finger and the thumb (pointing nearly straight ahead), low on the hand, and what counts
-- is where Yought sees the skin, not where the bones are.
local ONE_HAND: { [number]: boolean } = {
    [0x7118F0A1] = true, -- rat
    [0x4BABDBCD] = true, -- iguana
}
local SLOT_ADD: { [number]: { [number]: { number } } } = {
    [0x7118F0A1] = { [0] = { -0.02, 0, 0, 0, 0, 0 } },
}
local function send_pose(a: number, v: { number })
    local add = SLOT_ADD[a]
    for slot = 0, SLOTS - 1 do
        local d = (if add then add[slot] else nil) or { 0, 0, 0, 0, 0, 0 }
        local m = if ONE_HAND[a] and slot == 0 then -1 else 1
        vise.events.emit(EV_POSE, string.format("0x%08X %d %.3f %.3f %.3f %.0f %.0f %.0f", a, slot,
            m * v[1] + d[1], v[2] + d[2], v[3] + d[3], v[4] + d[4], m * v[5] + d[5], m * v[6] + d[6]))
    end
end

-- Review pass: when a fish has died on the ground its length is measured from its bones
-- (the two bones farthest apart), and the carry and its values are picked from the length:
-- up to BIG_FROM metres the iguana hand hold as it is, above it the turtle front carry with
-- the cobia's fitted values (2026-12-19) scaled by length. Num 0 marks the fish as looking
-- wrong; the log then has the list to work on.
local BIG_FROM = 0.8
local TINY_UNDER = 0.3
-- Big eel on the caiman carry (measured on the green moray, 2026-12-19): single turns are
-- plain turns about the carrier's right (X), forward (Y) and up (Z) axes through the fish
-- origin, and they combine as Z after Y after X (probe 40 30 -60 matched that order only).
-- The left hand follows a grip spot that turns with the fish, about 0.37 m tailward of the
-- origin. These values put the origin just behind the neck with the head half lying over the
-- right shoulder and the grip spot on top of the left shoulder (computed, not yet judged).
local BIG_EEL = { -0.09, 0.0, -0.02, -20, 40, 0 } -- across the back of the neck, resting on the shoulders (Yought 2026-12-19: Z +0.03 floated, Z -0.05 "maybe up a tad")
-- How far along origin-to-nose the head-side hand goes on the front carry (0.8 unless
-- listed here by model).
local HEAD_HAND: { [string]: number } = {}
-- Species whose build, not their length, decides the hold. Florida gar (0.84 m, slender,
-- limp behind the shoulders): front carry left the left hand holding air, iguana "off",
-- armadillo "worse"; the rat's hold (gripped behind the head, body hanging) "lowkey works"
-- (Yought, 2026-12-19).
local SPECIES_HOLD: { [string]: number } = {
    ["0xB6E532E2CA5A44DB"] = 0xFDF3060A, -- Florida gar -> rat hold; vise-validate: model-hash
    -- TEST: red snapper on the rat hold with no pose yet, to measure where it sits on a
    -- hold that does obey the pose values.
    ["0x150551C453EA7AF1"] = 0xF5C4C2BD, -- softshell turtle hold (Yought: "close", wants the belly in the palm); Northern red snapper; vise-validate: model-hash
}
-- Shift and turn for a species on its own hold. Gar on the rat hold, measured: the hand
-- closes on the fish origin, the head points forward 0.32 m and the tail hangs. Yought
-- wants the hand at the neck, so the fish goes 12 cm back and 7 cm down (the neck bone
-- lands where the origin was). First try; the frame of a shift on a one-hand hold is not
-- yet known.
local SPECIES_POSE: { [string]: { number } } = {
    -- Left-hand values. Gar on the rat hold: accepted by Yought 2026-12-19 ("THAT is good").
    ["0xB6E532E2CA5A44DB"] = { -0.05, -0.14, -0.08, -15, 0, -19 }, -- Florida gar; vise-validate: model-hash
    -- Red snapper on the rat hold, no pose (measured): head forward and a little up, tail
    -- hanging down, the fist in the middle of the body ("not sure this hold could work").
    -- TEST, a gill grip: the gill area (around bones 9 to 13) to the ring and the fish's
    -- flank against the palm instead of the fist inside the body.
    ["0x150551C453EA7AF1"] = { 0, 0, 0, -59, -54, 26 }, -- TEST (pass 2: head swung 60 degrees forward, it was inside the stomach): a 95 degree roll about the fish's own length (measured on the softshell hold), meant to bring the back up and the belly into the palm; Northern red snapper; vise-validate: model-hash
    -- Red snapper: a shift on the iguana hold did nothing (sent -0.03, 0.02, 0.04; the fish
    -- moved 0.5 cm, measured). The hang-family holds do not obey the pose values.
}
local COBIA_LEN, COBIA_FIT = 1.2, { -0.14, 0.04, 0.13, 0, 15, 0 }
local lengths: { [number]: number } = {}
local EELS: { [string]: boolean } = {
    ["0xA6DA38950FE0CD06"] = true, -- American eel; vise-validate: model-hash
    ["0x3483B991545EB8C3"] = true, -- green moray eel; vise-validate: model-hash
    ["0xE07715A62483A78F"] = true, -- spotted moray eel; vise-validate: model-hash
}
local function carry_index(config: number): number
    for i, c in CARRIES do
        if c[1] == config then return i end
    end
    return 1
end
local function review_fit(e: string, f: number)
    local ped = player()
    if not ped then return end
    local pts: { { number } } = {}
    local missing = 0
    for i = 0, 120 do
        local v = local_bone(e, ped, i)
        if v then
            missing = 0
            table.insert(pts, v)
        else
            missing += 1
            if missing >= 8 then break end
        end
    end
    local len = 0
    local far = function(p: { number }, q2: { number }): number
        return math.sqrt((p[1] - q2[1]) ^ 2 + (p[2] - q2[2]) ^ 2 + (p[3] - q2[3]) ^ 2)
    end
    local end_a, end_b = pts[1], pts[1]
    for i = 1, #pts do
        for k = i + 1, #pts do
            local d = far(pts[i], pts[k])
            if d > len then len, end_a, end_b = d, pts[i], pts[k] end
        end
    end
    -- The nose is the end nearer the fish's origin (bone 0; on the cobia 0.44 m to the nose,
    -- 0.75 m to the tail tip). How far it is decides the sideways shift: the head-side hand
    -- belongs at 80% of the way from origin to nose, and species differ in how far forward
    -- their origin sits (a dolphinfish carried with the cobia's shift had the right hand
    -- past its snout, Yought 2026-12-19). 0.21 m = where that hand is, less where the
    -- turtle carry puts the origin with no shift (measured).
    local nose = if #pts > 0 then math.min(far(pts[1], end_a), far(pts[1], end_b)) else 0
    lengths[f] = len
    local own = SPECIES_HOLD[FISHES[f][1]]
    local big = len >= BIG_FROM and own == nil
    -- Three sizes: tiny fish get the small hold last picked with Num 5 (the frog's by default:
    -- Yought, 2026-12-19: rat fine, frog better, squirrel okay; snake folds the head in, toad
    -- and turtle hold the hand too wide), middle ones the iguana's, big ones the turtle's.
    -- Eels under the big size are the exception: the iguana hold folds them, both snake
    -- holds coil them (coral snake) or loop them into a ring (corn snake); the armadillo's
    -- lets the body hang from the hand ("kinda works", Yought 2026-12-19). A big eel (green
    -- moray, 1.74 m) is "too big for the dillo hold" and goes to the front carry like any
    -- big fish.
    local is_eel = EELS[FISHES[f][1]] == true
    local eel = is_eel and not big
    -- A big eel (green moray, 1.74 m) is stiff from the nose to mid-body and limp behind it:
    -- on the front carry the stiff half sticks out sideways whatever the shift. It goes over
    -- the shoulder (caiman carry, where the left hand follows the fish: measured, a 10 cm
    -- shift moved the hand 8 cm) with the stiff half turned to point back over the shoulder.
    -- BIG_EEL is a first try, not yet judged in game.
    local big_eel = is_eel and big
    choice = carry_index(if own then own elseif eel then 0xF816092B elseif big_eel then 0x4EB07709 elseif big then 0x5FC9153D
        elseif len < TINY_UNDER then SMALL[small] else 0xF0B34B1B)
    local a = ACTION[CARRIES[choice][1]]
    if a then
        local v = { 0, 0, 0, 0, 0, 0 }
        if big then
            local k = len / COBIA_LEN
            v = { math.round((0.21 - (HEAD_HAND[FISHES[f][1]] or 0.8) * nose) * 100) / 100, math.round(COBIA_FIT[2] * k * 100) / 100,
                math.round(COBIA_FIT[3] * k * 100) / 100, 0, COBIA_FIT[5], 0 }
        end
        if big_eel then v = table.clone(BIG_EEL) end
        local sp = SPECIES_POSE[FISHES[f][1]]
        if sp and not big then v = table.clone(sp) end
        poses[a] = v
        if plugin_version ~= "0.0.1-research" then send_pose(a, v) end
    end
    vise.events.emit(EV_SET, string.format("%s 0x%08X", FISHES[f][1], CARRIES[choice][1]))
    native("TASK::_REQUEST_CARRIABLE_CONFIG", "u32,h->", CARRIES[choice][1], ped)
    log(string.format("review: %s (%d of %d) length %.2f m, nose %.2f m, %d bones -> %s; %s", FISHES[f][2], f, #FISHES, len, nose, #pts,
        tostring(CARRIES[choice][2]), if a then pose_line(a) else "no set"))
    say(string.format("%s: %.2f m, %s. Pick it up", FISHES[f][2], len, if eel then "eel hold" elseif big then "front carry" elseif len < TINY_UNDER then "small hold" else "hand hold"))
end
-- Sway (stiffness research, 2026-12-19). A carried fish is a frozen pose; a carried animal
-- moves a little as the carrier walks and settles when he stops. The script does that
-- follow-through itself: a damped spring is driven by the fish's own acceleration, and the
-- parts of the body that hang free of the hand are turned a little toward where the spring
-- says they lag, through VISE's pose service, every tick.
--
-- Three things that service needs in VISE 0.9.0, each found the hard way:
--   * the ped as its ADDRESS (fish-carry's "resolve"; a script handle finds nobody),
--   * the bone as its INDEX in the skeleton (a name is hashed and never matches),
--   * the turn in the bone's OWN axes (the service multiplies it on after the bone's turn).
-- So nothing here assumes how a species' bones are laid out: each tick the bones' model-space
-- positions and turns are read from the skeleton (docs/re-deep/skeleton-pose-1.0.2.1.md:
-- 0x30 bytes a bone, turn then position, model-space block after the local one), the wanted
-- turn is worked out in model space and carried into each bone's own axes.
-- Two chains run out from the root: tail (skel_tail0..) and front (skel_spine0.., head).
-- A chain is left alone up to the bone the hand holds; beyond it the bones swing, more
-- toward the free end.
-- Each chain swings like a pendulum of its free length: a short tail quickly, a long hanging
-- eel slowly, so one setting suits every size.
local SWAY_FREQ_MIN, SWAY_FREQ_MAX = 0.7, 2.4 -- Hz
local SWAY_DAMP = 0.3 -- damping ratio: under 1 overshoots a little, then settles
local SWAY_GAIN = 0.12 -- radians of whole-chain bend per m/s2
local SWAY_MAX = math.rad(40)
local SWAY_FRONT = 0.6 -- a short front (head and one spine bone) is stiffer than a tail
local SWAY_GRIP = 0.11 -- m: a hand this near a chain bone holds the chain there
local SWAY_PER_CHAIN = 4
local SWAY_PER_TICK = 3
local sway_turn = 0
type Chain = { bones: { number }, first: number, factor: number, freq: number, s: { number }, sv: { number } }
local sway_e: string? = nil
local sway_stage = 0 -- 0 none, 1 waiting for the address, 2 running, 3 given up on this fish
local sway_ptr: string? = nil
local sway_hi = ""
local sway_chains: { Chain } = {}
local sway_bones = 0 -- highest bone index used, for the size of the read
local sway_array = 0 -- address of the bone array
local sway_posed = 0
local sway_p: { number }? = nil
local sway_v = { 0, 0, 0 }
local sway_a = { 0, 0, 0 }
local sway_log = 0
local sway_grip_t = 99
local sway_rest: buffer? = nil -- the carried pose's model-space bone block, read once
local sway_seen = ""
local sway_pos: { { number } } = {}
-- Straightening (2026-12-20). Every hold's own carried pose folds the fish at the root of the
-- tail (measured in the sweeps: 8 to 43 degrees, in the fish's up-down plane; Yought: "the
-- fish is bent in the middle"). The turn that lines the tail up behind the front again is
-- worked out from the carried pose itself and added to the tail's first two driven bones.
local STRAIGHTEN = true
local STRAIGHTEN_MAX = math.rad(60)
local sway_fix = { 0, 0, 0 } -- model space, axis times angle
local sway_bad = 0 -- seconds of skeleton reads that did not match the fish
local function bone_index(e: string, name: string): number
    local okh, h = pcall(vise.anim.hash, name)
    if not okh or type(h) ~= "number" then return -1 end
    if h >= 0x80000000 then h -= 0x100000000 end
    local ok, idx = native("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", e, h)
    return if ok and type(idx) == "number" then idx else -1
end
local function bone_world(e: string, i: number): { number }?
    local ok, x, y, z = native(BONE_AT, "h,i32->v3", e, i)
    if ok and type(x) == "number" and type(y) == "number" and type(z) == "number" then return { x, y, z } end
    return nil
end
local function to_model(e: string, x: number, y: number, z: number): { number }?
    local ok, lx, ly, lz = native(TO_LOCAL, "h,v3->v3", e, x, y, z)
    if ok and type(lx) == "number" and type(ly) == "number" and type(lz) == "number" then return { lx, ly, lz } end
    return nil
end
local function halves(h: string): (string, string)
    local hb = buffer.fromstring(h)
    return string.format("0x%08x%08x", buffer.readu32(hb, 4), buffer.readu32(hb, 0)), string.format("0x%08x%08x", buffer.readu32(hb, 12), buffer.readu32(hb, 8))
end
local function named_chain(e: string, names: { string }): { number }
    local out: { number } = {}
    for _, name in names do
        local i = bone_index(e, name)
        if i >= 0 and i < 80 then
            table.insert(out, i)
            sway_bones = math.max(sway_bones, i)
        end
    end
    return out
end
vise.events.on(EV_RESOLVED, function(payload: any)
    if type(payload) ~= "table" or payload.hi ~= sway_hi or sway_stage ~= 1 then return end
    local why = tostring(payload.reason)
    if payload.ok == true and type(payload.ped) == "string" and type(payload.skeleton) == "string" then
        local okr, head = pcall(function() return vise.memory.read(payload.skeleton, 0x1DC) end)
        if okr and head then
            sway_array = buffer.readu32(head, 0) + buffer.readu32(head, 4) * 4294967296
            sway_posed = buffer.readu32(head, 0x1D8)
            if sway_array > 0x10000 and sway_posed > sway_bones and sway_posed < 400 then
                sway_ptr = payload.ped
                sway_stage = 2
                local parts = {}
                for _, c in sway_chains do table.insert(parts, table.concat(c.bones, " ")) end
                table.insert(out_lines, string.format("sw on: ped %s, posed %d, chains [%s]", tostring(payload.ped), sway_posed, table.concat(parts, "] [")))
                return
            end
            why = string.format("skeleton layout (array %x, posed %d, bones to %d)", sway_array, sway_posed, sway_bones)
        else
            why = "skeleton unreadable"
        end
    end
    sway_stage = 3
    table.insert(out_lines, "sw off: " .. why)
end)
local function sway_stop()
    if sway_ptr then
        local ptr = sway_ptr
        pcall(function() return vise.anim.pose.clear(ptr) end)
    end
    sway_e, sway_ptr, sway_stage, sway_p = nil, nil, 0, nil
    sway_grip_t = 99
    sway_rest, sway_seen = nil, ""
    sway_bad = 0
    sway_fix = { 0, 0, 0 }
end
-- Where the hands hold: the ring of thumb and index finger of each hand, in the fish's model
-- space. A chain is held at the last of its bones that a ring is near.
local function sway_grip(e: string, ped: string, pos: { { number } })
    local rings: { { number } } = {}
    for _, base in { 120, 328 } do
        local sx, sy, sz, n = 0, 0, 0, 0
        for _, i in { 0, 1, 2, 5, 6, 7, 8 } do
            local w = bone_world(ped, base + i)
            if w then sx, sy, sz, n = sx + w[1], sy + w[2], sz + w[3], n + 1 end
        end
        if n > 0 then
            local m = to_model(e, sx / n, sy / n, sz / n)
            if m then table.insert(rings, m) end
        end
    end
    local line = "sw grip:"
    for _, c in sway_chains do
        c.first = 1
        for j, bone in c.bones do
            local q = pos[bone]
            for _, r in rings do
                if q and math.sqrt((q[1] - r[1]) ^ 2 + (q[2] - r[2]) ^ 2 + (q[3] - r[3]) ^ 2) < SWAY_GRIP then c.first = j + 1 end
            end
        end
        -- The free part's length sets how fast it swings (a rod hung by one end: 2/3 of it).
        local free = 0
        for j = math.max(c.first, 2), #c.bones do
            local q0, q1 = pos[c.bones[j - 1]], pos[c.bones[j]]
            if q0 and q1 then free += math.sqrt((q1[1] - q0[1]) ^ 2 + (q1[2] - q0[2]) ^ 2 + (q1[3] - q0[3]) ^ 2) end
        end
        c.freq = math.clamp(math.sqrt(9.81 / math.max(0.02, free * 2 / 3)) / (2 * math.pi), SWAY_FREQ_MIN, SWAY_FREQ_MAX)
        line ..= string.format(" free from %d of %d (%.2f m, %.1f Hz)", c.first, #c.bones, free, c.freq)
    end
    if sway_log < 0 then table.insert(out_lines, line) end
end
local function sway_step(dt: number, ped: string, e: string?)
    if e == nil or not valid(e) then
        if sway_e then sway_stop() end
        return
    end
    if e ~= sway_e then
        sway_stop()
        sway_e, sway_bones = e, 0
        local tail, front = {}, {}
        for n = 0, 15 do table.insert(tail, "skel_tail" .. n) end
        for n = 0, 15 do table.insert(front, "skel_spine" .. n) end
        for n = 0, 3 do table.insert(front, "skel_neck" .. n) end
        table.insert(front, "skel_head")
        sway_chains = {
            { bones = named_chain(e, tail), first = 1, factor = 1, freq = 1.6, s = { 0, 0, 0 }, sv = { 0, 0, 0 } },
            { bones = named_chain(e, front), first = 1, factor = 1, freq = 1.6, s = { 0, 0, 0 }, sv = { 0, 0, 0 } },
        }
        if #sway_chains[2].bones <= 3 then sway_chains[2].factor = SWAY_FRONT end
        local okp, avail = pcall(function() return vise.anim.pose.is_available() end)
        if #sway_chains[1].bones + #sway_chains[2].bones < 2 or not (okp and avail) then
            sway_stage = 3
            table.insert(out_lines, string.format("sw off: %d tail and %d front bones, pose service %s", #sway_chains[1].bones, #sway_chains[2].bones, tostring(avail)))
            return
        end
        local lo, hi = halves(e)
        sway_hi, sway_stage, sway_log = hi, 1, -1
        vise.events.emit(EV_RESOLVE, lo .. " " .. hi)
        return
    end
    if sway_stage ~= 2 then return end
    local ptr = sway_ptr :: string
    dt = math.clamp(dt, 0.001, 0.05)
    -- Every bone's model-space turn and position, in one read. The carried pose is frozen, so
    -- it is read ONCE, before any turn of ours is in it: the pose pass runs on other threads,
    -- and a read every tick sometimes caught it half-written (the fish thrashed). Two reads a
    -- tick apart must agree before the pose is trusted.
    if sway_rest == nil then
        local okr, block = pcall(function() return vise.memory.read(sway_array + (sway_posed + 1) * 0x30, (sway_bones + 1) * 0x30) end)
        if not okr or not block then return end
        local text = buffer.tostring(block)
        if text ~= sway_seen then
            sway_seen = text
            return
        end
        -- Trust the block only if it is this fish's pose: every chain bone where the game
        -- itself says that bone is (sweep 4: a block read too early, or through an address
        -- left from the fish before, held NaNs and 1e30s, and the straightener turned a tail
        -- 130 degrees on it). Wrong: read again, and give up on this fish after 2 s.
        local good = true
        local read_pos: { { number } } = {}
        for _, c in sway_chains do
            for _, bone in c.bones do
                local o = bone * 0x30
                local q = { buffer.readf32(block, o + 16), buffer.readf32(block, o + 20), buffer.readf32(block, o + 24) }
                read_pos[bone] = q
                local w = bone_world(e, bone)
                local mm = if w then to_model(e, w[1], w[2], w[3]) else nil
                if not mm then good = false break end
                local d = (q[1] - mm[1]) ^ 2 + (q[2] - mm[2]) ^ 2 + (q[3] - mm[3]) ^ 2
                if d ~= d or d > 0.08 ^ 2 then good = false break end
            end
            if not good then break end
        end
        if not good then
            sway_seen = ""
            sway_bad += dt
            if sway_bad > 2 then
                sway_stage = 3
                table.insert(out_lines, "sw off: the skeleton read never matched this fish")
            end
            return
        end
        sway_rest = block
        sway_pos = read_pos
        sway_fix = { 0, 0, 0 }
        local tb, fb = sway_chains[1].bones, sway_chains[2].bones
        if STRAIGHTEN and #tb >= 2 and #fb >= 1 then
            local o0, f1, t1 = sway_pos[tb[1]], sway_pos[fb[#fb]], sway_pos[tb[math.min(3, #tb)]]
            local fx, fy, fz = o0[1] - f1[1], o0[2] - f1[2], o0[3] - f1[3] -- from the head back through the root
            local tx, ty, tz = t1[1] - o0[1], t1[2] - o0[2], t1[3] - o0[3]
            local fl, tl = math.sqrt(fx * fx + fy * fy + fz * fz), math.sqrt(tx * tx + ty * ty + tz * tz)
            if fl > 0.005 and tl > 0.005 then
                fx, fy, fz, tx, ty, tz = fx / fl, fy / fl, fz / fl, tx / tl, ty / tl, tz / tl
                -- t x f, scaled to the angle between them: turns the tail onto the line.
                local cx, cy, cz = ty * fz - tz * fy, tz * fx - tx * fz, tx * fy - ty * fx
                local sn = math.sqrt(cx * cx + cy * cy + cz * cz)
                local ang = math.min(math.atan2(sn, tx * fx + ty * fy + tz * fz), STRAIGHTEN_MAX)
                -- A carried pose folds a tail up to about 45 degrees; more is not a fold to undo.
                if sn > 0.0001 and ang > math.rad(3) and math.atan2(sn, tx * fx + ty * fy + tz * fz) < math.rad(70) then
                    sway_fix = { cx / sn * ang, cy / sn * ang, cz / sn * ang }
                end
                table.insert(out_lines, string.format("sw straighten: tail bent %.1f deg, turn %.2f %.2f %.2f", math.deg(math.atan2(sn, tx * fx + ty * fy + tz * fz)),
                    sway_fix[1], sway_fix[2], sway_fix[3]))
            end
        end
        -- For the record: each bone's own x axis against the direction to the next bone, by
        -- both ways of reading the stored turn (a = q v q*, b = q* v q).
        for _, c in sway_chains do
            local line = "sw axes"
            for j = 1, #c.bones - 1 do
                local o = c.bones[j] * 0x30
                local qx, qy, qz, qw = buffer.readf32(block, o), buffer.readf32(block, o + 4), buffer.readf32(block, o + 8), buffer.readf32(block, o + 12)
                local h, t = sway_pos[c.bones[j]], sway_pos[c.bones[j + 1]]
                local ux, uy, uz = t[1] - h[1], t[2] - h[2], t[3] - h[3]
                local ul = math.max(0.0001, math.sqrt(ux * ux + uy * uy + uz * uz))
                -- q rotates (1,0,0) to this column; q* rotates it to this row.
                local ax, ay, az = 1 - 2 * (qy * qy + qz * qz), 2 * (qx * qy + qw * qz), 2 * (qx * qz - qw * qy)
                local bx, by, bz = 1 - 2 * (qy * qy + qz * qz), 2 * (qx * qy - qw * qz), 2 * (qx * qz + qw * qy)
                line ..= string.format(" %d:a%.2f b%.2f n%.2f", c.bones[j], (ax * ux + ay * uy + az * uz) / ul, (bx * ux + by * uy + bz * uz) / ul,
                    math.sqrt(qx * qx + qy * qy + qz * qz + qw * qw))
            end
            table.insert(out_lines, line)
        end
    end
    local block = sway_rest :: buffer
    local pos = sway_pos
    -- Acceleration of the fish's root in the world, smoothed twice, then in model space.
    local root = bone_world(e, 0)
    if not root then return end
    local p = sway_p
    sway_p = root
    if p == nil then return end
    local k1, k2 = math.min(1, dt * 20), math.min(1, dt * 16)
    for i = 1, 3 do
        local v = (root[i] - p[i]) / dt
        local nv = sway_v[i] + (v - sway_v[i]) * k1
        local acc = math.clamp((nv - sway_v[i]) / dt, -12, 12)
        sway_v[i] = nv
        sway_a[i] += (acc - sway_a[i]) * k2
    end
    local m0 = to_model(e, root[1], root[2], root[3])
    local m1 = to_model(e, root[1] + sway_a[1], root[2] + sway_a[2], root[3] + sway_a[3])
    if not (m0 and m1) then return end
    sway_grip_t += dt
    if sway_grip_t > 1 then
        sway_grip_t = 0
        sway_grip(e, ped, pos)
        if sway_log < 0 then
            -- Once per fish: does the skeleton's model space agree with the entity's own?
            local last = sway_chains[1].bones[#sway_chains[1].bones] or sway_chains[2].bones[1]
            local w = bone_world(e, last)
            local mm = if w then to_model(e, w[1], w[2], w[3]) else nil
            local q = pos[last]
            if mm and q then
                table.insert(out_lines, string.format("sw check bone %d: skeleton %.3f,%.3f,%.3f entity %.3f,%.3f,%.3f", last, q[1], q[2], q[3], mm[1], mm[2], mm[3]))
            end
            sway_log = 0
        end
    end
    local driven = 0
    for _, c in sway_chains do driven += math.clamp(#c.bones - c.first + 1, 0, SWAY_PER_CHAIN) end
    local spread = math.max(1, math.ceil(driven / SWAY_PER_TICK))
    sway_turn += 1
    local sway_id = 0
    for ci, c in sway_chains do
        local n = #c.bones - c.first + 1
        if n < 1 then continue end
        -- The chain's lag: a spring toward -gain * acceleration, in the fish's model space.
        local w = 2 * math.pi * c.freq
        local len = 0
        for i = 1, 3 do
            local drive = -SWAY_GAIN * (m1[i] - m0[i])
            c.sv[i] += (-w * w * c.s[i] - 2 * SWAY_DAMP * w * c.sv[i] + w * w * drive) * dt
            c.s[i] += c.sv[i] * dt
            len += c.s[i] ^ 2
        end
        len = math.sqrt(len)
        if len > SWAY_MAX then
            for i = 1, 3 do c.s[i] *= SWAY_MAX / len end
        end
        local sway_s = c.s
        -- pose.set is costly in VISE 0.9.0 (about 2 ms a call here: every call looks the ped up
        -- again and republishes all of its bones; 21 calls a tick on an eel cost 30-90 ms a
        -- frame). So at most SWAY_PER_CHAIN bones of a chain are driven, evenly spaced, and
        -- only SWAY_PER_TICK calls are made a tick, in turn; the 500 ms hold covers the gap.
        local m = math.min(n, SWAY_PER_CHAIN)
        local total = m * (m + 1) / 2
        for k = 1, m do
            sway_id += 1
            if sway_id % spread ~= sway_turn % spread then continue end
            local j = c.first + math.floor((k - 1) * n / m)
            local jn = if k < m then c.first + math.floor(k * n / m) else #c.bones
            local bone = c.bones[j]
            -- u: along the chain toward its free end.
            local to = pos[c.bones[jn]]
            local from = pos[bone]
            if jn == j then from = pos[c.bones[j - 1] or bone] end
            local ux, uy, uz = to[1] - from[1], to[2] - from[2], to[3] - from[3]
            local ul = math.sqrt(ux * ux + uy * uy + uz * uz)
            if ul < 0.0005 then continue end
            ux, uy, uz = ux / ul, uy / ul, uz / ul
            local share = c.factor * k / total
            -- Turn about u x s swings u toward s.
            local wx = (uy * sway_s[3] - uz * sway_s[2]) * share
            local wy = (uz * sway_s[1] - ux * sway_s[3]) * share
            local wz = (ux * sway_s[2] - uy * sway_s[1]) * share
            if ci == 1 and k <= 2 then
                local part = if m == 1 then 1 elseif k == 1 then 0.6 else 0.4
                wx, wy, wz = wx + sway_fix[1] * part, wy + sway_fix[2] * part, wz + sway_fix[3] * part
            end
            -- Into the bone's own axes: v' = conj(q) v q.
            local o = bone * 0x30
            local qx, qy, qz, qw = buffer.readf32(block, o), buffer.readf32(block, o + 4), buffer.readf32(block, o + 8), buffer.readf32(block, o + 12)
            local tx, ty, tz = 2 * (wy * qz - wz * qy), 2 * (wz * qx - wx * qz), 2 * (wx * qy - wy * qx)
            local bx = wx + qw * tx + (ty * qz - tz * qy)
            local by = wy + qw * ty + (tz * qx - tx * qz)
            local bz = wz + qw * tz + (tx * qy - ty * qx)
            local ang = math.sqrt(bx * bx + by * by + bz * bz)
            local q
            if ang < 0.00001 then
                q = { x = 0, y = 0, z = 0, w = 1 }
            else
                local sn = math.sin(ang / 2) / ang
                q = { x = bx * sn, y = by * sn, z = bz * sn, w = math.cos(ang / 2) }
            end
            pcall(function() return vise.anim.pose.set(ptr, bone, { rot = q, additive = true, weight = 1, ttl = 500 }) end)
        end
    end
    sway_log += dt
    if sway_log > 1.5 and #out_lines < 8 then
        sway_log = 0
        local t, f = sway_chains[1].s, sway_chains[2].s
        table.insert(out_lines, string.format("sw tail %.1f %.1f %.1f front %.1f %.1f %.1f deg | acc %.2f %.2f %.2f", math.deg(t[1]), math.deg(t[2]), math.deg(t[3]),
            math.deg(f[1]), math.deg(f[2]), math.deg(f[3]), m1[1] - m0[1], m1[2] - m0[2], m1[3] - m0[3]))
    end
end

-- Verdicts (Num 1 = this hold is good, Num 0 = looks wrong): one log line with the fish, the
-- carry and the pose, to pair with the grip snapshot of the same pick-up. The pairs are the
-- examples a hold scorer is fitted to.
local function verdict(good: boolean)
    local a = ACTION[CARRIES[choice][1]]
    log(string.format("%s: %s (%s) length %.2f m, carry %d %s; %s", if good then "REVIEW GOOD" else "REVIEW WRONG",
        FISHES[fish][2], FISHES[fish][1],
        lengths[fish] or 0, choice, tostring(CARRIES[choice][2]), if a then pose_line(a) else "no set"))
    say((if good then "Marked as GOOD: " else "Marked as looking wrong: ") .. FISHES[fish][2] .. ", " .. tostring(CARRIES[choice][2]))
end

-- Grip snapshot: two seconds into every carry, without a key, the bones of both hands and
-- of the carried body go to the log ("g ..." lines, same frame as the "m" lines).
local function bones_range(tag: string, e: string, ped: string, from: number, to: number)
    local line, on_line = "", 0
    for i = from, to do
        local ok, x, y, z = native(BONE_AT, "h,i32->v3", e, i)
        if not ok or type(x) ~= "number" or (x == 0 and y == 0 and z == 0) then continue end
        local ok2, lx, ly, lz = native(TO_LOCAL, "h,v3->v3", ped, x, y, z)
        if not ok2 or type(lx) ~= "number" then continue end
        line ..= string.format(" %d:%.3f,%.3f,%.3f", i, lx, ly, lz)
        on_line += 1
        if on_line == 8 then
            table.insert(out_lines, "g " .. tag .. line)
            line, on_line = "", 0
        end
    end
    if on_line > 0 then table.insert(out_lines, "g " .. tag .. line) end
end
local function grip_snapshot(ped: string, held: string)
    if #out_lines > 150 then return end
    local v = best_carry(held)
    table.insert(out_lines, string.format("g begin fish %d %s, chosen carry %d %s, game's pick %s", fish, FISHES[fish][2],
        choice, tostring(CARRIES[choice][2]), if v then string.format("0x%08X %s", v, carry_name(v)) else "?"))
    bones_range("L", ped, ped, 119, 150)
    bones_range("R", ped, ped, 327, 358)
    bones_range("body", held, ped, 0, 60)
    table.insert(out_lines, "g end")
end

-- Swing recorder: while anything is carried (a fish or a real dead animal), the distance
-- from its bone 0 to a few other bones is sampled every tick. A rigid body keeps those
-- distances; a limp one changes them as the carrier moves. Every 4 seconds one line says how
-- much each sampled bone's distance moved ("s ..."), with the body's ragdoll flag.
local swing_e: any = nil
local swing_t = 0
local swing_lo: { [number]: number } = {}
local swing_hi: { [number]: number } = {}
local function swing(dt: number, e: any)
    if e == nil then swing_e = nil return end
    if e ~= swing_e then swing_e, swing_t, swing_lo, swing_hi = e, 0, {}, {} end
    local ok0, ox, oy, oz = native(BONE_AT, "h,i32->v3", e, 0)
    if not ok0 or type(ox) ~= "number" then return end
    for i = 4, 40, 4 do
        local ok, x, y, z = native(BONE_AT, "h,i32->v3", e, i)
        if ok and type(x) == "number" and not (x == 0 and y == 0 and z == 0) then
            local d = math.sqrt((x - ox) ^ 2 + (y - oy) ^ 2 + (z - oz) ^ 2)
            swing_lo[i] = math.min(swing_lo[i] or d, d)
            swing_hi[i] = math.max(swing_hi[i] or d, d)
        end
    end
    swing_t += dt
    if swing_t < 4 then return end
    local line = ""
    for i = 4, 40, 4 do
        if swing_lo[i] then
            line ..= string.format(" %d:%.2f+%.3f", i, swing_lo[i], swing_hi[i] - swing_lo[i])
        end
    end
    if #out_lines < 200 then
        table.insert(out_lines, string.format("s ragdoll=%s ped=%s%s",
            q("PED::IS_PED_RAGDOLL", "h->b", e), q("ENTITY::IS_ENTITY_A_PED", "h->b", e), line))
    end
    swing_t, swing_lo, swing_hi = 0, {}, {}
end

-- Tried 2026-12-19: PED::_REQUEST_RAGDOLL_FOR_PED on a carried fish ("script" and "relax"
-- requests, 0x80-byte struct through "h,buf->b") returns true and the fish falls out of
-- the hand. Limp and carried exclude each other, so the test key was removed.
local function watch(dt: number)
    watch_t += dt
    local ped = player()
    if not ped then return end
    local ok, held = native("PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", ped)
    local carrying = ok and valid(held)
    if carrying then
        carry_t += dt
    else
        carry_t = 0
        carry_measured = false
    end
    if carrying and carry_t > 2 and not carry_measured then
        carry_measured = true
        grip_snapshot(ped, held)
    end
    swing(dt, if carrying then held else nil)
    sway_step(dt, ped, if carrying and carry_t > 1.5 then held else nil)
    if carrying and watch_fish == nil then watch_fish = held end
    if watch_fish == nil then watch_fish = last_fish end
    local f = watch_fish
    if f == nil then return end
    local line
    if not valid(f) then
        line = "fish handle no longer valid; held=" .. (if carrying then tostring(held) else "none")
    else
        local v = best_carry(f)
        line = string.format(
            "held=%s something=%s slots=%s | fishrag=%s fish state=%s type=%s carriable=%s blocked=%s dead=%s ped=%s obj=%s attached=%s to=%s pick=%s | jump=%s ragdoll=%s",
            if not carrying then "none" elseif held == f then "fish" else "OTHER " .. tostring(held),
            q("ENTITY::_GET_IS_CARRYING_SOMETHING", "h->b", ped),
            q("ENTITY::_GET_NUMBER_OF_FILLED_CARRY_SLOTS", "h->u32", ped),
            q("PED::IS_PED_RAGDOLL", "h->b", f),
            q("ENTITY::GET_CARRIABLE_ENTITY_STATE", "h->u32", f),
            q("ENTITY::_GET_CARRIABLE_ENTITY_CARRY_TYPE", "h->i32", f),
            q("TASK::GET_IS_CARRIABLE_ENTITY", "h->b", f),
            q("ENTITY::_GET_IS_CARRIABLE_ENTITY_BLOCKED", "h,b->b", f, false),
            q("ENTITY::IS_ENTITY_DEAD", "h->b", f),
            q("ENTITY::IS_ENTITY_A_PED", "h->b", f),
            q("ENTITY::IS_ENTITY_AN_OBJECT", "h->b", f),
            q("ENTITY::IS_ENTITY_ATTACHED", "h->b", f),
            (function()
                local ok2, to = native("ENTITY::GET_ENTITY_ATTACHED_TO", "h->h", f)
                if not ok2 or not valid(to) then return "none" end
                return if to == ped then "player" else tostring(to)
            end)(),
            if v then string.format("0x%08X", v) else "?",
            q("PED::IS_PED_JUMPING", "h->b", ped),
            q("PED::IS_PED_RAGDOLL", "h->b", ped))
    end
    if line ~= watch_last then
        watch_last = line
        if #out_lines < 200 then
            table.insert(out_lines, string.format("w %.2f %s", watch_t, line))
        end
    end
    if not valid(f) or (not carrying and f ~= last_fish) then watch_fish = nil end
end


-- Hold sweep (End key, 2026-12-20): an unattended pass over the hold table, so no one has to
-- spawn, pick up and describe each fish. For each entry: a dead fish of that species is made in
-- front of the player, given that hold (and pose, if the entry has one) and handed over by
-- script; once it has hung in the hand for SWEEP_SETTLE seconds, both hands' bones and every
-- fish bone go to the log in player-local coordinates ("sw" lines), then the fish is deleted
-- and the next entry starts. Sway and the watcher are off during the sweep, so the dump is the
-- hold itself. Stand still on open, flat ground with empty hands. End again stops it.
-- Poses: sweep 2 values (project files hold-sweep/fits-sweep1.csv), worked out from sweep 1.
-- Holds: Yought's picks from the hold-mapper sheets (2026-12-19/20), unnudged; tucks on the
-- gopher tortoise hold with the snapper's turn; then the alternative holds to compare.
local TUCK = { 0, 0, 0, -59, -54, 26 }
-- Poses: sweep 2 fits (hold-sweep/fits-sweep2.csv), fitted at about 1.1x the biggest length seen.
-- Sweep 6 (2026-12-21): a check run of the sweep 5 fits (hold-sweep/big-fish-holds.csv), all on
-- the snapping turtle front carry. "fit" = the pose is taken from the fifth field's rows
-- { fitted length, pose }, shift and turn interpolated by the spawned fish's length (its two
-- farthest bones) and clamped to the rows. "size" = the pose is worked out from the spawned
-- fish (its length and nose distance) the way the mod's data/carry does for the front carry.
-- Sweeps 1 to 5: this file's history and hold-sweep/*.log.
local SWEEP: { { any } } = {
    { "Atlantic goliath grouper", 0x5FC9153D, "fit", nil, { { 1.25, { 0.233, 0.382, 0.184, -80, 15, -52 } }, { 1.44, { 0.212, 0.462, 0.199, -79, 17, -53 } } } },
    { "Atlantic bluefin tuna", 0x5FC9153D, "fit", nil, { { 1.39, { 0.214, -0.023, 0.434, 29, 54, 25 } }, { 1.51, { 0.242, 0.082, 0.438, 27, 54, 24 } } } },
    { "Atlantic sailfish", 0x5FC9153D, "fit", nil, { { 1.71, { 0.365, 0.563, -0.137, -84, 14, -56 } } } },
    { "North Atlantic swordfish", 0x5FC9153D, "fit", nil, { { 1.59, { 0.168, 0.383, 0.122, -85, 13, -57 } }, { 1.68, { 0.17, 0.483, 0.094, -85, 11, -56 } } } },
    { "Nurse shark", 0x5FC9153D, "fit", nil, { { 1.54, { 0.536, 0.434, -0.184, -84, -11, -60 } }, { 1.73, { 0.68, 0.551, -0.253, -86, -14, -61 } } } },
    { "Atlantic stingray", 0x5FC9153D, "fit", nil, { { 0.60, { 0.157, 0.006, 0.091, -36, 25, 4 } } } },
    { "Blacktip shark", 0x5FC9153D, "size" }, -- both sweep 5 runs fell in a game freeze
}
-- The fitted holds run twice: each spawn comes out a different size, and the fit needs the
-- spread. Entries with a true fourth field run once.
do
    local runs: { { any } } = {}
    for _, entry in SWEEP do
        table.insert(runs, entry)
        if not entry[4] then table.insert(runs, entry) end
    end
    SWEEP = runs
end
local SWEEP_SETTLE = 4.0 -- 2.5 s caught two entries before the hands had settled
type Sweep = { i: number, e: string?, t: number, stage: string, asks: number, held_t: number, pose: { number }? }
local sweep: Sweep? = nil

local function sweep_model(name: string): string?
    for _, f in FISHES do
        if f[2] == name then return f[1] end
    end
    return nil
end

local function sweep_dump(entry: { any }, e: string, ped: string)
    local a = ACTION[entry[2]]
    local pose = (sweep :: Sweep).pose or { 0, 0, 0, 0, 0, 0 }
    -- Length from the fish's bones (the two farthest apart), as the review pass measures it.
    local pts: { { number } } = {}
    local missing = 0
    for i = 0, 120 do
        local v = local_bone(e, ped, i)
        if v then missing = 0; table.insert(pts, v) else
            missing += 1
            if missing >= 8 then break end
        end
    end
    local len = 0
    for i = 1, #pts do
        for k = i + 1, #pts do
            len = math.max(len, math.sqrt((pts[i][1] - pts[k][1]) ^ 2 + (pts[i][2] - pts[k][2]) ^ 2 + (pts[i][3] - pts[k][3]) ^ 2))
        end
    end
    local v = best_carry(e)
    local head = string.format("%d/%d %s %s carry 0x%08X %s set 0x%08X pose %.3f %.3f %.3f %d %d %d len %.3f", (sweep :: Sweep).i, #SWEEP,
        tostring(sweep_model(entry[1])), entry[1], entry[2], carry_name(entry[2]), a or 0,
        pose[1], pose[2], pose[3], pose[4], pose[5], pose[6], len)
    table.insert(out_lines, "sw begin " .. head .. string.format(" game_pick %s", if v then string.format("0x%08X", v) else "?"))
    local function rng(tag: string, ent: string, from: number, to: number)
        local line, on_line = "", 0
        for i = from, to do
            local p = local_bone(ent, ped, i)
            if p then
                line ..= string.format(" %d:%.3f,%.3f,%.3f", i, p[1], p[2], p[3])
                on_line += 1
                if on_line == 8 then
                    table.insert(out_lines, "sw " .. tag .. line)
                    line, on_line = "", 0
                end
            end
        end
        if on_line > 0 then table.insert(out_lines, "sw " .. tag .. line) end
    end
    rng("L", ped, 119, 181)
    rng("R", ped, 327, 389)
    -- the body for the two-arm carries: every bone below the left hand's and between the hands'
    -- (spine, neck, clavicles, upper and lower arms are among them), by index
    rng("body", ped, 0, 118)
    rng("body", ped, 182, 326)
    rng("fish", e, 0, 199)
    local ok, x, y, z = native("ENTITY::GET_ENTITY_COORDS", "h,b->v3", e, true)
    if ok and type(x) == "number" then
        local o = to_model(ped, x, y, z)
        if o then table.insert(out_lines, string.format("sw origin %.3f,%.3f,%.3f", o[1], o[2], o[3])) end
    end
    table.insert(out_lines, "sw end " .. head)
end

local function sweep_drop(s: Sweep)
    sway_stop()
    if s.e and valid(s.e) then native("ENTITY::DELETE_ENTITY", "buf->", buffer.fromstring(s.e)) end
    s.e = nil
end

local function sweep_start_entry(s: Sweep)
    local ped = player()
    local entry = SWEEP[s.i]
    local model = sweep_model(entry[1])
    if not ped or not model then
        log("sweep: skipped " .. entry[1] .. (if model then " (no player)" else " (model unknown)"))
        s.stage = "next"
        return
    end
    local a = ACTION[entry[2]]
    vise.events.emit(EV_POSE_RESET)
    poses = {}
    s.pose = nil
    if a and entry[3] ~= "size" then
        local pose = table.clone(entry[3] or { 0, 0, 0, 0, 0, 0 })
        poses[a] = pose
        s.pose = pose
        send_pose(a, pose)
    end
    vise.events.emit(EV_CLEAR, "all")
    vise.events.emit(EV_SET, string.format("%s 0x%08X", model, entry[2]))
    native("TASK::_REQUEST_CARRIABLE_CONFIG", "u32,h->", entry[2], ped)
    choice = carry_index(entry[2])
    local ok_c, x, y, z = native("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    local ok_f, fx, fy = native("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    if not ok_c or type(x) ~= "number" then s.stage = "next" return end
    if not ok_f or type(fx) ~= "number" then fx, fy = 0, 1 end
    s.stage, s.t, s.asks, s.held_t = "spawning", 0, 0, 0
    say(string.format("Sweep %d of %d: %s, %s", s.i, #SWEEP, entry[1], carry_name(entry[2])))
    director:spawn_async({ model = model, x = x + fx * 1.2, y = y + fy * 1.2, z = z, snap_ground = false, search_radius = 3.0, timeout_ms = 8000 },
        function(h: string?, err: string?)
            if sweep ~= s then
                if h and valid(h) then native("ENTITY::DELETE_ENTITY", "buf->", buffer.fromstring(h)) end
                return
            end
            if not h then
                log("sweep: " .. entry[1] .. " did NOT appear: " .. tostring(err))
                s.stage = "next"
                return
            end
            table.insert(made, h)
            for _, i in FLAGS do
                native("ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,u64,b->", h, bit(i), true)
            end
            s.e, s.t, s.stage = h, 0, "dying"
        end)
end

local function sweep_tick(dt: number)
    local s = sweep
    if not s then return end
    s.t += dt
    local ped = player()
    if not ped then return end
    if s.stage == "next" then
        if #out_lines > 0 then return end -- let the last dump reach the log first
        -- The deleted fish can count as carried for a moment (sweep 1: the next fish
        -- "never reached the hand (hands full)"): wait for empty hands, 3 s at most.
        local still = select(2, pcall(vise.native.call, "PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", ped))
        if valid(still) and s.t < 3.0 then return end
        s.i += 1
        if s.i > #SWEEP then
            sweep = nil
            vise.events.emit(EV_POSE_RESET)
            vise.events.emit(EV_CLEAR, "all")
            poses = {}
            say("Sweep done: the numbers are in the log")
            return
        end
        sweep_start_entry(s)
    elseif s.stage == "dying" then
        if s.t >= 1.0 and s.e then
            if SWEEP[s.i][3] == "size" or SWEEP[s.i][3] == "fit" then
                -- the mod's formula for the front carry (data/carry): x = 0.21 - 0.8 x nose
                -- distance, y = 0.04 x L / 1.2, z = 0.13 x L / 1.2, tilt 15
                local pts: { { number } } = {}
                local okc, ox, oy, oz = native("ENTITY::GET_ENTITY_COORDS", "h,b->v3", s.e, true)
                if okc and type(ox) == "number" then
                    local o = to_model(ped, ox, oy, oz)
                    if o then table.insert(pts, o) end
                end
                local missing = 0
                for i = 0, 120 do
                    local v = local_bone(s.e, ped, i)
                    if v then missing = 0; table.insert(pts, v) else
                        missing += 1
                        if missing >= 8 then break end
                    end
                end
                local len, nose = 0, 0
                if #pts > 1 then
                    local pa, pb = pts[1], pts[1]
                    local function far(p: { number }, q: { number }): number
                        return math.sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2 + (p[3] - q[3]) ^ 2)
                    end
                    for i = 1, #pts do
                        for k = i + 1, #pts do
                            local d = far(pts[i], pts[k])
                            if d > len then len, pa, pb = d, pts[i], pts[k] end
                        end
                    end
                    nose = math.min(far(pts[1], pa), far(pts[1], pb))
                end
                local a = ACTION[SWEEP[s.i][2]]
                local k = len / 1.2
                local pose = { 0.21 - 0.8 * nose, 0.04 * k, 0.13 * k, 0, 15, 0 }
                local fit: { { any } }? = if SWEEP[s.i][3] == "fit" then SWEEP[s.i][5] else nil
                if fit then
                    -- the fits are by the length between the two farthest bones, without
                    -- the entity's own place
                    local blen = 0
                    for i = 2, #pts do
                        for m = i + 1, #pts do
                            blen = math.max(blen, math.sqrt((pts[i][1] - pts[m][1]) ^ 2
                                + (pts[i][2] - pts[m][2]) ^ 2 + (pts[i][3] - pts[m][3]) ^ 2))
                        end
                    end
                    local lo, hi = fit[1], fit[#fit]
                    local f = if hi[1] > lo[1] then math.clamp((blen - lo[1]) / (hi[1] - lo[1]), 0, 1) else 0
                    for q = 1, 6 do pose[q] = lo[2][q] + (hi[2][q] - lo[2][q]) * f end
                    len = blen
                end
                s.pose = pose
                if a then
                    poses[a] = pose
                    send_pose(a, pose)
                end
                log(string.format("sweep: %s pose for %s: length %.3f nose %.3f", SWEEP[s.i][3], SWEEP[s.i][1], len, nose))
            end
            native("ENTITY::SET_ENTITY_HEALTH", "h,i32,u64,u64,b,b->", s.e, 0,
                "0x0000000000000000", "0x0000000000000000", false, false)
            s.stage, s.t = "dead", 0
        end
    elseif s.stage == "dead" then
        -- Hand-over 2 s after death (the mod's timing), up to three asks 2.5 s apart.
        local held = select(2, pcall(vise.native.call, "PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", ped))
        if valid(held) and held == s.e then
            s.stage, s.t = "held", 0
        elseif s.t >= 2.0 + 2.5 * s.asks then
            if s.asks >= 3 then
                log("sweep: " .. SWEEP[s.i][1] .. " never reached the hand" .. (if valid(held) then " (hands full)" else ""))
                sweep_drop(s)
                s.stage = "next"
            elseif s.e then
                s.asks += 1
                pcall(vise.native.call, "TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", s.e, SWEEP[s.i][2], ped, 0, 0)
            end
        end
    elseif s.stage == "held" then
        -- The straightener runs through the sway, so the dump shows the fish as it will look.
        if s.t > 1.5 and s.e then sway_step(dt, ped, s.e) end
        -- Sweeps 1 and 2 logged a few entries with the left arm still raised (left wrist,
        -- bone 119, above the hip): wait for it to come down, 6 s more at most.
        local wrist = local_bone(ped, ped, 119)
        local arm_down = wrist == nil or wrist[3] < 0 or s.t >= SWEEP_SETTLE + 6.0
        if s.t >= SWEEP_SETTLE and arm_down and s.e then
            sweep_dump(SWEEP[s.i], s.e, ped)
            sweep_drop(s)
            s.stage, s.t = "next", 0
        end
    elseif s.stage == "spawning" and s.t > 10 then
        log("sweep: spawn timed out for " .. SWEEP[s.i][1])
        s.stage = "next"
    end
end

local function sweep_toggle()
    if sweep then
        sweep_drop(sweep)
        sweep = nil
        vise.events.emit(EV_POSE_RESET)
        poses = {}
        say("Sweep stopped")
        return
    end
    sway_stop()
    sweep = { i = 0, e = nil, t = 0, stage = "next", asks = 0, held_t = 0 }
    log(string.format("sweep: start, %d entries", #SWEEP))
end

local function remove_all()
    for _, h in made do
        if valid(h) then native("ENTITY::DELETE_ENTITY", "buf->", buffer.fromstring(h)) end
    end
    if #made > 0 then log("removed") end
    made, jobs, last_fish = {}, {}, nil
end

-- Sweep 5 runs beside the mod itself: only the End key is live, and nothing else in this
-- script runs unless a sweep is on (its other keys are the mod's test keys too).
local SWEEP_ONLY = true
local function pressed(key: string): boolean
    if SWEEP_ONLY and key ~= "END" then return false end
    return select(2, pcall(vise.input.just_pressed, key)) == true
end

vise.on_tick(function(dt: number)
    if not SWEEP_ONLY then
        local stored = CoolerStore.tick(dt)
        if stored then log("store: " .. stored) end
        CoolerProp.tick(dt, player())
    end
    if sweep then pcall(sweep_tick, dt) elseif not SWEEP_ONLY then pcall(watch, dt) end
    for _ = 1, math.min(8, #out_lines) do
        log(table.remove(out_lines, 1) :: string)
    end
    pcall(function() director:tick(dt) end)
    if not plugin_seen and not told_missing then
        waited += dt
        if waited > 4.0 then
            told_missing = true
            say("fish-carry plugin not loaded: it starts with the game (restart once)")
        end
    end
    for _, j in jobs do
        j.t += dt
        if not valid(j.e) then continue end
        if not j.killed and j.t >= 1.0 then
            j.killed = true
            native("ENTITY::SET_ENTITY_HEALTH", "h,i32,u64,u64,b,b->", j.e, 0,
                "0x0000000000000000", "0x0000000000000000", false, false)
        end
        -- Seen in game 2026-12-19: GET_IS_CARRIABLE_ENTITY only turns true as the player picks
        -- the fish up, so waiting for it measured nothing until then. Measure 3 s after the
        -- spawn instead (2 s dead), then try to hand the fish over by script the way the
        -- cooler is handed over: plainly at 4 s, and with carrying flag 17 at 5.5 s.
        if not j.said and j.t >= 3.0 then
            j.said = true
            review_fit(j.e, j.f)
        end
        local ped = player()
        local stage = j.hand or 0
        if AUTO_HAND and j.said and ped and ((stage == 0 and j.t >= 4.0) or (stage == 1 and j.t >= 5.5)) then
            j.hand = stage + 1
            local held = select(2, pcall(vise.native.call, "PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", ped))
            if valid(held) then
                log(string.format("hand-over %d: skipped, hands full (%s)", stage + 1, if held == j.e then "this fish" else "something else"))
            else
                local cfg = CARRIES[choice][1]
                if stage == 1 then native("ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,u64,b->", j.e, bit(17), true) end
                local okt, errt = pcall(vise.native.call, "TASK::TASK_CARRIABLE", "h,u32,h,i32,i32->", j.e, cfg, ped, 0, 0)
                log(string.format("hand-over %d asked: carry 0x%08X -> %s %s", stage + 1, cfg, tostring(okt), tostring(errt)))
            end
        end
    end
    if pressed("END") then
        sweep_toggle()
    elseif pressed("NUMPAD9") then
        spawn_fish()
    elseif pressed("NUMPAD3") then
        choice = choice % #CARRIES + 1
        on = true
        apply()
    elseif pressed("NUMPAD2") then
        choice = (choice - 2) % #CARRIES + 1
        on = true
        apply()
    elseif pressed("NUMPAD5") then
        -- A small fish (measured under BIG_FROM) steps through the small-animal holds instead.
        local len = lengths[fish]
        local want
        if len and len < TINY_UNDER then
            small = small % #SMALL + 1
            want = SMALL[small]
        else
            big = big % #BIG + 1
            want = BIG[big]
        end
        for i, c in CARRIES do
            if c[1] == want then choice = i end
        end
        on = true
        apply()
    elseif pressed("NUMPAD6") then
        fish = fish % #FISHES + 1
        say(string.format("Fish %d of %d for Num 9: %s", fish, #FISHES, FISHES[fish][2]))
    elseif pressed("NUMPAD4") then
        value = value % #VALUES + 1
        say("Num + / Num - now change: " .. VALUES[value])
    elseif pressed("ADD") then
        nudge(1)
    elseif pressed("SUBTRACT") then
        nudge(-1)
    elseif pressed("DIVIDE") then
        -- Storing test. Empty hands: set down the next kind of cooler. Holding a fish: walk
        -- to the cooler and store it with the fishing hangout's own keep-the-fish clips.
        local ped = player()
        if ped then
            local holding = select(2, pcall(vise.native.call, "ENTITY::_GET_IS_CARRYING_SOMETHING", "h->b", ped)) == true
            if CoolerProp.state() == "none" or not holding then
                box_kind = box_kind % #BOXES + 1
                CoolerProp.set_model(BOXES[box_kind])
                CoolerProp.place(ped, 0.7)
                log("reach box model " .. BOXES[box_kind])
                say(string.format("Cooler %d of %d set down: %s. Hold a fish and press Num / to store.",
                    box_kind, #BOXES, BOXES[box_kind]))
            elseif not CoolerStore.busy() then
                local box = CoolerProp.entity()
                local okf, fish = pcall(vise.native.call, "PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", ped)
                local began = box ~= nil and okf and type(fish) == "string" and CoolerStore.begin(ped, box, fish)
                log("store: begin " .. tostring(began))
                if not began then say("No cooler within reach to store in") end
            end
        end
    elseif pressed("DECIMAL") then
        poses = {}
        vise.events.emit(EV_POSE_RESET)
        say("Shift and turn: back to the game's own values")
    elseif pressed("NUMPAD0") then
        verdict(false)
    elseif pressed("NUMPAD1") then
        verdict(true)
    elseif pressed("NUMPAD8") then
        ask_game()
    elseif pressed("NUMPAD7") then
        remove_all()
    end
end)

vise.on_unload(function()
    CoolerStore.cancel()
    CoolerProp.remove()
    remove_all()
    pcall(vise.events.emit, EV_CLEAR, "all")
    pcall(vise.events.emit, EV_KINDS, "animal")
    pcall(vise.events.emit, EV_POSE_RESET)
end)

vise.events.emit(EV_QUERY)
log("loaded: End hold sweep 6 (the other keys are off)")
