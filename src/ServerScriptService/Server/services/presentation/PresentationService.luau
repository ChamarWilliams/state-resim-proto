--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local AnimationSetHelper = require(ServerScriptService.Server.services.animation.AnimationSetHelper)
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)
local PresentationTypes = require(ReplicatedStorage.Shared.presentation.PresentationTypes)
local RemoteRegistry = require(ServerScriptService.Server.services.NetworkService.network.remotes)
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)

local PresentationService = {}

local CONFIG = GameConfig.Framework.Network.Presentation
local ACTION_PRIORITY = {
	"Dashing",
	"WallRunning",
	"Sliding",
	"Crouching",
	"Blocking",
	"Parrying",
	"Critical",
	"Swinging",
	"Attacking",
	"Equipping",
	"Unequipping",
	"Igniting",
	"DeIgniting",
	"Carrying",
	"Executing",
}

local ACTION_NAMES = {
	Dashing = PresentationTypes.ActionStates.Dash,
	WallRunning = PresentationTypes.ActionStates.WallRun,
	Sliding = PresentationTypes.ActionStates.Slide,
	Crouching = PresentationTypes.ActionStates.Crouch,
	Blocking = PresentationTypes.ActionStates.Block,
	Parrying = PresentationTypes.ActionStates.Parry,
	Critical = PresentationTypes.ActionStates.Attack,
	Swinging = PresentationTypes.ActionStates.Attack,
	Attacking = PresentationTypes.ActionStates.Attack,
	Equipping = PresentationTypes.ActionStates.Equip,
	Unequipping = PresentationTypes.ActionStates.Equip,
	Igniting = PresentationTypes.ActionStates.Ignite,
	DeIgniting = PresentationTypes.ActionStates.Ignite,
	Carrying = PresentationTypes.ActionStates.Carry,
	Executing = PresentationTypes.ActionStates.Execute,
}

local VALID_MOVEMENT_MODES = {}
for _, mode in pairs(PresentationTypes.MovementModes) do
	VALID_MOVEMENT_MODES[mode] = true
end

type CharacterState = {
	lastMovementMode: string?,
	locomotionStartedAt: number,
	lastLocomotionToken: string?,
	seq: number,
	heldActionFields: any?,
	heldActionUntil: number?,
}

PresentationService._initialized = false
PresentationService._remote = nil :: UnreliableRemoteEvent?
PresentationService._characterStates = {} :: {[Player]: CharacterState}
PresentationService._networkService = nil :: any

local function getStateBucket(character: Model): {[string]: any}
	local allStates = StateManager.GetAllStates()
	local guid = character:GetAttribute("NPC_GUID") or character.Name
	return allStates[guid] or {}
end

local function getRoot(character: Model): BasePart?
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

local function getHumanoid(character: Model): Humanoid?
	return character:FindFirstChildOfClass("Humanoid")
end

local function getAnimationPayload(stateName: string, state: any): any?
	if typeof(state) ~= "table" then
		return nil
	end

	if typeof(state.Animation) == "table" then
		return state.Animation
	end

	local nested = state.Dash or state.WallRun or state.Slide or state.Crouch or state.Attack or state.Equipment
	if typeof(nested) == "table" and typeof(nested.Animation) == "table" then
		return nested.Animation
	end

	if typeof(state[stateName]) == "table" and typeof(state[stateName].Animation) == "table" then
		return state[stateName].Animation
	end

	return nil
end

local function chooseAction(states: {[string]: any}): (string, any?, any?)
	for _, stateName in ipairs(ACTION_PRIORITY) do
		local state = states[stateName]
		if state ~= nil then
			return ACTION_NAMES[stateName] or stateName, state, getAnimationPayload(stateName, state)
		end
	end

	return PresentationTypes.ActionStates.None, nil, nil
end

local function hasOwnerMoveInput(networkService: any, player: Player): boolean
	if not networkService or typeof(networkService.CurrentInputs) ~= "table" then
		return false
	end

	local moveInput = networkService.CurrentInputs[player]
	return typeof(moveInput) == "Vector3" and moveInput.Magnitude > 0.05
end

