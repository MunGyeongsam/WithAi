local CommandResult = require("03_game.simulation.commandResult")

local UpgradeTowerTransaction = {}

local previewPlans = setmetatable({}, {__mode = "k"})

local function isFiniteNumber(value)
    return type(value) == "number"
        and value == value
        and math.abs(value) < math.huge
end

local function isInteger(value)
    return isFiniteNumber(value) and value == math.floor(value)
end

local function rejected(code)
    return {
        accepted = false,
        code = code,
    }
end

local function copyArrayReferences(array)
    local copied = {}
    for index, value in ipairs(array) do
        copied[index] = value
    end
    return copied
end

local function captureTower(tower)
    return {
        reference = tower,
        id = tower.id,
        type = tower.type,
        level = tower.level,
        damage = tower.damage,
        range = tower.range,
        fireRate = tower.fireRate,
        slow = tower.slow,
        slowDuration = tower.slowDuration,
        splash = tower.splash,
        targetAir = tower.targetAir,
        totalInvestment = tower.totalInvestment,
        cooldown = tower.cooldown,
        target = tower.target,
    }
end

local function snapshotState(state)
    local towerSnapshots = {}
    for index, tower in ipairs(state.towers) do
        towerSnapshots[index] = captureTower(tower)
    end
    return {
        revision = state.revision,
        tick = state.tick,
        phase = state.phase,
        nextEntityId = state.nextEntityId,
        map = state.map,
        economy = state.economy,
        gold = state.economy.gold,
        lives = state.economy.lives,
        totalSpent = state.economy.totalSpent,
        totalEarned = state.economy.totalEarned,
        enemies = copyArrayReferences(state.enemies),
        towers = copyArrayReferences(state.towers),
        towerSnapshots = towerSnapshots,
        wave = state.wave,
    }
end

local function sameReferences(left, right)
    if #left ~= #right then
        return false
    end
    for index, value in ipairs(left) do
        if value ~= right[index] then
            return false
        end
    end
    return true
end

local function towerMatchesSnapshot(tower, snapshot)
    return tower == snapshot.reference
        and tower.id == snapshot.id
        and tower.type == snapshot.type
        and tower.level == snapshot.level
        and tower.damage == snapshot.damage
        and tower.range == snapshot.range
        and tower.fireRate == snapshot.fireRate
        and tower.slow == snapshot.slow
        and tower.slowDuration == snapshot.slowDuration
        and tower.splash == snapshot.splash
        and tower.targetAir == snapshot.targetAir
        and tower.totalInvestment == snapshot.totalInvestment
        and tower.cooldown == snapshot.cooldown
        and tower.target == snapshot.target
end

local function matchesSnapshot(state, snapshot)
    if state.revision ~= snapshot.revision
        or state.tick ~= snapshot.tick
        or state.phase ~= snapshot.phase
        or state.nextEntityId ~= snapshot.nextEntityId
        or state.map ~= snapshot.map
        or state.economy ~= snapshot.economy
        or state.economy.gold ~= snapshot.gold
        or state.economy.lives ~= snapshot.lives
        or state.economy.totalSpent ~= snapshot.totalSpent
        or state.economy.totalEarned ~= snapshot.totalEarned
        or state.wave ~= snapshot.wave
        or not sameReferences(state.enemies, snapshot.enemies)
        or not sameReferences(state.towers, snapshot.towers) then
        return false
    end

    for index, tower in ipairs(state.towers) do
        if not towerMatchesSnapshot(tower, snapshot.towerSnapshots[index]) then
            return false
        end
    end
    return true
end

local function copyPlan(plan)
    return {
        cost = plan.cost,
        levelAfter = plan.levelAfter,
        damageAfter = plan.damageAfter,
        rangeAfter = plan.rangeAfter,
        fireRateAfter = plan.fireRateAfter,
        slowAfter = plan.slowAfter,
        slowDurationAfter = plan.slowDurationAfter,
        splashAfter = plan.splashAfter,
        targetAirAfter = plan.targetAirAfter,
    }
