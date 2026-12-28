--!strict
-- 할로우모 절차적 애니메이션: 관절(Bone / Motor6D 의 Transform)을 매 프레임 직접 움직인다
-- 서버는 모델 속성 State / Mouth 만 바꾸고, 움직임은 각 클라이언트가 부드럽게 그린다
-- State: Idle · Wander · Listen · Search · Chase · AttackWarn · Attack · Eat(잡아먹기)
-- Mouth: 0 닫힘 · 1 솔기 벌어짐 · 2 좌우로 갈라짐 · 3 턱 탈골
--
-- 손발이 짚을 곳을 먼저 정하고 관절 각도를 거꾸로 계산한다(IK) → 바닥을 뚫거나 미끄러지지 않는다
-- 느린 수색(정지·머리로 듣기)과 순간적인 돌진의 대비가 핵심
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local MonsterModel = require(ReplicatedStorage.Shared.MonsterModel)

-- 한 순간의 자세. 길이는 축소 전 스터드, 각도는 라디안. 손발은 (옆, 바닥에서 든 높이, 앞)
type Pose = {
	height: number, -- 몸 높이 변화
	forward: number, -- 몸 앞뒤 이동
	waist: number, -- 허리 숙임(-) / 젖힘(+)
	torso: number,
	roll: number, -- 어깨 좌우 기울기
	sway: number, -- 어깨 좌우 돌림
	neck: number, -- 목 앞으로 뻗기(+)
	head: number, -- 얼굴 들기(+) / 정면 보기(-)
	headRoll: number,
	headYaw: number,
	curl: number, -- 손목 말기
	hands: { Vector3 }, -- 왼손, 오른손
	feet: { Vector3 }, -- 왼발, 오른발
}

type Rig = {
	model: Model,
	root: BasePart?,
	joints: { [string]: { Motor6D | Bone } }, -- 관절 이름 → Motor6D(블록 모델) 또는 Bone(메시 모델)
	tendrils: { BasePart },
	added: RBXScriptConnection?,
	mouth: number,
	state: string,
	stateAt: number,
	twitch: Vector3,
	nextTwitch: number,
	phase: number, -- 걸음 주기 (0~1)
	lastPosition: Vector3?,
	move: number, -- 멈춤 0 ~ 걷기 1
	pose: Pose?, -- 마지막으로 그린 자세
	from: Pose?, -- 상태가 바뀐 순간의 자세 (여기서 새 동작으로 이어 준다)
	hipYaw: number?, -- 몸이 도는 방향: 머리 → 어깨 → 골반 순서로 따라 돈다
	chestYaw: number,
	headYaw: number,
}

local MonsterAnimController = {}

local MAX_DISTANCE = 220
local rigs: { [Model]: Rig } = {}
local angles = CFrame.Angles
local sin = math.sin
local PI = math.pi
local TAU = PI * 2
-- 메시의 뼈는 Motor6D 관절과 앞뒤(Y축 180도)가 반대라서 같은 동작이 되도록 돌려 준다
local BONE_FLIP = CFrame.Angles(0, PI, 0)

-- 기본 자세의 관절 위치 (MonsterModel 의 관절과 같은 값, 앞 관절 기준)
local rad = math.rad
local FLOOR = -(MonsterModel.BASE_HIP_HEIGHT + MonsterModel.BASE_ROOT_SIZE.Y / 2)
local REST = {
	RootJoint = CFrame.new(0, 1, 1.4),
	Waist = CFrame.new(0, 0.8, -0.3) * angles(rad(-55), 0, 0),
	Torso = CFrame.new(0, 5, 0) * angles(rad(-25), 0, 0),
	NeckBase = CFrame.new(0, 3.6, 0) * angles(rad(117), 0, 0),
}
local NECK_PITCH = rad(37)
-- 몸은 뼈대 원점이 아니라 Root(몸 한가운데)를 축으로 돈다
local PIVOT = CFrame.new(0, 0, -MonsterModel.BASE_BODY_BACK)
local LUNGE = 2.4 -- 공격할 때 몸을 던지는 거리

