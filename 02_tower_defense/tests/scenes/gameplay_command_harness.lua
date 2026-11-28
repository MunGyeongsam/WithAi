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

local function eventType(result)
    return result.events[1] and result.events[1].type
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
    enemy.id = 1
    scene.gameState.nextEntityId = 2
    assert(enemy.x == x and enemy.y == y)
    scene.enemies[#scene.enemies + 1] = enemy

    tapScene(scene, 270, 210)
    scene:update(1 / 60)

    assert(scene.map:getCellType(5, 4) == scene.map.CELL_WALL)
    assert(enemy._pendingPath ~= nil)
    assert(enemy.x == x)
    assert(enemy.y > y)
    print("[PASS] test_rerouted_enemy_moves_after_wall_commit")
    return true
end

local function test_tower_command_commits_once_and_tracks_created_entity()
    local scene = GameplayScene.new(540, 960, 1)
    scene:selectTowerType("slow")
    tapScene(scene, 30, 90)

    assert(scene.commandProcessor:pendingCount() == 1)
    assert(scene.map:getCellType(1, 2) == scene.map.CELL_EMPTY)
    assert(#scene.towers == 0)

    scene:update(1 / 60)

    assert(scene.commandProcessor:pendingCount() == 0)
    assert(scene.map:getCellType(1, 2) == scene.map.CELL_TOWER)
    assert(#scene.towers == 1)
    assert(scene.towers[1].type == "slow")
    assert(scene.towers[1].id == 1)
    assert(scene.economy:getGold() == 100)
    assert(scene.gameState.revision == 1)
    assert(eventType(scene.commandResults[1]) == "TOWER_PLACED")
    assert(scene.commandResults[1].events[1].tower == scene.towers[1])

    scene:update(1 / 60)

    assert(#scene.towers == 1)
    assert(scene.gameState.revision == 1)
    print("[PASS] test_tower_command_commits_once_and_tracks_created_entity")
end

local function test_same_tap_snapshot_enqueues_only_one_command()
    local scene = GameplayScene.new(540, 960, 1)
    local snapshot = {
        tapped = true,
        tapX = 30,
        tapY = 90,
    }
    scene:selectTowerType("gun")

    scene:setInputSnapshot(snapshot)
    scene:setInputSnapshot(snapshot)

    assert(scene.commandProcessor:pendingCount() == 1)
    scene:update(1 / 60)
    assert(#scene.towers == 1)
    assert(scene.gameState.revision == 1)
    print("[PASS] test_same_tap_snapshot_enqueues_only_one_command")
end

local function test_tower_reroute_and_attack_precede_enemy_movement()
    local scene = GameplayScene.new(540, 960, 1)
    local _, entryY = scene.map:cellToPixel(5, 1)
    local path = scene.map:getPathPixels()
    local enemy = Enemy.new("normal", path, path[1], path[#path])
    enemy.id = 1
    scene.gameState.nextEntityId = 2
    scene.enemies[#scene.enemies + 1] = enemy
    scene:selectTowerType("gun")

    tapScene(scene, 210, 90)
    scene:update(1 / 60)

    assert(scene.map:getCellType(4, 2) == scene.map.CELL_TOWER)
    assert(enemy.hp == 32)
    assert(enemy.waypoints)
    assert(enemy.y >= entryY)
    assert(eventType(scene.commandResults[1]) == "TOWER_PLACED")
    print("[PASS] test_tower_reroute_and_attack_precede_enemy_movement")
end

local function test_rejected_tower_command_preserves_scene_state()
    local scene = GameplayScene.new(540, 960, 1)
    assert(scene.economy:spend(121))
    scene:selectTowerType("gun")
    local before = fingerprint(scene)

    tapScene(scene, 30, 90)
    scene:update(1 / 60)

    assert(scene.commandResults[1].accepted == false)
    assert(scene.commandResults[1].code == "INSUFFICIENT_GOLD")
    assert(fingerprint(scene) == before)
    print("[PASS] test_rejected_tower_command_preserves_scene_state")
end

local function test_wave_spawned_enemy_receives_stable_id()
    local scene = GameplayScene.new(540, 960, 1)
    scene:startWave()
    scene:update(1 / 60)

    assert(#scene.enemies == 1)
    assert(scene.enemies[1].id == 1)
    assert(scene.gameState.nextEntityId == 2)
    print("[PASS] test_wave_spawned_enemy_receives_stable_id")
end

local function test_upgrade_tower_handler_is_registered()
    local scene = GameplayScene.new(540, 960, 1)
    scene:selectTowerType("gun")
    tapScene(scene, 30, 90)
    scene:update(1 / 60)
    local tower = scene.towers[1]
    local cooldown = tower.cooldown
    scene.commandProcessor:enqueue({
        id = 100,
        type = "UPGRADE_TOWER",
        tick = scene.gameState.tick,
        payload = {towerId = tower.id},
    })

    scene:update(1 / 60)

    assert(scene.commandResults[1].accepted == true)
    assert(eventType(scene.commandResults[1]) == "TOWER_UPGRADED")
    assert(tower.level == 2)
    assert(tower.totalInvestment == 70)
    assert(tower.cooldown <= cooldown)
    assert(scene.economy.gold == 80)
    assert(scene.gameState.revision == 2)
    print("[PASS] test_upgrade_tower_handler_is_registered")
end

local function test_sell_tower_handler_is_registered()
    local scene = GameplayScene.new(540, 960, 1)
    scene:selectTowerType("gun")
    tapScene(scene, 30, 90)
    scene:update(1 / 60)
    local tower = scene.towers[1]

    scene.commandProcessor:enqueue({
        id = 101,
        type = "SELL_TOWER",
        tick = scene.gameState.tick,
        payload = {towerId = tower.id},
    })
    scene:update(1 / 60)

    assert(scene.commandResults[1].accepted == true)
    assert(eventType(scene.commandResults[1]) == "TOWER_SOLD")
    assert(#scene.towers == 0)
    assert(scene.map:getCellType(1, 2) == scene.map.CELL_EMPTY)
    assert(scene.economy.gold == 138)
    assert(scene.economy.totalEarned == 168)
    assert(scene.gameState.revision == 2)
    print("[PASS] test_sell_tower_handler_is_registered")
end

test_wall_command_commits_once_before_simulation()
test_rejected_wall_command_preserves_scene_state()
test_rerouted_enemy_moves_after_wall_commit()
test_tower_command_commits_once_and_tracks_created_entity()
test_same_tap_snapshot_enqueues_only_one_command()
test_tower_reroute_and_attack_precede_enemy_movement()
test_rejected_tower_command_preserves_scene_state()
test_wave_spawned_enemy_receives_stable_id()
test_upgrade_tower_handler_is_registered()
test_sell_tower_handler_is_registered()
print("\n=== All gameplay_command_harness tests passed ===")
