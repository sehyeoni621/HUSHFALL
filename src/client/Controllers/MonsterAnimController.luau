--!strict
-- 할로우모 절차적 애니메이션: 관절(Motor6D.Transform)을 매 프레임 직접 움직인다
-- 서버는 모델 속성 State / Mouth 만 바꾸고, 움직임은 각 클라이언트가 부드럽게 그린다
-- State: Idle · Wander · Listen · Search · Chase · AttackWarn · Attack
-- Mouth: 0 닫힘 · 1 솔기 벌어짐 · 2 좌우로 갈라짐 · 3 턱 탈골
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local MonsterModel = require(ReplicatedStorage.Shared.MonsterModel)

type Rig = {
	model: Model,
	root: BasePart?,
	motors: { [string]: Motor6D },
	tendrils: { BasePart },
	mouth: number,
	state: string,
	stateAt: number,
	twitch: Vector3,
	nextTwitch: number,
	phase: number,
}

local MonsterAnimController = {}

local MAX_DISTANCE = 220
local rigs: { [Model]: Rig } = {}
local angles = CFrame.Angles
local sin = math.sin

local function register(model: Instance)
	if not model:IsA("Model") or rigs[model] then
		return
	end
	local motors = {}
	local tendrils = {}
	for _, item in model:GetDescendants() do
		if item:IsA("Motor6D") then
			motors[item.Name] = item
		elseif item:IsA("BasePart") and item:GetAttribute("StageThree") then
			table.insert(tendrils, item)
		end
	end
	rigs[model] = {
		model = model,
		root = model.PrimaryPart,
		motors = motors,
		tendrils = tendrils,
		mouth = 0,
		state = "Idle",
		stateAt = os.clock(),
		twitch = Vector3.zero,
		nextTwitch = os.clock() + 1,
		phase = 0,
	}
end

local function set(rig: Rig, name: string, cframe: CFrame)
	local motor = rig.motors[name]
	if motor then
		motor.Transform = cframe
	end
end

