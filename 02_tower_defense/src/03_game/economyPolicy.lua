local MathUtils = require("02_utils.mathUtils")

local EconomyPolicy = {
    wall = {
        refundRate = 0.6,
        rounding = "round",
    },
}

local function isFiniteNumber(value)
    return type(value) == "number"
        and value == value
        and math.abs(value) < math.huge
end

function EconomyPolicy.calculateRefund(amount, refundRate, rounding)
    assert(isFiniteNumber(amount) and amount > 0,
        "refund amount must be a finite positive number")
    assert(isFiniteNumber(refundRate) and refundRate > 0 and refundRate < 1,
        "refund rate must be between 0 and 1")

    local rawRefund = amount * refundRate
    assert(isFiniteNumber(rawRefund),
        "refund multiplication is not representable")

    local refund
    if rounding == "floor" then
        refund = math.floor(rawRefund)
    elseif rounding == "round" then
        refund = MathUtils.roundHalfUp(rawRefund)
    elseif rounding == "ceil" then
        refund = math.ceil(rawRefund)
    else
        error("unsupported refund rounding: " .. tostring(rounding))
    end

    assert(refund > 0 and refund < amount,
        "rounded refund must be lower than the investment")
    return refund
end

function EconomyPolicy.getWallRefund(installationCost)
    local policy = EconomyPolicy.wall
    assert(type(policy) == "table", "wall refund policy must be a table")
    return EconomyPolicy.calculateRefund(
        installationCost,
        policy.refundRate,
        policy.rounding
    )
end

function EconomyPolicy.getTowerRefund(totalInvestment)
    local policy = EconomyPolicy.wall
    assert(type(policy) == "table", "tower refund policy must be a table")
    return EconomyPolicy.calculateRefund(
        totalInvestment,
        policy.refundRate,
        policy.rounding
    )
end

return EconomyPolicy
