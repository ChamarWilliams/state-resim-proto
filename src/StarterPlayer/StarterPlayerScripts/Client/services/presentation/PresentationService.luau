--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)
local PresentationTypes = require(ReplicatedStorage.Shared.presentation.PresentationTypes)
local AnimationWarmup = require(ReplicatedStorage.Shared.animationHandler.AnimationWarmup)
local PingCurve = require(ReplicatedStorage.Shared.combat.PingCurve)

local PresentationService = {}

local CONFIG = GameConfig.Framework.Network.Presentation
local COMBAT_NET_CONFIG = GameConfig.Framework.CombatNet
local LOCAL_PLAYER = Players.LocalPlayer
local PROTECTION_HIGHLIGHTS = {
	SpawnProtectionHighlight = true,
	CustomizationProtectionHighlight = true,
}
local PARRY_RANGE_HIGHLIGHT_NAME = "ParryTuningRangeHighlight"

type Snapshot = PresentationTypes.Snapshot

type TrackState = {
	token: string?,
	animationId: string?,
	track: AnimationTrack?,
	localStartedAt: number?,
}

type RemoteRecord = {
	buffer: {Snapshot},
	lastSeq: number,
	proxy: Model?,
	sourceCharacter: Model?,
	sourceConnections: {RBXScriptConnection},
	rebuildAt: number?,
	locomotion: TrackState,
	action: TrackState,
	fallbackAction: any?,
	hiddenCharacter: Model?,
	lastLocomotionDebugToken: string?,
	lastActionDebugToken: string?,
	endedActionToken: string?,
}

PresentationService._initialized = false
PresentationService._records = {} :: {[string]: RemoteRecord}
PresentationService._proxyFolder = nil :: Folder?
PresentationService._receivedSnapshots = 0
PresentationService._droppedSnapshots = 0
PresentationService._combatConfig = {
	DefenderInputSettleCurve = COMBAT_NET_CONFIG.DefenderInputSettleCurve,
	DefenderInputSettleMaxSeconds = COMBAT_NET_CONFIG.DefenderInputSettleMaxSeconds,
	DefenderParryShiftCurve = COMBAT_NET_CONFIG.DefenderParryShiftCurve,
	ParryWindowSeconds = GameConfig.Combat.Defense.ParryWindowSeconds,
	PerfectParryWindowSeconds = GameConfig.Combat.Defense.PerfectParryWindowSeconds,
	ParryBaseGraceTicks = GameConfig.Combat.Defense.ParryBaseGraceTicks,
	ParryLatencyGraceStartRTT = GameConfig.Combat.Defense.ParryLatencyGraceStartRTT,
	ParryMaxLatencyGraceSeconds = GameConfig.Combat.Defense.ParryMaxLatencyGraceSeconds,
	ParryPreGraceMaxTicks = GameConfig.Combat.Defense.ParryPreGraceMaxTicks,
	DebugRTTOverrideMs = if RunService:IsStudio() then COMBAT_NET_CONFIG.StudioRTTOverrideMs else nil,
}

local HiddenVisualOriginals = setmetatable({}, { __mode = "k" }) :: {[Instance]: any}

local function getProxyFolder(): Folder
	local folder = Workspace:FindFirstChild(CONFIG.ProxyFolderName)
	if folder and folder:IsA("Folder") then
		return folder
	end

	folder = Instance.new("Folder")
	folder.Name = CONFIG.ProxyFolderName
	folder.Parent = Workspace
	return folder
end

local function getPlayerFromUserId(userId: string): Player?
	local numeric = tonumber(userId)
	if numeric then
		return Players:GetPlayerByUserId(numeric)
	end
	return nil
end

local function getDisplayName(userId: string): string
	local player = getPlayerFromUserId(userId)
	if player then
		return player.Name
	end
	return userId
end

local function getRoot(character: Model?): BasePart?
	if not character then
		return nil
	end

	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

local function setCharacterHidden(character: Model?, hidden: boolean)
	if not character or character == LOCAL_PLAYER.Character then
		return
	end

	for _, descendant in ipairs(character:GetDescendants()) do
		if descendant:IsA("BasePart") then
			descendant.LocalTransparencyModifier = hidden and 1 or 0
			descendant.CanCollide = false
		elseif descendant:IsA("Decal") or descendant:IsA("Texture") then
			if hidden then
				if HiddenVisualOriginals[descendant] == nil then
					HiddenVisualOriginals[descendant] = descendant.Transparency
				end
				descendant.Transparency = 1
			else
				local original = HiddenVisualOriginals[descendant]
				if typeof(original) == "number" then
					descendant.Transparency = original
				else
					descendant.Transparency = 0
				end
				HiddenVisualOriginals[descendant] = nil
			end
		elseif descendant:IsA("SurfaceGui") or descendant:IsA("BillboardGui") then
			if hidden then
				if HiddenVisualOriginals[descendant] == nil then
					HiddenVisualOriginals[descendant] = descendant.Enabled
				end
				descendant.Enabled = false
			else
				local original = HiddenVisualOriginals[descendant]
				if typeof(original) == "boolean" then
					descendant.Enabled = original
				end
				HiddenVisualOriginals[descendant] = nil
			end
		end
	end
end

