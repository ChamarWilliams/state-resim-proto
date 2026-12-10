local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")
local HttpService = game:GetService("HttpService")

local remotes = require(ServerScriptService.Server.services.NetworkService.network.remotes)
local SpeedService = require(ReplicatedStorage.Shared.speed.speed)
local DataService = require(ServerScriptService.Server.services.data.data)
local WeaponInfo = require(ReplicatedStorage.Shared.metaData.data.weapons)
local NetConfig = require(ReplicatedStorage.Shared.combat.CombatNetConfig)
local NetEnums = require(ReplicatedStorage.Shared.NetEnums)
local StateReplication = require(ServerScriptService.Server.services.StateReplication.StateReplication)
local AnimationSetHelper = require(ServerScriptService.Server.services.animation.AnimationSetHelper)
local PresentationService = require(ServerScriptService.Server.services.presentation.PresentationService)
local SnapshotHistory = require(ServerScriptService.Server.services.NetworkService.SnapshotHistory)
local RagdollUtil = require(ReplicatedStorage.Shared.combat.Ragdoll)
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

local StateManager

local ServerNetworkService = {}
local NETWORK_CONFIG = GameConfig.Framework.Network
local SERVER_NETWORK_CONFIG = NETWORK_CONFIG.Server

ServerNetworkService.TICK_RATE = NETWORK_CONFIG.TickRate
ServerNetworkService.TICK_DT = 1 / NETWORK_CONFIG.TickRate
ServerNetworkService.CurrentTick = 0
ServerNetworkService.MAX_DEBT = SERVER_NETWORK_CONFIG.MaxDebtSeconds
ServerNetworkService.MAX_JUMP_HEIGHT = SERVER_NETWORK_CONFIG.MaxJumpHeight
ServerNetworkService.DebugVisuals = NETWORK_CONFIG.Debug.ServerVisuals
ServerNetworkService.DebugStatesOnActions = NETWORK_CONFIG.Debug.ServerStateActions
ServerNetworkService.DebugStatesOnRollback = NETWORK_CONFIG.Debug.ServerRollbackStates
ServerNetworkService.DebugRollbackAnimations = NETWORK_CONFIG.Debug.ServerRollbackAnimations
ServerNetworkService.VOIDY = Workspace.FallenPartsDestroyHeight + 400
ServerNetworkService.UNIFIED_STATE_RETENTION_TICKS = SERVER_NETWORK_CONFIG.UnifiedStateRetentionTicks
ServerNetworkService.ROLLBACK_FRAME_STRIDE = SERVER_NETWORK_CONFIG.RollbackFrameStride
ServerNetworkService.PLAUSIBILITY_INTERVAL = SERVER_NETWORK_CONFIG.PlausibilityInterval
ServerNetworkService.PlausibilityIntervalTicks = math.max(1, math.ceil(SERVER_NETWORK_CONFIG.PlausibilityInterval * NETWORK_CONFIG.TickRate))
ServerNetworkService.POSITION_DESYNC_THRESHOLD = SERVER_NETWORK_CONFIG.PositionDesyncThreshold
ServerNetworkService.POSITION_DESYNC_SNAP_DELAY = SERVER_NETWORK_CONFIG.PositionDesyncSnapDelay
ServerNetworkService.HARD_DESYNC_DISTANCE = SERVER_NETWORK_CONFIG.HardDesyncDistance
ServerNetworkService.POSITION_LEEWAY = SERVER_NETWORK_CONFIG.PositionLeeway

ServerNetworkService.CLIENT_REPORT_DESYNC_THRESHOLD = SERVER_NETWORK_CONFIG.ClientReportDesyncThreshold
ServerNetworkService.CLIENT_REPORT_SNAP_DELAY = SERVER_NETWORK_CONFIG.ClientReportSnapDelay
ServerNetworkService.CLIENT_REPORT_HARD_DESYNC = SERVER_NETWORK_CONFIG.ClientReportHardDesync
ServerNetworkService.CLIENT_REPORT_STALE_AFTER = SERVER_NETWORK_CONFIG.ClientReportStaleAfter

ServerNetworkService.RTT_SWING_GRACE_THRESHOLD = SERVER_NETWORK_CONFIG.RttSwingGraceThreshold
ServerNetworkService.RTT_SWING_MAX_GRACE = SERVER_NETWORK_CONFIG.RttSwingMaxGrace
ServerNetworkService.RTT_SWING_MULT = SERVER_NETWORK_CONFIG.RttSwingMultiplier
ServerNetworkService.BASE_CORRECTION_COOLDOWN = SERVER_NETWORK_CONFIG.BaseCorrectionCooldown

ServerNetworkService.CLIMB_EXIT_GRACE = SERVER_NETWORK_CONFIG.ClimbExitGraceSeconds
ServerNetworkService.CLIMB_REPORT_STALE_AFTER = SERVER_NETWORK_CONFIG.ClimbReportStaleAfter

ServerNetworkService.MovementStartGrace = SERVER_NETWORK_CONFIG.MovementStartGraceSeconds
ServerNetworkService.IDLE_RESET_TIME = SERVER_NETWORK_CONFIG.IdleResetSeconds

ServerNetworkService.SpawnValidationGrace = SERVER_NETWORK_CONFIG.SpawnValidationGraceSeconds

ServerNetworkService.LocomotionValidator = nil
ServerNetworkService.LocomotionUpdateRate = SERVER_NETWORK_CONFIG.LocomotionUpdateRate
ServerNetworkService.LocomotionSpeedEpsilon = SERVER_NETWORK_CONFIG.LocomotionSpeedEpsilon
ServerNetworkService.LocomotionSpeedChangeMinInterval = SERVER_NETWORK_CONFIG.LocomotionSpeedChangeMinInterval
ServerNetworkService.LocomotionStartBackdateSeconds = SERVER_NETWORK_CONFIG.LocomotionStartBackdateSeconds
ServerNetworkService.LocomotionClimbGraceTime = SERVER_NETWORK_CONFIG.LocomotionClimbGraceSeconds
ServerNetworkService.LocomotionJumpToFallMinTime = SERVER_NETWORK_CONFIG.LocomotionJumpToFallMinSeconds

ServerNetworkService.StateBuffers = {}
ServerNetworkService.UnifiedStates = {}
ServerNetworkService.DistanceDebt = {}
ServerNetworkService.LastInputSeq = {}
ServerNetworkService.LastRTT = {}
ServerNetworkService.RawRTT = {}
ServerNetworkService.RTTJitter = {}
ServerNetworkService.RTTGraceUntil = {}
ServerNetworkService.MovementOverrides = {}
ServerNetworkService.MovementExceptions = {}
ServerNetworkService.CurrentInputs = {}
ServerNetworkService.PresentationIntent = {}
ServerNetworkService.ClientOffsets = {}
ServerNetworkService.PlayersReady = {}
ServerNetworkService.ValidationReady = {}
ServerNetworkService.ValidationGraceUntil = {}
ServerNetworkService.PersistentActions = {} :: {[string]: {[string]: any}}
ServerNetworkService.PendingUnifiedActions = {} :: {[number]: {any}}
ServerNetworkService.PendingUnifiedAnimations = {} :: {[number]: {any}}
ServerNetworkService.UnifiedActionIndex = {} :: {[string]: any}
ServerNetworkService.NextUnifiedActionId = 0
ServerNetworkService.StateRestoreHandlers = {}
ServerNetworkService.CharacterRevision = {} :: {[Player]: number}
ServerNetworkService.LastProcessedRevision = {} :: {[Player]: number}

ServerNetworkService.LastPlausibilityTick = {} :: {[Player]: number}
ServerNetworkService.LastApprovedTick = {} :: {[Player]: number}
ServerNetworkService.LastApprovedCFrame = {} :: {[Player]: CFrame}
ServerNetworkService.DesyncBeganAtTick = {} :: {[Player]: number?}
ServerNetworkService.LastCorrectionSentAt = {} :: {[Player]: number}

ServerNetworkService.LastClientReportedCFrame = {} :: {[Player]: CFrame}
ServerNetworkService.LastClientReportTick = {} :: {[Player]: number}
ServerNetworkService.ClientReportDesyncBeganAtTick = {} :: {[Player]: number?}

ServerNetworkService.ClimbGraceUntil = {} :: {[Player]: number}
ServerNetworkService.MovementStartGraceUntil = {} :: {[Player]: number}
ServerNetworkService.LastMovingAt = {} :: {[Player]: number}
ServerNetworkService.WasMovingLastTick = {} :: {[Player]: boolean}
ServerNetworkService.LastOverrideName = {} :: {[Player]: string?}

ServerNetworkService.LocomotionState = {} :: {
	[Player]: {
		lastLocomotionState: string,
		lastUpdate: number,
		lastSentSpeed: number,
		lastSnapshot: any?,
		climbGraceUntil: number,
		jumpGraceUntil: number,
		wasGrounded: boolean,
		currentAnimationId: string?,
		currentAnimationSet: string,
		stateStartServerTime: number,
	}
}

ServerNetworkService.AnimationSetDebounce = {} :: {[Player]: number}
ServerNetworkService.AnimationSetCooldown = SERVER_NETWORK_CONFIG.AnimationSetCooldownSeconds

ServerNetworkService.CombatConfig = {
	Mode = NetConfig.Mode,
	MaxRewindSeconds = NetConfig.MaxRewind,
	AttackerFavorSeconds = NetConfig.AttackerFavor,
	DefenderFavorSeconds = NetConfig.DefenderFavor,
	DefenderPresentationDelaySeconds = NetConfig.DefenderPresentationDelay,
	MaxDefenderCompensationSeconds = NetConfig.MaxDefenderCompensation,
	DefenderInputSettleStartRTT = NetConfig.DefenderInputSettleStartRTT,
	DefenderInputSettleScale = NetConfig.DefenderInputSettleScale,
	DefenderInputSettleMaxSeconds = NetConfig.DefenderInputSettleMax,
	DefenderInputSettleCurve = NetConfig.DefenderInputSettleCurve,
	DefenderParryShiftCurve = NetConfig.DefenderParryShiftCurve,
	ParryWindowSeconds = GameConfig.Combat.Defense.ParryWindowSeconds,
	PerfectParryWindowSeconds = GameConfig.Combat.Defense.PerfectParryWindowSeconds,
	ParryBaseGraceTicks = GameConfig.Combat.Defense.ParryBaseGraceTicks,
	ParryLatencyGraceStartRTT = GameConfig.Combat.Defense.ParryLatencyGraceStartRTT,
	ParryMaxLatencyGraceSeconds = GameConfig.Combat.Defense.ParryMaxLatencyGraceSeconds,
	ParryPreGraceMaxTicks = GameConfig.Combat.Defense.ParryPreGraceMaxTicks,
	DebugRTTOverrideMs = if RunService:IsStudio() then NetConfig.StudioRTTOverrideMs else nil,
	MaxRewindTicks = math.ceil(NetConfig.MaxRewind * ServerNetworkService.TICK_RATE),
	AttackerFavorTicks = math.ceil(NetConfig.AttackerFavor * ServerNetworkService.TICK_RATE),
	DefenderFavorTicks = math.ceil(NetConfig.DefenderFavor * ServerNetworkService.TICK_RATE),
}

ServerNetworkService._initialized = false
ServerNetworkService._starting = false
ServerNetworkService._isRewinding = false
ServerNetworkService._processors = nil

type ValidatorFunc = (number, {Position: Vector3, Velocity: Vector3}) -> (boolean, CFrame?)

type MovementOverrideConfig = {
	Fn: ValidatorFunc,
	Name: string,
	SuppressCorrection: boolean?,
	RefreshApprovedPosition: boolean?,
}

type PlayerUnifiedStateRecord = {[string]: any}

type UnifiedActionRecord = {
	id: string,
	playerUserId: string,
	playerName: string,
	category: string,
	action: string,
	data: any?,
	clientTick: number?,
	receivedAtTick: number,
	committedAtTick: number,
	receivedAtTime: number,
	revision: number,
	accepted: boolean?,
	result: any?,
	error: string?,
}

type UnifiedAnimationRecord = {
	playerUserId: string,
	playerName: string,
	sourceActionId: string?,
	tick: number,
	serverTime: number,
	action: any?,
	trackId: any?,
	animationId: any?,
	startServerTime: number?,
	speed: number,
	baseSpeed: number?,
	animTime: number,
	looped: boolean?,
	priority: any?,
	transitionTime: number?,
	payload: any,
}

type PlayerUnifiedSnapshot = {
	tick: number,
	serverTime: number,
	physics: {
		cframe: CFrame,
		velocity: Vector3,
		angularVelocity: Vector3,
	},
	humanoid: {
		state: Enum.HumanoidStateType,
		walkSpeed: number,
		actualWalkSpeed: number,
		health: number,
		maxHealth: number,
		floorMaterial: Enum.Material?,
		autoRotate: boolean,
		platformStand: boolean,
		sit: boolean,
		jumpPower: number,
		jumpHeight: number,
		useJumpPower: boolean,
	},
	gameplay: {
		customStates: {[string]: boolean},
		states: {[string]: PlayerUnifiedStateRecord},
		revision: number,
		inAir: boolean,
	},
	input: {
		moveDir: Vector3,
		lastSeq: number,
	},
	animation: {
		locomotionState: string,
		animationId: string?,
		animationSet: string?,
		playbackSpeed: number,
		animTime: number,
	},
	equipment: {
		activeActions: {[string]: any},
	},
}

type UnifiedState = {
	tick: number,
	serverTime: number,
	players: {[string]: PlayerUnifiedSnapshot},
	actions: {UnifiedActionRecord},
	animations: {UnifiedAnimationRecord},
	world: {
		persistentActions: {[string]: {[string]: any}},
	},
}

ServerNetworkService.MovementOverrides = {} :: {[Player]: MovementOverrideConfig}

local MOVEMENT_STATES = {
	["Dashing"] = true,
	["Sliding"] = true,
	["Vaulting"] = true,
	["WallRunning"] = true,
	["Climbing"] = true,
}

local SERVER_OWNED_LOCOMOTION_TRACK_PREFIXES = {
	ServerIdle_ = true,
	ServerWalk_ = true,
	ServerRun_ = true,
	ServerJump_ = true,
	ServerFall_ = true,
	ServerClimb_ = true,
}

local playerJumpData = {} :: {
	[Player]: {
		lastGroundTime: number,
		lastGroundY: number,
		InAir: boolean,
	}
}

local function cloneShallow<T>(source: {[any]: T}?): {[any]: T}
	local copy = {}
	if not source then return copy end
	for k, v in pairs(source) do
		copy[k] = v
	end
	return copy
end

local function cloneSnapshotValue(value: any, seen: {[any]: any}?, depth: number?): any
	if typeof(value) ~= "table" then
		return value
	end

	depth = depth or 0
	if depth >= 4 then
		return nil
	end

	seen = seen or {}
	if seen[value] then
		return seen[value]
	end

	local copy = {}
	seen[value] = copy
	for key, nestedValue in pairs(value) do
		copy[cloneSnapshotValue(key, seen, depth + 1)] = cloneSnapshotValue(nestedValue, seen, depth + 1)
	end
	return copy
end

local function cloneStateRecord(stateObj: any): PlayerUnifiedStateRecord
	if typeof(stateObj) ~= "table" then
		return {
			Value = stateObj,
		}
	end

	local record = {}
	for key, value in pairs(stateObj) do
		local valueType = typeof(value)
		if valueType == "table" then
			record[key] = cloneSnapshotValue(value)
		elseif valueType ~= "function" and valueType ~= "thread" then
			record[key] = value
		end
	end
	return record
end

local function rebaseTimedSnapshotValue(value: any, tickDelta: number, seen: {[any]: any}?): any
	if typeof(value) ~= "table" then
		return value
	end

	seen = seen or {}
	if seen[value] then
		return seen[value]
	end

	local rebased = {}
	seen[value] = rebased

	for key, nestedValue in pairs(value) do
		if (key == "StartTick" or key == "EndTick") and typeof(nestedValue) == "number" then
			rebased[key] = nestedValue + tickDelta
		else
			rebased[key] = rebaseTimedSnapshotValue(nestedValue, tickDelta, seen)
		end
	end

	return rebased
end

local function rebaseTimedStateRecord(stateRecord: PlayerUnifiedStateRecord, sourceTick: number, targetTick: number): PlayerUnifiedStateRecord
	return rebaseTimedSnapshotValue(stateRecord, targetTick - sourceTick)
end

local function shouldReplicateStateToClient(stateRecord: any): boolean
	if typeof(stateRecord) ~= "table" then
		return false
	end

	return stateRecord.Public == true
		or stateRecord.ReplicateToClient == true
		or stateRecord.RollbackClient == true
end

local function addRestoreHandlerName(out: {[string]: boolean}, name: any)
	if typeof(name) == "string" and name ~= "" then
		out[name] = true
	end
end

local function collectRestoreHandlerNames(stateRecord: any, out: {[string]: boolean})
	if typeof(stateRecord) ~= "table" then
		return
	end

	addRestoreHandlerName(out, stateRecord.RestoreHandler)
	addRestoreHandlerName(out, stateRecord.Restore)

	if typeof(stateRecord.RestoreHandlers) == "table" then
		for _, handlerName in pairs(stateRecord.RestoreHandlers) do
			addRestoreHandlerName(out, handlerName)
		end
	end

	if typeof(stateRecord.Equipment) == "table" then
		out.Equipment = true
	end
end

local encodeSnapshotValue

function ServerNetworkService:assertInitialized()
	assert(self._initialized, "ServerNetworkService must be initialized with Init before use")
end

function ServerNetworkService:_loadProcessors()
	if self._processors then return end
	self._processors = {
		Movement = require(script.Parent.Parent.Parent.processors.movement),
		Combat = require(script.Parent.Parent.Parent.processors.combat),
	}
end

function ServerNetworkService:SetDebugVisuals(enabled: boolean)
	self.DebugVisuals = enabled
end

function ServerNetworkService:SetValidationReady(player: Player, isReady: boolean)
	self:assertInitialized()

	if self.CurrentInputs[player] == nil
		or self.CharacterRevision[player] == nil
		or self.LastApprovedTick[player] == nil
		or self.LastApprovedCFrame[player] == nil
	then
		self:OnPlayerAdded(player)
	end

	local spawnGrace = self.SpawnValidationGrace or ServerNetworkService.SpawnValidationGrace or 1.0

	self.ValidationReady[player] = isReady
	if isReady then
		self.ValidationGraceUntil[player] = os.clock() + spawnGrace
	else
		self.ValidationGraceUntil[player] = 0
	end
end

function ServerNetworkService:IsValidationSuppressed(player: Player): boolean
	self:assertInitialized()

	if self.ValidationReady[player] ~= true then
		return true
	end

	return os.clock() < (self.ValidationGraceUntil[player] or 0)
end

function ServerNetworkService:SendCombatConfig(player: Player?)
	self:assertInitialized()
	local payload = {
		Mode = self.CombatConfig.Mode,
		MaxRewindSeconds = self.CombatConfig.MaxRewindSeconds,
		AttackerFavorSeconds = self.CombatConfig.AttackerFavorSeconds,
		DefenderFavorSeconds = self.CombatConfig.DefenderFavorSeconds,
		DefenderPresentationDelaySeconds = self.CombatConfig.DefenderPresentationDelaySeconds,
		MaxDefenderCompensationSeconds = self.CombatConfig.MaxDefenderCompensationSeconds,
		DefenderInputSettleStartRTT = self.CombatConfig.DefenderInputSettleStartRTT,
		DefenderInputSettleScale = self.CombatConfig.DefenderInputSettleScale,
		DefenderInputSettleMaxSeconds = self.CombatConfig.DefenderInputSettleMaxSeconds,
		DefenderInputSettleCurve = self.CombatConfig.DefenderInputSettleCurve,
		DefenderParryShiftCurve = self.CombatConfig.DefenderParryShiftCurve,
		ParryWindowSeconds = self.CombatConfig.ParryWindowSeconds,
		PerfectParryWindowSeconds = self.CombatConfig.PerfectParryWindowSeconds,
		ParryBaseGraceTicks = self.CombatConfig.ParryBaseGraceTicks,
		ParryLatencyGraceStartRTT = self.CombatConfig.ParryLatencyGraceStartRTT,
		ParryMaxLatencyGraceSeconds = self.CombatConfig.ParryMaxLatencyGraceSeconds,
		ParryPreGraceMaxTicks = self.CombatConfig.ParryPreGraceMaxTicks,
		DebugRTTOverrideMs = self.CombatConfig.DebugRTTOverrideMs,
		ServerTick = self.CurrentTick,
	}
	if player then
		self.remotes.ServerToClients:FireClient(player, "CombatConfig", payload)
	else
		self.remotes.ServerToClients:FireAllClients("CombatConfig", payload)
	end
