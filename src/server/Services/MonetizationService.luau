--!strict
-- 게임패스 / 개발자 상품 구매 처리
-- 개발자 상품은 지급 + 저장이 확인된 뒤에만 PurchaseGranted 를 반환
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Monetization = require(ReplicatedStorage.Shared.Config.Monetization)
local DataService = require(script.Parent.DataService)

local MonetizationService = {}

local RECEIPT_CACHE_SIZE = 50

-- 다른 서비스가 처리하는 보상. 지급 후 되돌리기 함수를 반환, 지급할 수 없으면 nil
export type RewardHandler = (Player, DataService.PlayerData, Monetization.Reward) -> (() -> ())?
local rewardHandlers: { [string]: RewardHandler } = {}
local passPurchasedCallbacks: { (Player, string) -> () } = {}
local productGrantedCallbacks: { (Player, number) -> () } = {}
local passCache: { [number]: { [number]: boolean } } = {}

function MonetizationService.ownsPass(player: Player, passId: number): boolean
	if passId == 0 then
		return false
	end
	local userCache = passCache[player.UserId]
	if userCache and userCache[passId] ~= nil then
		return userCache[passId]
	end
	local ok, owns = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, player.UserId, passId)
	local result = ok and owns == true
	passCache[player.UserId] = passCache[player.UserId] or {}
	passCache[player.UserId][passId] = result
	return result
end

function MonetizationService.ownsPassKey(player: Player, passKey: string): boolean
	local pass = Monetization.GamePasses[passKey]
	return pass ~= nil and MonetizationService.ownsPass(player, pass.id)
end

function MonetizationService.setRewardHandler(rewardField: string, handler: RewardHandler)
	rewardHandlers[rewardField] = handler
end

function MonetizationService.onPassPurchased(callback: (Player, string) -> ())
	table.insert(passPurchasedCallbacks, callback)
end

-- 개발자 상품 지급+저장이 끝난 뒤 (예: 잡힌 상태에서 Second Breath 구매 → 바로 부활)
function MonetizationService.onProductGranted(callback: (Player, number) -> ())
	table.insert(productGrantedCallbacks, callback)
end

local function grantReward(player: Player, data: DataService.PlayerData, reward: Monetization.Reward): (() -> ())?
	if reward.bottles then
		local amount = reward.bottles
		data.bottles += amount
		return function()
			data.bottles -= amount
		end
	end
	if reward.revive then
		data.revives += 1
		return function()
			data.revives = math.max(0, data.revives - 1)
		end
	end
	for field in reward :: any do
		local handler = rewardHandlers[field]
		if handler then
			return handler(player, data, reward)
		end
	end
	return nil
end

local function processReceipt(receiptInfo): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(receiptInfo.PlayerId)
	if not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local data = DataService.get(player)
	while not data and player.Parent == Players do
		task.wait(0.5)
		data = DataService.get(player)
	end
	if not data then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local purchaseId: string = receiptInfo.PurchaseId
	if not data.processedReceipts[purchaseId] then
		local productKey, product = Monetization.findProductById(receiptInfo.ProductId)
		if not productKey or not product then
			warn(`[Monetization] 알 수 없는 상품 ID: {receiptInfo.ProductId}`)
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		local okGrant, undo = pcall(grantReward, player, data, product.reward)
		if not okGrant then
			warn(`[Monetization] 지급 중 오류: {productKey} {undo}`)
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		if not undo then
			warn(`[Monetization] 지급할 수 없는 상태: {productKey}`)
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		data.processedReceipts[purchaseId] = true
		table.insert(data.receiptOrder, purchaseId)
		while #data.receiptOrder > RECEIPT_CACHE_SIZE do
			local oldest = table.remove(data.receiptOrder, 1)
			if oldest then
				data.processedReceipts[oldest] = nil
			end
		end
		local stats = data.purchaseStats
		stats.totalRobux += (receiptInfo.CurrencySpent :: number?) or 0
		stats.purchases += 1
		if stats.firstPurchaseAt == 0 then
			stats.firstPurchaseAt = os.time()
		end
		DataService.markChanged(player)
	end

	local saved = DataService.save(player, function(savedData)
		return savedData.processedReceipts ~= nil and savedData.processedReceipts[purchaseId] == true
	end)
	if saved then
		for _, callback in productGrantedCallbacks do
			task.spawn(callback, player, receiptInfo.ProductId)
		end
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	return Enum.ProductPurchaseDecision.NotProcessedYet
end

function MonetizationService.init()
	MarketplaceService.ProcessReceipt = processReceipt

	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
		if not purchased then
			return
		end
		passCache[player.UserId] = passCache[player.UserId] or {}
		passCache[player.UserId][passId] = true
		for passKey, pass in Monetization.GamePasses do
			if pass.id == passId then
				for _, callback in passPurchasedCallbacks do
					task.spawn(callback, player, passKey)
				end
			end
		end
		DataService.markChanged(player)
	end)

	-- VIP 채팅 태그용 속성 (클라이언트가 채팅에 표시)
	DataService.onLoaded(function(player)
		player:SetAttribute("VIP", MonetizationService.ownsPassKey(player, "VIP"))
	end)
	MonetizationService.onPassPurchased(function(player, passKey)
		if passKey == "VIP" then
			player:SetAttribute("VIP", true)
		end
	end)

	DataService.addStateExtender(function(player, _data, state)
		local owned = {}
		for passKey in Monetization.GamePasses do
			owned[passKey] = MonetizationService.ownsPassKey(player, passKey)
		end
		state.ownedPasses = owned
	end)

	Players.PlayerRemoving:Connect(function(player)
		passCache[player.UserId] = nil
	end)
end

return MonetizationService
