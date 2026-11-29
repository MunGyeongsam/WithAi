-- ============================================================================
-- wave_harness.lua — WaveManager 단위 테스트
-- ============================================================================
package.path = "../src/?.lua;" .. package.path

love = love or {}
love.graphics = love.graphics or {}

local WaveManager = require("03_game.waveManager")
local Levels = require("03_game.levels")
local GameState = require("03_game.simulation.gameState")
local Enemy = require("03_game.enemy")

local function test_init()
    local wm = WaveManager.new()
    assert(wm:getCurrentWave() == 0)
    assert(wm:getTotalWaves() == 6)
    assert(wm.levelIndex == 1)
    assert(wm.allWavesComplete == false)
    print("[PASS] test_init")
end

local function test_start_wave()
    local wm = WaveManager.new()
    assert(wm:startNextWave() == true)
    assert(wm:getCurrentWave() == 1)
    assert(wm:isWaveInProgress() == true)
    print("[PASS] test_start_wave")
end

local function test_spawn()
    local wm = WaveManager.new()
    wm:startNextWave()

    local groundWP = {{x = 0, y = 0}, {x = 100, y = 0}}
    local entry = {x = 0, y = 0}
    local exit = {x = 100, y = 0}

    local totalSpawned = 0
    for _ = 1, 100 do
        local spawned = wm:update(0.1, groundWP, entry, exit)
        if spawned then
            totalSpawned = totalSpawned + #spawned
        end
    end
    assert(totalSpawned == 4, "wave 1 should spawn 4 enemies, got " .. totalSpawned)
    print("[PASS] test_spawn")
end

local function test_all_waves()
    local wm = WaveManager.new()
    local groundWP = {{x = 0, y = 0}, {x = 100, y = 0}}
    local entry = {x = 0, y = 0}
    local exit = {x = 100, y = 0}

    for _ = 1, 6 do
        wm:startNextWave()
        for _ = 1, 300 do
            wm:update(0.1, groundWP, entry, exit)
        end
    end
    assert(wm:startNextWave() == false)
    assert(wm.allWavesComplete == true)
    print("[PASS] test_all_waves")
end

local function test_final_wave_marks_campaign_complete_on_start()
    local wm = WaveManager.new()

    for _ = 1, 5 do
        assert(wm:startNextWave() == true)
        wm.spawning = false
    end

    assert(wm:startNextWave() == true)
    assert(wm.allWavesComplete == true,
        "the final active wave should make the campaign completion known")
    print("[PASS] test_final_wave_marks_campaign_complete_on_start")
end