end

function ServerNetworkService:SetCombatMode(mode: "Defender" | "Attacker")
	self:assertInitialized()
	if mode ~= "Defender" and mode ~= "Attacker" then return end
	if self.CombatConfig.Mode == mode then return end
	self.CombatConfig.Mode = mode
	self:SendCombatConfig(nil)
end

function ServerNetworkService:AddPersistentAction(player: Player, actionType: string, fxData: any?, animData: any?, duration: number?, excludePlayer: Player?)
	self:assertInitialized()
	local userId = tostring(player.UserId)
	self.PersistentActions[userId] = self.PersistentActions[userId] or {}
	local entry = {
		FX = fxData,
		Animation = animData,
		OwnerId = userId,
		StartTick = self.CurrentTick,
		StartTime = Workspace:GetServerTimeNow(),
		Duration = duration or -1,
	}
	self.PersistentActions[userId][actionType] = entry
	for _, p in ipairs(Players:GetPlayers()) do
		if p == player or (excludePlayer and p == excludePlayer) then continue end
		self.remotes.ServerToClients:FireClient(p, "UpdateVisualState", {
			UserId = userId,
			ActionType = actionType,
			Entry = entry,
		})
	end
end

function ServerNetworkService:FireVisualStateToObservers(owner: Player, actionType: string, entry: any, extra: {[string]: any}?)
	self:assertInitialized()
	local userId = tostring(owner.UserId)

	for _, target in ipairs(Players:GetPlayers()) do
		if target ~= owner then
			local payload = {
				UserId = userId,
				ActionType = actionType,
				Entry = entry,
			}
			if extra then
				for key, value in pairs(extra) do
					payload[key] = value
				end
			end
			self.remotes.ServerToClients:FireClient(target, "UpdateVisualState", payload)
		end
	end
end

function ServerNetworkService:RemovePersistentAction(player: Player, actionType: string, options: {[string]: any}?)
	self:assertInitialized()
	local userId = tostring(player.UserId)
	if self.PersistentActions[userId] and self.PersistentActions[userId][actionType] then
		local previousEntry = self.PersistentActions[userId][actionType]
		self.PersistentActions[userId][actionType] = nil
		if next(self.PersistentActions[userId]) == nil then
			self.PersistentActions[userId] = nil
		end

		if not (options and options.SkipClientEvent == true) then
			self.remotes.ServerToClients:FireAllClients("ClearVisualState", {
				UserId = userId,
				ActionType = actionType,
				PreviousEntry = previousEntry,
				RollbackRestore = options and options.RollbackRestore == true,
				SuppressTransitionFX = options and options.SuppressTransitionFX == true,
			})
		end
		return true
	end

	return false
end

function ServerNetworkService:GetTick(): number
	return self.CurrentTick
end

function ServerNetworkService:GetStateAtTick(player: Player, targetTick: number)
	self:assertInitialized()
	local buffer = self.StateBuffers[player]
	if not buffer then return nil end
	return buffer[targetTick]
end

function ServerNetworkService:GetClientTickOffset(player: Player): number
	self:assertInitialized()
	return self.ClientOffsets[player] or 0
end

function ServerNetworkService:GetCharacterRevision(player: Player): number
	self:assertInitialized()
	return self.CharacterRevision[player] or 0
end

function ServerNetworkService:RegisterMovementOverride(player: Player, config: MovementOverrideConfig)
	self:assertInitialized()
	self.MovementOverrides[player] = {
		Fn = config.Fn,
		Name = config.Name or "Unknown",
		SuppressCorrection = config.SuppressCorrection or false,
		RefreshApprovedPosition = config.RefreshApprovedPosition ~= false,
	}
	self.DistanceDebt[player] = 0
	self.MovementStartGraceUntil[player] = math.max(
		self.MovementStartGraceUntil[player] or 0,
		os.clock() + self.MovementStartGrace
	)
end

function ServerNetworkService:RemoveMovementOverride(player: Player, name: string)
	self:assertInitialized()
	local current = self.MovementOverrides[player]
	if current and current.Name == name then
		self.MovementOverrides[player] = nil
	end
end

function ServerNetworkService:GetOverrideFlags(player: Player): MovementOverrideConfig?
	self:assertInitialized()
	local current = self.MovementOverrides[player]
	if not current then return nil end
	return current
end

function ServerNetworkService:GetSnapshotAtTick(player: Player, tick: number)
	self:assertInitialized()
	return SnapshotHistory.GetAtTick(player, tick)
end

function ServerNetworkService:GetSnapshot(player: Player, serverTime: number)
	self:assertInitialized()
	return SnapshotHistory.GetAt(player, serverTime)
end

function ServerNetworkService:GetLatestSnapshot(player: Player)
	self:assertInitialized()
	return SnapshotHistory.GetLatest(player)
end

function ServerNetworkService:GetSnapshotRange(player: Player, tStart: number, tEnd: number): { any }
	self:assertInitialized()
	return SnapshotHistory.GetRange(player, tStart, tEnd)
end

function ServerNetworkService:GetUnifiedStateAtTick(tick: number): UnifiedState?
	self:assertInitialized()
	return self.UnifiedStates[tick]
end

function ServerNetworkService:GetLatestUnifiedState(): UnifiedState?
	self:assertInitialized()
	return self.UnifiedStates[self.CurrentTick]
end

function ServerNetworkService:GetOldestUnifiedTick(): number
	self:assertInitialized()
	return math.max(0, self.CurrentTick - self.UNIFIED_STATE_RETENTION_TICKS + 1)
end

function ServerNetworkService:IsTickInUnifiedBuffer(tick: number): boolean
	self:assertInitialized()
	return tick >= self:GetOldestUnifiedTick() and tick <= self.CurrentTick
end

function ServerNetworkService:GetClosestUnifiedState(tick: number): UnifiedState?
	self:assertInitialized()

	if self:IsTickInUnifiedBuffer(tick) then
		return self.UnifiedStates[tick]
	end

	return nil
end

function ServerNetworkService:GetUnifiedStateTicksAgo(ticksAgo: number): UnifiedState?
	self:assertInitialized()
	local targetTick = math.floor(self.CurrentTick - math.max(0, ticksAgo))
	return self:GetClosestUnifiedState(targetTick)
end

function ServerNetworkService:GetUnifiedStateSecondsAgo(secondsAgo: number): UnifiedState?
	self:assertInitialized()
	local ticksAgo = math.floor(math.max(0, secondsAgo) * self.TICK_RATE)
	return self:GetUnifiedStateTicksAgo(ticksAgo)
end

function ServerNetworkService:GetUnifiedStateAtTime(serverTime: number): UnifiedState?
	self:assertInitialized()

	local closestState = nil
	local closestDelta = math.huge
	for tick = self:GetOldestUnifiedTick(), self.CurrentTick do
		local state = self.UnifiedStates[tick]
		if state then
			local delta = math.abs(state.serverTime - serverTime)
			if delta < closestDelta then
				closestState = state
				closestDelta = delta
			end
		end
	end

	return closestState
end

function ServerNetworkService:GetPlayerUnifiedSnapshotAtTick(player: Player, tick: number): PlayerUnifiedSnapshot?
	self:assertInitialized()
	local state = self:GetClosestUnifiedState(tick)
	if not state then return nil end
	return state.players[tostring(player.UserId)]
end

function ServerNetworkService:GetPlayerUnifiedSnapshotTicksAgo(player: Player, ticksAgo: number): PlayerUnifiedSnapshot?
	self:assertInitialized()
	local state = self:GetUnifiedStateTicksAgo(ticksAgo)
	if not state then return nil end
	return state.players[tostring(player.UserId)]
end

function ServerNetworkService:GetPlayerUnifiedSnapshotSecondsAgo(player: Player, secondsAgo: number): PlayerUnifiedSnapshot?
	self:assertInitialized()
	local state = self:GetUnifiedStateSecondsAgo(secondsAgo)
	if not state then return nil end
	return state.players[tostring(player.UserId)]
end

function ServerNetworkService:GetUnifiedActionsAtTick(tick: number): {UnifiedActionRecord}
	self:assertInitialized()
	local state = self:GetClosestUnifiedState(tick)
	if state then
		return state.actions or {}
	end
	return self.PendingUnifiedActions[tick] or {}
end

function ServerNetworkService:GetUnifiedActionsTicksAgo(ticksAgo: number): {UnifiedActionRecord}
	self:assertInitialized()
	local targetTick = math.floor(self.CurrentTick - math.max(0, ticksAgo))
	return self:GetUnifiedActionsAtTick(targetTick)
end

function ServerNetworkService:GetUnifiedAnimationsAtTick(tick: number): {UnifiedAnimationRecord}
	self:assertInitialized()
	local state = self:GetClosestUnifiedState(tick)
	if state then
		return state.animations or {}
	end
	return self.PendingUnifiedAnimations[tick] or {}
end

function ServerNetworkService:GetPlayerStateDebugPayload(player: Player, snapshot: PlayerUnifiedSnapshot?): {[string]: any}
	self:assertInitialized()

	if snapshot then
		return {
			tick = snapshot.tick,
			revision = snapshot.gameplay.revision,
			inAir = snapshot.gameplay.inAir,
			states = encodeSnapshotValue(snapshot.gameplay.states or {}),
		}
	end

	local character = player.Character
	if not character or not StateManager then
		return {
			tick = self.CurrentTick,
			states = {},
		}
	end

	local guid = character:GetAttribute("NPC_GUID") or character.Name
	local liveStates = StateManager.GetAllStates()[guid] or {}
	local remainingTicks = {}
	for stateName, stateRecord in pairs(liveStates) do
		if typeof(stateRecord) == "table" and typeof(stateRecord.EndTick) == "number" then
			remainingTicks[stateName] = stateRecord.EndTick - self.CurrentTick
		end
	end

	return {
		tick = self.CurrentTick,
		guid = guid,
		revision = self.CharacterRevision[player] or 0,
		remainingTicks = remainingTicks,
		states = encodeSnapshotValue(liveStates),
	}
end

function ServerNetworkService:PrintPlayerStateDebug(player: Player, source: string, actionLabel: string?, snapshot: PlayerUnifiedSnapshot?)
	self:assertInitialized()

	if source == "Rollback" then
		if not self.DebugStatesOnRollback then return end
	elseif not self.DebugStatesOnActions then
		return
	end

	print("[UnifiedStates] " .. HttpService:JSONEncode({
		source = source,
		action = actionLabel,
		player = player.Name,
		userId = tostring(player.UserId),
		serverTick = self.CurrentTick,
		state = self:GetPlayerStateDebugPayload(player, snapshot),
	}))
end

function ServerNetworkService:PrintRollbackAnimationDebug(
	player: Player,
	sourceTick: number,
	animations: {any},
	label: string
)
	self:assertInitialized()
	if not self.DebugRollbackAnimations then return end

	print("[UnifiedAnimations] " .. HttpService:JSONEncode({
		source = "Rollback",
		action = label,
		player = player.Name,
		userId = tostring(player.UserId),
		serverTick = self.CurrentTick,
		sourceTick = sourceTick,
		animations = encodeSnapshotValue(animations),
	}))
end

function ServerNetworkService:BuildRollbackClientStates(player: Player): {[string]: any}
	self:assertInitialized()
	if not StateManager then return {} end

	local character = player.Character
	if not character then return {} end

	local guid = character:GetAttribute("NPC_GUID") or character.Name
	local liveStates = StateManager.GetAllStates()[guid] or {}
	local clientStates = {}

	for stateName, stateRecord in pairs(liveStates) do
		if typeof(stateRecord) == "table" then
			if shouldReplicateStateToClient(stateRecord) then
				clientStates[stateName] = cloneSnapshotValue(stateRecord)
			end
		end
	end

	return clientStates
end

function ServerNetworkService:BuildRollbackClientStatesFromSnapshot(
	snapshot: PlayerUnifiedSnapshot,
	player: Player?,
	previousStates: {[string]: any}?
): {[string]: any}
	local clientStates = {}
	local snapshotStates = snapshot.gameplay and snapshot.gameplay.states or {}

	for stateName, stateRecord in pairs(snapshotStates) do
		if typeof(stateRecord) == "table" then
			if shouldReplicateStateToClient(stateRecord) then
				clientStates[stateName] = cloneSnapshotValue(stateRecord)
			end
		end
	end

	if player and StateManager then
		local character = player.Character
		local guid = character and (character:GetAttribute("NPC_GUID") or character.Name)
		local liveStates = previousStates or (guid and StateManager.GetAllStates()[guid]) or {}

		for stateName, stateRecord in pairs(liveStates) do
			if clientStates[stateName] == nil and shouldReplicateStateToClient(stateRecord) then
				clientStates[stateName] = {
					Value = false,
					Clear = true,
					ReplicateToClient = true,
				}
			end
		end
	end

	return clientStates
end

function ServerNetworkService:BuildRollbackAnimations(
	player: Player,
	reversePlayback: boolean?,
	sourceSnapshot: PlayerUnifiedSnapshot?,
	sourceUnifiedState: UnifiedState?
): {any}
	self:assertInitialized()
	if not StateManager then return {} end

	local character = player.Character
	if not character then return {} end

	sourceUnifiedState = sourceUnifiedState or (sourceSnapshot and self.UnifiedStates[sourceSnapshot.tick]) or nil

	local guid = character:GetAttribute("NPC_GUID") or character.Name
	local liveStates = StateManager.GetAllStates()[guid] or {}
	local animations = {}
	local seenTrackIds = {}
	local now = Workspace:GetServerTimeNow()

	local function addRollbackAnimationPayload(animationPayload: any, startTick: number?)
		if typeof(animationPayload) ~= "table" then return end
		if animationPayload.Action ~= nil and animationPayload.Action ~= "Play" then return end

		local payload = cloneSnapshotValue(animationPayload)
		payload.Action = "Play"
		payload.ForceLocal = true
		payload.Character = character
		payload.Speed = payload.Speed or payload.BaseSpeed or 1
		payload.BaseSpeed = payload.BaseSpeed or payload.Speed
		payload.TransitionTime = payload.TransitionTime or 0.05

		local trackId = payload.TrackId or ("Rollback_" .. tostring(payload.AnimationId))
		if seenTrackIds[trackId] then return end
		seenTrackIds[trackId] = true
		payload.TrackId = trackId

		local elapsed = 0
		if typeof(startTick) == "number" then
			local playbackTick = sourceSnapshot and sourceSnapshot.tick or self.CurrentTick
			elapsed = math.max(0, (playbackTick - startTick) * self.TICK_DT)
		elseif typeof(payload.StartServerTime) == "number" then
			local playbackTime = (sourceSnapshot and sourceSnapshot.serverTime) or now
			elapsed = math.max(0, (playbackTime - payload.StartServerTime) * math.abs(payload.BaseSpeed or payload.Speed or 1))
		end

		local speed = math.abs(payload.BaseSpeed or payload.Speed or 1)
		if speed <= 0 then speed = 1 end
		payload.StartServerTime = now - (elapsed / speed)
		payload.RollbackTimePosition = elapsed
		payload.RollbackReverse = reversePlayback == true
		table.insert(animations, payload)
	end

	if sourceUnifiedState then
		for _, animationRecord in ipairs(sourceUnifiedState.animations or {}) do
			if tostring(animationRecord.playerUserId) == tostring(player.UserId) then
				addRollbackAnimationPayload(animationRecord.payload, nil)
			end
		end

		for _, actionRecord in ipairs(sourceUnifiedState.actions or {}) do
			if tostring(actionRecord.playerUserId) == tostring(player.UserId) and typeof(actionRecord.result) == "table" then
				local result = actionRecord.result
				addRollbackAnimationPayload(result.animation, result.attack and result.attack.startTick)
				if typeof(result.attack) == "table" then
					addRollbackAnimationPayload(result.attack.animation, result.attack.startTick)
				end
				if typeof(result.animations) == "table" then
					for _, animationPayload in ipairs(result.animations) do
						addRollbackAnimationPayload(animationPayload, nil)
					end
				end
			end
		end
	end

	local snapshotStates = sourceSnapshot and sourceSnapshot.gameplay and sourceSnapshot.gameplay.states or nil
	local dashing = (snapshotStates and snapshotStates.Dashing) or liveStates.Dashing
	local dashData = typeof(dashing) == "table" and dashing.Dash or nil
	if typeof(dashData) == "table" then
		local trackId = dashData.TrackId or ("Dash_" .. tostring(player.UserId))
		local animationId = dashData.AnimationId
		local animationPayload = typeof(dashData.Animation) == "table" and cloneSnapshotValue(dashData.Animation) or nil

		if animationPayload or animationId then
			animationPayload = animationPayload or {}
			animationPayload.Action = "Play"
			animationPayload.ForceLocal = true
			animationPayload.AnimationId = animationPayload.AnimationId or animationId
			animationPayload.TrackId = animationPayload.TrackId or trackId
			animationPayload.Character = character
			animationPayload.Speed = animationPayload.Speed or 1
			animationPayload.BaseSpeed = animationPayload.BaseSpeed or animationPayload.Speed
			animationPayload.Looped = false
			animationPayload.Priority = animationPayload.Priority or Enum.AnimationPriority.Action3
			animationPayload.TransitionTime = 0.05

			local elapsed = 0
			if typeof(dashData.StartTick) == "number" then
				local playbackTick = sourceSnapshot and sourceSnapshot.tick or self.CurrentTick
				elapsed = math.max(0, (playbackTick - dashData.StartTick) * self.TICK_DT)
			end
			if typeof(dashData.RollTime) == "number" then
				elapsed = math.min(elapsed, dashData.RollTime)
			end

			local speed = math.abs(animationPayload.BaseSpeed or animationPayload.Speed or 1)
			if speed <= 0 then speed = 1 end
			animationPayload.StartServerTime = now - (elapsed / speed)
			animationPayload.RollbackTimePosition = elapsed
			animationPayload.RollbackReverse = reversePlayback == true
			if not seenTrackIds[animationPayload.TrackId] then
				seenTrackIds[animationPayload.TrackId] = true
				table.insert(animations, animationPayload)
			end
		end
	end

	local wallRunning = (snapshotStates and snapshotStates.WallRunning) or liveStates.WallRunning
	local wallRunData = typeof(wallRunning) == "table" and wallRunning.WallRun or nil
	if typeof(wallRunData) == "table" then
		local trackId = wallRunData.TrackId or ("WallRun_" .. tostring(player.UserId))
		local animationId = wallRunData.AnimationId
		local animationPayload = typeof(wallRunData.Animation) == "table" and cloneSnapshotValue(wallRunData.Animation) or nil

		if animationPayload or animationId then
			animationPayload = animationPayload or {}
			animationPayload.Action = "Play"
			animationPayload.ForceLocal = true
			animationPayload.AnimationId = animationPayload.AnimationId or animationId
			animationPayload.TrackId = animationPayload.TrackId or trackId
			animationPayload.Character = character
			animationPayload.Speed = animationPayload.Speed or 1
			animationPayload.BaseSpeed = animationPayload.BaseSpeed or animationPayload.Speed
			animationPayload.Looped = true
			animationPayload.Priority = animationPayload.Priority or Enum.AnimationPriority.Action2
			animationPayload.TransitionTime = 0.05

			local elapsed = 0
			if typeof(wallRunData.StartTick) == "number" then
				local playbackTick = sourceSnapshot and sourceSnapshot.tick or self.CurrentTick
				elapsed = math.max(0, (playbackTick - wallRunData.StartTick) * self.TICK_DT)
			end
			if typeof(wallRunData.MaxWallRunTime) == "number" then
				elapsed = math.min(elapsed, wallRunData.MaxWallRunTime)
			end

			local speed = math.abs(animationPayload.BaseSpeed or animationPayload.Speed or 1)
			if speed <= 0 then speed = 1 end
			animationPayload.StartServerTime = now - (elapsed / speed)
			animationPayload.RollbackTimePosition = elapsed
			animationPayload.RollbackReverse = reversePlayback == true
			if not seenTrackIds[animationPayload.TrackId] then
				seenTrackIds[animationPayload.TrackId] = true
				table.insert(animations, animationPayload)
			end
		end
	end

	local animationStateSource = snapshotStates or liveStates
	for _, stateRecord in pairs(animationStateSource) do
		if typeof(stateRecord) == "table" and typeof(stateRecord.WallRun) == "table" then
			continue
		end
		local animationPayload = typeof(stateRecord) == "table" and stateRecord.Animation or nil
		if typeof(animationPayload) == "table" then
			local payload = cloneSnapshotValue(animationPayload)
			payload.Action = "Play"
			payload.ForceLocal = true
			payload.Character = character
			payload.TrackId = payload.TrackId or ("Rollback_" .. tostring(payload.AnimationId))
			payload.Speed = payload.Speed or 1
			payload.BaseSpeed = payload.BaseSpeed or payload.Speed
			payload.TransitionTime = payload.TransitionTime or 0.05

			local elapsed = 0
			if typeof(stateRecord.StartTick) == "number" then
				local playbackTick = sourceSnapshot and sourceSnapshot.tick or self.CurrentTick
				elapsed = math.max(0, (playbackTick - stateRecord.StartTick) * self.TICK_DT)
			end

			local speed = math.abs(payload.BaseSpeed or payload.Speed or 1)
			if speed <= 0 then speed = 1 end
			payload.StartServerTime = now - (elapsed / speed)
			payload.RollbackTimePosition = elapsed
			payload.RollbackReverse = reversePlayback == true
			if not seenTrackIds[payload.TrackId] then
				seenTrackIds[payload.TrackId] = true
				table.insert(animations, payload)
			end
		end
	end

	return animations
