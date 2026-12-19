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
-- Num 8: asks the game which carry it would use for the last fish right now (shown on the
--        subtitle line: it should name the current choice).
-- Num 0: plugin answer off / on (off = the game's own choice, the shoulder carry).
-- Num 7: remove what this test made.
-- The choice is shown on the subtitle line. Log lines start with [reel-pick].

local NpcDirector = require("npc_director")

-- The fish Num 6 steps through, small to big. Every one gets the current carry choice.
local FISHES: { { string } } = {
    { "0xC70D3751ADB2F360", "Atlantic Spanish mackerel" }, -- vise-validate: model-hash
    { "0x4B600D7CC43F914B", "Littlehead porgy (small)" }, -- vise-validate: model-hash
    { "0x150551C453EA7AF1", "Northern red snapper" }, -- vise-validate: model-hash
    { "0x14DD6EE78894DBED", "Cobia (big)" }, -- vise-validate: model-hash
    { "0x00A7CA802D95CF65", "Atlantic tarpon (very big)" }, -- vise-validate: model-hash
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
-- The carrying flags a script-made iguana, seagull and pelican all have (proven 2026-12-19:
-- with these a dead mackerel is a carriable animal to the game).
local FLAGS = { 1, 2, 3, 4, 8, 9, 10, 25, 32 }

local EV_SET = "reel_leonida.fish_carry.set"
local EV_CLEAR = "reel_leonida.fish_carry.clear"
local EV_QUERY = "reel_leonida.fish_carry.query"
local EV_STATUS = "reel_leonida.fish_carry.status"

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
local fish = 1
local on = true
local plugin_state: string? = nil
local plugin_seen = false
local waited = 0.0
local told_missing = false

local function carry_name(config: number): string
    for i, c in CARRIES do
        if c[1] == config then return string.format("%d %s", i, c[2]) end
    end
    return "not an animal carry"
end

local function apply()
    local c = CARRIES[choice]
    if on then
        for _, f in FISHES do
            vise.events.emit(EV_SET, string.format("%s 0x%08X", f[1], c[1]))
        end
        local ped = player()
        -- Ask the game to load that carry's animations ahead of the pick-up.
        if ped then native("TASK::_REQUEST_CARRIABLE_CONFIG", "u32,h->", c[1], ped) end
        say(string.format("Carry %d of %d: %s", choice, #CARRIES, c[2]))
    else
        for _, f in FISHES do
            vise.events.emit(EV_CLEAR, f[1])
        end
        say("Plugin answer OFF: the game's own carry")
    end
end

vise.events.on(EV_STATUS, function(payload: any)
    if type(payload) ~= "table" then return end
    plugin_seen = true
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
type Job = { e: string, t: number, killed: boolean, said: boolean }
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
            table.insert(jobs, { e = h, t = 0.0, killed = false, said = false })
            log("fish made")
        end)
end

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
end

local function remove_all()
    for _, h in made do
        if valid(h) then native("ENTITY::DELETE_ENTITY", "buf->", buffer.fromstring(h)) end
    end
    if #made > 0 then log("removed") end
    made, jobs, last_fish = {}, {}, nil
end

local function pressed(key: string): boolean
    return select(2, pcall(vise.input.just_pressed, key)) == true
end

vise.on_tick(function(dt: number)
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
        if not j.said and j.t >= 2.0
            and select(2, pcall(vise.native.call, "TASK::GET_IS_CARRIABLE_ENTITY", "h->b", j.e)) == true then
            j.said = true
            local v = best_carry(j.e)
            log(string.format("fish carriable after %.1f s; game's pick %s", j.t,
                if v then string.format("%s (0x%08X)", carry_name(v), v) else "?"))
        end
    end
    if pressed("NUMPAD9") then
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
        big = big % #BIG + 1
        for i, c in CARRIES do
            if c[1] == BIG[big] then choice = i end
        end
        on = true
        apply()
    elseif pressed("NUMPAD6") then
        fish = fish % #FISHES + 1
        say("Fish for Num 9: " .. FISHES[fish][2])
    elseif pressed("NUMPAD0") then
        on = not on
        apply()
    elseif pressed("NUMPAD8") then
        ask_game()
    elseif pressed("NUMPAD7") then
        remove_all()
    end
end)

vise.on_unload(function()
    remove_all()
    pcall(vise.events.emit, EV_CLEAR, "all")
end)

vise.events.emit(EV_QUERY)
log("loaded: Num 9 fish, Num 6 next kind of fish, Num 5 next big-animal carry, Num 3 / Num 2 next / previous carry, Num 8 ask the game, Num 0 off / on, Num 7 remove")
