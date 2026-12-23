-- Author: Tim Harrison
-- Created: 2026-11-03
-- Updated: 2026-11-13

-- Stub-based spec for the guide-book visit modules
-- (Scripts/guidebook_core.lua behind spyroN/guidebook.lua). Fakes the
-- gamestate's `set level visited` / `get level visited` pair: the write records
-- itself and the readback answers from that record, so a write the game did not
-- take is visible to the module's own readback. ExecuteInGameThread only
-- QUEUES work; H.pump() runs it with the game-thread flag set, and every write
-- asserts that flag (level_locks hardlock lesson). A key also marks its
-- level's homeworld, because the book's level page lives under a visited hub.
-- Run from the client repo root: lua tests/lua/test_guidebook.lua

package.path = (debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./") .. "support/?.lua;" .. package.path
local H = require("harness")

H.install_game_thread()

local STONE_PATH, HOLLOW_PATH, GLIMMER_PATH =
    "/LS102_StoneHill/Maps/", "/LS103_DarkHollow/Maps/", "/LS202_Glimmer/Maps/"
local ARTISANS_PATH = "/LS101_ArtisansHome/Maps/"

local REGIONS = {
    [ARTISANS_PATH] = "Artisans",
    [STONE_PATH] = "Stone Hill",
    [HOLLOW_PATH] = "Dark Hollow",
    [GLIMMER_PATH] = "Glimmer",
}

local STONE_KEY, HOLLOW_KEY, GLIMMER_KEY =
    "Spyro 1: Stone Hill Key", "Spyro 1: Dark Hollow Key", "Spyro 2: Glimmer Key"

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
        spyro1 = { level_keys = { ["Stone Hill"] = STONE_KEY, ["Dark Hollow"] = HOLLOW_KEY } },
        spyro2 = { level_keys = { ["Glimmer"] = GLIMMER_KEY } },
    },
}
-- a key whose region is in the slot data but in no level path table
local MISSING_SD = {
    options = { guidebook_fast_travel = 1 },
    games = { spyro1 = { level_keys = { ["Nowhere"] = "Spyro 1: Nowhere Key" } } },
}
-- the same keys with the slot's level -> homeworld map (both hubs are Artisans)
local HUB_SD = {
    options = { guidebook_fast_travel = 1 },
    games = { spyro1 = {
        level_keys = { ["Stone Hill"] = STONE_KEY, ["Dark Hollow"] = HOLLOW_KEY },
        level_homeworlds = { ["Stone Hill"] = "Artisans", ["Dark Hollow"] = "Artisans" },
    } },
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

test("a received key lists its level once the level settles", function()
    local G = fresh()
    G.configure(SD)
    G.note_item(STONE_KEY, 0)
    for _ = 1, 8 do H.tick(G, gs) end
    assert(H.queued() == 0, "queued a visit before 8 stable ticks")
    H.tick(G, gs)
    assert(H.queued() == 1, "expected one queued job, got " .. H.queued())
    H.pump()
    local sets = calls_of("set")
    assert(#sets == 1 and sets[1].path == STONE_PATH,
        "expected one visit write for Stone Hill, got " .. #sets)
    assert(world.visited[STONE_PATH] == true, "Stone Hill not marked visited")
    settle(G)
    assert(#calls_of("set") == 1, "wrote again after the level was listed")
    local s = G.status()
    assert(s:find("listed=1", 1, true) and s:find("pending=0", 1, true), "status: " .. s)
end)

test("open world queues every homeworld the region table knows", function()
    local G = fresh()
    G.configure({ games = { spyro1 = {
        options = { open_world = 1, guidebook_fast_travel = 1 }, level_keys = {},
    } } })
    settle(G)
    assert(world.visited[ARTISANS_PATH] == true, "homeworld not marked visited")
    assert(#calls_of("set") == 1, "expected one homeworld write, got " .. #calls_of("set"))
    local s = G.status()
    assert(s:find("enabled=true", 1, true) and s:find("listed=1", 1, true), "status: " .. s)
    settle(G)
    assert(#calls_of("set") == 1, "rewrote a listed homeworld")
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

test("duplicate keys write once", function()
    local G = fresh()
    G.configure(SD)
    G.note_item(STONE_KEY, 0)
    G.note_item(STONE_KEY, 0)
    G.note_item(STONE_KEY, 1)
    settle(G)
    assert(#calls_of("set") == 1, "duplicate notes wrote " .. #calls_of("set") .. " times")
end)

test("a write the game does not reflect is retried after the backoff", function()
    local G = fresh()
    G.configure(SD)
    world.ignore_set = true
    G.note_item(STONE_KEY, 0)
    settle(G)
    assert(#calls_of("set") == 1, "expected one attempt, got " .. #calls_of("set"))
    local s = G.status()
    assert(s:find("listed=0", 1, true) and s:find("pending=1", 1, true), "status: " .. s)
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
    assert(world.visited[STONE_PATH] == true, "Stone Hill not marked visited")
    assert(G.status():find("listed=1", 1, true), "wrapped readback not detected: " .. G.status())
end)

test("a throwing write does not crash and is retried", function()
    local G = fresh()
    G.configure(SD)
    world.set_errors = true
    G.note_item(STONE_KEY, 0)
    settle(G)
    assert(#calls_of("set") == 1, "expected one attempt, got " .. #calls_of("set"))
    assert(H.logged("ERROR visit Stone Hill", true), "missing the runner's failed-job ERROR")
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
    assert(world.visited[STONE_PATH] == true, "no visit after the level settled")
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
    assert(H.count_logged("no level path for Nowhere", true) == 1, "expected one no-path WARN")
    assert(G.status():find("keys=0/1", 1, true), "status: " .. G.status())
end)

test("the spyro2 wrapper reads games.spyro2.level_keys", function()
    local G = fresh("spyro2.guidebook")
    G.configure(SD)
    assert(G.tag == "[GUIDE2]", "tag: " .. tostring(G.tag))
    G.note_item(STONE_KEY, 0)
    settle(G)
    assert(#world.calls == 0, "a spyro1 key triggered a spyro2 write")
    G.note_item(GLIMMER_KEY, 1)
    settle(G)
    local sets = calls_of("set")
    assert(#sets == 1 and sets[1].path == GLIMMER_PATH, "expected one visit write for Glimmer")
    assert(world.visited[GLIMMER_PATH] == true, "Glimmer not marked visited")
    assert(G.status():find("spyro2 ", 1, true), "status missing the spyro2 prefix: " .. G.status())
end)

test("a received key marks its level and its homeworld", function()
    local G = fresh()
    G.configure(HUB_SD)
    G.note_item(STONE_KEY, 0)
    settle(G)
    local sets = calls_of("set")
    assert(#sets == 2, "expected a level and a homeworld write, got " .. #sets)
    assert(world.visited[STONE_PATH] == true, "Stone Hill not marked visited")
    assert(world.visited[ARTISANS_PATH] == true, "Artisans homeworld not marked visited")
    local s = G.status()
    assert(s:find("listed=2", 1, true) and s:find("pending=0", 1, true), "status: " .. s)
end)

test("a second key in a listed homeworld does not rewrite the homeworld", function()
    local G = fresh()
    G.configure(HUB_SD)
    G.note_item(STONE_KEY, 0)
    settle(G)
    assert(#calls_of("set") == 2, "expected a level and a homeworld write, got " .. #calls_of("set"))
    G.note_item(HOLLOW_KEY, 1)
    settle(G)
    local sets = calls_of("set")
    assert(#sets == 3, "expected one more write, got " .. #sets)
    assert(sets[3].path == HOLLOW_PATH, "expected the Dark Hollow write, got " .. tostring(sets[3].path))
    assert(G.status():find("listed=3", 1, true), "status: " .. G.status())
end)

test("a key skips a homeworld an open-world configure already listed", function()
    local G = fresh()
    G.configure({ games = { spyro1 = {
        options = { open_world = 1, guidebook_fast_travel = 1 },
        level_keys = { ["Stone Hill"] = STONE_KEY },
        level_homeworlds = { ["Stone Hill"] = "Artisans" },
    } } })
    settle(G)
    assert(#calls_of("set") == 1, "expected one homeworld write, got " .. #calls_of("set"))
    G.note_item(STONE_KEY, 0)
    settle(G)
    local sets = calls_of("set")
    assert(#sets == 2, "expected one more write, got " .. #sets)
    assert(sets[2].path == STONE_PATH, "expected the Stone Hill write, got " .. tostring(sets[2].path))
end)

test("a key with no homeworld mapping marks only its level", function()
    local G = fresh()
    G.configure(SD)
    G.note_item(STONE_KEY, 0)
    settle(G)
    local sets = calls_of("set")
    assert(#sets == 1 and sets[1].path == STONE_PATH, "expected only the level write, got " .. #sets)
    assert(not H.logged("WARN", true), "warned without a homeworld mapping")
    assert(G.status():find("listed=1", 1, true), "status: " .. G.status())
end)

test("a homeworld with no level path warns once and drops its visit", function()
    local G = fresh()
    G.configure(NOWHERE_HUB_SD)
    G.note_item(STONE_KEY, 0)
    settle(G)
    assert(world.visited[STONE_PATH] == true, "Stone Hill not marked visited")
    assert(H.count_logged("no level path for homeworld Nowhere", true) == 1,
        "expected one homeworld no-path WARN")
    assert(G.status():find("listed=1", 1, true) and G.status():find("pending=0", 1, true),
        "status: " .. G.status())
    G.note_item(STONE_KEY, 1)
    settle(G)
    assert(H.count_logged("no level path for homeworld Nowhere", true) == 1,
        "the homeworld no-path WARN repeated")
    assert(#calls_of("set") == 1, "the dropped homeworld was retried")
end)

test("a pre-option seed without guidebook_fast_travel keeps legacy behaviour", function()
    local G = fresh()
    G.configure({ games = { spyro1 = { level_keys = { ["Stone Hill"] = STONE_KEY } } } })
    assert(G.status():find("enabled=true", 1, true), "legacy key seed disabled: " .. G.status())
    G.note_item(STONE_KEY, 0)
    settle(G)
    assert(world.visited[STONE_PATH] == true, "legacy key seed did not mark Stone Hill")

    G = fresh()
    G.configure({ games = { spyro1 = { options = { open_world = 1 }, level_keys = {} } } })
    assert(G.status():find("enabled=true", 1, true), "legacy open world disabled: " .. G.status())
    settle(G)
    assert(world.visited[ARTISANS_PATH] == true, "legacy open world did not mark homeworld")

    G = fresh()
    G.configure({ games = { spyro1 = { level_keys = {} } } })
    assert(G.status():find("enabled=false", 1, true), "legacy empty seed enabled: " .. G.status())
    settle(G)
    assert(#world.calls == 0, "legacy empty seed wrote")
end)

test("explicit guidebook_fast_travel=0 disables the module", function()
    local G = fresh()
    local sd = {
        games = { spyro1 = {
            options = { guidebook_fast_travel = 0 },
            level_keys = { ["Stone Hill"] = STONE_KEY, ["Dark Hollow"] = HOLLOW_KEY },
            level_homeworlds = { ["Stone Hill"] = "Artisans" },
        } },
    }
    G.configure(sd)
    assert(H.logged("fast_travel=false", true), "configure log missing fast_travel=false")
    assert(G.status():find("enabled=false", 1, true), "status: " .. G.status())
    G.note_item(STONE_KEY, 0)
    settle(G)
    assert(#world.calls == 0, "explicit off wrote a visit")
    local s = G.status()
    assert(s:find("keys=0/2", 1, true) and s:find("listed=0", 1, true) and s:find("pending=0", 1, true),
        "note_item queued work while disabled: " .. s)

    G = fresh()
    G.configure(HUB_SD)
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
    settle(G)
    assert(world.visited[ARTISANS_PATH] == true, "open world did not mark homeworld")
end)

test("per-game guidebook_fast_travel overrides the shared option", function()
    local G = fresh()
    G.configure({
        options = { guidebook_fast_travel = 1 },
        games = { spyro1 = {
            options = { guidebook_fast_travel = 0 },
            level_keys = { ["Stone Hill"] = STONE_KEY },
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
        } },
    })
    assert(G.status():find("enabled=true", 1, true), "per-game 1 did not win: " .. G.status())
    G.note_item(STONE_KEY, 0)
    settle(G)
    assert(world.visited[STONE_PATH] == true, "per-game 1 did not mark Stone Hill")
end)

test("shared guidebook_fast_travel enables each game", function()
    local G = fresh("spyro2.guidebook")
    G.configure({
        options = { guidebook_fast_travel = 1 },
        games = { spyro2 = { level_keys = { ["Glimmer"] = GLIMMER_KEY } } },
    })
    assert(G.status():find("enabled=true", 1, true), "status: " .. G.status())
    G.note_item(GLIMMER_KEY, 0)
    settle(G)
    assert(world.visited[GLIMMER_PATH] == true, "shared option did not mark Glimmer")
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
