--!strict
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local SpeedService = require(ReplicatedStorage.Shared.speed.speed)
local FXManager = require(ReplicatedStorage.Shared.fx.fxManager)
local NetConfig = require(ReplicatedStorage.Shared.combat.CombatNetConfig)
local RagdollUtil = require(ReplicatedStorage.Shared.combat.Ragdoll)
local AnimStack = require(ReplicatedStorage.Shared.animationHandler.AnimStack)
local AnimationReplicator = require(ReplicatedStorage.Shared.animationHandler.AnimationReplicator)
local AnimationWarmup = require(ReplicatedStorage.Shared.animationHandler.AnimationWarmup)
local WeaponInfo = require(ReplicatedStorage.Shared.metaData.data.weapons)
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)
local PresentationTypes = require(ReplicatedStorage.Shared.presentation.PresentationTypes)
local PresentationService = require(script.Parent.Parent.presentation.PresentationService)

local RemotesFolder = ReplicatedStorage:WaitForChild("Remotes")
local InputRemote = RemotesFolder:WaitForChild("ClientToServer")
local InputRemote_Unreliable = RemotesFolder:WaitForChild("ClientToServer_Unreliable")
local StateRemote = RemotesFolder:WaitForChild("ServerToClients")
local ActionRemote = RemotesFolder:WaitForChild("ActionRequest")
local AnimationBroadcast = RemotesFolder:WaitForChild("AnimationBroadcast")

local ClientNetworkService = {}
local NETWORK_CONFIG = GameConfig.Framework.Network

ClientNetworkService.TICK_RATE = NETWORK_CONFIG.TickRate
ClientNetworkService.TICK_DT = 1 / NETWORK_CONFIG.TickRate
ClientNetworkService.CurrentTick = 0
ClientNetworkService.ServerTick = 0
ClientNetworkService.CharacterRevision = 0
ClientNetworkService._initialized = false
ClientNetworkService._synced = false
ClientNetworkService._animationReceiverInitialized = false

ClientNetworkService.MoveDir = Vector3.zero
ClientNetworkService.InputSeq = 0

ClientNetworkService.StateBuffer = {} :: {[number]: {cframe: CFrame, speed: number, statuses: {string}, animations: {any}?}}
ClientNetworkService.InputHistory = {} :: {[number]: {tick: number, moveDir: Vector3}}
ClientNetworkService.ProcessedPersistentActions = {} :: {[string]: {[string]: boolean}}
ClientNetworkService.PersistentVisualEntries = {} :: {[string]: {[string]: any}}

ClientNetworkService._lastServerResponse = os.clock()
ClientNetworkService._lastSendTime = 0
ClientNetworkService.SEND_RATE = NETWORK_CONFIG.ClientSendRate

ClientNetworkService.DEBUG_DISABLE_RECONCILIATION = false
ClientNetworkService.DEBUG_ENABLED = NETWORK_CONFIG.Debug.ClientNetwork
ClientNetworkService.DEBUG_ANIMATIONS = NETWORK_CONFIG.Debug.ClientAnimations
ClientNetworkService.CaptureAllAnimatorTracks = false
ClientNetworkService._lastPresentationIntentKey = nil :: string?
ClientNetworkService._debugGui = nil
ClientNetworkService._debugLabel = nil
ClientNetworkService._ghost = nil
ClientNetworkService._ghostTrail = nil

ClientNetworkService._animDebugCounter = 0
ClientNetworkService._animDebugLast = {}
ClientNetworkService._animDebugStats = {
	Received = 0,
	Play = 0,
	Stop = 0,
	Completed = 0,
	SpeedChange = 0,
	MissingCharacter = 0,
	MissingHumanoid = 0,
	MissingAnimator = 0,
	LengthTimeout = 0,
	MissingTrackOnStop = 0,
	MissingTrackOnSpeed = 0,
	DuplicateTrackId = 0,
	MissingStartTime = 0,
	ResolvedFromSender = 0,
	ResolvedFromWorkspace = 0,
}

ClientNetworkService.LatestAuthoritativeCFrame = nil :: CFrame?

ClientNetworkService.CombatConfig = {
	Mode = NetConfig.Mode,
	MaxRewindSeconds = NetConfig.MaxRewind,
	AttackerFavorSeconds = NetConfig.AttackerFavor,
	DefenderFavorSeconds = NetConfig.DefenderFavor,
	DefenderPresentationDelaySeconds = NetConfig.DefenderPresentationDelay,
	MaxDefenderCompensationSeconds = NetConfig.MaxDefenderCompensation,
	DefenderInputSettleCurve = NetConfig.DefenderInputSettleCurve,
	DefenderInputSettleMaxSeconds = NetConfig.DefenderInputSettleMax,
	DefenderParryShiftCurve = NetConfig.DefenderParryShiftCurve,
	ParryWindowSeconds = GameConfig.Combat.Defense.ParryWindowSeconds,
	PerfectParryWindowSeconds = GameConfig.Combat.Defense.PerfectParryWindowSeconds,
	ParryBaseGraceTicks = GameConfig.Combat.Defense.ParryBaseGraceTicks,
	ParryLatencyGraceStartRTT = GameConfig.Combat.Defense.ParryLatencyGraceStartRTT,
	ParryMaxLatencyGraceSeconds = GameConfig.Combat.Defense.ParryMaxLatencyGraceSeconds,
	ParryPreGraceMaxTicks = GameConfig.Combat.Defense.ParryPreGraceMaxTicks,
	DebugRTTOverrideMs = if RunService:IsStudio() then NetConfig.StudioRTTOverrideMs else nil,
	ServerNowTick = 0,
	ClientTickAtReceipt = 0,
}

ClientNetworkService.SYNC_MODES = {
	SMOOTH_HOLD = "SmoothHold",
	STANDARD = "Standard",
	NONE = "None",
}
ClientNetworkService.CURRENT_SYNC_MODE = ClientNetworkService.SYNC_MODES.SMOOTH_HOLD

ClientNetworkService.ReplicatedTracks = {} :: {[string]: AnimationTrack}
ClientNetworkService.ReplicatedTrackMeta = {} :: {[string]: {animationId: string?, character: Instance?, generation: number}}
ClientNetworkService._animationGeneration = 0
ClientNetworkService.RollbackReverseConnections = {} :: {[string]: RBXScriptConnection}
ClientNetworkService.RollbackTrackAnimationIds = {} :: {[string]: string}
ClientNetworkService.RollbackAnimationTargets = {} :: {[string]: {position: number, seenAt: number}}
ClientNetworkService.AppliedRollbackClientStates = {} :: {[string]: boolean}
ClientNetworkService.RollbackLocalTransientStates = {
	Action = true,
	Equipping = true,
	Unequipping = true,
	Igniting = true,
	DeIgniting = true,
	DeIgnitingForUnequip = true,
	WallRunning = true,
	Sliding = true,
	Locked = true,
	RotationLock = true,
}
ClientNetworkService.RollbackVisual = {
	Active = false,
	TargetCFrame = nil :: CFrame?,
	TargetVelocity = Vector3.zero,
	LastFrameAt = 0,
	FinalFrame = false,
}
ClientNetworkService.RollbackPositionSmoothTime = 0.045
ClientNetworkService.RollbackAnimationSmoothTime = 0.04
ClientNetworkService.RollbackAnimationMissingGrace = 0.16
ClientNetworkService.RestoredDashConnection = nil :: RBXScriptConnection?
ClientNetworkService.PlayerAnimations = {} :: {[Instance]: {activeAnimations: {[string]: AnimationTrack}, character: Instance}}

function ClientNetworkService:SetupCleanupListeners()
	Players.PlayerRemoving:Connect(function(player)
		self:CleanupUserData(tostring(player.UserId))
	end)
end

function ClientNetworkService:CleanupUserData(userId: string)
	print("[Client Net] Cleaning up all data for User:", userId)

	if self.ReplicatedTracks[userId] then
		for trackId, track in pairs(self.ReplicatedTracks[userId]) do
			track:Stop(0)
			track:Destroy()
		end
		self.ReplicatedTracks[userId] = nil
	end

	if self.ProcessedPersistentActions[userId] then
		self.ProcessedPersistentActions[userId] = nil
	end
	if self.PersistentVisualEntries[userId] then
		self.PersistentVisualEntries[userId] = nil
	end
end

function ClientNetworkService:AnimDebug(...)
	if not self.DEBUG_ANIMATIONS then
		return
	end

	local parts = table.pack(...)
	local out = table.create(parts.n)

	for i = 1, parts.n do
		out[i] = tostring(parts[i])
	end

	print("[ANIM DEBUG]", table.concat(out, " "))
end

function ClientNetworkService:AnimDebugRateLimited(key: string, interval: number, ...)
	--[[if not self.DEBUG_ANIMATIONS then
		return
	end

	local now = os.clock()
	local last = self._animDebugLast[key]
	if last and (now - last) < interval then
		return
	end

	self._animDebugLast[key] = now
	self:AnimDebug(...)]]
end

function ClientNetworkService:AnimBumpStat(key: string)
	if self._animDebugStats[key] == nil then
		self._animDebugStats[key] = 0
	end
	self._animDebugStats[key] += 1
end

