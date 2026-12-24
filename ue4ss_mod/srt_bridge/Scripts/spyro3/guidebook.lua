-- Author: Tim Harrison
-- Created: 2026-11-03
-- Updated: 2026-12-23

-- guidebook (Spyro 3): mark a received level key's level and homeworld paths
-- visited so the Guide Book can fast-travel straight to the level and list its
-- homeworld page. The ending levels ("Sorceress Lair", "Super Bonus Round") mark
-- ONLY their homeworld path, so their in-game entrance gate still applies, via
-- the shared guidebook_core.lua. Slot data:
-- sd.games.spyro3.level_keys (region -> key item name),
-- sd.games.spyro3.level_homeworlds (region -> homeworld),
-- sd.games.spyro3.options.guidebook_fast_travel (else shared
-- sd.options.guidebook_fast_travel; absent = legacy enabled on keys/Open World).
--
-- API (main.lua): init{log, regions}, configure(slot_data), note_item(name, index),
-- tick(world), status().

local core = require("guidebook_core")
local C = require("constants")

return core.new({
    game = "spyro3",
    homeworlds = C.homeworlds.spyro3,
    ending_levels = {
        ["Sorceress Lair"] = true,
        ["Super Bonus Round"] = true,
    },
    tag = "[GUIDE3]",
    label = " (spyro3)",
    prefix = "spyro3 ",
})