end

function ServerNetworkService:RehydrateDashMovementOverride(player: Player, dashData: {[string]: any})
	self:assertInitialized()

	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not character or not root then return false end

	local guid = character:GetAttribute("NPC_GUID") or character.Name
	local startPosition = dashData.StartPosition
	local moveDir = dashData.MoveDir
	if typeof(startPosition) ~= "Vector3" or typeof(moveDir) ~= "Vector3" or moveDir.Magnitude < 1e-4 then
		return false
	end

	moveDir = moveDir.Unit
	local rollTime = dashData.RollTime or 0.27
	local rollDistance = dashData.RollDistance or 11
	local serverDuration = dashData.ServerDuration or rollTime
	local lagTolerance = dashData.LagTolerance or 4
	local maxLateralDrift = dashData.MaxLateralDrift or 2.5
	local maxVerticalDrift = dashData.MaxVerticalDrift or 4
	local forwardExtraBuffer = 1.0
	local endGrace = 0.12
	local collisionBackoff = 0.15
	local lastPos = root.Position
	local cleaned = false

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = { character, Workspace.Debris }
	rayParams.IgnoreWater = true

	local function cleanup()
		if cleaned then return end
		cleaned = true
		self:RemoveMovementOverride(player, "Dash")
		StateManager:AddState(guid, "Dashing", nil)
		StateManager:AddState(guid, "Action", nil)
		StateManager:AddState(guid, "NoLean", nil)
		StateManager:AddState(guid, "IFrame", nil)
	end

	local function makeCF(pos: Vector3): CFrame
		local look = Vector3.new(moveDir.X, 0, moveDir.Z)
		if look.Magnitude < 1e-4 then
			look = Vector3.new(0, 0, -1)
		else
			look = look.Unit
		end
		return CFrame.lookAt(pos, pos + look)
	end

	local function clampToLane(pos: Vector3, expectedDist: number): Vector3
		local toPos = pos - startPosition
		local forward = math.max(0, toPos:Dot(moveDir))
		local maxForward = expectedDist + lagTolerance + forwardExtraBuffer
		if forward > maxForward then
			forward = expectedDist
		end

		local lanePoint = startPosition + moveDir * forward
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
		local elapsed = 0
		if typeof(dashData.StartTick) == "number" then
			elapsed = math.max(0, (self.CurrentTick - dashData.StartTick) * self.TICK_DT)
		end

		if (typeof(dashData.EndTick) == "number" and self.CurrentTick >= dashData.EndTick) or elapsed >= serverDuration then
			cleanup()
			return true
		end

		local pos = currentPhysics.Position
		local delta = pos - lastPos
		if delta.Magnitude > 1e-4 then
			local hit = Workspace:Raycast(lastPos, delta, rayParams)
			if hit then
				local clamped = hit.Position - (delta.Unit * collisionBackoff)
				lastPos = clamped
				return false, makeCF(clamped)
			end
		end

		if elapsed <= (rollTime + endGrace) then
			local alpha = math.clamp(elapsed / rollTime, 0, 1)
			local integralAlpha = (1.5 * alpha) - (0.5 * alpha * alpha)
			local expectedDist = rollDistance * integralAlpha
			local clampedPos = clampToLane(pos, expectedDist)

			if (clampedPos - pos).Magnitude > 0.05 then
				lastPos = clampedPos
				return false, makeCF(clampedPos)
			end
		end

		lastPos = pos
		return true
	end

	self:RegisterMovementOverride(player, {
		Name = "Dash",
		Fn = dashValidator,
		SuppressCorrection = true,
		RefreshApprovedPosition = true,
	})

	return true
end

function ServerNetworkService:RehydrateWallRunMovementOverride(player: Player, wallRunData: {[string]: any})
	self:assertInitialized()

	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not character or not root then return false end

	local guid = character:GetAttribute("NPC_GUID") or character.Name
	local moveDir = wallRunData.MoveDir
	if typeof(moveDir) ~= "Vector3" or moveDir.Magnitude < 1e-4 then
		return false
	end
	moveDir = moveDir.Unit

	local startTick = wallRunData.StartTick
	local endTick = wallRunData.EndTick
	local maxWallRunTime = wallRunData.MaxWallRunTime or wallRunData.ServerDuration or 1.8
	local speed = wallRunData.Speed or 32
	local gravityArcStart = wallRunData.GravityArcStart or 0.8
	local gravityStrength = wallRunData.GravityStrength or 25
	local lastPos = root.Position
	local cleaned = false

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	local filter = { character }
	local debris = Workspace:FindFirstChild("Debris")
	if debris then
		table.insert(filter, debris)
	end
	rayParams.FilterDescendantsInstances = filter
	rayParams.IgnoreWater = true

	local function cleanup()
		if cleaned then return end
		cleaned = true
		self:RemoveMovementOverride(player, "WallRun")
		StateManager:AddState(guid, "WallRunning", nil)
		StateManager:AddState(guid, "Action", nil)
		StateManager:AddState(guid, "NoLean", nil)
		StateManager:AddState(guid, "Locked", nil)
		StateManager:AddState(guid, "RotationLock", nil)
	end

	local function makeCF(pos: Vector3): CFrame
		local look = Vector3.new(moveDir.X, 0, moveDir.Z)
		if look.Magnitude < 1e-4 then
			look = Vector3.new(0, 0, -1)
		else
			look = look.Unit
		end
		return CFrame.lookAt(pos, pos + look)
	end

	local function wallRunValidator(_: number, currentPhysics: { Position: Vector3, Velocity: Vector3 })
		local elapsed = 0
		if typeof(startTick) == "number" then
			elapsed = math.max(0, (self.CurrentTick - startTick) * self.TICK_DT)
		end

		if (typeof(endTick) == "number" and self.CurrentTick >= endTick) or elapsed >= maxWallRunTime then
			cleanup()
			return true
		end

		local pos = currentPhysics.Position
		local delta = pos - lastPos
		if delta.Magnitude > 1e-4 then
			local hit = Workspace:Raycast(lastPos, delta, rayParams)
			if hit then
				local clamped = hit.Position - (delta.Unit * 0.15)
				lastPos = clamped
				return false, makeCF(clamped)
			end
		end

		local expectedVelocity = speed
		local yVel = 0
		if elapsed > gravityArcStart then
			yVel = -((elapsed - gravityArcStart) * gravityStrength)
		end

		local horizontalVelocity = Vector3.new(currentPhysics.Velocity.X, 0, currentPhysics.Velocity.Z)
		if horizontalVelocity.Magnitude > (expectedVelocity + 16) then
			local corrected = pos
			lastPos = corrected
			return false, makeCF(corrected)
		end

		if currentPhysics.Velocity.Y < (yVel - 18) then
			return false, "WallRun vertical drift exceeded"
		end

		lastPos = pos
		return true
	end

	self:RegisterMovementOverride(player, {
		Name = "WallRun",
		Fn = wallRunValidator,
		SuppressCorrection = true,
		RefreshApprovedPosition = true,
	})

	return true
end

function ServerNetworkService:RehydrateSlideMovementOverride(player: Player, slideData: {[string]: any})
	self:assertInitialized()

	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not character or not root then return false end

	local guid = character:GetAttribute("NPC_GUID") or character.Name
	local startPosition = slideData.StartPosition
	if typeof(startPosition) ~= "Vector3" then
		startPosition = root.Position
	end

	local maxDuration = slideData.MaxDuration or GameConfig.Movement.Slide.MaxDurationSeconds
	local friction = slideData.Friction or GameConfig.Movement.Slide.ServerFriction
	local slideGravity = slideData.Gravity or GameConfig.Movement.Slide.ServerGravity
	local currentVelocity = slideData.CurrentVelocity or slideData.BaseVelocity or GameConfig.Movement.Slide.BaseSpeed
	local lastPos = root.Position
	local cleaned = false
	local graceTicks = math.ceil(SERVER_NETWORK_CONFIG.MovementStartGraceSeconds / self.TICK_DT)

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	local filter = { character }
	local debris = Workspace:FindFirstChild("Debris")
	if debris then
		table.insert(filter, debris)
	end
	rayParams.FilterDescendantsInstances = filter
	rayParams.IgnoreWater = true

	local function cleanup()
		if cleaned then return end
		cleaned = true
		self:RemoveMovementOverride(player, "Slide")
		StateManager:AddState(guid, "Sliding", nil)
		StateManager:AddState(guid, "Action", nil)
		StateManager:AddState(guid, "NoLean", nil)
		StateManager:AddState(guid, "Locked", nil)
		character:SetAttribute("IsSliding", false)
	end

	local function slideValidator(_: number, physics: { Position: Vector3, Velocity: Vector3 })
		local elapsed = 0
		if typeof(slideData.StartTick) == "number" then
			elapsed = math.max(0, (self.CurrentTick - slideData.StartTick) * self.TICK_DT)
		end

		if (typeof(slideData.EndTick) == "number" and self.CurrentTick >= slideData.EndTick) or elapsed >= maxDuration then
			cleanup()
			return true
		end

		local pos = physics.Position
		local delta = pos - lastPos
		if delta.Magnitude > 1e-4 then
			local wallHit = Workspace:Raycast(lastPos, delta, rayParams)
			if wallHit then
				cleanup()
				return false, CFrame.new(wallHit.Position + (wallHit.Normal * 0.15))
			end
		end

		local floorHit = Workspace:Raycast(pos + Vector3.new(0, 2, 0), Vector3.new(0, -10, 0), rayParams)
		if not floorHit then
			cleanup()
			return true
		end

		local moveDir = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
		if moveDir.Magnitude < 1e-4 then moveDir = Vector3.new(0, 0, -1) else moveDir = moveDir.Unit end
		local floorNormal = floorHit.Normal
		local downhillDir = (Vector3.new(0, -1, 0) - (Vector3.new(0, -1, 0):Dot(floorNormal) * floorNormal))
		if downhillDir.Magnitude > 1e-4 then
			downhillDir = downhillDir.Unit
			local lookDownhillDot = moveDir:Dot(downhillDir)
			local steepness = 1 - floorNormal.Y
			if steepness > 0.015 then
				currentVelocity += lookDownhillDot * steepness * slideGravity
			else
				currentVelocity *= friction
			end
		else
			currentVelocity *= friction
		end

		if typeof(slideData.StartTick) == "number" and (self.CurrentTick - slideData.StartTick) <= graceTicks then
			self.LastApprovedCFrame[player] = root.CFrame
			self.LastApprovedTick[player] = self.CurrentTick
			self.LastClientReportedCFrame[player] = root.CFrame
			self.LastClientReportTick[player] = self.CurrentTick
			self.ClientReportDesyncBeganAtTick[player] = nil
			self.DesyncBeganAtTick[player] = nil
		end

		lastPos = pos
		return true
	end

	self:RegisterMovementOverride(player, {
		Name = "Slide",
		Fn = slideValidator,
		SuppressCorrection = true,
		RefreshApprovedPosition = true,
	})

	return true
end

function ServerNetworkService:RehydrateMovementOverridesFromSnapshot(player: Player)
	self:assertInitialized()
	if not StateManager then return end

	local character = player.Character
	if not character then return end

	local guid = character:GetAttribute("NPC_GUID") or character.Name
	local liveStates = StateManager.GetAllStates()[guid] or {}
	local dashing = liveStates.Dashing
	local dashData = typeof(dashing) == "table" and dashing.Dash or nil

	if typeof(dashData) == "table" and dashData.Kind == "BaseDash" then
		self:RehydrateDashMovementOverride(player, dashData)
	else
		self:RemoveMovementOverride(player, "Dash")
	end

	local wallRunning = liveStates.WallRunning
	local wallRunData = typeof(wallRunning) == "table" and wallRunning.WallRun or nil
	if typeof(wallRunData) == "table" and wallRunData.Kind == "BaseWallRun" then
		self:RehydrateWallRunMovementOverride(player, wallRunData)
	else
		self:RemoveMovementOverride(player, "WallRun")
	end

	local sliding = liveStates.Sliding
	local slideData = typeof(sliding) == "table" and sliding.Slide or nil
	if typeof(slideData) == "table" and slideData.Kind == "BaseSlide" then
		self:RehydrateSlideMovementOverride(player, slideData)
	else
		self:RemoveMovementOverride(player, "Slide")
	end
end

function ServerNetworkService:RecordUnifiedAnimation(player: Player, animationPayload: any, sourceActionId: string?): UnifiedAnimationRecord?
	self:assertInitialized()
	if typeof(animationPayload) ~= "table" then return nil end

	local commitTick = self.CurrentTick + 1
	local now = Workspace:GetServerTimeNow()
	local speed = animationPayload.Speed or animationPayload.BaseSpeed or 1
	local startServerTime = animationPayload.StartServerTime
	local animTime = 0

	if typeof(startServerTime) == "number" then
		animTime = math.max(0, (now - startServerTime) * speed)
	end

	local animationRecord = {
		playerUserId = tostring(player.UserId),
		playerName = player.Name,
		sourceActionId = sourceActionId,
		tick = commitTick,
		serverTime = now,
		action = animationPayload.Action,
		trackId = animationPayload.TrackId,
		animationId = animationPayload.AnimationId,
		startServerTime = startServerTime,
		speed = speed,
		baseSpeed = animationPayload.BaseSpeed,
		animTime = animTime,
		looped = animationPayload.Looped,
		priority = animationPayload.Priority,
		transitionTime = animationPayload.TransitionTime,
		payload = cloneSnapshotValue(animationPayload),
	}

	self.PendingUnifiedAnimations[commitTick] = self.PendingUnifiedAnimations[commitTick] or {}
	table.insert(self.PendingUnifiedAnimations[commitTick], animationRecord)

	return animationRecord
end

function ServerNetworkService:RecordUnifiedAnimationsFromResult(player: Player?, actionId: string?, result: any)
	self:assertInitialized()
	if not player then return end
	if typeof(result) ~= "table" then return end

	if result.animation then
		self:RecordUnifiedAnimation(player, result.animation, actionId)
	end

	if typeof(result.animations) == "table" then
		for _, animationPayload in ipairs(result.animations) do
			self:RecordUnifiedAnimation(player, animationPayload, actionId)
		end
	end
end

function ServerNetworkService:RecordUnifiedAction(player: Player, record: {[string]: any}): string
	self:assertInitialized()

	local commitTick = self.CurrentTick + 1
	self.NextUnifiedActionId += 1
	local actionId = tostring(commitTick)
		.. ":"
		.. tostring(player.UserId)
		.. ":"
		.. tostring(self.NextUnifiedActionId)

	local actionRecord = {
		id = actionId,
		playerUserId = tostring(player.UserId),
		playerName = player.Name,
		category = tostring(record.category or record.Category or "Unknown"),
		action = tostring(record.action or record.Action or "Unknown"),
		data = cloneSnapshotValue(record.data or record.Data),
		clientTick = record.clientTick or record.Tick,
		receivedAtTick = self.CurrentTick,
		committedAtTick = commitTick,
		receivedAtTime = Workspace:GetServerTimeNow(),
		revision = record.revision or record.Revision or self.CharacterRevision[player] or 0,
		accepted = record.accepted,
		result = cloneSnapshotValue(record.result),
		error = record.error,
	}

	self.PendingUnifiedActions[commitTick] = self.PendingUnifiedActions[commitTick] or {}
	table.insert(self.PendingUnifiedActions[commitTick], actionRecord)
	self.UnifiedActionIndex[actionId] = actionRecord

	return actionId
end

function ServerNetworkService:RecordUnifiedActionResult(actionId: string?, result: {[string]: any})
	self:assertInitialized()
	if not actionId then return end

	local actionRecord = self.UnifiedActionIndex[actionId]
	if not actionRecord then return end

	if result.accepted ~= nil then
		actionRecord.accepted = result.accepted
	end
	if result.result ~= nil then
		actionRecord.result = cloneSnapshotValue(result.result)
		self:RecordUnifiedAnimationsFromResult(
			Players:GetPlayerByUserId(tonumber(actionRecord.playerUserId) or 0),
			actionId,
			result.result
		)
	end
	if result.error ~= nil then
		actionRecord.error = tostring(result.error)
	end
end

function ServerNetworkService:RestoreGameplayStatesFromSnapshot(player: Player, snapshot: PlayerUnifiedSnapshot)
	self:assertInitialized()
	if not StateManager then return end

	local character = player.Character
	if not character then return end

	local guid = character:GetAttribute("NPC_GUID") or character.Name
	local snapshotStates = snapshot.gameplay.states or {}
	local allStates = StateManager.GetAllStates()
	allStates[guid] = allStates[guid] or {}
	local liveStates = allStates[guid]

	for stateName in pairs(liveStates) do
		if snapshotStates[stateName] == nil then
			liveStates[stateName] = nil
		end
	end

	for stateName, stateRecord in pairs(snapshotStates) do
		liveStates[stateName] = rebaseTimedStateRecord(stateRecord, snapshot.tick, self.CurrentTick)
	end
end

function ServerNetworkService:RegisterStateRestoreHandler(name: string, handler: (any, Player, PlayerUnifiedSnapshot) -> ())
	self.StateRestoreHandlers[name] = handler
end

function ServerNetworkService:ApplyStateRestoreHandlersFromSnapshot(
	player: Player,
	snapshot: PlayerUnifiedSnapshot,
	previousStates: {[string]: any}?
)
	self:assertInitialized()

	local handlerNames = {}
	local snapshotStates = snapshot.gameplay.states or {}
	for _, stateRecord in pairs(snapshotStates) do
		collectRestoreHandlerNames(stateRecord, handlerNames)
	end
	for _, stateRecord in pairs(previousStates or {}) do
		collectRestoreHandlerNames(stateRecord, handlerNames)
	end

	local userId = tostring(player.UserId)
	local character = player.Character
	local equippedSlot = character and character:GetAttribute("EquippedWeaponSlot")
	local hasEquipmentVisual = self.PersistentActions[userId]
		and (self.PersistentActions[userId].WeaponAttachment ~= nil or self.PersistentActions[userId].IgnitionState ~= nil)

	if hasEquipmentVisual or (equippedSlot and equippedSlot ~= "None") then
		handlerNames.Equipment = true
	end

	for handlerName in pairs(handlerNames) do
		local handler = self.StateRestoreHandlers[handlerName]
		if handler then
			handler(self, player, snapshot)
		end
	end
end

