--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local StatsService = require(ServerScriptService.Server.services.stats.stats)
local FXManager = require(ReplicatedStorage.Shared.fx.fxManager)
local Cooldowns = require(ReplicatedStorage.Shared.cooldown.cooldowns)
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)
local RemotesFolder = ReplicatedStorage:WaitForChild("Remotes")
local AnimationBroadcast = RemotesFolder:WaitForChild("AnimationBroadcast")

local baseDash = {}
local DASH_CONFIG = GameConfig.Movement.Dash
local DASH_COOLDOWN = GameConfig.Cooldowns.Dash

local function makeResult(accepted: boolean, reason: string?, extra: {[string]: any}?)
	local result = extra or {}
	result.accepted = accepted
	result.reason = reason
	return result
end

local function getNetwork(context: any?): any
	if context and context.network then
		return context.network
	end

	return require(ServerScriptService.Server.services.NetworkService.server)
end

local function getAnimationBroadcast(networkService: any): RemoteEvent
	if networkService and networkService.remotes and networkService.remotes.AnimationBroadcast then
		return networkService.remotes.AnimationBroadcast
	end

	return AnimationBroadcast :: RemoteEvent
end

local function getAnimationId(animName: string): string?
	local animFolder = ReplicatedStorage:FindFirstChild("Animations")
	local animObj = animFolder and animFolder:FindFirstChild(animName)
	if not animObj then return nil end

	local animationId
	if animObj:IsA("Animation") then
		animationId = animObj.AnimationId
	else
		local nested = animObj:FindFirstChildWhichIsA("Animation")
		if nested then
			animationId = nested.AnimationId
		end
	end

	if not animationId or animationId == "" then return nil end
	if string.find(animationId, "rbxassetid://", 1, true) then
		return animationId
	end

	local id = string.match(animationId, "%d+")
	if not id then return nil end
	return "rbxassetid://" .. id
end

