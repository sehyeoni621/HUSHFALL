--!strict
-- 입력: 웅크리기(C/Ctrl), 달리기(Shift 누르는 동안), 손전등(F), 병 던지기(Q)
-- 모바일은 화면 버튼. 실제 속도·소음은 서버가 정한다
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Shared.Remotes)

local LocaleController = require(script.Parent.LocaleController)

local InputController = {}

local player = Players.LocalPlayer
local crouching = false
local moveRemote: RemoteEvent
local throwRemote: RemoteEvent
local flashlightRemote: RemoteEvent

local function canAct(): boolean
	return player:GetAttribute("Role") == "Survivor" or player:GetAttribute("Role") == "Lobby"
end

-- 화면 가운데(또는 마우스)가 가리키는 지점
local function aimPoint(): Vector3?
	local camera = workspace.CurrentCamera
	if not camera then
		return nil
	end
	local mouse = player:GetMouse()
	local ray = if mouse
		then camera:ScreenPointToRay(mouse.X, mouse.Y)
		else camera:ViewportPointToRay(camera.ViewportSize.X / 2, camera.ViewportSize.Y / 2)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = if player.Character then { player.Character } else {}
	local result = workspace:Raycast(ray.Origin, ray.Direction * 200, params)
	return if result then result.Position else ray.Origin + ray.Direction * 40
end

function InputController.setCrouch(on: boolean)
	crouching = on
	moveRemote:FireServer("Crouch", on)
end

function InputController.isCrouching(): boolean
	return crouching
end

local function refreshTitles()
	ContextActionService:SetTitle("Crouch", LocaleController.t("input.crouch"))
	ContextActionService:SetTitle("Sprint", LocaleController.t("input.sprint"))
	ContextActionService:SetTitle("Flashlight", LocaleController.t("input.flashlight"))
	ContextActionService:SetTitle("Throw", LocaleController.t("input.throw"))
end

function InputController.init()
	moveRemote = Remotes.event("Move")
	throwRemote = Remotes.event("Throw")
	flashlightRemote = Remotes.event("Flashlight")

	ContextActionService:BindAction("Crouch", function(_, inputState)
		if inputState == Enum.UserInputState.Begin and canAct() then
			InputController.setCrouch(not crouching)
		end
		return Enum.ContextActionResult.Sink
	end, true, Enum.KeyCode.C, Enum.KeyCode.LeftControl, Enum.KeyCode.ButtonB)
	ContextActionService:SetPosition("Crouch", UDim2.new(1, -150, 1, -130))

	ContextActionService:BindAction("Sprint", function(_, inputState)
		if not canAct() then
			return Enum.ContextActionResult.Pass
		end
		if inputState == Enum.UserInputState.Begin then
			if crouching then
				InputController.setCrouch(false)
			end
			moveRemote:FireServer("Sprint", true)
		elseif inputState == Enum.UserInputState.End or inputState == Enum.UserInputState.Cancel then
			moveRemote:FireServer("Sprint", false)
		end
		return Enum.ContextActionResult.Sink
	end, true, Enum.KeyCode.LeftShift, Enum.KeyCode.ButtonL3)
	ContextActionService:SetPosition("Sprint", UDim2.new(1, -230, 1, -90))

	ContextActionService:BindAction("Flashlight", function(_, inputState)
		if inputState == Enum.UserInputState.Begin and canAct() then
			flashlightRemote:FireServer()
		end
		return Enum.ContextActionResult.Sink
	end, true, Enum.KeyCode.F, Enum.KeyCode.ButtonY)
	ContextActionService:SetPosition("Flashlight", UDim2.new(1, -150, 1, -210))

	ContextActionService:BindAction("Throw", function(_, inputState)
		if inputState == Enum.UserInputState.Begin and player:GetAttribute("Role") == "Survivor" then
			local target = aimPoint()
			if target then
				throwRemote:FireServer(target)
			end
		end
		return Enum.ContextActionResult.Sink
	end, true, Enum.KeyCode.Q, Enum.KeyCode.ButtonX)
	ContextActionService:SetPosition("Throw", UDim2.new(1, -230, 1, -170))

	refreshTitles()
	LocaleController.onChanged(refreshTitles)

	player:GetAttributeChangedSignal("Role"):Connect(function()
		crouching = false
	end)
end

return InputController
