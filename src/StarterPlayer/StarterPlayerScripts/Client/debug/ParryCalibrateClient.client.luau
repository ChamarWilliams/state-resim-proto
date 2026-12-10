--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Vanguard = require(ReplicatedStorage.Shared.actionModules.combat.forms["Vanguard"])
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local AnimationBroadcast = Remotes:WaitForChild("AnimationBroadcast") :: RemoteEvent
local ArmEvent = Remotes:WaitForChild("ParryCalibrateArm") :: RemoteEvent

local ASSUMED_HIT_DELAY_SECONDS = 0.22
local REACTION_LEAD_SECONDS = 0.03

local localPlayer = Players.LocalPlayer
local armedDummy: Model? = nil
local armedToken = 0

local function reactToSwing()
	local character = localPlayer.Character
	if not character then return end

	task.wait(math.max(0, ASSUMED_HIT_DELAY_SECONDS - REACTION_LEAD_SECONDS))

	Vanguard:Tertiary(character, Enum.UserInputState.Begin)
	task.wait(0.05)
	Vanguard:Tertiary(character, Enum.UserInputState.End)
end

ArmEvent.OnClientEvent:Connect(function(dummy: Model?)
	armedToken += 1
	armedDummy = dummy
end)

AnimationBroadcast.OnClientEvent:Connect(function(data: any)
	if not armedDummy then return end
	if typeof(data) ~= "table" then return end
	if data.Character ~= armedDummy then return end
	if data.Action ~= "Play" then return end

	local name = tostring(data.Name or "")
	if not string.find(name, "Swing") then return end

	armedDummy = nil
	task.spawn(reactToSwing)
end)