local function test_queue_delay_and_completion()
    local wm = WaveManager.new()
    local groundWP = {{x = 0, y = 0}, {x = 100, y = 0}}
    local entry = {x = 0, y = 0}
    local exit = {x = 100, y = 0}

    assert(wm:startNextWave() == true)

    local first = wm:update(0, groundWP, entry, exit)
    assert(#first == 1 and first[1].type == "normal")
    assert(wm:update(0.999, groundWP, entry, exit) == nil)

    local atOneSecond = wm:update(0.001, groundWP, entry, exit)
    assert(#atOneSecond == 1 and atOneSecond[1].type == "normal")
    assert(wm:isWaveInProgress() == true)
    print("[PASS] test_queue_delay_and_completion")
end

local function test_group_order_and_spawning_completion_tick()
    local wm = WaveManager.new()
    local groundWP = {{x = 0, y = 0}, {x = 100, y = 0}}
    local entry = {x = 0, y = 0}
    local exit = {x = 100, y = 0}

    assert(wm:startNextWave() == true)
    wm:update(100, groundWP, entry, exit)
    assert(wm:isWaveInProgress() == true)
    assert(wm:update(0, groundWP, entry, exit) == nil)
    assert(wm:isWaveInProgress() == false)
    assert(wm:startNextWave() == true)
    wm:update(100, groundWP, entry, exit)
    assert(wm:update(0, groundWP, entry, exit) == nil)
    assert(wm:isWaveInProgress() == false)
    assert(wm:startNextWave() == true)
    wm:update(100, groundWP, entry, exit)
    assert(wm:update(0, groundWP, entry, exit) == nil)
    assert(wm:startNextWave() == true)

    local spawned = wm:update(10, groundWP, entry, exit)
    assert(#spawned == 6)

    local types = {}
    for i, enemy in ipairs(spawned) do
        types[i] = enemy.type
    end
    assert(table.concat(types, ",") ==
        "normal,normal,normal,fast,fast,fast")
    assert(#wm.spawnQueue == 0)
    assert(wm.spawning == true, "final spawn tick keeps spawning true")
    assert(wm:isWaveInProgress() == true)

    assert(wm:update(0, groundWP, entry, exit) == nil)
    assert(wm.spawning == false)
    assert(wm:isWaveInProgress() == false)
    print("[PASS] test_group_order_and_spawning_completion_tick")
end

local function test_level_totals_and_threat_introductions()
    local totals = {6, 7, 8}
    local firstAppearance = {
        {normal = 1, fast = 4},
        {normal = 1, fast = 2, tank = 3, flyer = 5},
        {normal = 1, fast = 1, tank = 2, flyer = 3, boss = 8},
    }

    for levelIndex = 1, 3 do
        local wm = WaveManager.new(levelIndex)
        local appearances = {}
        local waves = Levels.getWaves(levelIndex)

        assert(wm.levelIndex == levelIndex)
        assert(wm:getTotalWaves() == totals[levelIndex])
        for waveIndex, groups in ipairs(waves) do
            for _, group in ipairs(groups) do
                if not appearances[group.type] then
                    appearances[group.type] = waveIndex
                end
            end
        end
        for enemyType, expectedWave in pairs(firstAppearance[levelIndex]) do
            assert(appearances[enemyType] == expectedWave,
                "level " .. levelIndex .. " " .. enemyType ..
                    " introduction mismatch")
        end
        for enemyType, waveIndex in pairs(appearances) do
            assert(firstAppearance[levelIndex][enemyType] == waveIndex,
                "unexpected threat in level " .. levelIndex .. ": " ..
                    enemyType .. " at wave " .. waveIndex)
        end
    end
    print("[PASS] test_level_totals_and_threat_introductions")
end

local function test_level_three_final_wave_schedule_is_deterministic()
    local wm = WaveManager.new(3)
    for waveIndex = 1, 7 do
        assert(wm:startNextWave())
        assert(wm:update(1000, {}, {x = 0, y = 0}, {x = 100, y = 100}))
        assert(wm:update(0, {}, {x = 0, y = 0}, {x = 100, y = 100}) == nil)
    end

    assert(wm:startNextWave())
    local queue = {}
    for _, entry in ipairs(wm.spawnQueue) do
        queue[#queue + 1] = entry.type .. "@" .. string.format("%.2f", entry.delay)
    end
    assert(table.concat(queue, ",") ==
        "normal@0.00,normal@0.70,normal@1.40,normal@2.10," ..
        "flyer@2.80,flyer@3.60,flyer@4.40,flyer@5.20,boss@6.00")
    assert(wm:getCurrentWave() == 8)
    assert(wm.allWavesComplete == true)
    print("[PASS] test_level_three_final_wave_schedule_is_deterministic")
end

local function test_invalid_level_indexes_are_rejected()
    for _, levelIndex in ipairs({0, 1.5, 4, "1"}) do
        local ok, message = pcall(WaveManager.new, levelIndex)
        assert(ok == false)
        assert(type(message) == "string" and message:find("levelIndex", 1, true),
            "invalid level error does not identify levelIndex")
    end
    print("[PASS] test_invalid_level_indexes_are_rejected")
end

local function assertSparseWaveDataRejected(waves, context)
    local level = Levels.getLevel(1)
    local originalWaves = level.waves
    level.waves = waves
    local ok, message = pcall(WaveManager.new, 1)
    level.waves = originalWaves

    assert(not ok, context .. " must reject missing indices")
    assert(type(message) == "string"
            and message:find(context, 1, true)
            and message:find("contiguous", 1, true),
        "error must identify the non-contiguous array")
end

local function test_sparse_wave_groups_are_rejected()
    local group = {type = "normal", count = 1, interval = 1}
    local missingFirst = {group, group}
    missingFirst[1] = nil
    local missingMiddle = {group, group, group}
    missingMiddle[2] = nil

    assertSparseWaveDataRejected({missingFirst}, "wave 1 groups")
    assertSparseWaveDataRejected({missingMiddle}, "wave 1 groups")
    print("[PASS] test_sparse_wave_groups_are_rejected")
    return true
end

local function test_sparse_waves_are_rejected()
    local groups = {{type = "normal", count = 1, interval = 1}}
    local missingFirst = {groups, groups}
    missingFirst[1] = nil
    local missingMiddle = {groups, groups, groups}
    missingMiddle[2] = nil

    assertSparseWaveDataRejected(missingFirst, "level waves")
    assertSparseWaveDataRejected(missingMiddle, "level waves")
    print("[PASS] test_sparse_waves_are_rejected")
    return true
end

local function fingerprint(state)
    local wm = state.wave
    local parts = {
        tostring(state.phase), tostring(state.revision),
        tostring(wm.levelIndex), tostring(wm.currentWave),
        tostring(wm.totalWaves), tostring(wm.spawnTimer),
        tostring(wm.spawning), tostring(wm.allWavesComplete),
    }
    for levelIndex = 1, Levels.getCount() do
        for _, groups in ipairs(Levels.getWaves(levelIndex)) do
            for _, group in ipairs(groups) do
                parts[#parts + 1] = group.type .. ":" .. group.count .. ":" .. group.interval
            end
        end
    end
    for _, groups in ipairs(wm.waveData) do
        for _, group in ipairs(groups) do
            parts[#parts + 1] = group.type .. ":" .. group.count .. ":" .. group.interval
        end
    end
    for _, entry in ipairs(wm.spawnQueue) do
        parts[#parts + 1] = entry.type .. ":" .. entry.delay
    end
    return table.concat(parts, "|")
end

local function test_next_threat_values_and_read_isolation()
    local expectedTraits = {
        normal = "ground",
        fast = "ground,fast",
        tank = "ground,high_health",
        flyer = "air",
        boss = "ground,high_health,boss",
    }
    for levelIndex = 1, 3 do
        local wm = WaveManager.new(levelIndex)
        local state = GameState.new({wave = wm, phase = "wave", revision = 7})
        local waves = Levels.getWaves(levelIndex)
        for waveIndex, groups in ipairs(waves) do
            if waveIndex > 1 then
                wm.spawnTimer = 0.25
            end
            local before = fingerprint(state)
            local threat = wm:getNextThreat()
            assert(threat.available == true and threat.waveIndex == waveIndex)
            assert(threat.currentWave == waveIndex - 1)
            assert(threat.totalWaves == #waves)
            assert(threat.isFinal == (waveIndex == #waves))
            assert(#threat.groups == #groups)
            for index, group in ipairs(groups) do
                local actual = threat.groups[index]
                local band = group.count <= 3 and "small"
                    or (group.count <= 6 and "medium" or "large")
                assert(actual.type == group.type and actual.count == group.count)
                assert(actual.interval == group.interval and actual.countBand == band)
                assert(table.concat(actual.traits, ",") == expectedTraits[group.type])
            end
            assert(fingerprint(state) == before, "query changed source or runtime")
            threat.groups[1].traits[1] = "changed"
            threat.groups[1].type = "changed"
            threat.groups[1].count = 99
            threat.groups[1].interval = 99
            threat.groups[1].countBand = "changed"
            threat.groups[1] = {}
            threat.groups[#threat.groups + 1] = {}
            threat.waveIndex = 99
            assert(fingerprint(state) == before, "caller mutation changed source or runtime")
            local second = wm:getNextThreat()
            assert(second.waveIndex == waveIndex and #second.groups == #groups)
            assert(table.concat(second.groups[1].traits, ",") == expectedTraits[groups[1].type])
            assert(wm:startNextWave())
        end
        local before = fingerprint(state)
        local final = wm:getNextThreat()
        assert(final.available == false and final.currentWave == #waves)
        assert(final.totalWaves == #waves and final.allWavesComplete == true)
        assert(final.waveIndex == nil and final.isFinal == false and #final.groups == 0)
        final.groups[1] = {}
        assert(fingerprint(state) == before)
    end
    print("[PASS] test_next_threat_values_and_read_isolation")
    return true
end

local function test_next_threat_band_boundaries()
    local wm = WaveManager.new()
    wm.waveData = {{
        {type = "normal", count = 1, interval = 0},
        {type = "normal", count = 3, interval = 0},
        {type = "normal", count = 4, interval = 0},
        {type = "normal", count = 6, interval = 0},
        {type = "normal", count = 7, interval = 0},
    }}
    wm.totalWaves = 1
    local groups = wm:getNextThreat().groups
    local expected = {"small", "small", "medium", "medium", "large"}
    for index, band in ipairs(expected) do
        assert(groups[index].countBand == band, "count band boundary mismatch")
    end
    print("[PASS] test_next_threat_band_boundaries")
    return true
end

local function test_next_threat_traits_follow_enemy_definitions()
    local wm = WaveManager.new(2)
    wm.currentWave = 4
    local def = Enemy.DEFS.flyer
    local flying, speed, hp = def.flying, def.speed, def.hp
    def.flying = false
    def.speed = Enemy.DEFS.fast.speed
    def.hp = Enemy.DEFS.tank.hp
    local threat = wm:getNextThreat()
    def.flying, def.speed, def.hp = flying, speed, hp
    assert(table.concat(threat.groups[2].traits, ",") == "ground,fast,high_health")
    print("[PASS] test_next_threat_traits_follow_enemy_definitions")
    return true
end

local function test_next_threat_rejects_invalid_query()
    local wm = WaveManager.new()
    local ok = pcall(wm.getNextThreat, wm, 0)
    assert(not ok, "explicit wave index must not be silently ignored")
    for _, invalid in ipairs({-1, 1.5, 7, "1", math.huge, 0 / 0}) do
        wm.currentWave = invalid
        local queryOk, message = pcall(wm.getNextThreat, wm)
        assert(not queryOk and tostring(message):find("currentWave", 1, true))
    end
    print("[PASS] test_next_threat_rejects_invalid_query")
    return true
end

test_init()
test_start_wave()
test_spawn()
test_all_waves()
test_final_wave_marks_campaign_complete_on_start()
test_queue_delay_and_completion()
test_group_order_and_spawning_completion_tick()
test_level_totals_and_threat_introductions()
test_level_three_final_wave_schedule_is_deterministic()
test_invalid_level_indexes_are_rejected()
test_sparse_wave_groups_are_rejected()
test_sparse_waves_are_rejected()
test_next_threat_values_and_read_isolation()
test_next_threat_band_boundaries()
test_next_threat_traits_follow_enemy_definitions()
test_next_threat_rejects_invalid_query()
print("\n=== All wave_harness tests passed ===")
