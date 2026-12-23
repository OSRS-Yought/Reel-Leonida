-- reel_leonida/game/new_story: notices a New Game started from the pause menu.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- A New Game loads no save, so VISE's story-save generation does not move and the cooler
-- and records of the playthrough that was open would be written into the new story. VISE
-- drops them when a script asks (vise.gameui.save_reset, VISE 0.9.7), and that drops every
-- mod's data, so the ask must be sure. The sign used here: the story's opening nodes are
-- active, in a generation where a look had already found the story past its opening. A
-- loaded save from the opening changes the generation and is not a New Game.
--
-- ARMED is false until that sign has been seen once in game: the mod then only logs.

local M = {}

M.ARMED = false

local OPENING = { [0x5C26B547] = true, [0x92396B93] = true }  -- the two Prologue story nodes
local LOOK_EVERY = 5.0

local wait, asked = LOOK_EVERY, false
local for_generation: number? = nil
local past_opening = false

-- One look at the story. True once, when the opening has become active after the story
-- was seen past it in the same generation.
function M.judge(opening_active: boolean, generation: number): boolean
    if generation ~= for_generation then
        for_generation, past_opening = generation, false
    end
    if not opening_active then
        past_opening = true
        return false
    end
    if not past_opening then return false end
    past_opening = false
    return true
end

-- Call every tick with the story-save generation. True once when a New Game is seen.
function M.tick(dt: number, generation: number?): boolean
    if generation == nil or type(vise.story) ~= "table" then return false end
    if not asked then
        wait -= dt
        if wait > 0 then return false end
        wait = LOOK_EVERY
        -- the list of active nodes is refreshed for the next tick
        asked = pcall(vise.story.flow_refresh)
        return false
    end
    asked = false
    local ok, count = pcall(vise.story.flow_active_count)
    if not ok or type(count) ~= "number" or count <= 0 then return false end   -- no story to look at (a load)
    local opening = false
    for i = 0, count - 1 do
        local okn, node = pcall(vise.story.flow_active_node, i)
        if okn and type(node) == "number" and OPENING[node] then
            opening = true
            break
        end
    end
    return M.judge(opening, generation)
end

return M
