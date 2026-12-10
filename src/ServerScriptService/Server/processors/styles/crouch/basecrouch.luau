--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local SpeedService = require(ReplicatedStorage.Shared.speed.speed)
local FXManager = require(ReplicatedStorage.Shared.fx.fxManager)
local AnimationSetHelper = require(ServerScriptService.Server.services.animation.AnimationSetHelper)
local Cooldowns = require(ReplicatedStorage.Shared.cooldown.cooldowns)
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

local baseCrouch = {}
local ActiveSlideAnims = {}

local CROUCH_CONFIG = GameConfig.Movement.Crouch
local SLIDE_CONFIG = GameConfig.Movement.Slide
local SLIDE_FRICTION = SLIDE_CONFIG.ServerFriction
local SLIDE_GRAVITY = SLIDE_CONFIG.ServerGravity
local BASE_SLIDE_SPEED = SLIDE_CONFIG.BaseSpeed
local MAX_SLIDE_DURATION = SLIDE_CONFIG.MaxDurationSeconds
local COLLISION_BACKOFF = SLIDE_CONFIG.CollisionBackoff
local SLIDE_COOLDOWN = GameConfig.Cooldowns.Slide

local function makeResult(accepted: boolean, reason: string?, extra: {[string]: any}?)
	local result = extra or {}
	result.accepted = accepted
	result.reason = reason
	return result
end

local function GetNetwork(context: any?)
	if context and context.network then
		return context.network
	end
	return require(ServerScriptService.Server.services.NetworkService.server)
end

local function BroadcastAnimation(player, char, animName, action, priority, context)
	local ServerNetwork = GetNetwork(context)
	local animObj = ReplicatedStorage:FindFirstChild("Animations") and ReplicatedStorage.Animations:FindFirstChild(animName)
	if not animObj and action == "Play" then return end

	local trackId = "Crouch_" .. animName .. "_" .. tostring(player.UserId)

	if action == "Play" then
		local animationId = animObj:IsA("Animation") and animObj.AnimationId or (animObj:FindFirstChildWhichIsA("Animation") and animObj:FindFirstChildWhichIsA("Animation").AnimationId)
		if not animationId or animationId == "" then return end

		ActiveSlideAnims[char] = trackId

		local payload = {
			Action = "Play",
			AnimationId = animationId,
			TrackId = trackId,
			Character = char,
			StartServerTime = Workspace:GetServerTimeNow(),
			Speed = 1,
			BaseSpeed = 1,
			Looped = animName == "SlideLoop",
			Priority = priority or Enum.AnimationPriority.Action2,
			TransitionTime = 0.1,
		}
		ServerNetwork.remotes.AnimationBroadcast:FireAllClients(payload)
		return payload
	elseif action == "Stop" then
		local storedId = ActiveSlideAnims[char]
		if storedId then
			ServerNetwork.remotes.AnimationBroadcast:FireAllClients({
				Action = "Stop",
				TrackId = storedId,
				Character = char,
			})
			ActiveSlideAnims[char] = nil
		end
	end
end

function baseCrouch.CrouchStart(player: Player, data: any, tick: number, context: any?)
	local char = player.Character
	if not char then return makeResult(false, "CharacterNotReady") end

	local guid = char:GetAttribute("NPC_GUID") or char.Name
	StateManager:AddState(guid, "Crouching", true, {
		ReplicateToClient = true,
		RestoreHandler = "Crouch",
	})
	SpeedService:AddModifier(char, "Crouching", "Mult", CROUCH_CONFIG.SpeedMultiplier)

	AnimationSetHelper:PushSet(char, "CrouchState", 10, {
		Idle = ReplicatedStorage.Animations.CrouchIdle,
		Walk = ReplicatedStorage.Animations.CrouchWalk,
		Run = ReplicatedStorage.Animations.CrouchWalk,
	})

	return makeResult(true, nil, {
		movement = "CrouchStart",
		statesApplied = { Crouching = true },
		speedModifiers = {
			Crouching = { operation = "Mult", value = CROUCH_CONFIG.SpeedMultiplier },
		},
		clientTick = tick,
	})
end

function baseCrouch.CrouchEnd(player: Player, data: any, tick: number, context: any?)
	local char = player.Character
	if not char then return makeResult(false, "CharacterNotReady") end

	local guid = char:GetAttribute("NPC_GUID") or char.Name
	StateManager:AddState(guid, "Crouching", nil)
	SpeedService:RemoveModifier(char, "Crouching")

	AnimationSetHelper:PopSet(char, "CrouchState")

	return makeResult(true, nil, {
		movement = "CrouchEnd",
		statesCleared = { Crouching = true },
		clientTick = tick,
	})
