# `string.find`, `string.match`, `string.gmatch` 10문제 퀴즈

> 쉬운 문제부터 어려운 문제까지 순서대로 배치했습니다.
> [모범 답안](04_strings_find_match_gmatch_quiz_answers.md)은 풀이 후 확인하세요.
> 각 문제는 `text`를 Lua 코드에 복사한 뒤 `string.find`, `string.match`, `string.gmatch` 중 알맞은 함수를 골라 해결하세요.
> 정답 코드는 바로 보지 말고, 먼저 예상 출력 형태를 직접 적어본 뒤 실행해보세요.

## 기본 실행 틀

```lua
local text = "여기에 문제의 text를 넣으세요"

-- 문제에 맞게 string.find, string.match, string.gmatch를 사용하세요.
-- 필요한 경우 반환값을 변수에 담고 print로 확인하세요.
```

## 퀴즈

1. `text = "Lua is fun"`에서 `fun`이 들어 있는지 확인하고, 시작 위치와 끝 위치를 출력하세요.

2. `text = "player.png"`가 `.png`로 끝나는지 확인하세요.

3. `text = "score = 3500"`에서 숫자 `3500`만 추출하세요.

4. `text = "Email: hero@example.com"`에서 사용자명 `hero`와 도메인 `example.com`을 각각 추출하세요.

5. `text = "red,green,blue,yellow"`에서 모든 색 이름을 하나씩 출력하세요.

6. `text = "x=10 y=25 z=7"`에서 모든 좌표 이름과 값을 추출해 `x 10`, `y 25`, `z 7` 형태로 출력하세요.

7. `text = "[WARN] low hp"`에서 로그 레벨 `WARN`과 메시지 `low hp`를 분리해 추출하세요.

8. `text = "items: sword(2), potion(10), key(1)"`에서 아이템 이름과 개수를 모두 추출하세요.

9. `text = "path/to/player_idle_01.png"`에서 파일명 `player_idle_01`과 확장자 `png`를 분리해 추출하세요.

10. `text = [[move(player, 10) wait() attack(enemy_boss)]]`에서 함수 호출 이름 `move`, `wait`, `attack`을 모두 추출하세요. 단, 괄호 안 인자는 출력하지 않습니다.