function ClientNetworkService:GetTick(): number
	return self.CurrentTick
end

function ClientNetworkService:GetEstimatedServerTick(clientTick: number?): number
	local ct = clientTick or self.CurrentTick
	local cfg = self.CombatConfig
	local delta = ct - (cfg.ClientTickAtReceipt or ct)
	return (cfg.ServerNowTick or self.ServerTick) + delta
end

function ClientNetworkService:GetEstimatedServerTime(): number
	return self:GetEstimatedServerTick() * self.TICK_DT
end

function ClientNetworkService:GetObservedRTT(): number?
	if RunService:IsStudio() then
		local lagOk, lag = pcall(function()
			return settings().Network.IncomingReplicationLag
		end)
		if lagOk and typeof(lag) == "number" and lag > 0 then
			return math.clamp(lag, 0, 1)
		end
	end

	local ok, networkPing = pcall(function()
		return Players.LocalPlayer:GetNetworkPing()
	end)
	if ok and typeof(networkPing) == "number" then
		return math.clamp(networkPing * 2, 0, 1)
	end

	return nil
end

function ClientNetworkService:ApplyDebugVisibility()
	local enabled = self.DEBUG_ENABLED

	if self._ghost then
		self._ghost.Transparency = enabled and 0.8 or 1
	end

	if self._ghostTrail then
		self._ghostTrail.Enabled = enabled
	end

	if self._debugGui then
		self._debugGui.Enabled = enabled
	end
end

function ClientNetworkService:ClearRollbackClientStates()
	for stateName in pairs(self.AppliedRollbackClientStates) do
		StateManager:SetClientState(stateName, nil)
	end
	table.clear(self.AppliedRollbackClientStates)
end

function ClientNetworkService:ClearRollbackLocalTransientStates()
	for stateName in pairs(self.RollbackLocalTransientStates) do
		StateManager:SetClientState(stateName, nil)
	end
end

function ClientNetworkService:ApplyRollbackEquipmentAttributes(stateName: string, stateRecord: any, value: any)
	if stateName ~= "Equipped" then
		return
	end

	local character = Players.LocalPlayer.Character
	if not character then
		return
	end

	if value == false then
		character:SetAttribute("EquippedWeaponSlot", "None")
		character:SetAttribute("EquippedWeaponID", "None")
		return
	end

	if typeof(stateRecord) ~= "table" or typeof(stateRecord.Equipment) ~= "table" then
		return
	end

	local equipment = stateRecord.Equipment
	if equipment.Slot then
		character:SetAttribute("EquippedWeaponSlot", equipment.Slot)
	end
	if equipment.WeaponID then
		character:SetAttribute("EquippedWeaponID", equipment.WeaponID)
	end
end

function ClientNetworkService:ApplyRollbackWeaponAnimationSet(stateName: string, stateRecord: any, value: any)
	if stateName ~= "Ignited" and not (stateName == "Equipped" and value == false) then
		return
	end

	local character = Players.LocalPlayer.Character
	if not character then
		return
	end

	if value == false or stateName == "Equipped" then
		AnimStack.Pop(character, "WeaponEquipped")
		return
	end

	local slotName = character:GetAttribute("EquippedWeaponSlot")
	local weaponID = character:GetAttribute("EquippedWeaponID")
	if (not weaponID or weaponID == "None") and slotName and slotName ~= "None" then
		weaponID = character:GetAttribute(slotName .. "WeaponID")
	end

	local meta = weaponID and WeaponInfo[weaponID] or nil
	if not meta or meta.WeaponType == "Blaster" then
		return
	end

	local actualForm = character:GetAttribute("ActiveForm") or "Vanguard"
	local animationsFolder = ReplicatedStorage:FindFirstChild("Animations")
	local formsFolder = animationsFolder and animationsFolder:FindFirstChild("Forms")
	local formFolder = formsFolder and formsFolder:FindFirstChild(actualForm)
	if not formFolder then
		return
	end
	local idleAnim = formFolder:FindFirstChild("Idle")
	local walkAnim = formFolder:FindFirstChild("Walk")
	local saberRun = animationsFolder and animationsFolder:FindFirstChild("SaberRun")

	AnimStack.Push(character, "WeaponEquipped", {
		Priority = 5,
		idle = idleAnim and idleAnim.AnimationId or "",
		walk = walkAnim and walkAnim.AnimationId or "",
		run = saberRun and saberRun.AnimationId or "",
	})
end

function ClientNetworkService:GetCrouchModule(): any?
	local okCrouchModule, CrouchModule = pcall(function()
		return require(ReplicatedStorage.Shared.actionModules.movement.crouch.crouch)
	end)
	if okCrouchModule then
		return CrouchModule
	end
	return nil
end

function ClientNetworkService:ApplyRollbackCrouchState(stateName: string, value: any)
	if stateName ~= "Crouching" then
		return
	end

	local character = Players.LocalPlayer.Character
	if not character then
		return
	end

	local CrouchModule = self:GetCrouchModule()
	if CrouchModule and CrouchModule.ApplyCrouchFromRollback then
		pcall(function()
			CrouchModule.ApplyCrouchFromRollback(character, value ~= false and value ~= nil)
		end)
	end
end

function ClientNetworkService:ApplyRollbackClientStates(clientStates: {[string]: any}?)
	self:ClearRollbackClientStates()
	self:ClearRollbackLocalTransientStates()

	if typeof(clientStates) ~= "table" then
		return
	end

	for stateName, stateRecord in pairs(clientStates) do
		local value = true
		if typeof(stateRecord) == "table" then
			if stateRecord.Value ~= nil then
				value = stateRecord.Value
			elseif stateRecord.value ~= nil then
				value = stateRecord.value
			end
		end

		self:ApplyRollbackEquipmentAttributes(stateName, stateRecord, value)
		self:ApplyRollbackWeaponAnimationSet(stateName, stateRecord, value)
		self:ApplyRollbackCrouchState(stateName, value)

		if value ~= nil and value ~= false then
			StateManager:SetClientState(stateName, value)
			self.AppliedRollbackClientStates[stateName] = true
		elseif value == false then
			StateManager:SetClientState(stateName, nil)
			self.AppliedRollbackClientStates[stateName] = nil
		end
	end
end

function ClientNetworkService:StopRollbackAnimations()
	for trackId, connection in pairs(self.RollbackReverseConnections) do
		connection:Disconnect()
		self.RollbackReverseConnections[trackId] = nil
	end

	for trackId, track in pairs(self.ReplicatedTracks) do
		local id = tostring(trackId)
		if string.sub(id, 1, 5) == "Dash_"
			or string.sub(id, 1, 8) == "WallRun_"
			or string.sub(id, 1, 9) == "WallJump_"
			or string.sub(id, 1, 7) == "Crouch_"
			or string.sub(id, 1, 6) == "Equip_"
			or string.sub(id, 1, 7) == "Ignite_"
			or string.sub(id, 1, 4) == "Run_"
			or string.sub(id, 1, 8) == "Animate_"
			or string.sub(id, 1, 12) == "AnimateTool_"
			or string.sub(id, 1, 13) == "LocalAnimate_"
		then
			track:Stop(0.05)
			self.ReplicatedTracks[trackId] = nil
			self.ReplicatedTrackMeta[trackId] = nil
			self.RollbackTrackAnimationIds[trackId] = nil
			self.RollbackAnimationTargets[trackId] = nil
		end
	end
end