local function chooseMovementMode(
	networkService: any,
	player: Player,
	character: Model,
	root: BasePart,
	humanoid: Humanoid?,
	states: {[string]: any}
): string
	if states.WallRunning then
		return PresentationTypes.MovementModes.WallRun
	end
	if states.Dashing then
		return PresentationTypes.MovementModes.Dash
	end
	if states.Sliding then
		return PresentationTypes.MovementModes.Slide
	end
	if states.Crouching then
		return PresentationTypes.MovementModes.Crouch
	end

	local stateType = humanoid and humanoid:GetState() or Enum.HumanoidStateType.Running
	if stateType == Enum.HumanoidStateType.Climbing then
		return PresentationTypes.MovementModes.Climb
	end
	if stateType == Enum.HumanoidStateType.Jumping then
		return PresentationTypes.MovementModes.Jump
	end
	if stateType == Enum.HumanoidStateType.Freefall then
		return PresentationTypes.MovementModes.Fall
	end

	if not hasOwnerMoveInput(networkService, player) then
		return PresentationTypes.MovementModes.Idle
	end

	local horizontalSpeed = Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z).Magnitude
	if states.Sprinting or horizontalSpeed >= 10 then
		return PresentationTypes.MovementModes.Run
	end
	if horizontalSpeed >= 1 then
		return PresentationTypes.MovementModes.Walk
	end

	return PresentationTypes.MovementModes.Idle
end

local function isIntentPlausible(
	networkService: any,
	player: Player,
	intentMode: string,
	observedMode: string,
	root: BasePart,
	humanoid: Humanoid?,
	states: {[string]: any}
): boolean
	if not VALID_MOVEMENT_MODES[intentMode] then
		return false
	end

	if intentMode == observedMode then
		return true
	end

	if intentMode == PresentationTypes.MovementModes.Dash then
		return states.Dashing ~= nil
	end
	if intentMode == PresentationTypes.MovementModes.WallRun then
		return states.WallRunning ~= nil
	end
	if intentMode == PresentationTypes.MovementModes.Slide then
		return states.Sliding ~= nil
	end
	if intentMode == PresentationTypes.MovementModes.Crouch then
		return states.Crouching ~= nil
	end

	local horizontalSpeed = Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z).Magnitude
	if intentMode == PresentationTypes.MovementModes.Run then
		return hasOwnerMoveInput(networkService, player) and (states.Sprinting ~= nil or horizontalSpeed >= 7)
	end
	if intentMode == PresentationTypes.MovementModes.Walk then
		return hasOwnerMoveInput(networkService, player) and horizontalSpeed >= 0.35 and horizontalSpeed < 18
	end
	if intentMode == PresentationTypes.MovementModes.Idle then
		return horizontalSpeed < 2
	end

	local humanoidState = humanoid and humanoid:GetState() or Enum.HumanoidStateType.Running
	if intentMode == PresentationTypes.MovementModes.Jump then
		return humanoidState == Enum.HumanoidStateType.Jumping or root.AssemblyLinearVelocity.Y > 4
	end
	if intentMode == PresentationTypes.MovementModes.Fall then
		return humanoidState == Enum.HumanoidStateType.Freefall or root.AssemblyLinearVelocity.Y < -3
	end
	if intentMode == PresentationTypes.MovementModes.Climb then
		return humanoidState == Enum.HumanoidStateType.Climbing
	end

	return false
end

local function stabilizeAirMode(characterState: CharacterState, movementMode: string, root: BasePart, serverTime: number): string
	local lastMode = characterState.lastMovementMode
	local verticalSpeed = root.AssemblyLinearVelocity.Y

	if lastMode == PresentationTypes.MovementModes.Fall and movementMode == PresentationTypes.MovementModes.Jump then
		return PresentationTypes.MovementModes.Fall
	end

	if lastMode == PresentationTypes.MovementModes.Jump and movementMode == PresentationTypes.MovementModes.Fall then
		local minJumpSeconds = GameConfig.Framework.Network.Server.LocomotionJumpToFallMinSeconds or 0.18
		if serverTime - characterState.locomotionStartedAt < minJumpSeconds or verticalSpeed > 1 then
			return PresentationTypes.MovementModes.Jump
		end
	end

	return movementMode
