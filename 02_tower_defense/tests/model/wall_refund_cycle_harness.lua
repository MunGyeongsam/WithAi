local scriptDirectory = debug.getinfo(1, "S").source:match("@(.*/)") or ""
package.path = scriptDirectory .. "../../src/?.lua;" .. package.path

local Economy = require("03_game.economy")
local EconomyPolicy = require("03_game.economyPolicy")
local GameMap = require("03_game.gameMap")
local GameState = require("03_game.simulation.gameState")
local PlaceWallTransaction =
    require("03_game.simulation.placeWallTransaction")
local RemoveWallTransaction =
    require("03_game.simulation.removeWallTransaction")

local function newState()
    local map = GameMap.new({
        cols = 5,
        rows = 5,
        cellSize = 60,
        entryCol = 3,
        entryRow = 1,
        exitCol = 3,
        exitRow = 5,
    })
    return GameState.new({
        phase = "build",
        map = map,
        economy = Economy.new(50, 20),
        enemies = {},
        towers = {},
        wave = {},
    })
end

local function wallCommand(id, type, col, row)
    return {
        id = id,
        type = type,
        tick = id,
        payload = {col = col, row = row},
    }
end

local function test_policy_rounds_configured_refund()
    assert(EconomyPolicy.wall.refundRate == 0.6)
    assert(EconomyPolicy.wall.rounding == "round")
    assert(EconomyPolicy.getWallRefund(5) == 3)
    assert(EconomyPolicy.calculateRefund(5, 0.5, "floor") == 2)
    assert(EconomyPolicy.calculateRefund(5, 0.5, "round") == 3)
    assert(EconomyPolicy.calculateRefund(5, 0.5, "ceil") == 3)
    print("[PASS] test_policy_rounds_configured_refund")
end

local function test_repeated_place_remove_cycle_never_increases_gold()
    local state = newState()
    local previousGold = state.economy.gold
    local previousEarned = state.economy.totalEarned
    local completedCycles = 4

    for cycle = 1, completedCycles do
        local place = PlaceWallTransaction.handle(
            state,
            wallCommand(cycle * 2 - 1, "PLACE_WALL", 1, 2)
        )
        assert(place.accepted == true)
        assert(state.map:getCellType(1, 2) == GameMap.CELL_WALL)
        assert(state.economy.gold == previousGold - 5)

        local remove = RemoveWallTransaction.handle(
            state,
            wallCommand(cycle * 2, "REMOVE_WALL", 1, 2)
        )
        assert(remove.accepted == true)
        assert(state.map:getCellType(1, 2) == GameMap.CELL_EMPTY)
        assert(remove.events[1].refund == 3)
        assert(state.economy.gold <= previousGold)
        assert(state.economy.gold == previousGold - 2)
        assert(state.economy.totalEarned == previousEarned + 3)
        assert(state.economy.totalSpent == cycle * 5)
        assert(state.revision == cycle * 2)

        previousGold = state.economy.gold
        previousEarned = state.economy.totalEarned
    end

    assert(state.economy.gold == 42)
    assert(state.economy.totalEarned == 62)
    assert(state.economy.totalSpent == 20)
    print("[PASS] test_repeated_place_remove_cycle_never_increases_gold")
end

test_policy_rounds_configured_refund()
test_repeated_place_remove_cycle_never_increases_gold()
print("\n=== All wall_refund_cycle_harness tests passed ===")
