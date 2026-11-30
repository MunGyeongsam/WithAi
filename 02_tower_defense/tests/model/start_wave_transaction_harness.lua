local scriptDirectory = debug.getinfo(1, "S").source:match("@(.*/)") or ""
package.path = scriptDirectory .. "../../src/?.lua;" .. package.path

local CommandProcessor = require("03_game.simulation.commandProcessor")
local Economy = require("03_game.economy")
local GameMap = require("03_game.gameMap")
local GameState = require("03_game.simulation.gameState")
local GameplayScene = require("03_game.scenes.gameplayScene")
local StartWaveTransaction =
    require("03_game.simulation.startWaveTransaction")
local WaveManager = require("03_game.waveManager")

local function command(id)
    return {
        id = id,
        type = "START_WAVE",
        tick = 7,
        payload = {},
    }
end

local function newState(options)
    options = options or {}
    local map = GameMap.new({
        cols = 5,
        rows = 5,
        cellSize = 60,
        entryCol = 3,
        entryRow = 1,
        exitCol = 3,
        exitRow = 5,
    })
    local economy = Economy.new(150, 20)
    local enemies = options.enemies or {
        {id = 11, x = 30, y = 60, hp = 40},
    }
    local towers = options.towers or {
        {id = 12, x = 90, y = 120, level = 2},
    }
    local wave = options.wave or WaveManager.new()
    return GameState.new({
        revision = options.revision or 4,
        tick = options.tick or 2.5,
        nextEntityId = options.nextEntityId or 13,
        phase = options.phase or "build",
        map = map,
        economy = economy,
        enemies = enemies,
        towers = towers,
        wave = wave,
    })
end

