-- test_enet.lua
-- lua-enet 설치 여부 확인
local success, enet = pcall(require, "enet")

if success then
  print("✅ lua-enet이 설치되어 있습니다!")
  print("모듈:", enet)
else
  print("❌ lua-enet을 찾을 수 없습니다")
  print("에러:", enet)
end
