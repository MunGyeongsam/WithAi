-- client.lua
-- Pong 네트워크 클라이언트 (lua-enet 사용)
-- 실행: love . (기본값)

local enet = require "enet"
local class = require "class"
local shared = require "shared"

local S = shared
local lg = love.graphics

-- ── 엔티티 클래스 ──────────────────────────────────────────────────────────
local Paddle = class()

function Paddle:init(x)
  self.x = x
  self.y = (S.HEIGHT - S.PADDLE_H) * 0.5
  self.w = S.PADDLE_W
  self.h = S.PADDLE_H
end

local Ball = class()

function Ball:init()
  self.x = (S.WIDTH - S.BALL_SIZE) * 0.5
  self.y = (S.HEIGHT - S.BALL_SIZE) * 0.5
  self.w = S.BALL_SIZE
  self.h = S.BALL_SIZE
  self.vx = 0
  self.vy = 0
end

-- ── 클라이언트 상태 ────────────────────────────────────────────────────────
local client = {
  host = nil,
  peer = nil,
  role = nil,        -- "LEFT" or "RIGHT"
  connected = false,
  
  -- 로컬 상태
  localPaddle = nil,
  
  -- 서버에서 받은 상태
  ball = nil,
  remotePaddle = nil,
  scoreL = 0,
  scoreR = 0,
  
  -- 입력
  inputDir = 0,
  
  -- 디버그
  statusMessage = "연결 중...",
}

-- ── 네트워크 연결 ────────────────────────────────────────────────────────────
local function connectToServer()
  client.host = enet.host_create()
  if not client.host then
    client.statusMessage = "호스트 생성 실패"
    return
  end
  
  client.peer = client.host:connect("127.0.0.1:5959", 1)
  if not client.peer then
    client.statusMessage = "서버 연결 실패"
    return
  end
  
  client.statusMessage = "서버 연결 중..."
end

-- ── 입력 처리 ──────────────────────────────────────────────────────────────
local function readInput()
  local dir = 0
  
  if client.role == "LEFT" then
    -- 왼쪽: W/S
    if love.keyboard.isDown("w") then dir = dir - 1 end
    if love.keyboard.isDown("s") then dir = dir + 1 end
  else
    -- 오른쪽: ↑/↓
    if love.keyboard.isDown("up") then dir = dir - 1 end
    if love.keyboard.isDown("down") then dir = dir + 1 end
  end
  
  return dir
end

-- ── LÖVE 콜백 ──────────────────────────────────────────────────────────────
function love.load()
  lg.setBackgroundColor(0, 0, 0)
  
  client.ball = Ball()
  client.localPaddle = Paddle(24)  -- 기본값
  client.remotePaddle = Paddle(S.WIDTH - 24 - S.PADDLE_W)
  
  connectToServer()
end

function love.update(dt)
  if not client.host then return end
  
  -- 네트워크 이벤트 처리
  local event = client.host:service(0)
  while event do
    if event.type == "connect" then
      client.statusMessage = "서버에 연결됨 (역할 대기 중)"
      client.peer = event.peer
    
    elseif event.type == "receive" then
      local data = event.data
      
      -- 역할 배정
      if data == "LEFT" then
        client.role = "LEFT"
        client.localPaddle = Paddle(24)
        client.remotePaddle = Paddle(S.WIDTH - 24 - S.PADDLE_W)
        client.statusMessage = "왼쪽 플레이어 (W/S)"
        client.connected = true
      
      elseif data == "RIGHT" then
        client.role = "RIGHT"
        client.localPaddle = Paddle(S.WIDTH - 24 - S.PADDLE_W)
        client.remotePaddle = Paddle(24)
        client.statusMessage = "오른쪽 플레이어 (↑/↓)"
        client.connected = true
      
      elseif data == "FULL" then
        client.statusMessage = "게임이 풀 상태 (다시 시도)"
        client.connected = false
      
      -- 게임 상태 수신
      else
        local state = S.decodeState(data)
        if state then
          client.ball = state.ball
          if client.role == "LEFT" then
            client.remotePaddle.y = state.right.y
          else
            client.remotePaddle.y = state.left.y
          end
          client.scoreL = state.scoreL
          client.scoreR = state.scoreR
        end
      end
    
    elseif event.type == "disconnect" then
      client.statusMessage = "서버 연결 해제"
      client.connected = false
    end
    
    event = client.host:service(0)
  end
  
  -- 입력 송신 (매 프레임)
  if client.connected and client.peer then
    client.inputDir = readInput()
    client.peer:send(S.encodeInput(client.inputDir), "unreliable")
  end
end

function love.draw()
  -- 게임 상태
  lg.setColor(1, 1, 1)
  lg.rectangle("fill", 
    client.localPaddle.x, client.localPaddle.y, 
    client.localPaddle.w, client.localPaddle.h)
  
  lg.rectangle("fill",
    client.remotePaddle.x, client.remotePaddle.y,
    client.remotePaddle.w, client.remotePaddle.h)
  
  lg.rectangle("fill",
    client.ball.x, client.ball.y,
    client.ball.w, client.ball.h)
  
  -- 점수
  lg.printf(tostring(client.scoreL), 0, 20, S.WIDTH * 0.5 - 20, "right")
  lg.printf(tostring(client.scoreR), S.WIDTH * 0.5 + 20, 20, S.WIDTH * 0.5 - 20, "left")
  
  -- 상태 메시지
  lg.setColor(0.7, 0.7, 0.7)
  lg.printf(client.statusMessage, 20, S.HEIGHT - 40, S.WIDTH - 40)
end

function love.keypressed(key)
  if key == "escape" then
    if client.peer then
      client.peer:disconnect()
    end
    if client.host then
      client.host:destroy()
    end
    love.event.quit()
  end
end
