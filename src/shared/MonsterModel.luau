--!strict
-- 할로우모(Hollowmaw) 3D 모델: 사실적인 메시(HollowmawMesh.model.json, 뼈 리그)를 쓴다
-- 메시가 없으면 예전 블록 모델(파트 + Motor6D)을 코드로 만든다. 뼈와 Motor6D 의 관절 이름은 같다
-- 서버 AI 괴물과 술래잡기 괴물(플레이어 변신)이 같은 모델을 쓴다
-- 애니메이션은 클라이언트 MonsterAnimController 가 관절(Bone / Motor6D 의 Transform)을 직접 움직인다
--
-- 좌표: Root 중심 기준, 괴물은 -Z 를 바라본다. Root 아래면이 HipHeight 높이에 뜬다
local MonsterModel = {}

MonsterModel.TAG = "Hollowmaw"
MonsterModel.SCALE = 0.65 -- 괴물 크기. 아래 BASE 값과 관절 치수는 모두 축소 전 기준
MonsterModel.BASE_HIP_HEIGHT = 5
MonsterModel.BASE_ROOT_SIZE = Vector3.new(4, 6, 4)
MonsterModel.HIP_HEIGHT = MonsterModel.BASE_HIP_HEIGHT * MonsterModel.SCALE
MonsterModel.ROOT_SIZE = MonsterModel.BASE_ROOT_SIZE * MonsterModel.SCALE
-- 머리가 앞으로 길게 나와 있어, 몸 전체(머리~등)의 한가운데가 Root 에 오도록 뼈대를 뒤로 옮긴다
MonsterModel.BASE_BODY_BACK = 4.5
-- 몸을 통째로 감싸는 원기둥 반지름. 벽은 이 안으로 못 들어온다 → 몸이 벽에 묻히지 않는다
MonsterModel.BASE_BODY_RADIUS = 11
MonsterModel.BODY_RADIUS = MonsterModel.BASE_BODY_RADIUS * MonsterModel.SCALE
-- 원기둥은 맵(WORLD_GROUP)에만 막히고 플레이어는 밀지 않는다 (WorldService 가 그룹을 등록)
MonsterModel.BODY_GROUP = "MonsterBody"
MonsterModel.WORLD_GROUP = "World"
MonsterModel.ROOT_GROUP = "MonsterRoot" -- AI 괴물의 발. 바닥·플레이어와 부딪히고 옥수수만 통과한다

local SKIN = Color3.fromRGB(74, 31, 27)
local SHADE = Color3.fromRGB(42, 20, 17)
local BONE = Color3.fromRGB(181, 165, 149)
local WINE = Color3.fromRGB(62, 10, 20)
local TEETH = Color3.fromRGB(216, 207, 194)
local GILL = Color3.fromRGB(18, 5, 10)

local rad = math.rad

local function newPart(name: string, size: Vector3, color: Color3, parent: Instance, mesh: Enum.MeshType?): BasePart
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Color = color
	part.Material = Enum.Material.SmoothPlastic
	part.Reflectance = 0.04 -- 젖은 광택 (발광 없음)
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Massless = true
	part.CastShadow = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	if mesh then
		local special = Instance.new("SpecialMesh")
		special.MeshType = mesh
		special.Parent = part
	end
	part.Parent = parent
	return part
end

-- 관절. c1 은 자식 파트 안에서의 관절 위치(보통 위쪽 끝)
local function joint(name: string, part0: BasePart, part1: BasePart, c0: CFrame, c1: CFrame?): Motor6D
	local motor = Instance.new("Motor6D")
	motor.Name = name
	motor.Part0 = part0
	motor.Part1 = part1
	motor.C0 = c0
	motor.C1 = c1 or CFrame.identity
	motor.Parent = part0
	part1.CFrame = part0.CFrame * c0 * (c1 or CFrame.identity):Inverse()
	return motor
end

