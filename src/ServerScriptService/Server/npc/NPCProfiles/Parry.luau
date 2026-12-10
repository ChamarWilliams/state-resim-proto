--!strict
local BaseNPC = require(script.Parent.Parent.BaseNPC)

local NPCVanguard = require(script.Parent.Parent.npcActions.form.NPCVanguard)
local NPCSingleEquip = require(script.Parent.Parent.npcActions.equip.NPCSingleEquip)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local CombatantUtil = require(ReplicatedStorage.Shared.combat.CombatantUtil)

local Parry = {}
Parry.__index = Parry
setmetatable(Parry, BaseNPC)

local DETECT_RANGE = 35
local DECISION_INTERVAL = 1 / 30

local function getCombatantId(character: Model): string
	return CombatantUtil.GetCombatantIdFromCharacter(character) or character.Name
end

local function hasState(character: Model, stateName: string): boolean
	local id = getCombatantId(character)
	local npcId = character:GetAttribute("NPC_ID")
	return StateManager:GetServerState(id, stateName) ~= nil
		or StateManager:GetServerState(character.Name, stateName) ~= nil
		or (npcId ~= nil and StateManager:GetServerState(tostring(npcId), stateName) ~= nil)
end

local function isParryableAttack(character: Model): boolean
	if hasState(character, "Critical") then
		return false
	end

	return hasState(character, "Swinging")
end

function Parry.new(model, config)
	local self = BaseNPC.new(model, config)
	self.Config.ReactionTime = DECISION_INTERVAL
	self.NextDecisionTime = 0
	return setmetatable(self, Parry)
end

function Parry:CanFaceTarget(): boolean
	return false
end

function Parry:HasTargetInRange(range: number): boolean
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

function Parry:EnsureCombatReady()
	local equippedID = self.Model:GetAttribute("EquippedWeaponID")

	if not equippedID or equippedID == "None" or equippedID == "nil" then
		NPCSingleEquip.RequestEquip(self.Model, "Primary")
	end

	if not hasState(self.Model, "Ignited") then
		NPCSingleEquip.RequestIgnite(self.Model)
	end
end

function Parry:OnDecision()
	local now = workspace:GetServerTimeNow()
	if now < (self.NextDecisionTime or 0) then
		return
	end
	self.NextDecisionTime = now + DECISION_INTERVAL

	if not self.Target then
		self:AcquireTarget()
		return
	end

	if not self:HasTargetInRange(DETECT_RANGE) then
		self:AcquireTarget()
		NPCVanguard.EndConstantParry(self.Model)
		return
	end

	self:EnsureCombatReady()
	local targetCharacter = self.Target and self.Target.Character
	if targetCharacter and isParryableAttack(targetCharacter) and not NPCVanguard.IsParryOnCooldown(self.Model) then
		NPCVanguard.StartConstantParry(self.Model)
	else
		NPCVanguard.EndConstantParry(self.Model)
	end
end

return Parry
