local WaveOutcome = {}

local function isFiniteNumber(value)
    return type(value) == "number"
        and value == value
        and math.abs(value) < math.huge
end

local function assertFiniteInteger(value, minimum, name)
    assert(isFiniteNumber(value)
            and value == math.floor(value)
            and value >= minimum,
        name .. " must be an integer greater than or equal to " .. minimum)
end

function WaveOutcome.resolve(state)
    assert(type(state) == "table", "state must be a table")
    assert(state.phase == "build"
            or state.phase == "wave"
            or state.phase == "gameover"
            or state.phase == "victory",
        "state phase must be build, wave, gameover, or victory")
    assert(type(state.wave) == "table", "state wave must be a table")
    assert(type(state.economy) == "table", "state economy must be a table")
    assert(type(state.enemies) == "table", "state enemies must be a table")
    assert(type(state.wave.spawnQueue) == "table",
        "wave spawnQueue must be a table")
    assert(type(state.wave.spawning) == "boolean",
        "wave spawning must be a boolean")
    assert(isFiniteNumber(state.economy.lives),
        "economy lives must be a finite number")
    assertFiniteInteger(state.wave.currentWave, 0, "wave currentWave")
    assertFiniteInteger(state.wave.totalWaves, 1, "wave totalWaves")

    if state.phase == "gameover" then
        return "gameover"
    end
    if state.economy.lives <= 0 then
        return "gameover"
    end
    if state.phase == "victory" then
        return "victory"
    end
    if state.phase ~= "wave" then
        return state.phase
    end
    if state.wave.spawning
            or #state.wave.spawnQueue > 0
            or #state.enemies > 0 then
        return "wave"
    end
    if state.wave.currentWave >= state.wave.totalWaves
            and state.wave.currentWave > 0 then
        return "victory"
    end
    return "build"
end

return WaveOutcome