-- 움직이지 않는 장식 (가시·갈비뼈·이빨 등)
local function attach(part0: BasePart, part1: BasePart, offset: CFrame)
	part1.CFrame = part0.CFrame * offset
	local weld = Instance.new("Weld")
	weld.Part0 = part0
	weld.Part1 = part1
	weld.C0 = offset
	weld.Parent = part1
end

local function top(size: Vector3): CFrame
	return CFrame.new(0, size.Y / 2, 0)
end

local function bottom(size: Vector3): CFrame
	return CFrame.new(0, -size.Y / 2, 0)
end

local function addClaws(hand: BasePart, model: Instance, count: number, length: number, spread: number, prefix: string)
	for i = 1, count do
		local t = if count > 1 then (i - 1) / (count - 1) - 0.5 else 0
		local finger = newPart(`{prefix}Finger{i}`, Vector3.new(0.22, length, 0.22), SKIN, model)
		attach(
			hand,
			finger,
			CFrame.new(t * hand.Size.X, -hand.Size.Y / 2, 0)
				* CFrame.Angles(rad(-12), 0, rad(t * spread))
				* CFrame.new(0, -length / 2, 0)
		)
		local claw = newPart(`{prefix}Claw{i}`, Vector3.new(0.18, length * 0.55, 0.18), BONE, model)
		attach(
			finger,
			claw,
			CFrame.new(0, -length / 2, 0) * CFrame.Angles(rad(-25), 0, 0) * CFrame.new(0, -length * 0.25, 0)
		)
	end
end

local function buildArm(model: Instance, chest: BasePart, side: number, long: boolean)
	local prefix = if side < 0 then "L" else "R"
	local upperSize = Vector3.new(0.95, 4.6, 0.95)
	local upper = newPart(`{prefix}UpperArm`, upperSize, SKIN, model)
	joint(
		`{prefix}Shoulder`,
		chest,
		upper,
		CFrame.new(side * 2.5, 1.1, 0.2) * CFrame.Angles(rad(72), 0, rad(side * 10)),
		top(upperSize)
	)
	local elbow = newPart(`{prefix}ElbowKnob`, Vector3.new(1.3, 1.3, 1.3), SHADE, model, Enum.MeshType.Sphere)
	attach(upper, elbow, bottom(upperSize))

	local foreSize = Vector3.new(0.75, 5, 0.75)
	local fore = newPart(`{prefix}Forearm`, foreSize, SKIN, model)
	joint(`{prefix}Elbow`, upper, fore, bottom(upperSize) * CFrame.Angles(rad(-18), 0, 0), top(foreSize))

	local handParent = fore
	local handParentSize = foreSize
	if long then
		-- 왼팔만 관절이 하나 더 있는 비대칭 팔
		local extraSize = Vector3.new(0.6, 1.8, 0.6)
		local extra = newPart(`{prefix}Extra`, extraSize, SKIN, model)
		joint(`{prefix}ExtraJoint`, fore, extra, bottom(foreSize) * CFrame.Angles(rad(20), 0, 0), top(extraSize))
		local knob = newPart(`{prefix}ExtraKnob`, Vector3.new(0.9, 0.9, 0.9), SHADE, model, Enum.MeshType.Sphere)
		attach(fore, knob, bottom(foreSize))
		handParent = extra
		handParentSize = extraSize
	end

	local handSize = Vector3.new(1.3, 0.5, 1)
	local hand = newPart(`{prefix}Hand`, handSize, SHADE, model)
	joint(`{prefix}Wrist`, handParent, hand, bottom(handParentSize), top(handSize))
	addClaws(hand, model, 4, if long then 2.4 else 2.1, 50, prefix)
end

