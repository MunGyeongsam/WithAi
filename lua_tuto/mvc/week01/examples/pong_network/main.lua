-- main.lua
-- 네트워크 Pong - 서버/클라이언트 자동 선택
-- 실행: love . --server (서버 모드)
-- 실행: love . (클라이언트 모드)

if arg[1] == "--server" then
  require("server")
else
  require("client")
end
