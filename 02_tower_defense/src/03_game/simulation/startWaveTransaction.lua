local CommandResult = require("03_game.simulation.commandResult")

local StartWaveTransaction = {}

local function isFiniteNumber(value)
    return type(value) == "number"
        and value == value
        and math.abs(value) < math.huge
end

function StartWaveTransaction.handle(state, command)
    assert(isFiniteNumber(state.revision), "state revision must be finite")
    assert(isFiniteNumber(state.wave.currentWave),
        "wave currentWave must be finite")
    assert(isFiniteNumber(state.wave.totalWaves),
        "wave totalWaves must be finite")

    if state.phase ~= "build" then
        return CommandResult.rejected(
            command.id,
            "INVALID_PHASE",
            state.revision
        )
    end
    if state.wave.currentWave >= state.wave.totalWaves then
        return CommandResult.rejected(
            command.id,
            "WAVES_COMPLETE",
            state.revision
        )
    end

    local revision = state.revision + 1
    assert(isFiniteNumber(revision) and revision == state.revision + 1
            and revision > state.revision,
        "revision increment is not representable")

    local started = state.wave:startNextWave()
    if not started then
        return CommandResult.rejected(
            command.id,
            "WAVE_UNAVAILABLE",
            state.revision
        )
    end

    state.phase = "wave"
    state.revision = revision
    return CommandResult.committed(command.id, revision, {
        {
            type = "WAVE_STARTED",
            currentWave = state.wave.currentWave,
        },
    })
end

return StartWaveTransaction
