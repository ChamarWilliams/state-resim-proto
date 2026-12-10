--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local FXManager = require(ReplicatedStorage.Shared.fx.fxManager)
local ServerNetwork = require(ServerScriptService.Server.services.NetworkService.server)
local Cooldowns = require(ReplicatedStorage.Shared.cooldown.cooldowns)
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

local baseWallRun = {}
local ActiveWallAnims = {}

local WALL_RUN_CONFIG = GameConfig.Movement.WallRun
local MAX_WALLRUN_TIME = WALL_RUN_CONFIG.MaxDurationSeconds
local WALLRUN_TIMEOUT = WALL_RUN_CONFIG.ServerTimeoutSeconds
local MAX_HORIZONTAL_SPEED = WALL_RUN_CONFIG.MaxHorizontalSpeed
local MIN_VERTICAL_VELOCITY = WALL_RUN_CONFIG.MinVerticalVelocity
local WALL_CHECK_DISTANCE = WALL_RUN_CONFIG.ServerWallCheckDistance
local WALLRUN_SPEED = WALL_RUN_CONFIG.Speed
local GRAVITY_ARC_START = WALL_RUN_CONFIG.GravityArcStart
local GRAVITY_STRENGTH = WALL_RUN_CONFIG.GravityStrength
local WALLRUN_COOLDOWN = GameConfig.Cooldowns.WallRun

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

	return ServerNetwork
end

local function getGuid(char: Model): string
	return char:GetAttribute("NPC_GUID") or char.Name
end

local function getAnimationId(animName: string): string?
	local animations = ReplicatedStorage:FindFirstChild("Animations")
	local animObj = animations and animations:FindFirstChild(animName)
	if not animObj then return nil end

	local animationId = ""
	if animObj:IsA("Animation") then
		animationId = animObj.AnimationId
	else
		local nested = animObj:FindFirstChildWhichIsA("Animation")
		if nested then
			animationId = nested.AnimationId
		end
	end

	if animationId == "" then return nil end
	if string.find(animationId, "rbxassetid://", 1, true) then
		return animationId
	end

	local id = string.match(animationId, "%d+")
	if not id then return nil end
	return "rbxassetid://" .. id
end

local function getWallMoveDir(normal: Vector3, side: string, lookVector: Vector3): Vector3
	local up = Vector3.new(0, 1, 0)
	local moveDir = if side == "Left" then up:Cross(normal) else normal:Cross(up)
	if moveDir.Magnitude < 1e-4 then
		moveDir = Vector3.new(lookVector.X, 0, lookVector.Z)
	end
	if moveDir.Magnitude < 1e-4 then
		moveDir = Vector3.new(0, 0, -1)
	else
		moveDir = moveDir.Unit
	end

	local flatLook = Vector3.new(lookVector.X, 0, lookVector.Z)
	if flatLook.Magnitude > 1e-4 and moveDir:Dot(flatLook.Unit) < 0 then
		moveDir = -moveDir
	end

	return moveDir
end

