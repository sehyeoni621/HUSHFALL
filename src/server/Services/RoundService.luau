--!strict
-- 판 진행: 로비 투표(맵·모드) → 판 시작 → 종료 조건 → 보상 → 로비
-- 탈출(Escape): 퓨즈를 모아 발전기에 넣고 열린 탈출문으로 나가기 (AI 괴물)
-- 술래잡기(Tag): 무작위 1명이 괴물, 제한 시간 동안 살아남기
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Maps = require(ReplicatedStorage.Shared.Config.Maps)
local Monetization = require(ReplicatedStorage.Shared.Config.Monetization)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local DataService = require(script.Parent.DataService)
local MonetizationService = require(script.Parent.MonetizationService)
local MonsterService = require(script.Parent.MonsterService)
local NoiseService = require(script.Parent.NoiseService)
local TagService = require(script.Parent.TagService)
local WorldService = require(script.Parent.WorldService)

local RoundService = {}

type Round = {
	map: WorldService.MapInfo,
	mode: string,
	endsAt: number,
	participants: { [Player]: boolean },
	fusesInserted: number,
	carried: { [Player]: number },
	pickups: { Instance },
	gateOpen: boolean,
	escaped: { [Player]: boolean },
	caught: { [Player]: boolean },
	monsterCatches: number,
	monsterPlayer: Player?,
	sceneUntil: number, -- 잡아먹는 장면이 끝나는 시각 (그 전엔 판을 끝내지 않는다)
}

local phase = "Waiting"
local phaseEndsAt = 0
local votes: { [Player]: { map: string?, mode: string? } } = {}
local round: Round? = nil
local roundRemote: RemoteEvent
local notifyRemote: RemoteEvent
local effectRemote: RemoteEvent

-- key 는 Shared/Locale 의 항목 이름. 번역은 받는 쪽 화면에서 한다
local function notify(player: Player?, key: string, args: Locale.Args?, color: Color3?)
	if player then
		notifyRemote:FireClient(player, key, args, color)
	else
		notifyRemote:FireAllClients(key, args, color)
	end
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function teleport(player: Player, cframe: CFrame)
	local character = player.Character
	if character then
		local root = character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			root.Anchored = false -- 잡아먹히는 동안 고정해 둔 몸을 푼다
		end
		character:PivotTo(cframe)
	end
end

