-- reel_leonida/data/vehicles: which vehicles can take the cooler, by model.
-- Part of Reel Leonida (MIT). Written by Claude (Anthropic) with Yought (OSRS-Yought).
--
-- Yought, 2026-12-20: "we don't want motorcycles to load coolers". Sorted from the
-- vehicle type and class in DurtyFree's gta-vi-data-dumps (vehicles.json): everything
-- that is not a car, and the cars with nowhere to put a cooler (trailers, tractors,
-- buses, plant, armour), is in NONE. A model that is in no list (a new or added
-- vehicle) is treated as an ordinary car.
--
-- Keys are the model hash (joaat of the model name).

local M = {}

M.NONE = {
    [0x8316534F] = true, -- 216cstreamer (plane)
    [0x4C80EB0E] = true, -- airbus (car)
    [0x32E37F93] = true, -- airgator (boat)
    [0x6BDDD83C] = true, -- airmule (train_engine)
    [0x5D0AAC8F] = true, -- airtug (car)
    [0x2D6D913B] = true, -- alvinov1 (bike)
    [0x2189D250] = true, -- apc (car)
    [0xAFCA1A4F] = true, -- aphid (bike)
    [0x81E38F7F] = true, -- avarus (bike)
    [0xB66EAD61] = true, -- azure (boat)
    [0xE82AE656] = true, -- baletrailer (car)
    [0x17B17BF8] = true, -- bison1800 (car)
    [0x3C7261B2] = true, -- blade500 (boat)
    [0x194C4397] = true, -- blast (car)
    [0xE5BA6858] = true, -- blazer4 (quadbike)
    [0x43779C54] = true, -- bmx (bicycle)
    [0x270B486F] = true, -- bombora (boat)
    [0x7074F39D] = true, -- bulldozer (car)
    [0xF57463BB] = true, -- bus2 (car)
    [0xD7855A4D] = true, -- bus2_dmg (car)
    [0xAC0EBE9C] = true, -- bus2_frag (car)
    [0x2F03547B] = true, -- buzzard (heli)
    [0x44623884] = true, -- caddy (car)
    [0xDFF0594C] = true, -- caddy2 (car)
    [0x6C2BB75F] = true, -- calder (boat)
    [0x00ABB0C0] = true, -- carbonrs (bike)
    [0xFCFCB68B] = true, -- cargobob (heli)
    [0x69F61675] = true, -- clarion (boat)
    [0x17420102] = true, -- cliffhanger (bike)
    [0x84718D34] = true, -- coach (car)
    [0xF0E46AEE] = true, -- coastguard (boat)
    [0xAAE49679] = true, -- crake (heli)
    [0x5E2E6CB6] = true, -- crane (car)
    [0x68874308] = true, -- cretacean (boat)
    [0x1ABA13B5] = true, -- cruiser (bicycle)
    [0x20898AFF] = true, -- crusher (bicycle)
    [0x50F2D941] = true, -- dibnah (boat)
    [0x0BEE388D] = true, -- digger (car)
    [0x3D961290] = true, -- dinghy (boat)
    [0xCA495705] = true, -- dodo (plane)
    [0x9C669788] = true, -- double (bike)
    [0x810369E2] = true, -- dump (car)
    [0x39D6779E] = true, -- duster (plane)
    [0x05071B2D] = true, -- duster2 (plane)
    [0xC9C60901] = true, -- dzy200 (heli)
    [0x635D0E90] = true, -- dzy80 (heli)
    [0x015E402D] = true, -- eboost (bike)
    [0x6882FA73] = true, -- enduro (bike)
    [0x7324E3D9] = true, -- erode (bicycle)
    [0x794CB30C] = true, -- esskey (bike)
    [0x25676EAF] = true, -- fcr (bike)
    [0x65BCA221] = true, -- firetruk2 (car)
    [0x0273C534] = true, -- flatdeck (boat)
    [0x58E49664] = true, -- forklift (car)
    [0x255FC509] = true, -- fortune (boat)
    [0x3D6AAA9B] = true, -- freight (train_engine)
    [0x0AFD22A6] = true, -- freightcar (train)
    [0x264D9262] = true, -- freightgrain (train)
    [0xD1ABB666] = true, -- freighttrailer (car)
    [0x375E35B9] = true, -- furrowtc2350 (car)
    [0x77F52591] = true, -- golfcarthotrod (car)
    [0x3CC7F596] = true, -- graintrailer (car)
    [0x4912DA6A] = true, -- hemming (boat)
    [0xB91F76B2] = true, -- inflatableflamingo (boat)
    [0xC2CFE624] = true, -- inflatabletowring (boat)
    [0x3F119114] = true, -- jet (plane)
    [0x8E6971D3] = true, -- jet2 (plane)
    [0xE593F7E3] = true, -- kayak (canoe)
    [0xB39B0AE6] = true, -- lazer (plane)
    [0x26321E67] = true, -- lectro (bike)
    [0x4EC25B53] = true, -- lombike (bicycle)
    [0x8332A49A] = true, -- lurepredator (boat)
    [0x8C0B8052] = true, -- mallard (plane)
    [0x97E55D11] = true, -- mammatus (plane)
    [0xA5325278] = true, -- manchez (bike)
    [0xC1CE1183] = true, -- marquis (boat)
    [0x9D0450CA] = true, -- maverick (heli)
    [0x7C034B63] = true, -- metromule (train_engine)
    [0x42CB66D8] = true, -- metrotrain2 (train_engine)
    [0xA9CD7AA5] = true, -- mobilityscooter (quadbike)
    [0x07F1287F] = true, -- muckspreader (car)
    [0x8C308D16] = true, -- nepa (boat)
    [0x4B70D427] = true, -- nightblade2 (bike)
    [0xA91F52D1] = true, -- nimbe (bike)
    [0xB2CF7250] = true, -- nimbus (plane)
    [0x1517D4D9] = true, -- polmav (heli)
    [0x220B7718] = true, -- pontoon (boat)
    [0x0535315E] = true, -- pulsebike (bike)
    [0x8BA251F2] = true, -- quadtrailer (car)
    [0x8A7C7AC3] = true, -- ragno (bike)
    [0xBE819C63] = true, -- rentalbus (car)
    [0x2EA68690] = true, -- rhino (car)
    [0xF219AF13] = true, -- rhode (boat)
    [0x45990315] = true, -- ridgway (car)
    [0xB822A1AA] = true, -- riot (car)
    [0xCD935EF9] = true, -- ripley (car)
    [0x9A5B1DCC] = true, -- rubble (car)
    [0x2EF89E46] = true, -- sanchez (bike)
    [0xF4E1AA15] = true, -- scorcher (bicycle)
    [0x9A0DC77F] = true, -- seacab (boat)
    [0x65EC9656] = true, -- seaenchantress (boat)
    [0xC2974024] = true, -- seashark (boat)
    [0xD4AE63D9] = true, -- seasparrow (heli)
    [0xE36B87A2] = true, -- sedna (boat)
    [0x4E4EFE36] = true, -- sfb1000 (bike)
    [0xB79C1BF5] = true, -- shamal (plane)
    [0x5F677EC0] = true, -- shasa (boat)
    [0x928C8BBC] = true, -- skivvy (boat)
    [0x0AAA8B43] = true, -- sovereign107 (bike)
    [0x7C0D5FBD] = true, -- speeder700gt (boat)
    [0x3A23B2A1] = true, -- sprayer (car)
    [0x8682A85C] = true, -- spreader (car)
    [0x17DF5EC2] = true, -- squalo (boat)
    [0x2A54C47D] = true, -- supervolito (heli)
    [0xEBC24DF2] = true, -- swift (heli)
    [0x22EDDC30] = true, -- tankercar (train)
    [0xBDFEA41A] = true, -- tao (boat)
    [0x5DBBF4BA] = true, -- telehandler (car)
    [0x02E19879] = true, -- tiptruck (car)
    [0xAA8E730D] = true, -- torlan (boat)
    [0x843B73DE] = true, -- tractor2 (car)
    [0x812A4F6F] = true, -- traileradvert (car)
    [0x889AA45E] = true, -- trailerbaggage1 (car)
    [0x64C2DCAF] = true, -- trailerbaggage2 (car)
    [0x1644D1B5] = true, -- trailerboats1 (car)
    [0xB44E0DD1] = true, -- trailerboats2 (car)
    [0xE1FFE934] = true, -- trailerboats3 (car)
    [0xD0CAC6CA] = true, -- trailerboats4 (car)
    [0x7E84A23F] = true, -- trailerboats5 (car)
    [0x3D8BFBDC] = true, -- trailerbox (car)
    [0xC69DD688] = true, -- trailercar (car)
    [0x809683A6] = true, -- trailerfood (car)
    [0xCAEACCEF] = true, -- trailerfuel (car)
    [0xA85F3A53] = true, -- trailergenerator (car)
    [0xF4AD296A] = true, -- trailergooseneck (car)
    [0x65770E12] = true, -- trailerjetfuel (car)
    [0xEA794BA2] = true, -- trailerlivestock (car)
    [0xD9484C05] = true, -- trailermotorbike (car)
    [0xCBB2BE0E] = true, -- trailers (car)
    [0x2A72BEAB] = true, -- trailersmall (car)
    [0xC4A0E84A] = true, -- trailersmoker (car)
    [0xC05DB7E1] = true, -- trailertip (car)
    [0x08A1E122] = true, -- traileruld1 (car)
    [0xF589BAF2] = true, -- traileruld2 (car)
    [0x36E13B7A] = true, -- trailerwyman (car)
    [0x3C8E7B9D] = true, -- train (train_engine)
    [0x194EE929] = true, -- traincar2 (train)
    [0x4339CD69] = true, -- tribike (bicycle)
    [0x11598105] = true, -- trotter (car)
    [0xA09E15FD] = true, -- valkyrie (heli)
    [0x11CBC051] = true, -- verus (quadbike)
    [0x920016F1] = true, -- volatus (heli)
    [0xB9C8D333] = true, -- wheelchair (car)
    [0xC50E1FDC] = true, -- yakuruna (boat)
    [0xDE05FB87] = true, -- zombieb (bike)
}

