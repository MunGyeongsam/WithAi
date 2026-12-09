-- shop_view.lua  [과제 4]
-- 상점 진열대. 읽는 모델: shop, player. 상점 밖에서는 nil(숨김).

local ShopView = { title = "상점" }
ShopView.__index = ShopView

function ShopView.new()
  return setmetatable({}, ShopView)
end

function ShopView:lines(game)
  local shop = game.shop
  if not shop then
    return nil
  end
  return {
    string.format("%s (회복 +%d)  —  %d 골드", shop.item.name, shop.item.power, shop.price),
    string.format("보유 골드 %d", game.player.gold),
  }
end

return ShopView
