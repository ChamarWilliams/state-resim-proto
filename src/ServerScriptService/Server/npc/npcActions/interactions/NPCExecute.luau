--!strict

--| Services |--
local KeyframeSequenceProvider = game:GetService("KeyframeSequenceProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

--| Modules |--
local CombatantUtil = require(ReplicatedStorage.Shared.combat.CombatantUtil)
local FXManager = require(ReplicatedStorage.Shared.fx.fxManager)
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local DamageTracker = require(ServerScriptService.Server.services.combat.DamageTracker)
local NPCMovement = require(script.Parent.Parent.movement.NPCMovement)

--| Module |--
local NPCExecute = {}

--| Variables |--
local AnimationBroadcast = ReplicatedStorage.Remotes:WaitForChild("AnimationBroadcast")
local activeExecutions: {[Model]: number} = setmetatable({}, { __mode = "k" }) :: any
local activeTargets: {[Model]: Model} = setmetatable({}, { __mode = "k" }) :: any
local reservedTargets: {[Model]: Model} = setmetatable({}, { __mode = "k" }) :: any
local animationMetadata: {[string]: {Duration: number, ExecuteTime: number}} = {}
local nextUseTimes: {[Model]: number} = setmetatable({}, { __mode = "k" }) :: any
local targetPartStates: {[Model]: {[BasePart]: {canCollide: boolean, massless: boolean}}} = setmetatable({}, { __mode = "k" }) :: any

local EXECUTE_COOLDOWN = 1.5
local MAX_EXECUTE_DISTANCE = 8
local EXECUTE_SNAP_DISTANCE = 3.15

--| Local Functions |--
local function setTargetPhysics(target: Model)
	local states = {}
	for _, descendant in ipairs(target:GetDescendants()) do
		if descendant:IsA("BasePart") then
			states[descendant] = {
				canCollide = descendant.CanCollide,
				massless = descendant.Massless,
			}
			descendant.CanCollide = false
			descendant.Massless = true
		end
	end
	targetPartStates[target] = states
end

local function restoreTargetPhysics(target: Model)
	local states = targetPartStates[target]
	targetPartStates[target] = nil
	if not states then
		return
	end
	for part, state in pairs(states) do
		if part.Parent then
			part.CanCollide = state.canCollide
			part.Massless = state.massless
		end
	end
end

local function getAnimationMetadata(animationId: string): {Duration: number, ExecuteTime: number}
	local cached = animationMetadata[animationId]
	if cached then
		return cached
	end

	local metadata = {
		Duration = 4,
		ExecuteTime = 3,
	}
	local ok, sequence = pcall(function()
		return KeyframeSequenceProvider:GetKeyframeSequenceAsync(animationId)
	end)

	if ok and sequence then
		local duration = 0
		for _, keyframe in ipairs(sequence:GetKeyframes()) do
			duration = math.max(duration, keyframe.Time)
			for _, marker in ipairs(keyframe:GetMarkers()) do
				if marker.Name == "Execute" then
					metadata.ExecuteTime = keyframe.Time
				end
			end
		end
		metadata.Duration = if duration > 0 then duration else 2
		sequence:Destroy()
	end

	animationMetadata[animationId] = metadata
	return metadata
end

local function getCombatantId(character: Model): string
	return CombatantUtil.GetCombatantIdFromCharacter(character) or character.Name
end

local function hasState(character: Model, combatantId: string, stateName: string): boolean
	local npcGuid = character:GetAttribute("NPC_GUID")
	return StateManager:GetServerState(combatantId, stateName) ~= nil
		or StateManager:GetServerState(character.Name, stateName) ~= nil
		or (npcGuid ~= nil and StateManager:GetServerState(tostring(npcGuid), stateName) ~= nil)
end

local function clearExecution(executor: Model, target: Model?, token: number)
	if activeExecutions[executor] ~= token then
		return
	end
	activeExecutions[executor] = nil
	if target and reservedTargets[target] == executor then
		reservedTargets[target] = nil
	end
	activeTargets[executor] = nil

	local executorId = getCombatantId(executor)
	StateManager:AddState(executorId, "Action", nil)
	StateManager:AddState(executorId, "Gripping", nil)

	local root = executor:FindFirstChild("HumanoidRootPart")
	local joint = root and root:FindFirstChild("ExecuteJoint")
	if joint then
		joint:Destroy()
	end
	if root and root:IsA("BasePart") then
		root.Anchored = false
	end

	if target then
		local targetId = getCombatantId(target)
		local targetHumanoid = target:FindFirstChildOfClass("Humanoid")
		local targetRoot = target:FindFirstChild("HumanoidRootPart")

		StateManager:AddState(targetId, "BeingGripped", nil)
		if targetHumanoid and targetHumanoid.Health > 0 then
			restoreTargetPhysics(target)
			targetHumanoid.PlatformStand = false
			targetHumanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, true)
			targetHumanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, true)
			targetHumanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
		end
		if targetRoot and targetRoot:IsA("BasePart") then
			targetRoot.Anchored = false
		end

		FXManager.Play("ExecuteFX", executor, {
			Type = "StopExecute",
			Target = target,
		})
	end

	AnimationBroadcast:FireAllClients({
		Action = "Stop",
		TrackId = "NPCExecute_" .. executor.Name,
		Character = executor,
		TransitionTime = 0.08,
		AnimationType = "NPCReplicated",
		NoServerAnimator = true,
		NoTimeSync = true,
		SyncTime = false,
	})