function ClientNetworkService:ReplayRollbackAnimations(animations: {any}?)
	if typeof(animations) ~= "table" then
		self:AnimDebug("Rollback replay skipped: animations payload is not a table")
		return
	end

	self:AnimDebug("Rollback replay animation count", #animations)
	for _, animationPayload in ipairs(animations) do
		self:AnimDebug(
			"Rollback replay payload",
			"action=", animationPayload.Action,
			"track=", animationPayload.TrackId,
			"anim=", animationPayload.AnimationId,
			"reverse=", animationPayload.RollbackReverse,
			"pos=", animationPayload.RollbackTimePosition,
			"forceLocal=", animationPayload.ForceLocal
		)
		self:HandleAnimationData(animationPayload, nil, true)
	end
end

function ClientNetworkService:NormalizeAnimationId(animationId: any): string?
	if animationId == nil then return nil end

	local cleanId = tostring(animationId)
	if cleanId == "" then return nil end
	if not string.find(cleanId, "rbxassetid://", 1, true) then
		local numericId = string.match(cleanId, "%d+")
		if numericId then
			cleanId = "rbxassetid://" .. numericId
		end
	end

	return cleanId
end

function ClientNetworkService:GetTrackAnimationId(track: AnimationTrack): string?
	local ok, animation = pcall(function()
		return track.Animation
	end)
	if not ok or not animation then return nil end

	local okId, animationId = pcall(function()
		return animation.AnimationId
	end)
	if not okId then return nil end

	return self:NormalizeAnimationId(animationId)
end

function ClientNetworkService:GetTrackAnimationName(track: AnimationTrack): string
	local ok, animation = pcall(function()
		return track.Animation
	end)
	if not ok or not animation then
		return track.Name
	end

	local okName, animationName = pcall(function()
		return animation.Name
	end)
	if not okName or animationName == "" then
		return track.Name
	end

	return animationName
end

function ClientNetworkService:GetAnimationObjectId(animationName: string): string?
	local animationsFolder = ReplicatedStorage:FindFirstChild("Animations")
	local animation = animationsFolder and animationsFolder:FindFirstChild(animationName)
	if animation and animation:IsA("Animation") then
		return self:NormalizeAnimationId(animation.AnimationId)
	end

	return nil
end

function ClientNetworkService:GetPresentationAnimators(humanoid: Humanoid): {Animator}
	local animators = {}
	local seen = {}

	local function addAnimator(instance: Instance?)
		if instance and instance:IsA("Animator") and not seen[instance] then
			seen[instance] = true
			table.insert(animators, instance)
		end
	end

	addAnimator(humanoid:FindFirstChild("ClientAnimator"))
	addAnimator(humanoid:FindFirstChildOfClass("Animator"))

	for _, child in ipairs(humanoid:GetChildren()) do
		addAnimator(child)
	end

	return animators
end

function ClientNetworkService:CaptureLocalAnimationSnapshot(character: Model?): {any}
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid then return {} end

	local animations = {}
	local capturedAnimationIds = {}
	local animateAnimationId = self:NormalizeAnimationId(character:GetAttribute("AnimateCurrentAnimationId"))
	if animateAnimationId then
		capturedAnimationIds[animateAnimationId] = true
		table.insert(animations, {
			Action = "Play",
			AnimationId = animateAnimationId,
			TrackId = character:GetAttribute("AnimateCurrentTrackId") or "Animate_Current",
			ForceLocal = true,
			Looped = character:GetAttribute("AnimateCurrentLooped"),
			Priority = Enum.AnimationPriority.Core,
			Speed = character:GetAttribute("AnimateCurrentSpeed") or 1,
			BaseSpeed = character:GetAttribute("AnimateCurrentSpeed") or 1,
			RollbackTimePosition = character:GetAttribute("AnimateCurrentTimePosition") or 0,
			RollbackReverse = false,
			TransitionTime = 0,
			Source = "AnimateScript",
		})
	end

	local toolAnimationId = self:NormalizeAnimationId(character:GetAttribute("AnimateToolAnimationId"))
	if toolAnimationId then
		capturedAnimationIds[toolAnimationId] = true
		table.insert(animations, {
			Action = "Play",
			AnimationId = toolAnimationId,
			TrackId = character:GetAttribute("AnimateToolTrackId") or "AnimateTool_Current",
			ForceLocal = true,
			Looped = character:GetAttribute("AnimateToolLooped"),
			Priority = Enum.AnimationPriority.Action,
			Speed = 1,
			BaseSpeed = 1,
			RollbackTimePosition = character:GetAttribute("AnimateToolTimePosition") or 0,
			RollbackReverse = false,
			TransitionTime = 0,
			Source = "AnimateScriptTool",
		})
	end

	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then return animations end
	if not self.CaptureAllAnimatorTracks then return animations end

	for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
		local animationId = self:GetTrackAnimationId(track)
		if not animationId then continue end
		if capturedAnimationIds[animationId] then continue end

		table.insert(animations, {
			Action = "Play",
			AnimationId = animationId,
			TrackId = "LocalAnimate_" .. animationId,
			ForceLocal = true,
			Looped = track.Looped,
			Priority = track.Priority,
			Speed = track.Speed,
			BaseSpeed = track.Speed,
			RollbackTimePosition = track.TimePosition,
			RollbackReverse = false,
			TransitionTime = 0,
			Source = "LocalAnimate",
		})
	end

	return animations
end

function ClientNetworkService:GetRollbackAnimationsForFrame(animations: {any}?, sourceTick: number?): {any}
	if typeof(animations) == "table" and #animations > 0 then
		return animations
	end

	if sourceTick then
		local snapshot = self.StateBuffer[sourceTick]
		if snapshot and typeof(snapshot.animations) == "table" then
			return snapshot.animations
		end
	end

	return {}
end

function ClientNetworkService:GetRollbackStateData(clientStates: {[string]: any}?, stateName: string): any?
	if typeof(clientStates) ~= "table" then return nil end

	local state = clientStates[stateName]
	if typeof(state) ~= "table" then return nil end
	return state
end

function ClientNetworkService:CancelRestoredDash()
	if self.RestoredDashConnection then
		self.RestoredDashConnection:Disconnect()
		self.RestoredDashConnection = nil
	end
end

function ClientNetworkService:ResumeRestoredDash(payload: any)
	self:CancelRestoredDash()

	local dashing = self:GetRollbackStateData(payload.clientStates, "Dashing")
	local dashData = typeof(dashing) == "table" and dashing.Dash or nil
	if typeof(dashData) ~= "table" or dashData.Kind ~= "BaseDash" then
		return
	end

	local char = Players.LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not char or not root then return end

	local okDashModule, DashModule = pcall(function()
		return require(ReplicatedStorage.Shared.actionModules.movement.dash.dash)
	end)
	if okDashModule and DashModule and DashModule.ResumeFromRollback then
		local okResume, didResume = pcall(function()
			return DashModule.ResumeFromRollback(char, payload, dashData)
		end)
		if okResume and didResume then
			return
		end
	end

	local startPosition = dashData.StartPosition
	local moveDir = dashData.MoveDir
	if typeof(startPosition) ~= "Vector3" or typeof(moveDir) ~= "Vector3" or moveDir.Magnitude < 1e-4 then
		return
	end

	moveDir = moveDir.Unit
	local rollTime = dashData.RollTime or 0.27
	local rollDistance = dashData.RollDistance or 11
	local endGrace = 0.12
	local startTick = dashData.StartTick
	local startElapsed = 0
	if typeof(payload.sourceTick) == "number" and typeof(dashData.StartTick) == "number" then
		startElapsed = math.max(0, (payload.sourceTick - dashData.StartTick) * self.TICK_DT)
	elseif typeof(startTick) == "number" and typeof(payload.serverTick) == "number" then
		startElapsed = math.max(0, (payload.serverTick - startTick) * self.TICK_DT)
	end

	local elapsed = math.clamp(startElapsed, 0, rollTime + endGrace)
	if elapsed >= rollTime + endGrace then
		return
	end

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	local filterInstances = { char }
	local debris = Workspace:FindFirstChild("Debris")
	if debris then
		table.insert(filterInstances, debris)
	end
	rayParams.FilterDescendantsInstances = filterInstances
	rayParams.IgnoreWater = true

	local function dashDistanceAt(t: number): number
		local alpha = math.clamp(t / rollTime, 0, 1)
		local integralAlpha = (1.5 * alpha) - (0.5 * alpha * alpha)
		return rollDistance * integralAlpha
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

	local lastDistance = dashDistanceAt(elapsed)
	root.CFrame = makeCF(root.Position)

	self.RestoredDashConnection = RunService.Heartbeat:Connect(function(dt)
		if not root.Parent then
			self:CancelRestoredDash()
			return
		end

		elapsed += dt
		if elapsed >= rollTime + endGrace then
			self:CancelRestoredDash()
			return
		end

		local nextDistance = dashDistanceAt(elapsed)
		local deltaDistance = math.max(0, nextDistance - lastDistance)
		lastDistance = nextDistance

		if deltaDistance <= 0 then return end

		local offset = moveDir * deltaDistance
		local hit = Workspace:Raycast(root.Position, offset, rayParams)
		if hit then
			root.CFrame = makeCF(hit.Position - (offset.Unit * 0.15))
			self:CancelRestoredDash()
		else
			root.CFrame = makeCF(root.Position + offset)
		end
	end)
end

function ClientNetworkService:GetWallRunModule(): any?
	local okWallRunModule, WallRunModule = pcall(function()
		return require(ReplicatedStorage.Shared.actionModules.movement.wallrun.wallrun)
	end)
	if okWallRunModule then
		return WallRunModule
	end
	return nil
end

function ClientNetworkService:CancelRestoredWallRun()
	local char = Players.LocalPlayer.Character
	local WallRunModule = self:GetWallRunModule()
	if WallRunModule and WallRunModule.CancelRollbackRestore then
		pcall(function()
			WallRunModule.CancelRollbackRestore(char)
		end)
	end
end

function ClientNetworkService:ResumeRestoredWallRun(payload: any)
	local wallRunning = self:GetRollbackStateData(payload.clientStates, "WallRunning")
	local wallRunData = typeof(wallRunning) == "table" and wallRunning.WallRun or nil
	if typeof(wallRunData) ~= "table" or wallRunData.Kind ~= "BaseWallRun" then
		self:CancelRestoredWallRun()
		return
	end

	local char = Players.LocalPlayer.Character
	if not char then return end

	local WallRunModule = self:GetWallRunModule()
	if WallRunModule and WallRunModule.ResumeFromRollback then
		pcall(function()
			WallRunModule.ResumeFromRollback(char, payload, wallRunData)
		end)
	end
end

function ClientNetworkService:CancelRestoredSlide()
	local char = Players.LocalPlayer.Character
	local CrouchModule = self:GetCrouchModule()
	if CrouchModule and CrouchModule.CancelRollbackRestore then
		pcall(function()
			CrouchModule.CancelRollbackRestore(char)
		end)
	end
end

function ClientNetworkService:ResumeRestoredSlide(payload: any)
	local sliding = self:GetRollbackStateData(payload.clientStates, "Sliding")
	local slideData = typeof(sliding) == "table" and sliding.Slide or nil
	if typeof(slideData) ~= "table" or slideData.Kind ~= "BaseSlide" then
		self:CancelRestoredSlide()
		return
	end

	local char = Players.LocalPlayer.Character
	if not char then return end

	local CrouchModule = self:GetCrouchModule()
	if CrouchModule and CrouchModule.ResumeSlideFromRollback then
		pcall(function()
			CrouchModule.ResumeSlideFromRollback(char, payload, slideData)
		end)
	end
end

function ClientNetworkService:ShouldResumeRestoredState(payload: any, stateName: string, runtimeKey: string): boolean
	local stateRecord = self:GetRollbackStateData(payload.clientStates, stateName)
	local runtimeData = typeof(stateRecord) == "table" and stateRecord[runtimeKey] or nil
	if typeof(runtimeData) ~= "table" then
		return false
	end

	local sourceTick = payload.sourceTick
	local endTick = runtimeData.EndTick or stateRecord.EndTick
	if typeof(sourceTick) == "number" and typeof(endTick) == "number" and sourceTick >= endTick then
		return false
	end

	return true
end

function ClientNetworkService:SetRollbackVisualTarget(payload: any)
	local visual = self.RollbackVisual
	visual.Active = true
	visual.TargetCFrame = payload.cframe
	visual.TargetVelocity = payload.velocity or Vector3.zero
	visual.LastFrameAt = os.clock()
	visual.FinalFrame = payload.isFinalFrame == true
end

function ClientNetworkService:UpdateRollbackVisual(dt: number)
	local visual = self.RollbackVisual
	if not visual.Active then
		return
	end

	local char = Players.LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if char then
		char:SetAttribute("RollbackVisualActive", true)
	end
	if root and visual.TargetCFrame then
		local positionAlpha = math.clamp(dt / self.RollbackPositionSmoothTime, 0, 1)
		root.CFrame = root.CFrame:Lerp(visual.TargetCFrame, positionAlpha)
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
	end

	local animationAlpha = math.clamp(dt / self.RollbackAnimationSmoothTime, 0, 1)
	local now = os.clock()
	for trackId, target in pairs(self.RollbackAnimationTargets) do
		local track = self.ReplicatedTracks[trackId]
		if not track then
			self.RollbackAnimationTargets[trackId] = nil
			continue
		end

		local currentPosition = track.TimePosition
		local targetPosition = target.position
		track.TimePosition = currentPosition + ((targetPosition - currentPosition) * animationAlpha)
		track:AdjustSpeed(0)

		if now - target.seenAt > self.RollbackAnimationMissingGrace then
			track:Stop(0.08)
			self.ReplicatedTracks[trackId] = nil
			self.ReplicatedTrackMeta[trackId] = nil
			self.RollbackTrackAnimationIds[trackId] = nil
			self.RollbackAnimationTargets[trackId] = nil
		end
	end

	if (visual.FinalFrame and (now - visual.LastFrameAt) > 0.18)
		or ((not visual.FinalFrame) and (now - visual.LastFrameAt) > 0.5)
	then
		if root and visual.TargetCFrame then
			root.CFrame = visual.TargetCFrame
			root.AssemblyLinearVelocity = visual.TargetVelocity
			root.AssemblyAngularVelocity = Vector3.zero
		end
		visual.Active = false
		if char then
			char:SetAttribute("RollbackVisualActive", false)
		end
	end
end

function ClientNetworkService:ApplyRollbackAnimationFrame(animations: {any}?, sourceTick: number?, freezeAtFrame: boolean?)
	local resolvedAnimations = self:GetRollbackAnimationsForFrame(animations, sourceTick)
	local activeTrackIds = {}

	if #resolvedAnimations > 0 then
		self:AnimDebug("Rollback frame animation count", #resolvedAnimations, "sourceTick=", sourceTick)
	end

	for _, animationPayload in ipairs(resolvedAnimations) do
		local data = self:DecompressAnimationData(animationPayload)
		local animationId = self:NormalizeAnimationId(data.AnimationId)
		if not animationId then continue end

		local trackId = data.TrackId or ("Rollback_" .. animationId)
		activeTrackIds[trackId] = true

		local char = Players.LocalPlayer.Character
		local humanoid = char and char:FindFirstChildOfClass("Humanoid")
		if not humanoid then continue end

		local animator = humanoid:FindFirstChildOfClass("Animator")
		if not animator then continue end

		local track = self.ReplicatedTracks[trackId]
		if not track or self.RollbackTrackAnimationIds[trackId] ~= animationId then
			if track then
				track:Stop(0)
				track:Destroy()
				self.ReplicatedTrackMeta[trackId] = nil
			end

			local anim = Instance.new("Animation")
			anim.AnimationId = animationId

			local ok, loadedTrack = pcall(function()
				return animator:LoadAnimation(anim)
			end)
			if not ok or not loadedTrack then
				self:AnimDebug("Rollback frame load failed", trackId, animationId, loadedTrack)
				continue
			end

			track = loadedTrack :: AnimationTrack
			self.ReplicatedTracks[trackId] = track
			self._animationGeneration += 1
			self.ReplicatedTrackMeta[trackId] = {
				animationId = animationId,
				character = char,
				generation = self._animationGeneration,
			}
			self.RollbackTrackAnimationIds[trackId] = animationId
			track:Play(data.TransitionTime or 0)
			local initialPosition = tonumber(data.RollbackTimePosition)
			if initialPosition then
				track.TimePosition = math.max(0, initialPosition)
			end
		elseif not track.IsPlaying then
			track:Play(data.TransitionTime or 0)
		end

		if data.Priority then
			track.Priority = data.Priority
		end
		if data.Looped ~= nil then
			track.Looped = data.Looped
		end

		local position = tonumber(data.RollbackTimePosition)
		if position then
			if track.Length > 0 then
				position = track.Looped and (position % track.Length) or math.clamp(position, 0, track.Length)
			else
				position = math.max(0, position)
			end
			if freezeAtFrame ~= false then
				self.RollbackAnimationTargets[trackId] = {
					position = position,
					seenAt = os.clock(),
				}
			else
				track.TimePosition = position
			end
		end

		if freezeAtFrame == false then
			track:AdjustSpeed(data.Speed or data.BaseSpeed or 1)
		else
			track:AdjustSpeed(0)
		end
	end

	for trackId, track in pairs(self.ReplicatedTracks) do
		local id = tostring(trackId)
		if (
			string.sub(id, 1, 5) == "Dash_"
				or string.sub(id, 1, 8) == "WallRun_"
				or string.sub(id, 1, 9) == "WallJump_"
				or string.sub(id, 1, 7) == "Crouch_"
				or string.sub(id, 1, 6) == "Equip_"
				or string.sub(id, 1, 7) == "Ignite_"
				or string.sub(id, 1, 8) == "Animate_"
				or string.sub(id, 1, 12) == "AnimateTool_"
				or string.sub(id, 1, 13) == "LocalAnimate_"
				or string.sub(id, 1, 8) == "Vanguard_"
			) and not activeTrackIds[trackId] then
			track:Stop(0.05)
			self.ReplicatedTracks[trackId] = nil
			self.ReplicatedTrackMeta[trackId] = nil
			self.RollbackTrackAnimationIds[trackId] = nil
			self.RollbackAnimationTargets[trackId] = nil
		end
	end
end

function ClientNetworkService:HandleRollbackRestore(payload: any)
	if typeof(payload) ~= "table" then return end

	self.CharacterRevision = payload.revision or self.CharacterRevision
	self.CurrentTick = payload.serverTick or self.CurrentTick
	self.ServerTick = payload.serverTick or self.ServerTick
	self.StateBuffer = {}
	self.InputHistory = {}
	self.InputSeq = 0
	self._synced = true

	self.CombatConfig.ServerNowTick = self.ServerTick
	self.CombatConfig.ClientTickAtReceipt = self.CurrentTick
	PresentationService:SetCombatConfig(self.CombatConfig)
	self.LatestAuthoritativeCFrame = payload.cframe or self.LatestAuthoritativeCFrame
	self._lastServerResponse = os.clock()

	local char = Players.LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local hum = char and char:FindFirstChildOfClass("Humanoid") :: Humanoid?
	local shouldResumeDash = self:ShouldResumeRestoredState(payload, "Dashing", "Dash")
	local shouldResumeWallRun = self:ShouldResumeRestoredState(payload, "WallRunning", "WallRun")
	local shouldResumeSlide = self:ShouldResumeRestoredState(payload, "Sliding", "Slide")
	local shouldResumeActions = payload.resumeActions == true or shouldResumeDash or shouldResumeWallRun or shouldResumeSlide

	if root and payload.cframe then
		if shouldResumeActions then
			root.CFrame = payload.cframe
			self.RollbackVisual.Active = false
			if char then
				char:SetAttribute("RollbackVisualActive", false)
			end
		else
			payload.isFinalFrame = true
			local wasRollbackVisualActive = self.RollbackVisual.Active
			self:SetRollbackVisualTarget(payload)
			if not wasRollbackVisualActive then
				root.CFrame = payload.cframe
			end
		end
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
	end

	if hum and typeof(payload.humanoid) == "table" then
		hum.WalkSpeed = payload.humanoid.walkSpeed or hum.WalkSpeed
		hum.Health = payload.humanoid.health or hum.Health
		hum.MaxHealth = payload.humanoid.maxHealth or hum.MaxHealth
		if payload.humanoid.autoRotate ~= nil then hum.AutoRotate = payload.humanoid.autoRotate end
		if payload.humanoid.platformStand ~= nil then hum.PlatformStand = payload.humanoid.platformStand end
		if payload.humanoid.sit ~= nil then hum.Sit = payload.humanoid.sit end
	end

	self:StopRollbackAnimations()
	self:ApplyRollbackClientStates(payload.clientStates)
	self:ApplyRollbackAnimationFrame(payload.animations, payload.sourceTick, not shouldResumeActions)
	if shouldResumeActions then
		if shouldResumeDash then
			self:ResumeRestoredDash(payload)
		else
			self:CancelRestoredDash()
		end
		if shouldResumeWallRun then
			self:ResumeRestoredWallRun(payload)
		else
			self:CancelRestoredWallRun()
		end
		if shouldResumeSlide then
			self:ResumeRestoredSlide(payload)
		else
			self:CancelRestoredSlide()
		end
	elseif payload.resumeActions then
		self:ResumeRestoredDash(payload)
		self:ResumeRestoredWallRun(payload)
		self:ResumeRestoredSlide(payload)
	else
		self:CancelRestoredDash()
		self:CancelRestoredWallRun()
		self:CancelRestoredSlide()
	end

	if not self._initialized then
		self:StartTickLoop()
	end
end

function ClientNetworkService:HandleRollbackFrame(payload: any)
	if typeof(payload) ~= "table" then return end

	self.CharacterRevision = payload.revision or self.CharacterRevision
	self.ServerTick = payload.serverTick or self.ServerTick
	self.CurrentTick = payload.serverTick or self.CurrentTick
	self._synced = true
	self._lastServerResponse = os.clock()
	self.CombatConfig.ServerNowTick = self.ServerTick
	self.CombatConfig.ClientTickAtReceipt = self.CurrentTick
	PresentationService:SetCombatConfig(self.CombatConfig)
	self.LatestAuthoritativeCFrame = payload.cframe or self.LatestAuthoritativeCFrame

	local char = Players.LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local hum = char and char:FindFirstChildOfClass("Humanoid") :: Humanoid?

	if root and payload.cframe then
		self:SetRollbackVisualTarget(payload)
	end

	if hum and typeof(payload.humanoid) == "table" then
		hum.WalkSpeed = payload.humanoid.walkSpeed or hum.WalkSpeed
		if payload.humanoid.autoRotate ~= nil then hum.AutoRotate = payload.humanoid.autoRotate end
		if payload.humanoid.platformStand ~= nil then hum.PlatformStand = payload.humanoid.platformStand end
		if payload.humanoid.sit ~= nil then hum.Sit = payload.humanoid.sit end
	end

	self:ApplyRollbackClientStates(payload.clientStates)
	self:CancelRestoredDash()
	self:ApplyRollbackAnimationFrame(payload.animations, payload.sourceTick)
end

function ClientNetworkService:CreateGhostTrail()
	if not self._ghost then return end
	if self._ghostTrail then return end

	local a0 = Instance.new("Attachment")
	a0.Name = "GhostTrail_Att0"
	a0.Position = Vector3.new(0, 1.5, 0)
	a0.Parent = self._ghost

	local a1 = Instance.new("Attachment")
	a1.Name = "GhostTrail_Att1"
	a1.Position = Vector3.new(0, -1.5, 0)
	a1.Parent = self._ghost

	local trail = Instance.new("Trail")
	trail.Name = "GhostTrail"
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 0.15
	trail.MinLength = 0.01
	trail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.2),
		NumberSequenceKeypoint.new(1, 1),
	})
	trail.Parent = self._ghost

	self._ghostTrail = trail
