--!strict

--| Services |--
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

--| Modules |--
local CombatantUtil = require(ReplicatedStorage.Shared.combat.CombatantUtil)
local Cooldowns = require(ReplicatedStorage.Shared.cooldown.cooldowns)
local FXManager = require(ReplicatedStorage.Shared.fx.fxManager)
local SpeedService = require(ReplicatedStorage.Shared.speed.speed)
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)

--| Types |--
type PartState = {
	canCollide: boolean,
	massless: boolean,
}

type CarrySession = {
	carrier: Model,
	carrierId: string,
	carrierPlayer: Player,
	target: Model,
	targetId: string,
	targetHumanoid: Humanoid,
	targetRoot: BasePart,
	joint: Motor6D,
	partStates: {[BasePart]: PartState},
	network: any,
	actionId: any,
	deadline: number,
	addedIFrame: boolean,
	cleaned: boolean,
}

--| Constants |--
local CARRY_COOLDOWN = 0.75
local CARRY_TARGET_IMMUNITY = 2
local CARRY_SPEED_MULTIPLIER = 0.72
local MAX_CARRY_DURATION = 12
local MAX_CARRY_DISTANCE = 8
local MAX_VERTICAL_DISTANCE = 5

--| Tables |--
local Carry = {}
local ActiveCarries: {[string]: CarrySession} = {}
local TargetCarriers: {[string]: string} = {}

--| Local Functions |--
local function makeResult(accepted: boolean, reason: string?, extra: {[string]: any}?)
	local result = extra or {}
	result.accepted = accepted
	result.reason = reason
	result.error = reason
	return result
end

local function resolveNetwork(context: any): any
	return typeof(context) == "table" and context.network or context
end

local function reconcile(character: Model, actionType: string, actionId: any, reason: string?)
	StateManager:Reconcile(character, "Action", {
		ActionName = "Carry",
		ActionType = actionType,
		ActionId = actionId,
		Reason = reason,
		Timestamp = Workspace:GetServerTimeNow(),
		Sender = character,
	})
end

local function hasCarryActionBypass(character: Model): boolean
	return character:GetAttribute("CarryDoesNotUseAction") == true
end

local function setTargetPhysics(target: Model): {[BasePart]: PartState}
	local partStates: {[BasePart]: PartState} = {}

	for _, descendant in ipairs(target:GetDescendants()) do
		if descendant:IsA("BasePart") then
			partStates[descendant] = {
				canCollide = descendant.CanCollide,
				massless = descendant.Massless,
			}
			descendant.CanCollide = false
			descendant.Massless = true
		end
	end

	return partStates
end

local function restoreTargetPhysics(partStates: {[BasePart]: PartState})
	for part, state in pairs(partStates) do
		if part.Parent then
			part.CanCollide = state.canCollide
			part.Massless = state.massless
		end
	end
end

local function findTarget(targetId: any): Model?
	if typeof(targetId) ~= "string" then
		return nil
	end

	local alive = Workspace:FindFirstChild("Alive")
	local directTarget = alive and alive:FindFirstChild(targetId)
	if directTarget and directTarget:IsA("Model") then
		return directTarget
	end

	for _, player in ipairs(Players:GetPlayers()) do
		if player.Name == targetId or tostring(player.UserId) == targetId then
			return player.Character
		end
	end

	return CombatantUtil.GetCharacterFromCombatantId(targetId)
end

local function stopCarry(session: CarrySession, reason: string, applyImmunity: boolean?)
	if session.cleaned then
		return
	end
	session.cleaned = true

	ActiveCarries[session.carrierId] = nil
	TargetCarriers[session.targetId] = nil

	if session.joint.Parent then
		session.joint:Destroy()
	end

	restoreTargetPhysics(session.partStates)
	SpeedService:RemoveModifier(session.carrier, "Carrying")
	SpeedService:RemoveModifier(session.target, "Carried")

	if session.targetHumanoid.Parent then
		session.targetHumanoid.PlatformStand = false
		session.targetHumanoid.AutoRotate = true
	end

	StateManager:AddState(session.carrierId, "Carrying", nil)
	local carrierAction = StateManager:GetServerState(session.carrierId, "Action")
	if carrierAction and carrierAction.Source == "Carry" then
		StateManager:AddState(session.carrierId, "Action", nil)
	end
	StateManager:AddState(session.targetId, "Carried", nil)
	if session.addedIFrame then
		local targetIFrame = StateManager:GetServerState(session.targetId, "IFrame")
		if targetIFrame and targetIFrame.Source == "Carry" then
			StateManager:AddState(session.targetId, "IFrame", nil)
		end
	end

	if session.target.Parent and session.targetHumanoid.Health > 0 and StateManager:GetServerState(session.targetId, "Knocked") then
		StateManager:AddState(session.targetId, "Ragdoll", true, {
			ReplicateToClient = true,
		})
	end

	if applyImmunity ~= false then
		Cooldowns:Start(session.target, "CarryTarget", CARRY_TARGET_IMMUNITY)
	end

	if session.network then
		session.network:RemovePersistentAction(session.carrierPlayer, "CarryVisual")
	end
	FXManager.Play("CarryFX", session.carrier, {
		Type = "Stop",
		Target = session.target,
		Reason = reason,
	})
