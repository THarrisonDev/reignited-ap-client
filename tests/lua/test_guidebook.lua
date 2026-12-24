-- Author: Tim Harrison
-- Created: 2026-11-03
-- Updated: 2026-12-23

-- Stub-based spec for the guide-book visit modules
-- (Scripts/guidebook_core.lua behind spyroN/guidebook.lua). Fakes the
-- gamestate's `set level visited` / `get level visited` pair: the write records
-- itself and the readback answers from that record, so a write the game did not
-- take is visible to the module's own readback. ExecuteInGameThread only
-- QUEUES work; H.pump() runs it with the game-thread flag set, and every write
-- asserts that flag (level_locks hardlock lesson). An ordinary key marks its
-- level path and its homeworld path visited; an ending-level key marks ONLY its
-- homeworld path, so its in-game entrance gate still applies.
-- Run from the client repo root: lua tests/lua/test_guidebook.lua

package.path = (debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./") .. "support/?.lua;" .. package.path
local H = require("harness")

H.install_game_thread()

local STONE_PATH, HOLLOW_PATH, GLIMMER_PATH =
    "/LS102_StoneHill/Maps/", "/LS103_DarkHollow/Maps/", "/LS202_Glimmer/Maps/"
local ARTISANS_PATH, SUMMER_PATH, AUTUMN_PATH, WINTER_PATH =
    "/LS101_ArtisansHome/Maps/", "/LS201_SummerForest_Home/Maps/",
    "/LS210_AutumnPlains_Home/Maps/", "/LS222_WinterTundra_Home/Maps/"
local GNORC_PATH, LOOT_PATH, RIPTO_PATH =
    "/LS134_GnastyGnorc/Maps/", "/LS135_GnastyLoot/Maps/", "/LS227_RiptosArena/Maps/"
local LAIR_PATH, SUPER_PATH =
    "/LS335_SorceressLair/Maps/", "/LS337_SuperBonusRound/Maps/"

local SPYRO1_HOME_PATHS = {
    ARTISANS_PATH,
    "/LS107_PeacekeeperHome/Maps/",
    "/LS113_MagicHome/Maps/",
    "/LS119_BeastHome/Maps/",
    "/LS125_DreamWeaverHome/Maps/",
    "/LS131_GnastyHome/Maps/",
}

local REGIONS = {
    [ARTISANS_PATH] = "Artisans",
    [STONE_PATH] = "Stone Hill",
    [HOLLOW_PATH] = "Dark Hollow",
    ["/LS107_PeacekeeperHome/Maps/"] = "Peace Keepers",
    ["/LS113_MagicHome/Maps/"] = "Magic Crafters",
    ["/LS119_BeastHome/Maps/"] = "Beast Makers",
    ["/LS125_DreamWeaverHome/Maps/"] = "Dream Weavers",
    ["/LS131_GnastyHome/Maps/"] = "Gnorc Gnexus",
    [GNORC_PATH] = "Gnasty Gnorc",
    [LOOT_PATH] = "Gnasty's Loot",
    [SUMMER_PATH] = "Summer Forest",
    [AUTUMN_PATH] = "Autumn Plains",
    [WINTER_PATH] = "Winter Tundra",
    [GLIMMER_PATH] = "Glimmer",
    [RIPTO_PATH] = "Ripto's Arena",
    ["/LS301_SunriseSpring_Home/Maps/"] = "Sunrise Spring",
    ["/LS310_MiddayGardens_Home/Maps/"] = "Midday Gardens",
    ["/LS319_EveningLake_Home/Maps/"] = "Evening Lake",
    ["/LS328_MidnightMountain_Home/Maps/"] = "Midnight Mountain",
    [LAIR_PATH] = "Sorceress Lair",
    [SUPER_PATH] = "Super Bonus Round",
}

local STONE_KEY, HOLLOW_KEY, GLIMMER_KEY =
    "Spyro 1: Stone Hill Key", "Spyro 1: Dark Hollow Key", "Spyro 2: Glimmer Key"
local GNORC_KEY, LOOT_KEY = "Spyro 1: Gnasty Gnorc Key", "Spyro 1: Gnasty's Loot Key"
local RIPTO_KEY = "Spyro 2: Ripto's Arena Key"
local LAIR_KEY, SUPER_KEY =
    "Spyro 3: Sorceress Lair Key", "Spyro 3: Super Bonus Round Key"

local world = { visited = {}, calls = {}, ignore_set = false, set_errors = false, wrapped = false }
local level = STONE_PATH

local gs = setmetatable({
    IsValid = function() return true end,
    ["set level visited"] = function(path)
        assert(H.thread, "visit write off the game thread")
        world.calls[#world.calls + 1] = { fn = "set", path = path, thread = H.thread }
        if world.set_errors then error("boom") end
        if not world.ignore_set then world.visited[path] = true end
    end,
    ["get level visited"] = function(path, out)
        assert(H.thread, "visit readback off the game thread")
        world.calls[#world.calls + 1] = { fn = "get", path = path, thread = H.thread }
        out.visited = world.wrapped and { value = world.visited[path] == true } or world.visited[path] == true
    end,
}, { __index = function(_, k)
    if k == "current level" then return H.fstring(level) end
    return nil
end })

local SD = {
    included_games = { "spyro1", "spyro2" },
    options = { guidebook_fast_travel = 1 },
    games = {
        spyro1 = {
            level_keys = { ["Stone Hill"] = STONE_KEY, ["Dark Hollow"] = HOLLOW_KEY },
            level_homeworlds = { ["Stone Hill"] = "Artisans", ["Dark Hollow"] = "Artisans" },
        },
        spyro2 = {
            level_keys = { ["Glimmer"] = GLIMMER_KEY },
            level_homeworlds = { ["Glimmer"] = "Summer Forest" },
        },
    },
}
-- a key whose region is in the slot data but in no level path table
local MISSING_SD = {
    options = { guidebook_fast_travel = 1 },
    games = { spyro1 = { level_keys = { ["Nowhere"] = "Spyro 1: Nowhere Key" } } },
}
-- the same key with no level -> homeworld mapping
local NO_MAP_SD = {
    options = { guidebook_fast_travel = 1 },
    games = { spyro1 = { level_keys = { ["Stone Hill"] = STONE_KEY } } },
}
-- a key whose mapped homeworld is in no level path table
local NOWHERE_HUB_SD = {
    options = { guidebook_fast_travel = 1 },
    games = { spyro1 = {
        level_keys = { ["Stone Hill"] = STONE_KEY },
        level_homeworlds = { ["Stone Hill"] = "Nowhere" },
    } },
}

-- ---------------------------------------------------------------------------
-- harness
-- ---------------------------------------------------------------------------
local function fresh(name)
    H.new_fixture(REGIONS)
    H.clear_queue()
    package.loaded["spyro1.guidebook"] = nil
    package.loaded["spyro2.guidebook"] = nil
    package.loaded["spyro3.guidebook"] = nil
    world.visited, world.calls = {}, {}
    world.ignore_set, world.set_errors, world.wrapped = false, false, false
    level = STONE_PATH
    local G = require(name or "spyro1.guidebook")
    H.clear_log()
    G.init({ log = H.collect, regions = REGIONS })
    return G
end
local ticks, settle, calls_of = H.module_helpers(function() return gs end,
    function() return world.calls end)

local test = H.test

test("a received key marks its level and its homeworld visited", function()
    local G = fresh()
    G.configure(SD)
    G.note_item(STONE_KEY, 0)
    settle(G)
    local sets = calls_of("set")
    assert(#sets == 2, "expected a level and a homeworld write, got " .. #sets)
    assert(world.visited[STONE_PATH] == true, "Stone Hill level path not marked visited")
    assert(world.visited[ARTISANS_PATH] == true, "Artisans homeworld not marked visited")
    local s = G.status()
    assert(s:find("keys=1/2", 1, true) and s:find("listed=2", 1, true)
        and s:find("pending=0", 1, true), "status: " .. s)
end)

test("a received key waits for the level to settle before queueing", function()
    local G = fresh()
    G.configure(SD)
    G.note_item(STONE_KEY, 0)
    for _ = 1, 8 do H.tick(G, gs) end
    assert(H.queued() == 0, "queued a visit before 8 stable ticks")
    H.tick(G, gs)
    assert(H.queued() == 1, "expected one queued job, got " .. H.queued())
    H.pump()
    assert(#calls_of("set") == 1, "expected one visit write, got " .. #calls_of("set"))
    settle(G)
    local sets = calls_of("set")
    assert(#sets == 2, "expected the level and homeworld writes, got " .. #sets)
    assert(world.visited[STONE_PATH] == true and world.visited[ARTISANS_PATH] == true,
        "both visits not marked")
    local n = #sets
    settle(G)
    assert(#calls_of("set") == n, "wrote again after both were listed")
end)

test("open world queues every homeworld the region table knows", function()
    local G = fresh()
    G.configure({ games = { spyro1 = {
        options = { open_world = 1, guidebook_fast_travel = 1 }, level_keys = {},
    } } })
    ticks(G, 20)
    for _, path in ipairs(SPYRO1_HOME_PATHS) do
        assert(world.visited[path] == true, "homeworld not marked visited: " .. path)
    end
    assert(#calls_of("set") == #SPYRO1_HOME_PATHS,
        "expected one write per homeworld, got " .. #calls_of("set"))
    assert(world.visited[STONE_PATH] ~= true, "a level path was marked visited")
    local s = G.status()
    assert(s:find("enabled=true", 1, true) and s:find("listed=6", 1, true), "status: " .. s)
    settle(G)
    assert(#calls_of("set") == #SPYRO1_HOME_PATHS, "rewrote a listed homeworld")
end)

test("no key, no open world: nothing is queued", function()
    local G = fresh()
    G.configure(SD)
    settle(G)
    assert(H.queued() == 0 and #world.calls == 0, "queued a visit without a key")
end)

test("a non-key item queues nothing", function()
    local G = fresh()
    G.configure(SD)
    G.note_item("Extra Life", 3)
    G.note_item(nil, 4)
    settle(G)
    assert(#world.calls == 0, "a non-key item queued a visit")
end)

test("duplicate keys write each path once", function()
    local G = fresh()
    G.configure(SD)
    G.note_item(STONE_KEY, 0)
    G.note_item(STONE_KEY, 0)
    G.note_item(STONE_KEY, 1)
    settle(G)
    local sets = calls_of("set")
    assert(#sets == 2, "duplicate notes wrote " .. #sets .. " times")
    local seen = {}
    for _, s in ipairs(sets) do seen[s.path] = (seen[s.path] or 0) + 1 end
    assert(seen[STONE_PATH] == 1 and seen[ARTISANS_PATH] == 1,
        "duplicate notes wrote a path more than once")
end)

test("a write the game does not reflect is retried after the backoff", function()
    local G = fresh()
    G.configure(SD)
    world.ignore_set = true
    G.note_item(STONE_KEY, 0)
    settle(G)
    assert(#calls_of("set") == 1, "expected one attempt, got " .. #calls_of("set"))
    local s = G.status()
    assert(s:find("listed=0", 1, true) and s:find("pending=2", 1, true), "status: " .. s)
    H.advance(6)
    settle(G)
    assert(#calls_of("set") == 2, "no retry after the backoff, attempts: " .. #calls_of("set"))
end)

test("a table-wrapped readback still counts as listed", function()
    local G = fresh()
    G.configure(SD)
    world.wrapped = true
    G.note_item(STONE_KEY, 0)
    settle(G)
    assert(world.visited[STONE_PATH] == true, "Stone Hill level path not marked visited")
    assert(world.visited[ARTISANS_PATH] == true, "Artisans homeworld not marked visited")
    assert(G.status():find("listed=2", 1, true), "wrapped readback not detected: " .. G.status())
end)

test("a throwing write does not crash and is retried", function()
    local G = fresh()
    G.configure(SD)
    world.set_errors = true
    G.note_item(STONE_KEY, 0)
    settle(G)
    assert(#calls_of("set") == 1, "expected one attempt, got " .. #calls_of("set"))
    assert(H.logged("ERROR visit ", true), "missing the runner's failed-job ERROR")
    H.advance(6)
    settle(G)
    assert(#calls_of("set") == 2, "no retry after a throwing write, attempts: " .. #calls_of("set"))
end)

test("no visit on a load screen or before the level settles", function()
    local G = fresh()
    G.configure(SD)
    G.note_item(STONE_KEY, 0)
    level = "/Game/Maps/LoadScreen"
    settle(G)
    assert(#world.calls == 0, "wrote on a load screen")
    level = STONE_PATH
    ticks(G, 5)
    assert(#world.calls == 0, "wrote before 8 stable ticks")
    ticks(G, 8)
    assert(world.visited[STONE_PATH] == true, "no level visit after the level settled")
    assert(world.visited[ARTISANS_PATH] == true, "no homeworld visit after the level settled")
end)

test("configure({}) drops a queued visit", function()
    local G = fresh()
    G.configure(SD)
    G.note_item(STONE_KEY, 0)
    G.configure({})
    settle(G)
    assert(#world.calls == 0, "queued visit survived configure({})")
    local s = G.status()
    assert(s:find("keys=0/0", 1, true) and s:find("enabled=false", 1, true), "status: " .. s)
end)

test("a key with no level path warns once and queues nothing", function()
    local G = fresh()
    G.configure(MISSING_SD)
    G.note_item("Spyro 1: Nowhere Key", 0)
    G.note_item("Spyro 1: Nowhere Key", 1)
    settle(G)
    assert(#world.calls == 0, "queued a visit for a region with no level path")
    assert(H.count_logged("no level path for Nowhere (Spyro 1: Nowhere Key); guide book visit skipped", true) == 1,
        "expected one no-path WARN")
    assert(G.status():find("keys=0/1", 1, true), "status: " .. G.status())
end)

test("a key with no homeworld mapping marks only its level", function()
    local G = fresh()
    G.configure(NO_MAP_SD)
    G.note_item(STONE_KEY, 0)
    settle(G)
    local sets = calls_of("set")
    assert(#sets == 1 and sets[1].path == STONE_PATH, "expected only the level write, got " .. #sets)
    assert(not H.logged("WARN", true), "warned without a homeworld mapping")
    assert(world.visited[ARTISANS_PATH] ~= true, "invented a homeworld visit")
    local s = G.status()
    assert(s:find("keys=1/1", 1, true) and s:find("listed=1", 1, true)
        and s:find("pending=0", 1, true), "status: " .. s)
end)

test("a homeworld with no level path warns once and drops its visit", function()
    local G = fresh()
    G.configure(NOWHERE_HUB_SD)
    G.note_item(STONE_KEY, 0)
    settle(G)
    local sets = calls_of("set")
    assert(#sets == 1 and sets[1].path == STONE_PATH, "expected only the level write, got " .. #sets)
    assert(world.visited[STONE_PATH] == true, "Stone Hill level path not marked visited")
    assert(H.count_logged("no level path for homeworld Nowhere", true) == 1,
        "expected one homeworld no-path WARN")
    local s = G.status()
    assert(s:find("listed=1", 1, true) and s:find("pending=0", 1, true), "status: " .. s)
    G.note_item(STONE_KEY, 1)
    settle(G)
    assert(H.count_logged("no level path for homeworld Nowhere", true) == 1,
        "the homeworld no-path WARN repeated")
    assert(#calls_of("set") == 1, "the dropped homeworld was retried")
end)

test("a second key in a listed homeworld writes its level only", function()
    local G = fresh()
    G.configure(SD)
    G.note_item(STONE_KEY, 0)
    settle(G)
    assert(#calls_of("set") == 2, "expected a level and a homeworld write, got " .. #calls_of("set"))
    G.note_item(HOLLOW_KEY, 1)
    settle(G)
    local sets = calls_of("set")
    assert(#sets == 3, "expected one more write, got " .. #sets)
    assert(sets[3].path == HOLLOW_PATH, "expected the Dark Hollow write, got " .. tostring(sets[3].path))
    assert(world.visited[HOLLOW_PATH] == true, "Dark Hollow level path not marked visited")
    local s = G.status()
    assert(s:find("keys=2/2", 1, true) and s:find("listed=3", 1, true), "status: " .. s)
end)

test("a key skips a homeworld an open-world configure already listed", function()
    local G = fresh()
    G.configure({ games = { spyro1 = {
        options = { open_world = 1, guidebook_fast_travel = 1 },
        level_keys = { ["Stone Hill"] = STONE_KEY },
        level_homeworlds = { ["Stone Hill"] = "Artisans" },
    } } })
    ticks(G, 20)
    assert(#calls_of("set") == #SPYRO1_HOME_PATHS,
        "expected one write per homeworld, got " .. #calls_of("set"))
    G.note_item(STONE_KEY, 0)
    settle(G)
    local sets = calls_of("set")
    assert(#sets == #SPYRO1_HOME_PATHS + 1, "expected one more write, got " .. #sets)
    assert(sets[#sets].path == STONE_PATH, "expected the Stone Hill write, got " .. tostring(sets[#sets].path))
    assert(world.visited[STONE_PATH] == true, "Stone Hill level path not marked visited")
end)

test("the spyro2 wrapper reads games.spyro2 data and marks level and homeworld", function()
    local G = fresh("spyro2.guidebook")
    G.configure(SD)
    assert(G.tag == "[GUIDE2]", "tag: " .. tostring(G.tag))
    G.note_item(STONE_KEY, 0)
    settle(G)
    assert(#world.calls == 0, "a spyro1 key triggered a spyro2 write")
    G.note_item(GLIMMER_KEY, 1)
    settle(G)
    local sets = calls_of("set")
    assert(#sets == 2, "expected level and homeworld writes, got " .. #sets)
    assert(world.visited[GLIMMER_PATH] == true, "Glimmer level path not marked visited")
    assert(world.visited[SUMMER_PATH] == true, "Summer Forest not marked visited")
    assert(G.status():find("spyro2 ", 1, true), "status missing the spyro2 prefix: " .. G.status())
end)

test("ending-level keys mark only their homeworld (spyro1)", function()
    local G = fresh()
    G.configure({
        options = { guidebook_fast_travel = 1 },
        games = { spyro1 = {
            level_keys = { ["Gnasty Gnorc"] = GNORC_KEY, ["Gnasty's Loot"] = LOOT_KEY },
            level_homeworlds = {
                ["Gnasty Gnorc"] = "Gnorc Gnexus",
                ["Gnasty's Loot"] = "Gnorc Gnexus",
            },
        } },
    })
    G.note_item(GNORC_KEY, 0)
    settle(G)
    local sets = calls_of("set")
    assert(#sets == 1 and sets[1].path == "/LS131_GnastyHome/Maps/",
        "expected one homeworld write for Gnorc Gnexus, got " .. #sets)
    assert(world.visited["/LS131_GnastyHome/Maps/"] == true, "Gnorc Gnexus not marked visited")
    assert(world.visited[GNORC_PATH] ~= true, "Gnasty Gnorc level path was marked visited")
    assert(not H.logged("WARN", true), "ending level warned about its level path")
    local s = G.status()
    assert(s:find("keys=1/2", 1, true) and s:find("listed=1", 1, true)
        and s:find("pending=0", 1, true), "status: " .. s)
    G.note_item(LOOT_KEY, 1)
    settle(G)
    assert(#calls_of("set") == 1, "a second ending key rewrote the listed homeworld")
    assert(world.visited[LOOT_PATH] ~= true, "Gnasty's Loot level path was marked visited")
    assert(not H.logged("WARN", true), "ending level warned about its level path")
    s = G.status()
    assert(s:find("keys=2/2", 1, true) and s:find("listed=1", 1, true), "status: " .. s)
end)

test("ending-level keys mark only their homeworld (spyro2)", function()
    local G = fresh("spyro2.guidebook")
    G.configure({
        options = { guidebook_fast_travel = 1 },
        games = { spyro2 = {
            level_keys = { ["Ripto's Arena"] = RIPTO_KEY },
            level_homeworlds = { ["Ripto's Arena"] = "Autumn Plains" },
        } },
    })
    G.note_item(RIPTO_KEY, 0)
    settle(G)
    local sets = calls_of("set")
    assert(#sets == 1 and sets[1].path == AUTUMN_PATH,
        "expected one homeworld write for Autumn Plains, got " .. #sets)
    assert(world.visited[AUTUMN_PATH] == true, "Autumn Plains not marked visited")
    assert(world.visited[RIPTO_PATH] ~= true, "Ripto's Arena level path was marked visited")
    assert(not H.logged("WARN", true), "ending level warned about its level path")
    local s = G.status()
    assert(s:find("keys=1/1", 1, true) and s:find("listed=1", 1, true)
        and s:find("pending=0", 1, true), "status: " .. s)
end)

test("ending-level keys mark only their homeworld (spyro3)", function()
    local G = fresh("spyro3.guidebook")
    G.configure({
        options = { guidebook_fast_travel = 1 },
        games = { spyro3 = {
            level_keys = { ["Sorceress Lair"] = LAIR_KEY, ["Super Bonus Round"] = SUPER_KEY },
            level_homeworlds = {
                ["Sorceress Lair"] = "Midnight Mountain",
                ["Super Bonus Round"] = "Midnight Mountain",
            },
        } },
    })
    G.note_item(LAIR_KEY, 0)
    settle(G)
    local sets = calls_of("set")
    assert(#sets == 1 and sets[1].path == "/LS328_MidnightMountain_Home/Maps/",
        "expected one homeworld write for Midnight Mountain, got " .. #sets)
    assert(world.visited["/LS328_MidnightMountain_Home/Maps/"] == true,
        "Midnight Mountain not marked visited")
    assert(world.visited[LAIR_PATH] ~= true, "Sorceress Lair level path was marked visited")
    assert(not H.logged("WARN", true), "ending level warned about its level path")
    G.note_item(SUPER_KEY, 1)
    settle(G)
    assert(#calls_of("set") == 1, "a second ending key rewrote the listed homeworld")
    assert(world.visited[SUPER_PATH] ~= true, "Super Bonus Round level path was marked visited")
    assert(not H.logged("WARN", true), "ending level warned about its level path")
    local s = G.status()
    assert(s:find("keys=2/2", 1, true) and s:find("listed=1", 1, true), "status: " .. s)
end)

test("an ending-level key with no homeworld mapping writes nothing", function()
    local G = fresh()
    G.configure({
        options = { guidebook_fast_travel = 1 },
        games = { spyro1 = { level_keys = { ["Gnasty Gnorc"] = GNORC_KEY } } },
    })
    G.note_item(GNORC_KEY, 0)
    settle(G)
    assert(#world.calls == 0, "ending key with no homeworld mapping wrote a visit")
    assert(not H.logged("WARN", true), "ending key with no homeworld mapping warned")
    assert(world.visited[GNORC_PATH] ~= true, "ending level path was marked visited")
    local s = G.status()
    assert(s:find("keys=1/1", 1, true) and s:find("listed=0", 1, true)
        and s:find("pending=0", 1, true), "status: " .. s)
end)

test("a pre-option seed without guidebook_fast_travel keeps legacy behaviour", function()
    local G = fresh()
    G.configure({ games = { spyro1 = {
        level_keys = { ["Stone Hill"] = STONE_KEY },
        level_homeworlds = { ["Stone Hill"] = "Artisans" },
    } } })
    assert(G.status():find("enabled=true", 1, true), "legacy key seed disabled: " .. G.status())
    G.note_item(STONE_KEY, 0)
    settle(G)
    assert(world.visited[STONE_PATH] == true, "legacy key seed did not mark Stone Hill")
    assert(world.visited[ARTISANS_PATH] == true, "legacy key seed did not mark Artisans")

    G = fresh()
    G.configure({ games = { spyro1 = { options = { open_world = 1 }, level_keys = {} } } })
    assert(G.status():find("enabled=true", 1, true), "legacy open world disabled: " .. G.status())
    ticks(G, 20)
    assert(world.visited[ARTISANS_PATH] == true, "legacy open world did not mark homeworlds")

    G = fresh()
    G.configure({ games = { spyro1 = { level_keys = {} } } })
    assert(G.status():find("enabled=false", 1, true), "legacy empty seed enabled: " .. G.status())
    settle(G)
    assert(#world.calls == 0, "legacy empty seed wrote")
end)

test("explicit guidebook_fast_travel=0 disables the module", function()
    local G = fresh()
    G.configure({
        games = { spyro1 = {
            options = { guidebook_fast_travel = 0 },
            level_keys = { ["Stone Hill"] = STONE_KEY, ["Dark Hollow"] = HOLLOW_KEY },
            level_homeworlds = { ["Stone Hill"] = "Artisans" },
        } },
    })
    assert(H.logged("fast_travel=false", true), "configure log missing fast_travel=false")
    assert(G.status():find("enabled=false", 1, true), "status: " .. G.status())
    G.note_item(STONE_KEY, 0)
    settle(G)
    assert(#world.calls == 0, "explicit off wrote a visit")
    local s = G.status()
    assert(s:find("keys=0/2", 1, true) and s:find("listed=0", 1, true) and s:find("pending=0", 1, true),
        "note_item queued work while disabled: " .. s)

    G = fresh()
    G.configure(SD)
    G.note_item(STONE_KEY, 0)
    G.configure({
        games = { spyro1 = {
            options = { guidebook_fast_travel = 0 },
            level_keys = { ["Stone Hill"] = STONE_KEY },
        } },
    })
    settle(G)
    assert(#world.calls == 0, "queued visit survived reconfiguring to off")
end)

test("open_world implies fast travel even with guidebook_fast_travel=0", function()
    local G = fresh()
    G.configure({ games = { spyro1 = {
        options = { open_world = 1, guidebook_fast_travel = 0 },
        level_keys = {},
    } } })
    assert(G.status():find("enabled=true", 1, true), "status: " .. G.status())
    assert(H.logged("open_world=true fast_travel=true", true), "configure reason missing from log")
    ticks(G, 20)
    assert(world.visited[ARTISANS_PATH] == true, "open world did not mark homeworld")
    assert(#calls_of("set") == #SPYRO1_HOME_PATHS,
        "expected one write per homeworld, got " .. #calls_of("set"))
end)

test("per-game guidebook_fast_travel overrides the shared option", function()
    local G = fresh()
    G.configure({
        options = { guidebook_fast_travel = 1 },
        games = { spyro1 = {
            options = { guidebook_fast_travel = 0 },
            level_keys = { ["Stone Hill"] = STONE_KEY },
            level_homeworlds = { ["Stone Hill"] = "Artisans" },
        } },
    })
    assert(G.status():find("enabled=false", 1, true), "per-game 0 did not win: " .. G.status())
    G.note_item(STONE_KEY, 0)
    settle(G)
    assert(#world.calls == 0, "per-game 0 still wrote")

    G = fresh()
    G.configure({
        options = { guidebook_fast_travel = 0 },
        games = { spyro1 = {
            options = { guidebook_fast_travel = 1 },
            level_keys = { ["Stone Hill"] = STONE_KEY },
            level_homeworlds = { ["Stone Hill"] = "Artisans" },
        } },
    })
    assert(G.status():find("enabled=true", 1, true), "per-game 1 did not win: " .. G.status())
    G.note_item(STONE_KEY, 0)
    settle(G)
    assert(world.visited[STONE_PATH] == true, "per-game 1 did not mark Stone Hill")
    assert(world.visited[ARTISANS_PATH] == true, "per-game 1 did not mark Artisans")
end)

test("shared guidebook_fast_travel enables each game", function()
    local G = fresh("spyro2.guidebook")
    G.configure({
        options = { guidebook_fast_travel = 1 },
        games = { spyro2 = {
            level_keys = { ["Glimmer"] = GLIMMER_KEY },
            level_homeworlds = { ["Glimmer"] = "Summer Forest" },
        } },
    })
    assert(G.status():find("enabled=true", 1, true), "status: " .. G.status())
    G.note_item(GLIMMER_KEY, 0)
    settle(G)
    assert(world.visited[GLIMMER_PATH] == true, "shared option did not mark Glimmer")
    assert(world.visited[SUMMER_PATH] == true, "shared option did not mark Summer Forest")
end)

test("an unrecognized guidebook_fast_travel encoding warns once and disables", function()
    local G = fresh()
    local sd = {
        games = { spyro1 = {
            options = { guidebook_fast_travel = "sometimes" },
            level_keys = { ["Stone Hill"] = STONE_KEY },
        } },
    }
    G.configure(sd)
    assert(H.count_logged("unrecognized option encoding: guidebook_fast_travel", true) == 1,
        "expected one unrecognized-encoding WARN")
    assert(G.status():find("enabled=false", 1, true), "status: " .. G.status())
    G.configure(sd)
    assert(H.count_logged("unrecognized option encoding: guidebook_fast_travel", true) == 1,
        "the unrecognized-encoding WARN repeated")
end)

H.finish()
