# `string.find`, `string.match`, `string.gmatch` 10문제 모범 답안

> [퀴즈](04_strings_find_match_gmatch_quiz.md)를 먼저 풀어본 뒤 확인하세요.
> 출력 형식은 예시입니다. 핵심은 올바른 함수와 패턴으로 원하는 값을 얻는 것입니다.
> Lua 5.1/LuaJIT에서 실행할 수 있는 문법을 사용했습니다.

```lua
-- 1
local text = "Lua is fun"
local start_position, end_position = string.find(text, "fun", 1, true)
print(start_position ~= nil, start_position, end_position)

-- 2
local text = "player.png"
print(string.find(text, "%.png$") ~= nil)

-- 3
local text = "score = 3500"
local score = string.match(text, "%d+")
print(score)

-- 4
local text = "Email: hero@example.com"
local user_name, domain = string.match(text, "([%w%._%%+-]+)@([%w%.%-]+)")
print(user_name, domain)

-- 5
local text = "red,green,blue,yellow"
for color in string.gmatch(text, "[^,]+") do
    print(color)
end

-- 6
local text = "x=10 y=25 z=7"
for axis_name, axis_value in string.gmatch(text, "([%a_][%w_]*)=(%d+)") do
    print(axis_name, axis_value)
end

-- 7
local text = "[WARN] low hp"
local level, message = string.match(text, "^%[(%u+)%]%s+(.+)$")
print(level, message)

-- 8
local text = "items: sword(2), potion(10), key(1)"
for item_name, item_count in string.gmatch(text, "([%a_][%w_]*)%((%d+)%)") do
    print(item_name, item_count)
end

-- 9
local text = "path/to/player_idle_01.png"
local file_name, extension = string.match(text, "([^/%.]+)%.([%w]+)$")
print(file_name, extension)

-- 10
local text = [[move(player, 10) wait() attack(enemy_boss)]]
for function_name in string.gmatch(text, "([%a_][%w_]*)%s*%(") do
    print(function_name)
end
```