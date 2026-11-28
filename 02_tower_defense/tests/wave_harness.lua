-- ============================================================================
-- wave_harness.lua — WaveManager 단위 테스트
-- ============================================================================
package.path = "../src/?.lua;" .. package.path

love = love or {}
love.graphics = love.graphics or {}

local WaveManager = require("03_game.waveManager")
local Levels = require("03_game.levels")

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
print("\n=== All wave_harness tests passed ===")
