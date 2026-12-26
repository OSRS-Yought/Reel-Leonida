-- reel_leonida/inventory/cooler: a container of fish with a capacity.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Fish stay in the order they were kept. No game calls in this file.

local Fish = require("reel_leonida/inventory/fish")

type Fish = Fish.Fish

local Cooler = {}
Cooler.__index = Cooler

export type Cooler = typeof(setmetatable({} :: { capacity: number, fish: { Fish } }, Cooler))

-- A saved cooler may hold more than `capacity` (a later version could lower it). Those
-- fish are kept; the cooler just takes no more until there is room.
function Cooler.new(capacity: number, fish: { Fish }?): Cooler
    local held: { Fish } = {}
    for _, f in fish or {} do table.insert(held, f) end
    return setmetatable({ capacity = math.max(0, math.floor(capacity)), fish = held }, Cooler)
end

function Cooler.count(self: Cooler): number
    return #self.fish
end

function Cooler.free(self: Cooler): number
    return math.max(0, self.capacity - #self.fish)
end

function Cooler.add(self: Cooler, f: Fish): (boolean, string?)
    if #self.fish >= self.capacity then return false, "full" end
    table.insert(self.fish, f)
    return true, nil
end

-- Takes the fish at `index` out and returns it; nil for an index with no fish.
function Cooler.remove(self: Cooler, index: number): Fish?
    if type(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > #self.fish then return nil end
    return table.remove(self.fish, index)
end

-- The fish in catch order. A copy: changing it does not change the cooler.
function Cooler.list(self: Cooler): { Fish }
    return table.clone(self.fish)
end

return Cooler
