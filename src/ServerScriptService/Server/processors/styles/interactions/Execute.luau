--!strict

local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local KeyframeSequenceProvider = game:GetService("KeyframeSequenceProvider")

local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local FXManager = require(ReplicatedStorage.Shared.fx.fxManager)
local CombatantUtil = require(ReplicatedStorage.Shared.combat.CombatantUtil)
local SnapshotHistory = require(ServerScriptService.Server.services.NetworkService.SnapshotHistory)
local DamageTracker = require(ServerScriptService.Server.services.combat.DamageTracker)

local Execute = {}
local ActiveGrips = {}
local AnimCache = {}

local RECENT_GROUND_WINDOW = 0.15
local GROUND_RAY_BUFFER = 4.2
local MAX_GRIP_DIST = 8
local LAG_BUFFER = 8 

local function SetTargetPhysics(target: Model): {[BasePart]: {CanCollide: boolean, Massless: boolean}}
	local states = {}
	for _, descendant in ipairs(target:GetDescendants()) do
		if descendant:IsA("BasePart") then
			states[descendant] = {
				CanCollide = descendant.CanCollide,
				Massless = descendant.Massless,
			}
			descendant.CanCollide = false
			descendant.Massless = true
		end
	end
	return states
end

local function RestoreTargetPhysics(states: {[BasePart]: {CanCollide: boolean, Massless: boolean}}?)
	if not states then
		return
	end
	for part, state in pairs(states) do
		if part.Parent then
			part.CanCollide = state.CanCollide
			part.Massless = state.Massless
		end
	end
end

local function MakeResult(accepted: boolean, reason: string?, extra: {[string]: any}?)
	local result = extra or {}
	result.accepted = accepted
	result.reason = reason
	if reason then
		result.error = reason
	end
	return result
end

local function ResolveNetwork(netOrContext: any): any
	if typeof(netOrContext) == "table" and netOrContext.network then
		return netOrContext.network
	end
	return netOrContext
end

local function ResolveActionId(pathData: any, fallbackTick: any, context: any?): any
	if typeof(pathData) == "table" and pathData.ActionId ~= nil then
		return pathData.ActionId
	end
	if typeof(context) == "table" and context.actionId ~= nil then
		return context.actionId
	end
	return fallbackTick
end

local function SecondsToTicks(seconds: number, tickDt: number): number
	return math.max(1, math.floor((seconds / tickDt) + 0.5))
end

local function ReconcileAction(character: Model, actionName: string, actionType: string, timestamp: number, actionId: any, extra: any?)
	local d: any = {
		ActionName = actionName,
		ActionType = actionType,
		Sender = character,
		Timestamp = timestamp,
		ActionId = actionId,
	}
	if typeof(extra) == "table" then
		for k, v in pairs(extra) do
			if d[k] == nil then d[k] = v end
		end
	end
	StateManager:Reconcile(character, "Action", d)
end

local function GetAnimMetaData(animId: string)
	if AnimCache[animId] then return AnimCache[animId] end

	local meta = { Duration = 4.0, ExecuteTime = 3.0 }
	local ok, sequence = pcall(function()
		return KeyframeSequenceProvider:GetKeyframeSequenceAsync(animId)
	end)

	if ok and sequence then
		local maxTime = 0
		for _, keyframe in ipairs(sequence:GetKeyframes()) do
			if keyframe.Time > maxTime then maxTime = keyframe.Time end
			for _, marker in ipairs(keyframe:GetMarkers()) do
				if marker.Name == "Execute" then
					meta.ExecuteTime = keyframe.Time
				end
			end
		end
		meta.Duration = maxTime > 0 and maxTime or 2.0
		sequence:Destroy()
	end

	AnimCache[animId] = meta
	return meta
end