local function prepareProxy(proxy: Model)
	for _, descendant in ipairs(proxy:GetDescendants()) do
		if descendant:IsA("BasePart") then
			descendant.LocalTransparencyModifier = 0
			descendant.CanCollide = false
			descendant.CanTouch = false
			descendant.CanQuery = false
			descendant.Massless = true
			descendant.Anchored = descendant.Name == "HumanoidRootPart"
		elseif descendant:IsA("Script") or descendant:IsA("LocalScript") then
			descendant:Destroy()
		elseif descendant:IsA("Highlight") and PROTECTION_HIGHLIGHTS[descendant.Name] then
			descendant:Destroy()
		end
	end

	local humanoid = proxy:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		humanoid.AutoRotate = false

		if not humanoid:FindFirstChildOfClass("Animator") then
			local animator = Instance.new("Animator")
			animator.Parent = humanoid
		end
	end
end

local function removeProtectionHighlights(proxy: Model)
	for _, child in ipairs(proxy:GetChildren()) do
		if child:IsA("Highlight") and PROTECTION_HIGHLIGHTS[child.Name] then
			child:Destroy()
		end
	end
end

local function syncProtectionHighlight(sourceCharacter: Model?, proxy: Model)
	local protected = sourceCharacter
		and (
			sourceCharacter:GetAttribute("SpawnProtected") == true
			or sourceCharacter:GetAttribute("IFrame") == true
			or sourceCharacter:GetAttribute("IFrames") == true
		)

	if not protected then
		removeProtectionHighlights(proxy)
		return
	end

	local highlight = proxy:FindFirstChild("SpawnProtectionHighlight")
	if not highlight or not highlight:IsA("Highlight") then
		highlight = Instance.new("Highlight")
		highlight.Name = "SpawnProtectionHighlight"
		highlight.DepthMode = Enum.HighlightDepthMode.Occluded
		highlight.Parent = proxy
	end

	highlight.Adornee = proxy
	highlight.FillColor = Color3.fromRGB(80, 160, 255)
	highlight.OutlineColor = Color3.fromRGB(140, 210, 255)
	highlight.FillTransparency = 0.82
	highlight.OutlineTransparency = 0.08
end

local function getStudioSimulatedRTT(): number?
	if not RunService:IsStudio() then
		return nil
	end

	local ok, lag = pcall(function()
		return settings().Network.IncomingReplicationLag
	end)
	if ok and typeof(lag) == "number" and lag > 0 then
		return math.clamp(lag, 0, 1)
	end

	return nil
end

local function getLocalRTTSeconds(combatConfig: any?): number
	-- Must stay in sync with GetMeasuredRTT in the server's Vanguard processor: the debug
	-- RTT override adds on top of real/simulated RTT rather than replacing it, so stacking
	-- CombatPing with Studio's own Network Simulation reflects their combined delay instead
	-- of silently dropping one of them.
	local overrideSeconds = 0
	local overrideMs = tonumber(combatConfig and combatConfig.DebugRTTOverrideMs)
	if overrideMs and overrideMs > 0 then
		overrideSeconds = overrideMs / 1000
	end

	local realSeconds = 0
	local studioRTT = getStudioSimulatedRTT()
	if studioRTT then
		realSeconds = studioRTT
	else
		local ok, networkPing = pcall(function()
			return LOCAL_PLAYER:GetNetworkPing()
		end)
		if ok and typeof(networkPing) == "number" then
			realSeconds = networkPing * 2
		end
	end

	return math.clamp(overrideSeconds + realSeconds, 0, 1)
end

local function getParryCurveValue(combatConfig: any): number
	local curve = combatConfig and combatConfig.DefenderInputSettleCurve
	local value = 0

	if typeof(curve) == "table" then
		value = PingCurve.Evaluate(curve, getLocalRTTSeconds(combatConfig), 0)
	end

	return value
end

local function getEstimatedDefenderCompensationSeconds(combatConfig: any): number
	local rtt = getLocalRTTSeconds(combatConfig)
	if typeof(combatConfig and combatConfig.DefenderParryShiftCurve) == "table" then
		return PingCurve.Evaluate(combatConfig.DefenderParryShiftCurve, rtt, 0)
	end

	local oneWay = math.max(0, rtt * 0.5)
	local presentationDelay = tonumber(combatConfig and combatConfig.DefenderPresentationDelaySeconds)
		or COMBAT_NET_CONFIG.DefenderPresentationDelaySeconds
		or 0
	local cap = tonumber(combatConfig and combatConfig.MaxDefenderCompensationSeconds)
		or COMBAT_NET_CONFIG.MaxDefenderCompensationSeconds
		or 0.15
	return math.min(cap, oneWay + presentationDelay)
end

