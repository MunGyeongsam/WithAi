local CommandResult = require("03_game.simulation.commandResult")

local CommandProcessor = {}
CommandProcessor.__index = CommandProcessor

local function isFiniteNumber(value)
    return type(value) == "number"
        and value == value
        and math.abs(value) < math.huge
end

local function isValidCommandId(value)
    return isFiniteNumber(value) and value == math.floor(value)
end

local function isValidCommand(command)
    return type(command) == "table"
        and isValidCommandId(command.id)
        and type(command.type) == "string"
        and isFiniteNumber(command.tick)
        and type(command.payload) == "table"
end

local function isValidResult(result, command)
    return type(result) == "table"
        and result.commandId == command.id
        and type(result.accepted) == "boolean"
        and type(result.code) == "string"
        and isFiniteNumber(result.revision)
        and type(result.events) == "table"
end

function CommandProcessor.new(state, handlers)
    assert(type(state) == "table", "state is required")
    assert(type(handlers) == "table", "handlers are required")

    local self = setmetatable({}, CommandProcessor)
    self.state = state
    self.handlers = handlers
    self.queue = {}
    self.pendingIds = {}
    self.pendingCommands = {}
    return self
end

function CommandProcessor:enqueue(command)
    local validId = type(command) == "table" and isValidCommandId(command.id)
    local duplicate = type(command) == "table"
        and (self.pendingCommands[command] ~= nil
            or (validId and self.pendingIds[command.id] ~= nil))

    self.queue[#self.queue + 1] = {
        command = command,
        duplicate = duplicate,
    }

    if type(command) == "table" then
        self.pendingCommands[command] = true
        if validId then
            self.pendingIds[command.id] = true
        end
    end

    return #self.queue
end

function CommandProcessor:pendingCount()
    return #self.queue
end

function CommandProcessor:drain()
    assert(isFiniteNumber(self.state.revision), "state revision must be finite")

    local queue = self.queue
    self.queue = {}
    self.pendingIds = {}
    self.pendingCommands = {}

    local results = {}
    for _, queued in ipairs(queue) do
        local command = queued.command
        local commandId = type(command) == "table"
            and isValidCommandId(command.id)
            and command.id or nil
        if commandId == nil then
            commandId = false
        end

        if queued.duplicate or not isValidCommand(command)
            or type(self.handlers[command.type]) ~= "function" then
            results[#results + 1] = CommandResult.rejected(
                commandId,
                "INVALID_COMMAND",
                self.state.revision
            )
        else
            local result = self.handlers[command.type](self.state, command)
            assert(isValidResult(result, command),
                "handler for " .. command.type .. " returned an invalid CommandResult")
            assert(result.revision == self.state.revision,
                "handler for " .. command.type ..
                    " returned a revision that does not match state")
            results[#results + 1] = result
        end
    end

    return results
end

return CommandProcessor
