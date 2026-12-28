--!strict
-- 잡아먹히는 장면: 괴물 얼굴이 갈라지고 → 희생자가 입으로 끌려 들어가고 → 탁 닫히며 암전
-- 잡힘 판정은 서버가 한다. 여기서는 희생자의 복제 인형으로 화면 연출만 한다 (피·상처 표현 없음)
-- 잡힌 사람은 전용 카메라로 보고, 근처의 다른 플레이어는 자기 시점에서 같은 장면을 본다
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local FxController = require(script.Parent.FxController)
local Game = require(ReplicatedStorage.Shared.Config.Game)
local MonsterModel = require(ReplicatedStorage.Shared.MonsterModel)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local CatchSceneController = {}

local player = Players.LocalPlayer
local LENGTH = Game.CatchScene.length
local SNAP = Game.CatchScene.snap
local CLOSEUP = 0.95 -- 얼굴 정면 화면을 보여 주는 시간
local BLACK = SNAP + 0.22 -- 닫힌 뒤 암전되는 순간
local VIEW_DISTANCE = 160 -- 이보다 멀면 다른 플레이어에게는 생략
local SCALE = MonsterModel.SCALE

local wallParams = RaycastParams.new()
wallParams.CollisionGroup = MonsterModel.BODY_GROUP -- 맵에만 맞는다
local wallOverlap = OverlapParams.new()
wallOverlap.CollisionGroup = MonsterModel.BODY_GROUP
wallOverlap.MaxParts = 1

