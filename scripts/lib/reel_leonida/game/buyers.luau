-- reel_leonida/game/buyers: which person is a fish buyer, and their SELL FISH row.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Selling is a row of our own in the game's focus menu (hold LT on a person): SELL FISH on
-- X, beside that person's own rows (tried in game 2026-12-18, see game/ui.row_add). The
-- row exists only while the player faces a buyer, and for a short while after, so that
-- nobody else ever shows it.
--
-- The game calls come in through `deps`, so the offline test can stand in for the game:
--   focus(player) -> ped?            the person the player faces
--   model(ped) -> string?            upper-case model ID text
--   pos(ped) -> x?, y?, z?
--   row_add(ped, text) -> handle?    row_pressed(handle) -> boolean    row_remove(handle)

local SellPoints = require("reel_leonida/data/sell_points")
local Tuning = require("reel_leonida/data/tuning")

local Buyers = {}
Buyers.__index = Buyers

local ROW_TEXT = "SELL FISH"

function Buyers.new(points: { SellPoints.Point }, deps: any)
    return setmetatable({
        points = points, deps = deps,
        ped = nil :: string?,            -- the buyer who has the row
        point = nil :: SellPoints.Point?,
        row = nil :: any,
        away = 0.0,                      -- seconds since the player last faced them
    }, Buyers)
end

-- The sell point `ped` is the buyer of, or nil.
function Buyers.point_for(self: any, ped: string): SellPoints.Point?
    local model = self.deps.model(ped)
    if not model then return nil end
    model = string.upper(model)
    local x, y, z = self.deps.pos(ped)
    if not (x and y and z) then return nil end
    for _, p in self.points do
        for _, s in SellPoints.staff(p) do
            if string.upper(s.staff_model) == model
                and (x - s.x) ^ 2 + (y - s.y) ^ 2 + (z - s.z) ^ 2 <= SellPoints.STAFF_REACH ^ 2 then
                return p
            end
        end
    end
    return nil
end

local function drop(self: any)
    if self.row then self.deps.row_remove(self.row) end
    self.ped, self.point, self.row, self.away = nil, nil, nil, 0.0
end

-- Call every tick. Returns the sell point whose SELL FISH was pressed this tick, else nil.
function Buyers.tick(self: any, dt: number, player: string?, in_mission: boolean): SellPoints.Point?
    if not player or in_mission then
        drop(self)
        return nil
    end
    local target = self.deps.focus(player)
    if target and target ~= self.ped then
        local p = self:point_for(target)
        if p then
            drop(self)
            local row = self.deps.row_add(target, ROW_TEXT)
            if row then self.ped, self.point, self.row = target, p, row end
            if self.deps.said then self.deps.said(p.id, row ~= nil) end
        end
    end
    if not self.row then return nil end
    if target == self.ped then
        self.away = 0.0
    else
        self.away += dt
        if self.away >= Tuning.FOCUS_GRACE then
            drop(self)
            return nil
        end
    end
    if self.deps.row_pressed(self.row) then return self.point end
    return nil
end

function Buyers.cleanup(self: any)
    drop(self)
end

return Buyers