function ServerNetworkService:ApplyPersistentActionFromSnapshot(player: Player, actionType: string, entry: any?)
	self:assertInitialized()

	local userId = tostring(player.UserId)

	if typeof(entry) ~= "table" then
		return self:RemovePersistentAction(player, actionType, {
			RollbackRestore = true,
			SuppressTransitionFX = true,
		})
	end

	self:RemovePersistentAction(player, actionType, {
		SkipClientEvent = true,
	})

	local restoredEntry = cloneSnapshotValue(entry)
	restoredEntry.OwnerId = userId
	restoredEntry.StartTick = restoredEntry.StartTick or self.CurrentTick
	restoredEntry.StartTime = restoredEntry.StartTime or Workspace:GetServerTimeNow()
	restoredEntry.Duration = restoredEntry.Duration or -1
	restoredEntry.RollbackRestore = true
	restoredEntry.SuppressTransitionFX = true
	restoredEntry.VisualMode = "Snapshot"
	if typeof(restoredEntry.FX) == "table" then
		restoredEntry.FX.RollbackRestore = true
		restoredEntry.FX.SuppressTransitionFX = true
		restoredEntry.FX.VisualMode = "Snapshot"
	end

	self.PersistentActions[userId] = self.PersistentActions[userId] or {}
	self.PersistentActions[userId][actionType] = restoredEntry

	self.remotes.ServerToClients:FireAllClients("UpdateVisualState", {
		UserId = userId,
		ActionType = actionType,
		Entry = restoredEntry,
	})

	return true
end

function ServerNetworkService:RehydrateEquipmentFromSnapshot(player: Player, snapshot: PlayerUnifiedSnapshot)
	self:assertInitialized()

	local character = player.Character
	if not character then return end

	local currentEquippedSlot = character:GetAttribute("EquippedWeaponSlot")
	local currentEquippedWeaponId = character:GetAttribute("EquippedWeaponID")

	local snapshotStates = snapshot.gameplay.states or {}
	local equippedState = snapshotStates.Equipped
	local equippedData = typeof(equippedState) == "table" and equippedState.Equipment or nil
	local equippedSlot = typeof(equippedData) == "table" and equippedData.Slot or nil
	local equippedWeaponId = typeof(equippedData) == "table" and equippedData.WeaponID or nil
	local isEquipped = typeof(equippedState) == "table"
		and equippedState.Value ~= false
		and equippedSlot ~= nil
		and equippedWeaponId ~= nil
	local pendingEquipmentState = snapshotStates.Equipping or snapshotStates.Unequipping
	local pendingEquipmentData = typeof(pendingEquipmentState) == "table" and pendingEquipmentState.Equipment or nil
	local wasEquippedBeforeRestore = currentEquippedSlot ~= nil
		and currentEquippedSlot ~= "None"
		and currentEquippedWeaponId ~= nil
		and currentEquippedWeaponId ~= "None"

	local charData = DataService:GetActiveCharacterData(player)
	if charData and charData.Weapons then
		if (not currentEquippedSlot or currentEquippedSlot == "None" or not currentEquippedWeaponId or currentEquippedWeaponId == "None") and typeof(pendingEquipmentData) == "table" then
			currentEquippedSlot = pendingEquipmentData.Slot
			currentEquippedWeaponId = pendingEquipmentData.WeaponID
		end

		for _, slotName in ipairs({ "Primary", "Secondary" }) do
			local weapon = charData.Weapons[slotName]
			if type(weapon) == "table" then
				weapon.Equipped = false
			end
		end
		if isEquipped then
			charData.Weapons.ActiveStance = equippedData.Stance or "Single"
		end
	end

	if isEquipped then
		character:SetAttribute("EquippedWeaponSlot", equippedSlot)
		character:SetAttribute("EquippedWeaponID", equippedWeaponId)
	else
		character:SetAttribute("EquippedWeaponSlot", "None")
		character:SetAttribute("EquippedWeaponID", "None")
	end

	local activeActions = snapshot.equipment and snapshot.equipment.activeActions or {}
	local ignitedState = snapshotStates.Ignited
	local isIgnited = typeof(ignitedState) == "table" and ignitedState.Value ~= false
	local weaponAttachmentEntry = activeActions.WeaponAttachment
	local ignitionEntry = activeActions.IgnitionState
	local wasIgnitedBeforeRestore = self.PersistentActions[tostring(player.UserId)]
		and self.PersistentActions[tostring(player.UserId)].IgnitionState ~= nil
	local shouldForceAttachTransition = isEquipped
		and (
			not wasEquippedBeforeRestore
			or currentEquippedSlot ~= equippedSlot
			or currentEquippedWeaponId ~= equippedWeaponId
		)
	local shouldForceIgniteTransition = isEquipped and isIgnited and not wasIgnitedBeforeRestore

	if isEquipped and typeof(weaponAttachmentEntry) ~= "table" then
		local meta = WeaponInfo[equippedWeaponId]
		if meta then
			local saberColor = "Blue"
			if charData and charData.Cosmetics and charData.Cosmetics.SaberColor then
				saberColor = charData.Cosmetics.SaberColor.Color or "Blue"
			end

			weaponAttachmentEntry = {
				FX = {
					Type = "AttachWeapon",
					Slot = equippedSlot,
					WeaponModelName = meta.Name,
					Stance = equippedData.Stance or "Single",
					SheathType = meta.SheathType,
					Color = saberColor,
					WeaponID = equippedWeaponId,
					FXName = (meta.Name or "Weapon") .. "FX",
				},
				OwnerId = tostring(player.UserId),
				StartTick = snapshot.tick,
				StartTime = snapshot.serverTime,
				Duration = -1,
			}
		end
	end
	if isEquipped and typeof(weaponAttachmentEntry) == "table" and shouldForceAttachTransition then
		weaponAttachmentEntry.RollbackForceTransition = true
		if typeof(weaponAttachmentEntry.FX) == "table" then
			weaponAttachmentEntry.FX.RollbackForceTransition = true
		end
	end

	if isEquipped and isIgnited and typeof(ignitionEntry) ~= "table" then
		local meta = WeaponInfo[equippedWeaponId]
		if meta then
			local saberColor = "Blue"
			if charData and charData.Cosmetics and charData.Cosmetics.SaberColor then
				saberColor = charData.Cosmetics.SaberColor.Color or "Blue"
			end

			ignitionEntry = {
				FX = {
					Type = "Ignite",
					WeaponModelName = meta.Name,
					Slot = equippedSlot,
					Stance = equippedData.Stance or "Single",
					Color = saberColor,
					FXName = (meta.Name or "Weapon") .. "FX",
				},
				OwnerId = tostring(player.UserId),
				StartTick = snapshot.tick,
				StartTime = snapshot.serverTime,
				Duration = -1,
			}
		end
	end
	if isEquipped and isIgnited and typeof(ignitionEntry) == "table" and shouldForceIgniteTransition then
		ignitionEntry.RollbackForceTransition = true
		if typeof(ignitionEntry.FX) == "table" then
			ignitionEntry.FX.RollbackForceTransition = true
		end
	end

	local restoredOrRemovedAttachment = self:ApplyPersistentActionFromSnapshot(player, "WeaponAttachment", weaponAttachmentEntry)
	self:ApplyPersistentActionFromSnapshot(player, "IgnitionState", ignitionEntry)

	if isEquipped and isIgnited then
		local form = (charData and charData.Cosmetics and charData.Cosmetics.SaberForm) or "Vanguard"
		local formsFolder = ReplicatedStorage.Animations:FindFirstChild("Forms")
		local formFolder = formsFolder and formsFolder:FindFirstChild(form)
		if formFolder then
			AnimationSetHelper:PushSet(character, "WeaponState", 5, {
				Idle = formFolder:FindFirstChild("Idle"),
				Walk = formFolder:FindFirstChild("Walk"),
				Run = formFolder:FindFirstChild("Walk"),
			})
		end
	else
		AnimationSetHelper:PopSet(character, "WeaponState")
	end

	if not isEquipped and not restoredOrRemovedAttachment and currentEquippedSlot and currentEquippedWeaponId and currentEquippedSlot ~= "None" and currentEquippedWeaponId ~= "None" then
		local meta = WeaponInfo[currentEquippedWeaponId]
		if meta then
			self.remotes.ServerToClients:FireAllClients("ClearVisualState", {
				UserId = tostring(player.UserId),
				ActionType = "WeaponAttachment",
				PreviousEntry = {
					FX = {
						Type = "AttachWeapon",
						Slot = currentEquippedSlot,
						WeaponModelName = meta.Name,
						Stance = "Single",
						SheathType = meta.SheathType,
						WeaponID = currentEquippedWeaponId,
						FXName = (meta.Name or "Weapon") .. "FX",
					},
					OwnerId = tostring(player.UserId),
					StartTick = snapshot.tick,
					StartTime = snapshot.serverTime,
					Duration = -1,
				},
				RollbackRestore = true,
				SuppressTransitionFX = false,
			})
		end
	end

	if not isIgnited then
		self:RemovePersistentAction(player, "IgnitionState")
	end
end

ServerNetworkService:RegisterStateRestoreHandler("Equipment", function(service, player, snapshot)
	service:RehydrateEquipmentFromSnapshot(player, snapshot)
end)

ServerNetworkService:RegisterStateRestoreHandler("Crouch", function(_, player, snapshot)
	local character = player.Character
	if not character then return end

	local states = snapshot.gameplay and snapshot.gameplay.states or {}
	if states.Crouching then
		SpeedService:AddModifier(character, "Crouching", "Mult", 0.4)
		AnimationSetHelper:PushSet(character, "CrouchState", 10, {
			Idle = ReplicatedStorage.Animations.CrouchIdle,
			Walk = ReplicatedStorage.Animations.CrouchWalk,
			Run = ReplicatedStorage.Animations.CrouchWalk,
		})
	else
		SpeedService:RemoveModifier(character, "Crouching")
		AnimationSetHelper:PopSet(character, "CrouchState")
	end
end)

local function findExecuteSnapshotTarget(stateRecord: any): Model?
	if typeof(stateRecord) ~= "table" then return nil end

	local targetUserId = tonumber(stateRecord.TargetUserId)
	if targetUserId then
		local targetPlayer = Players:GetPlayerByUserId(targetUserId)
		if targetPlayer and targetPlayer.Character then
			return targetPlayer.Character
		end
	end

	local targetName = stateRecord.Target
	if targetName == nil then return nil end

	local alive = Workspace:FindFirstChild("Alive")
	local target = alive and alive:FindFirstChild(tostring(targetName)) or Workspace:FindFirstChild(tostring(targetName))
	if target and target:IsA("Model") then
		return target
	end

	return nil
end

