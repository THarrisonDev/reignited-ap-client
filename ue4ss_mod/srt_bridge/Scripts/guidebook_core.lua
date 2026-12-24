-- Author: Tim Harrison
-- Created: 2026-11-03
-- Updated: 2026-12-23

-- guidebook_core: factory behind the per-game spyroN/guidebook.lua modules. It
-- marks a received level key's level path and its homeworld path visited in the
-- game, so the Guide Book lists the level and can travel straight to it, and
-- the homeworld page exists. Ending levels (cfg.ending_levels) mark ONLY their
-- homeworld path: their own entrance gate (boss dragon-head door, orb/egg gate,
-- etc.) stays the way in, so the book cannot jump into them directly.
-- With the slot's Open World option on it marks every homeworld visited, so the
-- Guide Book's own travel lists the hubs; the book's jump is the game's
-- feature (do level jump -> begin level load), not something this mod drives.
--
-- Slot data: games.<game>.level_keys, games.<game>.level_homeworlds, and the
-- fast-travel switch `guidebook_fast_travel` (0/1), read from
-- games.<game>.options first, then the shared options table. A seed without the
-- key is legacy (before the option existed) and keeps the old rule: enabled when
-- keys exist or open_world is on. An explicit 0 disables key visits; Open World
-- still implies fast travel, matching the world and simulator. A seed with no
-- level_homeworlds mapping marks an ordinary key's level alone; an ending-level
-- key has no homeworld to reveal and writes nothing.
--
-- The write is the gamestate's own `set level visited`, the call `complete
-- level load` makes (it is not `save progression`, which stays banned). Every
-- write is read back on the game thread, so a refused write is retried after
-- the job runner's backoff, never dropped: the key is held for the session.

local U = require("util")
local logger = require("logger")
local O = require("option")

local STABLE_TICKS = 8      -- x 250ms poll: never write until the level has held 2s
local JOB_TIMEOUT = 5       -- seconds before an unfinished job is abandoned (and failed-job backoff)

--- Build a guide-book visit module for one game.
--- @return table
local function new(cfg)
    -- cfg: {game = "spyro1", tag = "[GUIDE]", label = " (spyro2)", prefix = "spyro2 ",
    --       ending_levels = { ["Gnasty Gnorc"] = true }}

    local M = {}

    local TAG = cfg.tag or "[GUIDE]"
    local log = logger.tagged(TAG)
    local region_to_path = {}   -- "Stone Hill" -> "/LS102_StoneHill/Maps/"
    local homeworlds = cfg.homeworlds or {} -- region -> true (constants.lua)
    local ending_levels = cfg.ending_levels or {} -- level region -> true
    local key_to_region = {}    -- key item name -> region, this seed
    local region_homeworld = {} -- level region -> its homeworld region, this seed
    local key_count = 0
    local can_write = false     -- ExecuteInGameThread available
    local enabled = false
    local held = {}             -- region -> true (key received this session)
    local pending = {}          -- region -> true (visit still due)
    local listed = {}           -- region -> true (readback confirmed)
    local retries = {}          -- region -> failed readback count
    local warned = {}           -- region -> true (no-path WARN already logged)
    local jobs = U.job_runner{log = function() return log end, timeout = JOB_TIMEOUT}

    -- -----------------------------------------------------------------------
    -- game-thread work (only ever called from inside a job)
    -- -----------------------------------------------------------------------
    --- Return whether the game now reports path as visited.
    local function read_visited(gs, path)
        local out = {}
        gs["get level visited"](path, out)
        return U.prop(out, "visited") == true
    end

    --- Mark path visited for region and read it back. Returns false while the
    --- game has not recorded the visit, so the runner backs off and retries.
    local function run_job(gs, region, path)
        if not enabled then return true end
        if not U.valid(gs) then return false end
        gs["set level visited"](path)
        if read_visited(gs, path) then
            pending[region] = nil
            listed[region] = true
            log.info(region .. " now listed in the guide book")
            return true
        end
        local n = (retries[region] or 0) + 1
        retries[region] = n
        if n <= 3 or n % 20 == 0 then
            log.warn(string.format("%s visit write not reflected (#%d)", region, n))
        end
        return false
    end

    --- Submit the visit job for region to the game-thread runner.
    local function submit(gs, region, path)
        jobs.submit(function() return run_job(gs, region, path) end,
            {desc = "visit job for " .. region, fail = "visit " .. region})
    end

    -- -----------------------------------------------------------------------
    -- decisions (async thread: reads only)
    -- -----------------------------------------------------------------------
    --- Drop a pending region whose key never resolved to a level path, warning
    --- once. A queued region has no key left to make it valid later.
    local function drop(region)
        pending[region] = nil
        if warned[region] then return end
        warned[region] = true
        log.warn("no level path for " .. region .. "; guide book visit dropped")
    end

    --- Submit one pending region's visit; returns whether a job was submitted.
    local function plan_pending(gs)
        for region in pairs(pending) do
            local path = region_to_path[region]
            if path == nil then
                drop(region)
            else
                submit(gs, region, path)
                return true
            end
        end
        return false
    end

    --- Queue the key's homeworld visit, so its page exists in the book. A seed
    --- without the mapping (old slot data) has no homeworld to reveal.
    local function queue_homeworld(region)
        local homeworld = region_homeworld[region]
        if homeworld == nil or listed[homeworld] then return end
        if region_to_path[homeworld] == nil then
            if warned[homeworld] then return end
            warned[homeworld] = true
            log.warn("no level path for homeworld " .. homeworld .. "; guide book page dropped")
            return
        end
        pending[homeworld] = true
    end

    -- -----------------------------------------------------------------------
    -- API
    -- -----------------------------------------------------------------------
    --- Wire the injected logger and invert the region map into level paths, and
    --- detect the game-thread write API.
    function M.init(opts)
        log = logger.leveled(TAG, opts and opts.log)
        region_to_path = {}
        for path, region in pairs(opts and opts.regions or {}) do
            if type(path) == "string" and type(region) == "string" and region_to_path[region] == nil then
                region_to_path[region] = path
            end
        end
        can_write = U.can_write()
        if not can_write then
            log.error("ExecuteInGameThread unavailable — guide book visits disabled")
        end
    end

    --- Queue one visit per homeworld the region table knows (Open World: the
    --- Guide Book's travel list then carries the hubs).
    local function queue_homeworlds()
        for region in pairs(homeworlds) do
            if region_to_path[region] ~= nil then pending[region] = true end
        end
    end

    --- Copy the string -> string pairs of one slot-data table into out; anything
    --- else (an absent table, a malformed entry) is dropped.
    local function string_map(raw, out)
        for k, v in pairs(type(raw) == "table" and raw or {}) do
            if type(k) == "string" and type(v) == "string" then out[k] = v end
        end
        return out
    end

    --- Read one game's level keys and level -> homeworld map from slot data.
    --- Returns key item name -> region, and level region -> homeworld region.
    local function read_level_data(sd)
        local gamedata = O.game_data(sd, cfg.game)
        local keys = {}
        for region, key in pairs(string_map(gamedata.level_keys, {})) do
            keys[key] = region
        end
        return keys, string_map(gamedata.level_homeworlds, {})
    end

    --- Read the fast-travel option: per-game options first, then shared
    --- options; nil when the seed predates the key (legacy fallback).
    local function read_fast_travel(sd, gopts)
        if gopts.guidebook_fast_travel ~= nil then
            return O.flag(gopts.guidebook_fast_travel, "guidebook_fast_travel", log)
        end
        local sopts = sd and type(sd.options) == "table" and sd.options or {}
        if sopts.guidebook_fast_travel ~= nil then
            return O.flag(sopts.guidebook_fast_travel, "guidebook_fast_travel", log)
        end
        return nil
    end

    --- Read this game's level keys from slot data and reset per-session state.
    function M.configure(sd)
        key_to_region, region_homeworld = read_level_data(sd)
        key_count = 0
        for _ in pairs(key_to_region) do key_count = key_count + 1 end
        local gopts = O.game_options(sd, cfg.game)
        local open_world = O.flag(gopts.open_world, "open_world", log)
        local fast_travel = read_fast_travel(sd, gopts)
        if fast_travel == nil then
            fast_travel = key_count > 0
        end
        fast_travel = fast_travel or open_world
        held, pending, listed, retries, warned = {}, {}, {}, {}, {}
        if fast_travel and open_world then queue_homeworlds() end
        enabled = can_write and fast_travel
        log.info(string.format("configured%s: enabled=%s keys=%d open_world=%s fast_travel=%s",
            cfg.label, tostring(enabled), key_count, tostring(open_world), tostring(fast_travel)))
    end

    --- Mark a received level key item as held and queue its level and homeworld
    --- visits. An ending level key queues only its homeworld, so its in-game
    --- entrance gate still applies.
    function M.note_item(name, index)
        if not enabled then return end
        if type(name) ~= "string" then return end
        local region = key_to_region[name]
        if region == nil then return end
        if ending_levels[region] then
            held[region] = true
            if region_homeworld[region] == nil then
                log.debug(string.format("%s received (index %s); ending level has no homeworld mapping",
                    name, tostring(index)))
                return
            end
            queue_homeworld(region)
            log.debug(string.format("%s received (index %s); guide book homeworld visit queued (ending level)",
                name, tostring(index)))
            return
        end
        if region_to_path[region] == nil then
            if not warned[region] then
                warned[region] = true
                log.warn("no level path for " .. region .. " (" .. name .. "); guide book visit skipped")
            end
            return
        end
        held[region] = true
        if not listed[region] then pending[region] = true end
        queue_homeworld(region)
        log.debug(string.format("%s received (index %s); guide book visit queued", name, tostring(index)))
    end

    --- Poll the world snapshot: once the level is known and stable, submit one
    --- pending region's visit.
    --- @param world table game_state snapshot.
    function M.tick(world)
        if not enabled or not world.ok or not world.playable then return end
        if world.ticks < STABLE_TICKS then return end
        if not jobs.ready() then return end
        plan_pending(world.gs)
    end

    --- Return a one-line heartbeat summary of keys held and regions listed.
    function M.status()
        local held_count, listed_count, pending_count = 0, 0, 0
        for _ in pairs(held) do held_count = held_count + 1 end
        for _ in pairs(listed) do listed_count = listed_count + 1 end
        for _ in pairs(pending) do pending_count = pending_count + 1 end
        return string.format("%senabled=%s keys=%d/%d listed=%d pending=%d",
            cfg.prefix, tostring(enabled), held_count, key_count, listed_count, pending_count)
    end

    M.tag = TAG
    return M
end

return {new = new}
