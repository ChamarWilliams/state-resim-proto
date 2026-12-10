--!strict

--| Services |--
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

--| Modules |--
local CombatLockService = require(ReplicatedStorage.Shared.combat.CombatLockService)
local Cooldowns = require(ReplicatedStorage.Shared.cooldown.cooldowns)
local SpeedService = require(ReplicatedStorage.Shared.speed.speed)
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)

--| Variables |--
local Player = Players.LocalPlayer
local Network = require(Player:WaitForChild("PlayerScripts").Client.services.NetworkService.client)

--| Constants |--
local CARRY_COOLDOWN = 0.75
local CARRY_SPEED_MULTIPLIER = 0.72
local MAX_CARRY_DISTANCE = 8
local MAX_VERTICAL_DISTANCE = 5

--| Tables |--
local Carry = {}
Carry.Cooldown = CARRY_COOLDOWN

--| Local Functions |--
local function getClosestKnocked(character: Model): Model?
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local alive = Workspace:FindFirstChild("Alive")
	if not root or not alive then
		return nil
	end

	local closest: Model? = nil
	local closestDistance = MAX_CARRY_DISTANCE

	for _, candidate in ipairs(alive:GetChildren()) do
		if not candidate:IsA("Model") or candidate == character then
			continue
		end

		local targetRoot = candidate:FindFirstChild("HumanoidRootPart") :: BasePart?
		local targetHumanoid = candidate:FindFirstChildOfClass("Humanoid")
		if not targetRoot or not targetHumanoid or targetHumanoid.Health <= 0 then
			continue
		end
		if not StateManager:IsInWindow(candidate, "Knocked") or StateManager:IsInWindow(candidate, "Carried") then
			continue
		end

		local offset = targetRoot.Position - root.Position
		local horizontalDistance = Vector2.new(offset.X, offset.Z).Magnitude
		if math.abs(offset.Y) <= MAX_VERTICAL_DISTANCE and horizontalDistance < closestDistance then
			closest = candidate
			closestDistance = horizontalDistance
		end
	end

	return closest
end

local function setLocalCarrySpeed(character: Model, stateName: string, enabled: boolean)
	if enabled and stateName == "Carrying" then
		SpeedService:AddModifier(character, "Carrying", "Mult", CARRY_SPEED_MULTIPLIER)
	elseif enabled and stateName == "Carried" then
		SpeedService:AddModifier(character, "Carried", "Base", 0, 100)
	else
		SpeedService:RemoveModifier(character, stateName)
	end
end

--| Module Functions |--
function Carry:Start(character: Model)
	if Cooldowns:IsOnCooldown("Carry") then
		return
	end

	local isCarrying = StateManager:GetClientState("Carrying") ~= nil
	if not isCarrying then
		if StateManager:GetClientState("Stunned")
			or StateManager:GetClientState("Ragdoll")
			or StateManager:GetClientState("Knocked")
			or StateManager:GetClientState("BeingGripped")
			or StateManager:GetClientState("Carried")
			or CombatLockService:ShouldForceCancel()
		then
			return
		end

		if StateManager:GetClientState("Action") then
			return
		end
	end

	local target = if isCarrying then nil else getClosestKnocked(character)
	if not isCarrying and not target then
		return
	end

	Cooldowns:StartCooldown("Carry", CARRY_COOLDOWN)
	Network:SendAction("Combat", "Carry", {
		Category = "interactions",
		Style = "Carry",
		TargetId = target and target.Name or nil,
		Timestamp = Workspace:GetServerTimeNow(),
	})
end

StateManager:OnState(function(stateName, _, isAdded)
	if stateName ~= "Carrying" and stateName ~= "Carried" then
		return
	end

	local character = Player.Character
	if character then
		setLocalCarrySpeed(character, stateName, isAdded)
	end
end)

Player.CharacterRemoving:Connect(function(character)
	SpeedService:RemoveModifier(character, "Carrying")
	SpeedService:RemoveModifier(character, "Carried")
end)

StateManager.ReconciliationSignal:Connect(function(reconcileType, data, isMine, isAction)
	if not isMine or not isAction or reconcileType ~= "Action" or data.ActionName ~= "Carry" then
		return
	end

	if data.ActionType == "Cancel" then
		Cooldowns:ClearLocal("Carry")
	end
end)

return Carry