local function clearExecuteRestoreVisuals(service, player: Player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root then
		local joint = root:FindFirstChild("ExecuteJoint")
		if joint then joint:Destroy() end
		root.Anchored = false
	end

	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.AutoRotate = true
	end

	local userId = tostring(player.UserId)
	local actionBucket = service.PersistentActions[userId]
	if actionBucket then
		local toRemove = {}
		for actionType in pairs(actionBucket) do
			if string.sub(actionType, 1, 13) == "Anim_Execute_" then
				table.insert(toRemove, actionType)
			end
		end

		for _, actionType in ipairs(toRemove) do
			if service.PersistentActions[userId] and service.PersistentActions[userId][actionType] then
				service:RemovePersistentAction(player, actionType, {
					RollbackRestore = true,
					SuppressTransitionFX = true,
				})
			end
		end
	end
end

function ServerNetworkService:RehydrateExecuteFromSnapshot(player: Player, snapshot: PlayerUnifiedSnapshot)
	self:assertInitialized()

	local character = player.Character
	if not character then return end

	local states = snapshot.gameplay and snapshot.gameplay.states or {}
	local grippingState = states.Gripping
	if typeof(grippingState) ~= "table" or grippingState.Value == false then
		clearExecuteRestoreVisuals(self, player)
		return
	end

	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local target = findExecuteSnapshotTarget(grippingState)
	local targetRoot = target and target:FindFirstChild("HumanoidRootPart") :: BasePart?
	local targetHumanoid = target and target:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid or not target or not targetRoot or not targetHumanoid then
		clearExecuteRestoreVisuals(self, player)
		return
	end

	root.Anchored = true
	humanoid.AutoRotate = false
	targetHumanoid.AutoRotate = false
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	targetRoot.AssemblyLinearVelocity = Vector3.zero
	targetRoot.AssemblyAngularVelocity = Vector3.zero

	local targetCF = root.CFrame * CFrame.new(0, 0, -2.5)
	target:PivotTo(CFrame.lookAt(targetCF.Position, targetCF.Position - root.CFrame.LookVector))

	local joint = root:FindFirstChild("ExecuteJoint")
	if not joint then
		joint = Instance.new("Motor6D")
		joint.Name = "ExecuteJoint"
		joint.Parent = root
	end
	if joint:IsA("Motor6D") then
		joint.Part0 = root
		joint.Part1 = targetRoot
		joint.C0 = CFrame.new(0, 0, -2.5) * CFrame.Angles(0, math.rad(180), 0)
	end

	local activeActions = snapshot.equipment and snapshot.equipment.activeActions or {}
	local restoredAnimation = false
	for actionType, entry in pairs(activeActions) do
		if string.sub(actionType, 1, 13) == "Anim_Execute_" then
			self:ApplyPersistentActionFromSnapshot(player, actionType, entry)
			restoredAnimation = true
		end
	end

	if not restoredAnimation and typeof(grippingState.Animation) == "table" then
		local entry = {
			Animation = grippingState.Animation,
			OwnerId = tostring(player.UserId),
			StartTick = grippingState.StartTick or snapshot.tick,
			StartTime = snapshot.serverTime,
			Duration = -1,
		}
		self:ApplyPersistentActionFromSnapshot(player, "Anim_" .. tostring(grippingState.Animation.TrackId), entry)
	end
end

ServerNetworkService:RegisterStateRestoreHandler("Execute", function(service, player, snapshot)
	service:RehydrateExecuteFromSnapshot(player, snapshot)
end)

ServerNetworkService:RegisterStateRestoreHandler("Carry", function(service, player, snapshot)
	local Carry = require(ServerScriptService.Server.processors.styles.interactions.Carry)
	Carry.Restore(player, snapshot, service)
end)

function ServerNetworkService:RestorePlayerFromUnifiedSnapshot(
	player: Player,
	snapshot: PlayerUnifiedSnapshot,
	restoreGameplayStates: boolean?,
	resetValidation: boolean?,
	reverseRollbackAnimations: boolean?
): boolean
	self:assertInitialized()

	local character = player.Character
	if not character then return false end

	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local hum = character:FindFirstChildOfClass("Humanoid") :: Humanoid?
	if not root or not hum then return false end
	local guid = character:GetAttribute("NPC_GUID") or character.Name
	local preRestoreStates = StateManager and cloneSnapshotValue((StateManager.GetAllStates()[guid] or {})) or {}

	root.CFrame = snapshot.physics.cframe
	root.AssemblyLinearVelocity = snapshot.physics.velocity
	root.AssemblyAngularVelocity = snapshot.physics.angularVelocity

	local snapshotHumanoid = snapshot.humanoid
	hum.MaxHealth = snapshotHumanoid.maxHealth or hum.MaxHealth
	hum.Health = math.clamp(snapshotHumanoid.health or hum.Health, 0, hum.MaxHealth)
	hum.WalkSpeed = snapshotHumanoid.actualWalkSpeed or snapshotHumanoid.walkSpeed or hum.WalkSpeed
	if snapshotHumanoid.autoRotate ~= nil then hum.AutoRotate = snapshotHumanoid.autoRotate end
	if snapshotHumanoid.platformStand ~= nil then hum.PlatformStand = snapshotHumanoid.platformStand end
	if snapshotHumanoid.sit ~= nil then hum.Sit = snapshotHumanoid.sit end
	if snapshotHumanoid.useJumpPower ~= nil then hum.UseJumpPower = snapshotHumanoid.useJumpPower end
	if snapshotHumanoid.jumpPower ~= nil then hum.JumpPower = snapshotHumanoid.jumpPower end
	if snapshotHumanoid.jumpHeight ~= nil then hum.JumpHeight = snapshotHumanoid.jumpHeight end
	pcall(function()
		hum:ChangeState(snapshotHumanoid.state)
	end)

	if restoreGameplayStates ~= false then
		self:RestoreGameplayStatesFromSnapshot(player, snapshot)
		self:ApplyStateRestoreHandlersFromSnapshot(player, snapshot, preRestoreStates)

		-- Action/Locked/BlockBroken are usually explicit start/stop markers (set true when a
		-- swing/block/hit-reaction begins, cleared by a real-time animation-stopped callback
		-- or task.delay when it ends) rather than self-expiring via EndTick. If the restored
		-- snapshot captured the player mid-action, restoring one of these verbatim with no
		-- EndTick leaves it stuck true forever -- the real-time callback that would've
		-- cleared it already fired and won't fire again, permanently blocking all further
		-- actions while leaving movement unaffected. Only force-clear the untimed ones; a
		-- genuinely timed lock (has an EndTick, e.g. a dash still in progress) is left alone
		-- so it keeps expiring correctly.
		local liveStates = StateManager and StateManager.GetAllStates()[guid]
		if liveStates then
			for _, stateName in ipairs({ "Action", "Locked", "BlockBroken" }) do
				local stateObj = liveStates[stateName]
				if stateObj and stateObj.Value and typeof(stateObj.EndTick) ~= "number" then
					StateManager:AddState(guid, stateName, nil)
				end
			end
		end
	end
	self:RehydrateMovementOverridesFromSnapshot(player)

	self.CharacterRevision[player] = snapshot.gameplay.revision or self.CharacterRevision[player] or 0
	self.CurrentInputs[player] = snapshot.input.moveDir or Vector3.zero
	self.LastInputSeq[player] = snapshot.input.lastSeq or self.LastInputSeq[player] or 0

	self.StateBuffers[player] = self.StateBuffers[player] or {}
	self.StateBuffers[player][self.CurrentTick] = {
		cframe = snapshot.physics.cframe,
		serverHistory = cloneSnapshotValue(snapshot.gameplay.states or {}),
		authSpeed = snapshotHumanoid.walkSpeed or hum.WalkSpeed,
		InAir = snapshot.gameplay.inAir,
		revision = snapshot.gameplay.revision or self.CharacterRevision[player] or 0,
		tick = self.CurrentTick,
	}

	if resetValidation ~= false then
		self.LastApprovedCFrame[player] = snapshot.physics.cframe
		self.LastApprovedTick[player] = self.CurrentTick
		self.LastPlausibilityTick[player] = self.CurrentTick
		self.DesyncBeganAtTick[player] = nil
		self.ClientReportDesyncBeganAtTick[player] = nil
		self.DistanceDebt[player] = 0
		self.LastClientReportedCFrame[player] = snapshot.physics.cframe
		self.LastClientReportTick[player] = self.CurrentTick
		self:PrintPlayerStateDebug(player, "Rollback", "RestoreTick:" .. tostring(snapshot.tick), snapshot)

		self.remotes.ServerToClients:FireClient(player, "RollbackRestore", {
			reason = "manual_restore",
			sourceTick = snapshot.tick,
			serverTick = self.CurrentTick,
			resumeActions = reverseRollbackAnimations ~= true,
			cframe = snapshot.physics.cframe,
			velocity = snapshot.physics.velocity,
			angularVelocity = snapshot.physics.angularVelocity,
			revision = self.CharacterRevision[player] or 0,
			clientStates = self:BuildRollbackClientStatesFromSnapshot(snapshot, player, preRestoreStates),
			animations = self:BuildRollbackAnimations(player, reverseRollbackAnimations, snapshot, self.UnifiedStates[snapshot.tick]),
			humanoid = {
				walkSpeed = hum.WalkSpeed,
				health = hum.Health,
				maxHealth = hum.MaxHealth,
				autoRotate = hum.AutoRotate,
				platformStand = hum.PlatformStand,
				sit = hum.Sit,
			},
		})
	end

	return true
end

function ServerNetworkService:PreviewPlayerRollbackSnapshot(player: Player, snapshot: PlayerUnifiedSnapshot): boolean
	local character = player.Character
	if not character then return false end

	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then return false end

	root.CFrame = snapshot.physics.cframe
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero

	return true
end

function ServerNetworkService:SendRollbackFrame(
	player: Player,
	snapshot: PlayerUnifiedSnapshot,
	animations: {any},
	isFinalFrame: boolean?
)
	self:assertInitialized()

	self.remotes.ServerToClients:FireClient(player, "RollbackFrame", {
		sourceTick = snapshot.tick,
		serverTick = self.CurrentTick,
		isFinalFrame = isFinalFrame == true,
		cframe = snapshot.physics.cframe,
		velocity = snapshot.physics.velocity,
		angularVelocity = snapshot.physics.angularVelocity,
		revision = self.CharacterRevision[player] or 0,
		clientStates = self:BuildRollbackClientStatesFromSnapshot(snapshot, player),
		animations = animations,
		humanoid = {
			walkSpeed = snapshot.humanoid.actualWalkSpeed or snapshot.humanoid.walkSpeed,
			health = snapshot.humanoid.health,
			maxHealth = snapshot.humanoid.maxHealth,
			autoRotate = snapshot.humanoid.autoRotate,
			platformStand = snapshot.humanoid.platformStand,
			sit = snapshot.humanoid.sit,
		},
	})
end

function ServerNetworkService:RestorePlayerToUnifiedTick(player: Player, tick: number, restoreGameplayStates: boolean?): boolean
	self:assertInitialized()
	local snapshot = self:GetPlayerUnifiedSnapshotAtTick(player, tick)
	if not snapshot then return false end
	return self:RestorePlayerFromUnifiedSnapshot(player, snapshot, restoreGameplayStates, true)
end

function ServerNetworkService:RestorePlayerTicksAgo(player: Player, ticksAgo: number, restoreGameplayStates: boolean?): boolean
	self:assertInitialized()
	local targetTick = math.floor(self.CurrentTick - math.max(0, ticksAgo))
	return self:RestorePlayerToUnifiedTick(player, targetTick, restoreGameplayStates)
end

function ServerNetworkService:RestorePlayerSecondsAgo(player: Player, secondsAgo: number, restoreGameplayStates: boolean?): boolean
	self:assertInitialized()
	local ticksAgo = math.floor(math.max(0, secondsAgo) * self.TICK_RATE)
	return self:RestorePlayerTicksAgo(player, ticksAgo, restoreGameplayStates)
end

function ServerNetworkService:RestorePlayerToUnifiedTime(player: Player, serverTime: number, restoreGameplayStates: boolean?): boolean
	self:assertInitialized()
	local state = self:GetUnifiedStateAtTime(serverTime)
	if not state then return false end

	local snapshot = state.players[tostring(player.UserId)]
	if not snapshot then return false end
	return self:RestorePlayerFromUnifiedSnapshot(player, snapshot, restoreGameplayStates, true)
end

function ServerNetworkService:RestoreUnifiedStateAtTick(tick: number, restoreGameplayStates: boolean?): boolean
	self:assertInitialized()
	local state = self:GetClosestUnifiedState(tick)
	if not state then return false end

	local restoredAny = false
	for _, player in ipairs(Players:GetPlayers()) do
		local snapshot = state.players[tostring(player.UserId)]
		if snapshot and self:RestorePlayerFromUnifiedSnapshot(player, snapshot, restoreGameplayStates, true) then
			restoredAny = true
		end
	end

	return restoredAny
end

function ServerNetworkService:RestoreUnifiedStateAtTime(serverTime: number, restoreGameplayStates: boolean?): boolean
	self:assertInitialized()
	local state = self:GetUnifiedStateAtTime(serverTime)
	if not state then return false end
	return self:RestoreUnifiedStateAtTick(state.tick, restoreGameplayStates)
end

function ServerNetworkService:RestoreUnifiedStateTicksAgo(ticksAgo: number, restoreGameplayStates: boolean?): boolean
	self:assertInitialized()
	local targetTick = math.floor(self.CurrentTick - math.max(0, ticksAgo))
	return self:RestoreUnifiedStateAtTick(targetTick, restoreGameplayStates)
end

function ServerNetworkService:RestoreUnifiedStateSecondsAgo(secondsAgo: number, restoreGameplayStates: boolean?): boolean
	self:assertInitialized()
	local ticksAgo = math.floor(math.max(0, secondsAgo) * self.TICK_RATE)
	return self:RestoreUnifiedStateTicksAgo(ticksAgo, restoreGameplayStates)
end

function ServerNetworkService:FreezePlayersForRewind(players: {Player}): {[Player]: {root: BasePart, anchored: boolean}}
	local frozen = {}

	for _, player in ipairs(players) do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root then
			frozen[player] = {
				root = root,
				anchored = root.Anchored,
			}
			root.Anchored = true
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
		end
	end

	return frozen
end

function ServerNetworkService:UnfreezePlayersAfterRewind(frozen: {[Player]: {root: BasePart, anchored: boolean}})
	for _, info in pairs(frozen) do
		if info.root and info.root.Parent then
			info.root.AssemblyLinearVelocity = Vector3.zero
			info.root.AssemblyAngularVelocity = Vector3.zero
			info.root.Anchored = info.anchored
		end
	end
end

function ServerNetworkService:RewindUnifiedStateToTick(
	targetTick: number,
	stepDelay: number?,
	restoreGameplayStates: boolean?
): boolean
	self:assertInitialized()

	local oldestTick = self:GetOldestUnifiedTick()
	local startTick = self.CurrentTick
	local endTick = math.clamp(math.floor(targetTick), oldestTick, self.CurrentTick)
	local delaySeconds = stepDelay or self.TICK_DT
	local restoredAny = false
	local rewindPlayers = Players:GetPlayers()
	local frozen = self:FreezePlayersForRewind(rewindPlayers)
	local frameIndex = 0
	local frameStride = math.max(1, math.floor(self.ROLLBACK_FRAME_STRIDE or 1))

	self._isRewinding = true
	local ok, err = pcall(function()
		for tick = startTick, endTick, -1 do
			frameIndex += 1
			local state = self.UnifiedStates[tick]
			if state then
				for _, player in ipairs(rewindPlayers) do
					local snapshot = state.players[tostring(player.UserId)]
					if snapshot then
						local isFinalTick = tick == endTick
						local restored = false

						if isFinalTick then
							restored = self:RestorePlayerFromUnifiedSnapshot(player, snapshot, restoreGameplayStates, true, true)
						else
							restored = self:PreviewPlayerRollbackSnapshot(player, snapshot)
						end

						if restored then
							if isFinalTick or (frameIndex % frameStride) == 0 then
								local animations = self:BuildRollbackAnimations(player, true, snapshot, state)
								self:PrintRollbackAnimationDebug(player, tick, animations, "RewindTick:" .. tostring(tick))
								self:SendRollbackFrame(player, snapshot, animations, isFinalTick)
							end

							restoredAny = true
							local root = frozen[player] and frozen[player].root
							if root and root.Parent then
								root.AssemblyLinearVelocity = Vector3.zero
								root.AssemblyAngularVelocity = Vector3.zero
							end
						end
					end
				end
			end

			if tick ~= endTick and delaySeconds > 0 then
				task.wait(delaySeconds)
			end
		end
	end)

	self._isRewinding = false
	self:UnfreezePlayersAfterRewind(frozen)
	if not ok then
		error(err)
	end

	return restoredAny
end

function ServerNetworkService:RewindUnifiedStateTicksAgo(
	ticksAgo: number,
	stepDelay: number?,
	restoreGameplayStates: boolean?
): boolean
	self:assertInitialized()
	local targetTick = math.floor(self.CurrentTick - math.max(0, ticksAgo))
	return self:RewindUnifiedStateToTick(targetTick, stepDelay, restoreGameplayStates)
end

function ServerNetworkService:RewindUnifiedStateSecondsAgo(
	secondsAgo: number,
	stepDelay: number?,
	restoreGameplayStates: boolean?
): boolean
	self:assertInitialized()
	local ticksAgo = math.floor(math.max(0, secondsAgo) * self.TICK_RATE)
	return self:RewindUnifiedStateTicksAgo(ticksAgo, stepDelay, restoreGameplayStates)
end

function ServerNetworkService:RewindUnifiedStateToTime(
	serverTime: number,
	stepDelay: number?,
	restoreGameplayStates: boolean?
): boolean
	self:assertInitialized()
	local state = self:GetUnifiedStateAtTime(serverTime)
	if not state then return false end
	return self:RewindUnifiedStateToTick(state.tick, stepDelay, restoreGameplayStates)
end

function ServerNetworkService:RewindPlayerToUnifiedTick(
	player: Player,
	targetTick: number,
	stepDelay: number?,
	restoreGameplayStates: boolean?
): boolean
	self:assertInitialized()

	local oldestTick = self:GetOldestUnifiedTick()
	local startTick = self.CurrentTick
	local endTick = math.clamp(math.floor(targetTick), oldestTick, self.CurrentTick)
	local delaySeconds = stepDelay or self.TICK_DT
	local restoredAny = false
	local frozen = self:FreezePlayersForRewind({ player })
	local frameIndex = 0
	local frameStride = math.max(1, math.floor(self.ROLLBACK_FRAME_STRIDE or 1))

	self._isRewinding = true
	local ok, err = pcall(function()
		for tick = startTick, endTick, -1 do
			frameIndex += 1
			local state = self.UnifiedStates[tick]
			local snapshot = state and state.players[tostring(player.UserId)] or nil
			if snapshot then
				local isFinalTick = tick == endTick
				local restored = false

				if isFinalTick then
					restored = self:RestorePlayerFromUnifiedSnapshot(player, snapshot, restoreGameplayStates, true, true)
				else
					restored = self:PreviewPlayerRollbackSnapshot(player, snapshot)
				end

				if restored then
					if isFinalTick or (frameIndex % frameStride) == 0 then
						local animations = self:BuildRollbackAnimations(player, true, snapshot, state)
						self:PrintRollbackAnimationDebug(player, tick, animations, "RewindTick:" .. tostring(tick))
						self:SendRollbackFrame(player, snapshot, animations, isFinalTick)
					end

					restoredAny = true
					local root = frozen[player] and frozen[player].root
					if root and root.Parent then
						root.AssemblyLinearVelocity = Vector3.zero
						root.AssemblyAngularVelocity = Vector3.zero
					end
				end
			end

			if tick ~= endTick and delaySeconds > 0 then
				task.wait(delaySeconds)
			end
		end
	end)

	self._isRewinding = false
	self:UnfreezePlayersAfterRewind(frozen)
	if not ok then
		error(err)
	end

	return restoredAny
end

function ServerNetworkService:RewindPlayerTicksAgo(
	player: Player,
	ticksAgo: number,
	stepDelay: number?,
	restoreGameplayStates: boolean?
): boolean
	self:assertInitialized()
	local targetTick = math.floor(self.CurrentTick - math.max(0, ticksAgo))
	return self:RewindPlayerToUnifiedTick(player, targetTick, stepDelay, restoreGameplayStates)
end

function ServerNetworkService:RewindPlayerSecondsAgo(
	player: Player,
	secondsAgo: number,
	stepDelay: number?,
	restoreGameplayStates: boolean?
): boolean
	self:assertInitialized()
	local ticksAgo = math.floor(math.max(0, secondsAgo) * self.TICK_RATE)
	return self:RewindPlayerTicksAgo(player, ticksAgo, stepDelay, restoreGameplayStates)
end

function ServerNetworkService:BuildPlayerUnifiedSnapshot(
	player: Player,
	root: BasePart,
	hum: Humanoid,
	allServerStates: {[string]: any},
	tick: number,
	serverTime: number,
	serverTruthSpeed: number,
	isAirborne: boolean,
	precomputedCustomStates: {[string]: boolean}?,
	precomputedStates: {[string]: any}?
): PlayerUnifiedSnapshot
	-- Callers that already walked allServerStates for their own purposes this tick can
	-- pass the result through here instead of making us walk it a second time.
	local customStates = precomputedCustomStates
	local states = precomputedStates
	if not customStates or not states then
		customStates = {}
		states = {}
		for stateName, stateObj in pairs(allServerStates) do
			customStates[stateName] = stateObj.Value ~= nil and stateObj.Value ~= false
			states[stateName] = cloneStateRecord(stateObj)
		end
	end

	local locoState = self.LocomotionState[player] or self:MakeLocomotionState()
	local userId = tostring(player.UserId)

	return {
		tick = tick,
		serverTime = serverTime,
		physics = {
			cframe = root.CFrame,
			velocity = root.AssemblyLinearVelocity,
			angularVelocity = root.AssemblyAngularVelocity,
		},
		humanoid = {
			state = hum:GetState(),
			walkSpeed = serverTruthSpeed,
			actualWalkSpeed = hum.WalkSpeed,
			health = hum.Health,
			maxHealth = hum.MaxHealth,
			floorMaterial = hum.FloorMaterial,
			autoRotate = hum.AutoRotate,
			platformStand = hum.PlatformStand,
			sit = hum.Sit,
			jumpPower = hum.JumpPower,
			jumpHeight = hum.JumpHeight,
			useJumpPower = hum.UseJumpPower,
		},
		gameplay = {
			customStates = customStates,
			states = states,
			revision = self.CharacterRevision[player] or 0,
			inAir = isAirborne,
		},
		input = {
			moveDir = self.CurrentInputs[player] or Vector3.zero,
			lastSeq = self.LastInputSeq[player] or 0,
		},
		animation = {
			locomotionState = locoState.lastLocomotionState,
			animationId = locoState.currentAnimationId,
			animationSet = locoState.currentAnimationSet,
			playbackSpeed = locoState.lastSentSpeed,
			animTime = self:GetPreservedTrackTime(locoState, serverTime),
		},
		equipment = {
			activeActions = cloneShallow(self.PersistentActions[userId]),
		},
	}
end

function ServerNetworkService:CommitUnifiedState(
	tick: number,
	serverTime: number,
	playersThisTick: {[string]: PlayerUnifiedSnapshot}
)
	local actionsThisTick = self.PendingUnifiedActions[tick] or {}
	local animationsThisTick = self.PendingUnifiedAnimations[tick] or {}

	self.UnifiedStates[tick] = {
		tick = tick,
		serverTime = serverTime,
		players = playersThisTick,
		actions = actionsThisTick,
		animations = animationsThisTick,
		world = {
			persistentActions = cloneShallow(self.PersistentActions),
		},
	}

	local expiredTick = tick - self.UNIFIED_STATE_RETENTION_TICKS
	local expiredActions = self.PendingUnifiedActions[expiredTick]
	if expiredActions then
		for _, actionRecord in ipairs(expiredActions) do
			self.UnifiedActionIndex[actionRecord.id] = nil
		end
	end
	self.PendingUnifiedActions[expiredTick] = nil
	self.PendingUnifiedAnimations[expiredTick] = nil
	self.UnifiedStates[expiredTick] = nil
end

function encodeSnapshotValue(value: any): any
	local valueType = typeof(value)

	if valueType == "Vector3" then
		return {
			X = value.X,
			Y = value.Y,
			Z = value.Z,
		}
	elseif valueType == "Vector2" then
		return {
			X = value.X,
			Y = value.Y,
		}
	elseif valueType == "CFrame" then
		local position = value.Position
		return {
			Position = {
				X = position.X,
				Y = position.Y,
				Z = position.Z,
			},
			Components = { value:GetComponents() },
		}
	elseif valueType == "EnumItem" then
		return tostring(value)
	elseif valueType == "Instance" then
		return value:GetFullName()
	elseif valueType == "table" then
		local encoded = {}
		for key, nestedValue in pairs(value) do
			encoded[tostring(key)] = encodeSnapshotValue(nestedValue)
		end
		return encoded
	end

	if valueType ~= "nil"
		and valueType ~= "boolean"
		and valueType ~= "number"
		and valueType ~= "string"
	then
		return tostring(value)
	end

	return value
end

function ServerNetworkService:IsGroundedAtTick(player: Player, tick: number): boolean
	self:assertInitialized()
	local snap = SnapshotHistory.GetAtTick(player, tick)
	if not snap then return false end
	return snap.isGrounded == true
end

function ServerNetworkService:IsGroundedAtTime(player: Player, serverTime: number): boolean
	self:assertInitialized()
	local snap = SnapshotHistory.GetAt(player, serverTime)
	if not snap then return false end
	return snap.isGrounded == true
end

function ServerNetworkService:WasTargetAliveAtTick(player: Player, tick: number): boolean
	self:assertInitialized()
	local snap = SnapshotHistory.GetAtTick(player, tick)
	if not snap then return false end
	return snap.isAlive == true
end

function ServerNetworkService:WasTargetAliveAt(player: Player, serverTime: number): boolean
	self:assertInitialized()
	return SnapshotHistory.WasAliveAt(player, serverTime)
end

function ServerNetworkService:WasTargetInStateAtTick(player: Player, tick: number, stateName: string): boolean
	self:assertInitialized()
	local snap = SnapshotHistory.GetAtTick(player, tick)
	if not snap or not snap.states then return false end
	local s = snap.states[stateName]
	return s ~= nil and s.Value ~= nil and s.Value ~= false
end

function ServerNetworkService:WasTargetInStateAt(player: Player, serverTime: number, stateName: string): boolean
	self:assertInitialized()
	return SnapshotHistory.WasInStateAt(player, serverTime, stateName)
end

function ServerNetworkService:GetTargetHumanoidStateAtTick(player: Player, tick: number): Enum.HumanoidStateType?
	self:assertInitialized()
	local snap = SnapshotHistory.GetAtTick(player, tick)
	if not snap then return nil end
	return snap.humanoidState
end

function ServerNetworkService:GetTargetHumanoidStateAt(player: Player, serverTime: number): Enum.HumanoidStateType?
	self:assertInitialized()
	return SnapshotHistory.GetHumanoidStateAt(player, serverTime)
end

function ServerNetworkService:SnapshotDebugCount(player: Player): number
	self:assertInitialized()
	return SnapshotHistory.DebugCount(player)
end

function ServerNetworkService:RewindHitboxesByTick(
	targetPlayers: { Player },
	attackerTick: number
): { [Player]: CFrame }
	self:assertInitialized()

	local result: { [Player]: CFrame } = {}
	local rewindTick = math.max(0, attackerTick - self.CombatConfig.AttackerFavorTicks)
	local minAllowedTick = self.CurrentTick - self.CombatConfig.MaxRewindTicks

	for _, target in ipairs(targetPlayers) do
		local lookupTick = math.max(rewindTick, minAllowedTick)
		local snap = SnapshotHistory.GetAtTick(target, lookupTick)
		if snap and snap.cframe then
			result[target] = snap.cframe
		else
			local latest = SnapshotHistory.GetLatest(target)
			if latest and latest.cframe then
				result[target] = latest.cframe
			end
		end
	end

	return result
end

function ServerNetworkService:RewindVelocitiesByTick(
	targetPlayers: { Player },
	attackerTick: number
): { [Player]: Vector3 }
	self:assertInitialized()

	local result: { [Player]: Vector3 } = {}
	local rewindTick = math.max(0, attackerTick - self.CombatConfig.AttackerFavorTicks)
	local minAllowedTick = self.CurrentTick - self.CombatConfig.MaxRewindTicks

	for _, target in ipairs(targetPlayers) do
		local lookupTick = math.max(rewindTick, minAllowedTick)
		local snap = SnapshotHistory.GetAtTick(target, lookupTick)
		if snap and snap.velocity then
			result[target] = snap.velocity
		else
			local latest = SnapshotHistory.GetLatest(target)
			if latest and latest.velocity then
				result[target] = latest.velocity
			end
		end
	end

	return result
end

function ServerNetworkService:RewindHitboxes(
	targetPlayers: { Player },
	attackerSendTime: number
): { [Player]: CFrame }
	self:assertInitialized()
	return SnapshotHistory.RewindCFrames(targetPlayers, attackerSendTime, self.CombatConfig.MaxRewindSeconds)
end

function ServerNetworkService:RewindVelocities(
	targetPlayers: { Player },
	attackerSendTime: number
): { [Player]: Vector3 }
	self:assertInitialized()
	return SnapshotHistory.RewindVelocities(targetPlayers, attackerSendTime, self.CombatConfig.MaxRewindSeconds)
end

function ServerNetworkService:UpdateRTT(player: Player, clientSendTime: number, clientServerTime: number?, clientReportedRTT: number?)
	self:assertInitialized()

	local raw: number?
	if typeof(clientServerTime) == "number" and clientServerTime > 0 then
		raw = math.clamp((Workspace:GetServerTimeNow() - clientServerTime) * 2, 0, 1)
	elseif clientSendTime > 0 then
		raw = math.clamp(os.clock() - clientSendTime, 0, 1)
	end
	if RunService:IsStudio() and typeof(clientReportedRTT) == "number" then
		raw = math.max(raw or 0, math.clamp(clientReportedRTT, 0, 1))
	end
	if not raw then return end

	local pingOk, oneWayPing = pcall(function()
		return player:GetNetworkPing()
	end)
	if pingOk and typeof(oneWayPing) == "number" then
		raw = math.max(raw, math.clamp(oneWayPing * 2, 0, 1))
	end

	local prev = self.LastRTT[player] or raw
	local smoothed = (prev * 0.9) + (raw * 0.1)
	self.RawRTT[player] = raw
	self.LastRTT[player] = smoothed

	local delta = math.abs(raw - prev)
	local prevJitter = self.RTTJitter[player] or 0
	self.RTTJitter[player] = (prevJitter * 0.85) + (delta * 0.15)

	if delta >= self.RTT_SWING_GRACE_THRESHOLD then
		local grace = math.min(self.RTT_SWING_MAX_GRACE, delta * self.RTT_SWING_MULT)
		self.RTTGraceUntil[player] = os.clock() + grace
	end
end

function ServerNetworkService:SavePlayerPosition(player: Player, position: Vector3)
	self:assertInitialized()
	local activeSlot = DataService:GetActiveSlot(player)
	if activeSlot and activeSlot.CharacterData and activeSlot.CharacterData.Info then
		activeSlot.CharacterData.Info.LastPosition = {
			X = math.round(position.X * 10) / 10,
			Y = math.round(position.Y * 10) / 10,
			Z = math.round(position.Z * 10) / 10,
		}
	end
end

function ServerNetworkService:ResetPlayerState(player: Player, newCFrame: CFrame)
	self:assertInitialized()

	local revision = self.CharacterRevision[player] or 0
	local tick = self.CurrentTick

	self.DistanceDebt[player] = 0
	self.StateBuffers[player] = {}
	self.LastInputSeq[player] = 0
	self.CurrentInputs[player] = Vector3.zero
	self.MovementOverrides[player] = nil
	self.LastProcessedRevision[player] = revision
	self.LastApprovedCFrame[player] = newCFrame
	self.LastApprovedTick[player] = tick
	self.DesyncBeganAtTick[player] = nil
	self.LastPlausibilityTick[player] = tick
	self.LastCorrectionSentAt[player] = 0
	self.LastClientReportedCFrame[player] = newCFrame
	self.LastClientReportTick[player] = tick
	self.ClientReportDesyncBeganAtTick[player] = nil
	self.ClimbGraceUntil[player] = 0
	self.MovementStartGraceUntil[player] = os.clock() + self.MovementStartGrace
	self.LastMovingAt[player] = os.clock()
	self.WasMovingLastTick[player] = false
	self.LastOverrideName[player] = nil
	self.ValidationReady[player] = false
	self.ValidationGraceUntil[player] = os.clock() + self.SpawnValidationGrace

	self.StateBuffers[player][tick] = {
		cframe = newCFrame,
		serverHistory = {},
		authSpeed = 16,
		InAir = false,
		revision = revision,
		tick = tick,
	}

	if playerJumpData[player] then
		playerJumpData[player].lastGroundTime = os.clock()
		playerJumpData[player].lastGroundY = newCFrame.Position.Y
		playerJumpData[player].InAir = false
	end

end

function ServerNetworkService:HardResetCharacter(player: Player, character: Model, targetCFrame: CFrame)
	self:assertInitialized()

	local root = character:FindFirstChild("HumanoidRootPart") or character:WaitForChild("HumanoidRootPart", 10)
	local hum = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 10)
	if not root or not hum then
		return
	end

	local revision = (self.CharacterRevision[player] or 0) + 1
	self.CharacterRevision[player] = revision

	root.Anchored = true
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	character:PivotTo(targetCFrame)

	self:ResetPlayerState(player, targetCFrame)
	SnapshotHistory.Clear(player)

	self.remotes.ServerToClients:FireClient(player, "HardReset", {
		tick = self.CurrentTick,
		cframe = targetCFrame,
		revision = revision,
	})

	RunService.Heartbeat:Wait()
	RunService.Heartbeat:Wait()

	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	root.Anchored = false
	root:SetNetworkOwner(player)
	hum.AutoRotate = true

