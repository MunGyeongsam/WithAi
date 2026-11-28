local scriptDirectory = debug.getinfo(1, "S").source:match("@(.*/)") or ""
package.path = scriptDirectory .. "../../src/?.lua;" .. package.path

local CommandProcessor = require("03_game.simulation.commandProcessor")
local Economy = require("03_game.economy")
local GameState = require("03_game.simulation.gameState")
local Tower = require("03_game.tower")
local UpgradeTowerTransaction =
    require("03_game.simulation.upgradeTowerTransaction")

local function towerFingerprint(tower)
    return table.concat({
        tostring(tower.id),
        tostring(tower.type),
        tostring(tower.level),
        tostring(tower.damage),
        tostring(tower.range),
        tostring(tower.fireRate),
        tostring(tower.slow),
        tostring(tower.slowDuration),
        tostring(tower.splash),
        tostring(tower.targetAir),
        tostring(tower.totalInvestment),
        tostring(tower.cooldown),
        tostring(tower.target),
    }, ":")
end

local function fingerprint(state)
    local towers = {}
    for _, tower in ipairs(state.towers) do
        towers[#towers + 1] = towerFingerprint(tower)
    end
    return table.concat({
        tostring(state.revision),
        tostring(state.tick),
        tostring(state.nextEntityId),
        state.phase,
        tostring(state.economy.gold),
        tostring(state.economy.lives),
        tostring(state.economy.totalSpent),
        tostring(state.economy.totalEarned),
        table.concat(towers, ";"),
        tostring(#state.enemies),
        tostring(state.map),
        tostring(state.wave),
    }, "|")
end

local function newState(options)
    options = options or {}
    local tower = Tower.new(
        options.towerType or "gun",
        options.x or 100,
        options.y or 100
    )
    tower.id = options.towerId or 7
    tower.cooldown = options.cooldown or 0.75
    tower.target = options.target
    return GameState.new({
        phase = options.phase or "build",
        economy = Economy.new(options.gold or 200, 20),
        towers = {tower},
        enemies = options.enemies or {},
        map = options.map or {},
        wave = options.wave or {},
        nextEntityId = 8,
        tick = 3,
    })
end

local function command(id, towerId, tick)
    return {
        id = id,
        type = "UPGRADE_TOWER",
        tick = tick or 0,
        payload = {towerId = towerId},
    }
end

local function assertRejected(expectedCode, state, queuedCommand)
    local before = fingerprint(state)
    local processor = CommandProcessor.new(state, {
        UPGRADE_TOWER = UpgradeTowerTransaction.handle,
    })
    processor:enqueue(queuedCommand)
    local result = processor:drain()[1]

    assert(result.accepted == false)
    assert(result.code == expectedCode,
        "expected " .. expectedCode .. ", got " .. tostring(result.code))
    assert(result.revision == state.revision)
    assert(#result.events == 0)
    assert(fingerprint(state) == before)
end

local function test_preview_is_read_only_and_complete()
    local target = {id = 99}
    local state = newState({gold = 130, target = target})
    local tower = state.towers[1]
    local before = fingerprint(state)
    local preview = UpgradeTowerTransaction.preview(
        state, command(1, tower.id)
    )

    assert(preview.accepted == true)
    assert(preview.code == "READY")
    assert(preview.towerId == tower.id)
    assert(preview.cost == 40)
    assert(preview.levelBefore == 1)
    assert(preview.levelAfter == 2)
    assert(preview.goldAfter == 90)
    assert(preview.totalSpentAfter == 40)
    assert(preview.totalInvestmentBefore == 30)
    assert(preview.totalInvestmentAfter == 70)
    assert(preview.upgrade.damageAfter == 14)
    assert(preview.upgrade.rangeAfter == 110)
    assert(preview.upgrade.fireRateAfter == 3)
    assert(preview.cooldownAfter == tower.cooldown)
    assert(preview.targetAfter == target)
    assert(fingerprint(state) == before)
    print("[PASS] test_preview_is_read_only_and_complete")
end

local function test_commit_updates_upgrade_and_economy_atomically()
    local target = {id = 42}
    local state = newState({gold = 100, target = target})
    local tower = state.towers[1]
    local cooldown = tower.cooldown
    local processor = CommandProcessor.new(state, {
        UPGRADE_TOWER = UpgradeTowerTransaction.handle,
    })
    processor:enqueue(command(2, tower.id, 4))
    local result = processor:drain()[1]

    assert(result.accepted == true)
    assert(result.code == "COMMITTED")
    assert(result.revision == 1)
    assert(state.revision == 1)
    assert(state.economy.gold == 60)
    assert(state.economy.totalSpent == 40)
    assert(state.economy.totalEarned == 100)
    assert(tower.level == 2)
    assert(tower.damage == 14)
    assert(tower.range == 110)
    assert(tower.fireRate == 3)
    assert(tower.totalInvestment == 70)
    assert(tower.cooldown == cooldown)
    assert(tower.target == target)
    assert(#result.events == 1)
    assert(result.events[1].type == "TOWER_UPGRADED")
    assert(result.events[1].tower == tower)
    assert(result.events[1].towerId == tower.id)
    assert(result.events[1].cost == 40)
    print("[PASS] test_commit_updates_upgrade_and_economy_atomically")
end

local function test_rejection_priority_and_fingerprint()
    local invalidPhase = newState({phase = "victory", gold = 0})
    assertRejected(
        "INVALID_PHASE",
        invalidPhase,
        command(10, 0)
    )

    local malformed = newState()
    assertRejected("INVALID_COMMAND", malformed, {
        id = 11,
        type = "UPGRADE_TOWER",
        tick = 0,
        payload = {towerId = "7"},
    })

    local missing = newState()
    assertRejected("TARGET_NOT_FOUND", missing, command(12, 999))

    local maxLevel = newState({gold = 0})
    while maxLevel.towers[1]:canUpgrade() do
        assert(maxLevel.towers[1]:upgrade())
    end
    assertRejected("MAX_LEVEL", maxLevel, command(13, 7))

    local poor = newState({gold = 39})
    assertRejected("INSUFFICIENT_GOLD", poor, command(14, 7))
    print("[PASS] test_rejection_priority_and_fingerprint")
end

local function test_stale_consumed_and_mutated_previews_cannot_commit()
    local stale = newState()
    local preview = UpgradeTowerTransaction.preview(
        stale, command(20, 7)
    )
    stale.revision = 2
    local before = fingerprint(stale)
    local ok, message = pcall(function()
        UpgradeTowerTransaction.commit(stale, preview)
    end)
    assert(ok == false)
    assert(tostring(message):find("revision changed", 1, true) ~= nil)
    assert(fingerprint(stale) == before)

    local changed = newState()
    preview = UpgradeTowerTransaction.preview(changed, command(21, 7))
    changed.towers[1].cooldown = 2
    before = fingerprint(changed)
    ok, message = pcall(function()
        UpgradeTowerTransaction.commit(changed, preview)
    end)
    assert(ok == false)
    assert(tostring(message):find("transaction inputs changed", 1, true) ~= nil)
    assert(fingerprint(changed) == before)

    local mutated = newState()
    preview = UpgradeTowerTransaction.preview(mutated, command(22, 7))
    preview.upgrade.damageAfter = 999
    before = fingerprint(mutated)
    ok, message = pcall(function()
        UpgradeTowerTransaction.commit(mutated, preview)
    end)
    assert(ok == false)
    assert(tostring(message):find("preview data changed", 1, true) ~= nil)
    assert(fingerprint(mutated) == before)

    local consumed = newState()
    preview = UpgradeTowerTransaction.preview(consumed, command(23, 7))
    UpgradeTowerTransaction.commit(consumed, preview)
    before = fingerprint(consumed)
    ok, message = pcall(function()
        UpgradeTowerTransaction.commit(consumed, preview)
    end)
    assert(ok == false)
    assert(tostring(message):find("already been committed", 1, true) ~= nil)
    assert(fingerprint(consumed) == before)
    print("[PASS] test_stale_consumed_and_mutated_previews_cannot_commit")
end

local function test_consecutive_upgrades_and_duplicate_command_ids()
    local state = newState({gold = 200})
    local processor = CommandProcessor.new(state, {
        UPGRADE_TOWER = UpgradeTowerTransaction.handle,
    })
    local first = command(30, 7)
    local second = command(31, 7)
    processor:enqueue(first)
    processor:enqueue(second)
    local results = processor:drain()

    assert(results[1].accepted == true)
    assert(results[2].accepted == true)
    assert(state.towers[1].level == 3)
    assert(state.economy.gold == 100)
    assert(state.economy.totalSpent == 100)
    assert(state.towers[1].totalInvestment == 130)
    assert(state.revision == 2)

    local duplicateState = newState({gold = 200})
    local duplicateProcessor = CommandProcessor.new(duplicateState, {
        UPGRADE_TOWER = UpgradeTowerTransaction.handle,
    })
    duplicateProcessor:enqueue(command(40, 7))
    duplicateProcessor:enqueue(command(40, 7))
    local duplicateResults = duplicateProcessor:drain()

    assert(duplicateResults[1].accepted == true)
    assert(duplicateResults[2].accepted == false)
    assert(duplicateResults[2].code == "INVALID_COMMAND")
    assert(duplicateState.towers[1].level == 2)
    assert(duplicateState.economy.gold == 160)
    assert(duplicateState.revision == 1)
    print("[PASS] test_consecutive_upgrades_and_duplicate_command_ids")
end

local function test_unrepresentable_accounting_is_rejected_by_assertion()
    local state = newState({gold = 200})
    state.economy.totalSpent = 2 ^ 1023
    local before = fingerprint(state)
    local ok, message = pcall(function()
        UpgradeTowerTransaction.preview(state, command(50, 7))
    end)

    assert(ok == false)
    assert(tostring(message):find(
        "totalSpent addition is not representable", 1, true
    ) ~= nil)
    assert(fingerprint(state) == before)
    print("[PASS] test_unrepresentable_accounting_is_rejected_by_assertion")
end

test_preview_is_read_only_and_complete()
test_commit_updates_upgrade_and_economy_atomically()
test_rejection_priority_and_fingerprint()
test_stale_consumed_and_mutated_previews_cannot_commit()
test_consecutive_upgrades_and_duplicate_command_ids()
test_unrepresentable_accounting_is_rejected_by_assertion()
print("\n=== All upgrade_tower_transaction_harness tests passed ===")
