-- Author: Tim Harrison
-- Created: 2026-11-03
-- Updated: 2026-12-23

-- guidebook (Spyro 1): mark a received level key's level and homeworld paths
-- visited so the Guide Book can fast-travel straight to the level and list its
-- homeworld page. The ending levels ("Gnasty Gnorc", "Gnasty's Loot") mark ONLY
-- their homeworld path, so their in-game entrance gate still applies.
-- Implementation shared in guidebook_core.lua (levers, threading and design
-- notes there); this wrapper pins the Spyro 1 shape. Slot data:
-- sd.games.spyro1.level_keys (region -> key item name),
-- sd.games.spyro1.level_homeworlds (region -> homeworld),
-- sd.games.spyro1.options.guidebook_fast_travel (else shared
-- sd.options.guidebook_fast_travel; absent = legacy enabled on keys/Open World).
--
-- API (main.lua): init{log, regions}, configure(slot_data), note_item(name, index),
-- tick(world), status().

local core = require("guidebook_core")
local C = require("constants")

return core.new({
    game = "spyro1",
    homeworlds = C.homeworlds.spyro1,
    ending_levels = {
        ["Gnasty Gnorc"] = true,
        ["Gnasty's Loot"] = true,
    },
    tag = "[GUIDE]",
    label = "",
    prefix = "",
})
