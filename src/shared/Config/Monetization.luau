--!strict
-- 수익화 상품 설정
-- Creator Hub > 게임 > 수익화 에서 상품을 만든 뒤 id 0 을 실제 ID 로 바꾸세요.
-- price 는 상점 표시용입니다. 실제 판매가는 Creator Hub 에서 정한 값이 적용됩니다.
-- 원칙: 확률형 상품 없음, 괴물을 약하게 만들거나 즉시 탈출시키는 상품 없음

export type GamePass = {
	id: number,
	name: string,
	description: string,
	price: number,
	icon: number?,
	order: number,
}

-- 개발자 상품 보상. 지급은 서버(MonetizationService)에서만 처리
export type Reward = {
	revive: boolean?, -- 이번 판에 잡혔을 때 시작 지점에서 부활 (판당 1회)
	bottles: number?, -- 이번 판 유인 병 추가
}

export type DevProduct = {
	id: number,
	name: string,
	description: string,
	price: number,
	icon: number?,
	order: number,
	reward: Reward,
}

local Monetization = {}

Monetization.GamePasses = {
	VIP = {
		id = 0,
		name = "VIP",
		description = "3 flashlight colors, VIP chat tag, +25% coins",
		price = 199,
		order = 1,
	},
	SilentSteps = {
		id = 0,
		name = "Silent Steps",
		description = "Your footsteps are 20% quieter",
		price = 249,
		order = 2,
	},
	Lights = {
		id = 0,
		name = "Flashlight Pack",
		description = "Unlock 6 flashlight colors",
		price = 99,
		order = 3,
	},
} :: { [string]: GamePass }

Monetization.DevProducts = {
	Revive = {
		id = 0,
		name = "Second Breath",
		description = "Caught? Wake up at the start once this round",
		price = 25,
		order = 1,
		reward = { revive = true },
	},
	Lures = {
		id = 0,
		name = "Lure Bottles",
		description = "+3 bottles to throw this round",
		price = 15,
		order = 2,
		reward = { bottles = 3 },
	},
} :: { [string]: DevProduct }

function Monetization.findProductById(productId: number): (string?, DevProduct?)
	if productId == 0 then
		return nil, nil
	end
	for key, product in Monetization.DevProducts do
		if product.id == productId then
			return key, product
		end
	end
	return nil, nil
end

-- 손전등 색 (key → 색). free 는 누구나, 나머지는 패스 필요
Monetization.LightColors = {
	{ key = "Warm", color = Color3.fromRGB(255, 226, 180), pass = nil },
	{ key = "Cold", color = Color3.fromRGB(190, 220, 255), pass = "VIP" },
	{ key = "Amber", color = Color3.fromRGB(255, 176, 80), pass = "VIP" },
	{ key = "Ghost", color = Color3.fromRGB(170, 255, 210), pass = "VIP" },
	{ key = "Violet", color = Color3.fromRGB(200, 160, 255), pass = "Lights" },
	{ key = "Rose", color = Color3.fromRGB(255, 160, 190), pass = "Lights" },
	{ key = "Toxic", color = Color3.fromRGB(190, 255, 110), pass = "Lights" },
	{ key = "Ice", color = Color3.fromRGB(150, 240, 255), pass = "Lights" },
	{ key = "Sun", color = Color3.fromRGB(255, 240, 120), pass = "Lights" },
	{ key = "Blood", color = Color3.fromRGB(255, 120, 110), pass = "Lights" },
} :: { { key: string, color: Color3, pass: string? } }

return Monetization