local function smooth(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

-- 입의 위치와 얼굴이 향하는 방향
local function mouthOf(monster: Model): (Vector3?, Vector3)
	local root = monster.PrimaryPart
	if not root then
		return nil, Vector3.zero
	end
	local skeleton = monster:FindFirstChild("RootPart")
	local bone = skeleton and skeleton:FindFirstChild("NeckJoint", true)
	if bone and bone:IsA("Bone") then
		local frame = bone.TransformedWorldCFrame
		return frame:PointToWorldSpace(Vector3.new(0, -1.6, 0.9) * SCALE), frame.LookVector * -1
	end
	local head = monster:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		return head.Position, head.CFrame.LookVector
	end
	return root.Position + root.CFrame.LookVector * MonsterModel.BODY_RADIUS * 0.8, root.CFrame.LookVector
end

-- 화면 연출용 인형: 원래 캐릭터는 숨기고 복제본만 움직인다
local function makeDoll(character: Model): Model?
	local archivable = character.Archivable
	character.Archivable = true
	local doll = character:Clone()
	character.Archivable = archivable
	if not doll then
		return nil
	end
	doll.Name = "CatchDoll"
	for _, item in doll:GetDescendants() do
		if item:IsA("LuaSourceContainer") or item:IsA("Sound") or item:IsA("ForceField") then
			item:Destroy()
		elseif item:IsA("BasePart") then
			item.Anchored = true
			item.CanCollide = false
			item.CanTouch = false
			item.CanQuery = false
			item.LocalTransparencyModifier = 0
		elseif item:IsA("Decal") then
			item.LocalTransparencyModifier = 0
		elseif item:IsA("Humanoid") then
			item.EvaluateStateMachine = false
			item.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
			item.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		end
	end
	return doll
end

local function setHidden(character: Model, hidden: boolean)
	for _, item in character:GetDescendants() do
		if item:IsA("BasePart") or item:IsA("Decal") then
			(item :: any).LocalTransparencyModifier = if hidden then 1 else 0
		end
	end
end

-- 카메라가 벽 속으로 들어가지 않게, 벽 바로 앞까지만 물러난다
local function clearSpot(from: Vector3, to: Vector3): Vector3
	local offset = to - from
	local hit = workspace:Raycast(from, offset, wallParams)
	local spot = if hit then from + offset.Unit * math.max(hit.Distance - 0.8, 0.5) else to
	-- 옆에 있는 벽·기둥이 화면을 가리면 조금씩 더 다가간다
	for _ = 1, 4 do
		if #workspace:GetPartBoundsInRadius(spot, 1.4, wallOverlap) == 0 then
			break
		end
		spot = spot:Lerp(from, 0.15)
	end
	return spot
end

local function play(victim: Player, monster: Model)
	local character = victim.Character
	local camera = workspace.CurrentCamera
	local mouth, facing = mouthOf(monster)
	if not character or not camera or not mouth then
		return
	end
	local own = victim == player
	if not own and (camera.CFrame.Position - mouth).Magnitude > VIEW_DISTANCE then
		return
	end
	local startedAt = os.clock()
	local start = character:GetPivot()
	local doll = makeDoll(character)
	if doll then
		doll.Parent = workspace
	end

	local hud: ScreenGui? = nil
	local light: Part? = nil
	if own then
		local item = player:WaitForChild("PlayerGui"):FindFirstChild("Hud")
		if item and item:IsA("ScreenGui") then
			hud = item
			item.Enabled = false
		end
		camera.CameraType = Enum.CameraType.Scriptable
		-- 어두운 맵에서도 얼굴이 보이도록 약한 조명 하나
		local lamp = Instance.new("Part")
		lamp.Anchored = true
		lamp.CanCollide = false
		lamp.CanQuery = false
		lamp.CanTouch = false
		lamp.Transparency = 1
		lamp.Size = Vector3.one * 0.2
		local spot = Instance.new("SpotLight")
		spot.Range = 34
		spot.Angle = 70
		spot.Brightness = 5
		spot.Color = Color3.fromRGB(255, 214, 196)
		spot.Parent = lamp
		lamp.Parent = workspace
		light = lamp
	end
	FxController.playSound("CatchOpen", if own then nil else mouth, 1)

	-- 옆 화면은 벽이 먼 쪽에서 찍는다
	local right = facing:Cross(Vector3.yAxis)
	right = if right.Magnitude > 0.1 then right.Unit else Vector3.xAxis
	local rightRoom = (clearSpot(mouth, mouth + right * 10) - mouth).Magnitude
	local leftRoom = (clearSpot(mouth, mouth - right * 10) - mouth).Magnitude
	if leftRoom > rightRoom then
		right = -right
	end

	local snapped, black = false, false
	local dollScale = 1
	local connection: RBXScriptConnection
	local function finish()
		connection:Disconnect()
		if doll then
			doll:Destroy()
		end
		if character.Parent then
			setHidden(character, false)
		end
		if light then
			light:Destroy()
		end
		if own then
			camera.CameraType = Enum.CameraType.Custom
			camera.FieldOfView = if victim:GetAttribute("Role") == "Survivor" then 78 else 70 -- FxController 와 같은 값
			if hud then
				hud.Enabled = true
			end
		end
	end

	connection = RunService.RenderStepped:Connect(function()
		local t = os.clock() - startedAt
		-- 장면 도중 부활하거나 괴물·희생자가 사라지면 바로 끝낸다
		if
			t >= LENGTH
			or monster.Parent == nil
			or victim.Parent == nil
			or (own and victim:GetAttribute("Role") == "Survivor")
		then
			finish()
			return
		end
		local target, normal = mouthOf(monster)
		if not target then
			finish()
			return
		end
		setHidden(character, true)

		if doll and t < SNAP then
			-- 머리부터 입 쪽으로 끌려 들어가며, 끝에서 입 크기에 맞게 작아진다
			local pull = smooth((t - 0.35) / (SNAP - 0.35)) ^ 1.6
			local position = start.Position:Lerp(target - normal * 0.4, pull)
			local toMouth = target - normal * 2.5 - position -- 목 안쪽을 향해야 발이 머리 뒤로 뒤집히지 않는다
			local direction = if toMouth.Magnitude > 0.3 then toMouth.Unit else -normal
			local up = Vector3.new(0, 1, 0):Lerp(direction, smooth(pull * 2))
			up = if up.Magnitude > 0.05 then up.Unit else direction
			local side = up:Cross(normal)
			side = if side.Magnitude > 0.05 then side.Unit else right
			local struggle = CFrame.Angles(0, 0, math.sin(t * 24) * 0.1 * (1 - pull))
			local wanted = 1 - 0.72 * smooth((pull - 0.35) / 0.6)
			if math.abs(wanted - dollScale) > 0.02 then
				dollScale = wanted
				doll:ScaleTo(wanted)
			end
			doll:PivotTo(CFrame.fromMatrix(position, side, up) * struggle)
		end
		if not snapped and t >= SNAP then
			snapped = true
			if doll then
				doll:Destroy()
				doll = nil
			end
			FxController.playSound("Caught", if own then nil else target, 1.4)
		end

		if own then
			local focus, spot, view
			local shake = if snapped then 0.03 else 0.008
			if t < CLOSEUP then
				-- 1) 코앞에서 얼굴이 갈라진다
				local near = 6.2 - 1.6 * smooth(t / CLOSEUP)
				focus = target
				spot = clearSpot(target, target + normal * near + Vector3.new(0, 0.3, 0))
				view = 62
			else
				-- 2) 옆에서 본 끌려 들어가는 모습
				focus = target + normal * 1.6 - Vector3.new(0, 0.4, 0)
				spot = clearSpot(focus, focus + right * 8.5 + normal * 3 + Vector3.new(0, 0.8, 0))
				view = 58
			end
			camera.CameraType = Enum.CameraType.Scriptable
			camera.FieldOfView = view
			camera.CFrame = CFrame.lookAt(spot, focus)
				* CFrame.Angles((math.random() - 0.5) * shake, (math.random() - 0.5) * shake, 0)
			if light then
				light.CFrame = camera.CFrame * CFrame.new(1.5, 1.5, 0)
			end
			if not black and t >= BLACK then
				black = true
				FxController.cutToBlack(LENGTH - BLACK + 0.25)
			end
		end
	end)
end

function CatchSceneController.init()
	Remotes.event("Effect").OnClientEvent:Connect(function(kind: string, _position, victim: Player?, monster: Model?)
		if kind == "Caught" and victim and monster then
			play(victim, monster)
		end
	end)
end

return CatchSceneController