-- Open load beds and box bodies: the cooler goes in from the back whatever the engine does.
M.KIND = {
    [0xFEFD644F] = "bed", -- bison
    [0x50A8BEE2] = "bed", -- bison3800
    [0xA5BE6C3C] = "bed", -- bison4
    [0xAB092C04] = "bed", -- bison900
    [0x3FC5D440] = "bed", -- bobcatxl
    [0xF3A5F200] = "bed", -- caracara4x4
    [0x28B67ACA] = "bed", -- contender
    [0xCF37BCC3] = "bed", -- crawler
    [0x0443B4F4] = "bed", -- declasse500
    [0x462FE277] = "bed", -- dubsta
    [0xCB84DF29] = "bed", -- ganado
    [0xF8C2E0E7] = "bed", -- kamacho
    [0x4E393796] = "bed", -- montagnepu
    [0x59E0FBF3] = "bed", -- picador
    [0x52DB01E0] = "bed", -- rancher
    [0xB802DD46] = "bed", -- rebel
    [0x39DD8BB8] = "bed", -- reclaimer
    [0xB9AB1496] = "bed", -- reclaimerclassic
    [0xA4A4E453] = "bed", -- riata
    [0x457926D1] = "bed", -- riataclassic
    [0xDDC0337E] = "bed", -- sandking_4dr
    [0x5255A737] = "bed", -- sandkingxt
    [0x62D848C4] = "bed", -- walton
    [0x8EF5E388] = "bed", -- yosemite1500
    [0x45D56ADA] = "van", -- ambulance
    [0xD09E6BCD] = "van", -- ambulance2
    [0x7A61B330] = "van", -- benson
    [0x32B91AE8] = "van", -- biff
    [0x898ECCEA] = "van", -- boxville
    [0x5A9EC131] = "van", -- brigade
    [0xAFBB2CA4] = "van", -- burrito
    [0x5A82F9AE] = "van", -- hauler
    [0x2954A08A] = "van", -- iota
    [0xF8D48E7A] = "van", -- journey
    [0x9C46D824] = "van", -- mb210
    [0xED7EADA4] = "van", -- minivan
    [0x3E5DC117] = "van", -- moocher
    [0x35ED670B] = "van", -- mule
    [0x21EEE87D] = "van", -- packer
    [0x0A90ED5C] = "van", -- phantom3
    [0x4543B74D] = "van", -- rumpo
    [0xAE679517] = "van", -- shifter
    [0x875550CE] = "van", -- shuttle
    [0xCFB3870C] = "van", -- speedo
    [0x5F1CDE43] = "van", -- spritz
    [0x6827CF72] = "van", -- stockade
    [0x744CA80D] = "van", -- taco
    [0xAE2CC02A] = "van", -- vivanite
    [0x8E08EC82] = "van", -- wastelander
    [0x3D29CD2B] = "van", -- youga2
    [0x1779BDF3] = "van", -- yougaxl
}

-- "none" (no cooler), "bed", "van" or "car".
function M.kind(model: any): string
    local n = tonumber(tostring(model))
    if not n then return "car" end
    n = n % 0x100000000
    if M.NONE[n] then return "none" end
    return M.KIND[n] or "car"
end

return M