end

local function canExecute(executor: Model, target: Model): boolean
	if executor == target or not executor.Parent or not target.Parent then
		return false
	end

	local executorHumanoid = executor:FindFirstChildOfClass("Humanoid")
	local executorRoot = executor:FindFirstChild("HumanoidRootPart")
	local targetHumanoid = target:FindFirstChildOfClass("Humanoid")
	local targetRoot = target:FindFirstChild("HumanoidRootPart")
	if not executorHumanoid or executorHumanoid.Health <= 0
		or not executorRoot or not executorRoot:IsA("BasePart")
		or not targetHumanoid or targetHumanoid.Health <= 0
		or not targetRoot or not targetRoot:IsA("BasePart") then
		return false
	end

	local executorId = getCombatantId(executor)
	local targetId = getCombatantId(target)
	local targetIsExecutable = hasState(target, targetId, "Knocked") or hasState(target, targetId, "DeathBlowState")
	if StateManager:GetServerState(executorId, "Action")
		or StateManager:GetServerState(executorId, "Stun")
		or StateManager:GetServerState(executorId, "Stunned")
		or StateManager:GetServerState(executorId, "Knocked")
		or StateManager:GetServerState(executorId, "BeingGripped")
		or StateManager:GetServerState(executorId, "Dead")
		or not targetIsExecutable
		or hasState(target, targetId, "BeingGripped")
		or hasState(target, targetId, "Dead")
	then
		return false
	end
	if reservedTargets[target] and reservedTargets[target] ~= executor then
		return false
	end

	return (executorRoot.Position - targetRoot.Position).Magnitude <= MAX_EXECUTE_DISTANCE
end

local function alignForExecute(executorRoot: BasePart, targetRoot: BasePart)
	local look = targetRoot.CFrame.LookVector * Vector3.new(1, 0, 1)
	if look.Magnitude <= 0.001 then
		local offset = executorRoot.Position - targetRoot.Position
		look = Vector3.new(offset.X, 0, offset.Z)
	end
	if look.Magnitude <= 0.001 then
		look = Vector3.zAxis
	end

	local forward = look.Unit
	local targetPosition = targetRoot.Position
	local executorPosition = targetPosition + forward * EXECUTE_SNAP_DISTANCE
	targetRoot.CFrame = CFrame.lookAt(targetPosition, executorPosition)
	executorRoot.CFrame = CFrame.lookAt(executorPosition, targetPosition)
	executorRoot.AssemblyLinearVelocity = Vector3.zero
	executorRoot.AssemblyAngularVelocity = Vector3.zero
	targetRoot.AssemblyLinearVelocity = Vector3.zero
	targetRoot.AssemblyAngularVelocity = Vector3.zero
	executorRoot.Anchored = true
	targetRoot.Anchored = false
end

local function createExecuteJoint(executorRoot: BasePart, targetRoot: BasePart): Motor6D
	local old = executorRoot:FindFirstChild("ExecuteJoint")
	if old then
		old:Destroy()
	end

	local joint = Instance.new("Motor6D")
	joint.Name = "ExecuteJoint"
	joint.Part0 = executorRoot
	joint.Part1 = targetRoot
	joint.C0 = CFrame.new(0, 0, -EXECUTE_SNAP_DISTANCE) * CFrame.Angles(0, math.rad(180), 0)
	joint.Parent = executorRoot
	return joint
