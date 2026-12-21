-- The versioned save text.
local Save = require("reel_leonida/persist/save")
local Fish = require("reel_leonida/inventory/fish")
local Species = require("reel_leonida/data/species")
local Tuning = require("reel_leonida/data/tuning")

local function fish(species, oz, extra)
    local fields = { species = species, oz = oz, source = "game", size_class = "0xDEADBEEF", lure = "0xBCB496219FFA23DF",
        x = -1204.53, y = 388.14, z = 2.31, day = 750000, hour = 7, unix = 1797000000 }
    for k, v in extra or {} do fields[k] = v end
    return (Fish.new(fields))
end

local state = Save.empty()
table.insert(state.cooler.fish, fish("crf_permit_generic_m_00", 257))
table.insert(state.cooler.fish, fish("crf_cobia_generic_m_00", 9, { source = "estimated", size_class = false, lure = false }))
state.market = { last_day = 750000, sold = { ["rusty_anchor/salt"] = 5 } }
local text = Save.encode(state)
check(string.sub(text, 1, 5) == "RL|1\n", "the first line is the header and version")
local back, err = Save.decode(text)
check(back ~= nil and err == nil, "decodes what it encoded")
check(back.version == 1 and back.cooler.capacity == Tuning.COOLER_CAPACITY and #back.cooler.fish == 2, "version, capacity, count")
local a, b = back.cooler.fish[1], back.cooler.fish[2]
check(a.species == "crf_permit_generic_m_00" and a.oz == 257 and a.source == "game" and a.size_class == "0xDEADBEEF"
    and a.lure == "0xBCB496219FFA23DF" and a.day == 750000 and a.hour == 7 and a.unix == 1797000000, "a fish comes back whole")
check(math.abs(a.x - -1204.5) < 0.051 and math.abs(a.y - 388.1) < 0.051 and math.abs(a.z - 2.3) < 0.051, "positions to 0.1")
check(b.source == "estimated" and b.size_class == nil and b.lure == nil and b.oz == 9, "empty fields come back as nil")
check(back.market.last_day == 750000 and back.market.sold["rusty_anchor/salt"] == 5 and back.market.sold["rusty_anchor/fresh"] == nil,
    "the market comes back")
check(Save.encode(back) == text, "encode is stable")

-- where the cooler was left
check(back.cooler.at == nil and not string.find(text, "\nK|", 1, true), "no cooler yet: no K line")
state.cooler.at = { x = -1204.53, y = 388.14, z = 1.31, heading = 92.5 }
local kept = Save.decode(Save.encode(state))
check(kept ~= nil and math.abs(kept.cooler.at.x - -1204.53) < 0.006 and math.abs(kept.cooler.at.z - 1.31) < 0.006
    and math.abs(kept.cooler.at.heading - 92.5) < 0.06, "the cooler's place comes back")
state.cooler.at = "carried"
check(Save.decode(Save.encode(state)).cooler.at == "carried", "a carried cooler comes back as carried")
check(select(2, Save.decode("RL|1\nC|12\nK|a|b|c|0\n")) == "bad_line 3", "a bad cooler place is refused")
state.cooler.at = nil

-- the run of the game that wrote the save
check(back.session == nil and not string.find(text, "\nG|", 1, true), "no run known: no G line")
state.session = "133791234567890000"
check(Save.decode(Save.encode(state)).session == "133791234567890000", "the run comes back as the same text")
state.session = "12|3"
check(not string.find(Save.encode(state), "\nG|", 1, true), "a run that is not a number is not written")
check(select(2, Save.decode("RL|1\nC|12\nG|abc\n")) == "bad_line 3", "a bad run is refused")
state.session = nil

check(select(2, Save.decode("RL|2\nC|12\n")) == "newer_version", "a newer version is refused")
check(select(2, Save.decode("hello")) == "bad_header", "not a save")
check(select(2, Save.decode("")) == "bad_header" and select(2, Save.decode(nil)) == "bad_header", "nothing is not a save")
check(select(2, Save.decode("RL|0\n")) == "bad_header" and select(2, Save.decode("RL|x\n")) == "bad_header", "a bad version number")
check(select(2, Save.decode("RL|1\nC|12\nF|crf_permit_generic_m_00|heavy|g|||1|2|3|4|5|6\n")) == "bad_line 3", "a weight that is not a number")
check(select(2, Save.decode("RL|1\nC|lots\n")) == "bad_line 2", "a capacity that is not a number")
check(select(2, Save.decode("RL|1\nC|12\nF|crf_permit_generic_m_00|5|q|||1|2|3|4|5|6\n")) == "bad_line 3", "an unknown source letter")
check(select(2, Save.decode("RL|1\nC|12\nm|salt|oops\n")) == "bad_line 3", "a multiplier that is not a number")
check(select(2, Save.decode("RL|1\nC|12\ns|anchor/salt|oops\n")) == "bad_line 3", "a sales count that is not a number")
check(select(2, Save.decode("RL|1\nC|12\ns|anchor|3000\n")) == "bad_line 3", "a sales line with no water")
local old = Save.decode("RL|1\nC|12\nM|9\nm|salt|850\n")
check(old ~= nil and old.market.last_day == 9 and next(old.market.sold) == nil, "an older save's whole-map multiplier is read and dropped")

local kept = Save.decode("RL|1\nC|12\nX|something|from|later\nM|5\n\r\nZ|more\n")
check(kept ~= nil and #kept.cooler.fish == 0 and kept.market.last_day == 5, "unknown lines do not break the load")
local again = Save.encode(kept)
check(string.find(again, "\nX|something|from|later\n", 1, true) ~= nil and string.find(again, "\nZ|more\n", 1, true) ~= nil,
    "unknown lines are written back unchanged")
check(Save.decode("RL|1\r\nC|7\r\n").cooler.capacity == 7, "Windows line ends are fine")

-- the biggest save still fits a story-save blob
local longest = ""
for _, s in Species.list do if #s.model > #longest then longest = s.model end end
local big = Save.empty()
for i = 1, 12 do
    table.insert(big.cooler.fish, fish(longest, 16000 + i, { x = -32767.9, y = -32767.9, z = -2699.9, day = 999999, hour = 23, unix = 4102444800 }))
end
big.market = { last_day = 999999, sold = {} }
for _, id in { "rusty_anchor", "nates_bar", "mojito_maes", "la_medusa", "flam_bar", "one_more_long_buyer_id" } do
    big.market.sold[id .. "/salt"], big.market.sold[id .. "/fresh"] = 24, 23.999
end
check(#Save.encode(big) < 4096, "a full cooler of the longest names fits in 4,096 bytes (" .. #Save.encode(big) .. ")")
check(#Save.decode(Save.encode(big)).cooler.fish == 12, "and comes back")

local empty = Save.decode(Save.encode(Save.empty()))
check(empty.cooler.capacity == Tuning.COOLER_CAPACITY and #empty.cooler.fish == 0 and next(empty.market.sold) == nil, "an empty save")

-- separators inside a field cannot break the format
local odd = Save.empty()
table.insert(odd.cooler.fish, fish("bad|name\nwith breaks", 20))
local odd_back = Save.decode(Save.encode(odd))
check(odd_back ~= nil and #odd_back.cooler.fish == 1 and odd_back.cooler.fish[1].oz == 20, "a field with separators in it still loads")

-- the player's record per species
local rec = Save.empty()
rec.tally = { [longest] = { caught = 7, sold = 3 }, crf_a = { caught = 1, sold = 0 } }
local rec_text = Save.encode(rec)
check(string.find(rec_text, "\nT|crf_a|1|0\nT|" .. longest .. "|7|3\n", 1, true) ~= nil, "tally lines are written in name order")
local rec_back = Save.decode(rec_text)
check(rec_back.tally[longest].caught == 7 and rec_back.tally[longest].sold == 3 and rec_back.tally.crf_a.caught == 1, "and come back")
check(next(Save.decode("RL|1\nC|12\n").tally) == nil, "a save from before the tally loads with an empty one")
check(select(2, Save.decode("RL|1\nC|12\nT|crf_a|x|1\n")) == "bad_line 3", "a tally count that is not a number")
for _, s in Species.list do big.tally[s.model] = { caught = 99999, sold = 99999 } end
check(#Save.encode(big) < 4096, "a full cooler plus every species' record fits in 4,096 bytes (" .. #Save.encode(big) .. ")")

-- the cooler in a vehicle: the vehicle record rides on the K line
do
    local s = Save.empty()
    s.cooler.at = { x = 1, y = 2, z = 3, heading = 0, veh = "AB12,0x1,0.000,1.000,0.500,0.000,0,-1,0" }
    local text = Save.encode(s)
    local back = Save.decode(text)
    check(back ~= nil and back.cooler.at.veh == "AB12,0x1,0.000,1.000,0.500,0.000,0,-1,0", "vehicle record survives a save")
    s.cooler.at.veh = nil
    back = Save.decode(Save.encode(s))
    check(back ~= nil and back.cooler.at.veh == nil, "no vehicle record when not in a vehicle")
end

-- fish lying in a vehicle's storage
do
    local st = Save.empty()
    st.stowed = { { where = "0A0B,0xF872,0C0D", fish = fish("crf_permit_generic_m_00", 84) } }
    table.insert(st.cooler.fish, fish("crf_cobia_generic_m_00", 300))
    local txt = Save.encode(st)
    check(string.find(txt, "\nV|0A0B,0xF872,0C0D|crf_permit_generic_m_00|84|g|", 1, true) ~= nil, "a stowed fish is a V line")
    local got = Save.decode(txt)
    check(got ~= nil and #got.cooler.fish == 1 and got.stowed ~= nil and #got.stowed == 1, "stowed fish are not cooler fish")
    check(got.stowed[1].where == "0A0B,0xF872,0C0D" and got.stowed[1].fish.oz == 84, "a stowed fish comes back with its vehicle")
    check(Save.encode(got) == txt, "encode is stable with stowed fish")
    check(Save.decode(Save.encode(Save.empty())).stowed == nil, "no stowed fish: nothing")
    check(select(2, Save.decode("RL|1\nC|12\nV|x|crf_permit_generic_m_00|oops\n")) == "bad_line 3", "a bad stowed fish is refused")
end