local function getEstimatedLatencyGraceSeconds(combatConfig: any): (number, number)
	local defenseConfig = GameConfig.Combat and GameConfig.Combat.Defense or {}
	local rtt = getLocalRTTSeconds(combatConfig)
	local startRTT = tonumber(combatConfig and combatConfig.ParryLatencyGraceStartRTT)
		or tonumber(defenseConfig.ParryLatencyGraceStartRTT)
		or 0.16
	local maxSeconds = tonumber(combatConfig and combatConfig.ParryMaxLatencyGraceSeconds)
		or tonumber(defenseConfig.ParryMaxLatencyGraceSeconds)
		or 0.045
	local latencyOnly = math.max(0, rtt - startRTT) * 0.5
	local latencyGraceSeconds = math.min(maxSeconds, latencyOnly)
	local tickDt = 1 / 30
	local latencyGraceTicks = math.max(0, math.floor((latencyGraceSeconds / tickDt) + 0.5))
	local baseGraceTicks = tonumber(combatConfig and combatConfig.ParryBaseGraceTicks)
		or tonumber(defenseConfig.ParryBaseGraceTicks)
		or 1
	local maxPreGraceTicks = tonumber(combatConfig and combatConfig.ParryPreGraceMaxTicks)
		or tonumber(defenseConfig.ParryPreGraceMaxTicks)
		or 2
	local preGraceTicks = math.min(maxPreGraceTicks, math.max(baseGraceTicks, latencyGraceTicks))
	return latencyGraceTicks * tickDt, preGraceTicks * tickDt
end

local function getEstimatedServerTick(combatConfig: any): number
	local currentClientTick = tonumber(_G.CurrentClientTick) or 0
	local serverNowTick = tonumber(combatConfig and combatConfig.ServerNowTick) or currentClientTick
	local clientTickAtReceipt = tonumber(combatConfig and combatConfig.ClientTickAtReceipt) or currentClientTick
	return serverNowTick + (currentClientTick - clientTickAtReceipt)
end

local function getActionElapsed(track: AnimationTrack?, actionStartedAt: number?, actionSpeed: number?, renderTime: number): number?
	if track then
		return track.TimePosition
	end

	if typeof(actionStartedAt) ~= "number" then
		return nil
	end

	return math.max(0, (renderTime - actionStartedAt) * math.max(0.001, math.abs(tonumber(actionSpeed) or 1)))
end

local function isInsideEffectiveParryRange(
	elapsed: number?,
	combatConfig: any,
	actionTiming: any,
	actionStartTick: number?
): (boolean, number)
	if typeof(actionTiming) ~= "table" then
		return false, 0
	end

	local contactSeconds = tonumber(actionTiming.StartupSeconds)
		or tonumber(actionTiming.ContactSeconds)
		or tonumber(actionTiming.HitboxStartSeconds)
		or 0.2
	local defenseConfig = GameConfig.Combat and GameConfig.Combat.Defense or {}
	local parryWindowSeconds = tonumber(combatConfig and combatConfig.ParryWindowSeconds)
		or tonumber(defenseConfig.ParryWindowSeconds)
		or 0.16
	local latencyGraceSeconds, preGraceSeconds = getEstimatedLatencyGraceSeconds(combatConfig)
	local shiftSeconds = getEstimatedDefenderCompensationSeconds(combatConfig)

	if typeof(actionStartTick) == "number" then
		local tickDt = 1 / 30
		local contactTick = actionStartTick + math.floor((contactSeconds / tickDt) + 0.5)
		local shiftTicks = math.floor((shiftSeconds / tickDt) + 0.5)
		local latencyGraceTicks = math.floor((latencyGraceSeconds / tickDt) + 0.5)
		local preGraceTicks = math.floor((preGraceSeconds / tickDt) + 0.5)
		local windowTicks = math.floor((parryWindowSeconds / tickDt) + 0.5)
		local perceivedContactTick = contactTick + shiftTicks
		local nowTick = getEstimatedServerTick(combatConfig)
		local startTick = perceivedContactTick - windowTicks - latencyGraceTicks
		local endTick = perceivedContactTick + preGraceTicks
		return nowTick >= startTick and nowTick <= endTick, shiftSeconds
	end

	if typeof(elapsed) ~= "number" then
		return false, shiftSeconds
	end

	local startSeconds = contactSeconds + shiftSeconds - parryWindowSeconds - latencyGraceSeconds
	local endSeconds = contactSeconds + shiftSeconds + preGraceSeconds
	return elapsed >= startSeconds and elapsed <= endSeconds, shiftSeconds
end

local function updateParryRangeHighlight(
	proxy: Model,
	attacking: boolean,
	combatConfig: any,
	actionTrack: AnimationTrack?,
	actionStartedAt: number?,
	actionStartTick: number?,
	actionSpeed: number?,
	actionTiming: any,
	renderTime: number
)
	local existing = proxy:FindFirstChild(PARRY_RANGE_HIGHLIGHT_NAME)
	local insideRange, shiftSeconds = isInsideEffectiveParryRange(
		getActionElapsed(actionTrack, actionStartedAt, actionSpeed, renderTime),
		combatConfig,
		actionTiming,
		actionStartTick
	)

	if not attacking or not insideRange then
		if existing then
			existing:Destroy()
		end
		return
	end

	local highlight = existing
	if not highlight or not highlight:IsA("Highlight") then
		highlight = Instance.new("Highlight")
		highlight.Name = PARRY_RANGE_HIGHLIGHT_NAME
		highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		highlight.Parent = proxy
	end

	local maxShift = tonumber(combatConfig and combatConfig.DefenderInputSettleMaxSeconds)
		or COMBAT_NET_CONFIG.DefenderInputSettleMaxSeconds
		or 0.08
	local alpha = math.clamp(shiftSeconds / math.max(0.001, maxShift), 0, 1)
	highlight.Adornee = proxy
	highlight.OutlineColor = Color3.fromRGB(80, 210, 255):Lerp(Color3.fromRGB(120, 160, 255), alpha)
	highlight.FillColor = Color3.fromRGB(60, 140, 255)
	highlight.OutlineTransparency = 0.04
	highlight.FillTransparency = 0.78