end

function ClientNetworkService:ProcessVisualAction(userId: string, actionType: string, entry: any)
	local player = Players:GetPlayerByUserId(tonumber(userId))
	if not player and not self:IsNPCModel(Workspace:FindFirstChild(userId)) then
		return
	end
	if typeof(entry) ~= "table" then
		return
	end

	self.ProcessedPersistentActions[userId] = self.ProcessedPersistentActions[userId] or {}
	self.PersistentVisualEntries[userId] = self.PersistentVisualEntries[userId] or {}
	local actionKey = actionType
	local previousStartTick = self.ProcessedPersistentActions[userId][actionKey]
	local previousVisualEntry = self.PersistentVisualEntries[userId][actionKey]

	if previousStartTick == entry.StartTick and entry.RollbackRestore ~= true then
		return
	end

	local character = player and player.Character or Workspace:FindFirstChild(userId)
	if not character then
		return
	end

	if actionType == "RagdollState" then
		if not character:GetAttribute("IsLocalRagdolled") then
			character:SetAttribute("IsLocalRagdolled", true)
			RagdollUtil.Apply(character)
		end

		if entry.FX and entry.FX.VelocityImpulse and previousStartTick ~= entry.StartTick then
			local torso = character:FindFirstChild("Torso") or character:FindFirstChild("UpperTorso")
			if torso and torso:IsA("BasePart") then
				torso:ApplyImpulse(entry.FX.VelocityImpulse)
			end
		end
	else
		if entry.FX and entry.FX.FXName then
			local fxPayload = entry.FX
			local preserveTransitionFX = actionType == "WeaponAttachment" or actionType == "IgnitionState"
			local forceRollbackTransition = entry.RollbackForceTransition == true or entry.FX.RollbackForceTransition == true
			local skipDuplicateRollbackTransition = false
			if preserveTransitionFX and not forceRollbackTransition and entry.RollbackRestore == true and typeof(previousVisualEntry) == "table" and typeof(previousVisualEntry.FX) == "table" then
				local previousFX = previousVisualEntry.FX
				skipDuplicateRollbackTransition = previousFX.Type == entry.FX.Type
					and previousFX.Slot == entry.FX.Slot
					and previousFX.WeaponID == entry.FX.WeaponID
					and previousFX.WeaponModelName == entry.FX.WeaponModelName
			end

			if entry.RollbackRestore == true or entry.SuppressTransitionFX == true then
				fxPayload = table.clone(entry.FX)
				fxPayload.RollbackRestore = true
				fxPayload.RollbackForceTransition = forceRollbackTransition
				fxPayload.SuppressTransitionFX = not preserveTransitionFX
				fxPayload.VisualMode = preserveTransitionFX and "RollbackTransition" or (entry.VisualMode or "Snapshot")
				if not preserveTransitionFX then
					fxPayload.Instant = true
					fxPayload.NoSound = true
				else
					fxPayload.Instant = nil
					fxPayload.NoSound = nil
				end
			end
			if not skipDuplicateRollbackTransition then
				if preserveTransitionFX then
					PresentationService:EnsureProxyForCharacter(character)
				end
				FXManager.Play(entry.FX.FXName, character, fxPayload)
			end
		end

		if entry.Animation then
			self:HandleAnimationData(entry.Animation, player)
		elseif string.sub(actionType, 1, 5) == "Anim_" then
			self:HandleAnimationData(entry, player)
		end
	end

	self.ProcessedPersistentActions[userId][actionKey] = entry.StartTick
	self.PersistentVisualEntries[userId][actionKey] = entry
