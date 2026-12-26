-- reel_leonida/game/world: where the player is, what time it is, and the wallet.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Thin wrappers over calls tried in game on 2026-12-18 (research/0.1-probe/README.md).

local Guard = require("reel_leonida/game/guard")

local M = {}

local WALLET = 0x96F2DE61
local MAX_PAY = 100000

-- The player's idle motions (face scratch, crossed arms), on or off. Signature from VISE's
-- sweep of the ped natives; whether it stops those motions is untried (2026-12-20).
-- Whether the player is seated in a vehicle (at a boat's wheel, in a car).
function M.in_vehicle(ped: string): boolean
    return Guard.call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped, false, false, false) == true
end

function M.idle_motions(ped: string, on: boolean)
    Guard.call("PED::SET_PED_CAN_PLAY_AMBIENT_ANIMS", "h,b->", ped, on)
end

function M.player_pos(ped: string): (number?, number?, number?)
    local x, y, z = Guard.call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" then return nil, nil, nil end
    return x, y, z
end

-- The entity's model as upper-case text, the form the species table is keyed by.
function M.model(entity: string): string?
    local model = Guard.call("ENTITY::GET_ENTITY_MODEL", "h->u64", entity)
    if model == nil then return nil end
    return string.upper(tostring(model))
end

local function clock_part(name: string): number?
    local v = Guard.call(name, "->i32")
    return if type(v) == "number" then v else nil
end

-- The in-game date and hour. `day` only has to grow by one per game day.
function M.clock(): { day: number, hour: number, minute: number, month: number, dom: number }?
    local year = clock_part("CLOCK::GET_CLOCK_YEAR")
    local month = clock_part("CLOCK::GET_CLOCK_MONTH")
    local day = clock_part("CLOCK::GET_CLOCK_DAY_OF_MONTH")
    local hour = clock_part("CLOCK::GET_CLOCK_HOURS")
    if not (year and month and day and hour) then return nil end
    return { day = year * 372 + month * 31 + day, hour = hour, minute = clock_part("CLOCK::GET_CLOCK_MINUTES") or 0,
        month = month, dom = day }
end

local mission_unknown_logged = false

-- True during a mission. Also true when the game will not say, so the mod stays out of the way.
function M.in_mission(): boolean
    local ok, active = pcall(vise.story.is_mission_active)
    if ok and type(active) == "boolean" then return active end
    if not mission_unknown_logged then
        mission_unknown_logged = true
        vise.log("[reel] the mission flag cannot be read; acting as if a mission is on (" .. tostring(active) .. ")")
    end
    return true
end

function M.wallet_ready(): boolean
    local ok, found = pcall(vise.native.resolve, "VISE::_ADD_CASH")
    return ok and found ~= nil and not Guard.off("VISE::_ADD_CASH")
end

-- Adds whole dollars to the wallet. Returns what the game answered (0 or more), or nil when
-- the game refused (-1) or the call failed. The answer is NOT a dependable balance: in the
-- probe a read with amount 0 answered 0 while the money was plainly on the HUD.
function M.pay(amount: number): number?
    if type(amount) ~= "number" or amount ~= amount or amount < 1 or amount > MAX_PAY then return nil end
    local answer = Guard.call("VISE::_ADD_CASH", "u32,i64->i64", WALLET, math.floor(amount))
    if type(answer) ~= "number" or answer < 0 then return nil end
    return answer
end

-- The most cash the game lets the player carry. A payout above it goes to BuckMe in the
-- game's own jobs (seen in play, 2026-12-23), so a sale does the same.
local WALLET_LIMIT = 20000

-- Pays for fish: cash up to the wallet's limit, the rest to BuckMe through the game's own
-- transaction. Returns the amount that was paid, which is less than asked when neither had
-- room for all of it (0 when for none of it), or nil when the wallet refused outright.
-- It goes by what the wallet answers after the money is in, not by a reading taken before:
-- an answer that is too low leaves cash over the limit, it never loses a payment.
function M.pay_capped(amount: number): number?
    if type(amount) ~= "number" or amount ~= amount or amount < 1 or amount > MAX_PAY then return nil end
    amount = math.floor(amount)
    local now = Guard.call("VISE::_ADD_CASH", "u32,i64->i64", WALLET, amount)
    if type(now) ~= "number" or now < 0 then return nil end
    local over = math.min(now - WALLET_LIMIT, amount)
    if over <= 0 then return amount end
    local less = Guard.call("VISE::_ADD_CASH", "u32,i64->i64", WALLET, -over)
    if type(less) ~= "number" or less < 0 then
        vise.log(string.format("[reel] pay: $%d over the wallet's limit could not be taken back out; it stays as cash", over))
        return amount
    end
    local banked = 0
    local ok, found = pcall(vise.native.resolve, "VISE::_BANK_CREDIT")
    if ok and found ~= nil and not Guard.off("VISE::_BANK_CREDIT") then
        local took = Guard.call("VISE::_BANK_CREDIT", "i64->i64", over)
        if type(took) == "number" and took > 0 then banked = math.min(math.floor(took), over) end
    end
    vise.log(string.format("[reel] pay: $%d cash, $%d to BuckMe, $%d not paid (wallet at its limit)", amount - over, banked, over - banked))
    return amount - over + banked
end

-- Takes cash back out of the wallet (money paid over the price of the fish that were sold).
function M.take_back(amount: number): boolean
    if type(amount) ~= "number" or amount ~= amount or amount < 1 then return false end
    local now = Guard.call("VISE::_ADD_CASH", "u32,i64->i64", WALLET, -math.floor(amount))
    return type(now) == "number" and now >= 0
end

return M
