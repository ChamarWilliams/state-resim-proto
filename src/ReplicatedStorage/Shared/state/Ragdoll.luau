--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)

local RagdollClient = {}

local function push(torso: BasePart)
	torso:ApplyImpulse(torso.CFrame.LookVector * -100)
end

function RagdollClient:Init(character: Model)
	local torso = character:WaitForChild("Torso") :: BasePart
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid

	StateManager:OnState(function(stateName: string, value: any, isAdded: boolean)
		if stateName ~= "Ragdoll" then return end

		if isAdded then
			humanoid:ChangeState(Enum.HumanoidStateType.Ragdoll)
			humanoid:SetStateEnabled(Enum.HumanoidStateType.GettingUp, false)
			push(torso)
		else
			humanoid:SetStateEnabled(Enum.HumanoidStateType.GettingUp, true)
			humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
		end
	end)

	humanoid.Died:Connect(function()
		push(torso)
	end)
end

return RagdollClient