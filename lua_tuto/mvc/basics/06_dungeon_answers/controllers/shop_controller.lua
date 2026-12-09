-- shop_controller.lua  [과제 4]
-- 상점 모드 입력 담당. 가격·골드 판단은 Model(GameModel:buy)이 한다.

local ShopController = {}
ShopController.__index = ShopController

function ShopController.new()
  return setmetatable({}, ShopController)
end

function ShopController:handle(game, input)
  if input == "b" then
    return game:buy()
  elseif input == "l" then
    return game:leaveShop()
  end
  return false, "상점에서는 b / l 만 쓸 수 있습니다"
end

return ShopController