end

function baseCrouch.SlideStart(player: Player, data: any, slideTick: number, context: any?)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart
	if not char or not root then return makeResult(false, "CharacterNotReady") end

	local ServerNetwork = GetNetwork(context)
	local guid = char:GetAttribute("NPC_GUID") or char.Name

	if StateManager:GetServerState(guid, "Sliding") then return makeResult(false, "AlreadySliding") end
	if Cooldowns:Has(player, "Slide") then
		return makeResult(false, "SlideCooldown", {
			remaining = Cooldowns:GetRemaining(player, "Slide"),
		})
	end
	Cooldowns:Start(player, "Slide", SLIDE_COOLDOWN)

	local rtt = (ServerNetwork.GetRTT and ServerNetwork:GetRTT(player)) or player:GetNetworkPing()
	local halfPing = math.clamp((rtt or 0) * 0.5, 0, 0.25)

	local startPos = data.startPos or root.Position
	local startTime = os.clock()
	local lastPos = startPos
	local currentVelocity = BASE_SLIDE_SPEED
	local startTick = ServerNetwork:GetTick()
	local endTick = startTick + math.ceil((MAX_SLIDE_DURATION + halfPing) / ServerNetwork.TICK_DT)
	local moveDir = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	if moveDir.Magnitude < 1e-4 then
		moveDir = Vector3.new(0, 0, -1)
	else
		moveDir = moveDir.Unit
	end

	local slideRuntime = {
		Kind = "BaseSlide",
		StartTick = startTick,
		EndTick = endTick,
		StartPosition = startPos,
		MoveDir = moveDir,
		BaseVelocity = BASE_SLIDE_SPEED,
		CurrentVelocity = currentVelocity,
		Friction = SLIDE_FRICTION,
		Gravity = SLIDE_GRAVITY,
		MaxDuration = MAX_SLIDE_DURATION,
	}

	StateManager:AddState(guid, "Sliding", true, {
		StartTick = startTick,
		EndTick = endTick,
		Public = true,
		ReplicateToClient = true,
		Slide = slideRuntime,
	})
	StateManager:AddState(guid, "Action", true, { StartTick = startTick, EndTick = endTick, ReplicateToClient = true })
	StateManager:AddState(guid, "NoLean", true, { StartTick = startTick, EndTick = endTick, ReplicateToClient = true })
	StateManager:AddState(guid, "Locked", true, { StartTick = startTick, EndTick = endTick, ReplicateToClient = true })
	char:SetAttribute("IsSliding", true)

	local animationPayload = BroadcastAnimation(player, char, "SlideLoop", "Play", Enum.AnimationPriority.Action2, context)
	slideRuntime.Animation = animationPayload
	local stateBucket = StateManager.GetAllStates()[guid]
	local sliding = stateBucket and stateBucket.Sliding
	if typeof(sliding) == "table" then
		sliding.Slide = slideRuntime
		sliding.Animation = animationPayload
	end

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = { char, Workspace.Debris }

	local function cleanup()
		BroadcastAnimation(player, char, "SlideLoop", "Stop", nil, context)
		ServerNetwork:RemoveMovementOverride(player, "Slide")
		StateManager:AddState(guid, "Sliding", nil)
		StateManager:AddState(guid, "Action", nil)
		StateManager:AddState(guid, "NoLean", nil)
		StateManager:AddState(guid, "Locked", nil)
		char:SetAttribute("IsSliding", false)
	end

	local function slideValidator(_: number, physics: {Position: Vector3, Velocity: Vector3})
		local elapsed = os.clock() - startTime

		if elapsed > MAX_SLIDE_DURATION or StateManager:GetServerState(guid, "Stunned") then
			cleanup()
			return true
		end

		local pos = physics.Position
		local moveDir = root.CFrame.LookVector

		local wallHit = Workspace:Raycast(lastPos, (pos - lastPos), rayParams)
		if wallHit then
			cleanup()
			return false, CFrame.new(wallHit.Position + (wallHit.Normal * COLLISION_BACKOFF))
		end

		local floorHit = Workspace:Raycast(pos + Vector3.new(0, 2, 0), Vector3.new(0, -10, 0), rayParams)
		if floorHit then
			local floorNormal = floorHit.Normal
			local downhillDir = (Vector3.new(0, -1, 0) - (Vector3.new(0, -1, 0):Dot(floorNormal) * floorNormal)).Unit
			local lookDownhillDot = moveDir:Dot(downhillDir)
			local steepness = 1 - floorNormal.Y

			if steepness > 0.015 then
				local pull = lookDownhillDot * steepness * SLIDE_GRAVITY
				currentVelocity = currentVelocity + pull
			else
				currentVelocity = currentVelocity * SLIDE_FRICTION
			end
		else
			currentVelocity = currentVelocity * SLIDE_FRICTION
		end
		slideRuntime.CurrentVelocity = currentVelocity

		local expectedDist = (currentVelocity * 60) * elapsed 
		local actualDist = (pos - startPos).Magnitude
		local buffer = 5 + (halfPing * currentVelocity * 60)

		if actualDist > expectedDist + buffer then
			return false, root.CFrame 
		end

		lastPos = pos
		return true
	end

	ServerNetwork:RegisterMovementOverride(player, {
		Name = "Slide",
		Fn = slideValidator,
		SuppressCorrection = true,
		RefreshApprovedPosition = true
	})

	return makeResult(true, nil, {
		movement = "SlideStart",
		slide = slideRuntime,
		animation = animationPayload,
		statesApplied = {
			Sliding = true,
			Action = true,
			NoLean = true,
			Locked = true,
		},
		clientTick = slideTick,
	})
