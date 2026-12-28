--!strict
-- 언어: Roblox 계정 언어가 한국어면 한국어, 아니면 영어. 직접 바꾸면 서버에 저장된다
local LocalizationService = game:GetService("LocalizationService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local LocaleController = {}

local language: Locale.Language = "en"
local chosenHere = false
local changedCallbacks: { () -> () } = {}

function LocaleController.t(key: string, args: Locale.Args?): string
	return Locale.get(language, key, args)
end

-- 언어 전환 버튼에 쓸 이름. 바꿀 언어를 그 언어로 적는다
function LocaleController.otherName(): string
	return if language == "ko" then "English" else "한국어"
end

function LocaleController.onChanged(callback: () -> ())
	table.insert(changedCallbacks, callback)
end

-- 서버가 만든 ProximityPrompt 는 ActionKey·ObjectKey 속성을 보고 이 화면에서만 번역한다
local function translatePrompt(item: Instance)
	if not item:IsA("ProximityPrompt") then
		return
	end
	local actionKey = item:GetAttribute("ActionKey")
	local objectKey = item:GetAttribute("ObjectKey")
	if typeof(actionKey) == "string" then
		item.ActionText = LocaleController.t(actionKey)
	end
	if typeof(objectKey) == "string" then
		item.ObjectText = LocaleController.t(objectKey)
	end
end

local function apply(value: Locale.Language)
	if value == language then
		return
	end
	language = value
	for _, item in workspace:GetDescendants() do
		translatePrompt(item)
	end
	for _, callback in changedCallbacks do
		callback()
	end
end

function LocaleController.toggle()
	chosenHere = true
	apply(if language == "ko" then "en" else "ko")
	Remotes.event("SetLanguage"):FireServer(language)
end

-- 다른 컨트롤러보다 먼저 호출
function LocaleController.init()
	if string.sub(string.lower(LocalizationService.RobloxLocaleId), 1, 2) == "ko" then
		language = "ko"
	end
	for _, item in workspace:GetDescendants() do
		translatePrompt(item)
	end
	workspace.DescendantAdded:Connect(translatePrompt)
	-- 지난번에 직접 고른 언어가 저장돼 있으면 그 언어로
	Remotes.event("State").OnClientEvent:Connect(function(state)
		if not chosenHere and Locale.isLanguage(state.language) then
			apply(state.language)
		end
	end)
end

return LocaleController
