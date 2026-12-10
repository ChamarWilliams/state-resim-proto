--!strict

--| Services |--
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Debris = game:GetService("Debris")
local PathfindingService = game:GetService("PathfindingService")
local Workspace = game:GetService("Workspace")

--| Modules |--
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local SpeedManager = require(ReplicatedStorage.Shared.speed.speed)
local FXManager = require(ReplicatedStorage.Shared.fx.fxManager)
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

--| Module |--
local NPCMovement = {}

--| Variables |--
local actionTokens: {[Model]: number} = setmetatable({}, { __mode = "k" }) :: any
local cooldowns: {[Model]: {[string]: number}} = setmetatable({}, { __mode = "k" }) :: any
local activeMovers: {[Model]: BodyVelocity} = setmetatable({}, { __mode = "k" }) :: any
local runningStates: {[Model]: boolean} = setmetatable({}, { __mode = "k" }) :: any
local lastMoveOrders: {[Model]: {
	point: Vector3,
	running: boolean,
	time: number,
}} = setmetatable({}, { __mode = "k" }) :: any
local activePaths: {[Model]: {
	destination: Vector3,
	nextCompute: number,
	waypoints: {any},
	index: number,
}} = setmetatable({}, { __mode = "k" }) :: any
local AnimationBroadcast = ReplicatedStorage.Remotes:WaitForChild("AnimationBroadcast")
local DASH_CONFIG = GameConfig.Movement.Dash
local DIRECT_MOVE_DISTANCE = 18
local PATH_RECOMPUTE_INTERVAL = 0.65
local PATH_DESTINATION_EPSILON = 6
local MOVE_ORDER_MIN_INTERVAL = 0.14
local MOVE_ORDER_EPSILON = 1.1

--| Local Functions |--
local function getRoot(model: Model): BasePart?
	local root = model:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function getHumanoid(model: Model): Humanoid?
	return model:FindFirstChildOfClass("Humanoid")
end

local function isBlocked(model: Model): boolean
	return model:GetAttribute("Dead") == true
		or model:GetAttribute("NPCDead") == true
		or StateManager:GetServerState(model.Name, "Dead") ~= nil
		or StateManager:GetServerState(model.Name, "DeathBlowState") ~= nil
		or StateManager:GetServerState(model.Name, "Knocked") ~= nil
		or StateManager:GetServerState(model.Name, "BeingGripped") ~= nil
		or StateManager:GetServerState(model.Name, "Stun") ~= nil
		or StateManager:GetServerState(model.Name, "Stunned") ~= nil
end

local function beginAction(model: Model): number
	local token = (actionTokens[model] or 0) + 1
	actionTokens[model] = token
	return token
end

local function stopMovementAnimation(model: Model)
	AnimationBroadcast:FireAllClients({
		Character = model,
		TrackId = "NPCMovement_" .. model.Name,
		Action = "Stop",
		TransitionTime = 0.08,
		AnimationType = "NPCReplicated",
		NoServerAnimator = true,
		NoTimeSync = true,
		SyncTime = false,
	})
end

local function playMovementAnimation(model: Model, animationName: string)
	local animations = ReplicatedStorage:FindFirstChild("Animations")
	local animation = animations and animations:FindFirstChild(animationName)
	if (not animation or not animation:IsA("Animation")) and animationName == "FrontDash" then
		animation = animations and animations:FindFirstChild("FrontRoll")
	end
	if not animation or not animation:IsA("Animation") then
		return
	end

	AnimationBroadcast:FireAllClients({
		Character = model,
		AnimationId = animation.AnimationId,
		Name = animation.Name,
		TrackId = "NPCMovement_" .. model.Name,
		Action = "Play",
		Tag = "NPCMovement",
		StartServerTime = workspace:GetServerTimeNow(),
		BaseSpeed = 1,
		Looped = false,
		Priority = Enum.AnimationPriority.Action3,
		TransitionTime = 0.05,
		AnimationType = "NPCReplicated",
		NoServerAnimator = true,
		NoTimeSync = false,
		SyncTime = true,
	})
end

local function applyBurst(model: Model, velocity: Vector3, duration: number, animationName: string, fxName: string?)
	local root = getRoot(model)
	if not root or isBlocked(model) then return end

	local oldMover = activeMovers[model]
	if oldMover then
		oldMover:Destroy()
	end

	local mover = Instance.new("BodyVelocity")
	mover.Name = "NPCMovementBurst"
	mover.MaxForce = Vector3.new(100000, 0, 100000)
	mover.P = 16000
	mover.Velocity = Vector3.new(velocity.X, 0, velocity.Z)
	mover.Parent = root
	activeMovers[model] = mover
	Debris:AddItem(mover, duration)

	playMovementAnimation(model, animationName)
	if fxName then
		FXManager.Play(fxName, model, { Type = "Normal", Angle = 0 })
	end

	task.delay(duration, function()
		if activeMovers[model] == mover then
			activeMovers[model] = nil
			if mover.Parent then
				mover:Destroy()
			end
			stopMovementAnimation(model)
		end
	end)
