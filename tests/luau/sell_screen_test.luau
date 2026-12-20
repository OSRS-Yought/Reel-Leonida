-- The rows of the list a buyer shows.
local SellScreen = require("reel_leonida/ui/sell_screen")

local function fish(oz) return { species = "crf_bass_largemouth_m_00", oz = oz } end
local quote = { total = 461, lines = { { index = 1, fish = fish(16 * 16 + 9), price = 233 }, { index = 3, fish = fish(40), price = 228 } } }
local rows = SellScreen.rows(quote, { salt = "HIGH", fresh = "HIGHEST" })
check(#rows == 5, "demand, sell all, two fish, leave")
check(rows[1].text == "SALTWATER HIGH · FRESHWATER HIGHEST" and rows[1].enabled == false, "the first row says what they want and cannot be picked")
check(rows[2].text == "SELL ALL · $461" and rows[2].kind == "all" and rows[2].enabled == true, "sell all with the total: " .. rows[2].text)
check(rows[3].text == "Largemouth bass · 16 LB · $233" and rows[3].index == 1, "a fish row, pounds rounded down: " .. rows[3].text)
check(rows[4].index == 3 and rows[4].kind == "fish", "a fish row carries its cooler slot")
check(rows[5].text == "LEAVE" and rows[5].kind == "leave", "leave is last")

local many = { total = 0, lines = {} }
for i = 1, 12 do table.insert(many.lines, { index = i, fish = fish(32), price = 10 }) end
check(#SellScreen.rows(many, { salt = "LOW", fresh = "LOW" }) == 12, "twelve fish still give twelve rows, the list's limit")

local none = SellScreen.rows({ total = 0, lines = {} }, { salt = "LOW", fresh = "LOW" })
check(#none == 3 and none[2].enabled == false, "nothing to sell: sell all is greyed")