end

local function matchesPlan(left, right)
    return left.cost == right.cost
        and left.levelAfter == right.levelAfter
        and left.damageAfter == right.damageAfter
        and left.rangeAfter == right.rangeAfter
        and left.fireRateAfter == right.fireRateAfter
        and left.slowAfter == right.slowAfter
        and left.slowDurationAfter == right.slowDurationAfter
        and left.splashAfter == right.splashAfter
        and left.targetAirAfter == right.targetAirAfter
end

local function matchesPublicPreview(preview, expected)
    return type(preview) == "table"
        and preview.accepted == expected.accepted
        and preview.code == expected.code
        and preview.towerId == expected.towerId
        and preview.cost == expected.cost
        and preview.levelBefore == expected.levelBefore
        and preview.levelAfter == expected.levelAfter
        and preview.goldAfter == expected.goldAfter
        and preview.totalSpentAfter == expected.totalSpentAfter
        and preview.totalInvestmentBefore ==
            expected.totalInvestmentBefore
        and preview.totalInvestmentAfter ==
            expected.totalInvestmentAfter
        and preview.cooldownAfter == expected.cooldownAfter
        and preview.targetAfter == expected.targetAfter
        and matchesPlan(preview.upgrade, expected.upgrade)
end

local function assertFiniteTransactionState(state)
    assert(isFiniteNumber(state.revision), "state revision must be finite")
    assert(isFiniteNumber(state.tick), "state tick must be finite")
    assert(isInteger(state.nextEntityId) and state.nextEntityId > 0,
        "state nextEntityId must be a positive integer")
    assert(isFiniteNumber(state.economy.gold),
        "economy gold must be finite")
    assert(isFiniteNumber(state.economy.lives),
        "economy lives must be finite")
    assert(isFiniteNumber(state.economy.totalSpent),
        "economy totalSpent must be finite")
    assert(isFiniteNumber(state.economy.totalEarned),
        "economy totalEarned must be finite")
end

local function findTowerById(towers, towerId)
    for _, tower in ipairs(towers) do
        if tower.id == towerId then
            return tower
        end
    end
    return nil
end

function UpgradeTowerTransaction.preview(state, command)
    assertFiniteTransactionState(state)
    if state.phase ~= "build" and state.phase ~= "wave" then
        return rejected("INVALID_PHASE")
    end

    local payload = type(command) == "table" and command.payload or nil
    if type(payload) ~= "table"
        or not isInteger(payload.towerId)
        or payload.towerId <= 0 then
        return rejected("INVALID_COMMAND")
    end

    local tower = findTowerById(state.towers, payload.towerId)
    if not tower then
        return rejected("TARGET_NOT_FOUND")
    end
    assert(type(tower.getUpgradePlan) == "function",
        "target tower must provide getUpgradePlan")
    assert(isFiniteNumber(tower.totalInvestment)
            and tower.totalInvestment >= 0,
        "tower totalInvestment must be a finite non-negative number")

    local upgrade = tower:getUpgradePlan()
    if not upgrade then
        return rejected("MAX_LEVEL")
    end
    assert(isFiniteNumber(upgrade.cost) and upgrade.cost >= 0,
        "upgrade cost must be a finite non-negative number")

    if state.economy.gold < upgrade.cost then
        return rejected("INSUFFICIENT_GOLD")
    end

    local goldAfter = state.economy.gold - upgrade.cost
    local totalSpentAfter = state.economy.totalSpent + upgrade.cost
    local totalInvestmentAfter =
        tower.totalInvestment + upgrade.cost
    assert(isFiniteNumber(goldAfter)
            and (upgrade.cost == 0 and goldAfter == state.economy.gold
                or goldAfter < state.economy.gold),
        "gold subtraction is not representable")
    assert(isFiniteNumber(totalSpentAfter)
            and (upgrade.cost == 0
                and totalSpentAfter == state.economy.totalSpent
                or totalSpentAfter > state.economy.totalSpent),
        "totalSpent addition is not representable")
    assert(isFiniteNumber(totalInvestmentAfter)
            and (upgrade.cost == 0
                and totalInvestmentAfter == tower.totalInvestment
                or totalInvestmentAfter > tower.totalInvestment),
        "totalInvestment addition is not representable")

    local result = {
        accepted = true,
        code = "READY",
        towerId = tower.id,
        cost = upgrade.cost,
        levelBefore = tower.level,
        levelAfter = upgrade.levelAfter,
        goldAfter = goldAfter,
        totalSpentAfter = totalSpentAfter,
        totalInvestmentBefore = tower.totalInvestment,
        totalInvestmentAfter = totalInvestmentAfter,
        cooldownAfter = tower.cooldown,
        targetAfter = tower.target,
        upgrade = copyPlan(upgrade),
    }
    local public = {
        accepted = result.accepted,
        code = result.code,
        towerId = result.towerId,
        cost = result.cost,
        levelBefore = result.levelBefore,
        levelAfter = result.levelAfter,
        goldAfter = result.goldAfter,
        totalSpentAfter = result.totalSpentAfter,
        totalInvestmentBefore = result.totalInvestmentBefore,
        totalInvestmentAfter = result.totalInvestmentAfter,
        cooldownAfter = result.cooldownAfter,
        targetAfter = result.targetAfter,
        upgrade = copyPlan(result.upgrade),
    }
    previewPlans[result] = {
        state = state,
        snapshot = snapshotState(state),
        public = public,
        tower = tower,
        upgrade = copyPlan(upgrade),
        cost = upgrade.cost,
        goldAfter = goldAfter,
        totalSpentAfter = totalSpentAfter,
        totalInvestmentAfter = totalInvestmentAfter,
        consumed = false,
    }
    return result