end

local function canUse(model: Model, key: string, cooldown: number): boolean
	local now = workspace:GetServerTimeNow()
	cooldowns[model] = cooldowns[model] or {}
	if now < (cooldowns[model][key] or 0) then
		return false
	end
	cooldowns[model][key] = now + cooldown
	return true
end

local function flatDirection(from: Vector3, to: Vector3): Vector3
	local direction = Vector3.new(to.X - from.X, 0, to.Z - from.Z)
	return if direction.Magnitude > 0.001 then direction.Unit else Vector3.zero
end

local function hasLineOfSight(model: Model, from: Vector3, to: Vector3): boolean
	local direction = to - from
	if direction.Magnitude <= 0.001 then
		return true
	end

	local filter = { model }
	local alive = Workspace:FindFirstChild("Alive")
	if alive then
		table.insert(filter, alive)
	end

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = filter
	params.IgnoreWater = true

	return Workspace:Raycast(from, direction, params) == nil
end

local function getPathMovePoint(model: Model, humanoid: Humanoid, root: BasePart, destination: Vector3): Vector3
	local now = Workspace:GetServerTimeNow()
	local cached = activePaths[model]
	local needsPath = true

	if cached then
		local destinationDrift = (cached.destination - destination).Magnitude
		needsPath = destinationDrift > PATH_DESTINATION_EPSILON or now >= cached.nextCompute
	end

	if needsPath then
		local path = PathfindingService:CreatePath({
			AgentRadius = 2,
			AgentHeight = math.max(5, humanoid.HipHeight * 2 + 3),
			AgentCanJump = false,
			WaypointSpacing = 6,
		})

		local ok = pcall(function()
			path:ComputeAsync(root.Position, destination)
		end)

		if ok and path.Status == Enum.PathStatus.Success then
			activePaths[model] = {
				destination = destination,
				nextCompute = now + PATH_RECOMPUTE_INTERVAL,
				waypoints = path:GetWaypoints(),
				index = 2,
			}
		else
			activePaths[model] = {
				destination = destination,
				nextCompute = now + PATH_RECOMPUTE_INTERVAL,
				waypoints = {},
				index = 1,
			}
			return destination
		end
	end

	local state = activePaths[model]
	if not state or #state.waypoints == 0 then
		return destination
	end

	while state.index <= #state.waypoints do
		local waypoint = state.waypoints[state.index]
		if (waypoint.Position - root.Position).Magnitude > 2.5 then
			return waypoint.Position
		end
		state.index += 1
	end

	return destination
end

--| Module Functions |--
function NPCMovement.MoveToward(model: Model, destination: Vector3, running: boolean?)
	local humanoid = getHumanoid(model)
	local root = getRoot(model)
	if not humanoid or not root then return end
	if isBlocked(model) then
		NPCMovement.Stop(model)
		return
	end

	local shouldRun = running == true
	if shouldRun and runningStates[model] ~= true then
		runningStates[model] = true
		SpeedManager:AddModifier(model, "NPCRun", "Mult", 2.1, 20)
	elseif not shouldRun and runningStates[model] == true then
		runningStates[model] = nil
		SpeedManager:RemoveModifier(model, "NPCRun")
	end

	local flatDistance = (Vector3.new(destination.X, root.Position.Y, destination.Z) - root.Position).Magnitude
	local movePoint = destination
	if flatDistance > DIRECT_MOVE_DISTANCE and not hasLineOfSight(model, root.Position, destination) then
		movePoint = getPathMovePoint(model, humanoid, root, destination)
	else
		activePaths[model] = nil
	end

	local now = Workspace:GetServerTimeNow()
	local previous = lastMoveOrders[model]
	if previous
		and previous.running == shouldRun
		and (previous.point - movePoint).Magnitude <= MOVE_ORDER_EPSILON
		and now - previous.time <= MOVE_ORDER_MIN_INTERVAL
	then
		return
	end

	lastMoveOrders[model] = {
		point = movePoint,
		running = shouldRun,
		time = now,
	}

	humanoid:MoveTo(movePoint)
end

function NPCMovement.Stop(model: Model)
	local humanoid = getHumanoid(model)
	local root = getRoot(model)
	if runningStates[model] == true then
		runningStates[model] = nil
		SpeedManager:RemoveModifier(model, "NPCRun")
	end
	if humanoid and root then
		humanoid:MoveTo(root.Position)
	end
	activePaths[model] = nil
	lastMoveOrders[model] = nil
