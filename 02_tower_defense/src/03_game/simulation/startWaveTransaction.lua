local CommandResult = require("03_game.simulation.commandResult")

local StartWaveTransaction = {}

local function isFiniteNumber(value)
    return type(value) == "number"
        and value == value
        and math.abs(value) < math.huge
end

local function captureWaveState(wave)
    local fields = {}
    for key, value in pairs(wave) do
        fields[key] = value
    end

    local queue = wave.spawnQueue
    local queuedEntries = {}
    for index, entry in ipairs(queue) do
        queuedEntries[index] = entry
    end
    return {
        fields = fields,
        spawnQueue = queue,
        queuedEntries = queuedEntries,
    }
end

local function restoreWaveState(wave, snapshot)
    for key in pairs(wave) do
        if snapshot.fields[key] == nil then
            wave[key] = nil
        end
    end
    for key, value in pairs(snapshot.fields) do
        wave[key] = value
    end

    local queue = snapshot.spawnQueue
    for index = #queue, 1, -1 do
        queue[index] = nil
    end
    for index, entry in ipairs(snapshot.queuedEntries) do
        queue[index] = entry
    end
    wave.spawnQueue = queue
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

    local waveSnapshot = captureWaveState(state.wave)
    local started = state.wave:startNextWave()
    if not started then
        restoreWaveState(state.wave, waveSnapshot)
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