local function tally(field: string, options: { string }): string
	local counts: { [string]: number } = {}
	for _, vote in votes do
		local value = (vote :: any)[field]
		if value then
			counts[value] = (counts[value] or 0) + 1
		end
	end
	local best, bestCount = {}, -1
	for _, option in options do
		local count = counts[option] or 0
		if count > bestCount then
			best, bestCount = { option }, count
		elseif count == bestCount then
			table.insert(best, option)
		end
	end
	return best[math.random(1, #best)]
end

-- 투표 현황: "map:키"·"mode:키" → 투표한 사람들의 UserId
local function voters(): { [string]: { number } }
	local result: { [string]: { number } } = {}
	for player, vote in votes do
		for field, value in vote :: { [string]: string } do
			local id = `{field}:{value}`
			result[id] = result[id] or {}
			table.insert(result[id], player.UserId)
		end
	end
	return result
end

-- 클라이언트 HUD 용 상태 (플레이어별 역할·퓨즈 포함)
local function publish(player: Player?)
	local currentVoters = if phase == "Intermission" then voters() else nil
	local function build(target: Player): { [string]: any }
		local state: { [string]: any } = {
			phase = phase,
			timeLeft = math.max(0, math.floor(phaseEndsAt - os.clock())),
			role = target:GetAttribute("Role") or "Lobby",
			vote = votes[target],
			voters = currentVoters,
		}
		local r = round
		if r then
			state.map = r.map.key
			state.difficulty = r.map.config.difficulty
			state.mode = r.mode
			state.fusesInserted = r.fusesInserted
			state.fusesRequired = r.map.config.fusesRequired
			state.carried = r.carried[target] or 0
			state.gateOpen = r.gateOpen
			local alive = 0
			for p in r.participants do
				if p:GetAttribute("Role") == "Survivor" then
					alive += 1
				end
			end
			state.alive = alive
		end
		return state
	end
	if player then
		roundRemote:FireClient(player, build(player))
	else
		for _, p in Players:GetPlayers() do
			roundRemote:FireClient(p, build(p))
		end
	end
end

local function setRole(player: Player, role: string)
	player:SetAttribute("Role", role)
	NoiseService.setTracked(player, role == "Survivor")
end

local function sendToLobby(player: Player)
	setRole(player, "Lobby")
	teleport(player, WorldService.lobbySpawn() + Vector3.new(math.random(-8, 8), 0, math.random(-8, 8)))
end

local function reward(player: Player, coins: number)
	if coins <= 0 then
		return
	end
	if MonetizationService.ownsPassKey(player, "VIP") then
		coins = math.floor(coins * 1.25)
	end
	DataService.addCoins(player, coins)
	notify(player, "notify.coins", { count = coins }, Color3.fromRGB(255, 214, 120))
end

-- 잡힌 플레이어: Second Breath 가 남아 있으면 시작 지점에서 부활
local function tryRevive(player: Player): boolean
	local r = round
	local data = DataService.get(player)
	if not r or r.mode ~= "Escape" or phase ~= "Playing" or not data or data.revives <= 0 then
		return false
	end
	if not r.participants[player] or player:GetAttribute("Role") ~= "Out" then
		return false
	end
	data.revives -= 1
	DataService.markChanged(player)
	r.caught[player] = nil
	setRole(player, "Survivor")
	teleport(player, r.map.spawn)
	notify(player, "notify.revived", nil, Color3.fromRGB(170, 230, 255))
	publish(player)
	return true
end

local function onCaught(player: Player, monster: Model?)
	local r = round
	if not r or player:GetAttribute("Role") ~= "Survivor" then
		return
	end
	r.caught[player] = true
	-- 들고 있던 퓨즈는 그 자리에 떨어진다 (다른 사람이 주울 수 있게)
	local carried = r.carried[player] or 0
	r.carried[player] = 0
	local root = rootOf(player)
	if carried > 0 and root then
		for _ = 1, carried do
			RoundService.spawnFuse(r, root.Position + Vector3.new(math.random(-3, 3), 0, math.random(-3, 3)))
		end
	end
	setRole(player, "Out")
	if monster and root then
		r.sceneUntil = os.clock() + Game.CatchScene.length
		root.Anchored = true
		effectRemote:FireAllClients("Caught", root.Position, player, monster)
	else
		effectRemote:FireClient(player, "Caught", if root then root.Position else Vector3.zero, player, nil)
	end
	notify(nil, "notify.taken", { player = player.DisplayName }, Color3.fromRGB(255, 110, 100))
	task.delay(Game.CatchScene.length, function()
		if player:GetAttribute("Role") == "Out" and not tryRevive(player) then
			teleport(player, WorldService.lobbySpawn())
		end
	end)
	publish(nil)
end

function RoundService.spawnFuse(r: Round, position: Vector3)
	local fuse = Instance.new("Part")
	fuse.Name = "Fuse"
	fuse.Size = Vector3.new(0.8, 1.6, 0.8)
	fuse.Color = Color3.fromRGB(200, 170, 90)
	fuse.Material = Enum.Material.Metal
	fuse.Anchored = true
	fuse.CanCollide = false
	fuse.CFrame = CFrame.new(position.X, r.map.floorY + 1, position.Z) * CFrame.Angles(0, 0, math.rad(80))
	local glow = Instance.new("PointLight")
	glow.Range = 6
	glow.Brightness = 0.6
	glow.Color = Color3.fromRGB(255, 200, 120)
	glow.Parent = fuse
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Pick up"
	prompt.ObjectText = "Fuse"
	prompt:SetAttribute("ActionKey", "prompt.pickup")
	prompt:SetAttribute("ObjectKey", "prompt.fuse")
	prompt.HoldDuration = 0.6
	prompt.MaxActivationDistance = 8
	prompt.RequiresLineOfSight = false
	prompt.Parent = fuse
	prompt.Triggered:Connect(function(player)
		if round ~= r or player:GetAttribute("Role") ~= "Survivor" or fuse.Parent == nil then
			return
		end
		fuse:Destroy()
		r.carried[player] = (r.carried[player] or 0) + 1
		NoiseService.emit({ position = position, loudness = Game.Noise.pickup, source = player, kind = "pickup" })
		effectRemote:FireClient(player, "FusePickup", position)
		notify(player, "notify.fusePicked", nil, Color3.fromRGB(255, 214, 120))
		publish(nil)
	end)
	fuse.Parent = r.map.folder
	table.insert(r.pickups, fuse)
end

local function openGate(r: Round)
	r.gateOpen = true
	r.map.gate.Transparency = 0.85
	r.map.gate.CanCollide = false
	local light = r.map.exitZone:FindFirstChildOfClass("PointLight")
	if light then
		light.Brightness = 2
	end
	-- 문이 열리는 소리는 맵 전체에 들린다
	NoiseService.emit({ position = r.map.gate.Position, loudness = 400, source = nil, kind = "gate" })
	effectRemote:FireAllClients("GateOpen", r.map.gate.Position)
	notify(nil, "notify.gateOpen", nil, Color3.fromRGB(200, 230, 255))
end

local function setupEscape(r: Round)
	local spots = table.clone(r.map.fuseSpots)
	for _ = 1, math.min(r.map.config.fusesSpawned, #spots) do
		local spot = table.remove(spots, math.random(1, #spots)) :: Vector3
		RoundService.spawnFuse(r, spot)
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "InsertPrompt"
	prompt.ActionText = "Insert fuse"
	prompt.ObjectText = "Generator"
	prompt:SetAttribute("ActionKey", "prompt.insert")
	prompt:SetAttribute("ObjectKey", "prompt.generator")
	prompt.HoldDuration = 1.2
	prompt.MaxActivationDistance = 9
	prompt.RequiresLineOfSight = false
	prompt.Parent = r.map.generator
	table.insert(r.pickups, prompt)
	prompt.Triggered:Connect(function(player)
		local carried = r.carried[player] or 0
		if round ~= r or player:GetAttribute("Role") ~= "Survivor" or carried <= 0 or r.gateOpen then
			return
		end
		r.carried[player] = 0
		r.fusesInserted += carried
		reward(player, Game.Reward.fuse * carried)
		NoiseService.emit({
			position = r.map.generator.Position,
			loudness = Game.Noise.door,
			source = player,
			kind = "insert",
		})
		effectRemote:FireAllClients("FuseInsert", r.map.generator.Position)
		notify(
			nil,
			"notify.fuseInserted",
			{ inserted = r.fusesInserted, required = r.map.config.fusesRequired },
			Color3.fromRGB(255, 214, 120)
		)
		if r.fusesInserted >= r.map.config.fusesRequired then
			openGate(r)
		end
		publish(nil)
	end)

	local touch = r.map.exitZone.Touched:Connect(function(hit)
		if round ~= r or not r.gateOpen then
			return
		end
		local player = hit.Parent and Players:GetPlayerFromCharacter(hit.Parent :: Model)
		if player and player:GetAttribute("Role") == "Survivor" then
			r.escaped[player] = true
			setRole(player, "Escaped")
			reward(player, Game.Reward.escape)
			local data = DataService.get(player)
			if data then
				data.escapes += 1
				DataService.markChanged(player)
			end
			notify(nil, "notify.escaped", { player = player.DisplayName }, Color3.fromRGB(170, 230, 255))
			teleport(player, WorldService.lobbySpawn())
			publish(nil)
		end
	end)
	table.insert(r.pickups, touch :: any)

	task.delay(5, function()
		if round == r then
			MonsterService.spawn(r.map, r.map.config.monsterCount, function(player, monster)
				onCaught(player, monster)
			end)
		end
	end)
end

local function startRound(mapKey: string, mode: string)
	local map = WorldService.getMap(mapKey)
	local r: Round = {
		map = map,
		mode = mode,
		endsAt = 0,
		participants = {},
		fusesInserted = 0,
		carried = {},
		pickups = {},
		gateOpen = false,
		escaped = {},
		caught = {},
		monsterCatches = 0,
		monsterPlayer = nil,
		sceneUntil = 0,
	}
	round = r
	map.gate.Transparency = 0
	map.gate.CanCollide = true
	local exitLight = map.exitZone:FindFirstChildOfClass("PointLight")
	if exitLight then
		exitLight.Brightness = 0
	end
	WorldService.applyLighting(map.config)

	local players = {}
	for _, player in Players:GetPlayers() do
		if rootOf(player) then
			table.insert(players, player)
			r.participants[player] = true
		end
	end
	for i, player in players do
		setRole(player, "Survivor")
		local offset = Vector3.new(((i - 1) % 4) * 3 - 4.5, 0, math.floor((i - 1) / 4) * 3)
		teleport(player, r.map.spawn + offset)
		local data = DataService.get(player)
		if data then
			data.rounds += 1
		end
	end

	if mode == "Tag" then
		local roundTime = Game.Tag.roundTime + Game.Tag.monsterBlindTime
		phaseEndsAt = os.clock() + roundTime
		r.monsterPlayer = TagService.start(players, function(victim, monster)
			r.monsterCatches += 1
			onCaught(victim, monster)
		end)
		local monster = r.monsterPlayer :: Player
		NoiseService.setTracked(monster, false)
		notify(nil, "notify.tagStart", { player = monster.DisplayName }, Color3.fromRGB(255, 110, 100))
	else
		phaseEndsAt = os.clock() + map.config.roundTime
		setupEscape(r)
		notify(nil, "notify.escapeStart", {
			map = `@map.{map.key}.name`,
			difficulty = `@difficulty.{map.config.difficulty}`,
			count = map.config.fusesRequired,
		}, Color3.fromRGB(230, 220, 210))
	end
	r.endsAt = phaseEndsAt
	phase = "Playing"
	publish(nil)
end

local function survivorsLeft(r: Round): number
	local count = 0
	for player in r.participants do
		if player.Parent == Players and player:GetAttribute("Role") == "Survivor" then
			count += 1
		end
	end
	return count
end

local function endRound(reason: string)
	local r = round
	if not r then
		return
	end
	phase = "Results"
	phaseEndsAt = os.clock() + Game.RESULT_TIME
	MonsterService.clear()

	local title: string
	local titleArgs: Locale.Args? = nil
	if r.mode == "Tag" then
		local survivors = survivorsLeft(r)
		local monster = r.monsterPlayer
		if survivors > 0 then
			title = "result.survivorsWin"
			titleArgs = { count = survivors }
			for player in r.participants do
				if player.Parent == Players and player:GetAttribute("Role") == "Survivor" then
					reward(player, Game.Reward.survive)
					local data = DataService.get(player)
					if data then
						data.survived += 1
					end
				end
			end
		else
			title = "result.monsterWins"
		end
		if monster and monster.Parent == Players then
			reward(monster, r.monsterCatches * Game.Reward.tagMonsterPerCatch)
			local data = DataService.get(monster)
			if data then
				data.monsterCatches += r.monsterCatches
			end
		end
		TagService.stop()
	else
		local escapedCount = 0
		for _ in r.escaped do
			escapedCount += 1
		end
		if escapedCount > 0 then
			title = "result.escaped"
			titleArgs = { count = escapedCount, map = `@map.{r.map.key}.name` }
		elseif reason == "time" then
			title = "result.timeOut"
		else
			title = "result.nobody"
		end
	end

	for _, item in r.pickups do
		if typeof(item) == "RBXScriptConnection" then
			(item :: any):Disconnect()
		elseif typeof(item) == "Instance" then
			item:Destroy()
		end
	end
	r.map.gate.Transparency = 0
	r.map.gate.CanCollide = true
	for player in r.participants do
		if player.Parent == Players then
			sendToLobby(player)
			DataService.markChanged(player)
		end
	end
	round = nil
	WorldService.applyLighting(nil)
	notify(nil, title, titleArgs, Color3.fromRGB(230, 220, 210))
	effectRemote:FireAllClients("RoundEnd", Vector3.zero)
	publish(nil)
end

function RoundService.init()
	roundRemote = Remotes.event("Round")
	notifyRemote = Remotes.event("Notify")
	effectRemote = Remotes.event("Effect")

	Remotes.event("Vote").OnServerEvent:Connect(function(player, field, value)
		if phase ~= "Intermission" or typeof(value) ~= "string" then
			return
		end
		local vote: { map: string?, mode: string? } = votes[player] or { map = nil, mode = nil }
		if field == "map" and Maps.List[value] then
			vote.map = value
		elseif field == "mode" and Maps.MODES[value] then
			vote.mode = value
		else
			return
		end
		votes[player] = vote
		publish(player)
	end)
	Remotes.event("RequestRound").OnServerEvent:Connect(function(player)
		publish(player)
	end)

	MonetizationService.onProductGranted(function(player, productId)
		local key = Monetization.findProductById(productId)
		if key == "Revive" and player:GetAttribute("Role") == "Out" then
			tryRevive(player)
		end
	end)

	Players.PlayerAdded:Connect(function(player)
		player:SetAttribute("Role", "Lobby")
		player.CharacterAdded:Connect(function()
			-- 판 도중 들어오거나 리셋한 플레이어는 로비에서 관전
			task.defer(function()
				local role = player:GetAttribute("Role")
				if role ~= "Survivor" and role ~= "Monster" then
					sendToLobby(player)
				elseif round and role == "Survivor" then
					-- 판 중에 리셋하면 탈락 처리 (리셋으로 괴물을 피하는 것 방지)
					onCaught(player)
				end
			end)
		end)
	end)
	Players.PlayerRemoving:Connect(function(player)
		votes[player] = nil
		local r = round
		if r then
			r.participants[player] = nil
			r.carried[player] = nil
		end
	end)

	local mapKeys = {}
	for mapKey in Maps.List do
		table.insert(mapKeys, mapKey)
	end

	-- 메인 루프
	task.spawn(function()
		while true do
			if phase == "Waiting" or phase == "Results" then
				if os.clock() >= phaseEndsAt and #Players:GetPlayers() >= Game.MIN_PLAYERS then
					phase = "Intermission"
					phaseEndsAt = os.clock() + Game.INTERMISSION
					table.clear(votes)
					publish(nil)
				end
			elseif phase == "Intermission" then
				if #Players:GetPlayers() < Game.MIN_PLAYERS then
					phase = "Waiting"
				elseif os.clock() >= phaseEndsAt then
					local mapKey = tally("map", mapKeys)
					-- 인원이 모자라면 술래잡기는 뽑지 않는다
					local canTag = #Players:GetPlayers() >= Game.TAG_MIN_PLAYERS
					local mode = tally("mode", if canTag then { "Escape", "Tag" } else { "Escape" })
					if not canTag and voters()["mode:Tag"] then
						notify(nil, "notify.tagNeedsPlayers", { count = Game.TAG_MIN_PLAYERS })
					end
					local ok, err = pcall(startRound, mapKey, mode)
					if not ok then
						warn(`[RoundService] 시작 실패: {err}`)
						round = nil
						phase = "Waiting"
						phaseEndsAt = os.clock() + 5
					end
				end
			elseif phase == "Playing" then
				local r = round
				if r then
					local left = survivorsLeft(r)
					if os.clock() < r.sceneUntil then
						publish(nil)
					elseif os.clock() >= phaseEndsAt then
						endRound("time")
					elseif left == 0 then
						endRound("none")
					elseif r.mode == "Tag" and (not r.monsterPlayer or r.monsterPlayer.Parent ~= Players) then
						endRound("monsterLeft")
					end
				else
					phase = "Waiting"
				end
			end
			publish(nil)
			task.wait(1)
		end
	end)
end

return RoundService