local function buildLeg(model: Instance, pelvis: BasePart, side: number)
	local prefix = if side < 0 then "L" else "R"
	local thighSize = Vector3.new(1.15, 4.2, 1.15)
	local thigh = newPart(`{prefix}Thigh`, thighSize, SKIN, model)
	joint(
		`{prefix}Hip`,
		pelvis,
		thigh,
		CFrame.new(side * 1.25, -0.6, 0) * CFrame.Angles(rad(-35), 0, 0),
		top(thighSize)
	)
	local knee = newPart(`{prefix}KneeKnob`, Vector3.new(1.4, 1.4, 1.4), SHADE, model, Enum.MeshType.Sphere)
	attach(thigh, knee, bottom(thighSize))

	-- 역관절: 정강이는 뒤로 꺾인다
	local shinSize = Vector3.new(0.8, 4.4, 0.8)
	local shin = newPart(`{prefix}Shin`, shinSize, SKIN, model)
	joint(`{prefix}Knee`, thigh, shin, bottom(thighSize) * CFrame.Angles(rad(70), 0, 0), top(shinSize))

	local footSize = Vector3.new(0.6, 2.2, 0.6)
	local foot = newPart(`{prefix}Foot`, footSize, SKIN, model)
	joint(`{prefix}Ankle`, shin, foot, bottom(shinSize) * CFrame.Angles(rad(-45), 0, 0), top(footSize))
	local heel = newPart(`{prefix}HeelKnob`, Vector3.new(0.9, 0.9, 0.9), SHADE, model, Enum.MeshType.Sphere)
	attach(shin, heel, bottom(shinSize))

	for i = 1, 3 do
		local t = (i - 2) * 0.35
		local toe = newPart(`{prefix}Toe{i}`, Vector3.new(0.2, 1.4, 0.2), BONE, model)
		attach(
			foot,
			toe,
			CFrame.new(t, -footSize.Y / 2, 0) * CFrame.Angles(rad(-70), 0, t * 0.6) * CFrame.new(0, -0.7, 0)
		)
	end
	local spur = newPart(`{prefix}Spur`, Vector3.new(0.2, 0.9, 0.2), BONE, model)
	attach(foot, spur, CFrame.new(0, -footSize.Y / 2, 0) * CFrame.Angles(rad(60), 0, 0) * CFrame.new(0, -0.45, 0))
end

local function buildHead(model: Instance, neck: BasePart, neckSize: Vector3)
	local headSize = Vector3.new(2.2, 3.8, 1.7)
	local head = newPart("Head", headSize, SKIN, model, Enum.MeshType.Sphere)
	joint("NeckJoint", neck, head, bottom(neckSize), CFrame.new(0, 1.6, 0.2))

	-- 입 안쪽: 얼굴이 열리면 보이는 젖은 와인색 속살과 바늘 이빨
	local maw = newPart("Maw", Vector3.new(1.1, 3.3, 0.5), WINE, model, Enum.MeshType.Sphere)
	attach(head, maw, CFrame.new(0, 0, -0.55))
	for side = -1, 1, 2 do
		for i = 1, 7 do
			local tooth = newPart("Tooth", Vector3.new(0.08, 0.08, 0.38), TEETH, model)
			local y = -1.35 + (i - 1) * 0.45
			attach(head, tooth, CFrame.new(side * 0.42, y, -0.75) * CFrame.Angles(0, rad(side * 60), 0))
		end
	end

	-- 얼굴 반쪽 두 개: 바깥쪽 끝을 경첩으로 문짝처럼 열린다
	for side = -1, 1, 2 do
		local prefix = if side < 0 then "L" else "R"
		local faceSize = Vector3.new(1.15, 3.7, 0.9)
		local face = newPart(`{prefix}Face`, faceSize, SKIN, model, Enum.MeshType.Sphere)
		joint(`{prefix}FaceHinge`, head, face, CFrame.new(side * 1.05, 0, -0.55), CFrame.new(side * 0.55, 0, 0))
		-- 퇴화한 눈 자리: 가죽으로 덮여 움푹 꺼진 자국
		local socket = newPart(`{prefix}Socket`, Vector3.new(0.45, 0.25, 0.1), SHADE, model, Enum.MeshType.Sphere)
		attach(face, socket, CFrame.new(side * 0.05, 0.75, -0.42))
	end

	-- 아래턱: 3단계에서 가슴까지 빠진다
	local jawSize = Vector3.new(1.3, 1.6, 0.8)
	local jaw = newPart("Jaw", jawSize, SHADE, model, Enum.MeshType.Sphere)
	joint("JawHinge", head, jaw, CFrame.new(0, -1.6, -0.3), top(jawSize))
	for i = 1, 3 do
		local tendril = newPart(`Tendril{i}`, Vector3.new(0.12, 1.6, 0.12), Color3.fromRGB(201, 179, 166), model)
		attach(jaw, tendril, CFrame.new((i - 2) * 0.3, 0, -0.35) * CFrame.Angles(rad(-30), 0, (i - 2) * 0.4))
		tendril:SetAttribute("StageThree", true) -- 3단계에서만 보임 (클라이언트가 투명도 조절)
		tendril.Transparency = 1
	end
