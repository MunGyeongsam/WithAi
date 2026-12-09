local scriptDirectory = debug.getinfo(1, "S").source:match("@(.*/)") or ""
package.path = scriptDirectory .. "../../src/?.lua;" .. package.path

local CommandProcessor = require("03_game.simulation.commandProcessor")
local Economy = require("03_game.economy")
local Enemy = require("03_game.enemy")
local GameState = require("03_game.simulation.gameState")
local Levels = require("03_game.levels")
local StartWaveTransaction =
    require("03_game.simulation.startWaveTransaction")
local WaveManager = require("03_game.waveManager")
local WaveOutcome = require("03_game.simulation.waveOutcome")

local function join(values, separator)
    return table.concat(values, separator or ";")
end

local function numberOf(value)
    if value == nil then
        return "nil"
    end
    return tostring(value)
end

local function countBandFor(count)
    if count <= 3 then
        return "small"
    end
    if count <= 6 then
        return "medium"
    end
    return "large"
end

local function traitsFor(enemyType)
    local def = Enemy.DEFS[enemyType]
    local traits = {}

    if def.flying then
        traits[#traits + 1] = "air"
    else
        traits[#traits + 1] = "ground"
    end
    if not def.flying and enemyType == "boss" then
        traits[#traits + 1] = "boss"
    elseif def.speed >= 100 then
        traits[#traits + 1] = "fast"
    elseif def.hp >= 150 then
        traits[#traits + 1] = "armored"
    end

    return traits
end

local function viewDataFingerprint(viewData)
    local groups = {}
    for index, group in ipairs(viewData.groups) do
        groups[index] = join({
            group.type,
            numberOf(group.count),
            group.countBand,
            join(group.traits, "+"),
            string.format("%.2f", group.interval),
        }, ":")
    end
    return join({
        "available=" .. tostring(viewData.available),
        "waveIndex=" .. numberOf(viewData.waveIndex),
        "totalWaves=" .. numberOf(viewData.totalWaves),
        "isFinal=" .. tostring(viewData.isFinal),
        "groups=" .. join(groups, ">"),
    }, "|")
end

local function queueFingerprint(wave)
    local entries = {}
    for index, entry in ipairs(wave.spawnQueue) do
        entries[index] = entry.type .. "@" ..
            string.format("%.2f", entry.delay)
    end
    return join(entries, ",")
end

local function stateFingerprint(state)
    local enemyIds = {}
    for index, enemy in ipairs(state.enemies) do
        enemyIds[index] = numberOf(enemy.id)
    end
    return join({
        "phase=" .. state.phase,
        "revision=" .. numberOf(state.revision),
        "tick=" .. numberOf(state.tick),
        "nextEntityId=" .. numberOf(state.nextEntityId),
        "lives=" .. numberOf(state.economy.lives),
        "gold=" .. numberOf(state.economy.gold),
        "waveIndex=" .. numberOf(state.wave.currentWave),
        "totalWaves=" .. numberOf(state.wave.totalWaves),
        "spawnTimer=" .. numberOf(state.wave.spawnTimer),
        "spawning=" .. tostring(state.wave.spawning),
        "allWavesComplete=" .. tostring(state.wave.allWavesComplete),
        "queue=" .. queueFingerprint(state.wave),
        "enemies=" .. join(enemyIds, ","),
    }, "|")
end

local function expectedQueueFingerprint(groups)
    local entries = {}
    local delay = 0
    for _, group in ipairs(groups) do
        for _ = 1, group.count do
            entries[#entries + 1] = group.type .. "@" ..
                string.format("%.2f", delay)
            delay = delay + group.interval
        end
    end
    return join(entries, ",")
end

local function assertViewMatchesSource(viewData, groups)
    assert(viewData.available == true)
    assert(#viewData.groups == #groups)

    for index, source in ipairs(groups) do
        local group = viewData.groups[index]
        assert(group.type == source.type)
        assert(group.count == source.count)
        assert(group.interval == source.interval)
        assert(group.countBand == countBandFor(source.count))
        assert(join(group.traits, "+") ==
            join(traitsFor(source.type), "+"))
    end
end

local function newState(levelIndex, phase)
    local level = Levels.getLevel(levelIndex)
    return GameState.new({
        revision = 0,
        tick = 0,
        nextEntityId = 1,
        phase = phase or "build",
        economy = Economy.new(level.startGold, level.startLives),
        enemies = {},
        towers = {},
        wave = WaveManager.new(levelIndex),
    })
end

local function newProcessor(state)
    return CommandProcessor.new(state, {
        START_WAVE = StartWaveTransaction.handle,
    })
end

local function startWave(state, commandId)
    local processor = newProcessor(state)
    processor:enqueue({
        id = commandId,
        type = "START_WAVE",
        tick = state.tick,
        payload = {},
    })
    return processor:drain()[1]
end

local function finishActiveWave(state)
    state.wave.spawnQueue = {}
    state.wave.spawning = false
    state.enemies = {}
    state.phase = WaveOutcome.resolve(state)
end

local function test_level_data_view_schedule_pipeline()
    local expectedTotals = {6, 7, 8}
    local expectedFirstAppearance = {
        {normal = 1, fast = 4},
        {normal = 1, fast = 2, tank = 3, flyer = 5},
        {normal = 1, fast = 1, tank = 2, flyer = 3, boss = 8},
    }

    for levelIndex = 1, 3 do
        local state = newState(levelIndex)
        local waves = Levels.getWaves(levelIndex)
        local appearances = {}
        local fingerprints = {}

        assert(#waves == expectedTotals[levelIndex])
        for waveIndex, groups in ipairs(waves) do
            local before = stateFingerprint(state)
            local viewData = state.wave:getNextWaveViewData()
            assert(stateFingerprint(state) == before,
                "ViewData read changed GameState")
            assertViewMatchesSource(viewData, groups)
            assert(viewData.waveIndex == waveIndex)
            assert(viewData.isFinal ==
                (waveIndex == expectedTotals[levelIndex]))

            for _, group in ipairs(groups) do
                appearances[group.type] =
                    appearances[group.type] or waveIndex
            end

            local result = startWave(state, waveIndex)
            assert(result.accepted == true and result.code == "COMMITTED")
            assert(state.phase == "wave")
            assert(queueFingerprint(state.wave) ==
                expectedQueueFingerprint(groups))
            assert(WaveOutcome.resolve(state) == "wave")

            fingerprints[waveIndex] = viewDataFingerprint(viewData) ..
                "|queue=" .. queueFingerprint(state.wave)
            finishActiveWave(state)
            if waveIndex < #waves then
                assert(state.phase == "build")
            else
                assert(state.phase == "victory")
            end
        end

        local unavailableBefore = stateFingerprint(state)
        local unavailable = state.wave:getNextWaveViewData()
        assert(unavailable.available == false)
        assert(unavailable.waveIndex == nil)
        assert(unavailable.totalWaves == #waves)
        assert(unavailable.isFinal == false)
        assert(#unavailable.groups == 0)
        assert(stateFingerprint(state) == unavailableBefore)

        for enemyType, firstWave in pairs(expectedFirstAppearance[levelIndex]) do
            assert(appearances[enemyType] == firstWave)
        end
        for enemyType, firstWave in pairs(appearances) do
            assert(expectedFirstAppearance[levelIndex][enemyType] == firstWave)
        end

        print("[FINGERPRINT] level " .. levelIndex .. " " ..
            join(fingerprints, "/"))
    end
    print("[PASS] level data, ViewData, and spawn schedule stay aligned")
    return true
end

local function test_outcome_conditions_are_observed_in_sequence()
    for levelIndex = 1, 3 do
        local state = newState(levelIndex, "wave")
        local wave = state.wave
        wave.currentWave = wave.totalWaves
        wave.allWavesComplete = true

        wave.spawnQueue = {{type = "normal", delay = 0}}
        wave.spawning = false
        assert(WaveOutcome.resolve(state) == "wave")

        wave.spawnQueue = {}
        wave.spawning = true
        assert(WaveOutcome.resolve(state) == "wave")

        wave.spawning = false
        state.enemies = {{id = 7}}
        assert(WaveOutcome.resolve(state) == "wave")

        state.enemies = {}
        assert(WaveOutcome.resolve(state) == "victory")
        state.economy.lives = 0
        assert(WaveOutcome.resolve(state) == "gameover")

        state.economy.lives = 1
        wave.currentWave = wave.totalWaves - 1
        assert(WaveOutcome.resolve(state) == "build")
    end
    print("[PASS] queue, spawning, enemies, lives, and phase resolve in order")
    return true
end

local function test_terminal_start_wave_is_atomic_and_unchanged()
    for _, phase in ipairs({"gameover", "victory"}) do
        local state = newState(3, phase)
        state.wave.currentWave = state.wave.totalWaves
        state.wave.allWavesComplete = true
        local before = stateFingerprint(state)
        local result = startWave(state, phase == "gameover" and 1 or 2)

        assert(result.accepted == false)
        assert(result.code == "INVALID_PHASE")
        assert(result.revision == state.revision)
        assert(#result.events == 0)
        assert(stateFingerprint(state) == before)
    end
    print("[PASS] terminal START_WAVE preserves the complete fingerprint")
    return true
end

test_level_data_view_schedule_pipeline()
test_outcome_conditions_are_observed_in_sequence()
test_terminal_start_wave_is_atomic_and_unchanged()
print("\n=== All wave pipeline integration harness tests passed ===")