end

local function shouldStop(session: CarrySession): (boolean, string)
	if not session.carrier.Parent or not session.target.Parent then
		return true, "CharacterRemoved"
	end
	if os.clock() >= session.deadline then
		return true, "DurationExpired"
	end

	local carrierHumanoid = session.carrier:FindFirstChildOfClass("Humanoid")
	if not carrierHumanoid or carrierHumanoid.Health <= 0 or session.targetHumanoid.Health <= 0 then
		return true, "Death"
	end
	if not StateManager:GetServerState(session.carrierId, "Carrying") then
		return true, "StateCleared"
	end
	if not StateManager:GetServerState(session.targetId, "Knocked") then
		return true, "TargetRecovered"
	end

	for _, stateName in ipairs({ "Stunned", "Ragdoll", "Knocked", "BlockBroken", "DeathBlowState" }) do
		if StateManager:GetServerState(session.carrierId, stateName) then
			return true, stateName
		end
	end

	return false, ""
end

local function beginCarry(
	player: Player,
	target: Model,
	network: any,
	actionId: any,
	duration: number,
	restoreOnly: boolean?
): (boolean, string?)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local targetHumanoid = target:FindFirstChildOfClass("Humanoid")
	local targetRoot = target:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not character or not humanoid or not root or not targetHumanoid or not targetRoot then
		return false, "MissingCharacterParts"
	end

	local carrierId = CombatantUtil.GetCombatantIdFromCharacter(character)
	local targetId = CombatantUtil.GetCombatantIdFromCharacter(target)
	if not carrierId or not targetId or carrierId == targetId then
		return false, "InvalidTarget"
	end

	local previousSession = ActiveCarries[carrierId]
	if previousSession then
		stopCarry(previousSession, "Replaced", false)
	end

	local existingCarrierId = TargetCarriers[targetId]
	if existingCarrierId and ActiveCarries[existingCarrierId] then
		return false, "AlreadyCarried"
	end

	local partStates = setTargetPhysics(target)
	targetHumanoid.PlatformStand = true
	targetHumanoid.AutoRotate = false
	targetRoot.AssemblyLinearVelocity = Vector3.zero
	targetRoot.AssemblyAngularVelocity = Vector3.zero
	target:PivotTo(root.CFrame * CFrame.new(1.1, 1.1, 0.3) * CFrame.Angles(0, 0, math.rad(90)))

	local joint = Instance.new("Motor6D")
	joint.Name = "CarryJoint"
	joint.Part0 = root
	joint.Part1 = targetRoot
	joint.C0 = CFrame.new(1.1, 1.1, 0.3) * CFrame.Angles(0, 0, math.rad(90))
	joint.Parent = root

	local session: CarrySession = {
		carrier = character,
		carrierId = carrierId,
		carrierPlayer = player,
		target = target,
		targetId = targetId,
		targetHumanoid = targetHumanoid,
		targetRoot = targetRoot,
		joint = joint,
		partStates = partStates,
		network = network,
		actionId = actionId,
		deadline = os.clock() + duration,
		addedIFrame = StateManager:GetServerState(targetId, "IFrame") == nil,
		cleaned = false,
	}
	ActiveCarries[carrierId] = session
	TargetCarriers[targetId] = carrierId

	SpeedService:AddModifier(character, "Carrying", "Mult", CARRY_SPEED_MULTIPLIER)
	SpeedService:AddModifier(target, "Carried", "Base", 0, 100)

	local stateData = {
		Duration = duration,
		ReplicateToClient = true,
		RestoreHandler = "Carry",
		Target = targetId,
		Carrier = carrierId,
		SpeedMultiplier = CARRY_SPEED_MULTIPLIER,
	}
	StateManager:AddState(carrierId, "Carrying", true, stateData)
	StateManager:AddState(targetId, "Carried", true, stateData)
	StateManager:AddState(targetId, "Ragdoll", nil)
	if session.addedIFrame then
		local iFrameData = table.clone(stateData)
		iFrameData.Source = "Carry"
		StateManager:AddState(targetId, "IFrame", true, iFrameData)
	end

	if not hasCarryActionBypass(character) then
		local actionData = table.clone(stateData)
		actionData.Source = "Carry"
		StateManager:AddState(carrierId, "Action", true, actionData)
	end

	local fxPayload = {
		FXName = "CarryFX",
		Type = "Start",
		Target = target,
		Duration = duration,
	}
	network:AddPersistentAction(player, "CarryVisual", fxPayload, nil, duration)
	FXManager.Play("CarryFX", character, fxPayload)

	if not restoreOnly then
		reconcile(character, "Confirm", actionId)
	end

	task.spawn(function()
		while ActiveCarries[carrierId] == session do
			local stop, reason = shouldStop(session)
			if stop then
				stopCarry(session, reason)
				break
			end
			task.wait(0.05)
		end
	end)

	return true, nil