-- 벽만 맞히는 광선 (몸통 원기둥과 같은 충돌 그룹)
local wallParams = RaycastParams.new()
wallParams.CollisionGroup = MonsterModel.BODY_GROUP

type Limb = {
	upper: string,
	lower: string,
	tip: string,
	rest: CFrame, -- 어깨·골반 관절
	bend: CFrame, -- 팔꿈치·무릎 관절
	tipRest: CFrame, -- 손목·발목 관절
	length: number, -- 윗마디 길이
	contact: number, -- 바닥을 짚었을 때 손목·발목의 높이
	restRotation: CFrame, -- 기본 자세에서 손·발이 향하는 방향
}

local function newLimb(
	upper: string,
	lower: string,
	tip: string,
	parent: CFrame,
	rest: CFrame,
	bend: CFrame,
	tipRest: CFrame,
	contact: number
): Limb
	return {
		upper = upper,
		lower = lower,
		tip = tip,
		rest = rest,
		bend = bend,
		tipRest = tipRest,
		length = -bend.Position.Y,
		contact = contact,
		restRotation = (parent * rest * bend * tipRest).Rotation,
	}
end

local CHEST_REST = REST.RootJoint * REST.Waist * REST.Torso
local ELBOW = CFrame.new(0, -4.6, 0) * angles(rad(-18), 0, 0)
local KNEE = CFrame.new(0, -4.2, 0) * angles(rad(70), 0, 0)
local ANKLE = CFrame.new(0, -4.4, 0) * angles(rad(-45), 0, 0)

local function shoulder(side: number): CFrame
	return CFrame.new(side * 2.5, 2.9, 0.2) * angles(rad(72), 0, rad(side * 10))
end

local function hip(side: number): CFrame
	return CFrame.new(side * 1.25, -0.6, 0) * angles(rad(-35), 0, 0)
end

local ARMS: { Limb } = {
	-- 왼팔은 관절이 하나 더 있어 더 길다
	newLimb(
		"LShoulder",
		"LElbow",
		"LWrist",
		CHEST_REST,
		shoulder(-1),
		ELBOW,
		CFrame.new(0, -5, 0) * angles(rad(20), 0, 0) * CFrame.new(0, -1.8, 0),
		2.65
	),
	newLimb("RShoulder", "RElbow", "RWrist", CHEST_REST, shoulder(1), ELBOW, CFrame.new(0, -5, 0), 4.35),
}
local LEGS: { Limb } = {
	newLimb("LHip", "LKnee", "LAnkle", REST.RootJoint, hip(-1), KNEE, ANKLE, 1.35),
	newLimb("RHip", "RKnee", "RAnkle", REST.RootJoint, hip(1), KNEE, ANKLE, 1.35),
}

-- 걸음새. offsets: 왼손, 오른손, 왼발, 오른발이 바닥을 짚는 순서
local WALK = {
	length = 8, -- 한 주기에 나아가는 거리 → 짚은 손발이 땅에 붙어 있게 한다
	duty = 0.64, -- 바닥을 짚고 있는 비율
	handLift = 1.7,
	footLift = 1.3,
	reach = 0.9, -- 손을 짚기 전에 더 뻗는 거리
	handForward = 6.3,
	footForward = -0.6,
	offsets = { 0, 0.5, 0.75, 0.25 },
}
local BOUND = {
	length = 13.5,
	duty = 0.34,
	handLift = 2.4,
	footLift = 2,
	reach = 2.6,
	handForward = 7,
	footForward = 0,
	offsets = { 0, 0.1, 0.52, 0.6 }, -- 앞발 둘, 뒷발 둘이 거의 함께: 고양잇과의 도약
}