end

-- 메시 모델을 Root 에 붙인다. 템플릿의 CFrame 은 Root 중심 기준으로 저장돼 있다
-- 살(메시)은 뼈가 들어 있는 RootPart 에 Motor6D 로 이어야 뼈를 따라 움직인다 (용접하면 굳어 버린다)
local function buildMesh(model: Model, root: BasePart, template: Instance)
	local mesh = template:Clone()
	local skeleton = mesh:FindFirstChild("RootPart") :: BasePart
	local skeletonOffset = skeleton.CFrame
	for _, part in mesh:GetChildren() do
		if part:IsA("BasePart") then
			local offset = part.CFrame
			part.Parent = model
			if part == skeleton then
				attach(root, part, CFrame.new(0, 0, MonsterModel.BASE_BODY_BACK) * offset)
			else
				part.CFrame = root.CFrame * offset
				local motor = Instance.new("Motor6D")
				motor.Name = `{part.Name}Skin`
				motor.Part0 = skeleton
				motor.Part1 = part
				motor.C0 = skeletonOffset:ToObjectSpace(offset)
				motor.Parent = part
			end
		end
	end
	mesh:Destroy()
end

local function buildBlocks(model: Model, root: BasePart)
	local pelvisSize = Vector3.new(3, 2, 2.6)
	local pelvis = newPart("Pelvis", pelvisSize, SKIN, model)
	joint("RootJoint", root, pelvis, CFrame.new(0, 1, 1.4 + MonsterModel.BASE_BODY_BACK))

	-- 척추: 낫처럼 앞으로 굽는다
	local spineSize = Vector3.new(2.6, 5, 2.3)
	local spine = newPart("Spine", spineSize, SKIN, model)
	joint("Waist", pelvis, spine, CFrame.new(0, 0.8, -0.3) * CFrame.Angles(rad(-55), 0, 0), bottom(spineSize))

	local chestSize = Vector3.new(4.4, 3.6, 3)
	local chest = newPart("Chest", chestSize, SKIN, model)
	joint("Torso", spine, chest, top(spineSize) * CFrame.Angles(rad(-25), 0, 0), bottom(chestSize))

	-- 등 가시 (척추 + 가슴 뒷면)
	for i = 1, 6 do
		local spike = newPart("Spike", Vector3.new(0.35, 0.35, 1.1), BONE, model)
		attach(spine, spike, CFrame.new(0, -2.2 + i * 0.75, 1.25) * CFrame.Angles(rad(-20), 0, 0))
	end
	for i = 1, 4 do
		local spike = newPart("Spike", Vector3.new(0.4, 0.4, 1.3), BONE, model)
		attach(chest, spike, CFrame.new(0, -1.4 + i * 0.7, 1.6) * CFrame.Angles(rad(-20), 0, 0))
	end
	-- 견갑골 판
	for side = -1, 1, 2 do
		local blade = newPart("ShoulderBlade", Vector3.new(1.8, 2.8, 0.35), SHADE, model)
		attach(chest, blade, CFrame.new(side * 1.3, 0.2, 1.55) * CFrame.Angles(rad(15), rad(side * 20), 0))
	end
	-- 피부를 뚫고 나온 갈비뼈
	for side = -1, 1, 2 do
		for i = 1, 4 do
			local rib = newPart("Rib", Vector3.new(0.22, 0.22, 2.4), BONE, model)
			attach(chest, rib, CFrame.new(side * 2.25, -1.3 + i * 0.6, -0.1) * CFrame.Angles(0, rad(side * 8), 0))
		end
	end

	-- 목: 가슴 앞끝에서 아래로 늘어져 머리가 어깨선 아래에 매달린다
	local neckSize = Vector3.new(1.1, 3.2, 1.1)
	local neck = newPart("Neck", neckSize, SKIN, model)
	joint("NeckBase", chest, neck, top(chestSize) * CFrame.Angles(rad(117), 0, 0), top(neckSize))
	-- 소리를 듣는 아가미 틈
	for side = -1, 1, 2 do
		for i = 1, 4 do
			local gill = newPart("Gill", Vector3.new(0.08, 0.12, 0.6), GILL, model)
			attach(neck, gill, CFrame.new(side * 0.56, 1.1 - i * 0.55, 0))
			gill:SetAttribute("Gill", true)
		end
	end

	buildHead(model, neck, neckSize)
	buildArm(model, chest, -1, true)
	buildArm(model, chest, 1, false)
	buildLeg(model, pelvis, -1)
	buildLeg(model, pelvis, 1)