end

function baseCrouch.SlideEnd(player: Player, data: any, tick: number, context: any?)
	local char = player.Character
	if not char then return makeResult(false, "CharacterNotReady") end
	local guid = char:GetAttribute("NPC_GUID") or char.Name

	BroadcastAnimation(player, char, "SlideLoop", "Stop", nil, context)
	char:SetAttribute("IsSliding", false)
	StateManager:AddState(guid, "Sliding", nil)
	StateManager:AddState(guid, "Action", nil)
	StateManager:AddState(guid, "NoLean", nil)
	StateManager:AddState(guid, "Locked", nil)

	task.delay(0.1, function()
		if player and player.Parent then
			GetNetwork(context):RemoveMovementOverride(player, "Slide")
		end
	end)

	return makeResult(true, nil, {
		movement = "SlideEnd",
		statesCleared = {
			Sliding = true,
			Action = true,
			NoLean = true,
			Locked = true,
		},
		clientTick = tick,
	})
end

function baseCrouch.SlideJump(player: Player, data: any, jumpTick: number, context: any?)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart
	if not char or not root then return makeResult(false, "CharacterNotReady") end

	local ServerNetwork = GetNetwork(context)
	local guid = char:GetAttribute("NPC_GUID") or char.Name
	if Cooldowns:Has(player, "SlideJump") then
		return makeResult(false, "SlideJumpCooldown", {
			remaining = Cooldowns:GetRemaining(player, "SlideJump"),
		})
	end
	Cooldowns:Start(player, "SlideJump", SLIDE_COOLDOWN)

	BroadcastAnimation(player, char, "SlideLoop", "Stop", nil, context)
	local animationPayload = BroadcastAnimation(player, char, "SlideJump", "Play", Enum.AnimationPriority.Action3, context)

	ServerNetwork:RemoveMovementOverride(player, "Slide")
	StateManager:AddState(guid, "Sliding", nil)
	StateManager:AddState(guid, "Action", nil)
	StateManager:AddState(guid, "NoLean", nil)
	StateManager:AddState(guid, "Locked", nil)

	local MAX_JUMP_VEL = 95
	local startTime = os.clock()

	local function jumpValidator(dt: number, physics: {Position: Vector3, Velocity: Vector3})
		local elapsed = os.clock() - startTime
		if elapsed > 1.5 then 
			ServerNetwork:RemoveMovementOverride(player, "SlideJump")
			return true 
		end

		local horizontalVel = Vector3.new(physics.Velocity.X, 0, physics.Velocity.Z).Magnitude
		if horizontalVel > MAX_JUMP_VEL then
			return false, string.format("Jump Speed Hack: %.2f", horizontalVel)
		end

		return true
	end

	ServerNetwork:RegisterMovementOverride(player, {
		Name = "SlideJump",
		Fn = jumpValidator,
		SuppressCorrection = false
	})

	return makeResult(true, nil, {
		movement = "SlideJump",
		animation = animationPayload,
		clientTick = jumpTick,
	})
end

return baseCrouch
