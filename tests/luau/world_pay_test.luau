-- Paying for fish: cash up to the wallet's limit, the rest to BuckMe, and what neither takes
-- is not paid (those fish stay with the player).
local World = require("reel_leonida/game/world")

local wallet, bank_room, bank = 0, 0, 0
local wallet_works, bank_works = true, true
TEST.native["VISE::_ADD_CASH"] = function(_pathset, delta)
    if not wallet_works then return -1 end
    wallet = math.max(0, wallet + delta)
    return wallet
end
TEST.native["VISE::_BANK_CREDIT"] = function(amount)
    if not bank_works then return -1 end
    local took = math.min(amount, bank_room)
    bank_room -= took
    bank += took
    return took
end

wallet = 500
check(World.pay_capped(466) == 466 and wallet == 966 and bank == 0, "room in the wallet: all of it in cash")

wallet, bank_room, bank = 19800, 100000, 0
check(World.pay_capped(466) == 466 and wallet == 20000 and bank == 266, "the wallet fills to 20,000 and BuckMe takes the rest")

wallet, bank_room, bank = 20000, 100000, 0
check(World.pay_capped(300) == 300 and wallet == 20000 and bank == 300, "a full wallet: all of it to BuckMe")

wallet, bank_room, bank = 19900, 50, 0
check(World.pay_capped(466) == 150 and wallet == 20000 and bank == 50, "little room in BuckMe: only what both took is paid")

wallet, bank_room, bank, bank_works = 20000, 100000, 0, false
check(World.pay_capped(300) == 0 and wallet == 20000 and bank == 0, "BuckMe cannot be paid (not there yet): nothing paid, the wallet as it was")
bank_works = true

wallet, wallet_works = 100, false
check(World.pay_capped(300) == nil, "the wallet refuses: no payment")
wallet_works = true

-- a wallet already over the limit (another mod's doing) is not emptied by a sale
wallet, bank_room, bank = 25000, 100000, 0
check(World.pay_capped(300) == 300 and wallet == 25000 and bank == 300, "over the limit already: only this sale's money moves")

check(World.pay_capped(0) == nil and World.pay_capped(0 / 0) == nil and World.pay_capped(-5) == nil, "amounts that are no price are refused")

wallet = 20000
check(World.take_back(67) == true and wallet == 19933, "money over the sold fish's price is taken back from the wallet")
check(World.take_back(0) == false, "nothing to take back is not a call")