end

function UpgradeTowerTransaction.commit(state, preview)
    local plan = previewPlans[preview]
    assert(plan ~= nil, "cannot commit an unknown preview")
    assert(plan.state == state, "preview belongs to a different state")
    assert(plan.consumed == false, "preview has already been committed")
    assert(matchesPublicPreview(preview, plan.public),
        "preview data changed after creation")
    assert(state.revision == plan.snapshot.revision,
        "preview is stale because the revision changed")
    assert(matchesSnapshot(state, plan.snapshot),
        "preview is stale because the transaction inputs changed")

    local revision = state.revision + 1
    assert(isFiniteNumber(revision) and revision == state.revision + 1
            and revision > state.revision,
        "revision increment is not representable")

    local currentUpgrade = plan.tower:getUpgradePlan()
    assert(currentUpgrade ~= nil
            and matchesPlan(currentUpgrade, plan.upgrade),
        "upgrade inputs changed after preview")
    assert(state.economy.gold >= plan.cost,
        "upgrade affordability changed after preview")
    assert(isFiniteNumber(plan.goldAfter)
            and plan.goldAfter == state.economy.gold - plan.cost,
        "upgrade gold result changed after preview")
    assert(plan.tower:upgrade(),
        "validated tower upgrade must apply")

    state.economy.gold = plan.goldAfter
    state.economy.totalSpent = plan.totalSpentAfter
    plan.tower.totalInvestment = plan.totalInvestmentAfter
    state.revision = revision
    plan.consumed = true
    return revision
end

function UpgradeTowerTransaction.handle(state, command)
    local preview = UpgradeTowerTransaction.preview(state, command)
    if not preview.accepted then
        return CommandResult.rejected(
            command.id,
            preview.code,
            state.revision
        )
    end

    local plan = previewPlans[preview]
    local revision = UpgradeTowerTransaction.commit(state, preview)
    return CommandResult.committed(command.id, revision, {
        {
            type = "TOWER_UPGRADED",
            tower = plan.tower,
            towerId = plan.tower.id,
            cost = plan.cost,
            level = plan.tower.level,
            totalInvestment = plan.tower.totalInvestment,
        },
    })
end

return UpgradeTowerTransaction