end

function ServerNetworkService:SendCorrection(player: Player, cframe: CFrame, reason: string)
	self:assertInitialized()

	self.LastCorrectionSentAt[player] = os.clock()

	self.remotes.ServerToClients:FireClient(player, "Correction", {
		tick = self.CurrentTick,
		authoredAtTick = self.CurrentTick, -- explicit tick the correction was authored at
		cframe = cframe,
		revision = self.CharacterRevision[player] or 0,
		reason = reason,
		lastSeq = self.LastInputSeq[player] or 0,
	})
end

function ServerNetworkService:HandleVoidDeath(player: Player)
	self:assertInitialized()
	local char = player.Character
	if not char then return end
	if char:GetAttribute("SpawnInitializing") == true or char:GetAttribute("DataLoaded") ~= true then return end
	if char:GetAttribute("InCustomization") == true then return end
	if player:GetAttribute("VoidRespawning") then return end

	player:SetAttribute("VoidRespawning", true)
	self.MovementOverrides[player] = nil
	self.CurrentInputs[player] = Vector3.zero
	self.DistanceDebt[player] = 0

	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum and hum.Health > 0 then hum.Health = 0 end
end

local function ValidateJump(player: Player, root: BasePart)
	local data = playerJumpData[player]
	if not data then return end

	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum then return end

	local state = hum:GetState()
	if state == Enum.HumanoidStateType.Climbing then
		data.lastGroundY = root.Position.Y
		return
	end

	local graceUntil = ServerNetworkService.ClimbGraceUntil[player] or 0
	if os.clock() <= graceUntil then
		data.lastGroundY = root.Position.Y
		return
	end

	local dy = root.Position.Y - data.lastGroundY
	if dy < 0 then return end

	if dy > ServerNetworkService.MAX_JUMP_HEIGHT then
		local safePos = Vector3.new(
			root.Position.X,
			data.lastGroundY + ServerNetworkService.MAX_JUMP_HEIGHT,
			root.Position.Z
		)
		root.CFrame = CFrame.new(safePos, safePos + root.CFrame.LookVector)
		root.AssemblyLinearVelocity = Vector3.new(0, math.min(root.AssemblyLinearVelocity.Y, 0), 0)
	end
end

function ServerNetworkService:GetHorizontalDriftFromApproved(player: Player, currentCFrame: CFrame): number
	self:assertInitialized()

	local approvedTick = self.LastApprovedTick[player]
	local approvedCF: CFrame

	if approvedTick then
		local snap = SnapshotHistory.GetAtTick(player, approvedTick)
		approvedCF = snap and snap.cframe or self.LastApprovedCFrame[player]
	else
		approvedCF = self.LastApprovedCFrame[player]
	end

	if not approvedCF then return 0 end

	return (
		Vector2.new(currentCFrame.Position.X, currentCFrame.Position.Z)
		- Vector2.new(approvedCF.Position.X, approvedCF.Position.Z)
	).Magnitude
end

function ServerNetworkService:GetClientReportDrift(player: Player, serverCFrame: CFrame): number
	self:assertInitialized()

	local reportTick = self.LastClientReportTick[player]
	if not reportTick then return 0 end

	local tickAge = self.CurrentTick - reportTick
	local staleAfterTicks = math.ceil(self.CLIENT_REPORT_STALE_AFTER * self.TICK_RATE)
	if tickAge > staleAfterTicks then return 0 end

	local clientCFrame = self.LastClientReportedCFrame[player]
	if not clientCFrame then return 0 end

	return (
		Vector2.new(clientCFrame.Position.X, clientCFrame.Position.Z)
		- Vector2.new(serverCFrame.Position.X, serverCFrame.Position.Z)
	).Magnitude
end

function ServerNetworkService:GetApprovedClimbCFrame(player: Player, serverCFrame: CFrame): CFrame
	self:assertInitialized()

	local reportTick = self.LastClientReportTick[player]
	if not reportTick then return serverCFrame end

	local tickAge = self.CurrentTick - reportTick
	local staleAfterTicks = math.ceil(self.CLIMB_REPORT_STALE_AFTER * self.TICK_RATE)

	if tickAge <= staleAfterTicks then
		local cf = self.LastClientReportedCFrame[player]
		if cf then return cf end
	end

	return serverCFrame
end

function ServerNetworkService:GetMovementValidationProfile(player: Player, char: Model): {
	ReportThreshold: number,
	ReportHard: number,
	ReportDelay: number,
	PlausibilityThreshold: number,
	PlausibilityHard: number,
	PlausibilityDelay: number,
	CorrectionCooldown: number,
	}
	self:assertInitialized()

	local reportThreshold = self.CLIENT_REPORT_DESYNC_THRESHOLD
	local reportHard = self.CLIENT_REPORT_HARD_DESYNC
	local reportDelay = self.CLIENT_REPORT_SNAP_DELAY

	local plausibilityThreshold = self.POSITION_DESYNC_THRESHOLD
	local plausibilityHard = self.HARD_DESYNC_DISTANCE
	local plausibilityDelay = self.POSITION_DESYNC_SNAP_DELAY

	local correctionCooldown = self.BASE_CORRECTION_COOLDOWN

	local guid = char:GetAttribute("NPC_GUID") or char.Name
	local states = StateManager.GetAllStates()[guid] or {}

	local function hasState(name: string): boolean
		local s = states[name]
		return s ~= nil and s.Value ~= nil and s.Value ~= false
	end

	local activeOverride = self.MovementOverrides[player]
	if activeOverride then
		reportThreshold += 6; reportHard += 10; reportDelay += 0.2
		plausibilityThreshold += 8; plausibilityHard += 12; plausibilityDelay += 0.25
		correctionCooldown += 0.1
	end

	if hasState("Dashing") then
		reportThreshold += 16; reportHard += 20; reportDelay += 0.4
		plausibilityThreshold += 18; plausibilityHard += 22; plausibilityDelay += 0.45
		correctionCooldown += 0.12
	end

	if hasState("Vaulting") or hasState("WallRunning") or hasState("Sliding") then
		reportThreshold += 10; reportHard += 12; reportDelay += 0.25
		plausibilityThreshold += 12; plausibilityHard += 14; plausibilityDelay += 0.28
	end

	if hasState("Climbing") then
		reportThreshold += 10; reportHard += 14; reportDelay += 0.25
		plausibilityThreshold += 12; plausibilityHard += 16; plausibilityDelay += 0.28
	end

	local rtt = self.LastRTT[player] or 0
	local jitter = self.RTTJitter[player] or 0
	local inGrace = os.clock() <= (self.RTTGraceUntil[player] or 0)

	local pingSlack = math.clamp(rtt * 20, 0, 8)
	local jitterSlack = math.clamp(jitter * 24, 0, 6)

	reportThreshold += pingSlack + jitterSlack
	reportHard += pingSlack + jitterSlack
	plausibilityThreshold += pingSlack + jitterSlack
	plausibilityHard += pingSlack + jitterSlack

	if inGrace then
		reportThreshold += 4; reportHard += 4; reportDelay += 0.25
		plausibilityThreshold += 5; plausibilityHard += 5; plausibilityDelay += 0.25
		correctionCooldown += 0.2
	end

	return {
		ReportThreshold = reportThreshold,
		ReportHard = reportHard,
		ReportDelay = reportDelay,
		PlausibilityThreshold = plausibilityThreshold,
		PlausibilityHard = plausibilityHard,
		PlausibilityDelay = plausibilityDelay,
		CorrectionCooldown = correctionCooldown,
	}
end

function ServerNetworkService:IsInCorrectionGrace(player: Player, hum: Humanoid, isDoingMovementState: boolean): boolean
	self:assertInitialized()

	local now = os.clock()
	local climbingNow = hum:GetState() == Enum.HumanoidStateType.Climbing

	if climbingNow then
		self.ClimbGraceUntil[player] = now + self.CLIMB_EXIT_GRACE
		local root = hum.Parent and hum.Parent:FindFirstChild("HumanoidRootPart")
		if root and playerJumpData[player] then
			playerJumpData[player].lastGroundY = root.Position.Y
		end
		return true
	end

	if isDoingMovementState then return false end
	return now <= (self.ClimbGraceUntil[player] or 0)
end

function ServerNetworkService:UpdateMovementStartGrace(player: Player, root: BasePart)
	self:assertInitialized()

	local now = os.clock()
	local currentOverride = self.MovementOverrides[player]
	local currentOverrideName = currentOverride and currentOverride.Name or nil

	local horizontalVel = Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z).Magnitude
	local hasMoveInput = (self.CurrentInputs[player] or Vector3.zero).Magnitude > 0.01
	local isMovingNow = hasMoveInput or horizontalVel > 1.25

	if currentOverrideName ~= self.LastOverrideName[player] then
		self.LastOverrideName[player] = currentOverrideName
		if currentOverrideName ~= nil then
			self.MovementStartGraceUntil[player] = now + self.MovementStartGrace
		end
	end

	local wasMoving = self.WasMovingLastTick[player] == true
	local lastMovingAt = self.LastMovingAt[player] or now

	if isMovingNow then
		if not wasMoving and (now - lastMovingAt) >= self.IDLE_RESET_TIME then
			self.MovementStartGraceUntil[player] = math.max(
				self.MovementStartGraceUntil[player] or 0,
				now + self.MovementStartGrace
			)
		end
		self.LastMovingAt[player] = now
	else
		if wasMoving then self.LastMovingAt[player] = now end
	end

	self.WasMovingLastTick[player] = isMovingNow
end

function ServerNetworkService:IsInMovementStartGrace(player: Player): boolean
	self:assertInitialized()
	return os.clock() <= (self.MovementStartGraceUntil[player] or 0)
end

function ServerNetworkService:MakeLocomotionState()
	return {
		lastLocomotionState = "Idle",
		lastUpdate = 0,
		lastSentSpeed = 1,
		lastSpeedChangeAt = 0,
		lastSnapshot = nil,
		climbGraceUntil = 0,
		jumpGraceUntil = 0,
		wasGrounded = true,
		currentAnimationId = nil,
		currentAnimationSet = "Default",
		stateStartServerTime = Workspace:GetServerTimeNow(),
	}
end

function ServerNetworkService:IsDefaultLocomotionState(stateName: string): boolean
	return stateName == "Idle"
		or stateName == "Walk"
		or stateName == "Run"
		or stateName == "Jump"
		or stateName == "Fall"
		or stateName == "Climb"
end

function ServerNetworkService:GetLocomotionTrackId(stateName: string, userId: number): string
	local prefixes = {
		Idle = "ServerIdle_",
		Walk = "ServerWalk_",
		Run = "ServerRun_",
		Jump = "ServerJump_",
		Fall = "ServerFall_",
		Climb = "ServerClimb_",
	}
	return prefixes[stateName] .. tostring(userId)
end

function ServerNetworkService:GetLocomotionPlaybackSpeed(stateName: string, info): number
	if stateName == "Walk" or stateName == "Run" then
		return math.clamp(info.horizontalSpeed / 14.5, 0.1, 3)
	elseif stateName == "Climb" then
		local climbSpeed = math.abs(info.verticalSpeed) / 12
		if climbSpeed < 0.05 then return 0 end
		return math.clamp(climbSpeed, 0, 3)
	end
	return 1
end

function ServerNetworkService:ResolveLocomotionAnimation(player: Player, stateName: string): (string, string)
	local character = player.Character
	if not character then return "", "Default" end
	local animId = AnimationSetHelper:Resolve(character, stateName)
	return animId, "StackedSet"
end

function ServerNetworkService:GetPreservedTrackTime(locoState, now: number): number
	local speed = locoState.lastSentSpeed
	if speed <= 0 then return 0 end
	local elapsed = now - locoState.stateStartServerTime
	if elapsed <= 0 then return 0 end
	return elapsed * speed
end

function ServerNetworkService:GetStartTimeForPreservedPosition(trackTime: number, speed: number, now: number): number
	if speed <= 0 then return now end
	return now - (trackTime / speed)
end

