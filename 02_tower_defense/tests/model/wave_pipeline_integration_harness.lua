local scriptDirectory = debug.getinfo(1, "S").source:match("@(.*/)") or ""
package.path = scriptDirectory .. "../../src/?.lua;" .. package.path

local GameState = require("03_game.simulation.gameState")
local GameplayScene = require("03_game.scenes.gameplayScene")
local Economy = require("03_game.economy")
local Levels = require("03_game.levels")
local WaveManager = require("03_game.waveManager")

local FIXED_DT = 1 / 60

local function fingerprintValue(value, visited)
    local valueType = type(value)
    if valueType ~= "table" then
        return valueType .. ":" .. tostring(value)
    end

    visited = visited or {}
    if visited[value] then
        return "reference:" .. tostring(value)
    end
    visited[value] = true

    local entries = {}
    for key, child in pairs(value) do
        entries[#entries + 1] = {
            key = key,
            keyFingerprint = fingerprintValue(key, visited),
            value = child,
        }
    end
    table.sort(entries, function(left, right)
        return left.keyFingerprint < right.keyFingerprint
    end)

    local values = {"table:" .. tostring(value)}
    for _, entry in ipairs(entries) do
        values[#values + 1] = entry.keyFingerprint .. "=" ..
            fingerprintValue(entry.value, visited)
    end
    return table.concat(values, "|")
end

local function fingerprintState(state)
    return fingerprintValue(state)
end

local function assertThreatMatchesGroups(threat, groups, waveIndex, totalWaves)
    assert(threat.available == true)
    assert(threat.currentWave == waveIndex - 1)
    assert(threat.waveIndex == waveIndex)
    assert(threat.totalWaves == totalWaves)
    assert(threat.isFinal == (waveIndex == totalWaves))
    assert(#threat.groups == #groups)
    for index, group in ipairs(groups) do
        local viewGroup = threat.groups[index]
        assert(viewGroup.type == group.type)
        assert(viewGroup.count == group.count)
        assert(viewGroup.interval == group.interval)
        assert(type(viewGroup.countBand) == "string")
        assert(type(viewGroup.traits) == "table" and #viewGroup.traits > 0)
    end
end

local function assertQueueMatchesGroups(queue, groups)
    local expectedType = {}
    local expectedDelay = {}
    local delay = 0
    for _, group in ipairs(groups) do
        for _ = 1, group.count do
            expectedType[#expectedType + 1] = group.type
            expectedDelay[#expectedDelay + 1] = delay
            delay = delay + group.interval
        end
    end

    assert(#queue == #expectedType)
    for index, entry in ipairs(queue) do
        assert(entry.type == expectedType[index])
        assert(math.abs(entry.delay - expectedDelay[index]) < 1e-9)
    end
end

local function assertThreatMutationIsIsolated(state)
    local before = fingerprintState(state)
    local threat = state.wave:getNextThreat()
    assert(fingerprintState(state) == before)

    if threat.available then
        threat.groups[1].type = "changed"
        threat.groups[1].count = 99
        threat.groups[1].interval = 99
        threat.groups[1].traits[1] = "changed"
        threat.groups[1] = {}
        threat.groups[#threat.groups + 1] = {}
    end
    threat.waveIndex = 99
    threat.groups.available = true
    assert(fingerprintState(state) == before)
end

local function test_level_data_viewdata_and_schedule_match()
    local expectedTotals = {6, 7, 8}
    local expectedFirstAppearances = {
        {normal = 1, fast = 4},
        {normal = 1, fast = 2, tank = 3, flyer = 5},
        {normal = 1, fast = 1, tank = 2, flyer = 3, boss = 8},
    }

    for levelIndex = 1, Levels.getCount() do
        local waves = Levels.getWaves(levelIndex)
        local wave = WaveManager.new(levelIndex)
        local state = GameState.new({
            revision = 7,
            economy = Economy.new(150, 20),
            wave = wave,
            enemies = {},
            towers = {},
        })
        local appearances = {}

        assert(#waves == expectedTotals[levelIndex])
        assert(wave:getTotalWaves() == expectedTotals[levelIndex])
        for waveIndex, groups in ipairs(waves) do
            local threat = wave:getNextThreat()
            assertThreatMatchesGroups(
                threat,
                groups,
                waveIndex,
                expectedTotals[levelIndex]
            )
            for _, group in ipairs(groups) do
                if appearances[group.type] == nil then
                    appearances[group.type] = waveIndex
                end
            end

            assertThreatMutationIsIsolated(state)
            assert(wave:startNextWave() == true)
            assertQueueMatchesGroups(wave.spawnQueue, groups)
            wave.spawnQueue = {}
            wave.spawnTimer = 0
            wave.spawning = false
        end

        assert(wave:getNextThreat().available == false)
        assertThreatMutationIsIsolated(state)
        for enemyType, waveIndex in pairs(expectedFirstAppearances[levelIndex]) do
            assert(appearances[enemyType] == waveIndex)
        end
        for enemyType, waveIndex in pairs(appearances) do
            assert(expectedFirstAppearances[levelIndex][enemyType] == waveIndex)
        end
    end

    print("[PASS] level data, ViewData, and spawn delay form one pipeline")
    return true
end

local function newFinalWaveScene(levelIndex)
    local scene = GameplayScene.new(540, 960, levelIndex or 3)
    scene.waveManager.currentWave = scene.waveManager.totalWaves - 1
    scene:startWave()
    scene:update(0)
    assert(scene.state == GameplayScene.STATE_WAVE)
    assert(scene.waveManager.currentWave == scene.waveManager.totalWaves)
    assert(scene.waveManager.allWavesComplete == true)
    return scene
end

local function keepOnlyCompletedSpawnState(scene)
    scene.waveManager.spawnQueue = {}
    scene.waveManager.spawning = false
    scene.enemies = {}
end

local function test_final_wave_boundaries_do_not_resolve_to_victory()
    local started = newFinalWaveScene()
    assert(started.state == GameplayScene.STATE_WAVE)

    local finalSpawnTick = newFinalWaveScene()
    finalSpawnTick:update(1000)
    assert(#finalSpawnTick.waveManager.spawnQueue == 0)
    assert(finalSpawnTick.waveManager.spawning == true)
    assert(finalSpawnTick.state == GameplayScene.STATE_WAVE)

    local queueRemaining = newFinalWaveScene()
    keepOnlyCompletedSpawnState(queueRemaining)
    queueRemaining.waveManager.spawnQueue[1] = {type = "normal", delay = 5}
    queueRemaining:update(FIXED_DT)
    assert(queueRemaining.state == GameplayScene.STATE_WAVE)

    local enemyRemaining = newFinalWaveScene()
    keepOnlyCompletedSpawnState(enemyRemaining)
    enemyRemaining.enemies[1] = {
        id = 99,
        type = "normal",
        hp = 40,
        x = 10,
        y = 10,
        dead = false,
        reachedEnd = false,
        update = function() end,
    }
    enemyRemaining:update(FIXED_DT)
    assert(enemyRemaining.state == GameplayScene.STATE_WAVE)

    print("[PASS] final wave waits for queue, spawning, and enemies")
    return true
end

local function test_completed_final_wave_resolves_by_lives()
    local victory = newFinalWaveScene()
    keepOnlyCompletedSpawnState(victory)
    victory.economy.lives = 1
    victory:update(FIXED_DT)
    assert(victory.state == "victory")

    local gameover = newFinalWaveScene()
    keepOnlyCompletedSpawnState(gameover)
    gameover.economy.lives = 0
    gameover:update(FIXED_DT)
    assert(gameover.state == "gameover")

    print("[PASS] completed final wave resolves victory or gameover")
    return true
end

local function test_terminal_start_wave_preserves_full_fingerprint()
    for _, phase in ipairs({"victory", "gameover"}) do
        local scene = newFinalWaveScene()
        keepOnlyCompletedSpawnState(scene)
        scene.state = phase
        local before = fingerprintState(scene.gameState)

        scene:startWave()
        scene:update(FIXED_DT)

        assert(#scene.commandResults == 1)
        assert(scene.commandResults[1].accepted == false)
        assert(scene.commandResults[1].code == "INVALID_PHASE")
        assert(scene.commandResults[1].revision == scene.gameState.revision)
        assert(fingerprintState(scene.gameState) == before)
    end

    print("[PASS] terminal START_WAVE preserves the full fingerprint")
    return true
end

test_level_data_viewdata_and_schedule_match()
test_final_wave_boundaries_do_not_resolve_to_victory()
test_completed_final_wave_resolves_by_lives()
test_terminal_start_wave_preserves_full_fingerprint()
print("\n=== All wave pipeline integration tests passed ===")