local function fingerprintValue(value)
    if type(value) ~= "table" then
        return type(value) .. ":" .. tostring(value)
    end

    local keys = {}
    for key in pairs(value) do
        keys[#keys + 1] = tostring(key)
    end
    table.sort(keys)

    local values = {"table", tostring(value)}
    for _, stringKey in ipairs(keys) do
        local actualKey = tonumber(stringKey) or stringKey
        local child = value[actualKey]
        if type(child) == "table" then
            values[#values + 1] = stringKey .. "=" .. tostring(child)
        else
            values[#values + 1] = stringKey .. "=" ..
                type(child) .. ":" .. tostring(child)
        end
    end
    return table.concat(values, ";")
end

local function fingerprintArray(values)
    local fingerprint = {tostring(#values)}
    for _, value in ipairs(values) do
        fingerprint[#fingerprint + 1] = fingerprintValue(value)
    end
    return table.concat(fingerprint, "}")
end

local function waveFingerprint(wave)
    local queue = {}
    for _, entry in ipairs(wave.spawnQueue) do
        queue[#queue + 1] = fingerprintValue(entry)
    end
    return table.concat({
        fingerprintValue(wave),
        tostring(wave.currentWave),
        tostring(wave.totalWaves),
        table.concat(queue, "/"),
        tostring(wave.spawnTimer),
        tostring(wave.spawning),
        tostring(wave.allWavesComplete),
    }, "|")
end

local function stateFingerprint(state)
    local grid = {}
    for row = 1, state.map.rows do
        for col = 1, state.map.cols do
            grid[#grid + 1] = state.map.grid[row][col]
        end
    end
    local path = {}
    for _, node in ipairs(state.map.currentPath or {}) do
        path[#path + 1] = node.col .. ":" .. node.row
    end
    return table.concat({
        state.phase,
        tostring(state.revision),
        tostring(state.tick),
        tostring(state.nextEntityId),
        waveFingerprint(state.wave),
        tostring(state.map),
        tostring(state.map.rows),
        tostring(state.map.cols),
        tostring(state.map.cellSize),
        tostring(state.map.entryCol),
        tostring(state.map.entryRow),
        tostring(state.map.exitCol),
        tostring(state.map.exitRow),
        table.concat(grid, ","),
        table.concat(path, ">"),
        tostring(state.economy),
        tostring(state.economy.gold),
        tostring(state.economy.lives),
        tostring(state.economy.totalSpent),
        tostring(state.economy.totalEarned),
        tostring(state.enemies),
        fingerprintArray(state.enemies),
        tostring(state.towers),
        fingerprintArray(state.towers),
    }, "|")
end

local function newProcessor(state)
    return CommandProcessor.new(state, {
        START_WAVE = StartWaveTransaction.handle,
    })
end

local function assertReferencesUnchanged(state, references)
    assert(state.map == references.map)
    assert(state.economy == references.economy)
    assert(state.enemies == references.enemies)
    assert(state.towers == references.towers)
    assert(state.wave == references.wave)
end

local function captureReferences(state)
    return {
        map = state.map,
        economy = state.economy,
        enemies = state.enemies,
        towers = state.towers,
        wave = state.wave,
    }
end

local function assertRejectedWithoutChanges(state, expectedCode, queuedCommand)
    local before = stateFingerprint(state)
    local references = captureReferences(state)
    local processor = newProcessor(state)
    processor:enqueue(queuedCommand)
    local result = processor:drain()[1]

    assert(result.accepted == false)
    assert(result.code == expectedCode)
    assert(result.revision == state.revision)
    assert(#result.events == 0)
    assert(stateFingerprint(state) == before)
    assertReferencesUnchanged(state, references)
    print("[PASS] " .. expectedCode .. " preserves the complete fingerprint")
    return true
end

local function test_success_commits_wave_phase_revision_and_event_together()
    local state = newState()
    local references = captureReferences(state)
    local processor = newProcessor(state)
    processor:enqueue(command(1))
    local result = processor:drain()[1]

    assert(result.accepted == true)
    assert(result.code == "COMMITTED")
    assert(result.revision == 5)
    assert(state.revision == 5)
    assert(state.phase == "wave")
    assert(state.wave.currentWave == 1)
    assert(state.tick == 2.5)
    assert(state.nextEntityId == 13)
    assert(#result.events == 1)
    assert(result.events[1].type == "WAVE_STARTED")
    assert(result.events[1].currentWave == 1)
    assertReferencesUnchanged(state, references)
    print("[PASS] successful START_WAVE is one atomic commit")
    return true
end

local function test_non_build_phase_preserves_state()
    local state = newState({phase = "wave"})
    assertRejectedWithoutChanges(state, "INVALID_PHASE", command(2))
end

local function test_terminal_phases_reject_start_without_changes()
    for _, phase in ipairs({"gameover", "victory"}) do
        local state = newState({phase = phase})
        assertRejectedWithoutChanges(state, "INVALID_PHASE", command(7))
    end
end

local function test_completed_campaign_preserves_state()
    local state = newState()
    state.wave.currentWave = state.wave.totalWaves
    assertRejectedWithoutChanges(state, "WAVES_COMPLETE", command(3))
end

local function test_unavailable_start_rolls_back_wave_public_state()
    local state = newState()
    local queuedEntry = {type = "normal", delay = 0}
    state.wave.spawnQueue[1] = queuedEntry
    local originalQueue = state.wave.spawnQueue
    local originalStart = state.wave.startNextWave
    state.wave.startNextWave = function(wave)
        wave.currentWave = wave.currentWave + 1
        wave.spawnQueue[1] = {type = "fast", delay = 2}
        wave.spawnQueue[2] = {type = "tank", delay = 4}
        wave.spawnQueue = {{type = "unexpected", delay = 0}}
        wave.spawnTimer = 9
        wave.spawning = true
        wave.allWavesComplete = true
        return false
    end
    local before = waveFingerprint(state.wave)
    local fullBefore = stateFingerprint(state)
    local references = captureReferences(state)
    local processor = newProcessor(state)
    processor:enqueue(command(4))
    local result = processor:drain()[1]

    assert(result.accepted == false)
    assert(result.code == "WAVE_UNAVAILABLE")
    assert(result.revision == state.revision)
    assert(waveFingerprint(state.wave) == before)
    assert(stateFingerprint(state) == fullBefore)
    assertReferencesUnchanged(state, references)
    assert(state.wave.spawnQueue == originalQueue)
    assert(state.wave.spawnQueue[1] == queuedEntry)
    assert(#state.wave.spawnQueue == 1)
    state.wave.startNextWave = nil
    assert(state.wave.startNextWave == originalStart)
    print("[PASS] WAVE_UNAVAILABLE restores wave public state")
    return true
end

local function test_duplicate_pending_object_only_starts_once()
    local state = newState()
    local queuedCommand = command(5)
    local processor = newProcessor(state)
    local starts = 0
    local originalStart = state.wave.startNextWave
    state.wave.startNextWave = function(wave)
        starts = starts + 1
        return originalStart(wave)
    end

    processor:enqueue(queuedCommand)
    processor:enqueue(queuedCommand)
    local results = processor:drain()

    assert(starts == 1)
    assert(results[1].accepted == true)
    assert(results[2].accepted == false)
    assert(results[2].code == "INVALID_COMMAND")
    assert(results[2].revision == state.revision)
    assert(state.phase == "wave" and state.revision == 5)
    assert(state.wave.currentWave == 1)
    print("[PASS] duplicate pending object cannot start another wave")
    return true
end

local function test_duplicate_pending_id_only_starts_once()
    local state = newState()
    local processor = newProcessor(state)
    local starts = 0
    local originalStart = state.wave.startNextWave
    state.wave.startNextWave = function(wave)
        starts = starts + 1
        return originalStart(wave)
    end

    processor:enqueue(command(6))
    processor:enqueue(command(6))
    local results = processor:drain()

    assert(starts == 1)
    assert(results[1].accepted == true)
    assert(results[2].accepted == false)
    assert(results[2].code == "INVALID_COMMAND")
    assert(results[2].revision == state.revision)
    assert(state.phase == "wave" and state.revision == 5)
    assert(state.wave.currentWave == 1)
    print("[PASS] duplicate pending id cannot start another wave")
    return true
end

local function test_scene_commit_precedes_first_wave_simulation()
    local scene = GameplayScene.new(540, 960, 1)
    local updateRevision
    local updateResult
    local originalUpdate = scene.waveManager.update
    scene.waveManager.update = function(wave, ...)
        updateRevision = scene.gameState.revision
        updateResult = scene.commandResults[1]
        return originalUpdate(wave, ...)
    end

    scene:startWave()
    assert(scene.state == GameplayScene.STATE_BUILD)
    scene:update(1 / 60)

    assert(updateRevision == 1)
    assert(updateResult and updateResult.accepted == true)
    assert(scene.commandResults[1].accepted == true)
    assert(scene.state == scene.gameState.phase)
    assert(scene.waveManager == scene.gameState.wave)
    assert(scene.state == GameplayScene.STATE_WAVE)
    assert(scene.waveManager.currentWave == 1)
    print("[PASS] committed START_WAVE precedes first simulation")
    return true
end

test_success_commits_wave_phase_revision_and_event_together()
test_non_build_phase_preserves_state()
test_terminal_phases_reject_start_without_changes()
test_completed_campaign_preserves_state()
test_unavailable_start_rolls_back_wave_public_state()
test_duplicate_pending_object_only_starts_once()
test_duplicate_pending_id_only_starts_once()
test_scene_commit_precedes_first_wave_simulation()
print("\n=== All start_wave_transaction_harness tests passed ===")
