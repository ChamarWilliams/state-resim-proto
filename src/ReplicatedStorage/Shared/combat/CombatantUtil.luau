--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatantUtil = {}

local NPCRegistry = nil
if RunService:IsServer() then
	local ServerScriptService = game:GetService("ServerScriptService")
	NPCRegistry = require(ServerScriptService.Server.npc.NPCRegistry)
end

function CombatantUtil.GetCharacterFromInstance(instance: Instance?): Model?
	if not instance then return nil end
	if instance:IsA("Player") then
		return instance.Character
	end
	if instance:IsA("Model") then
		return instance
	end
	return instance:FindFirstAncestorOfClass("Model")
end

function CombatantUtil.GetPlayerFromCharacter(character: Model?): Player?
	if not character then return nil end
	return Players:GetPlayerFromCharacter(character)
end

function CombatantUtil.IsPlayerCharacter(character: Model?): boolean
	if not character then return false end
	return Players:GetPlayerFromCharacter(character) ~= nil
end

function CombatantUtil.IsNPC(character: Model?): boolean
	if not character then return false end

	if RunService:IsServer() then
		return NPCRegistry ~= nil and NPCRegistry.IsNPC(character)
	end

	return character:GetAttribute("NPC_ID") ~= nil
end

function CombatantUtil.GetCombatantIdFromCharacter(character: Model?): string?
	if not character then return nil end

	local player = Players:GetPlayerFromCharacter(character)
	if player then
		return tostring(player.Name)
	end

	if RunService:IsServer() then
		if NPCRegistry then
			return NPCRegistry.GetIdFromModel(character)
		end
		return nil
	end

	local npcId = character:GetAttribute("NPC_ID")
	if npcId ~= nil then
		return tostring(npcId)
	end

	return nil
end

function CombatantUtil.GetCombatantId(agent: any): string?
	if typeof(agent) == "string" then
		return agent
	end

	if typeof(agent) ~= "Instance" then
		return nil
	end

	if agent:IsA("Player") then
		return tostring(agent.UserId)
	end

	local character = CombatantUtil.GetCharacterFromInstance(agent)
	return CombatantUtil.GetCombatantIdFromCharacter(character)
end

function CombatantUtil.GetCharacterFromCombatantId(id: string): Model?
	for _, player in ipairs(Players:GetPlayers()) do
		if tostring(player.UserId) == tostring(id) then
			return player.Character
		end
	end

	if RunService:IsServer() then
		if NPCRegistry then
			local npc = NPCRegistry.GetById(tostring(id))
			return npc and npc.Model or nil
		end
		return nil
	end

	for _, obj in ipairs(workspace:GetDescendants()) do
		if obj:IsA("Model") and tostring(obj:GetAttribute("NPC_ID")) == tostring(id) then
			return obj
		end
	end

	return nil
end

function CombatantUtil.GetHumanoid(character: Model?): Humanoid?
	if not character then return nil end
	return character:FindFirstChildOfClass("Humanoid")
end

function CombatantUtil.GetRoot(character: Model?): BasePart?
	if not character then return nil end
	return character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

return CombatantUtil