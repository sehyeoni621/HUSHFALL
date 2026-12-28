--!strict
-- 플레이어에게 보이는 글 전부 (한국어·영어). 새 글은 여기에 두 언어를 함께 추가한다
-- {name} 자리는 args 로 채운다. args 값이 "@키" 면 그 키의 글로 바꿔 넣는다 (예: map = "@map.Farm.name")
export type Language = "ko" | "en"
export type Args = { [string]: any }

local Locale = {}

local TEXT: { [string]: { ko: string, en: string } } = {
	-- 모드 선택 화면
	["vote.title"] = { ko = "오늘 밤, 무엇을 할까요?", en = "Choose the night" },
	["vote.modes"] = { ko = "게임 모드", en = "Game mode" },
	["vote.maps"] = { ko = "장소", en = "Location" },
	["vote.seconds"] = { ko = "{seconds}초", en = "{seconds}s" },
	["vote.mine"] = { ko = "내 선택", en = "Your pick" },
	["vote.pick"] = { ko = "선택", en = "Pick" },
	["vote.count"] = { ko = "{count}표", en = "{count} votes" },
	["vote.countOne"] = { ko = "1표", en = "1 vote" },
	["vote.hint"] = {
		ko = "모드와 장소를 하나씩 고르세요. 표가 많은 쪽으로 시작하고, 동점이면 무작위예요.",
		en = "Pick one mode and one location. Most votes wins, ties are random.",
	},
	["vote.done"] = {
		ko = "선택했어요. 시간이 끝나기 전까지 바꿀 수 있어요.",
		en = "You're set. You can change it until time runs out.",
	},
	["vote.needPlayers"] = { ko = "{count}명 더 필요해요", en = "Needs {count} more" },
	["vote.hide"] = { ko = "닫기", en = "Close" },
	["vote.summary"] = {
		ko = "{mode} · {map} · {seconds}초",
		en = "{mode} · {map} · {seconds}s",
	},
	["vote.notPicked"] = { ko = "아직 안 고름", en = "Not picked" },
	["vote.change"] = { ko = "바꾸기", en = "Change" },
	["vote.choose"] = { ko = "고르기", en = "Choose" },

	["mode.Escape.name"] = { ko = "탈출", en = "Escape" },
	["mode.Escape.goal"] = {
		ko = "퓨즈를 모아 문을 열고 함께 빠져나가세요.",
		en = "Find fuses, open the gate and get out together.",
	},
	["mode.Escape.fact1"] = { ko = "1~8명", en = "1–8 players" },
	["mode.Escape.fact2"] = { ko = "모두 한 팀", en = "Everyone co-op" },
	["mode.Escape.fact3"] = { ko = "괴물은 AI", en = "AI monster" },
	["mode.Tag.name"] = { ko = "술래잡기", en = "Hollow Tag" },
	["mode.Tag.goal"] = {
		ko = "한 명이 눈먼 괴물이 돼요. 끝까지 숨으세요.",
		en = "One player becomes the blind monster. Outlast it.",
	},
	["mode.Tag.fact1"] = { ko = "2~8명", en = "2–8 players" },
	["mode.Tag.fact2"] = { ko = "1명 대 나머지", en = "One vs. the rest" },
	["mode.Tag.fact3"] = { ko = "괴물은 플레이어", en = "Player monster" },

	["map.Factory.name"] = { ko = "폐공장", en = "Abandoned Factory" },
	["map.Factory.description"] = {
		ko = "발전기 소음과 좁은 창고 통로, 지하 탈출로가 이어지는 공장.",
		en = "Roaring generators, tight warehouse aisles and a tunnel out.",
	},
	["map.Farm.name"] = { ko = "폐농장", en = "Abandoned Farm" },
	["map.Farm.description"] = {
		ko = "키 큰 옥수수밭과 낡은 헛간. 넓지만 앞이 잘 보이지 않아요.",
		en = "Tall corn and an old barn. Wide open, but you can't see far.",
	},
	["map.monsters"] = { ko = "괴물 {count}마리", en = "Monsters: {count}" },

	["difficulty.Easy"] = { ko = "쉬움", en = "Easy" },
	["difficulty.Normal"] = { ko = "보통", en = "Normal" },
	["difficulty.Hard"] = { ko = "어려움", en = "Hard" },

	-- 판 상태
	["hud.controls"] = {
		ko = "C 웅크리기 · Shift 달리기 · F 손전등 · Q 병 던지기",
		en = "C crouch · Shift run · F light · Q throw bottle",
	},
	["hud.playing"] = { ko = "{map} · {difficulty} · {time}", en = "{map} · {difficulty} · {time}" },
	["hud.tagMonster"] = {
		ko = "당신이 할로우모예요. {count}명 남았어요. 소리로 찾으세요.",
		en = "You are the Hollowmaw. {count} left. Hunt by sound.",
	},
	["hud.tagSurvivor"] = {
		ko = "조용히 {time} 동안 버티세요. 괴물은 앞을 못 봐요.",
		en = "Stay silent. Survive {time}. It cannot see you.",
	},
	["hud.taken"] = {
		ko = "잡혔어요. 로비에서 지켜보는 중이에요.",
		en = "You were taken. Watching from the lobby.",
	},
	["hud.joinNext"] = {
		ko = "진행 중인 판이 있어요. 다음 판부터 함께해요.",
		en = "A night is in progress. You join the next one.",
	},
	["hud.gateOpen"] = { ko = "문이 열렸어요. 나가세요!", en = "The gate is OPEN. Get out." },
	["hud.fuses"] = {
		ko = "퓨즈 {inserted}/{required} · 들고 있음 {carried}",
		en = "Fuses {inserted}/{required} · carrying {carried}",
	},
	["hud.parts"] = {
		ko = "부품 {inserted}/{required} · 들고 있음 {carried}",
		en = "Parts {inserted}/{required} · carrying {carried}",
	},
	["hud.breaker"] = {
		ko = "지하 펌프실의 차단기를 내리세요.",
		en = "Pull the breaker in the pump room below.",
	},
	["hud.winch"] = {
		ko = "탈출문이 올라가는 중이에요. 버티세요!",
		en = "The gate is rising. Hold out!",
	},
	["hud.results"] = { ko = "날이 밝아와요...", en = "Dawn..." },
	["hud.waiting"] = { ko = "플레이어를 기다리는 중", en = "Waiting for players" },
	["hud.monsterHint"] = {
		ko = "앞이 보이지 않아요. 붉은 소리를 따라가 닿으면 잡아요.",
		en = "You cannot see. Follow the red sounds. Touch them.",
	},

	["noise.silent"] = { ko = "소리 없음", en = "SILENT" },
	["noise.quiet"] = { ko = "조용함", en = "QUIET" },
	["noise.audible"] = { ko = "들릴 수 있음", en = "AUDIBLE" },
	["noise.loud"] = { ko = "시끄러움!", en = "LOUD" },
	["noise.bottles"] = { ko = "병 {count}개", en = "bottles {count}" },

	-- 모바일 버튼
	["input.crouch"] = { ko = "웅크리기", en = "Crouch" },
	["input.sprint"] = { ko = "달리기", en = "Run" },
	["input.flashlight"] = { ko = "손전등", en = "Light" },
	["input.throw"] = { ko = "병", en = "Bottle" },

	-- 상호작용
	["prompt.pickup"] = { ko = "줍기", en = "Pick up" },
	["prompt.fuse"] = { ko = "퓨즈", en = "Fuse" },
	["prompt.insert"] = { ko = "퓨즈 넣기", en = "Insert fuse" },
	["prompt.generator"] = { ko = "발전기", en = "Generator" },
	["prompt.part"] = { ko = "부품", en = "Part" },
	["prompt.insertPart"] = { ko = "부품 끼우기", en = "Fit part" },
	["prompt.winch"] = { ko = "권양기", en = "Winch" },
	["prompt.pull"] = { ko = "내리기", en = "Pull" },
	["prompt.breaker"] = { ko = "차단기", en = "Breaker" },

	-- 알림
	["notify.coins"] = { ko = "코인 +{count}", en = "+{count} coins" },
	["notify.revived"] = {
		ko = "두 번째 숨... 시작 지점에서 깨어났어요.",
		en = "Second Breath... you wake up at the start.",
	},
	["notify.taken"] = { ko = "{player} 님이 잡혔어요.", en = "{player} was taken." },
	["notify.fusePicked"] = {
		ko = "퓨즈를 주웠어요. 발전기로 가져가세요.",
		en = "Fuse picked up. Bring it to the generator.",
	},
	["notify.gateOpen"] = { ko = "문이 열렸어요. 뛰세요!", en = "The gate is open. RUN." },
	["notify.fuseInserted"] = { ko = "퓨즈 {inserted}/{required}", en = "Fuse {inserted}/{required}" },
	["notify.escaped"] = { ko = "{player} 님이 탈출했어요!", en = "{player} escaped!" },
	["notify.tagStart"] = {
		ko = "{player} 님이 할로우모가 됐어요. 숨으세요. 소리 내지 마세요.",
		en = "{player} has become the Hollowmaw. Hide. Stay silent.",
	},
	["notify.escapeStart"] = {
		ko = "{map} ({difficulty}). 퓨즈 {count}개를 찾으세요. 소리 내지 마세요.",
		en = "{map} ({difficulty}). Find {count} fuses. Make no sound.",
	},
	["notify.partPicked"] = {
		ko = "부품을 주웠어요. 뒷마당 권양기로 가져가세요.",
		en = "Part picked up. Bring it to the winch in the backyard.",
	},
	["notify.partInserted"] = { ko = "부품 {inserted}/{required}", en = "Part {inserted}/{required}" },
	["notify.breaker"] = {
		ko = "전기가 들어왔어요. 지하로 가는 셔터가 열려요.",
		en = "Power is back. The shutter to the tunnels is opening.",
	},
	["notify.winch"] = {
		ko = "권양기가 돌아가요. {seconds}초 버티세요. 괴물이 와요!",
		en = "The winch is running. Hold out {seconds}s. It's coming!",
	},
	["notify.exposed"] = {
		ko = "너무 오래 숨었어요. 괴물이 알아챘어요. 나가세요!",
		en = "You hid too long. It knows. Get out!",
	},
	["notify.escapeStartFarm"] = {
		ko = "{map} ({difficulty}). 부품 {count}개를 찾으세요. 이 괴물은 앞도 봐요. 옥수수 뒤로 숨으세요.",
		en = "{map} ({difficulty}). Find {count} parts. This one can see. Hide behind the corn.",
	},
	["notify.tagNeedsPlayers"] = {
		ko = "술래잡기는 {count}명부터 할 수 있어서 탈출 모드로 시작해요.",
		en = "Hollow Tag needs {count}+ players. Playing Escape.",
	},
	["result.survivorsWin"] = {
		ko = "생존자 승리! {count}명이 버텼어요.",
		en = "Survivors win! {count} made it.",
	},
	["result.monsterWins"] = {
		ko = "할로우모가 모두를 잡았어요.",
		en = "The Hollowmaw took everyone.",
	},
	["result.escaped"] = { ko = "{map}: {count}명이 탈출했어요.", en = "{count} escaped {map}." },
	["result.timeOut"] = {
		ko = "시간이 다 됐어요. 불이 모두 꺼졌어요.",
		en = "Time ran out. The lights went dark.",
	},
	["result.nobody"] = { ko = "아무도 탈출하지 못했어요.", en = "No one escaped." },

	-- 잡혔을 때
	["caught.title"] = { ko = "잡혔어요.", en = "You were taken." },
	["caught.revive"] = {
		ko = "두 번째 숨 · 시작 지점에서 깨어나기",
		en = "Second Breath · wake up at the start",
	},
	["caught.note"] = {
		ko = "탈출 모드에서만 쓸 수 있어요. 갖고 있으면 자동으로 사용돼요.",
		en = "Escape mode only. Owned Second Breaths are used automatically.",
	},

	-- 상점
	["shop.title"] = { ko = "상점", en = "Shop" },
	["shop.stats"] = {
		ko = "코인 {coins} · 탈출 {escapes}회 · 병 {bottles}개 · 두 번째 숨 {revives}개",
		en = "Coins {coins} · Escapes {escapes} · Bottles {bottles} · Second Breath {revives}",
	},
	["shop.notOnSale"] = { ko = "아직 판매하지 않아요.", en = "Not on sale yet." },
	["shop.lights"] = { ko = "손전등 색", en = "Flashlight color" },
	["shop.VIP.name"] = { ko = "VIP", en = "VIP" },
	["shop.VIP.description"] = {
		ko = "손전등 색 3가지, VIP 채팅 표시, 코인 +25%",
		en = "3 flashlight colors, VIP chat tag, +25% coins",
	},
	["shop.SilentSteps.name"] = { ko = "조용한 발걸음", en = "Silent Steps" },
	["shop.SilentSteps.description"] = {
		ko = "내 발소리가 20% 작아져요",
		en = "Your footsteps are 20% quieter",
	},
	["shop.Lights.name"] = { ko = "손전등 색 묶음", en = "Flashlight Pack" },
	["shop.Lights.description"] = { ko = "손전등 색 6가지 사용", en = "Unlock 6 flashlight colors" },
	["shop.Revive.name"] = { ko = "두 번째 숨", en = "Second Breath" },
	["shop.Revive.description"] = {
		ko = "잡히면 이번 판에 한 번 시작 지점에서 깨어나요",
		en = "Caught? Wake up at the start once this round",
	},
	["shop.Lures.name"] = { ko = "유인 병", en = "Lure Bottles" },
	["shop.Lures.description"] = { ko = "던질 수 있는 병 +3개", en = "+3 bottles to throw" },
	["light.Warm"] = { ko = "따뜻한색", en = "Warm" },
	["light.Cold"] = { ko = "차가운색", en = "Cold" },
	["light.Amber"] = { ko = "호박색", en = "Amber" },
	["light.Ghost"] = { ko = "유령색", en = "Ghost" },
	["light.Violet"] = { ko = "보라색", en = "Violet" },
	["light.Rose"] = { ko = "장미색", en = "Rose" },
	["light.Toxic"] = { ko = "독색", en = "Toxic" },
	["light.Ice"] = { ko = "얼음색", en = "Ice" },
	["light.Sun"] = { ko = "햇빛색", en = "Sun" },
	["light.Blood"] = { ko = "핏빛", en = "Blood" },
}

function Locale.has(key: string): boolean
	return TEXT[key] ~= nil
end

function Locale.isLanguage(value: any): boolean
	return value == "ko" or value == "en"
end

-- 없는 키는 그대로 돌려준다 (번역이 빠져도 화면이 비지 않게)
function Locale.get(language: Language, key: string, args: Args?): string
	local entry = TEXT[key]
	if not entry then
		return key
	end
	local text = if language == "ko" then entry.ko else entry.en
	if not args then
		return text
	end
	local result = string.gsub(text, "{(%w+)}", function(name: string): string
		local value = args[name]
		if value == nil then
			return `\{{name}\}`
		end
		if typeof(value) == "string" and string.sub(value, 1, 1) == "@" then
			return Locale.get(language, string.sub(value, 2))
		end
		return tostring(value)
	end)
	return result
end

return Locale