end

-- 벽 충돌용 원기둥. 어느 쪽으로 돌아도 모양이 같아서 제자리에서 돌 때도 벽에 끼지 않는다
local function addBumper(model: Model, root: BasePart)
	local bumper = newPart(
		"Bumper",
		Vector3.new(12.5, MonsterModel.BASE_BODY_RADIUS * 2, MonsterModel.BASE_BODY_RADIUS * 2),
		SKIN,
		model
	) :: Part
	bumper.Shape = Enum.PartType.Cylinder
	bumper.Transparency = 1
	bumper.CastShadow = false
	bumper.CanCollide = true
	bumper.CollisionGroup = MonsterModel.BODY_GROUP
	bumper.CustomPhysicalProperties = PhysicalProperties.new(0.01, 0, 0, 100, 100) -- 벽을 따라 미끄러지게
	attach(root, bumper, CFrame.new(0, -0.25, 0) * CFrame.Angles(0, 0, rad(90)))
end

-- withHumanoid: 서버 AI 괴물이면 true (Humanoid 로 길찾기·이동), 변신용이면 false
function MonsterModel.build(withHumanoid: boolean): Model
	local model = Instance.new("Model")
	model.Name = "Hollowmaw"
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic -- 관절이 한 번에 다 도착하도록

	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = MonsterModel.BASE_ROOT_SIZE
	root.Transparency = 1
	root.CanCollide = withHumanoid
	root.CanQuery = false
	root.CanTouch = withHumanoid
	if withHumanoid then
		root.CollisionGroup = MonsterModel.ROOT_GROUP
	end
	root.Parent = model
	model.PrimaryPart = root

	local template = script.Parent:FindFirstChild("HollowmawMesh")
	if template then
		buildMesh(model, root, template)
	else
		buildBlocks(model, root)
	end
	addBumper(model, root)
	model:ScaleTo(MonsterModel.SCALE)

	if withHumanoid then
		local humanoid = Instance.new("Humanoid")
		humanoid.HipHeight = MonsterModel.HIP_HEIGHT
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		humanoid.BreakJointsOnDeath = false
		humanoid.RequiresNeck = false
		humanoid.Parent = model
		local animator = Instance.new("Animator")
		animator.Parent = humanoid
	end

	model:SetAttribute("State", "Idle")
	model:SetAttribute("Mouth", 0)
	return model
end

return MonsterModel