end

local function getAnimator(proxy: Model): Animator?
	local humanoid = proxy:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return nil
	end
	return humanoid:FindFirstChildOfClass("Animator")
end

local function stopTrack(trackState: TrackState, fadeTime: number?)
	if trackState.track then
		trackState.track:Stop(fadeTime or 0.1)
		trackState.track:Destroy()
	end
	trackState.track = nil
	trackState.token = nil
	trackState.animationId = nil
	trackState.localStartedAt = nil
end

local function actionToString(action: any): string
	if typeof(action) == "string" then
		return action
	end

	local NetEnums = require(ReplicatedStorage.Shared.NetEnums)
	return NetEnums.Action[action] or tostring(action)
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

local function resolveSenderUserId(data: any, sender: any): string?
	if sender and typeof(sender) == "Instance" and sender:IsA("Player") then
		return tostring(sender.UserId)
	end

	if typeof(data) == "table" and data.OwnerId ~= nil then
		return tostring(data.OwnerId)
	end

	local character = typeof(data) == "table" and data.Character or nil
	if typeof(character) == "Instance" and character:IsA("Model") then
		local owner = Players:GetPlayerFromCharacter(character)
		if owner then
			return tostring(owner.UserId)
		end
	end

	return nil
end

local function isLocomotionFallback(rawData: any, trackId: string): boolean
	local descriptor = string.lower(
		tostring(rawData.Name or "")
			.. " "
			.. tostring(rawData.Pose or "")
			.. " "
			.. tostring(rawData.Source or "")
			.. " "
			.. tostring(trackId)
	)
	if string.find(descriptor, "idle", 1, true)
		or string.find(descriptor, "walk", 1, true)
		or string.find(descriptor, "run", 1, true)
		or string.find(descriptor, "jump", 1, true)
		or string.find(descriptor, "fall", 1, true)
		or string.find(descriptor, "climb", 1, true)
	then
		return true
	end

	local priority = getAnimationPriority(rawData.Priority)
	return priority == Enum.AnimationPriority.Core
		or priority == Enum.AnimationPriority.Idle
		or priority == Enum.AnimationPriority.Movement
end

local function isSnapshotDrivenActionFallback(rawData: any, trackId: string, userId: string): boolean
	if not getPlayerFromUserId(userId) then
		return false
	end

	local swingName = tostring(rawData.SwingName or rawData.Name or "")
	if string.match(swingName, "^Swing%d+$") or swingName == "Aerial" then
		return true
	end

	if string.find(trackId, "Vanguard_", 1, true) and string.find(trackId, ":Primary:", 1, true) then
		return true
	end

	return false
end

local function playTrack(
	proxy: Model,
	trackState: TrackState,
	token: string,
	animationId: string,
	priority: Enum.AnimationPriority,
	looped: boolean,
	fadeTime: number?,
	restartOnTokenChange: boolean?
): AnimationTrack?
	if trackState.token == token and trackState.track then
		trackState.localStartedAt = trackState.localStartedAt or os.clock()
		return trackState.track
	end

	if trackState.track and trackState.animationId == animationId and not restartOnTokenChange then
		trackState.token = token
		trackState.track.Priority = priority
		trackState.track.Looped = looped
		trackState.localStartedAt = os.clock()
		return trackState.track
	end

	stopTrack(trackState, fadeTime)

	local animator = getAnimator(proxy)
	if not animator then
		return nil
	end

	local animation = Instance.new("Animation")
	animation.AnimationId = animationId

	local ok, trackOrErr = pcall(function()
		return animator:LoadAnimation(animation)
	end)
	animation:Destroy()

	if not ok then
		warn("[PresentationService] Failed to load presentation animation:", animationId, trackOrErr)
		return nil
	end

	local track = trackOrErr :: AnimationTrack
	track.Priority = priority
	track.Looped = looped
	track:Play(fadeTime or 0.1)

	trackState.token = token
	trackState.animationId = animationId
	trackState.track = track
	trackState.localStartedAt = os.clock()
	return track
end

local function syncTrack(track: AnimationTrack?, startedAt: number?, speed: number?, renderTime: number, looped: boolean)
	if not track or not startedAt then
		return
	end

	local resolvedSpeed = speed or 1
	track:AdjustSpeed(resolvedSpeed)

	if track.Length <= 0 then
		return
	end

	local elapsed = math.max(0, renderTime - startedAt) * math.abs(resolvedSpeed)
	local desired = if looped then elapsed % track.Length else math.clamp(elapsed, 0, track.Length)
	local drift = desired - track.TimePosition

	if math.abs(drift) >= CONFIG.AnimationHardSnapSeconds then
		track.TimePosition = desired
	elseif math.abs(drift) > 0.025 then
		track.TimePosition += drift * CONFIG.AnimationSoftSyncAlpha
	end
end

