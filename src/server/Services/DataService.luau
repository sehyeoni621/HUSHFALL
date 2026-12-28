--!strict
-- 플레이어 데이터 저장/불러오기 (ProfileStore: 세션 잠금 + 자동 저장) + 클라이언트 상태 동기화
-- 게시 안 된 Studio 에선 ProfileStore 가 자동으로 메모리 저장소(mock)를 써서 저장 없이 진행됨
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local ProfileStore = require(ServerScriptService.ServerPackages.ProfileStore)

export type PlayerData = {
	coins: number,
	totalEarned: number,
	rounds: number,
	escapes: number,
	survived: number,
	monsterCatches: number,
	bottles: number, -- 구매·적립한 유인 병 (판마다 기본 지급분을 먼저 씀)
	revives: number, -- Second Breath 남은 횟수 (잡히면 자동 사용)
	lightColor: string,
	language: string, -- 직접 고른 언어 ("" 이면 Roblox 계정 언어를 따름)
	purchaseStats: { totalRobux: number, firstPurchaseAt: number, purchases: number },
	processedReceipts: { [string]: boolean },
	receiptOrder: { string },
}

local DEFAULT_DATA: PlayerData = {
	coins = 0,
	totalEarned = 0,
	rounds = 0,
	escapes = 0,
	survived = 0,
	monsterCatches = 0,
	bottles = 0,
	revives = 0,
	lightColor = "Warm",
	language = "",
	purchaseStats = { totalRobux = 0, firstPurchaseAt = 0, purchases = 0 },
	processedReceipts = {},
	receiptOrder = {},
}

local playerStore = ProfileStore.New("Hushfall_v1", DEFAULT_DATA :: any)
type Profile = typeof(playerStore:StartSessionAsync("", nil :: any))

local SAVE_CONFIRM_TIMEOUT = 30

local DataService = {}
local cache: { [Player]: PlayerData } = {}
local profiles: { [Player]: Profile } = {}
local loadedCallbacks: { (Player, PlayerData) -> () } = {}
local stateExtenders: { (Player, PlayerData, { [string]: any }) -> () } = {}
local stateRemote: RemoteEvent
local pendingState: { [Player]: boolean } = {}

local function key(userId: number): string
	return `user_{userId}`
end

local function buildState(player: Player, data: PlayerData): { [string]: any }
	local state: { [string]: any } = {
		coins = data.coins,
		escapes = data.escapes,
		bottles = data.bottles,
		revives = data.revives,
		lightColor = data.lightColor,
		language = data.language,
	}
	for _, extend in stateExtenders do
		extend(player, data, state)
	end
	return state
end

local function setupLeaderstats(player: Player, data: PlayerData)
	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"
	local coins = Instance.new("NumberValue")
	coins.Name = "Coins"
	coins.Value = data.coins
	coins.Parent = leaderstats
	local escapes = Instance.new("NumberValue")
	escapes.Name = "Escapes"
	escapes.Value = data.escapes
	escapes.Parent = leaderstats
	leaderstats.Parent = player
end

function DataService.load(player: Player): PlayerData?
	local profile = playerStore:StartSessionAsync(key(player.UserId), {
		Cancel = function()
			return player.Parent ~= Players
		end,
	})
	if not profile then
		return nil
	end
	if player.Parent ~= Players then
		profile:EndSession()
		return nil
	end
	profile:AddUserId(player.UserId)
	profile:Reconcile()
	profile.OnSessionEnd:Connect(function()
		profiles[player] = nil
		cache[player] = nil
		if player.Parent == Players then
			player:Kick("Your data was loaded on another server. Please rejoin.")
		end
	end)
	if ProfileStore.DataStoreState ~= "Access" then
		warn("[DataService] DataStore 사용 불가 → 임시 데이터로 진행합니다 (저장 안 됨)")
	end

	local data = profile.Data :: PlayerData
	profiles[player] = profile
	cache[player] = data
	setupLeaderstats(player, data)
	for _, callback in loadedCallbacks do
		local ok, err = pcall(callback, player, data)
		if not ok then
			warn(`[DataService] onLoaded 오류: {err}`)
		end
	end
	DataService.markChanged(player)
	return data
end

function DataService.get(player: Player): PlayerData?
	return cache[player]
end

-- 데이터를 바꾼 뒤 호출: leaderstats·HUD 갱신 (같은 프레임 여러 번 호출은 한 번으로 묶음)
function DataService.markChanged(player: Player)
	if pendingState[player] then
		return
	end
	pendingState[player] = true
	task.defer(function()
		pendingState[player] = nil
		local data = cache[player]
		if not data or player.Parent ~= Players then
			return
		end
		local leaderstats = player:FindFirstChild("leaderstats")
		local coins = leaderstats and leaderstats:FindFirstChild("Coins")
		if coins and coins:IsA("NumberValue") then
			coins.Value = math.floor(data.coins)
		end
		local escapes = leaderstats and leaderstats:FindFirstChild("Escapes")
		if escapes and escapes:IsA("NumberValue") then
			escapes.Value = data.escapes
		end
		stateRemote:FireClient(player, buildState(player, data))
	end)
end

function DataService.addCoins(player: Player, amount: number)
	local data = cache[player]
	if not data or amount <= 0 then
		return
	end
	data.coins += amount
	data.totalEarned += amount
	DataService.markChanged(player)
end

-- 코인 차감. 부족하면 false
function DataService.spend(player: Player, amount: number): boolean
	local data = cache[player]
	if not data or amount < 0 or data.coins < amount then
		return false
	end
	data.coins -= amount
	DataService.markChanged(player)
	return true
end

function DataService.addStateExtender(extend: (Player, PlayerData, { [string]: any }) -> ())
	table.insert(stateExtenders, extend)
end

-- 데이터가 처음 로드됐을 때
function DataService.onLoaded(callback: (Player, PlayerData) -> ())
	table.insert(loadedCallbacks, callback)
end

-- 지금 저장하고 끝날 때까지 기다림. isSaved 가 있으면 저장본이 조건을 만족할 때까지 재시도
function DataService.save(player: Player, isSaved: ((PlayerData) -> boolean)?): boolean
	local profile = profiles[player]
	if not profile then
		return false
	end
	local deadline = os.clock() + SAVE_CONFIRM_TIMEOUT
	while profile:IsActive() and os.clock() < deadline do
		local saved = false
		local connection = profile.OnAfterSave:Connect(function()
			saved = true
		end)
		profile:Save()
		while not saved and profile:IsActive() and os.clock() < deadline do
			task.wait(0.1)
		end
		connection:Disconnect()
		if saved and (not isSaved or isSaved(profile.LastSavedData :: any)) then
			return true
		end
		task.wait(2)
	end
	return false
end

function DataService.init()
	stateRemote = Remotes.event("State")
	Remotes.event("RequestState").OnServerEvent:Connect(function(player)
		local data = cache[player]
		if data then
			stateRemote:FireClient(player, buildState(player, data))
		end
	end)

	Remotes.event("SetLanguage").OnServerEvent:Connect(function(player, language)
		local data = cache[player]
		if data and Locale.isLanguage(language) then
			data.language = language
		end
	end)

	local function onPlayerAdded(player: Player)
		if not DataService.load(player) then
			player:Kick("Failed to load your data. Please rejoin in a moment.")
		end
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end

	Players.PlayerRemoving:Connect(function(player)
		local profile = profiles[player]
		profiles[player] = nil
		cache[player] = nil
		pendingState[player] = nil
		if profile then
			profile:EndSession()
		end
	end)
end

return DataService
