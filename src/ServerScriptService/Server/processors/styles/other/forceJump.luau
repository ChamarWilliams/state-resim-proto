--!strict

--|| Services ||--
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

--|| Imports ||--
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local StatsService = require(ServerScriptService.Server.services.stats.stats)
local FXManager = require(ReplicatedStorage.Shared.fx.fxManager)
local ServerNetwork = require(ServerScriptService.Server.services.NetworkService.server)
local Cooldowns = require(ReplicatedStorage.Shared.cooldown.cooldowns)

local baseForceJump = {}
local FORCE_JUMP_COOLDOWN = 4

function baseForceJump.ForceJump(player: Player, data: any, jumpTick: number)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart
	local hum = char and char:FindFirstChildOfClass("Humanoid") :: Humanoid
	if not char or not root or not hum then return end

	local guid = char:GetAttribute("NPC_GUID") or char.Name

	if StateManager:GetServerState(guid, "Action") then return end
	if Cooldowns:Has(player, "ForceJump") then return false end

	local currentForce = StatsService.GetCurrent(player, "Force")
	if currentForce < 15 then 
		return false 
	end

	StatsService.IncrementCurrent(player, "Force", -15)
	Cooldowns:Start(player, "ForceJump", FORCE_JUMP_COOLDOWN)

	local JUMP_DURATION = 0.55 
	local jumpDistance = 10
	local BASE_SAFETY_BUFFER = 8.0

	local angle = data.angle or 180
	local direction = data.direction or "Back"
	local fxType = data.isAir and "Air" or "Ground"

	local durationTicks = math.ceil(JUMP_DURATION / ServerNetwork.TICK_DT)
	local endTick = ServerNetwork:GetTick() + durationTicks

	StateManager:AddState(guid, "ForceJumping", true, {EndTick = endTick})
	StateManager:AddState(guid, "Action", true, {EndTick = endTick})
	StateManager:AddState(guid, "NoLean", true, {EndTick = endTick})

	FXManager.Play("ForceJumpFX", char, { 
		Type = fxType, 
		ExcludePlayer = player 
	})

	local animName = "ForceJump" .. direction
	local animObj = ReplicatedStorage:FindFirstChild("Animations") and ReplicatedStorage.Animations:FindFirstChild(animName)

	if animObj then
		local animationId = animObj:IsA("Animation") and animObj.AnimationId or (animObj:FindFirstChildWhichIsA("Animation") and animObj:FindFirstChildWhichIsA("Animation").AnimationId)

		if animationId and animationId ~= "" then
			local trackId = "ForceJump_" .. tostring(player.UserId)

			ServerNetwork.remotes.AnimationBroadcast:FireAllClients({
				Action = "Play",
				AnimationId = animationId,
				TrackId = trackId,
				Character = char,
				StartServerTime = Workspace:GetServerTimeNow(),
				Speed = 1,
				BaseSpeed = 1,
				Priority = Enum.AnimationPriority.Action3,
				TransitionTime = 0.05,
			})
		end
	end

	local startPos = root.Position
	local startTime = os.clock()
	local cleaned = false

	local function cleanup()
		if cleaned then return end
		cleaned = true
		ServerNetwork:RemoveMovementOverride(player, "ForceJump")
		StateManager:AddState(guid, "ForceJumping", nil)
		StateManager:AddState(guid, "Action", nil)
		StateManager:AddState(guid, "NoLean", nil)
	end

	local function jumpValidator(_: number, currentPhysics: {Position: Vector3, Velocity: Vector3})
		local elapsed = os.clock() - startTime

		if elapsed >= JUMP_DURATION then
			cleanup()
			return true
		end

		local maxAllowedDist = jumpDistance + BASE_SAFETY_BUFFER
		local actualDist = (currentPhysics.Position - startPos).Magnitude

		if actualDist > maxAllowedDist then
			return false, root.CFrame 
		end

		return true
	end

	ServerNetwork:RegisterMovementOverride(player, {
		Name = "ForceJump",
		Fn = jumpValidator,
		SuppressCorrection = true,
		RefreshApprovedPosition = true,
	})

	return true
end

return baseForceJump
