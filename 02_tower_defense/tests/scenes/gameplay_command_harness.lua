local scriptDirectory = debug.getinfo(1, "S").source:match("@(.*/)") or ""
package.path = scriptDirectory .. "../../src/?.lua;" .. package.path

local Enemy = require("03_game.enemy")
local GameplayScene = require("03_game.scenes.gameplayScene")

local function tapScene(scene, x, y)
    scene:setInputSnapshot({
        tapped = true,
        tapX = x,
        tapY = y,
    })
end

local function fingerprint(scene)
    local values = {
        scene.state,
        tostring(scene.economy.gold),
        tostring(scene.economy.totalSpent),
        tostring(scene.gameState.revision),
        tostring(#scene.enemies),
        tostring(#scene.towers),
    }
    for row = 1, scene.map.rows do
        for col = 1, scene.map.cols do
            values[#values + 1] =
                tostring(scene.map.grid[row][col])
        end
    end
    return table.concat(values, "|")
end

local function test_wall_command_commits_once_before_simulation()
    local scene = GameplayScene.new(540, 960, 1)
    tapScene(scene, 270, 390)

    assert(scene.commandProcessor:pendingCount() == 1)
    assert(scene.map:getCellType(5, 7) == scene.map.CELL_EMPTY)
    assert(scene.gameState.revision == 0)

    scene:update(1 / 60)

    assert(scene.commandProcessor:pendingCount() == 0)
    assert(scene.map:getCellType(5, 7) == scene.map.CELL_WALL)
    assert(scene.economy:getGold() == 145)
    assert(scene.gameState.revision == 1)
    assert(#scene.commandResults == 1)
    assert(scene.commandResults[1].accepted == true)
    print("[PASS] test_wall_command_commits_once_before_simulation")
    return true
end

local function test_rejected_wall_command_preserves_scene_state()
    local scene = GameplayScene.new(540, 960, 1)
    tapScene(scene, 270, 390)
    scene:update(1 / 60)
    local before = fingerprint(scene)

    tapScene(scene, 270, 390)
    scene:update(1 / 60)

    assert(scene.commandResults[1].accepted == false)
    assert(scene.commandResults[1].code == "CELL_OCCUPIED")
    assert(fingerprint(scene) == before)
    print("[PASS] test_rejected_wall_command_preserves_scene_state")
    return true
end

local function test_rerouted_enemy_moves_after_wall_commit()
    local scene = GameplayScene.new(540, 960, 1)
    local x, y = scene.map:cellToPixel(5, 1)
    local path = scene.map:getPathPixels()
    local enemy = Enemy.new("normal", path, path[1], path[#path])
    assert(enemy.x == x and enemy.y == y)
    scene.enemies[#scene.enemies + 1] = enemy

    tapScene(scene, 270, 210)
    scene:update(1 / 60)

    assert(scene.map:getCellType(5, 4) == scene.map.CELL_WALL)
    assert(enemy.waypoints == scene.map:getPathPixels()
        or #enemy.waypoints == #scene.map:getPathPixels())
    assert(enemy.y > y)
    print("[PASS] test_rerouted_enemy_moves_after_wall_commit")
    return true
end

test_wall_command_commits_once_before_simulation()
test_rejected_wall_command_preserves_scene_state()
test_rerouted_enemy_moves_after_wall_commit()
print("\n=== All gameplay_command_harness tests passed ===")