end

local function getAnimationPriority(value: any): Enum.AnimationPriority?
	if typeof(value) == "EnumItem" then
		return value :: Enum.AnimationPriority
	end

	if typeof(value) == "string" then
		local priorityName = string.match(value, "AnimationPriority%.(%w+)") or value
		local ok, priority = pcall(function()
			return Enum.AnimationPriority[priorityName]
		end)
		if ok then
			return priority
		end
	end

	return nil
end

local function makeActionFields(serverTime: number, actionState: string, actionData: any?, animationData: any?)
	if not animationData then
		return {
			actionState = actionState,
			actionToken = actionData and PresentationTypes.MakeActionToken(actionState, actionData.TrackId, nil) or nil,
			actionAnimationId = nil,
			actionStartedAt = nil,
			actionStartTick = actionData and actionData.StartTick or nil,
			actionSpeed = nil,
			actionLooped = nil,
			actionPriority = nil,
			actionTransitionTime = nil,
			actionTiming = nil,
		}
	end

	local animationId = PresentationTypes.NormalizeAnimationId(animationData.AnimationId)
	local startedAt = tonumber(animationData.StartServerTime) or tonumber(animationData.Time) or serverTime

	return {
		actionState = actionState,
		actionToken = PresentationTypes.MakeActionToken(actionState, animationData.TrackId, animationId),
		actionAnimationId = animationId,
		actionStartedAt = startedAt,
		actionStartTick = actionData and actionData.StartTick or nil,
		actionSpeed = tonumber(animationData.BaseSpeed) or tonumber(animationData.Speed) or 1,
		actionLooped = animationData.Looped == true,
		actionPriority = getAnimationPriority(animationData.Priority),
		actionTransitionTime = tonumber(animationData.TransitionTime) or 0.08,
		actionTiming = animationData.MoveTiming,
	}
end

local function getActionPresentationDuration(animationData: any?, actionFields: any): number
	local speed = math.max(0.001, math.abs(tonumber(actionFields.actionSpeed) or 1))
	if typeof(animationData) == "table" then
		local explicitDuration = tonumber(animationData.PresentationDuration)
			or tonumber(animationData.Duration)
			or tonumber(animationData.EstimatedDuration)
			or tonumber(animationData.ActionDuration)
		if explicitDuration and explicitDuration > 0 then
			return explicitDuration / speed
		end
	end

	return (CONFIG.MinActionPresentationSeconds or 0.75) / speed
end

local function cloneActionFields(actionFields: any): any
	local copy = {}
	for key, value in pairs(actionFields) do
		copy[key] = value
	end
	return copy
end

local function getIntentAnimation(intent: any): (string?, number, boolean, number?)
	if typeof(intent) ~= "table" or typeof(intent.locomotionAnimation) ~= "table" then
		return nil, 1, true, nil
	end

	local animation = intent.locomotionAnimation
	local animationId = PresentationTypes.NormalizeAnimationId(animation.AnimationId)
	local speed = tonumber(animation.BaseSpeed) or tonumber(animation.Speed) or 1
	local looped = animation.Looped ~= false
	local timePosition = tonumber(animation.TimePosition)
	return animationId, speed, looped, timePosition
end

local function isIntentAnimationCompatible(movementMode: string, intent: any): boolean
	if typeof(intent) ~= "table" or typeof(intent.locomotionAnimation) ~= "table" then
		return true
	end

	local animation = intent.locomotionAnimation
	local descriptor = string.lower(
		tostring(animation.Name or "")
			.. " "
			.. tostring(animation.TrackId or "")
			.. " "
			.. tostring(animation.Source or "")
	)

	if string.find(descriptor, "jump", 1, true) then
		return movementMode == PresentationTypes.MovementModes.Jump
	end
	if string.find(descriptor, "fall", 1, true) then
		return movementMode == PresentationTypes.MovementModes.Fall
	end
	if string.find(descriptor, "idle", 1, true) then
		return movementMode == PresentationTypes.MovementModes.Idle
	end
	if string.find(descriptor, "walk", 1, true) then
		return movementMode == PresentationTypes.MovementModes.Walk
	end
	if string.find(descriptor, "run", 1, true) then
		return movementMode == PresentationTypes.MovementModes.Run
	end
	if string.find(descriptor, "climb", 1, true) then
		return movementMode == PresentationTypes.MovementModes.Climb
	end

	return true