function baseDash.Dash(player: Player, data: any, dashTick: number, context: any?)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local hum = char and char:FindFirstChildOfClass("Humanoid") :: Humanoid?
	if not char or not root or not hum then
		return makeResult(false, "CharacterNotReady")
	end

	local ServerNetwork = getNetwork(context)
	local guid = char:GetAttribute("NPC_GUID") or char.Name

	if StateManager:GetServerState(guid, "Action") then
		return makeResult(false, "AlreadyInAction")
	end
	if Cooldowns:Has(player, "Dash") then
		return makeResult(false, "DashCooldown", {
			remaining = Cooldowns:GetRemaining(player, "Dash"),
		})
	end

	local current = StatsService.GetCurrent(player, "DashCount")
	if current < 1 then
		return makeResult(false, "NoDashCharges")
	end
	StatsService.IncrementCurrent(player, "DashCount", -1)
	Cooldowns:Start(player, "Dash", DASH_COOLDOWN)

	local ROLL_TIME = DASH_CONFIG.RollTimeSeconds
	local ROLL_DISTANCE = DASH_CONFIG.RollDistance
	local BASE_SAFETY_BUFFER = DASH_CONFIG.BaseSafetyBuffer
	local FORWARD_EXTRA_BUFFER = DASH_CONFIG.ForwardExtraBuffer
	local END_GRACE = DASH_CONFIG.EndGraceSeconds

	local IFRAME_START = DASH_CONFIG.IFrameStartSeconds
	local IFRAME_DURATION = DASH_CONFIG.IFrameDurationSeconds

	local BASE_MAX_LATERAL_DRIFT = DASH_CONFIG.MaxLateralDrift
	local BASE_MAX_VERTICAL_DRIFT = DASH_CONFIG.MaxVerticalDrift
	local COLLISION_BACKOFF = DASH_CONFIG.CollisionBackoff

	local angle = data.angle or 0
	local direction = data.direction or "Back"
	local cameraLook = data.cameraLook or root.CFrame.LookVector

	local flat = Vector3.new(cameraLook.X, 0, cameraLook.Z)
	if flat.Magnitude < 1e-4 then
		flat = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	end
	if flat.Magnitude < 1e-4 then
		flat = Vector3.new(0, 0, -1)
	end

	local flatLook = flat.Unit
	local moveDir = (CFrame.new(Vector3.zero, flatLook) * CFrame.Angles(0, math.rad(angle), 0)).LookVector
	if moveDir.Magnitude < 1e-4 then
		moveDir = Vector3.new(0, 0, -1)
	else
		moveDir = moveDir.Unit
	end

	local rtt = (ServerNetwork.GetRTT and ServerNetwork:GetRTT(player)) or player:GetNetworkPing()
	local halfPing = math.clamp((rtt or 0) * 0.5, 0, 0.25)

	local estimatedDashSpeed = ROLL_DISTANCE / ROLL_TIME
	local lagTolerance = (estimatedDashSpeed * halfPing) + BASE_SAFETY_BUFFER
	local maxLateralDrift = BASE_MAX_LATERAL_DRIFT + math.clamp((halfPing * estimatedDashSpeed) * 0.15, 0, 1.0)
	local maxVerticalDrift = BASE_MAX_VERTICAL_DRIFT + math.clamp((halfPing * estimatedDashSpeed) * 0.2, 0, 1.5)

	local startPos = root.Position
	local startTick = ServerNetwork:GetTick()
	local serverDuration = ROLL_TIME + halfPing + END_GRACE
	local durationTicks = math.ceil(serverDuration / ServerNetwork.TICK_DT)
	local endTick = startTick + durationTicks

	local dashRuntime = {
		Kind = "BaseDash",
		StartTick = startTick,
		EndTick = endTick,
		StartPosition = startPos,
		MoveDir = moveDir,
		Direction = direction,
		Angle = angle,
		RollTime = ROLL_TIME,
		RollDistance = ROLL_DISTANCE,
		ServerDuration = serverDuration,
		ServerDurationTicks = durationTicks,
		LagTolerance = lagTolerance,
		MaxLateralDrift = maxLateralDrift,
		MaxVerticalDrift = maxVerticalDrift,
		DodgeImmune = true,
	}

	StateManager:AddState(guid, "Dashing", true, {
		StartTick = startTick,
		EndTick = endTick,
		Public = true,
		ReplicateToClient = true,
		DodgeImmune = true,
		Dash = dashRuntime,
	})
	StateManager:AddState(guid, "Action", true, { StartTick = startTick, EndTick = endTick, ReplicateToClient = true })
	StateManager:AddState(guid, "NoLean", true, { StartTick = startTick, EndTick = endTick, ReplicateToClient = true })

	local animationPayload
	local animationId = getAnimationId(direction .. "Roll")
	if animationId then
		animationPayload = {
			Action = "Play",
			AnimationId = animationId,
			TrackId = "Dash_" .. tostring(player.UserId),
			Character = char,
			StartServerTime = Workspace:GetServerTimeNow(),
			Speed = 1,
			BaseSpeed = 1,
			Looped = false,
			Priority = Enum.AnimationPriority.Action3,
			TransitionTime = 0.05,
		}
		dashRuntime.Animation = animationPayload
		dashRuntime.AnimationId = animationId
		dashRuntime.TrackId = animationPayload.TrackId
		getAnimationBroadcast(ServerNetwork):FireAllClients(animationPayload)
	end

	local iframeStartTick = startTick + math.max(0, math.floor((IFRAME_START / ServerNetwork.TICK_DT) + 0.5))
	local iframeEndTick = iframeStartTick + math.max(1, math.floor((IFRAME_DURATION / ServerNetwork.TICK_DT) + 0.5))
	StateManager:AddState(guid, "IFrame", true, {
		StartTick = iframeStartTick,
		EndTick = iframeEndTick,
		Public = true,
		ReplicateToClient = true,
	})

	FXManager.Play("DashFX", char, {
		Type = "Normal",
		Angle = angle,
		ExcludePlayer = player,
	})

	local cleaned = false
	local lastPos = startPos

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = { char, Workspace.Debris }
	rayParams.IgnoreWater = true

	local function cleanup()
		if cleaned then return end
		cleaned = true
		ServerNetwork:RemoveMovementOverride(player, "Dash")
		StateManager:AddState(guid, "Dashing", nil)
		StateManager:AddState(guid, "Action", nil)
		StateManager:AddState(guid, "NoLean", nil)
		StateManager:AddState(guid, "IFrame", nil)
	end

	local function makeCF(pos: Vector3)
		local look = Vector3.new(moveDir.X, 0, moveDir.Z)
		if look.Magnitude < 1e-4 then
			look = Vector3.new(0, 0, -1)
		else
			look = look.Unit
		end
		return CFrame.lookAt(pos, pos + look)
	end

	local function clampToLane(pos: Vector3, expectedDist: number): Vector3
		local toPos = pos - startPos
		local forward = math.max(0, toPos:Dot(moveDir))
		local maxForward = expectedDist + lagTolerance + FORWARD_EXTRA_BUFFER
		if forward > maxForward then
			forward = expectedDist
		end

		local lanePoint = startPos + moveDir * forward
		local lateralVec = pos - lanePoint
		local vertical = lateralVec.Y
		local horizontalLateral = Vector3.new(lateralVec.X, 0, lateralVec.Z)

		local clampedHorizontal = horizontalLateral
		if horizontalLateral.Magnitude > maxLateralDrift then
			clampedHorizontal = horizontalLateral.Unit * maxLateralDrift
		end

		return lanePoint + clampedHorizontal + Vector3.new(0, math.clamp(vertical, -maxVerticalDrift, maxVerticalDrift), 0)
	end

	local function dashValidator(_: number, currentPhysics: { Position: Vector3, Velocity: Vector3 })
		local elapsedTicks = ServerNetwork:GetTick() - startTick
		local elapsed = elapsedTicks * ServerNetwork.TICK_DT

		if elapsed >= serverDuration then
			cleanup()
			return true
		end

		local pos = currentPhysics.Position
		local delta = pos - lastPos
		if delta.Magnitude > 1e-4 then
			local hit = Workspace:Raycast(lastPos, delta, rayParams)
			if hit then
				local clamped = hit.Position - (delta.Unit * COLLISION_BACKOFF)
				lastPos = clamped
				return false, makeCF(clamped)
			end
		end

		if elapsed <= (ROLL_TIME + END_GRACE) then
			local alpha = math.clamp(elapsed / ROLL_TIME, 0, 1)
			local integralAlpha = (1.5 * alpha) - (0.5 * alpha * alpha)
			local expectedDist = ROLL_DISTANCE * integralAlpha
			local clampedPos = clampToLane(pos, expectedDist)

			if (clampedPos - pos).Magnitude > 0.05 then
				lastPos = clampedPos
				return false, makeCF(clampedPos)
			end
		end

		lastPos = pos
		return true
	end

	ServerNetwork:RegisterMovementOverride(player, {
		Name = "Dash",
		Fn = dashValidator,
		SuppressCorrection = true,
		RefreshApprovedPosition = true,
	})

	return makeResult(true, nil, {
		movement = "Dash",
		dash = dashRuntime,
		animation = animationPayload,
		statesApplied = {
			Dashing = true,
			Action = true,
			NoLean = true,
			IFrame = true,
		},
		resourceChanges = {
			DashCount = -1,
		},
		clientTick = dashTick,
	})
end

return baseDash
