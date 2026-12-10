--!strict
local BaseNPC = require(script.Parent.Parent.BaseNPC)
local ServerScriptService = game:GetService("ServerScriptService")

local NPCVanguard = require(script.Parent.Parent.npcActions.form.NPCVanguard)
local NPCSingleEquip = require(script.Parent.Parent.npcActions.equip.NPCSingleEquip)
local StateManager = require(game:GetService("ReplicatedStorage").Shared.state.StateManager)

local StandingAggressor = {}
StandingAggressor.__index = StandingAggressor
setmetatable(StandingAggressor, BaseNPC)

local DETECT_RANGE = 35
local ATTACK_RANGE = 12

function StandingAggressor.new(model, config)
	local self = BaseNPC.new(model, config)
	return setmetatable(self, StandingAggressor)
end

function StandingAggressor:CanFaceTarget(): boolean
	return true
end

function StandingAggressor:HasTargetInRange(range: number): boolean
	if not self.Target then return false end
	local targetChar = self.Target.Character
	if not targetChar then return false end

	local targetRoot = targetChar:FindFirstChild("HumanoidRootPart")
	local targetHum = targetChar:FindFirstChildOfClass("Humanoid")
	if not targetRoot or not targetHum or targetHum.Health <= 0 then
		return false
	end

	return (targetRoot.Position - self.Root.Position).Magnitude <= range
end

function StandingAggressor:EnsureCombatReady()
	local equippedID = self.Model:GetAttribute("EquippedWeaponID")

	if not equippedID or equippedID == "None" or equippedID == "nil" then
		NPCSingleEquip.RequestEquip(self.Model, "Primary")
	end

	if not StateManager:GetServerState(self.Model.Name, "Ignited") then
		NPCSingleEquip.RequestIgnite(self.Model)
	end
end

function StandingAggressor:OnDecision()
	if not self.Target then
		self:AcquireTarget()
		return
	end

	if not self:HasTargetInRange(DETECT_RANGE) then
		return
	end

	self:EnsureCombatReady()

	local targetChar = self.Target.Character
	if not targetChar then return end

	if self:HasTargetInRange(ATTACK_RANGE) then
		local targetIsBlocking = StateManager:GetServerState(targetChar.Name, "Blocking")

		if targetIsBlocking then
			NPCVanguard.HeavyAttack(self.Model)
		else
			NPCVanguard.LightAttack(self.Model)
		end
	end
end

return StandingAggressor