local function animate(rig: Rig, dt: number, now: number)
	local model = rig.model
	local state = (model:GetAttribute("State") :: string?) or "Idle"
	if state ~= rig.state then
		rig.state = state
		rig.stateAt = now
	end
	local sinceState = now - rig.stateAt

	-- 입: 목표 단계로 빠르게 따라감 (2단계 이상은 뼈가 꺾이듯 툭툭 끊어서)
	local targetMouth = (model:GetAttribute("Mouth") :: number?) or 0
	local speed = if targetMouth > rig.mouth then 6 else 3
	rig.mouth += (targetMouth - rig.mouth) * math.min(1, dt * speed)
	local mouth = rig.mouth
	local stutter = if mouth > 1.2 then math.floor(now * 14) % 2 * 0.04 else 0
	local faceOpen = math.clamp(mouth, 0, 1) * 0.06 + math.clamp(mouth - 1, 0, 1) * 0.75 + stutter
	set(rig, "LFaceHinge", angles(0, faceOpen, 0))
	set(rig, "RFaceHinge", angles(0, -faceOpen, 0))
	set(rig, "JawHinge", angles(math.clamp(mouth - 2, 0, 1) * 1.15, 0, 0))
	local showTendrils = mouth > 2.5
	for _, tendril in rig.tendrils do
		tendril.Transparency = if showTendrils then 0 else 1
	end

	-- 예측할 수 없는 머리 경련
	if now >= rig.nextTwitch then
		rig.twitch = Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 1.2
		rig.nextTwitch = now + 0.6 + math.random() * 2.4
	end
	rig.twitch = rig.twitch:Lerp(Vector3.zero, math.min(1, dt * 6))

	local root = rig.root
	local velocity = if root then root.AssemblyLinearVelocity else Vector3.zero
	local moveSpeed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
	local chasing = state == "Chase"
	local frequency = if chasing then 9 else 4.5
	if moveSpeed > 1 then
		rig.phase += dt * frequency * math.clamp(moveSpeed / 10, 0.6, 1.8)
	end
	-- 관절이 한 박자씩 끊기는 걸음
	local p = rig.phase + 0.35 * sin(rig.phase * 2)
	local stride = if moveSpeed > 1 then (if chasing then 0.85 else 0.5) else 0
	local breathe = sin(now * 1.6) * 0.05
	local tw = rig.twitch

	local lean = if chasing then -0.25 else 0
	local rear = 0
	if state == "AttackWarn" then
		rear = math.min(1, sinceState / 0.3) * 0.55 -- 상체를 뒤로 젖히는 경고 동작
	elseif state == "Attack" then
		rear = -0.6 * math.max(0, 1 - sinceState / 0.5) -- 앞으로 확 내밀기
	end

	set(rig, "Waist", angles(lean + rear + breathe, 0, sin(p) * stride * 0.08))
	set(rig, "Torso", angles(breathe * 0.6 + rear * 0.4, sin(p * 0.5) * 0.05, 0))

	local headShake = if chasing then sin(now * 13) * 0.3 else 0
	if state == "Listen" then
		-- 소리 쪽으로 고개를 기울이고 굳는다
		set(rig, "NeckBase", angles(-0.25, 0, 0.35 + sin(now * 30) * 0.02))
		set(rig, "NeckJoint", angles(0.2, 0, 0))
	else
		set(rig, "NeckBase", angles(tw.X * 0.4 + rear * 0.3, tw.Y * 0.6, headShake))
		set(rig, "NeckJoint", angles(tw.Z * 0.5, tw.Y * 0.4, 0))
	end

	-- 팔: 가만히 있을 땐 바닥에 늘어지고, 걸을 땐 앞다리처럼 짚는다
	local armSwing = sin(p) * stride
	local attackReach = if state == "Attack" then -1.3 * math.max(0, 1 - sinceState / 0.6) else 0
	set(rig, "LShoulder", angles(-armSwing * 1.1 + attackReach, 0, sin(now * 0.9) * 0.05))
	set(rig, "RShoulder", angles(armSwing * 1.1 + attackReach, 0, -sin(now * 0.8) * 0.05))
	set(rig, "LElbow", angles(math.max(0, sin(p)) * stride * 0.9, 0, 0))
	set(rig, "RElbow", angles(math.max(0, -sin(p)) * stride * 0.9, 0, 0))
	set(rig, "LExtraJoint", angles(sin(p + 1) * stride * 0.6 + sin(now * 2.1) * 0.08, 0, 0))
	local claw = if state == "AttackWarn" then 0.5 else sin(now * 3.3) * 0.05
	set(rig, "LWrist", angles(claw, 0, 0))
	set(rig, "RWrist", angles(claw, 0, 0))

	-- 다리: 역관절 보행
	local legSwing = sin(p + math.pi) * stride
	set(rig, "LHip", angles(legSwing * 0.8, 0, 0))
	set(rig, "RHip", angles(-legSwing * 0.8, 0, 0))
	set(rig, "LKnee", angles(math.max(0, -sin(p + math.pi)) * stride * -0.7, 0, 0))
	set(rig, "RKnee", angles(math.max(0, sin(p + math.pi)) * stride * -0.7, 0, 0))
	set(rig, "LAnkle", angles(sin(p + 2) * stride * 0.4, 0, 0))
	set(rig, "RAnkle", angles(-sin(p + 2) * stride * 0.4, 0, 0))
end

function MonsterAnimController.init()
	CollectionService:GetInstanceAddedSignal(MonsterModel.TAG):Connect(register)
	CollectionService:GetInstanceRemovedSignal(MonsterModel.TAG):Connect(function(model)
		rigs[model :: Model] = nil
	end)
	for _, model in CollectionService:GetTagged(MonsterModel.TAG) do
		register(model)
	end

	RunService.RenderStepped:Connect(function(dt)
		local now = os.clock()
		local camera = workspace.CurrentCamera
		for model, rig in rigs do
			if model.Parent == nil then
				rigs[model] = nil
				continue
			end
			local root = rig.root
			if camera and root and (root.Position - camera.CFrame.Position).Magnitude > MAX_DISTANCE then
				continue
			end
			animate(rig, dt, now)
		end
	end)
end

return MonsterAnimController