local function syncActionTrack(
	track: AnimationTrack?,
	speed: number?,
	renderTime: number,
	looped: boolean,
	startedAt: number?,
	localStartedAt: number?
): boolean
	if not track then
		return false
	end

	local resolvedSpeed = speed or 1
	track:AdjustSpeed(resolvedSpeed)

	if not looped then
		if track.Length <= 0 then
			return false
		end

		local localAge = os.clock() - (localStartedAt or os.clock())
		local minVisibleSeconds = CONFIG.MinActionVisibleSeconds or 0.18
		local localDuration = math.max(minVisibleSeconds, track.Length / math.max(0.001, math.abs(resolvedSpeed)))

		if localAge >= localDuration or not track.IsPlaying then
			return localAge >= minVisibleSeconds
		end

		return false
	end

	if startedAt then
		syncTrack(track, startedAt, speed, renderTime, looped)
	end

	return false
end

local function isAirMode(mode: string?): boolean
	return mode == PresentationTypes.MovementModes.Jump
		or mode == PresentationTypes.MovementModes.Fall
end

local function getBallisticAirY(a: Snapshot, b: Snapshot, alpha: number, renderTime: number): number
	local interpolatedY = a.rootCFrame.Position.Y + (b.rootCFrame.Position.Y - a.rootCFrame.Position.Y) * alpha
	if not CONFIG.AirBallisticVertical then
		return interpolatedY
	end

	if a == b then
		return interpolatedY
	end

	local y0 = a.rootCFrame.Position.Y
	local y1 = b.rootCFrame.Position.Y
	local overshoot = CONFIG.AirVerticalOvershootStuds or 1.25
	local minY = math.min(y0, y1) - overshoot
	local maxY = math.max(y0, y1) + overshoot
	local dt = math.max(0, renderTime - a.serverTime)
	local gravity = Workspace.Gravity * (CONFIG.AirGravityScale or 1)
	local baseY = y0
	local velocityY = a.rootVelocity.Y
	local ballisticY = baseY + (velocityY * dt) - (0.5 * gravity * dt * dt)
	local boundedBallisticY = math.clamp(ballisticY, minY, maxY)
	local correction = interpolatedY - boundedBallisticY

	if math.abs(correction) >= CONFIG.AirVerticalHardSnapStuds then
		return interpolatedY
	end

	return boundedBallisticY + correction * CONFIG.AirVerticalCorrectionAlpha
end

local function blendVisualCFrame(current: CFrame, target: CFrame, movementMode: string, verticalOverride: number?): CFrame
	local alpha = if isAirMode(movementMode) then CONFIG.AirVisualCFrameLerpAlpha else CONFIG.VisualCFrameLerpAlpha
	local blended = current:Lerp(target, alpha)

	if verticalOverride then
		local pos = blended.Position
		blended = CFrame.new(Vector3.new(pos.X, verticalOverride, pos.Z)) * blended.Rotation
	elseif CONFIG.SnapAirVertical and isAirMode(movementMode) then
		local pos = blended.Position
		local targetPos = target.Position
		blended = CFrame.new(Vector3.new(pos.X, targetPos.Y, pos.Z)) * blended.Rotation
	end

	return blended
end

local function makeRecord(): RemoteRecord
	return {
		buffer = {},
		lastSeq = 0,
		proxy = nil,
		sourceCharacter = nil,
		sourceConnections = {},
		rebuildAt = nil,
		locomotion = {
			token = nil,
			animationId = nil,
			track = nil,
		},
		action = {
			token = nil,
			animationId = nil,
			track = nil,
		},
		fallbackAction = nil,
		hiddenCharacter = nil,
		lastLocomotionDebugToken = nil,
		lastActionDebugToken = nil,
	}
end

local function disconnectSourceConnections(record: RemoteRecord)
	for _, connection in ipairs(record.sourceConnections) do
		connection:Disconnect()
	end
	table.clear(record.sourceConnections)
end

function PresentationService:_getRecord(userId: string): RemoteRecord
	local record = self._records[userId]
	if not record then
		record = makeRecord()
		self._records[userId] = record
	end
	return record
end

function PresentationService:_removeProxy(record: RemoteRecord)
	stopTrack(record.locomotion, 0)
	stopTrack(record.action, 0)
	record.fallbackAction = nil
	disconnectSourceConnections(record)

	if record.proxy then
		record.proxy:Destroy()
		record.proxy = nil
	end

	if record.hiddenCharacter then
		setCharacterHidden(record.hiddenCharacter, false)
	end
	record.sourceCharacter = nil
	record.hiddenCharacter = nil
	record.rebuildAt = nil
end

function PresentationService:_requestRebuild(record: RemoteRecord, delaySeconds: number?)
	record.rebuildAt = math.min(record.rebuildAt or math.huge, os.clock() + (delaySeconds or 0.12))
end

function PresentationService:_watchSourceCharacter(record: RemoteRecord, character: Model)
	disconnectSourceConnections(record)

	table.insert(record.sourceConnections, character.DescendantAdded:Connect(function(descendant)
		if descendant:IsA("Accessory")
			or descendant:IsA("Model")
			or descendant:IsA("BasePart")
			or descendant:IsA("Weld")
			or descendant:IsA("WeldConstraint")
			or descendant:IsA("Motor6D")
		then
			self:_requestRebuild(record, 0.18)
		end
	end))

	table.insert(record.sourceConnections, character.DescendantRemoving:Connect(function(descendant)
		if descendant:IsA("Accessory") or descendant:IsA("Model") or descendant:IsA("BasePart") then
			self:_requestRebuild(record, 0.18)
		end
	end))

	for _, attributeName in ipairs({
		"PrimaryWeaponID",
		"SecondaryWeaponID",
		"ActiveStance",
		"SaberColor",
		"CurrentForm",
		"Name",
		"Surname",
		"SpawnProtected",
		"IFrame",
		"IFrames",
	}) do
		table.insert(record.sourceConnections, character:GetAttributeChangedSignal(attributeName):Connect(function()
			self:_requestRebuild(record, 0.08)
		end))
	end
