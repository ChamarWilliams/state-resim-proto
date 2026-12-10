--!strict

--| Services |--
local ReplicatedStorage = game:GetService("ReplicatedStorage")

--| Modules |--
local BaseNPC = require(script.Parent.Parent.BaseNPC)
local NPCMovement = require(script.Parent.Parent.npcActions.movement.NPCMovement)
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)

--| Module |--
local Dodge = {}
Dodge.__index = Dodge
setmetatable(Dodge, BaseNPC)

function Dodge.new(model: Model, config: any)
	return setmetatable(BaseNPC.new(model, config), Dodge)
end

function Dodge:CanFaceTarget(): boolean
	return true
end

function Dodge:OnDecision()
	if not self.Target or not self.Target.Character then
		self:AcquireTarget()
		return
	end

	local targetRoot = self.Target.Character:FindFirstChild("HumanoidRootPart")
	if not targetRoot or not targetRoot:IsA("BasePart") then
		return
	end

	local attacking = StateManager:GetServerState(self.Target.Character.Name, "Swinging")
		or StateManager:GetServerState(self.Target.Character.Name, "Critical")
	if attacking and (targetRoot.Position - self.Root.Position).Magnitude <= 16 then
		NPCMovement.Dodge(self.Model, targetRoot.Position)
	end
end

return Dodge