end

function ClientNetworkService:ClearVisualAction(payload: any)
	if typeof(payload) ~= "table" or not payload.UserId or not payload.ActionType then
		return
	end

	local userId = tostring(payload.UserId)
	local actionType = payload.ActionType
	local bucket = self.ProcessedPersistentActions[userId]
	if bucket then
		bucket[actionType] = nil
	end

	local visualBucket = self.PersistentVisualEntries[userId]
	local previousEntry = (visualBucket and visualBucket[actionType]) or payload.PreviousEntry
	if visualBucket then
		visualBucket[actionType] = nil
	end

	local character = Players:GetPlayerByUserId(tonumber(userId)) and Players:GetPlayerByUserId(tonumber(userId)).Character or Workspace:FindFirstChild(userId)
	if actionType == "RagdollState" then
		if character then
			character:SetAttribute("IsLocalRagdolled", nil)
			RagdollUtil.Remove(character)
		end
		return
	end

	if not character or typeof(previousEntry) ~= "table" or typeof(previousEntry.FX) ~= "table" then
		return
	end

	local previousFX = previousEntry.FX
	local fxName = previousFX.FXName
	if typeof(fxName) ~= "string" then
		return
	end

	local clearFX = table.clone(previousFX)
	local preserveTransitionFX = actionType == "WeaponAttachment" or actionType == "IgnitionState"
	clearFX.RollbackRestore = payload.RollbackRestore == true
	clearFX.SuppressTransitionFX = payload.SuppressTransitionFX == true and not preserveTransitionFX
	clearFX.VisualMode = payload.RollbackRestore and (preserveTransitionFX and "RollbackTransitionClear" or "SnapshotClear") or clearFX.VisualMode
	if clearFX.SuppressTransitionFX then
		clearFX.Instant = true
		clearFX.NoSound = true
	elseif preserveTransitionFX then
		clearFX.Instant = nil
		clearFX.NoSound = nil
	end

	if actionType == "WeaponAttachment" and clearFX.Type == "AttachWeapon" then
		clearFX.Type = "DetachWeapon"
	elseif actionType == "IgnitionState" and clearFX.Type == "Ignite" then
		clearFX.Type = "DeIgnite"
	elseif actionType == "CarryVisual" then
		clearFX.Type = "Stop"
	end

	if preserveTransitionFX then
		PresentationService:EnsureProxyForCharacter(character)
	end
	FXManager.Play(fxName, character, clearFX)