function ServerNetworkService:IsServerOwnedLocomotionTrack(trackId: any): boolean
	if typeof(trackId) ~= "string" then return false end
	for prefix in pairs(SERVER_OWNED_LOCOMOTION_TRACK_PREFIXES) do
		if string.sub(trackId, 1, #prefix) == prefix then return true end
	end
	return false
end

function ServerNetworkService:SwapLocomotionState(player: Player, stateName: string, animationId: string?, speed: number?)
	self:assertInitialized()
	self:BroadcastServerAnimation(player, "Swap", stateName, animationId, speed, Workspace:GetServerTimeNow())
end

function ServerNetworkService:BroadcastServerAnimation(
	player: Player,
	action: "Play" | "Stop" | "SpeedChange" | "Completed",
	stateName: string,
	animationId: string?,
	speed: number?,
	startServerTime: number?
)
	self:assertInitialized()

	local character = player.Character
	if not character or not character.Parent then return end

	local loopedMap = { Idle=true, Walk=true, Run=true, Jump=false, Fall=true, Climb=true }
	local priorityMap = { Idle=Enum.AnimationPriority.Core, Walk=Enum.AnimationPriority.Core,
		Run=Enum.AnimationPriority.Core, Jump=Enum.AnimationPriority.Core,
		Fall=Enum.AnimationPriority.Core, Climb=Enum.AnimationPriority.Core }

	local trackId = self:GetLocomotionTrackId(stateName, player.UserId)
	local userId = tostring(player.UserId)
	local actionType = "Anim_" .. trackId

	local outgoing = {
		Action = NetEnums.Action[action] or action,
		AnimationId = animationId and string.gsub(animationId, "rbxassetid://", "") or nil,
		TrackId = trackId,
		Character = character,
		OwnerId = userId,
		ActionId = actionType .. "_" .. tostring(self.CurrentTick),
		AnimationType = "ServerLocomotion",
		StartServerTime = startServerTime or Workspace:GetServerTimeNow(),
		Speed = speed,
		BaseSpeed = speed,
		Looped = loopedMap[stateName],
		Priority = priorityMap[stateName],
		TransitionTime = 0.1,
	}

	self.PersistentActions[userId] = self.PersistentActions[userId] or {}
	local existingEntry = self.PersistentActions[userId][actionType]
	local existingAnim = existingEntry and existingEntry.Animation or nil
	local usedPersistentVisualUpdate = false

	if action == "Play" then
		local duration = outgoing.Looped and -1 or 10
		local entry = {
			FX = nil,
			Animation = outgoing,
			OwnerId = userId,
			StartTick = self.CurrentTick,
			StartTime = Workspace:GetServerTimeNow(),
			Duration = duration,
		}
		self.PersistentActions[userId][actionType] = entry
		self:FireVisualStateToObservers(player, actionType, entry)
		usedPersistentVisualUpdate = true

	elseif action == "Swap" then
		local entry = self.PersistentActions[userId][actionType]
		local oldAnim = entry and entry.Animation

		if entry and oldAnim then
			oldAnim.AnimationId = outgoing.AnimationId or oldAnim.AnimationId
			oldAnim.Priority = outgoing.Priority or oldAnim.Priority
			oldAnim.Looped = outgoing.Looped
			oldAnim.Action = "Play"
			oldAnim.StartServerTime = Workspace:GetServerTimeNow()
			oldAnim.Speed = outgoing.Speed or 1
			oldAnim.BaseSpeed = outgoing.Speed or 1

			self:FireVisualStateToObservers(player, actionType, entry, {
				Swap = true,
			})
			usedPersistentVisualUpdate = true
			outgoing = oldAnim
		else
			self.remotes.AnimationBroadcast:FireAllClients(outgoing, player)
		end

	elseif action == "SpeedChange" then
		if existingEntry and existingAnim then
			existingAnim.Action = outgoing.Action
			existingAnim.Speed = outgoing.Speed or existingAnim.Speed
			existingAnim.BaseSpeed = outgoing.BaseSpeed or existingAnim.BaseSpeed
			existingAnim.StartServerTime = outgoing.StartServerTime or existingAnim.StartServerTime
			existingEntry.StartTick = self.CurrentTick
			existingEntry.StartTime = Workspace:GetServerTimeNow()

			self:FireVisualStateToObservers(player, actionType, existingEntry)
			usedPersistentVisualUpdate = true
			outgoing = existingAnim
		end

	elseif action == "Stop" or action == "Completed" then
		self:RemovePersistentAction(player, actionType)
	end

	if usedPersistentVisualUpdate then
		return
	end

	for _, otherPlayer in ipairs(Players:GetPlayers()) do
		if otherPlayer ~= player then
			self.remotes.AnimationBroadcast:FireClient(otherPlayer, outgoing, player)
		end
	end
end

function ServerNetworkService:StopLocomotionState(player: Player, stateName: string)
	self:BroadcastServerAnimation(player, "Stop", stateName, nil, nil, Workspace:GetServerTimeNow())
end

function ServerNetworkService:StopAllLocomotionStates(player: Player)
	self:StopLocomotionState(player, "Idle")
	self:StopLocomotionState(player, "Walk")
	self:StopLocomotionState(player, "Run")
	self:StopLocomotionState(player, "Jump")
	self:StopLocomotionState(player, "Fall")
	self:StopLocomotionState(player, "Climb")
end

function ServerNetworkService:PlayResolvedLocomotionState(player: Player, locoState, stateName: string, info, now: number, preservedTrackTime: number?)
	local animId, setName = self:ResolveLocomotionAnimation(player, stateName)
	if not animId then return end

	local playbackSpeed = self:GetLocomotionPlaybackSpeed(stateName, info)
	local startTime = now

	if preservedTrackTime and preservedTrackTime > 0 then
		startTime = self:GetStartTimeForPreservedPosition(preservedTrackTime, playbackSpeed, now)
	elseif stateName ~= "Idle" then
		startTime = now - (self.LocomotionStartBackdateSeconds or 0)
	end

	self:BroadcastServerAnimation(player, "Play", stateName, animId, playbackSpeed, startTime)

	locoState.currentAnimationId = animId
	locoState.currentAnimationSet = setName
	locoState.lastSentSpeed = playbackSpeed
	locoState.lastSpeedChangeAt = now
	locoState.stateStartServerTime = startTime
end

function ServerNetworkService:SpeedChangeLocomotionState(player: Player, locoState, stateName: string, info, now: number)
	local animId, setName = self:ResolveLocomotionAnimation(player, stateName)
	if not animId then return end

	local oldTrackTime = self:GetPreservedTrackTime(locoState, now)
	local newSpeed = self:GetLocomotionPlaybackSpeed(stateName, info)
	local newStartTime = self:GetStartTimeForPreservedPosition(oldTrackTime, newSpeed, now)

	self:BroadcastServerAnimation(player, "SpeedChange", stateName, animId, newSpeed, newStartTime)

	locoState.currentAnimationId = animId
	locoState.currentAnimationSet = setName
	locoState.lastSentSpeed = newSpeed
	locoState.lastSpeedChangeAt = now
	locoState.stateStartServerTime = newStartTime
end

function ServerNetworkService:RefreshCurrentLocomotionAnimation(player: Player, locoState, info, now: number)
	local currentStateName = locoState.lastLocomotionState
	if not self:IsDefaultLocomotionState(currentStateName) then return end
	local preservedTrackTime = self:GetPreservedTrackTime(locoState, now)
	self:StopLocomotionState(player, currentStateName)
	self:PlayResolvedLocomotionState(player, locoState, currentStateName, info, now, preservedTrackTime)
end

function ServerNetworkService:ResolveReplicatedLocomotionState(player: Player, locoState, info, now: number): string
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if not humanoid then return "Idle" end

	local rawState = humanoid:GetState()
	local wasGrounded = locoState.wasGrounded
	local isGrounded = info.isGrounded

	if rawState == Enum.HumanoidStateType.Climbing then
		locoState.climbGraceUntil = now + self.LocomotionClimbGraceTime
		locoState.wasGrounded = isGrounded
		return "Climb"
	end

	if now <= locoState.climbGraceUntil then
		locoState.wasGrounded = isGrounded
		return "Climb"
	end

	if isGrounded then
		locoState.jumpGraceUntil = 0
		locoState.wasGrounded = true
		if info.isRunning then return "Run"
		elseif info.isWalking then return "Walk"
		else return "Idle" end
	end

	local justLeftGround = wasGrounded and not isGrounded
	if justLeftGround then
		locoState.jumpGraceUntil = now + self.LocomotionJumpToFallMinTime
		locoState.wasGrounded = false
		return "Jump"
	end

	if now <= locoState.jumpGraceUntil then
		locoState.wasGrounded = false
		return "Jump"
	end

	locoState.wasGrounded = false
	return "Fall"
end

function ServerNetworkService:UpdateLocomotionReplication(player: Player)
	self:assertInitialized()

	local locoState = self.LocomotionState[player]
	if not locoState then return end

	local now = Workspace:GetServerTimeNow()
	if (now - locoState.lastUpdate) < self.LocomotionUpdateRate then return end
	locoState.lastUpdate = now

	local character = player.Character
	if not character or not character.Parent then
		if self:IsDefaultLocomotionState(locoState.lastLocomotionState) then
			self:StopAllLocomotionStates(player)
		end
		locoState.lastLocomotionState = "Idle"
		locoState.lastSnapshot = nil
		locoState.currentAnimationId = nil
		return
	end

	if self.LocomotionValidator and self.LocomotionValidator:isCharacterMovementBlocked(character) then
		if self:IsDefaultLocomotionState(locoState.lastLocomotionState) then
			self:StopAllLocomotionStates(player)
		end
		locoState.lastLocomotionState = "Idle"
		locoState.lastSnapshot = nil
		locoState.currentAnimationId = nil
		return
	end

	if not self.LocomotionValidator then return end

	local info, snapshot = self.LocomotionValidator:getStateInfo(character, now, locoState.lastLocomotionState)

	if locoState.lastSnapshot then
		local result = self.LocomotionValidator:validate(locoState.lastSnapshot, snapshot)
		if not result.ok and result.score >= 4 then
			if self:IsDefaultLocomotionState(locoState.lastLocomotionState) then
				self:StopAllLocomotionStates(player)
			end
			locoState.lastLocomotionState = "Idle"
			locoState.lastSnapshot = snapshot
			locoState.currentAnimationId = nil
			return
		end
	end

	locoState.lastSnapshot = snapshot

	local newState = self:ResolveReplicatedLocomotionState(player, locoState, info, now)
	local oldState = locoState.lastLocomotionState

	if newState ~= oldState then
		if self:IsDefaultLocomotionState(oldState) then
			self:StopLocomotionState(player, oldState)
		end
		if self:IsDefaultLocomotionState(newState) then
			self:PlayResolvedLocomotionState(player, locoState, newState, info, now, nil)
		end
		locoState.lastLocomotionState = newState
	else
		local resolvedAnimId, resolvedSetName = self:ResolveLocomotionAnimation(player, newState)

		if self:IsDefaultLocomotionState(newState) and resolvedAnimId and (
			resolvedAnimId ~= locoState.currentAnimationId
				or resolvedSetName ~= locoState.currentAnimationSet
			) then
			self:RefreshCurrentLocomotionAnimation(player, locoState, info, now)
		elseif newState == "Walk" or newState == "Run" or newState == "Climb" then
			local newSpeed = self:GetLocomotionPlaybackSpeed(newState, info)
			local canSendSpeedChange = (now - (locoState.lastSpeedChangeAt or 0)) >= (self.LocomotionSpeedChangeMinInterval or 0)
			if canSendSpeedChange and math.abs(newSpeed - locoState.lastSentSpeed) > self.LocomotionSpeedEpsilon then
				self:SpeedChangeLocomotionState(player, locoState, newState, info, now)
			end
		end
	end
end

function ServerNetworkService:OnPlayerAdded(player: Player)
	self:assertInitialized()
	self:_ensureBootTables()

	if self.StateBuffers[player] then
		return
	end

	self.StateBuffers[player] = {}
	self.CurrentInputs[player] = Vector3.zero
	self.LastInputSeq[player] = 0
	self.DistanceDebt[player] = 0
	self.LastRTT[player] = 0.05
	self.RawRTT[player] = 0.05
	self.RTTJitter[player] = 0
	self.RTTGraceUntil[player] = 0
	self.ClientOffsets[player] = 0
	self.PlayersReady[player] = false
	self.ValidationReady[player] = false
	self.ValidationGraceUntil[player] = 0
	self.CharacterRevision[player] = 0
	self.LastProcessedRevision[player] = 0
	self.LastPlausibilityTick[player] = self.CurrentTick
	self.LastApprovedTick[player] = self.CurrentTick
	self.LastApprovedCFrame[player] = CFrame.identity
	self.DesyncBeganAtTick[player] = nil
	self.LastCorrectionSentAt[player] = 0
	self.LastClientReportedCFrame[player] = CFrame.identity
	self.LastClientReportTick[player] = self.CurrentTick
	self.ClientReportDesyncBeganAtTick[player] = nil
	self.ClimbGraceUntil[player] = 0
	self.MovementStartGraceUntil[player] = 0
	self.LastMovingAt[player] = os.clock()
	self.WasMovingLastTick[player] = false
	self.LastOverrideName[player] = nil
	self.LocomotionState[player] = self:MakeLocomotionState()
	self.AnimationSetDebounce[player] = 0

	playerJumpData[player] = {
		lastGroundTime = os.clock(),
		lastGroundY = 0,
		InAir = false,
	}

	player.CharacterAdded:Connect(function(char)
		local root = char:WaitForChild("HumanoidRootPart", 5) :: BasePart
		local hum = char:WaitForChild("Humanoid", 5) :: Humanoid
		if not root or not hum then
			return
		end

		root:SetNetworkOwner(player)
		root.AssemblyAngularVelocity = Vector3.zero
		hum.AutoRotate = true
		self:SuppressServerAnimator(char)

		local tick = self.CurrentTick
		self.LastApprovedCFrame[player] = root.CFrame
		self.LastApprovedTick[player] = tick
		self.DesyncBeganAtTick[player] = nil
		self.LastPlausibilityTick[player] = tick
		self.LastCorrectionSentAt[player] = 0
		self.LastClientReportedCFrame[player] = root.CFrame
		self.LastClientReportTick[player] = tick
		self.ClientReportDesyncBeganAtTick[player] = nil
		self.ClimbGraceUntil[player] = 0
		self.MovementStartGraceUntil[player] = os.clock() + self.MovementStartGrace
		self.LastMovingAt[player] = os.clock()
		self.WasMovingLastTick[player] = false
		self.LastOverrideName[player] = nil
		self.ValidationReady[player] = false
		self.ValidationGraceUntil[player] = os.clock() + self.SpawnValidationGrace
		self.LocomotionState[player] = self:MakeLocomotionState()

		SnapshotHistory.Clear(player)

		hum.StateChanged:Connect(function(_, new)
			if not root or not root.Parent then
				return
			end

			local isSupported =
				new == Enum.HumanoidStateType.Running
				or new == Enum.HumanoidStateType.Landed
				or new == Enum.HumanoidStateType.Climbing
				or new == Enum.HumanoidStateType.PlatformStanding

			if isSupported then
				local d = playerJumpData[player]
				if d then
					d.lastGroundTime = os.clock()
					d.lastGroundY = root.Position.Y
					d.InAir = false
				end
			end
		end)
	end)
end

function ServerNetworkService:OnPlayerRemoving(player: Player)
	self:assertInitialized()

	SnapshotHistory.Clear(player)

	local userId = tostring(player.UserId)
	local stateBuffer = self.StateBuffers[player]
	local lastTick = self.CurrentTick
	if stateBuffer and stateBuffer[lastTick] then
		self:SavePlayerPosition(player, stateBuffer[lastTick].cframe.Position)
	end

	self.StateBuffers[player] = nil
	self.CurrentInputs[player] = nil
	self.PresentationIntent[player] = nil
	self.DistanceDebt[player] = nil
	self.MovementOverrides[player] = nil
	self.LastRTT[player] = nil
	self.RawRTT[player] = nil
	self.RTTJitter[player] = nil
	self.RTTGraceUntil[player] = nil
	self.ClientOffsets[player] = nil
	self.PlayersReady[player] = nil
	self.ValidationReady[player] = nil
	self.ValidationGraceUntil[player] = nil
	self.PersistentActions[userId] = nil
	self.CharacterRevision[player] = nil
	self.LastProcessedRevision[player] = nil
	self.LastApprovedCFrame[player] = nil
	self.LastApprovedTick[player] = nil
	self.DesyncBeganAtTick[player] = nil
	self.LastPlausibilityTick[player] = nil
	self.LastCorrectionSentAt[player] = nil
	self.LastClientReportedCFrame[player] = nil
	self.LastClientReportTick[player] = nil
	self.ClientReportDesyncBeganAtTick[player] = nil
	self.ClimbGraceUntil[player] = nil
	self.MovementStartGraceUntil[player] = nil
	self.LastMovingAt[player] = nil
	self.WasMovingLastTick[player] = nil
	self.LastOverrideName[player] = nil
	self.LocomotionState[player] = nil
	self.AnimationSetDebounce[player] = nil
	playerJumpData[player] = nil
end

function ServerNetworkService:SetPlayerRagdollState(player: Player, active: boolean, impulseVelocity: Vector3?)
	self:assertInitialized()
	local character = player.Character
	if not character then return end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?

	if active then
		self:AddPersistentAction(player, "RagdollState", {
			FXName = "ApplyRagdollPhysics",
			VelocityImpulse = impulseVelocity or Vector3.zero,
		}, nil, -1)
		if humanoid then
			humanoid.PlatformStand = true
			humanoid.AutoRotate = false
		end
		if rootPart and not rootPart:IsGrounded() then
			pcall(function() rootPart:SetNetworkOwner(player) end)
		end
	else
		self:RemovePersistentAction(player, "RagdollState")
		if humanoid then
			humanoid.PlatformStand = false
			humanoid.AutoRotate = true
		end
		if rootPart then
			pcall(function() rootPart:SetNetworkOwnershipAuto() end)
		end
	end
end

function ServerNetworkService:HandleClientInput(player, actionType, payload)
	self:assertInitialized()
	if typeof(payload) ~= "table" then return end

	if payload.tick then
		local offset = self.CurrentTick - payload.tick
		if offset >= 0 then
			self.ClientOffsets[player] = offset
		end
	end

	if actionType == "READY" then
		self.PlayersReady[player] = true
		self.remotes.ServerToClients:FireClient(player, "InitialVisualSync", {
			Manifest = self.PersistentActions,
		})

		for userId, actions in pairs(self.PersistentActions) do
			local originalPlayer = Players:GetPlayerByUserId(tonumber(userId))
			if originalPlayer then
				for actionId, actionData in pairs(actions) do
					if string.sub(actionId, 1, 5) == "Anim_" and actionData.Animation then
						local animData = {}
						for k, v in pairs(actionData.Animation) do animData[k] = v end
						animData.Character = originalPlayer.Character
						self.remotes.AnimationBroadcast:FireClient(player, animData, originalPlayer)
					end
				end
			end
		end
		self:SendCombatConfig(player)
		return
	end

	local revision = payload.revision or 0
	if revision ~= (self.CharacterRevision[player] or 0) then return end

	if actionType == "MOVE" then
		self:UpdateRTT(player, payload.sendTime or 0, payload.serverTime, payload.clientRTT or payload.ClientRTT)
		self.LastInputSeq[player] = math.max(self.LastInputSeq[player] or 0, payload.seq or 0)

		local moveDir = payload.moveDir
		if typeof(moveDir) == "Vector3" then
			if moveDir.Magnitude > 1 then moveDir = moveDir.Unit end
			self.CurrentInputs[player] = Vector3.new(moveDir.X, 0, moveDir.Z)
		else
			self.CurrentInputs[player] = Vector3.zero
		end
		if typeof(payload.movementMode) == "string" then
			local intent = self.PresentationIntent[player] or {}
			intent.movementMode = payload.movementMode
			intent.locomotionAnimation = if typeof(payload.locomotionAnimation) == "table" then payload.locomotionAnimation else nil
			intent.seq = payload.seq or 0
			intent.tick = payload.tick or self.CurrentTick
			intent.receivedAt = Workspace:GetServerTimeNow()
			self.PresentationIntent[player] = intent
		end

	elseif actionType == "CFRAME" then
		self:UpdateRTT(player, payload.sendTime or 0, payload.serverTime, payload.clientRTT or payload.ClientRTT)

		local reported = payload.cframe
		if typeof(reported) == "CFrame" then
			self.LastClientReportedCFrame[player] = reported
			self.LastClientReportTick[player] = payload.tick and math.min(payload.tick, self.CurrentTick)
				or self.CurrentTick
		end
		if typeof(payload.movementMode) == "string" then
			local intent = self.PresentationIntent[player] or {}
			intent.movementMode = payload.movementMode
			intent.locomotionAnimation = if typeof(payload.locomotionAnimation) == "table" then payload.locomotionAnimation else nil
			intent.seq = payload.seq or 0
			intent.tick = payload.tick or self.CurrentTick
			intent.receivedAt = Workspace:GetServerTimeNow()
			if typeof(payload.cframe) == "CFrame" then
				intent.cframe = payload.cframe
				intent.cframeReceivedAt = intent.receivedAt
			end
			if typeof(payload.velocity) == "Vector3" then
				intent.velocity = payload.velocity
			end
			self.PresentationIntent[player] = intent
		end
	end
end

function ServerNetworkService:CleanupExpiredStates()
	self:assertInitialized()

	local tick = self.CurrentTick
	local now = Workspace:GetServerTimeNow()
	local allStates = StateManager.GetAllStates()

	for guid, states in pairs(allStates) do
		for stateName, stateObj in pairs(states) do
			if stateObj.EndTick and tick >= stateObj.EndTick then
				StateManager:AddState(guid, stateName, nil)
			end
		end
	end

	for userId, actions in pairs(self.PersistentActions) do
		local owner = Players:GetPlayerByUserId(tonumber(userId))
		if owner then
			for actionType, actionObj in pairs(actions) do
				if actionObj.Duration ~= -1 and (now - actionObj.StartTime) >= actionObj.Duration then
					self:RemovePersistentAction(owner, actionType)
				end
			end
		end
	end
end

function ServerNetworkService:SimulateTick()
	self:assertInitialized()
	if self._isRewinding then
		return
	end

	self.CurrentTick += 1
	local tick = self.CurrentTick
	local serverTime = Workspace:GetServerTimeNow()
	local playersThisTick: {[string]: PlayerUnifiedSnapshot} = {}

	self:CleanupExpiredStates()

	for _, player in ipairs(Players:GetPlayers()) do
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		local hum = char and char:FindFirstChildOfClass("Humanoid") :: Humanoid?

		if not root or not hum then
			continue
		end

		if root.Position.Y <= self.VOIDY then
			self:HandleVoidDeath(player)
			continue
		end

		local stateBuffer = self.StateBuffers[player]
		if not stateBuffer then
			continue
		end

		local userId = tostring(player.UserId)
		local guid = char:GetAttribute("NPC_GUID") or char.Name
		local allServerStates = StateManager.GetAllStates()[guid] or {}
		local isAirborneNow = hum.FloorMaterial == Enum.Material.Air
		local revision = self.CharacterRevision[player] or 0

		if self:IsValidationSuppressed(player) then
			self.LastApprovedCFrame[player] = root.CFrame
			self.LastApprovedTick[player] = tick
			self.ClientReportDesyncBeganAtTick[player] = nil
			self.DesyncBeganAtTick[player] = nil

			stateBuffer[tick] = {
				cframe = root.CFrame,
				serverHistory = {},
				authSpeed = hum.WalkSpeed,
				InAir = isAirborneNow,
				revision = revision,
				tick = tick,
			}
			stateBuffer[tick - 300] = nil

			SnapshotHistory.Capture(
				player,
				root,
				hum,
				allServerStates,
				tick,
				hum.WalkSpeed,
				revision,
				self.PersistentActions[userId]
			)

			playersThisTick[userId] = self:BuildPlayerUnifiedSnapshot(
				player,
				root,
				hum,
				allServerStates,
				tick,
				serverTime,
				hum.WalkSpeed,
				isAirborneNow
			)

			self:UpdateLocomotionReplication(player)

			if self.PlayersReady[player] then
				self.remotes.ServerToClients:FireClient(player, "StateUpdate", {
					tick = tick,
					sendTime = os.clock(),
					cframe = root.CFrame,
					lastSeq = self.LastInputSeq[player] or 0,
					revision = revision,
					serverStatuses = {
						Tags = {},
						AuthoritativeSpeed = hum.WalkSpeed,
						InAir = isAirborneNow,
					},
				})
			end

			continue
		end

		local lastGoodState = stateBuffer[tick - 1]
		if not lastGoodState then
			local seededState = {
				cframe = root.CFrame,
				serverHistory = {},
				authSpeed = hum.WalkSpeed,
				InAir = isAirborneNow,
				revision = revision,
				tick = tick,
			}

			stateBuffer[tick] = seededState
			stateBuffer[tick - 300] = nil

			SnapshotHistory.Capture(
				player,
				root,
				hum,
				allServerStates,
				tick,
				hum.WalkSpeed,
				revision,
				self.PersistentActions[userId]
			)

			playersThisTick[userId] = self:BuildPlayerUnifiedSnapshot(
				player,
				root,
				hum,
				allServerStates,
				tick,
				serverTime,
				hum.WalkSpeed,
				isAirborneNow
			)

			self.LastApprovedCFrame[player] = root.CFrame
			self.LastApprovedTick[player] = tick
			self.ClientReportDesyncBeganAtTick[player] = nil
			self.DesyncBeganAtTick[player] = nil

			self:UpdateLocomotionReplication(player)

			if self.PlayersReady[player] then
				self.remotes.ServerToClients:FireClient(player, "StateUpdate", {
					tick = tick,
					sendTime = os.clock(),
					cframe = root.CFrame,
					lastSeq = self.LastInputSeq[player] or 0,
					revision = revision,
					serverStatuses = {
						Tags = {},
						AuthoritativeSpeed = hum.WalkSpeed,
						InAir = isAirborneNow,
					},
				})
			end

			continue
		end

		local isAirborne = hum.FloorMaterial == Enum.Material.Air
		local isClimbing = hum:GetState() == Enum.HumanoidStateType.Climbing
		local isRagdolled = StateManager:GetServerState(guid, "Ragdoll") ~= nil

		local jumpData = playerJumpData[player]
		if jumpData then
			jumpData.InAir = isAirborne
		end

		local serverHistory = {}
		local clientVisibleTags = {}
		local isDoingMovementState = false
		-- Precompute the unified-snapshot state clone here too, in the same pass over
		-- allServerStates, instead of letting BuildPlayerUnifiedSnapshot walk it again
		-- below -- this was a full second O(states) traversal per player per tick.
		local unifiedCustomStates = {}
		local unifiedStates = {}

		for stateName, stateObj in pairs(allServerStates) do
			serverHistory[stateName] = { Value = stateObj.Value }
			if stateObj.Public then
				table.insert(clientVisibleTags, stateName)
			end
			if MOVEMENT_STATES[stateName] and stateObj.Value then
				isDoingMovementState = true
			end
			unifiedCustomStates[stateName] = stateObj.Value ~= nil and stateObj.Value ~= false
			unifiedStates[stateName] = cloneStateRecord(stateObj)
		end

		local isStunned = StateManager:GetServerState(guid, "Stunned")
		local baseSpeed = SpeedService:GetLiveMath(char)
		local serverTruthSpeed = baseSpeed

		if isStunned and not isDoingMovementState then
			serverTruthSpeed = math.max(2, baseSpeed * 0.55)
		end

		if math.abs(hum.WalkSpeed - serverTruthSpeed) > 0.1 then
			self:ReconcileClientSpeed(player, serverTruthSpeed)
		end

		local activeOverride = self.MovementOverrides[player]
		if activeOverride then
			local success = activeOverride.Fn(self.TICK_DT, {
				Position = root.Position,
				Velocity = root.AssemblyLinearVelocity,
			})
			if success then
				self.DistanceDebt[player] = math.max(0, (self.DistanceDebt[player] or 0) - 1.5)
			end
		elseif not (isClimbing or isRagdolled or isDoingMovementState) then
			ValidateJump(player, root)
		end

		self:UpdateMovementStartGrace(player, root)

		local now = os.clock()
		local profile = self:GetMovementValidationProfile(player, char)
		local inCorrectionGrace = self:IsInCorrectionGrace(player, hum, isDoingMovementState)
		local inMovementStartGrace = self:IsInMovementStartGrace(player)
		local override = self:GetOverrideFlags(player)
		local suppressGenericCorrection =
			inCorrectionGrace
			or inMovementStartGrace
			or (override and override.SuppressCorrection == true)

		if suppressGenericCorrection then
			self.ClientReportDesyncBeganAtTick[player] = nil
			self.DesyncBeganAtTick[player] = nil

			if override and override.RefreshApprovedPosition then
				self.LastApprovedCFrame[player] = root.CFrame
				self.LastApprovedTick[player] = tick
			else
				self.LastApprovedCFrame[player] = self:GetApprovedClimbCFrame(player, root.CFrame)
				self.LastApprovedTick[player] = tick
			end
		else
			local reportDrift = self:GetClientReportDrift(player, root.CFrame)

			if reportDrift >= profile.ReportHard then
				local sinceLastCorrection = now - (self.LastCorrectionSentAt[player] or 0)
				if sinceLastCorrection >= profile.CorrectionCooldown then
					self:SendCorrection(player, root.CFrame, "client_report_hard_desync")
				end
				self.ClientReportDesyncBeganAtTick[player] = nil

			elseif reportDrift >= profile.ReportThreshold then
				local beganTick = self.ClientReportDesyncBeganAtTick[player]
				if not beganTick then
					self.ClientReportDesyncBeganAtTick[player] = tick
				else
					local delayTicks = math.ceil(profile.ReportDelay * self.TICK_RATE)
					if (tick - beganTick) >= delayTicks then
						local sinceLastCorrection = now - (self.LastCorrectionSentAt[player] or 0)
						if sinceLastCorrection >= profile.CorrectionCooldown then
							self:SendCorrection(player, root.CFrame, "client_report_timeout")
						end
						self.ClientReportDesyncBeganAtTick[player] = nil
					end
				end
			else
				self.ClientReportDesyncBeganAtTick[player] = nil
			end
		end

		local ticksSinceCheck = tick - (self.LastPlausibilityTick[player] or tick)
		if ticksSinceCheck >= self.PlausibilityIntervalTicks then
			if suppressGenericCorrection then
				if override and override.RefreshApprovedPosition then
					self.LastApprovedCFrame[player] = root.CFrame
					self.LastApprovedTick[player] = tick
				else
					self.LastApprovedCFrame[player] = self:GetApprovedClimbCFrame(player, root.CFrame)
					self.LastApprovedTick[player] = tick
				end
				self.DesyncBeganAtTick[player] = nil
			else
				local drift = self:GetHorizontalDriftFromApproved(player, root.CFrame)

				if drift >= profile.PlausibilityHard then
					-- Hard desync: restore position AND gameplay state (blocking/parrying/action
					-- locks/etc.) together via the same unified-rollback machinery UnifiedRollback
					-- uses, instead of just snapping position and leaving gameplay state stale.
					-- Falls back to the old position-only reset if no unified snapshot is
					-- available yet for that tick (e.g. the player only just joined).
					local restoreTick = self.LastApprovedTick[player] or (tick - 1)
					local restored = self:RestorePlayerToUnifiedTick(player, restoreTick, true)
					if not restored then
						local approvedSnap = SnapshotHistory.GetAtTick(player, restoreTick)
						local target = (approvedSnap and approvedSnap.cframe)
							or self.LastApprovedCFrame[player]
							or lastGoodState.cframe
						self:HardResetCharacter(player, char, target)
					end
					continue

				elseif drift <= profile.PlausibilityThreshold then
					self.LastApprovedCFrame[player] = root.CFrame
					self.LastApprovedTick[player] = tick
					self.DesyncBeganAtTick[player] = nil
				else
					local beganTick = self.DesyncBeganAtTick[player]
					if not beganTick then
						self.DesyncBeganAtTick[player] = tick
					else
						local delayTicks = math.ceil(profile.PlausibilityDelay * self.TICK_RATE)
						if (tick - beganTick) >= delayTicks then
							local sinceLastCorrection = now - (self.LastCorrectionSentAt[player] or 0)
							local minCooldown = math.max(profile.CorrectionCooldown, 0.35)
							if sinceLastCorrection >= minCooldown then
								local target = self.LastApprovedCFrame[player] or lastGoodState.cframe
								self:SendCorrection(player, target, "desync_timeout")
							end
							self.DesyncBeganAtTick[player] = nil
						end
					end
				end
			end

			self.LastPlausibilityTick[player] = tick
		end

		stateBuffer[tick] = {
			cframe = root.CFrame,
			serverHistory = serverHistory,
			authSpeed = serverTruthSpeed,
			InAir = isAirborne,
			revision = revision,
			tick = tick,
		}
		stateBuffer[tick - 300] = nil

		SnapshotHistory.Capture(
			player,
			root,
			hum,
			allServerStates,
			tick,
			serverTruthSpeed,
			revision,
			self.PersistentActions[userId]
		)

		playersThisTick[userId] = self:BuildPlayerUnifiedSnapshot(
			player,
			root,
			hum,
			allServerStates,
			tick,
			serverTime,
			serverTruthSpeed,
			isAirborne,
			unifiedCustomStates,
			unifiedStates
		)

		if self.DebugVisuals then
			self:DrawDebugPath(lastGoodState.cframe.Position, root.Position, activeOverride ~= nil)
		end

		self:UpdateLocomotionReplication(player)

		if self.PlayersReady[player] then
			self.remotes.ServerToClients:FireClient(player, "StateUpdate", {
				tick = tick,
				sendTime = os.clock(),
				cframe = root.CFrame,
				lastSeq = self.LastInputSeq[player] or 0,
				revision = revision,
				serverStatuses = {
					Tags = clientVisibleTags,
					AuthoritativeSpeed = serverTruthSpeed,
					InAir = isAirborne,
				},
			})
		end
	end

	self:CommitUnifiedState(tick, serverTime, playersThisTick)
end

function ServerNetworkService:ReconcileClientSpeed(player: Player, correctSpeed: number)
	self:assertInitialized()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum then return end

	hum.WalkSpeed = correctSpeed
	self.remotes.ServerToClients:FireClient(player, "ForceSpeedSync", {
		correctSpeed = correctSpeed,
		tick = self.CurrentTick,
		revision = self.CharacterRevision[player] or 0,
	})
end

function ServerNetworkService:SuppressServerAnimator(character: Model)
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end

	local function destroyAnimator(animator: Instance)
		if not animator:IsA("Animator") then
			return
		end

		for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
			pcall(function()
				track:Stop(0)
				track:Destroy()
			end)
		end

		animator:Destroy()
	end

	for _, child in ipairs(humanoid:GetChildren()) do
		destroyAnimator(child)
	end

	humanoid.ChildAdded:Connect(function(child)
		if child:IsA("Animator") then
			task.defer(function()
				if child.Parent == humanoid then
					destroyAnimator(child)
				end
			end)
		end
	end)

	character:SetAttribute("ServerAnimatorSuppressed", true)
end

function ServerNetworkService:IsSpawnProtected(player: Player): boolean
	local character = player.Character
	return character ~= nil and character:GetAttribute("SpawnProtected") == true
end

function ServerNetworkService:IsActionAllowedDuringSpawnProtection(payload: any): boolean
	if typeof(payload) ~= "table" then
		return false
	end

	if payload.Category ~= "Combat" then
		return false
	end

	local action = payload.Action
	return action == "RequestEquip"
		or action == "RequestUnequip"
		or action == "RequestIgnite"
		or action == "RequestDeIgnite"
end

function ServerNetworkService:RouteRequest(player, payload)
	self:assertInitialized()
	if typeof(payload) ~= "table" then return end

	local payloadRevision = payload and payload.Revision
	if payloadRevision ~= nil and payloadRevision ~= (self.CharacterRevision[player] or 0) then return end

	local actionLabel = tostring(payload.Category or "Unknown")
		.. "."
		.. tostring(payload.Action or "Unknown")

	local actionId = self:RecordUnifiedAction(player, {
		category = payload.Category,
		action = payload.Action,
		data = payload.Data,
		clientTick = payload.Tick,
		revision = payload.Revision,
	})

	if self:IsSpawnProtected(player) and not self:IsActionAllowedDuringSpawnProtection(payload) then
		self:RecordUnifiedActionResult(actionId, {
			accepted = false,
			error = "Spawn protection allows movement and equipment only.",
		})
		self:PrintPlayerStateDebug(player, "Action", actionLabel)
		return
	end

	local processor = self._processors and self._processors[payload.Category]
	if processor then
		local ok, err = pcall(function()
			processor:Handle(player, payload.Action, payload.Data, payload.Tick, self, actionId)
		end)

		if ok then
			local actionRecord = self.UnifiedActionIndex[actionId]
			if actionRecord and actionRecord.accepted == nil then
				self:RecordUnifiedActionResult(actionId, {
					accepted = true,
				})
			end
		else
			self:RecordUnifiedActionResult(actionId, {
				accepted = false,
				error = tostring(err),
			})
			self:PrintPlayerStateDebug(player, "Action", actionLabel)
			error(err)
		end
	else
		self:RecordUnifiedActionResult(actionId, {
			accepted = false,
			error = "No processor for category " .. tostring(payload.Category),
		})
	end

	self:PrintPlayerStateDebug(player, "Action", actionLabel)
end

function ServerNetworkService:CompressAnimationData(data)
	local compressed = table.clone(data)
	compressed.Action = NetEnums.Action[data.Action] or data.Action
	if typeof(data.AnimationId) == "string" then
		compressed.AnimationId = string.gsub(data.AnimationId, "rbxassetid://", "")
	end
	return compressed
end

function ServerNetworkService:_ensureBootTables()
	self.StateBuffers = self.StateBuffers or {}
	self.DistanceDebt = self.DistanceDebt or {}
	self.LastInputSeq = self.LastInputSeq or {}
	self.LastRTT = self.LastRTT or {}
	self.RawRTT = self.RawRTT or {}
	self.RTTJitter = self.RTTJitter or {}
	self.RTTGraceUntil = self.RTTGraceUntil or {}
	self.MovementOverrides = self.MovementOverrides or {}
	self.CurrentInputs = self.CurrentInputs or {}
	self.PresentationIntent = self.PresentationIntent or {}
	self.ClientOffsets = self.ClientOffsets or {}
	self.PlayersReady = self.PlayersReady or {}
	self.ValidationReady = self.ValidationReady or {}
	self.ValidationGraceUntil = self.ValidationGraceUntil or {}
	self.PersistentActions = self.PersistentActions or {}
	self.PendingUnifiedActions = self.PendingUnifiedActions or {}
	self.PendingUnifiedAnimations = self.PendingUnifiedAnimations or {}
	self.UnifiedActionIndex = self.UnifiedActionIndex or {}
	self.NextUnifiedActionId = self.NextUnifiedActionId or 0
	self.CharacterRevision = self.CharacterRevision or {}
	self.LastProcessedRevision = self.LastProcessedRevision or {}
	self.LastPlausibilityTick = self.LastPlausibilityTick or {}
	self.LastApprovedTick = self.LastApprovedTick or {}
	self.LastApprovedCFrame = self.LastApprovedCFrame or {}
	self.DesyncBeganAtTick = self.DesyncBeganAtTick or {}
	self.LastCorrectionSentAt = self.LastCorrectionSentAt or {}
	self.LastClientReportedCFrame = self.LastClientReportedCFrame or {}
	self.LastClientReportTick = self.LastClientReportTick or {}
	self.ClientReportDesyncBeganAtTick = self.ClientReportDesyncBeganAtTick or {}
	self.ClimbGraceUntil = self.ClimbGraceUntil or {}
	self.MovementStartGraceUntil = self.MovementStartGraceUntil or {}
	self.LastMovingAt = self.LastMovingAt or {}
	self.WasMovingLastTick = self.WasMovingLastTick or {}
	self.LastOverrideName = self.LastOverrideName or {}
	self.LocomotionState = self.LocomotionState or {}
	self.AnimationSetDebounce = self.AnimationSetDebounce or {}
end

function ServerNetworkService:Init()
	if self._initialized or self._starting then
		return
	end

	self._starting = true
	self:_ensureBootTables()

	StateManager = require(ReplicatedStorage.Shared.state.StateManager)
	self.LocomotionValidator = StateReplication.new()

	self.remotes = {
		ClientToServer = remotes:GetEvent("ClientToServer"),
		ClientToServer_Unreliable = remotes:GetUnreliableEvent("ClientToServer_Unreliable"),
		ServerToClients = remotes:GetEvent("ServerToClients"),
		ActionRequest = remotes:GetEvent("ActionRequest"),
		AnimationBroadcast = remotes:GetEvent("AnimationBroadcast"),
		DefaultFunctions = remotes:GetEvent("DefaultFunctions"),
	}

	self:_loadProcessors()
	PresentationService:Init(self)

	self._initialized = true

	for _, player in ipairs(Players:GetPlayers()) do
		self:OnPlayerAdded(player)
	end

	Players.PlayerAdded:Connect(function(player)
		self:OnPlayerAdded(player)
	end)

	Players.PlayerRemoving:Connect(function(player)
		self:OnPlayerRemoving(player)
	end)

	self.remotes.ClientToServer.OnServerEvent:Connect(function(player, actionType, payload)
		self:HandleClientInput(player, actionType, payload)
	end)

	self.remotes.ClientToServer_Unreliable.OnServerEvent:Connect(function(player, actionType, payload)
		self:HandleClientInput(player, actionType, payload)
	end)

	self.remotes.ActionRequest.OnServerEvent:Connect(function(player, payload)
		if typeof(payload) == "table" then
			self:UpdateRTT(player, payload.SendTime or payload.sendTime or 0, payload.ServerTime or payload.serverTime, payload.ClientRTT or payload.clientRTT)
		end
		self:RouteRequest(player, payload)
	end)

	self.remotes.AnimationBroadcast.OnServerEvent:Connect(function(player, data)
		if typeof(data) ~= "table" then
			return
		end
		if self:IsServerOwnedLocomotionTrack(data.TrackId) then
			return
		end

		local character = player.Character
		if not character or not character.Parent then
			return
		end

		local userId = tostring(player.UserId)
		local actionType = "Anim_" .. tostring(data.TrackId)
		local actionName = if typeof(data.Action) == "string" then data.Action else NetEnums.Action[data.Action]
		if actionName ~= "Play" and actionName ~= "Stop" and actionName ~= "Completed" and actionName ~= "SpeedChange" then
			return
		end

		if actionName == "Play" and not data.AnimationId then
			return
		end

		local actionInt = NetEnums.Action[actionName] or actionName

		local cleanAnimId = data.AnimationId
		if typeof(cleanAnimId) == "string" then
			cleanAnimId = string.gsub(cleanAnimId, "rbxassetid://", "")
		end

		local now = Workspace:GetServerTimeNow()
		local requestedStartTime = tonumber(data.StartServerTime) or tonumber(data.Time)
		local startServerTime = now
		if requestedStartTime then
			startServerTime = math.clamp(requestedStartTime, now - 1.5, now + 0.15)
		end

		local outgoing = {
			Action = actionInt,
			AnimationId = cleanAnimId,
			TrackId = data.TrackId,
			Character = character,
			OwnerId = userId,
			ActionId = data.ActionId or (actionType .. "_" .. tostring(self.CurrentTick)),
			AnimationType = data.AnimationType or "ClientAction",
			StartServerTime = startServerTime,
			Name = data.Name,
			Speed = data.Speed,
			BaseSpeed = data.BaseSpeed,
			Looped = data.Looped,
			Priority = data.Priority,
			TransitionTime = data.TransitionTime,
			HoldAtN = data.HoldAtN,
			HoldDuration = data.HoldDuration,
		}

		for _, otherPlayer in ipairs(Players:GetPlayers()) do
			if otherPlayer ~= player then
				self.remotes.AnimationBroadcast:FireClient(otherPlayer, outgoing, player)
			end
		end
	end)

	self._starting = false
	self:StartTickLoop()
end

function ServerNetworkService:StartTickLoop()
	self:assertInitialized()

	local accumulator = 0
	local lastTime = os.clock()

	RunService.Heartbeat:Connect(function()
		local now = os.clock()
		local delta = now - lastTime
		lastTime = now

		accumulator += delta
		while accumulator >= self.TICK_DT do
			accumulator -= self.TICK_DT
			self:SimulateTick()
		end
	end)
end

function ServerNetworkService:DrawDebugPath(p1: Vector3, p2: Vector3, isException: boolean)
	local dist = (p1 - p2).Magnitude
	if dist < 0.2 then return end

	local part = Instance.new("Part")
	part.Size = Vector3.new(0.15, 0.15, dist)
	part.CFrame = CFrame.new(p1:Lerp(p2, 0.5), p2)
	part.Color = isException and Color3.new(0, 1, 1) or Color3.new(1, 0, 0)
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.Material = Enum.Material.Neon
	part.Transparency = 0.4
	part.Parent = Workspace.Terrain

	task.delay(1, function() part:Destroy() end)
end

return ServerNetworkService
