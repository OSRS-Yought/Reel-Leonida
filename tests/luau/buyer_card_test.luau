-- The words on a buyer's map card.
local Card = require("reel_leonida/ui/buyer_card")

check(Card.money(0) == "$0" and Card.money(310) == "$310" and Card.money(1440) == "$1,440" and Card.money(1234567) == "$1,234,567", "money")
check(Card.sentence("Fish to sell") == "F~case_lower~ISH TO SELL~case_end~", "sentence case: " .. Card.sentence("Fish to sell"))
check(Card.sentence("The Rusty Anchor will buy <b>fish</b> at their bar.")
    == "T~case_lower~HE ~case_end~R~case_lower~USTY ~case_end~A~case_lower~NCHOR WILL BUY <b>FISH</b> AT THEIR BAR.~case_end~",
    "capitals stay, tags pass: " .. Card.sentence("The Rusty Anchor will buy <b>fish</b> at their bar."))
check(Card.sentence("Anakala Sam's") == "A~case_lower~NAKALA ~case_end~S~case_lower~AM'S~case_end~", "an apostrophe is not a word start")

-- the three stops that lined up in game
local ANCHOR = { name = "The Rusty Anchor", sentence = "The Rusty Anchor will buy <b>fish</b> at their bar.",
    salt = { level = "HIGHEST", amount = 310 }, fresh = { level = "LOW", amount = 0 } }
local t, d = Card.build(ANCHOR)
check(string.find(d, 'tabstops="[742,890,898,960]"', 1, true) ~= nil, "the calibrated stops come out: " .. d)
check(string.find(d, 'SALTWATER&#9;<font color="#6ECB63">$310</font> HIGHEST<br>', 1, true) ~= nil, "the smallest stop takes one tab")
check(string.find(d, "FRESHWATER&#9;&#9;&#9;LOW<br>", 1, true) ~= nil, "LOW sits at the third stop")
check(string.find(d, "CATCH TOTAL&#9;&#9;$310</textformat>", 1, true) ~= nil, "the total at the second")
check(string.find(d, "<u>&#9;&#9;&#9;&#9;</u>", 1, true) ~= nil, "a divider runs to the last stop")
check(string.find(t, "THE RUSTY ANCHOR<br>", 1, true) ~= nil and string.find(t, "~BLIP_STYLE_TOOLTIP_CASH_DOLLAR~ F~case_lower~ISH TO SELL", 1, true) ~= nil,
    "the title has the name and the fish-to-sell line")
check(#t <= Card.MAX_BYTES and #d <= Card.MAX_BYTES, string.format("both fit a label: %d, %d", #t, #d))

-- nothing to sell: grey dollar, no amounts, no total
ANCHOR.salt.amount = 0
t, d = Card.build(ANCHOR)
check(string.find(t, "CASH_DOLLAR_UNAVAILABLE~ N~case_lower~O FISH TO SELL", 1, true) ~= nil, "grey dollar and No fish to sell")
check(string.find(d, "CATCH TOTAL", 1, true) == nil and string.find(d, "$", 1, true) == nil, "no amounts and no total row")
check(string.find(d, "SALTWATER&#9;HIGHEST<br>", 1, true) ~= nil, "the level word alone, at its own stop")
ANCHOR.spoiled = true
t, d = Card.build(ANCHOR)
check(string.find(t, "CASH_DOLLAR_UNAVAILABLE~ W~case_lower~ON'T BUY SPOILED FISH", 1, true) ~= nil, "fish the buyer turns down as spoiled get their own line: " .. t)
ANCHOR.spoiled = nil

-- the biggest card still fits
local BIG = { name = "Future Leonida Art Museum Bar", sentence = "The Future Leonida Art Museum Bar will buy <b>fish</b> at their bar.",
    salt = { level = "HIGHEST", amount = 99999 }, fresh = { level = "HIGHEST", amount = 99999 } }
t, d = Card.build(BIG)
check(#t <= Card.MAX_BYTES and #d <= Card.MAX_BYTES, string.format("a long name and big amounts fit: %d, %d", #t, #d))
check(string.find(d, "CATCH TOTAL&#9;$199,998", 1, true) ~= nil or string.find(d, "$199,998</textformat>", 1, true) ~= nil, "with the total")