function baseWallRun.WallRunStart(player: Player, data: any, tick: number, context: any?)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart
	if not char or not root then
		return makeResult(false, "CharacterNotReady")
	end

	local network = getNetwork(context)
	local guid = getGuid(char)

	if StateManager:GetServerState(guid, "WallRunning") then
		return makeResult(false, "AlreadyWallRunning")
	end
	if Cooldowns:Has(player, "WallRun") then
		return makeResult(false, "WallRunCooldown", {
			remaining = Cooldowns:GetRemaining(player, "WallRun"),
		})
	end

	local rtt = (network.GetRTT and network:GetRTT(player)) or player:GetNetworkPing()
	local halfPing = math.clamp((rtt or 0) * 0.5, 0, 0.25)

	local rayParams = RaycastParams.new()
	local filter = { char }
	local debris = Workspace:FindFirstChild("Debris")
	if debris then
		table.insert(filter, debris)
	end
	rayParams.FilterDescendantsInstances = filter
	rayParams.FilterType = Enum.RaycastFilterType.Exclude

	local resLeft = Workspace:Raycast(root.Position, -root.CFrame.RightVector * WALL_CHECK_DISTANCE, rayParams)
	local resRight = Workspace:Raycast(root.Position, root.CFrame.RightVector * WALL_CHECK_DISTANCE, rayParams)

	local hit = resLeft or resRight
	if not hit then
		return makeResult(false, "NoWall")
	end

	local side = resLeft and "Left" or "Right"
	local animName = (side == "Left") and "WallrunLeft" or "WallrunRight"
	local moveDir = getWallMoveDir(hit.Normal, side, root.CFrame.LookVector)
	local startTick = network:GetTick()
	local serverDuration = MAX_WALLRUN_TIME + halfPing + 0.2
	local durationTicks = math.ceil(serverDuration / network.TICK_DT)
	local endTick = startTick + durationTicks
	local trackId = "WallRun_" .. tostring(player.UserId)
	Cooldowns:Start(player, "WallRun", WALLRUN_COOLDOWN)
	local wallRunRuntime = {
		Kind = "BaseWallRun",
		StartTick = startTick,
		EndTick = endTick,
		StartPosition = root.Position,
		WallNormal = hit.Normal,
		WallInstance = hit.Instance,
		Side = side,
		MoveDir = moveDir,
		Speed = WALLRUN_SPEED,
		GravityArcStart = GRAVITY_ARC_START,
		GravityStrength = GRAVITY_STRENGTH,
		ServerDuration = serverDuration,
		MaxWallRunTime = MAX_WALLRUN_TIME,
		TrackId = trackId,
	}

	StateManager:AddState(guid, "WallRunning", true, {
		StartTick = startTick,
		EndTick = endTick,
		Public = true,
		ReplicateToClient = true,
		WallRun = wallRunRuntime,
	})
	StateManager:AddState(guid, "Action", true, { StartTick = startTick, EndTick = endTick, ReplicateToClient = true })
	StateManager:AddState(guid, "NoLean", true, { StartTick = startTick, EndTick = endTick, ReplicateToClient = true })
	StateManager:AddState(guid, "Locked", true, { StartTick = startTick, EndTick = endTick, ReplicateToClient = true })
	StateManager:AddState(guid, "RotationLock", true, { StartTick = startTick, EndTick = endTick, ReplicateToClient = true })

	network:StopAllLocomotionStates(player)

	FXManager.Play("WallRunFX", char, { 
		Type = "Start",
		ExcludePlayer = player 
	})

	local animationPayload
	local animationId = getAnimationId(animName)
	if animationId then
		ActiveWallAnims[char] = trackId
		animationPayload = {
			Action = "Play",
			AnimationId = animationId,
			TrackId = trackId,
			Character = char,
			StartServerTime = Workspace:GetServerTimeNow(),
			Speed = 1,
			BaseSpeed = 1,
			Looped = true,
			Priority = Enum.AnimationPriority.Action2,
			TransitionTime = 0.1,
		}
		wallRunRuntime.Animation = animationPayload
		wallRunRuntime.AnimationId = animationId
		local stateBucket = StateManager.GetAllStates()[guid]
		local wallRunning = stateBucket and stateBucket.WallRunning
		if typeof(wallRunning) == "table" then
			wallRunning.WallRun = wallRunRuntime
			wallRunning.Animation = animationPayload
		end
		network.remotes.AnimationBroadcast:FireAllClients(animationPayload)
	end

	local startTime = os.clock()

	local function wallRunValidator(_: number, physics: {Position: Vector3, Velocity: Vector3})
		local elapsed = os.clock() - startTime
		local currentPos = physics.Position

		if elapsed > WALLRUN_TIMEOUT then
			baseWallRun.WallRunEnd(player, {}, 0, context)
			return true
		end

		local checkLeft = Workspace:Raycast(currentPos, -root.CFrame.RightVector * (WALL_CHECK_DISTANCE + 2), rayParams)
		local checkRight = Workspace:Raycast(currentPos, root.CFrame.RightVector * (WALL_CHECK_DISTANCE + 2), rayParams)

		if not (checkLeft or checkRight) then
			return false, "Lost wall contact"
		end

		local hVel = Vector3.new(physics.Velocity.X, 0, physics.Velocity.Z).Magnitude
		local speedLimit = MAX_HORIZONTAL_SPEED + (halfPing * 10) 

		if hVel > speedLimit then
			return false, string.format("Speed limit exceeded: %.1f", hVel)
		end

		if elapsed < MAX_WALLRUN_TIME and physics.Velocity.Y < MIN_VERTICAL_VELOCITY then
			return false, "Falling too fast"
		end

		return true
	end

	network:RegisterMovementOverride(player, {
		Name = "WallRun",
		Fn = wallRunValidator,
		SuppressCorrection = false,
		RefreshApprovedPosition = true,
	})

	return makeResult(true, nil, {
		movement = "WallRunStart",
		wallRun = wallRunRuntime,
		animation = animationPayload,
		statesApplied = {
			WallRunning = true,
			Action = true,
			NoLean = true,
			Locked = true,
			RotationLock = true,
		},
		clientTick = tick,
	})
