local scriptDirectory = debug.getinfo(1, "S").source:match("@(.*/)") or ""
package.path = scriptDirectory .. "../../src/?.lua;" .. package.path

local WaveOutcome = require("03_game.simulation.waveOutcome")

local function observation(overrides)
    local result = {
        phase = "wave",
        wave = {
            currentWave = 2,
            totalWaves = 3,
            spawnQueue = {},
            spawning = false,
        },
        enemies = {},
        economy = {lives = 10},
    }
    for key, value in pairs(overrides or {}) do
        result[key] = value
    end
    return result
end

local function test_incomplete_spawn_remains_in_wave()
    assert(WaveOutcome.resolve(observation({
        wave = {
            currentWave = 2,
            totalWaves = 3,
            spawnQueue = {{type = "normal", delay = 2}},
            spawning = false,
        },
    })) == "wave")
    assert(WaveOutcome.resolve(observation({
        wave = {
            currentWave = 2,
            totalWaves = 3,
            spawnQueue = {},
            spawning = true,
        },
    })) == "wave")
    print("[PASS] incomplete spawn remains in wave")
    return true
end

local function test_remaining_enemies_keep_wave_active()
    assert(WaveOutcome.resolve(observation({
        enemies = {{id = 7}},
    })) == "wave")
    print("[PASS] remaining enemies keep wave active")
    return true
end

local function test_nonfinal_completion_returns_to_build()
    assert(WaveOutcome.resolve(observation()) == "build")
    print("[PASS] nonfinal completion returns to build")
    return true
end

local function test_final_completion_enters_victory()
    assert(WaveOutcome.resolve(observation({
        wave = {
            currentWave = 3,
            totalWaves = 3,
            spawnQueue = {},
            spawning = false,
        },
    })) == "victory")
    print("[PASS] final completion enters victory")
    return true
end

local function test_last_wave_start_alone_does_not_enter_victory()
    assert(WaveOutcome.resolve(observation({
        wave = {
            currentWave = 3,
            totalWaves = 3,
            spawning = true,
            spawnQueue = {{type = "boss", delay = 0}},
        },
    })) == "wave")
    print("[PASS] last wave start alone does not enter victory")
    return true
end

local function test_gameover_has_priority_over_victory()
    assert(WaveOutcome.resolve(observation({
        wave = {
            currentWave = 3,
            totalWaves = 3,
            spawnQueue = {},
            spawning = false,
        },
        economy = {lives = 0},
    })) == "gameover")
    assert(WaveOutcome.resolve(observation({
        phase = "victory",
        wave = {
            currentWave = 3,
            totalWaves = 3,
            spawnQueue = {},
            spawning = false,
        },
        economy = {lives = 0},
    })) == "gameover")
    print("[PASS] gameover has priority over victory")
    return true
end

local function test_non_wave_phase_is_preserved()
    assert(WaveOutcome.resolve(observation({
        phase = "build",
    })) == "build")
    assert(WaveOutcome.resolve(observation({
        phase = "gameover",
    })) == "gameover")
    assert(WaveOutcome.resolve(observation({
        phase = "victory",
    })) == "victory")
    print("[PASS] non-wave phase is preserved")
    return true
end

test_incomplete_spawn_remains_in_wave()
test_remaining_enemies_keep_wave_active()
test_nonfinal_completion_returns_to_build()
test_final_completion_enters_victory()
test_last_wave_start_alone_does_not_enter_victory()
test_gameover_has_priority_over_victory()
test_non_wave_phase_is_preserved()
print("\n=== All wave_outcome_harness tests passed ===")