local function register(model: Instance)
	if not model:IsA("Model") or rigs[model] then
		return
	end
	local rig: Rig = {
		model = model,
		root = model.PrimaryPart,
		joints = {},
		tendrils = {},
		added = nil,
		mouth = 0,
		state = "Idle",
		stateAt = os.clock(),
		twitch = Vector3.zero,
		nextTwitch = os.clock() + 1,
		phase = 0,
		lastPosition = nil,
		move = 0,
		pose = nil,
		from = nil,
		hipYaw = nil,
		chestYaw = 0,
		headYaw = 0,
	}
	local function add(item: Instance)
		if item:IsA("Motor6D") or item:IsA("Bone") then
			local list = rig.joints[item.Name] or {}
			table.insert(list, item)
			rig.joints[item.Name] = list
		elseif item:IsA("BasePart") and item:GetAttribute("StageThree") then
			table.insert(rig.tendrils, item)
		end
	end
	-- 태그 신호가 올 때 관절이 아직 다 복제되지 않았을 수 있다 → 늦게 도착한 것도 등록
	rig.added = model.DescendantAdded:Connect(add)
	for _, item in model:GetDescendants() do
		add(item)
	end
	rigs[model] = rig
end

local function unregister(model: Instance)
	local rig = rigs[model :: Model]
	if rig then
		if rig.added then
			rig.added:Disconnect()
		end
		rigs[model :: Model] = nil
	end
end