end

function PresentationService:_ensureProxy(userId: string, record: RemoteRecord): Model?
	local player = getPlayerFromUserId(userId)
	local character = player and player.Character
	if not character or not character.Parent or not getRoot(character) then
		self:_removeProxy(record)
		return nil
	end

	if record.rebuildAt and os.clock() >= record.rebuildAt then
		self:_removeProxy(record)
	end

	if record.proxy and record.sourceCharacter == character and record.proxy.Parent then
		return record.proxy
	end

	self:_removeProxy(record)

	setCharacterHidden(character, false)
	local previousArchivable = character.Archivable
	character.Archivable = true
	local proxy = character:Clone()
	character.Archivable = previousArchivable

	proxy.Name = CONFIG.ProxyNamePrefix .. userId
	proxy:SetAttribute("PresentationProxy", true)
	proxy:SetAttribute("SourceUserId", userId)
	proxy.Parent = self._proxyFolder or getProxyFolder()
	prepareProxy(proxy)
	AnimationWarmup.WarmCharacter(proxy, "presentation " .. userId)

	record.proxy = proxy
	record.sourceCharacter = character
	record.hiddenCharacter = character
	self:_watchSourceCharacter(record, character)

	if CONFIG.HideRemoteCharacters then
		setCharacterHidden(character, true)
	end

	return proxy
end

function PresentationService:GetProxyForCharacter(character: Instance?): Model?
	if not character or not character:IsA("Model") then
		return nil
	end

	local owner = Players:GetPlayerFromCharacter(character)
	if not owner or owner == LOCAL_PLAYER then
		return nil
	end

	local record = self._records[tostring(owner.UserId)]
	return record and record.proxy or nil
end

function PresentationService:EnsureProxyForCharacter(character: Instance?): Model?
	if not character or not character:IsA("Model") then
		return nil
	end

	local owner = Players:GetPlayerFromCharacter(character)
	if not owner or owner == LOCAL_PLAYER then
		return nil
	end

	local record = self:_getRecord(tostring(owner.UserId))
	return self:_ensureProxy(tostring(owner.UserId), record)
end

function PresentationService:_pushSnapshot(snapshot: Snapshot)
	if tostring(snapshot.ownerUserId) == tostring(LOCAL_PLAYER.UserId) then
		return
	end

	local record = self:_getRecord(tostring(snapshot.ownerUserId))
	if snapshot.seq <= record.lastSeq then
		self._droppedSnapshots += 1
		if self._proxyFolder then
			self._proxyFolder:SetAttribute("DroppedSnapshots", self._droppedSnapshots)
		end
		return
	end
	record.lastSeq = snapshot.seq
	self._receivedSnapshots += 1
	if self._proxyFolder then
		self._proxyFolder:SetAttribute("ReceivedSnapshots", self._receivedSnapshots)
	end

	table.insert(record.buffer, snapshot)
	table.sort(record.buffer, function(a, b)
		return a.serverTime < b.serverTime
	end)

	local cutoff = Workspace:GetServerTimeNow() - CONFIG.MaxBufferSeconds
	while #record.buffer > 2 and record.buffer[1].serverTime < cutoff do
		table.remove(record.buffer, 1)
	end
end