end

local function getVisualTransform(root: BasePart, intent: any, serverTime: number): (CFrame, Vector3)
	local rootCFrame = root.CFrame
	local rootVelocity = root.AssemblyLinearVelocity
	if typeof(intent) ~= "table" then
		return rootCFrame, rootVelocity
	end

	local reportedCFrame = intent.cframe
	if typeof(reportedCFrame) ~= "CFrame" then
		return rootCFrame, rootVelocity
	end

	local receivedAt = tonumber(intent.cframeReceivedAt) or 0
	local maxAge = CONFIG.VisualIntentMaxAgeSeconds or 0.45
	if serverTime - receivedAt > maxAge then
		return rootCFrame, rootVelocity
	end

	local maxLead = CONFIG.MaxClientVisualLeadStuds or 24
	if (reportedCFrame.Position - rootCFrame.Position).Magnitude > maxLead then
		return rootCFrame, rootVelocity
	end

	local reportedVelocity = intent.velocity
	if typeof(reportedVelocity) == "Vector3" then
		return reportedCFrame, reportedVelocity
	end

	return reportedCFrame, rootVelocity
end

function PresentationService:_getCharacterState(player: Player): CharacterState
	local state = self._characterStates[player]
	if not state then
		state = {
			lastMovementMode = nil,
			locomotionStartedAt = Workspace:GetServerTimeNow(),
			lastLocomotionToken = nil,
			seq = 0,
			heldActionFields = nil,
			heldActionUntil = nil,
		}
		self._characterStates[player] = state
	end
	return state
end