local function CleanupGrip(attackerId, targetId, char, target, network, tickID)
	network = ResolveNetwork(network)
	local gripSession = ActiveGrips[attackerId]
	ActiveGrips[attackerId] = nil

	local root = char:FindFirstChild("HumanoidRootPart")
	local tRoot = target and target:FindFirstChild("HumanoidRootPart")
	local tHum = target and target:FindFirstChildOfClass("Humanoid")

	if root then root.Anchored = false end

	local weld = root and root:FindFirstChild("ExecuteJoint")
	if weld then weld:Destroy() end

	if tHum then
		if tHum.Health > 0 then
			RestoreTargetPhysics(gripSession and gripSession.PartStates)
			tHum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, true)
			tHum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, true)
			tHum.PlatformStand = false
			tHum:ChangeState(Enum.HumanoidStateType.GettingUp)

			if tRoot then tRoot.Anchored = false end
		else
			tHum.PlatformStand = true
			tHum:SetStateEnabled(Enum.HumanoidStateType.GettingUp, false)
			tHum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
			tHum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
			tHum:ChangeState(Enum.HumanoidStateType.Dead)

			if tRoot then 
				tRoot.Anchored = false 
				tRoot.AssemblyLinearVelocity = Vector3.zero
				tRoot.AssemblyAngularVelocity = Vector3.zero
			end
		end
	end

	StateManager:AddState(attackerId, "Gripping", nil)
	StateManager:AddState(attackerId, "Action", nil)

	if targetId then
		if tHum and tHum.Health > 0 then
			local knockedState = StateManager:GetServerState(targetId, "Knocked")
			if knockedState then
				local recoveryTime = knockedState.RecoveryTime or 0
				if os.clock() >= recoveryTime then
					StateManager:AddState(targetId, "Knocked", false)
					StateManager:AddState(targetId, "Ragdoll", false)
					StateManager:AddState(targetId, "Action", false)
				else
					StateManager:AddState(targetId, "Ragdoll", true)
				end
			end
		else
			StateManager:AddState(targetId, "Knocked", nil)
			StateManager:AddState(targetId, "Ragdoll", nil)
		end
		StateManager:AddState(targetId, "BeingGripped", nil)
	end

	local player = game.Players:GetPlayerFromCharacter(char)
	if player then
		ReconcileAction(char, "Execute", "Cancel", Workspace:GetServerTimeNow(), tickID)

		if network.RemovePersistentAction then
			network:RemovePersistentAction(player, "ExecuteVisual")
			network:RemovePersistentAction(player, "Anim_Execute_" .. tostring(tickID))
			network:RemovePersistentAction(player, "Anim_Execute_" .. tostring(player.UserId))
		end

		FXManager.Play("ExecuteFX", char, {Type = "StopExecute", Target = target})

		local animObject = ReplicatedStorage.Animations:FindFirstChild("Gripping")
		local animationId = animObject and animObject.AnimationId or ""

		if network.remotes then
			network.remotes.AnimationBroadcast:FireAllClients({
				Action = "Stop",
				AnimationId = animationId,
				TrackId = "Execute_" .. tostring(tickID),
				Character = char,
			})
		end
	end
end