end

function ClientNetworkService:GetPredictedSpeed(char: Model): number
	local speed = SpeedService:GetCalculatedSpeed(char)

	if StateManager:GetClientState("Locked") then
		return 0
	end

	if StateManager:GetClientState("Stunned") then
		speed = math.max(6, speed * 0.55)
	end

	return speed
end

function ClientNetworkService:GetPresentationMovementMode(char: Model, root: BasePart): string
	if StateManager:GetClientState("WallRunning") then
		return PresentationTypes.MovementModes.WallRun
	end
	if StateManager:GetClientState("Dashing") then
		return PresentationTypes.MovementModes.Dash
	end
	if StateManager:GetClientState("Sliding") then
		return PresentationTypes.MovementModes.Slide
	end
	if StateManager:GetClientState("Crouching") then
		return PresentationTypes.MovementModes.Crouch
	end

	local humanoid = char:FindFirstChildOfClass("Humanoid")
	local humanoidState = humanoid and humanoid:GetState() or Enum.HumanoidStateType.Running
	if humanoidState == Enum.HumanoidStateType.Climbing then
		return PresentationTypes.MovementModes.Climb
	end

	local horizontalSpeed = Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z).Magnitude
	if StateManager:GetClientState("Sprinting") or horizontalSpeed >= 10 then
		return PresentationTypes.MovementModes.Run
	end

	if humanoidState == Enum.HumanoidStateType.Jumping then
		return PresentationTypes.MovementModes.Jump
	end
	if humanoidState == Enum.HumanoidStateType.Freefall then
		return PresentationTypes.MovementModes.Fall
	end

	if self.MoveDir.Magnitude > 0.05 or horizontalSpeed >= 1 then
		return PresentationTypes.MovementModes.Walk
	end

	return PresentationTypes.MovementModes.Idle
end

function ClientNetworkService:DebugPresentationAnimationIntent(char: Model, intent: {[string]: any})
	if not GameConfig.Framework.Network.Presentation.DebugAnimationChanges then
		return
	end

	local key = tostring(intent.Source)
		.. "|"
		.. tostring(intent.TrackId)
		.. "|"
		.. tostring(intent.AnimationId)
	if self._lastPresentationIntentKey == key then
		return
	end

	self._lastPresentationIntentKey = key
	print(
		"[Presentation Anim][Local]",
		"character=", char.Name,
		"source=", intent.Source,
		"track=", intent.TrackId,
		"name=", intent.Name or "Unknown",
		"id=", intent.AnimationId,
		"speed=", intent.Speed,
		"pos=", intent.TimePosition
	)
end

function ClientNetworkService:GetRunPresentationAnimationIntent(char: Model): {[string]: any}?
	if not StateManager:GetClientState("Sprinting") then
		return nil
	end

	local humanoid = char:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return nil
	end

	local runIds = {}
	local baseRunId = self:GetAnimationObjectId("RunAnim")
	local saberRunId = self:GetAnimationObjectId("SaberRun")
	if baseRunId then
		runIds[baseRunId] = true
	end
	if saberRunId then
		runIds[saberRunId] = true
	end

	local bestTrack = nil :: AnimationTrack?
	local bestAnimationId = nil :: string?
	local bestPriority = -math.huge

	for _, animator in ipairs(self:GetPresentationAnimators(humanoid)) do
		for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
			if not track.IsPlaying then
				continue
			end

			local animationId = self:GetTrackAnimationId(track)
			if not animationId then
				continue
			end

			local animationName = self:GetTrackAnimationName(track)
			local descriptor = string.lower(track.Name .. " " .. animationName .. " " .. animationId)
			local isRunTrack = runIds[animationId]
				or string.find(descriptor, "run", 1, true) ~= nil
				or track.Name == "Base"
				or track.Name == "Saber"

			if not isRunTrack then
				continue
			end

			local priorityValue = track.Priority.Value
			if priorityValue >= bestPriority then
				bestTrack = track
				bestAnimationId = animationId
				bestPriority = priorityValue
			end
		end
	end

	if bestTrack and bestAnimationId then
		local intent = {
			AnimationId = bestAnimationId,
			TrackId = "RunController_" .. bestTrack.Name .. "_" .. bestAnimationId,
			Name = self:GetTrackAnimationName(bestTrack),
			Speed = bestTrack.Speed,
			BaseSpeed = bestTrack.Speed,
			Looped = bestTrack.Looped,
			TimePosition = bestTrack.TimePosition,
			Source = "RunController",
		}
		self:DebugPresentationAnimationIntent(char, intent)
		return intent
	end

	local weaponLocomotionActive = StateManager:GetClientState("Ignited") ~= nil
		or char:GetAttribute("IsIgnited") == true
		or char:GetAttribute("Ignited") == true
	local fallbackId = if weaponLocomotionActive then saberRunId or baseRunId else baseRunId or saberRunId
	if not fallbackId then
		return nil
	end

	local intent = {
		AnimationId = fallbackId,
		TrackId = "RunController_Fallback_" .. fallbackId,
		Name = if fallbackId == saberRunId then "SaberRun" else "RunAnim",
		Speed = 1,
		BaseSpeed = 1,
		Looped = true,
		TimePosition = 0,
		Source = "RunController",
	}
	self:DebugPresentationAnimationIntent(char, intent)
	return intent
end

function ClientNetworkService:GetPresentationAnimationIntent(char: Model): {[string]: any}?
	local runIntent = self:GetRunPresentationAnimationIntent(char)
	if runIntent then
		return runIntent
	end

	local animationId = self:NormalizeAnimationId(char:GetAttribute("AnimateCurrentAnimationId"))
	if animationId then
		local intent = {
			AnimationId = animationId,
			TrackId = char:GetAttribute("AnimateCurrentTrackId") or "Animate_Current",
			Name = char:GetAttribute("AnimateCurrentName") or char:GetAttribute("AnimateCurrentTrackId") or "Animate_Current",
			Speed = char:GetAttribute("AnimateCurrentSpeed") or 1,
			BaseSpeed = char:GetAttribute("AnimateCurrentSpeed") or 1,
			Looped = char:GetAttribute("AnimateCurrentLooped") ~= false,
			TimePosition = char:GetAttribute("AnimateCurrentTimePosition") or 0,
			Source = "AnimateScript",
		}
		self:DebugPresentationAnimationIntent(char, intent)
		return intent
	end

	local humanoid = char:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return nil
	end

	local bestTrack = nil :: AnimationTrack?
	local bestPriority = -math.huge
	for _, animator in ipairs(self:GetPresentationAnimators(humanoid)) do
		for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
			if not track.IsPlaying then
				continue
			end

			local priority = track.Priority
			if priority ~= Enum.AnimationPriority.Core
				and priority ~= Enum.AnimationPriority.Idle
				and priority ~= Enum.AnimationPriority.Movement
			then
				continue
			end

			local trackAnimationId = self:GetTrackAnimationId(track)
			if not trackAnimationId then
				continue
			end

			local priorityValue = priority.Value
			if priorityValue >= bestPriority then
				bestTrack = track
				bestPriority = priorityValue
				animationId = trackAnimationId
			end
		end
	end

	if not bestTrack or not animationId then
		return nil
	end

	local intent = {
		AnimationId = animationId,
		TrackId = "AnimatorLocomotion_" .. animationId,
		Name = bestTrack.Name,
		Speed = bestTrack.Speed,
		BaseSpeed = bestTrack.Speed,
		Looped = bestTrack.Looped,
		TimePosition = bestTrack.TimePosition,
		Source = "AnimatorLocomotion",
	}
	self:DebugPresentationAnimationIntent(char, intent)
	return intent
end

function ClientNetworkService:ClientTick()
	if not self._synced then return end

	self.CurrentTick += 1
	_G.CurrentClientTick = self.CurrentTick

	local tick = self.CurrentTick
	local char = Players.LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart

	if char and root then
		self.StateBuffer[tick] = {
			cframe = root.CFrame,
			speed = self:GetPredictedSpeed(char),
			statuses = StateManager:GetLocalActiveTags(),
			animations = self:CaptureLocalAnimationSnapshot(char),
		}
	end

	self.InputSeq += 1
	self.InputHistory[self.InputSeq] = {
		tick = tick,
		moveDir = self.MoveDir,
	}

	local oldestTick = tick - NETWORK_CONFIG.ClientHistoryTicks
	self.StateBuffer[oldestTick] = nil
	local oldestSeq = self.InputSeq - NETWORK_CONFIG.ClientHistoryTicks
	self.InputHistory[oldestSeq] = nil

	InputRemote:FireServer("MOVE", {
		tick = tick,
		moveDir = self.MoveDir,
		movementMode = if char and root then self:GetPresentationMovementMode(char, root) else PresentationTypes.MovementModes.Idle,
		locomotionAnimation = if char then self:GetPresentationAnimationIntent(char) else nil,
		seq = self.InputSeq,
		sendTime = os.clock(),
		serverTime = Workspace:GetServerTimeNow(),
		clientRTT = self:GetObservedRTT(),
		revision = self.CharacterRevision,
	})