end

--| Module Functions |--
function Carry.Carry(player: Player, data: any, tick: number, context: any)
	local network = resolveNetwork(context)
	local actionId = context and context.actionId or tick
	local character = player.Character
	if not character then
		return makeResult(false, "CharacterNotReady")
	end

	local carrierId = CombatantUtil.GetCombatantIdFromCharacter(character)
	if not carrierId then
		reconcile(character, "Cancel", actionId, "MissingCombatantId")
		return makeResult(false, "MissingCombatantId")
	end

	local activeSession = carrierId and ActiveCarries[carrierId]
	if activeSession then
		stopCarry(activeSession, "ManualDrop")
		reconcile(character, "Confirm", actionId)
		return makeResult(true, nil, {
			interaction = "Carry",
			stage = "Drop",
		})
	end

	if Cooldowns:Has(player, "Carry") then
		reconcile(character, "Cancel", actionId, "Cooldown")
		return makeResult(false, "Cooldown")
	end
	if StateManager:GetServerState(carrierId, "Stunned")
		or StateManager:GetServerState(carrierId, "Ragdoll")
		or StateManager:GetServerState(carrierId, "Knocked")
		or StateManager:GetServerState(carrierId, "BeingGripped")
		or StateManager:GetServerState(carrierId, "Carried")
	then
		reconcile(character, "Cancel", actionId, "Busy")
		return makeResult(false, "Busy")
	end
	if StateManager:GetServerState(carrierId, "Action") then
		reconcile(character, "Cancel", actionId, "ActionLocked")
		return makeResult(false, "ActionLocked")
	end

	local target = findTarget(data.TargetId)
	local targetHumanoid = target and target:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local targetRoot = target and target:FindFirstChild("HumanoidRootPart") :: BasePart?
	local targetId = target and CombatantUtil.GetCombatantIdFromCharacter(target)
	if not target or not targetHumanoid or not root or not targetRoot or not targetId then
		reconcile(character, "Cancel", actionId, "NoTarget")
		return makeResult(false, "NoTarget")
	end
	if targetHumanoid.Health <= 0
		or not StateManager:GetServerState(targetId, "Knocked")
		or StateManager:GetServerState(targetId, "Carried")
		or StateManager:GetServerState(targetId, "BeingGripped")
		or Cooldowns:Has(target, "CarryTarget")
	then
		reconcile(character, "Cancel", actionId, "TargetInvalid")
		return makeResult(false, "TargetInvalid")
	end

	local offset = targetRoot.Position - root.Position
	local horizontalDistance = Vector2.new(offset.X, offset.Z).Magnitude
	if horizontalDistance > MAX_CARRY_DISTANCE or math.abs(offset.Y) > MAX_VERTICAL_DISTANCE then
		reconcile(character, "Cancel", actionId, "TooFar")
		return makeResult(false, "TooFar")
	end

	Cooldowns:Start(player, "Carry", CARRY_COOLDOWN)
	local started, reason = beginCarry(player, target, network, actionId, MAX_CARRY_DURATION)
	if not started then
		reconcile(character, "Cancel", actionId, reason)
		return makeResult(false, reason)
	end

	return makeResult(true, nil, {
		interaction = "Carry",
		stage = "Start",
		targetId = targetId,
		duration = MAX_CARRY_DURATION,
	})
end

function Carry.Restore(player: Player, snapshot: any, network: any)
	local states = snapshot.gameplay and snapshot.gameplay.states or {}
	local carryingState = states.Carrying
	local character = player.Character
	local carrierId = character and CombatantUtil.GetCombatantIdFromCharacter(character)
	local activeSession = carrierId and ActiveCarries[carrierId]

	if typeof(carryingState) ~= "table" or carryingState.Value == false then
		if activeSession then
			stopCarry(activeSession, "RollbackClear", false)
		end
		return
	end

	local target = findTarget(carryingState.Target)
	if not target then
		if activeSession then
			stopCarry(activeSession, "RollbackMissingTarget", false)
		end
		return
	end

	local remainingTicks = math.max(1, (carryingState.EndTick or snapshot.tick) - snapshot.tick)
	local duration = math.min(MAX_CARRY_DURATION, remainingTicks * network.TICK_DT)
	if activeSession and not activeSession.cleaned and activeSession.target == target then
		activeSession.deadline = os.clock() + duration
		return
	end

	beginCarry(player, target, network, "RollbackCarry", duration, true)
end

Players.PlayerRemoving:Connect(function(player)
	for _, activeSession in pairs(ActiveCarries) do
		local targetPlayer = Players:GetPlayerFromCharacter(activeSession.target)
		if activeSession.carrierPlayer == player or targetPlayer == player then
			stopCarry(activeSession, "PlayerRemoving", false)
			break
		end
	end
end)

return Carry