function PresentationService:_sample(record: RemoteRecord, renderTime: number): (Snapshot?, Snapshot?, number)
	local buffer = record.buffer
	if #buffer == 0 then
		return nil, nil, 0
	end

	if #buffer == 1 or renderTime <= buffer[1].serverTime then
		return buffer[1], buffer[1], 0
	end

	for i = 1, #buffer - 1 do
		local a = buffer[i]
		local b = buffer[i + 1]
		if renderTime >= a.serverTime and renderTime <= b.serverTime then
			local span = math.max(1 / 240, b.serverTime - a.serverTime)
			return a, b, math.clamp((renderTime - a.serverTime) / span, 0, 1)
		end
	end

	local latest = buffer[#buffer]
	return latest, latest, 0
end

function PresentationService:_renderRecord(userId: string, record: RemoteRecord, renderTime: number, updateTransform: boolean, updateAnimation: boolean)
	local proxy = self:_ensureProxy(userId, record)
	if not proxy then
		return
	end

	if record.hiddenCharacter and CONFIG.HideRemoteCharacters then
		setCharacterHidden(record.hiddenCharacter, true)
	end
	syncProtectionHighlight(record.sourceCharacter, proxy)

	local a, b, alpha = self:_sample(record, renderTime)
	if not a or not b then
		return
	end

	if updateTransform then
		local root = getRoot(proxy)
		if root then
			local targetCFrame = if a == b then a.rootCFrame else a.rootCFrame:Lerp(b.rootCFrame, alpha)
			local verticalOverride = if isAirMode(b.movementMode) then getBallisticAirY(a, b, alpha, renderTime) else nil
			if self._proxyFolder then
				self._proxyFolder:SetAttribute("LastCorrectionStuds", (root.Position - targetCFrame.Position).Magnitude)
			end
			root.CFrame = blendVisualCFrame(root.CFrame, targetCFrame, b.movementMode, verticalOverride)
		end
	end

	if not updateAnimation then
		return
	end

	if b.locomotionAnimationId and b.locomotionToken then
		local locomotionPriority = b.locomotionPriority or Enum.AnimationPriority.Movement
		local locomotionLooped = b.locomotionLooped ~= false
		if CONFIG.DebugAnimationChanges and record.lastLocomotionDebugToken ~= b.locomotionToken then
			record.lastLocomotionDebugToken = b.locomotionToken
			print(
				"[Presentation Anim][Puppet]",
				"owner=", getDisplayName(userId),
				"type=Locomotion",
				"mode=", b.movementMode,
				"token=", b.locomotionToken,
				"id=", b.locomotionAnimationId,
				"speed=", b.locomotionSpeed,
				"looped=", locomotionLooped
			)
		end
		local track = playTrack(
			proxy,
			record.locomotion,
			b.locomotionToken,
			b.locomotionAnimationId,
			locomotionPriority,
			locomotionLooped,
			0.12,
			false
		)
		syncTrack(track, b.locomotionStartedAt, b.locomotionSpeed, renderTime, locomotionLooped)
	else
		stopTrack(record.locomotion, 0.12)
	end

	local actionAnimationId = b.actionAnimationId
	local actionToken = b.actionToken
	local actionStartedAt = b.actionStartedAt
	local actionSpeed = b.actionSpeed
	local actionLooped = b.actionLooped == true
	local actionPriority = b.actionPriority
	local actionTransitionTime = b.actionTransitionTime
	local actionTiming = b.actionTiming
	local actionStartTick = b.actionStartTick

	if record.endedActionToken and record.endedActionToken ~= actionToken then
		record.endedActionToken = nil
	end

	if record.fallbackAction and typeof(record.fallbackAction.expiresAt) == "number" and renderTime >= record.fallbackAction.expiresAt then
		record.fallbackAction = nil
		if not actionAnimationId then
			stopTrack(record.action, 0.08)
		end
	end

	if not actionAnimationId and record.fallbackAction then
		actionAnimationId = record.fallbackAction.animationId
		actionToken = record.fallbackAction.token
		actionStartedAt = record.fallbackAction.startedAt
		actionSpeed = record.fallbackAction.speed
		actionLooped = record.fallbackAction.looped == true
		actionPriority = record.fallbackAction.priority
		actionTransitionTime = record.fallbackAction.transitionTime
		actionTiming = record.fallbackAction.timing
		actionStartTick = record.fallbackAction.startTick
	end

	if actionToken and record.endedActionToken == actionToken then
		actionAnimationId = nil
		actionToken = nil
	end

	if actionAnimationId and actionToken then
		local priority = actionPriority or Enum.AnimationPriority.Action
		if CONFIG.DebugAnimationChanges and record.lastActionDebugToken ~= actionToken then
			record.lastActionDebugToken = actionToken
			print(
				"[Presentation Anim][Puppet]",
				"owner=", getDisplayName(userId),
				"type=Action",
				"state=", b.actionState,
				"token=", actionToken,
				"id=", actionAnimationId,
				"speed=", actionSpeed,
				"looped=", actionLooped
			)
		end
		local track = playTrack(
			proxy,
			record.action,
			actionToken,
			actionAnimationId,
			priority,
			actionLooped,
			actionTransitionTime or 0.08,
			not actionLooped
		)
		local reachedEnd = syncActionTrack(
			track,
			actionSpeed,
			renderTime,
			actionLooped,
			actionStartedAt,
			record.action.localStartedAt
		)
		if reachedEnd then
			record.endedActionToken = actionToken
		end
		if track and not actionLooped and not track.IsPlaying then
			record.fallbackAction = nil
			stopTrack(record.action, 0.05)
		end
	elseif record.action.track then
		if record.action.track.Looped or not record.action.track.IsPlaying then
			stopTrack(record.action, 0.1)
		end
	end

	updateParryRangeHighlight(
		proxy,
		b.actionState == PresentationTypes.ActionStates.Attack and actionAnimationId ~= nil,
		self._combatConfig,
		record.action.track,
		actionStartedAt,
		actionStartTick,
		actionSpeed,
		actionTiming,
		renderTime
	)
end

function PresentationService:SetCombatConfig(config: any)
	if typeof(config) ~= "table" then
		return
	end

	self._combatConfig.DefenderInputSettleCurve = config.DefenderInputSettleCurve or self._combatConfig.DefenderInputSettleCurve
	self._combatConfig.DefenderInputSettleMaxSeconds = config.DefenderInputSettleMaxSeconds or self._combatConfig.DefenderInputSettleMaxSeconds
	self._combatConfig.DefenderParryShiftCurve = config.DefenderParryShiftCurve or self._combatConfig.DefenderParryShiftCurve
	self._combatConfig.ParryWindowSeconds = config.ParryWindowSeconds or self._combatConfig.ParryWindowSeconds
	self._combatConfig.PerfectParryWindowSeconds = config.PerfectParryWindowSeconds or self._combatConfig.PerfectParryWindowSeconds
	self._combatConfig.ParryBaseGraceTicks = config.ParryBaseGraceTicks or self._combatConfig.ParryBaseGraceTicks
	self._combatConfig.ParryLatencyGraceStartRTT = config.ParryLatencyGraceStartRTT or self._combatConfig.ParryLatencyGraceStartRTT
	self._combatConfig.ParryMaxLatencyGraceSeconds = config.ParryMaxLatencyGraceSeconds or self._combatConfig.ParryMaxLatencyGraceSeconds
	self._combatConfig.ParryPreGraceMaxTicks = config.ParryPreGraceMaxTicks or self._combatConfig.ParryPreGraceMaxTicks
	self._combatConfig.DebugRTTOverrideMs = config.DebugRTTOverrideMs
	self._combatConfig.ServerNowTick = config.ServerNowTick or self._combatConfig.ServerNowTick
	self._combatConfig.ClientTickAtReceipt = config.ClientTickAtReceipt or self._combatConfig.ClientTickAtReceipt
end

function PresentationService:ApplyFallbackAnimation(rawData: any, sender: any)
	if not CONFIG.Enabled or typeof(rawData) ~= "table" then
		return
	end

	local userId = resolveSenderUserId(rawData, sender)
	if not userId or userId == tostring(LOCAL_PLAYER.UserId) then
		return
	end

	local record = self:_getRecord(userId)
	local action = actionToString(rawData.Action)
	local trackId = tostring(rawData.TrackId or rawData.ActionId or rawData.AnimationId or "RemoteAction")

	if action == "Stop" or action == "Completed" then
		if record.fallbackAction and record.fallbackAction.trackId == trackId then
			record.fallbackAction = nil
			stopTrack(record.action, tonumber(rawData.TransitionTime) or 0.1)
		end
		return
	end

	if action == "SpeedChange" then
		if record.fallbackAction and record.fallbackAction.trackId == trackId and rawData.Speed then
			record.fallbackAction.speed = tonumber(rawData.Speed) or record.fallbackAction.speed
		end
		return
	end

	if action ~= "Play" and action ~= "Swap" then
		return
	end

	if isLocomotionFallback(rawData, trackId) then
		return
	end

	if isSnapshotDrivenActionFallback(rawData, trackId, userId) then
		return
	end

	local animationId = PresentationTypes.NormalizeAnimationId(rawData.AnimationId)
	if not animationId then
		return
	end

	if record.action.track and record.action.animationId == animationId then
		return
	end

	local startedAt = if rawData.NoTimeSync == true
		then Workspace:GetServerTimeNow()
		else tonumber(rawData.StartServerTime) or tonumber(rawData.Time) or Workspace:GetServerTimeNow()
	local duration = tonumber(rawData.Duration)
		or tonumber(rawData.EstimatedDuration)
		or tonumber(rawData.ActionDuration)
		or (rawData.Looped == true and nil or 0.9)

	record.fallbackAction = {
		trackId = trackId,
		token = PresentationTypes.MakeActionToken("Fallback", trackId, animationId),
		animationId = animationId,
		startedAt = startedAt,
		expiresAt = duration and (startedAt + math.max(0.05, duration)) or nil,
		speed = tonumber(rawData.BaseSpeed) or tonumber(rawData.Speed) or 1,
		looped = rawData.Looped == true,
		priority = getAnimationPriority(rawData.Priority) or Enum.AnimationPriority.Action,
		transitionTime = tonumber(rawData.TransitionTime) or 0.08,
		timing = rawData.MoveTiming,
		startTick = rawData.StartTick,
	}
end

function PresentationService:Render(updateTransform: boolean?, updateAnimation: boolean?)
	local renderTime = Workspace:GetServerTimeNow() - CONFIG.InterpolationDelaySeconds
	for userId, record in pairs(self._records) do
		self:_renderRecord(userId, record, renderTime, updateTransform ~= false, updateAnimation ~= false)
	end
end

function PresentationService:Init()
	if self._initialized or not CONFIG.Enabled then
		return
	end
	self._initialized = true
	self._proxyFolder = getProxyFolder()
	AnimationWarmup.PreloadAnimations(nil, "presentation")

	local remotes = ReplicatedStorage:WaitForChild("Remotes", 10)
	if not remotes then
		warn("[PresentationService] Remotes folder missing; remote presentation disabled.")
		return
	end

	local remote = remotes:WaitForChild(CONFIG.RemoteName, 10)
	if not remote or not remote:IsA("UnreliableRemoteEvent") then
		warn("[PresentationService] PresentationSnapshot remote missing; remote presentation disabled.")
		return
	end

	remote.OnClientEvent:Connect(function(snapshot)
		if typeof(snapshot) ~= "table" or snapshot.schemaVersion ~= PresentationTypes.SchemaVersion then
			return
		end
		self:_pushSnapshot(snapshot :: Snapshot)
	end)

	Players.PlayerRemoving:Connect(function(player)
		local record = self._records[tostring(player.UserId)]
		if record then
			self:_removeProxy(record)
			self._records[tostring(player.UserId)] = nil
		end
	end)

	RunService.PreAnimation:Connect(function()
		self:Render(false, true)
	end)

	RunService.PreRender:Connect(function()
		self:Render(true, false)
	end)
end

return PresentationService