end

function ClientNetworkService:StartTickLoop()
	if self._initialized then return end
	self._initialized = true

	local accumulator = 0
	local lastTime = os.clock()

	RunService.RenderStepped:Connect(function()
		local now = os.clock()
		local delta = now - lastTime
		lastTime = now

		self:UpdateRollbackVisual(delta)

		accumulator += delta
		while accumulator >= self.TICK_DT do
			accumulator -= self.TICK_DT
			self:ClientTick()
		end
	end)
end

function ClientNetworkService:SnapTo(serverCFrame: CFrame)
	local char = Players.LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart
	if not root then return end

	root.CFrame = serverCFrame
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
end

function ClientNetworkService:HandleServerUpdate(actionType: string, payload: any)
	if actionType == "CombatConfig" and typeof(payload) == "table" then
		self.CombatConfig.Mode = payload.Mode or self.CombatConfig.Mode
		self.CombatConfig.MaxRewindSeconds = payload.MaxRewindSeconds or self.CombatConfig.MaxRewindSeconds
		self.CombatConfig.AttackerFavorSeconds = payload.AttackerFavorSeconds or self.CombatConfig.AttackerFavorSeconds
		self.CombatConfig.DefenderFavorSeconds = payload.DefenderFavorSeconds or self.CombatConfig.DefenderFavorSeconds
		self.CombatConfig.DefenderPresentationDelaySeconds = payload.DefenderPresentationDelaySeconds or self.CombatConfig.DefenderPresentationDelaySeconds
		self.CombatConfig.MaxDefenderCompensationSeconds = payload.MaxDefenderCompensationSeconds or self.CombatConfig.MaxDefenderCompensationSeconds
		self.CombatConfig.DefenderInputSettleCurve = payload.DefenderInputSettleCurve or self.CombatConfig.DefenderInputSettleCurve
		self.CombatConfig.DefenderInputSettleMaxSeconds = payload.DefenderInputSettleMaxSeconds or self.CombatConfig.DefenderInputSettleMaxSeconds
		self.CombatConfig.DefenderParryShiftCurve = payload.DefenderParryShiftCurve or self.CombatConfig.DefenderParryShiftCurve
		self.CombatConfig.ParryWindowSeconds = payload.ParryWindowSeconds or self.CombatConfig.ParryWindowSeconds
		self.CombatConfig.PerfectParryWindowSeconds = payload.PerfectParryWindowSeconds or self.CombatConfig.PerfectParryWindowSeconds
		self.CombatConfig.ParryBaseGraceTicks = payload.ParryBaseGraceTicks or self.CombatConfig.ParryBaseGraceTicks
		self.CombatConfig.ParryLatencyGraceStartRTT = payload.ParryLatencyGraceStartRTT or self.CombatConfig.ParryLatencyGraceStartRTT
		self.CombatConfig.ParryMaxLatencyGraceSeconds = payload.ParryMaxLatencyGraceSeconds or self.CombatConfig.ParryMaxLatencyGraceSeconds
		self.CombatConfig.ParryPreGraceMaxTicks = payload.ParryPreGraceMaxTicks or self.CombatConfig.ParryPreGraceMaxTicks
		self.CombatConfig.DebugRTTOverrideMs = payload.DebugRTTOverrideMs
		if payload.ServerTick then
			self.CombatConfig.ServerNowTick = payload.ServerTick
			self.CombatConfig.ClientTickAtReceipt = self.CurrentTick
		end
		PresentationService:SetCombatConfig(self.CombatConfig)
		return
	end

	if actionType == "RollbackRestore" then
		self:HandleRollbackRestore(payload)
		return
	end
	if actionType == "RollbackFrame" then
		self:HandleRollbackFrame(payload)
		return
	end

	if actionType == "InitialVisualSync" then
		for userId, actions in pairs(payload.Manifest) do
			for actName, entry in pairs(actions) do
				self:ProcessVisualAction(userId, actName, entry)
			end
		end
		return
	elseif actionType == "UpdateVisualState" then
		self:ProcessVisualAction(payload.UserId, payload.ActionType, payload.Entry)
		return
	elseif actionType == "ClearVisualState" then
		self:ClearVisualAction(payload)
		return
	end

	local char = Players.LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart
	local hum = char and char:FindFirstChildOfClass("Humanoid") :: Humanoid

	if actionType == "HardReset" then
		self.CharacterRevision = payload.revision or self.CharacterRevision
		self.CurrentTick = payload.tick or self.CurrentTick
		self.ServerTick = payload.tick or self.ServerTick
		self.StateBuffer = {}
		self.InputHistory = {}
		self.InputSeq = 0
		self._synced = true

		self.CombatConfig.ServerNowTick = self.ServerTick
		self.CombatConfig.ClientTickAtReceipt = self.CurrentTick
		PresentationService:SetCombatConfig(self.CombatConfig)
		self.LatestAuthoritativeCFrame = payload.cframe or self.LatestAuthoritativeCFrame

		if root and payload.cframe then
			self:SnapTo(payload.cframe)
		end

		if hum then
			hum.AutoRotate = true
		end

		if not self._initialized then
			self:StartTickLoop()
		end
		return
	end

	if actionType == "Correction" then
		self.LatestAuthoritativeCFrame = payload.cframe or self.LatestAuthoritativeCFrame
		if root and payload.cframe then
			self:SnapTo(payload.cframe)
		end
		return
	end

	if payload and payload.tick and not self._synced then
		self.CurrentTick = payload.tick
		self.ServerTick = payload.tick
		self._synced = true

		self.CombatConfig.ServerNowTick = payload.tick
		self.CombatConfig.ClientTickAtReceipt = self.CurrentTick
		PresentationService:SetCombatConfig(self.CombatConfig)

		if not self._initialized then
			self:StartTickLoop()
		end
	end

	local now = os.clock()
	self.ServerTick = payload.tick
	self._lastServerResponse = now

	self.CombatConfig.ServerNowTick = payload.tick
	self.CombatConfig.ClientTickAtReceipt = self.CurrentTick
	PresentationService:SetCombatConfig(self.CombatConfig)

	if payload.revision ~= nil then
		self.CharacterRevision = payload.revision
	end

	if payload.cframe then
		self.LatestAuthoritativeCFrame = payload.cframe
	end

	if not self._initialized then
		self:StartTickLoop()
	end

	local serverCFrame = payload.cframe
	if self._ghost and serverCFrame then
		self._ghost.CFrame = serverCFrame
	end

	if self.DEBUG_DISABLE_RECONCILIATION then return end
	if not root or not hum or not serverCFrame then return end

	local serverAuthSpeed = (payload.serverStatuses and payload.serverStatuses.AuthoritativeSpeed) or 16
	if math.abs(hum.WalkSpeed - serverAuthSpeed) > 0.1 then
		hum.WalkSpeed = serverAuthSpeed
	end
	hum.AutoRotate = true

	local serverTickAtReception = payload.tick
	local clientSnapshot = self.StateBuffer[serverTickAtReception]
	if not clientSnapshot then return end

	local tickAge = self.CurrentTick - serverTickAtReception
	if tickAge > 45 then return end

	local serverPos = serverCFrame.Position
	local clientHistPos = clientSnapshot.cframe.Position
	local errorMag = (Vector2.new(serverPos.X, serverPos.Z) - Vector2.new(clientHistPos.X, clientHistPos.Z)).Magnitude

	if errorMag > NETWORK_CONFIG.ClientHardSnapDistance then
		self:SnapTo(serverCFrame)
	end
end

function ClientNetworkService:EnsureClientAnimator(character: Model)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end

	local clientAnimator = humanoid:FindFirstChild("ClientAnimator")
	if not clientAnimator then
		clientAnimator = Instance.new("Animator")
		clientAnimator.Name = "ClientAnimator"
		clientAnimator.Parent = humanoid
	end

	AnimationWarmup.WarmAnimator(clientAnimator :: Animator?, nil, character.Name)
end

function ClientNetworkService:IsNPCModel(model: Instance): boolean
	return model:IsA("Model") and model:GetAttribute("NPC_ID") ~= nil
end

function ClientNetworkService:SetupPlayerCharacter(player: Player)
	if player.Character then
		self:EnsureClientAnimator(player.Character)
	end

	player.CharacterAdded:Connect(function(character)
		self:AnimDebug("CharacterAdded for", player.Name, "character", character.Name)
		self:EnsureClientAnimator(character)
	end)
end

function ClientNetworkService:Clamp(x: number, a: number, b: number): number
	return (x < a and a) or (x > b and b) or x