end

--| Module Functions |--
function NPCExecute.CanExecute(executor: Model, target: Model): boolean
	if activeExecutions[executor] ~= nil then
		return false
	end
	return canExecute(executor, target)
end

function NPCExecute.TryExecute(executor: Model, target: Model): boolean
	local now = Workspace:GetServerTimeNow()
	if activeExecutions[executor] ~= nil or now < (nextUseTimes[executor] or 0) or not canExecute(executor, target) then
		return false
	end
	nextUseTimes[executor] = now + EXECUTE_COOLDOWN

	local root = executor:FindFirstChild("HumanoidRootPart") :: BasePart
	local targetRoot = target:FindFirstChild("HumanoidRootPart") :: BasePart
	local targetHumanoid = target:FindFirstChildOfClass("Humanoid") :: Humanoid
	alignForExecute(root, targetRoot)

	local animation = ReplicatedStorage.Animations:FindFirstChild("Gripping")
	local animationId = if animation and animation:IsA("Animation") then animation.AnimationId else ""
	local metadata = getAnimationMetadata(animationId)
	local executorId = getCombatantId(executor)
	local targetId = getCombatantId(target)
	local token = (activeExecutions[executor] or 0) + 1
	activeExecutions[executor] = token
	activeTargets[executor] = target
	reservedTargets[target] = executor

	NPCMovement.Cancel(executor)
	StateManager:AddState(targetId, "BeingGripped", true, {
		Duration = metadata.Duration,
		ReplicateToClient = true,
		Executor = executorId,
	})
	StateManager:AddState(executorId, "Action", true, {
		Duration = metadata.Duration,
		ReplicateToClient = true,
	})
	StateManager:AddState(executorId, "Gripping", true, {
		Duration = metadata.Duration,
		ReplicateToClient = true,
		Target = targetId,
	})
	StateManager:AddState(targetId, "Ragdoll", nil)
	StateManager:AddState(targetId, "DeathBlowState", nil)
	StateManager:AddState(targetId, "Action", nil)
	StateManager:AddState(targetId, "Locked", nil)
	StateManager:AddState(targetId, "NoLean", nil)
	StateManager:AddState(targetId, "IFrame", nil)

	targetHumanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
	targetHumanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
	targetHumanoid.PlatformStand = true
	setTargetPhysics(target)
	createExecuteJoint(root, targetRoot)

	local fxPayload = {
		Type = "SaberExecute",
		Victim = target,
		Target = target,
		Duration = metadata.Duration,
		FXDelay = metadata.ExecuteTime,
	}
	FXManager.Play("ExecuteFX", executor, fxPayload)

	if animationId ~= "" then
		AnimationBroadcast:FireAllClients({
			Action = "Play",
			AnimationId = animationId,
			Name = animation.Name,
			TrackId = "NPCExecute_" .. executor.Name,
			Character = executor,
			StartServerTime = Workspace:GetServerTimeNow(),
			Speed = 1,
			BaseSpeed = 1,
			Looped = false,
			Priority = Enum.AnimationPriority.Action,
			TransitionTime = 0.1,
			AnimationType = "NPCReplicated",
			NoServerAnimator = true,
			NoTimeSync = false,
			SyncTime = true,
		})
	end

	task.spawn(function()
		local startedAt = os.clock()
		while activeExecutions[executor] == token do
			if not executor.Parent or not target.Parent
				or StateManager:GetServerState(executorId, "Stun")
				or StateManager:GetServerState(executorId, "Stunned") then
				break
			end

			if os.clock() - startedAt >= metadata.Duration then
				targetHumanoid.BreakJointsOnDeath = false
				DamageTracker:RecordGrip(target, executor)
				targetHumanoid:TakeDamage(targetHumanoid.MaxHealth + 100)
				targetHumanoid:TakeDamage(targetHumanoid.Health)
				if targetHumanoid.Health <= 0 then
					DamageTracker:CaptureDeath(target)
				end
				targetRoot.AssemblyLinearVelocity = Vector3.zero
				targetRoot.AssemblyAngularVelocity = Vector3.zero
				break
			end
			task.wait(0.03)
		end

		clearExecution(executor, target, token)
	end)

	return true
end

function NPCExecute.Cancel(executor: Model)
	local token = activeExecutions[executor]
	if token then
		clearExecution(executor, activeTargets[executor], token)
	end
end

return NPCExecute