local function set(rig: Rig, name: string, cframe: CFrame)
	local list = rig.joints[name]
	if list then
		for _, joint in list do
			joint.Transform = if joint:IsA("Bone") then BONE_FLIP * cframe * BONE_FLIP else cframe
		end
	end
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function smooth(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

local function mix(a: Pose, b: Pose, t: number): Pose
	return {
		height = lerp(a.height, b.height, t),
		forward = lerp(a.forward, b.forward, t),
		waist = lerp(a.waist, b.waist, t),
		torso = lerp(a.torso, b.torso, t),
		roll = lerp(a.roll, b.roll, t),
		sway = lerp(a.sway, b.sway, t),
		neck = lerp(a.neck, b.neck, t),
		head = lerp(a.head, b.head, t),
		headRoll = lerp(a.headRoll, b.headRoll, t),
		headYaw = lerp(a.headYaw, b.headYaw, t),
		curl = lerp(a.curl, b.curl, t),
		hands = { a.hands[1]:Lerp(b.hands[1], t), a.hands[2]:Lerp(b.hands[2], t) },
		feet = { a.feet[1]:Lerp(b.feet[1], t), a.feet[2]:Lerp(b.feet[2], t) },
	}
end

-- 가만히 네 발로 짚고 선 자세
local function standing(): Pose
	return {
		height = -0.5,
		forward = 0,
		waist = 0,
		torso = 0,
		roll = 0,
		sway = 0,
		neck = 0,
		head = 0,
		headRoll = 0,
		headYaw = 0,
		curl = 0,
		hands = { Vector3.new(-3.7, 0, 6.8), Vector3.new(3.7, 0, 5.4) },
		feet = { Vector3.new(-1.4, 0, -0.4), Vector3.new(1.4, 0, -1.6) },
	}
end

-- 걸음 주기에서 손발 하나의 위치. 짚는 동안은 몸이 나아간 만큼 정확히 뒤로 간다
local function step(phase: number, length: number, duty: number, lift: number, reach: number): (number, number)
	phase %= 1
	local half = length * duty / 2
	if phase < duty then
		return lerp(half, -half, phase / duty), 0
	end
	local u = (phase - duty) / (1 - duty)
	return lerp(-half, half, smooth(u)) + reach * sin(PI * u) * u, lift * sin(PI * u)
end

local function gait(rig: Rig, bounding: boolean): Pose
	local style = if bounding then BOUND else WALK
	local pose = standing()
	local function place(index: number, x: number, forward: number, lift: number, reach: number): Vector3
		local along, up = step(rig.phase + 1 - style.offsets[index], style.length, style.duty, lift, reach)
		return Vector3.new(x, up, forward + along)
	end
	pose.hands = {
		place(1, -3.2, style.handForward, style.handLift, style.reach),
		place(2, 3.2, style.handForward, style.handLift, style.reach),
	}
	pose.feet = {
		place(3, -1.4, style.footForward, style.footLift, 0),
		place(4, 1.4, style.footForward, style.footLift, 0),
	}
	local cycle = rig.phase * TAU
	if bounding then
		-- 등이 접혔다 펴지며 뒷발로 밀고 앞발을 멀리 던진다. 머리는 낮고 곧게
		local flex = sin(cycle - 0.5)
		pose.height = -1.9 + 0.45 * sin(cycle + 1.2)
		pose.waist = -0.16 - 0.2 * flex
		pose.torso = -0.04 - 0.16 * flex
		pose.neck = 0.45
		pose.head = 0.05
	else
		-- 짚은 앞팔 쪽으로 어깨가 묵직하게 넘어간다
		pose.height = -1.1 + 0.14 * sin(cycle * 2)
		pose.waist = -0.1
		pose.roll = 0.09 * sin(cycle + 0.6)
		pose.sway = 0.12 * sin(cycle + 1.6)
		pose.neck = 0.25
		pose.head = 0.05
	end
	return pose
end

-- 앞에 벽이 있으면 덜 뻗는다: 0(벽에 닿음) ~ 1(다 뻗어도 됨)
local function lungeRoom(root: BasePart): number
	local reach = LUNGE * MonsterModel.SCALE
	local hit =
		workspace:Raycast(root.Position, root.CFrame.LookVector * (MonsterModel.BODY_RADIUS + reach), wallParams)
	return if hit then math.clamp((hit.Distance - MonsterModel.BODY_RADIUS) / reach, 0, 1) else 1
end

local function targetPose(rig: Rig, root: BasePart, now: number, since: number): Pose
	local state = rig.state
	local pose = standing()
	if state == "Listen" then
		-- 잠깐 완전히 굳었다가, 머리부터 천천히 좌우로 기울이며 소리를 훑는다
		local scan = math.max(0, since - 0.45)
		local ease = smooth(scan / 0.5)
		pose.height = -0.9
		pose.neck = 0.2
		pose.head = -0.1
		pose.headRoll = sin(scan * 2.6) * 0.5 * ease
		pose.headYaw = sin(scan * 1.7 + 0.5) * 0.28 * ease
	elseif state == "AttackWarn" then
		-- 뒤로 짧게 웅크린다
		local coil = smooth(since / 0.28)
		pose.height = -0.5 - 1.5 * coil
		pose.forward = -1.3 * coil
		pose.waist = 0.1 * coil
		pose.neck = 0.15
		pose.head = -0.25
		pose.hands = { Vector3.new(-4.6, 0, 6.2), Vector3.new(4.6, 0, 5.6) }
	elseif state == "Attack" then
		-- 머리와 어깨를 앞으로 내던지며 두 팔로 쓸어 담고, 곧바로 물러난다
		local thrust = if since < 0.25 then smooth(since / 0.12) else 1 - smooth((since - 0.25) / 0.4)
		local room = lungeRoom(root)
		local sweep = smooth(since / 0.22)
		pose.height = -1 - 0.5 * thrust
		pose.forward = LUNGE * thrust * room
		pose.waist = -0.2 * thrust
		pose.torso = 0.1 * thrust
		pose.neck = 0.2 + 0.5 * thrust
		pose.head = -0.25 - 0.15 * thrust -- 갈라진 얼굴이 정면을 보게
		pose.curl = 0.7 * thrust
		for index, hand in pose.hands do
			local side = if index == 1 then -1 else 1
			local grab = Vector3.new(side * lerp(5.5, 1.6, sweep), 3, 8.6 + LUNGE * room)
			pose.hands[index] = hand:Lerp(grab, thrust)
		end
	elseif state == "Eat" then
		-- 얼굴을 활짝 벌린 채 두 손으로 끌어당기고, 닫힌 뒤에는 고개를 젖혀 삼킨다
		local snap = Game.CatchScene.snap
		local pull = smooth(since / snap)
		local gulp = smooth((since - snap - 0.05) / 0.25)
		local tremble = if since < snap then sin(now * 31) * 0.03 else 0
		pose.height = -0.9 + 0.5 * gulp
		pose.forward = 0.8 * smooth(since / 0.25) * (1 - pull)
		pose.waist = 0.12 * gulp
		pose.neck = 0.35 + 0.25 * gulp + tremble
		pose.head = -0.35 + 0.75 * gulp
		pose.headRoll = tremble * 2
		pose.curl = 0.6
		for index, hand in pose.hands do
			local side = if index == 1 then -1 else 1
			local grab = Vector3.new(side * lerp(3.4, 1.5, pull), 3.6, lerp(9.2, 7.8, pull))
			pose.hands[index] = hand:Lerp(grab, smooth(since / 0.3) * (1 - gulp))
		end
	else
		pose.height += sin(now * 1.5) * 0.06
		pose.torso = sin(now * 1.5) * 0.025
		if state == "Search" then
			pose.headYaw = sin(now * 1.3) * 0.4
			pose.headRoll = sin(now * 1.9) * 0.2
		end
		if rig.move > 0.01 then
			local walking = gait(rig, state == "Chase")
			walking.headYaw = pose.headYaw
			walking.headRoll = pose.headRoll
			pose = mix(pose, walking, smooth(rig.move))
		end
	end
	return pose
end

-- 손목·발목이 target 에 오도록 두 마디 관절을 푼다 (모두 Root 중심 기준)
local function solveLimb(rig: Rig, limb: Limb, parent: CFrame, target: Vector3, rotation: CFrame)
	local base = parent * limb.rest
	local goal = base:PointToObjectSpace(target)
	-- 팔이 도는 평면을 목표 쪽으로 기울인 뒤, 평면 안에서 삼각형을 푼다
	local tilt = math.clamp(math.atan2(goal.X, math.max(0.5, -goal.Y)), -0.8, 0.8)
	local flat = angles(0, 0, -tilt) * goal
	local lower = limb.tipRest.Position
	local upperLength, lowerLength = limb.length, lower.Magnitude
	local distance = math.clamp(
		math.sqrt(flat.Y * flat.Y + flat.Z * flat.Z),
		math.abs(upperLength - lowerLength) + 0.6,
		upperLength + lowerLength - 0.03
	)
	local cosine = (distance * distance - upperLength * upperLength - lowerLength * lowerLength)
		/ (2 * upperLength * lowerLength)
	local bend = math.acos(math.clamp(cosine, -1, 1))
	-- 아랫마디가 (0,-1) 에서 얼마나 틀어져 있는지 빼고, 기본 각도도 뺀다
	local lowerAngle = math.atan2(-lower.Z, -lower.Y)
	local restBend = limb.bend:ToEulerAnglesXYZ()
	local reachY = -upperLength - lowerLength * math.cos(bend)
	local reachZ = -lowerLength * sin(bend)
	local swing = math.atan2(flat.Z, flat.Y) - math.atan2(reachZ, reachY)
	local upperTransform = angles(0, 0, tilt) * angles(swing, 0, 0)
	local lowerTransform = angles(bend - lowerAngle - restBend, 0, 0)
	set(rig, limb.upper, upperTransform)
	set(rig, limb.lower, lowerTransform)
	local tip = base * upperTransform * limb.bend * lowerTransform * limb.tipRest
	set(rig, limb.tip, tip.Rotation:Inverse() * rotation)
end

-- 각도를 목표 쪽으로 따라가게 (가까운 방향으로 돈다)
local function follow(current: number, goal: number, amount: number): number
	return current + ((goal - current + PI) % TAU - PI) * math.min(1, amount)
end

local function yawOffset(yaw: number, reference: number, limit: number): number
	return math.clamp((yaw - reference + PI) % TAU - PI, -limit, limit)
end

local function animateFace(rig: Rig, dt: number, now: number, since: number)
	-- 입: 목표 단계로 빠르게 따라감 (2단계 이상은 뼈가 꺾이듯 툭툭 끊어서)
	local targetMouth = (rig.model:GetAttribute("Mouth") :: number?) or 0
	local eating = rig.state == "Eat"
	if eating and since >= Game.CatchScene.snap then
		targetMouth = 0 -- 양쪽 얼굴이 탁 닫힌다
	end
	local speed = if targetMouth > rig.mouth
		then (if eating then 7 elseif targetMouth >= 3 then 12 else 6)
		else (if eating then 40 else 3)
	rig.mouth += (targetMouth - rig.mouth) * math.min(1, dt * speed)
	local mouth = rig.mouth
	local stutter = if mouth > 1.2 then math.floor(now * 14) % 2 * 0.04 else 0
	local faceOpen = math.clamp(mouth, 0, 1) * 0.06 + math.clamp(mouth - 1, 0, 1) * 0.75 + stutter
	local left, right, jaw = faceOpen, faceOpen, math.clamp(mouth - 2, 0, 1) * 1.15
	if rig.state == "Listen" then
		-- 소리를 더듬듯 얼굴 반쪽이 물결치며 떨린다
		local quiver = smooth((since - 0.45) / 0.4) * 0.09
		left += quiver * (1 + sin(now * 19))
		right += quiver * (1 + sin(now * 19 - 1.3))
		jaw += quiver * (1 + sin(now * 19 - 2.6)) * 0.6
	end
	set(rig, "LFaceHinge", angles(0, left, 0))
	set(rig, "RFaceHinge", angles(0, -right, 0))
	set(rig, "JawHinge", angles(jaw, 0, 0))
	for _, tendril in rig.tendrils do
		tendril.Transparency = if mouth > 2.5 then 0 else 1
	end
end

local function animate(rig: Rig, root: BasePart, dt: number, now: number)
	local state = (rig.model:GetAttribute("State") :: string?) or "Idle"
	if state ~= rig.state then
		rig.state = state
		rig.stateAt = now
		rig.from = rig.pose
	end
	local since = now - rig.stateAt
	animateFace(rig, dt, now, since)

	-- 걸음 주기는 화면에서 실제로 나아간 거리로 돌린다 (순간이동은 무시)
	local velocity = root.AssemblyLinearVelocity
	local moveSpeed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude / MonsterModel.SCALE
	local flat = Vector3.new(root.Position.X, 0, root.Position.Z)
	local travel = (flat - (rig.lastPosition or flat)).Magnitude / MonsterModel.SCALE
	rig.lastPosition = flat
	if travel > 6 then
		travel = 0
	end
	local chasing = state == "Chase"
	local moving = moveSpeed > 1.5
	if moving then
		rig.phase = (rig.phase + travel / (if chasing then BOUND.length else WALK.length)) % 1
	end
	rig.move = math.clamp(rig.move + (if moving then dt else -dt) * (if chasing then 9 else 4), 0, 1)

	local pose = targetPose(rig, root, now, since)
	local from = rig.from
	-- 추격·공격은 예고 없이 순간적으로, 나머지는 천천히 이어 준다
	local fade = if chasing or state == "Attack" then 0.1 elseif state == "AttackWarn" then 0.15 else 0.4
	if from and since < fade then
		pose = mix(from, pose, smooth(since / fade))
	end
	rig.pose = pose

	-- 가끔 날카로운 머리 경련 (귀 기울일 때는 완전히 멈춘다)
	if now >= rig.nextTwitch then
		rig.twitch = Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5)
		rig.nextTwitch = now + 1.2 + math.random() * 3.5
	end
	rig.twitch = rig.twitch:Lerp(Vector3.zero, math.min(1, dt * 9))
	local twitch = if state == "Listen" then Vector3.zero elseif state == "Idle" then rig.twitch else rig.twitch * 0.5

	-- 방향 전환: 머리 → 어깨 → 골반
	local _, yaw = root.CFrame:ToOrientation()
	local hipRate, chestRate, headRate = 9, 13, 18
	if state == "Listen" then
		headRate = if since > 0.25 then 9 else 0
		chestRate = if since > 0.5 then 6 else 0
		hipRate = if since > 0.8 then 5 else 0
	elseif chasing or state == "Attack" or state == "AttackWarn" or state == "Eat" then
		hipRate, chestRate, headRate = 20, 26, 32
	end
	local hipYaw = rig.hipYaw or yaw
	if rig.hipYaw == nil then
		rig.chestYaw, rig.headYaw = yaw, yaw
	end
	hipYaw = follow(hipYaw, yaw, dt * hipRate)
	rig.hipYaw = hipYaw
	rig.chestYaw = follow(rig.chestYaw, yaw, dt * chestRate)
	rig.headYaw = follow(rig.headYaw, yaw, dt * headRate)
	local chestTurn = yawOffset(rig.chestYaw, hipYaw, 0.6)
	local headTurn = yawOffset(rig.headYaw, hipYaw, 1.3)

	-- 몸통
	local turn = angles(0, yawOffset(hipYaw, yaw, PI), 0)
	local body = PIVOT * turn * PIVOT:Inverse()
	local pelvis = body * CFrame.new(0, pose.height, -pose.forward) * REST.RootJoint
	local rootTransform = REST.RootJoint:Inverse() * pelvis
	set(rig, "RootJoint", rootTransform.Rotation + rootTransform.Position * MonsterModel.SCALE)
	local waistRest = pelvis * REST.Waist
	-- 허리에서 어깨를 좌우로 돌리고 기울인다 (몸 기준 축)
	local waistTurn = turn * angles(0, chestTurn + pose.sway, pose.roll) * turn:Inverse()
	local waist = waistRest.Rotation:Inverse() * waistTurn * waistRest.Rotation * angles(pose.waist, 0, 0)
	set(rig, "Waist", waist)
	set(rig, "Torso", angles(pose.torso, 0, 0))
	local chest = waistRest * waist * REST.Torso * angles(pose.torso, 0, 0)

	-- 머리: 몸이 흔들려도 수평을 지킨다. 목이 절반, 머리가 나머지를 돈다
	local neckRest = (chest * REST.NeckBase).Rotation
	local headYaw = headTurn + pose.headYaw + twitch.Y * 1.1
	local headRoll = pose.headRoll + twitch.Z * 0.9
	local neck = turn * angles(0, headYaw * 0.6, headRoll * 0.4) * angles(NECK_PITCH + pose.neck, 0, 0)
	local head = turn * angles(0, headYaw, headRoll) * angles(NECK_PITCH + pose.head + twitch.X * 0.5, 0, 0)
	set(rig, "NeckBase", neckRest:Inverse() * neck)
	set(rig, "NeckJoint", neck:Inverse() * head)

	-- 팔다리
	for index, limb in ARMS do
		local hand = pose.hands[index]
		local curl = pose.curl + math.min(0.45, hand.Y * 0.25)
		local target = body * Vector3.new(hand.X, FLOOR + limb.contact + hand.Y, -hand.Z)
		solveLimb(rig, limb, chest, target, turn * limb.restRotation * angles(curl, 0, 0))
	end
	for index, limb in LEGS do
		local foot = pose.feet[index]
		local target = body * Vector3.new(foot.X, FLOOR + limb.contact + foot.Y, -foot.Z)
		solveLimb(rig, limb, pelvis, target, turn * limb.restRotation * angles(foot.Y * -0.25, 0, 0))
	end
end

function MonsterAnimController.init()
	CollectionService:GetInstanceAddedSignal(MonsterModel.TAG):Connect(register)
	CollectionService:GetInstanceRemovedSignal(MonsterModel.TAG):Connect(unregister)
	for _, model in CollectionService:GetTagged(MonsterModel.TAG) do
		register(model)
	end

	RunService.RenderStepped:Connect(function(dt)
		local now = os.clock()
		local camera = workspace.CurrentCamera
		for model, rig in rigs do
			if model.Parent == nil then
				unregister(model)
				continue
			end
			local root = rig.root or model.PrimaryPart
			rig.root = root
			if not root or (camera and (root.Position - camera.CFrame.Position).Magnitude > MAX_DISTANCE) then
				continue
			end
			animate(rig, root, dt, now)
		end
	end)
end

return MonsterAnimController
