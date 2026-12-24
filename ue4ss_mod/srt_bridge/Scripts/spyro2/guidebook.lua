-- Author: Tim Harrison
-- Created: 2026-11-03
-- Updated: 2026-12-23

-- guidebook (Spyro 2): mark a received level key's level and homeworld paths
-- visited so the Guide Book can fast-travel straight to the level and list its
-- homeworld page. The ending level ("Ripto's Arena") marks ONLY its homeworld
-- path, so its in-game entrance gate still applies, via the shared
-- guidebook_core.lua. Slot data:
-- sd.games.spyro2.level_keys (region -> key item name),
-- sd.games.spyro2.level_homeworlds (region -> homeworld),
-- sd.games.spyro2.options.guidebook_fast_travel (else shared
-- sd.options.guidebook_fast_travel; absent = legacy enabled on keys/Open World).
--
-- API (main.lua): init{log, regions}, configure(slot_data), note_item(name, index),
-- tick(world), status().

local core = require("guidebook_core")
local C = require("constants")

return core.new({
    game = "spyro2",
    homeworlds = C.homeworlds.spyro2,
    ending_levels = {
        ["Ripto's Arena"] = true,
    },
    tag = "[GUIDE2]",
    label = " (spyro2)",
    prefix = "spyro2 ",
})
