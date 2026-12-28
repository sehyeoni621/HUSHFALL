--!strict
-- 클라이언트 진입점
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local CatchSceneController = require(script.Controllers.CatchSceneController)
local FxController = require(script.Controllers.FxController)
local HudController = require(script.Controllers.HudController)
local InputController = require(script.Controllers.InputController)
local LobbyController = require(script.Controllers.LobbyController)
local LocaleController = require(script.Controllers.LocaleController)
local MonsterAnimController = require(script.Controllers.MonsterAnimController)

LocaleController.init() -- 다른 화면이 글을 만들기 전에 언어부터 정한다
FxController.init()
HudController.init()
LobbyController.init()
InputController.init()
MonsterAnimController.init()
CatchSceneController.init()

Remotes.event("Notify").OnClientEvent:Connect(function(key: string, args: any, color: Color3?)
	HudController.toast(LocaleController.t(key, if typeof(args) == "table" then args else nil), color)
end)

-- VIP 채팅 태그
TextChatService.OnIncomingMessage = function(message: TextChatMessage)
	local properties = Instance.new("TextChatMessageProperties")
	local source = message.TextSource
	local speaker = source and Players:GetPlayerByUserId(source.UserId)
	if speaker and speaker:GetAttribute("VIP") then
		properties.PrefixText = `<font color="#E2836F">[VIP]</font> {message.PrefixText}`
	end
	return properties
end

print("[Client] HUSHFALL 초기화 완료")