end

function NPCMovement.Dodge(model: Model, threatPosition: Vector3): boolean
	local root = getRoot(model)
	if not root or isBlocked(model) or not canUse(model, "Dodge", 0.9) then
		return false
	end
	if StateManager:GetServerState(model.Name, "Action") then
		return false
	end

	local away = flatDirection(threatPosition, root.Position)
	if away == Vector3.zero then
		away = -Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z).Unit
	end
	local side = Vector3.new(-away.Z, 0, away.X)
	if math.random() < 0.5 then
		side = -side
	end
	local blended = side * 0.85 + away * 0.35
	local direction = if blended.Magnitude > 0.001 then blended.Unit else root.CFrame.RightVector
	local token = beginAction(model)
	local isRight = direction:Dot(root.CFrame.RightVector) >= 0
	local animationName = if isRight then "RightRoll" else "LeftRoll"

	StateManager:AddState(model, "Dashing", true, {
		Public = true,
		Duration = 0.24,
		DodgeImmune = true,
		ReplicateToClient = true,
	})
	StateManager:AddState(model, "IFrame", true, {
		Public = true,
		Duration = DASH_CONFIG.IFrameDurationSeconds,
		ReplicateToClient = true,
	})
	StateManager:AddState(model, "Action", true, { Public = true, Duration = 0.24 })
	StateManager:AddState(model, "NoLean", true, { Duration = 0.24 })
	applyBurst(model, direction * 42, 0.24, animationName, "DashFX")

	task.delay(0.24, function()
		if model.Parent and actionTokens[model] == token then
			StateManager:AddState(model, "Dashing", nil)
			StateManager:AddState(model, "IFrame", nil)
			StateManager:AddState(model, "Action", nil)
			StateManager:AddState(model, "NoLean", nil)
		end
	end)

	return true
end

function NPCMovement.DashToward(model: Model, destination: Vector3): boolean
	local root = getRoot(model)
	if not root or isBlocked(model) or not canUse(model, "Dash", 1.15) then
		return false
	end
	if StateManager:GetServerState(model.Name, "Action") then
		return false
	end

	local direction = flatDirection(root.Position, destination)
	if direction == Vector3.zero then
		return false
	end

	local token = beginAction(model)
	StateManager:AddState(model, "Dashing", true, { Public = true, Duration = 0.22 })
	StateManager:AddState(model, "Action", true, { Public = true, Duration = 0.22 })
	StateManager:AddState(model, "NoLean", true, { Duration = 0.22 })
	applyBurst(model, direction * 48, 0.22, "FrontDash", "ForceDashFX")

	task.delay(0.22, function()
		if model.Parent and actionTokens[model] == token then
			StateManager:AddState(model, "Dashing", nil)
			StateManager:AddState(model, "Action", nil)
			StateManager:AddState(model, "NoLean", nil)
		end
	end)

	return true
end

function NPCMovement.RollBackward(model: Model): boolean
	local root = getRoot(model)
	if not root or isBlocked(model) or not canUse(model, "RecoveryRoll", 0.6) then
		return false
	end
	if StateManager:GetServerState(model.Name, "Action") then
		return false
	end

	local look = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	local direction = if look.Magnitude > 0.001 then -look.Unit else Vector3.new(0, 0, 1)
	local token = beginAction(model)

	StateManager:AddState(model, "Dashing", true, { Public = true, Duration = 0.28 })
	StateManager:AddState(model, "Action", true, { Public = true, Duration = 0.28 })
	StateManager:AddState(model, "NoLean", true, { Duration = 0.28 })
	applyBurst(model, direction * 36, 0.28, "BackRoll", "DashFX")

	task.delay(0.28, function()
		if model.Parent and actionTokens[model] == token then
			StateManager:AddState(model, "Dashing", nil)
			StateManager:AddState(model, "Action", nil)
			StateManager:AddState(model, "NoLean", nil)
		end
	end)

	return true
end

function NPCMovement.Cancel(model: Model)
	local wasDashing = StateManager:GetServerState(model.Name, "Dashing") ~= nil
	beginAction(model)
	local mover = activeMovers[model]
	if mover then
		activeMovers[model] = nil
		mover:Destroy()
	end
	activePaths[model] = nil
	lastMoveOrders[model] = nil
	if runningStates[model] == true then
		runningStates[model] = nil
		SpeedManager:RemoveModifier(model, "NPCRun")
	end
	for _, stateName in ipairs({ "Dashing", "IFrame", "NoLean" }) do
		StateManager:AddState(model, stateName, nil)
	end
	if wasDashing then
		StateManager:AddState(model, "Action", nil)
	end
	stopMovementAnimation(model)
end

return NPCMovement