function Execute.Execute(player: Player, pathData: any, tickID: number, net: any)
	local context = net
	net = ResolveNetwork(net)
	local actionId = ResolveActionId(pathData, tickID, context)
	local char = player.Character
	if not char then return MakeResult(false, "CharacterNotReady") end

	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart")
	if not hum or not root then return MakeResult(false, "MissingCharacterParts") end

	local attackerId = CombatantUtil.GetCombatantIdFromCharacter(char)

	if StateManager:GetServerState(attackerId, "Gripping") then
		local data = ActiveGrips[attackerId]
		if data then
			CleanupGrip(attackerId, data.Id, char, data.Instance, net, actionId)
		end
		return MakeResult(true, nil, {
			interaction = "Execute",
			stage = "Cancel",
			clientTick = tickID,
		})
	end

	if StateManager:GetServerState(attackerId, "Action") or StateManager:GetServerState(attackerId, "Stunned") then
		ReconcileAction(char, "Execute", "Cancel", Workspace:GetServerTimeNow(), actionId, {Reason = "Busy"})
		return MakeResult(false, "Busy")
	end

	local serverTime = Workspace:GetServerTimeNow()
	local rtt = (net.LastRTT and net.LastRTT[player]) or 0.1
	local jitter = (net.RTTJitter and net.RTTJitter[player]) or 0.05
	local clientViewTime = math.clamp(serverTime - (rtt / 2) - jitter, serverTime - 0.5, serverTime)

	local attackerSnap = SnapshotHistory.GetAt(player, clientViewTime)
	if not attackerSnap then
		ReconcileAction(char, "Execute", "Cancel", serverTime, actionId, {Reason = "NoSnapshot"})
		return MakeResult(false, "NoSnapshot")
	end

	local targetName = pathData.TargetId
	local target = Workspace.Alive:FindFirstChild(targetName)
	local targetRoot = target and target:FindFirstChild("HumanoidRootPart")
	local targetHum = target and target:FindFirstChildOfClass("Humanoid")
	local targetId = target and CombatantUtil.GetCombatantIdFromCharacter(target)

	if not target or not targetRoot or not targetHum then 
		ReconcileAction(char, "Execute", "Cancel", Workspace:GetServerTimeNow(), actionId, {Reason = "NoTarget"}) 
		return MakeResult(false, "NoTarget")
	end

	local wasGroundedRecently = false
	local samples = 4
	for i = 0, samples do
		local checkTime = clientViewTime - (i * (RECENT_GROUND_WINDOW / samples))
		local snap = SnapshotHistory.GetAt(player, checkTime)

		if snap then
			if snap.isGrounded or snap.humState == Enum.HumanoidStateType.Landed then
				wasGroundedRecently = true
				break
			end

			local rayParams = RaycastParams.new()
			rayParams.FilterType = Enum.RaycastFilterType.Exclude
			rayParams.FilterDescendantsInstances = {Workspace.Alive}
			local rayResult = Workspace:Raycast(snap.pos, Vector3.new(0, -GROUND_RAY_BUFFER, 0), rayParams)

			if rayResult then
				wasGroundedRecently = true
				break
			end
		end
	end

	if not wasGroundedRecently then
		ReconcileAction(char, "Execute", "Cancel", serverTime, actionId, {Reason = "Airborne"})
		return MakeResult(false, "Airborne")
	end

	local tPlayer = game.Players:GetPlayerFromCharacter(target)
	local tPos = target.PrimaryPart and target.PrimaryPart.Position or target:GetPivot().Position

	if tPlayer then
		local tSnap = SnapshotHistory.GetAt(tPlayer, clientViewTime)
		if tSnap then tPos = tSnap.pos end
	end

	local travelAllowance = (hum.WalkSpeed * (rtt / 2))
	local totalMaxDist = MAX_GRIP_DIST + travelAllowance + LAG_BUFFER
	local dist = (attackerSnap.pos - tPos).Magnitude

	if dist > totalMaxDist then
		ReconcileAction(char, "Execute", "Cancel", serverTime, actionId, {Reason = "TooFar", Dist = dist, Max = totalMaxDist})
		return MakeResult(false, "TooFar", {
			dist = dist,
			maxDistance = totalMaxDist,
		})
	end

	if not StateManager:GetServerState(targetId, "Knocked") or StateManager:GetServerState(targetId, "BeingGripped") then
		ReconcileAction(char, "Execute", "Cancel", serverTime, actionId, {Reason = "TargetInvalid"})
		return MakeResult(false, "TargetInvalid")
	end

	ReconcileAction(char, "Execute", "Confirm", serverTime, actionId)

	local currentGripSession = {
		Instance = target,
		Id = targetId,
		PartStates = SetTargetPhysics(target),
	}
	ActiveGrips[attackerId] = currentGripSession

	StateManager:AddState(targetId, "Ragdoll", nil)

	targetHum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
	targetHum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)

	if root then
		root.Anchored = true
	end

	local animObject = ReplicatedStorage.Animations:FindFirstChild("Gripping")
	local animationId = animObject and animObject.AnimationId or ""
	local meta = GetAnimMetaData(animationId)
	local startTick = net:GetTick()
	local endTick = startTick + SecondsToTicks(meta.Duration, net.TICK_DT)
	local trackId = "Execute_" .. tostring(actionId)

	StateManager:AddState(attackerId, "Action", true, {
		Duration = meta.Duration,
		StartTick = startTick,
		EndTick = endTick,
		ReplicateToClient = true,
	})
	StateManager:AddState(attackerId, "Gripping", true, {
		Duration = meta.Duration,
		StartTick = startTick,
		EndTick = endTick,
		ReplicateToClient = true,
		RestoreHandler = "Execute",
		Target = targetId,
	})
	StateManager:AddState(targetId, "BeingGripped", true, {
		Duration = meta.Duration,
		StartTick = startTick,
		EndTick = endTick,
		ReplicateToClient = true,
		RestoreHandler = "Execute",
		Executor = attackerId,
	})

	local weld = Instance.new("Motor6D")
	weld.Name = "ExecuteJoint"
	weld.Part0 = targetRoot
	weld.Part1 = root
	weld.C0 = CFrame.Angles(0, math.rad(180), 0)
	weld.Parent = root

	local fxPayload = {
		Type = "SaberExecute",
		Victim = target,
		Target = target,
		Duration = meta.Duration,
		FXDelay = meta.ExecuteTime,
	}

	net:AddPersistentAction(player, "ExecuteVisual", fxPayload, nil, nil, player)
	FXManager.Play("ExecuteFX", char, fxPayload)

	local animationPayload = nil
	if animationId ~= "" then
		animationPayload = {
			Action = "Play",
			AnimationId = animationId,
			TrackId = trackId,
			Character = char,
			StartServerTime = serverTime,
			Speed = 1,
			BaseSpeed = 1,
			Looped = false,
			Priority = Enum.AnimationPriority.Action,
			TransitionTime = 0.1,
			ActionId = actionId,
			SnapCFrame = root.CFrame,
		}
		StateManager:AddState(attackerId, "Gripping", true, {
			Duration = meta.Duration,
			StartTick = startTick,
			EndTick = endTick,
			ReplicateToClient = true,
			RestoreHandler = "Execute",
			Target = targetId,
			Animation = animationPayload,
		})
		net:AddPersistentAction(player, "Anim_" .. trackId, nil, animationPayload, meta.Duration, player)
	end

	task.spawn(function()
		local startTime = os.clock()
		local hasKilled = false
		local diedConn = hum.Died:Connect(function() ActiveGrips[attackerId] = nil end)

		while ActiveGrips[attackerId] == currentGripSession do
			if not char.Parent or not target.Parent then break end
			if StateManager:GetServerState(attackerId, "Stunned") then break end

			local elapsed = os.clock() - startTime

			if not hasKilled and elapsed >= meta.Duration then
				hasKilled = true
				if targetHum and target.Parent then
					targetHum.BreakJointsOnDeath = false

					DamageTracker:RecordGrip(target, char)
					targetHum:TakeDamage(targetHum.MaxHealth + 100)
					if targetHum.Health <= 0 then
						DamageTracker:CaptureDeath(target)
					end

					if targetRoot then
						targetRoot.Anchored = true
						targetRoot.AssemblyLinearVelocity = Vector3.zero
						targetRoot.AssemblyAngularVelocity = Vector3.zero
					end
				end
			end

			if elapsed >= meta.Duration then break end
			task.wait(0.03)
		end

		if diedConn then diedConn:Disconnect() end
		if ActiveGrips[attackerId] == currentGripSession then
			CleanupGrip(attackerId, targetId, char, target, net, actionId)
		end
	end)

	return MakeResult(true, nil, {
		interaction = "Execute",
		stage = "Start",
		targetId = targetId,
		startTick = startTick,
		endTick = endTick,
		animation = animationPayload,
		clientTick = tickID,
	})
end

return Execute