end

function ClientNetworkService:DecompressAnimationData(data)
	local NetEnums = require(ReplicatedStorage.Shared.NetEnums)
	local decompressed = table.clone(data)

	if typeof(data.Action) == "number" then
		local actionName = NetEnums.Action[data.Action]
		if actionName then
			decompressed.Action = actionName
		else
			warn("[Client] Unknown Action ID received:", data.Action)
			decompressed.Action = "Play"
		end
	end

	if data.AnimationId ~= nil then
		local rawId = tostring(data.AnimationId)
		if rawId ~= "" and not string.find(rawId, "://") then
			decompressed.AnimationId = "rbxassetid://" .. rawId
		end
	end

	return decompressed
end

function ClientNetworkService:IsLocalCharacterTarget(character: Instance?, data: any?): boolean
	local localPlayer = Players.LocalPlayer
	if not character or not localPlayer then
		return false
	end

	if localPlayer.Character and character == localPlayer.Character then
		return true
	end

	if character:IsA("Model") then
		local owningPlayer = Players:GetPlayerFromCharacter(character)
		if owningPlayer == localPlayer then
			return true
		end

		if character.Name == localPlayer.Name then
			return true
		end

		local userId = tostring(localPlayer.UserId)
		local attributesToCheck = {
			"UserId",
			"PlayerUserId",
			"OwnerUserId",
		}
		for _, attributeName in ipairs(attributesToCheck) do
			local value = character:GetAttribute(attributeName)
			if value ~= nil and tostring(value) == userId then
				return true
			end
		end
	end

	if typeof(data) == "table" and data.OwnerId ~= nil and tostring(data.OwnerId) == tostring(localPlayer.UserId) then
		return true
	end

	return false
end

function ClientNetworkService:HandleAnimationData(rawData, sender, forceLocal: boolean?)
	local isNPCReplicated = false
	if typeof(rawData) == "table" then
		isNPCReplicated = rawData.AnimationType == "NPCReplicated"
		if not isNPCReplicated and typeof(rawData.Character) == "Instance" and rawData.Character:IsA("Model") then
			isNPCReplicated = rawData.Character:GetAttribute("NPC_ID") ~= nil
		end
	end

	if not isNPCReplicated then
		PresentationService:ApplyFallbackAnimation(rawData, sender)
	end
	return AnimationReplicator.HandleClient(self, rawData, sender, forceLocal)
end

function ClientNetworkService:InitAnimationReceiver()
	if self._animationReceiverInitialized then
		return
	end
	self._animationReceiverInitialized = true

	self:AnimDebug("InitAnimationReceiver start")
	AnimationWarmup.PreloadAnimations(nil, "client")

	for _, player in ipairs(Players:GetPlayers()) do
		self:SetupPlayerCharacter(player)
	end

	Players.PlayerAdded:Connect(function(player)
		self:AnimDebug("PlayerAdded for animation receiver", player.Name)
		self:SetupPlayerCharacter(player)
	end)

	local watchedFolders: {[Instance]: boolean} = {}
	local function watchNPCFolder(folder: Instance)
		if watchedFolders[folder] then return end
		watchedFolders[folder] = true

		for _, child in ipairs(folder:GetChildren()) do
			if self:IsNPCModel(child) then
				self:EnsureClientAnimator(child)
			end
		end

		folder.ChildAdded:Connect(function(child)
			task.defer(function()
				if self:IsNPCModel(child) then
					self:EnsureClientAnimator(child)
				end
			end)
		end)
	end

	for _, folderName in ipairs({ "Alive", "NPCs" }) do
		local folder = Workspace:FindFirstChild(folderName)
		if folder then
			watchNPCFolder(folder)
		end
	end

	Workspace.ChildAdded:Connect(function(child)
		if child.Name == "Alive" or child.Name == "NPCs" then
			watchNPCFolder(child)
		end
	end)

	AnimationBroadcast.OnClientEvent:Connect(function(data, sender)
		self:HandleAnimationData(data, sender)
	end)

	self:AnimDebug("AnimationBroadcast receiver connected")
end

function ClientNetworkService:Init()
	StateRemote.OnClientEvent:Connect(function(actionType, payload)
		self:HandleServerUpdate(actionType, payload)
	end)

	self:InitAnimationReceiver()
	PresentationService:Init()

	InputRemote:FireServer("READY", {
		tick = self.CurrentTick,
		revision = self.CharacterRevision,
	})

	if self.DEBUG_ENABLED then
		local ghost = Instance.new("Part")
		ghost.Name = "ServerGhost"
		ghost.Anchored = true
		ghost.CanCollide = false
		ghost.CanQuery = false
		ghost.CanTouch = false
		ghost.Size = Vector3.new(2, 4, 1)
		ghost.Transparency = 0.8
		ghost.Parent = Workspace
		self._ghost = ghost

		self:CreateGhostTrail()
		self:CreateDebugUI()
		self:ApplyDebugVisibility()
	end

	RunService.Heartbeat:Connect(function()
		self:SendCFrameSnapshot()
	end)
end

function ClientNetworkService:SendCFrameSnapshot()
	if not self._synced then return end

	local now = os.clock()
	if now - self._lastSendTime < self.SEND_RATE then return end
	if now - self._lastServerResponse > NETWORK_CONFIG.ClientServerTimeoutSeconds then return end

	self._lastSendTime = now
	local char = Players.LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if char and root and root:IsA("BasePart") then
		InputRemote_Unreliable:FireServer("CFRAME", {
			cframe = root.CFrame,
			velocity = root.AssemblyLinearVelocity,
			movementMode = self:GetPresentationMovementMode(char, root),
			locomotionAnimation = self:GetPresentationAnimationIntent(char),
			tick = self.CurrentTick,
			seq = self.InputSeq,
			sendTime = now,
			serverTime = Workspace:GetServerTimeNow(),
			clientRTT = self:GetObservedRTT(),
			revision = self.CharacterRevision,
		})
	end
end

function ClientNetworkService:SendAction(category: string, actionName: string, data: any)
	ActionRemote:FireServer({
		Category = category,
		Action = actionName,
		Tick = self.CurrentTick,
		Data = data,
		Revision = self.CharacterRevision,
		SendTime = os.clock(),
		ServerTime = Workspace:GetServerTimeNow(),
		ClientRTT = self:GetObservedRTT(),
	})
end

function ClientNetworkService:CreateDebugUI()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local sg = Instance.new("ScreenGui")
	sg.Name = "NetworkDebugUI"
	sg.ResetOnSpawn = false
	sg.Parent = playerGui
	self._debugGui = sg

	local frame = Instance.new("Frame")
	frame.Name = "Panel"
	frame.Size = UDim2.new(0, 350, 0, 240)
	frame.Position = UDim2.new(0, 10, 0.5, -120)
	frame.BackgroundColor3 = Color3.new(0, 0, 0)
	frame.BackgroundTransparency = 0.35
	frame.BorderSizePixel = 0
	frame.Parent = sg

	local statsLabel = Instance.new("TextLabel")
	statsLabel.Name = "Stats"
	statsLabel.Size = UDim2.new(1, -10, 1, -10)
	statsLabel.Position = UDim2.new(0, 5, 0, 5)
	statsLabel.BackgroundTransparency = 1
	statsLabel.TextColor3 = Color3.new(1, 1, 1)
	statsLabel.TextXAlignment = Enum.TextXAlignment.Left
	statsLabel.TextYAlignment = Enum.TextYAlignment.Top
	statsLabel.Font = Enum.Font.Code
	statsLabel.TextSize = 13
	statsLabel.TextWrapped = false
	statsLabel.Text = ""
	statsLabel.Parent = frame
	self._debugLabel = statsLabel

	RunService.RenderStepped:Connect(function()
		if not self.DEBUG_ENABLED then return end
		if not self._debugLabel then return end

		local count = 0
		for _ in pairs(self.StateBuffer) do
			count += 1
		end

		local cfg = self.CombatConfig
		local est = self:GetEstimatedServerTick()
		local drift = est - self.ServerTick
		local a = self._animDebugStats

		self._debugLabel.Text = string.format(
			"NET CLIENT DEBUG\nC-Tick: %d\nS-Tick: %d\nBuff: %d\nOffset: %d\nCombatMode: %s\nRecon: %s\nRev: %d\n\nANIM\nRecv: %d  Play: %d  Stop: %d\nDone: %d  Speed: %d\nNoChar: %d  NoHum: %d  NoAnim: %d\nLenTimeout: %d\nMissStop: %d  MissSpeed: %d\nDupTrack: %d  NoStart: %d",
			self.CurrentTick,
			self.ServerTick,
			count,
			drift,
			cfg.Mode,
			self.DEBUG_DISABLE_RECONCILIATION and "OFF" or "ON",
			self.CharacterRevision,
			a.Received,
			a.Play,
			a.Stop,
			a.Completed,
			a.SpeedChange,
			a.MissingCharacter,
			a.MissingHumanoid,
			a.MissingAnimator,
			a.LengthTimeout,
			a.MissingTrackOnStop,
			a.MissingTrackOnSpeed,
			a.DuplicateTrackId,
			a.MissingStartTime
		)
	end)
end

return ClientNetworkService