function PresentationService:BuildSnapshot(player: Player): PresentationTypes.Snapshot?
	local character = player.Character
	if not character or not character.Parent then
		return nil
	end

	local root = getRoot(character)
	if not root then
		return nil
	end

	local humanoid = getHumanoid(character)
	local states = getStateBucket(character)
	local serverTime = Workspace:GetServerTimeNow()
	local characterState = self:_getCharacterState(player)
	local movementMode = chooseMovementMode(self._networkService, player, character, root, humanoid, states)
	local intent = self._networkService
		and self._networkService.PresentationIntent
		and self._networkService.PresentationIntent[player]
	local useIntent = false
	if intent
		and typeof(intent.movementMode) == "string"
		and serverTime - (tonumber(intent.receivedAt) or 0) <= 0.45
		and isIntentPlausible(self._networkService, player, intent.movementMode, movementMode, root, humanoid, states)
	then
		useIntent = true
		movementMode = intent.movementMode
	end
	movementMode = stabilizeAirMode(characterState, movementMode, root, serverTime)

	local intentAnimationId = nil :: string?
	local intentSpeed = 1
	local intentLooped = true
	local intentTimePosition = nil :: number?
	if useIntent then
		intentAnimationId, intentSpeed, intentLooped, intentTimePosition = getIntentAnimation(intent)
	end
	if useIntent and (
		(typeof(intent.movementMode) == "string" and intent.movementMode ~= movementMode)
		or not isIntentAnimationCompatible(movementMode, intent)
	) then
		intentAnimationId = nil
		intentSpeed = 1
		intentLooped = movementMode ~= PresentationTypes.MovementModes.Jump
		intentTimePosition = nil
	end
	local visualCFrame, visualVelocity = getVisualTransform(root, intent, serverTime)
	local locomotionAnimationId = intentAnimationId or AnimationSetHelper:Resolve(character, movementMode)
	local locomotionToken = PresentationTypes.MakeLocomotionToken(movementMode, locomotionAnimationId)

	if characterState.lastLocomotionToken ~= locomotionToken then
		characterState.lastLocomotionToken = locomotionToken
		characterState.lastMovementMode = movementMode
		if intentTimePosition and intentSpeed ~= 0 then
			characterState.locomotionStartedAt = serverTime - (intentTimePosition / math.abs(intentSpeed))
		else
			characterState.locomotionStartedAt = serverTime
		end
	end

	local actionState, actionData, animationData = chooseAction(states)
	if typeof(actionData) == "table" and actionData.UnequipToken ~= nil then
		actionState = "Unequip"
	end
	local actionFields = makeActionFields(serverTime, actionState, actionData, animationData)
	if actionFields.actionAnimationId and actionFields.actionToken then
		local isLoopedAction = actionFields.actionLooped == true
		if not isLoopedAction then
			local duration = getActionPresentationDuration(animationData, actionFields)
			local previousToken = characterState.heldActionFields and characterState.heldActionFields.actionToken
			characterState.heldActionFields = cloneActionFields(actionFields)
			if previousToken == actionFields.actionToken then
				characterState.heldActionUntil = math.max(
					characterState.heldActionUntil or 0,
					(actionFields.actionStartedAt or serverTime) + duration
				)
			else
				characterState.heldActionUntil = (actionFields.actionStartedAt or serverTime) + duration
			end
		else
			characterState.heldActionFields = nil
			characterState.heldActionUntil = nil
		end
	elseif actionFields.actionState == PresentationTypes.ActionStates.None
		and characterState.heldActionFields
		and serverTime <= (characterState.heldActionUntil or 0)
	then
		actionFields = characterState.heldActionFields
	elseif serverTime > (characterState.heldActionUntil or 0) then
		characterState.heldActionFields = nil
		characterState.heldActionUntil = nil
	end

	characterState.seq += 1

	return {
		schemaVersion = PresentationTypes.SchemaVersion,
		seq = characterState.seq,
		ownerUserId = tostring(player.UserId),
		serverTime = serverTime,
		rootCFrame = visualCFrame,
		rootVelocity = visualVelocity,
		facingYaw = PresentationTypes.GetFacingYaw(visualCFrame),
		movementMode = movementMode,
		locomotionAnimationId = locomotionAnimationId,
		locomotionToken = locomotionToken,
		locomotionStartedAt = characterState.locomotionStartedAt,
		locomotionSpeed = intentSpeed or 1,
		locomotionLooped = intentLooped,
		locomotionPriority = Enum.AnimationPriority.Movement,
		actionState = actionFields.actionState,
		actionToken = actionFields.actionToken,
		actionAnimationId = actionFields.actionAnimationId,
		actionStartedAt = actionFields.actionStartedAt,
		actionStartTick = actionFields.actionStartTick,
		actionSpeed = actionFields.actionSpeed,
		actionLooped = actionFields.actionLooped,
		actionPriority = actionFields.actionPriority,
		actionTransitionTime = actionFields.actionTransitionTime,
		actionTiming = actionFields.actionTiming,
	}
end

function PresentationService:PublishPlayer(player: Player)
	if not self._remote then
		return
	end

	local snapshot = self:BuildSnapshot(player)
	if not snapshot then
		return
	end

	for _, target in ipairs(Players:GetPlayers()) do
		if target ~= player then
			self._remote:FireClient(target, snapshot)
		end
	end
end

function PresentationService:Start()
	if not CONFIG.Enabled then
		return
	end

	local accumulator = 0
	local lastTime = os.clock()
	RunService.Heartbeat:Connect(function()
		local now = os.clock()
		local dt = now - lastTime
		lastTime = now

		accumulator += dt
		if accumulator < CONFIG.SnapshotRate then
			return
		end
		accumulator %= CONFIG.SnapshotRate

		for _, player in ipairs(Players:GetPlayers()) do
			self:PublishPlayer(player)
		end
	end)
end

function PresentationService:Init(networkService: any?)
	if self._initialized then
		return
	end
	self._initialized = true
	self._networkService = networkService
	self._remote = RemoteRegistry:GetUnreliableEvent(CONFIG.RemoteName)

	Players.PlayerRemoving:Connect(function(player)
		self._characterStates[player] = nil
	end)

	self:Start()
end

return PresentationService