end

function baseWallRun.WallRunEnd(player: Player, data: any, tick: number, context: any?)
	local char = player.Character
	if not char then
		return makeResult(false, "CharacterNotReady")
	end

	local network = getNetwork(context)
	local guid = getGuid(char)

	local trackId = ActiveWallAnims[char]
	if trackId then
		network.remotes.AnimationBroadcast:FireAllClients({
			Action = "Stop",
			TrackId = trackId,
			Character = char,
		})
		ActiveWallAnims[char] = nil
	end

	StateManager:AddState(guid, "WallRunning", nil)
	StateManager:AddState(guid, "Action", nil)
	StateManager:AddState(guid, "NoLean", nil)
	StateManager:AddState(guid, "Locked", nil)
	StateManager:AddState(guid, "RotationLock", nil)

	FXManager.Play("WallRunFX", char, { 
		Type = "End",
		ExcludePlayer = player 
	})

	network:RemoveMovementOverride(player, "WallRun")

	task.defer(function()
		if player.Parent then
			network:StopAllLocomotionStates(player)
		end
	end)

	return makeResult(true, nil, {
		movement = "WallRunEnd",
		statesCleared = {
			WallRunning = true,
			Action = true,
			NoLean = true,
			Locked = true,
			RotationLock = true,
		},
		clientTick = tick,
	})
end

function baseWallRun.WallJump(player: Player, data: any, tick: number, context: any?)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart
	if not char or not root then
		return makeResult(false, "CharacterNotReady")
	end

	local network = getNetwork(context)

	local rayParams = RaycastParams.new()
	rayParams.FilterDescendantsInstances = {char}
	local resLeft = Workspace:Raycast(root.Position, -root.CFrame.RightVector * 5, rayParams)
	local jumpAnimName = (resLeft) and "WallJumpLeft" or "WallJumpRight"

	baseWallRun.WallRunEnd(player, data, tick, context)

	FXManager.Play("WallRunFX", char, { 
		Type = "Jump",
		ExcludePlayer = player 
	})

	local animationPayload
	local animationId = getAnimationId(jumpAnimName)
	if animationId then
		local trackId = "WallJump_" .. tostring(player.UserId)
		animationPayload = {
			Action = "Play",
			AnimationId = animationId,
			TrackId = trackId,
			Character = char,
			StartServerTime = Workspace:GetServerTimeNow(),
			Speed = 1,
			BaseSpeed = 1,
			Looped = false,
			Priority = Enum.AnimationPriority.Action3,
			TransitionTime = 0.05,
		}
		network.remotes.AnimationBroadcast:FireAllClients(animationPayload)

		task.delay(0.6, function()
			if char and char.Parent then 
				network.remotes.AnimationBroadcast:FireAllClients({
					Action = "Stop",
					TrackId = trackId,
					Character = char,
				})
			end
		end)
	end

	local startTime = os.clock()

	local function wallJumpValidator(_: number, physics: {Position: Vector3, Velocity: Vector3})
		local elapsed = os.clock() - startTime
		if elapsed < 0.3 then return true end

		if physics.Velocity.Y > 70 then
			return false, "WallJump vertical velocity cap exceeded"
		end

		return true
	end

	network:RegisterMovementOverride(player, {
		Name = "WallJump",
		Fn = wallJumpValidator,
		SuppressCorrection = true, 
		RefreshApprovedPosition = true,
	})

	task.delay(1.0, function()
		if player and player.Parent then
			network:RemoveMovementOverride(player, "WallJump")
		end
	end)

	return makeResult(true, nil, {
		movement = "WallJump",
		animation = animationPayload,
		clientTick = tick,
	})
end

return baseWallRun
