-- Where the save text is kept, and noticing that the player loaded a different save.
local Store = require("reel_leonida/persist/store")
local Save = require("reel_leonida/persist/save")
local Fish = require("reel_leonida/inventory/fish")
local Tuning = require("reel_leonida/data/tuning")

local function with_fish(n)
    local s = Save.empty()
    for i = 1, n do
        table.insert(s.cooler.fish, (Fish.new({ species = "crf_permit_generic_m_00", oz = 100 + i, source = "game",
            x = 0, y = 0, z = 0, day = 1, hour = 1, unix = 1 })))
    end
    return s
end
local function reset(blob)
    TEST.blob, TEST.blob_set, TEST.storage, TEST.logs = blob, nil, {}, {}
end

-- story saves, nothing stored yet
reset({ gen = 3, payload = nil })
local store = Store.new()
local state = store:poll()
check(state ~= nil and store:mode() == "story" and #state.cooler.fish == 0 and state.cooler.capacity == Tuning.COOLER_CAPACITY,
    "no payload in a story save gives an empty state")
check(store:poll() == nil, "poll returns a state once per generation")
check(store:write(with_fish(2)) == true and TEST.blob.payload == Save.encode(with_fish(2)), "write puts the text in the story save")

-- the player loads another save
TEST.blob = { gen = 4, payload = Save.encode(with_fish(5)) }
state = store:poll()
check(state ~= nil and #state.cooler.fish == 5 and store:mode() == "story", "a new generation gives that save's state")
check(store:poll() == nil, "and only once")
check(store:write(with_fish(6)) == true and TEST.blob.payload == Save.encode(with_fish(6)), "write uses the generation last seen")

-- a load came between poll and write: the loaded data wins
TEST.blob.gen = 5
local ok, why = store:write(with_fish(1))
check(ok == false and why == "not_found" and TEST.log_count("[reel] save not written: not_found") == 1, "a refused write is returned and logged")
store:write(with_fish(1))
check(TEST.log_count("[reel] save not written: not_found") == 1, "once per reason")

-- not_read: saving is off until the next load
reset({ gen = 7, payload = nil, err = "not_read" })
store = Store.new()
state = store:poll()
check(state ~= nil and #state.cooler.fish == 0 and store:mode() == "off" and store:reason() == "not_read", "not_read switches saving off")
ok, why = store:write(with_fish(3))
check(ok == false and TEST.blob.payload == nil, "nothing is written while off")
check(TEST.log_count("[reel] saving is off until the next load: not_read") == 1, "and it says so once")
TEST.blob = { gen = 8, payload = Save.encode(with_fish(2)) }
state = store:poll()
check(state ~= nil and #state.cooler.fish == 2 and store:mode() == "story" and store:reason() == nil, "the next load switches it back on")

-- a payload that does not decode is kept untouched and copied aside
local newer = "RL|2\nC|12\nQ|future\n"
reset({ gen = 2, payload = newer })
store = Store.new()
state = store:poll()
check(state ~= nil and #state.cooler.fish == 0 and store:mode() == "off" and store:reason() == "newer_version", "a newer save switches saving off")
check(store:write(with_fish(1)) == false and TEST.blob.payload == newer, "the blob is not written over")
check(TEST.storage.quarantine == newer, "the raw text is copied to storage under quarantine")
check(TEST.log_count("[reel] saving is off until the next load: newer_version") == 1, "with a log line saying why")
reset({ gen = 2, payload = "garbage" })
store = Store.new(); store:poll()
check(store:mode() == "off" and store:reason() == "bad_header" and TEST.storage.quarantine == "garbage", "a damaged save is treated the same way")

-- no blob API: vise.storage, one cooler for every playthrough
reset({ gen = false, err = "game ui bridge unavailable" })
TEST.storage.save = Save.encode(with_fish(4))
store = Store.new()
state = store:poll()
check(state ~= nil and #state.cooler.fish == 4 and store:mode() == "storage", "falls back to storage")
check(store:poll() == nil, "storage is read once")
check(store:write(with_fish(1)) == true and TEST.storage.save == Save.encode(with_fish(1)), "and written under the same key")
reset({ gen = false })
store = Store.new()
check(#store:poll().cooler.fish == 0 and store:mode() == "storage", "empty storage gives an empty state")
reset({ gen = false })
TEST.storage.save = "RL|9\n"
store = Store.new(); store:poll()
check(store:mode() == "off" and store:reason() == "newer_version" and store:write(with_fish(1)) == false and TEST.storage.save == "RL|9\n"
    and TEST.storage.quarantine == "RL|9\n", "a bad storage save is kept too")
