--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local StarterPlayer = game:GetService("StarterPlayer")

local CombatConfig = require(ReplicatedStorage.Shared.combat.CombatNetConfig)
local AnimationHandler = require(ReplicatedStorage.Shared.animationHandler.animations)
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local Network = require(Players.LocalPlayer.PlayerScripts.Client.services.NetworkService.client)
local SpeedService = require(ReplicatedStorage.Shared.speed.speed)
local FXManager = require(ReplicatedStorage.Shared.fx.fxManager)
local SharedHitbox = require(ReplicatedStorage.Shared.hitbox.SharedHitbox)
local FormsData = require(ReplicatedStorage.Shared.metaData.data.forms)
local weapons = require(ReplicatedStorage.Shared.metaData.data.weapons)
local WeaponData = require(ReplicatedStorage.Shared.metaData.data.weapons)
local CombatReconciler = require(Players.LocalPlayer.PlayerScripts.Client.services.NetworkService.prediction.CombatReconciler)
local ActionEffectReconciler = require(Players.LocalPlayer.PlayerScripts.Client.services.NetworkService.prediction.ActionEffectReconciler)
local CombatLockService = require(ReplicatedStorage.Shared.combat.CombatLockService)
local CombatantUtil = require(ReplicatedStorage.Shared.combat.CombatantUtil)
local Cooldowns = require(ReplicatedStorage.Shared.cooldown.cooldowns)
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

local Vanguard = {}

local PendingActions = {}
local PredictedFX = {}
local PredictedContactTasks = {}
local PredictedParryBuckets = {}

Vanguard.PendingActions = PendingActions
Vanguard.PredictedFX = PredictedFX
Vanguard.PredictedContactTasks = PredictedContactTasks
Vanguard.PredictedParryBuckets = PredictedParryBuckets

local SWING_RESET_TIME = 1.45
local AERIAL_COOLDOWN = 2
local CRIT_COOLDOWN = 3
local DEFENSE_CONFIG = GameConfig.Combat.Defense
local PARRY_COOLDOWN = DEFENSE_CONFIG.ParryCooldownSeconds
local PARRY_WINDOW = DEFENSE_CONFIG.ParryWindowSeconds
local FORM_NAME = "Vanguard"
local PREDICTED_CONTACT_DELAY = 0.05
local PRIMARY_BUFFER_TIME = 0.4
local PARRIED_RECOVERY_TIME = 0.7
local PARRY_RELEASE_GRACE = 0.1
local CLASH_ACTIVE_TIME = 0.1
local AERIAL_MIN_VY = -12
local AERIAL_MIN_GROUND_CLEARANCE = 2.25
local AERIAL_GROUND_RAY_LENGTH = 7
local PRIMARY_HIT_CONFIRM_FALLBACK_DELAY = 0.22
local HEAVY_HIT_CONFIRM_FALLBACK_DELAY = 0.35

Vanguard.PARRIED_RECOVERY_TIME = PARRIED_RECOVERY_TIME

local DEBUG_M1 = false
local function M1Debug(...)
	if DEBUG_M1 then print("[M1 DEBUG]", ...) end
end

local swingNum = 1
local comboId = 0
local blockHeld = false
local followUpWindow = false
local HitboxModule = nil
local predictedLockUntil = 0
local parryLockEndsAt = 0
local bufferedPrimaryUntil = 0
local bufferedPrimaryCharacter: Model? = nil
local primaryBufferTask: thread? = nil
local parryLocked = false
local localClashToken = 0
local serverStunned = false
local parryLockToken = 0
local localActionActive = false
local serverActionActive = false
local parrySucceeded = false
local forcedBlockActive = false
local forcedBlockUntil = 0
local forcedBlockTask: thread? = nil
local parryWindowToken = 0
local primaryActionToken = 0
local lastPrimaryStartedAt = 0
local primaryBufferOpensAt = 0

local function StartCritCooldown()
	Cooldowns:StartCooldown("Crit", CRIT_COOLDOWN)
	local character = Players.LocalPlayer.Character
	if character then
		character:SetAttribute("CritCooldownSlot", character:GetAttribute("EquippedWeaponSlot"))
	end
end

local function StartAerialCooldown()
	Cooldowns:StartCooldown("Aerial", AERIAL_COOLDOWN)
end

local function StartParryCooldown()
	Cooldowns:StartCooldown("Parry", PARRY_COOLDOWN)
end

local function TryPlayActionVisuals(selfRef: any, character: Model, actionName: string, data: any)
	local playActionVisuals = selfRef and selfRef.PlayActionVisuals
	if typeof(playActionVisuals) ~= "function" then
		playActionVisuals = Vanguard.PlayActionVisuals
	end
	if typeof(playActionVisuals) ~= "function" then
		return
	end

	local ok, err = pcall(function()
		playActionVisuals(selfRef or Vanguard, character, actionName, data)
	end)
	if not ok then
		warn(("[Vanguard] Failed to play %s visuals: %s"):format(actionName, tostring(err)))
	end
end

local function GetSaberColor(char: Model): any
	return char:GetAttribute("SaberColor") or "Blue"
end

local function GetPrimaryStartInterval(): number
	return 0.22
end

local function GetPrimaryBufferedReleasePadding(): number
	return 0.03
end

local function GetPrimaryBufferOpenAlpha(): number
	return 0.85
end

local function AdvanceLightComboAfterSwingStart(usedSwingName: string)
	if usedSwingName == "Aerial" then
		swingNum = 1
		comboId += 1
		return
	end

	local usedSwingNumber = tonumber(string.match(usedSwingName, "^Swing(%d+)$"))
	if not usedSwingNumber then
		return
	end

	comboId += 1
	local currentComboId = comboId
	swingNum = (usedSwingNumber < 4) and (usedSwingNumber + 1) or 1

	task.delay(SWING_RESET_TIME, function()
		if comboId == currentComboId then
			swingNum = 1
		end
	end)
end

Vanguard.predictedLockUntil = predictedLockUntil
Vanguard.parryLockEndsAt = parryLockEndsAt
Vanguard.parryLocked = parryLocked
Vanguard.serverStunned = serverStunned
Vanguard.parryLockToken = parryLockToken

local FormAnimations = ReplicatedStorage.Animations.Forms[FORM_NAME]
local Animations = {
	Swing1 = FormAnimations:FindFirstChild("Swing1"),
	Swing2 = FormAnimations:FindFirstChild("Swing2"),
	Swing3 = FormAnimations:FindFirstChild("Swing3"),
	Swing4 = FormAnimations:FindFirstChild("Swing4"),
	Aerial = FormAnimations:FindFirstChild("AerialSlash"),
	Block = FormAnimations:FindFirstChild("Block"),
	Parry = FormAnimations:FindFirstChild("Parry"),
	Heavy = FormAnimations:FindFirstChild("HeavySwing"),
	CritFollowUp = FormAnimations:FindFirstChild("CritFollowUp"),
	Parried = FormAnimations:FindFirstChild("Parried"),
}

local function SendBlockEnd()
	Network:SendAction("Combat", "Block", {
		Category = "forms",
		Style = "Vanguard",
		Stage = "End",
		timestamp = workspace:GetServerTimeNow(),
	})
end

local function MakeActionKeyFromTimestamp(ts: number?): string?
	if ts == nil then return nil end
	local n = tonumber(ts)
	if not n then return nil end
	return tostring(math.floor(n * 1000 + 0.5))
end

local function GetGroundClearance(character: Model, root: BasePart): number
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude

	local debris = workspace:FindFirstChild("Debris")
	if debris then
		params.FilterDescendantsInstances = { character, debris }
	else
		params.FilterDescendantsInstances = { character }
	end

	local hit = workspace:Raycast(root.Position, Vector3.new(0, -AERIAL_GROUND_RAY_LENGTH, 0), params)
	if hit then
		return (root.Position - hit.Position).Magnitude
	end

	return math.huge
end

local function CleanDistance(distance: number): number?
	if distance == math.huge or distance ~= distance then
		return nil
	end
	return distance
end

local function GetAerialM1Info(character: Model, humanoid: Humanoid, root: BasePart)
	local floorAir = humanoid.FloorMaterial == Enum.Material.Air
	local humanoidState = humanoid:GetState()
	local airborneState = humanoidState == Enum.HumanoidStateType.Freefall
		or humanoidState == Enum.HumanoidStateType.FallingDown
	local verticalVelocity = root.AssemblyLinearVelocity.Y
	local groundClearance = GetGroundClearance(character, root)
	local allowed = (floorAir or airborneState) and verticalVelocity >= AERIAL_MIN_VY

	return allowed, {
		FloorAir = floorAir,
		AirborneState = airborneState,
		HumanoidState = tostring(humanoidState),
		VerticalVelocity = verticalVelocity,
		GroundClearance = CleanDistance(groundClearance),
		MinGroundClearance = AERIAL_MIN_GROUND_CLEARANCE,
		MinVerticalVelocity = AERIAL_MIN_VY,
	}
end

local function SetClientClashWindow(value: boolean?)
	StateManager:SetClientState("ClashWindow", value)
end

local function SyncActionState()
	StateManager:SetClientState("Action", (localActionActive or serverActionActive) and true or nil)
end

local function SyncPredictedLockState()
	Vanguard.predictedLockUntil = predictedLockUntil
	Vanguard.parryLockEndsAt = parryLockEndsAt
	Vanguard.parryLocked = parryLocked
	Vanguard.serverStunned = serverStunned
	Vanguard.parryLockToken = parryLockToken
end

local function IsPredictedLocked(now: number?): boolean
	now = now or os.clock()
	if parryLocked then return true end
	if now < parryLockEndsAt then return true end
	if now < predictedLockUntil then return true end
	return false
end

function Vanguard:IsLocallyActionBlocked()
	if serverStunned then return true end
	if IsPredictedLocked() then return true end

	local character = Players.LocalPlayer.Character
	if character then
		if character:GetAttribute("SpawnProtected") == true
			or character:GetAttribute("BlockBroken") == true
			or character:GetAttribute("Dead") == true
		then
			return true
		end
	end

	local blockingStates = {
		"SpawnProtected",
		"Stunned",
		"Stun",
		"Dead",
		"Locked",
		"BlockBroken",
		"Knocked",
		"BeingGripped",
		"DeathBlowState",
		"Ragdoll",
	}

	for _, stateName in ipairs(blockingStates) do
		if StateManager:GetClientState(stateName) then
			return true
		end
	end

	return false
end

function Vanguard:TryReleasePredictedLock()
	if serverStunned then return end
	if IsPredictedLocked() then return end
	StateManager:SetClientState("Interrupted", nil)
	SyncPredictedLockState()
	self:TryConsumePrimaryBuffer()
end

function Vanguard:ApplyPredictedLock(duration: number)
	local now = os.clock()
	predictedLockUntil = math.max(predictedLockUntil, now + duration)
	StateManager:SetClientState("Interrupted", true)
	SyncPredictedLockState()
	task.delay(duration, function()
		self:TryReleasePredictedLock()
	end)
end

function Vanguard:SetServerStunned(value: boolean)
	serverStunned = value
	StateManager:SetClientState("Stunned", value and true or nil)
	if value then
		StateManager:SetClientState("Interrupted", nil)
	end
	SyncPredictedLockState()
	if not value then
		self:TryReleasePredictedLock()
	end
end

function Vanguard:SetLocalActionActive(value: boolean)
	localActionActive = value
	SyncActionState()
end

function Vanguard:SetServerActionActive(value: boolean)
	serverActionActive = value
	SyncActionState()
end

function Vanguard:IsActionActive(): boolean
	return localActionActive or serverActionActive
end

function Vanguard:ResetLightCombo()
	swingNum = 1
	comboId += 1
end

function Vanguard:CancelPredictedContact(bucketKey: string, targetId: any)
	local bucket = PredictedContactTasks[bucketKey]
	if not bucket then return end
	local key = tostring(targetId)
	local taskRef = bucket[key]
	if taskRef then
		task.cancel(taskRef)
		bucket[key] = nil
	end
	if not next(bucket) then
		PredictedContactTasks[bucketKey] = nil
	end
end

local function CancelPredictedContactBucket(bucketKey: string)
	local bucket = PredictedContactTasks[bucketKey]
	if not bucket then return end
	local captured = bucket
	PredictedContactTasks[bucketKey] = nil
	for _, taskRef in pairs(captured) do
		task.cancel(taskRef)
	end
end

local function PlayNeutralContactFX(attackerChar: Model, targetChar: Model, attackerWeaponID: any, weaponName: string)
	FXManager.Play(weaponName .. "FX", targetChar, {
		Type = "NeutralContact",
		WeaponID = attackerWeaponID,
	})
end

local function SchedulePredictedContact(character: Model, targetChar: Model, attackerWeaponID: any, weaponName: string, bucketKey: string, targetId: any)
	PredictedContactTasks[bucketKey] = PredictedContactTasks[bucketKey] or {}
	local key = tostring(targetId)
	if PredictedContactTasks[bucketKey][key] then
		task.cancel(PredictedContactTasks[bucketKey][key])
	end
	local capturedBucket = PredictedContactTasks[bucketKey]
	PredictedContactTasks[bucketKey][key] = task.delay(PREDICTED_CONTACT_DELAY, function()
		if PredictedContactTasks[bucketKey] ~= capturedBucket then return end
		if capturedBucket[key] == nil then return end
		PlayNeutralContactFX(character, targetChar, attackerWeaponID, weaponName)
		capturedBucket[key] = nil
		if not next(capturedBucket) then
			PredictedContactTasks[bucketKey] = nil
		end
	end)
end

function Vanguard:ClearForcedBlock()
	forcedBlockActive = false
	forcedBlockUntil = 0
	if forcedBlockTask then
		task.cancel(forcedBlockTask)
		forcedBlockTask = nil
	end
end

function Vanguard:ConfirmParrySuccess(character: Model?)
	parrySucceeded = true
	parryWindowToken += 1
	if DEFENSE_CONFIG.ParrySuccessClearsCooldown ~= false then
		Cooldowns:ClearLocal("Parry")
	end
	self:ClearForcedBlock()
	StateManager:SetClientState("Parrying", nil)
	if blockHeld and character then
		self:SetLocalActionActive(false)
		self:StartLocalBlock(character)
	else
		StateManager:SetClientState("Action", nil)
		self:SetLocalActionActive(false)
	end
end

function Vanguard:ParrySuccess()
	self:ConfirmParrySuccess(Players.LocalPlayer.Character)
end

function Vanguard:IsForcedBlocking(): boolean
	return forcedBlockActive and os.clock() < forcedBlockUntil
end

function Vanguard:StartLocalBlock(character: Model)
	if StateManager:GetClientState("Blocking") then return end

	StateManager:SetClientState("Parrying", nil)
	StateManager:SetClientState("Blocking", true)
	SpeedService:AddModifier(character, "BlockSlow", "Base", 6, 100)
	Network:SendAction("Combat", "Block", {
		Category = "forms",
		Style = "Vanguard",
		Stage = "Start",
		timestamp = workspace:GetServerTimeNow(),
	})

	local animHandler = AnimationHandler.GetShared()
	animHandler:LoadAnimation(Animations.Block)
	animHandler:PlayAnimation(Animations.Block.Name, 1, 0.1, 1, nil, nil)
end

function Vanguard:ExpireLocalParry(character: Model, token: number)
	task.delay(PARRY_WINDOW, function()
		if token ~= parryWindowToken then return end
		if not StateManager:GetClientState("Parrying") then return end

		StateManager:SetClientState("Parrying", nil)
		if blockHeld then
			self:StartLocalBlock(character)
		else
			self:SetLocalActionActive(false)
		end
	end)
end

local CleanupActions = {
	["Primary"] = function(character)
		M1Debug("Cleanup Primary CALLED")
		primaryActionToken += 1
		local AnimHandler = AnimationHandler.GetShared()
		AnimHandler:StopAnimation(Animations.Swing1.Name)
		AnimHandler:StopAnimation(Animations.Swing2.Name)
		AnimHandler:StopAnimation(Animations.Swing3.Name)
		AnimHandler:StopAnimation(Animations.Swing4.Name)
		AnimHandler:StopAnimation(Animations.Aerial.Name)
		if Animations.Parried then
			AnimHandler:StopAnimation(Animations.Parried.Name)
		end
		SpeedService:RemoveModifier(character, "SwingSlow")
		StateManager:SetClientState("Swinging", nil)
		Vanguard:SetLocalActionActive(false)
		SetClientClashWindow(nil)
		for bucketKey, action in pairs(PendingActions) do
			if action.Type == "Primary" then
				CancelPredictedContactBucket(bucketKey)
			end
		end
	end,

	["Secondary"] = function(character)
		local AnimHandler = AnimationHandler.GetShared()
		AnimHandler:StopAnimation(Animations.Heavy.Name)
		AnimHandler:StopAnimation(Animations.CritFollowUp.Name)
		followUpWindow = false
		StateManager:SetClientState("Critical", nil)
		Vanguard:SetLocalActionActive(false)
		StateManager:SetClientState("Locked", nil)
		SetClientClashWindow(nil)
		for bucketKey, action in pairs(PendingActions) do
			if action.Type == "Secondary" then
				CancelPredictedContactBucket(bucketKey)
			end
		end
	end,

	["Tertiary"] = function(character)
		task.wait(0.001)
		local AnimHandler = AnimationHandler.GetShared()
		AnimHandler:StopAnimation(Animations.Block.Name)
		AnimHandler:StopAnimation(Animations.Parry.Name)
		SpeedService:RemoveModifier(character, "BlockSlow")
		blockHeld = false
		parrySucceeded = false
		parryWindowToken += 1
		Vanguard:ClearForcedBlock()
		StateManager:SetClientState("Parrying", nil)
		StateManager:SetClientState("Blocking", nil)
		Vanguard:SetLocalActionActive(false)
		StateManager:SetClientState("Locked", nil)
	end,

	["Parry"] = function(character)
		local AnimHandler = AnimationHandler.GetShared()
		AnimHandler:StopAnimation(Animations.Parry.Name)
		StateManager:SetClientState("Parrying", nil)
	end,
}

function Vanguard:ForceUnblock()
	local char = Players.LocalPlayer.Character
	if not char then return end
	self:ClearForcedBlock()
	parrySucceeded = false
	if StateManager:GetClientState("Blocking") or blockHeld then
		local wasBlocking = StateManager:GetClientState("Blocking")
		blockHeld = false
		SpeedService:RemoveModifier(char, "BlockSlow")
		AnimationHandler.GetShared():StopAnimation(Animations.Block.Name, 0.05)
		StateManager:SetClientState("Blocking", nil)
		StateManager:SetClientState("Parrying", nil)
		StateManager:SetClientState("Locked", nil)
		self:SetLocalActionActive(false)
		if wasBlocking then
			Network:SendAction("Combat", "Block", {
				Category = "forms",
				Style = "Vanguard",
				Stage = "End",
				timestamp = workspace:GetServerTimeNow(),
			})
		end
	end
end

function Vanguard:OpenLocalClashWindow()
	localClashToken += 1
	local token = localClashToken
	SetClientClashWindow(true)
	task.delay(CLASH_ACTIVE_TIME, function()
		if token ~= localClashToken then return end
		SetClientClashWindow(nil)
	end)
end

function Vanguard:CloseLocalClashWindow()
	localClashToken += 1
	SetClientClashWindow(nil)
end

function Vanguard:CancelAllLocal(character: Model)
	self:ResetLightCombo()
	CleanupActions.Primary(character)
	CleanupActions.Secondary(character)
	CleanupActions.Tertiary(character)
	self:ForceUnblock()
	self:CloseLocalClashWindow()
end

function Vanguard:ClearPrimaryBuffer()
	bufferedPrimaryUntil = 0
	bufferedPrimaryCharacter = nil
	if primaryBufferTask then
		task.cancel(primaryBufferTask)
		primaryBufferTask = nil
	end
end

function Vanguard:CanStartAction(character)
	if StateManager:GetClientState("SpawnProtected") or (character and character:GetAttribute("SpawnProtected") == true) then return false end
	if not StateManager:GetClientState("Equipped") then return false end
	if not StateManager:GetClientState("Ignited") then return false end
	if CombatLockService:BlocksNewActions() then return false end
	if self:IsLocallyActionBlocked() then return false end
	return true
end

function Vanguard:CanStartPrimaryAction(character)
	if StateManager:GetClientState("SpawnProtected") or (character and character:GetAttribute("SpawnProtected") == true) then return false end
	if not StateManager:GetClientState("Equipped") then return false end
	if not StateManager:GetClientState("Ignited") then return false end
	if CombatLockService:ShouldForceCancel() then return false end
	if self:IsLocallyActionBlocked() then return false end

	local lockState = CombatLockService:GetHighestActiveLock()
	if lockState and lockState ~= "Action" then
		return false
	end

	return true
end

function Vanguard:CanBufferAction(character, actionName: string): boolean
	if actionName ~= "Primary" then
		return false
	end

	if not self:CanStartPrimaryAction(character) then
		return false
	end

	return localActionActive and os.clock() >= primaryBufferOpensAt
end

function Vanguard:CanContinueAction(character)
	if StateManager:GetClientState("SpawnProtected") or (character and character:GetAttribute("SpawnProtected") == true) then return false end
	if not StateManager:GetClientState("Equipped") then return false end
	if not StateManager:GetClientState("Ignited") then return false end
	if CombatLockService:ShouldForceCancel() then return false end
	if self:IsLocallyActionBlocked() then return false end
	return true
end

function Vanguard:TryConsumePrimaryBuffer()
	if os.clock() > bufferedPrimaryUntil then
		self:ClearPrimaryBuffer()
		return
	end

	local character = bufferedPrimaryCharacter
	if not character or not character.Parent then
		self:ClearPrimaryBuffer()
		return
	end

	if self:IsLocallyActionBlocked() then return end
	if localActionActive then return end
	if os.clock() - lastPrimaryStartedAt < GetPrimaryStartInterval() then return end
	if not self:CanStartPrimaryAction(character) then return end

	self:ClearPrimaryBuffer()
	self:Primary(character)
end

local function BufferPrimary(character: Model)
	if os.clock() < primaryBufferOpensAt then
		return
	end

	bufferedPrimaryUntil = math.max(bufferedPrimaryUntil, os.clock() + PRIMARY_BUFFER_TIME)
	bufferedPrimaryCharacter = character
	if primaryBufferTask then task.cancel(primaryBufferTask) end
	primaryBufferTask = task.delay(PRIMARY_BUFFER_TIME, function()
		primaryBufferTask = nil
		Vanguard:TryConsumePrimaryBuffer()
	end)
end

local function SchedulePrimaryComboRelease(character: Model, track: AnimationTrack?, token: number, holdDuration: number?)
	task.spawn(function()
		local startedAt = os.clock()
		local length = 0.7

		if track then
			while track.Length <= 0 and track.IsPlaying and os.clock() - startedAt < 1 do
				task.wait()
			end
			if track.Length > 0 then
				length = track.Length
			end
		end

		local totalDuration = math.max(GetPrimaryStartInterval(), length + (holdDuration or 0))
		primaryBufferOpensAt = startedAt + (totalDuration * GetPrimaryBufferOpenAlpha())

		task.wait(totalDuration + GetPrimaryBufferedReleasePadding())

		if token ~= primaryActionToken then return end
		if not character or not character.Parent then return end
		if not localActionActive then return end

		localActionActive = false
		SpeedService:RemoveModifier(character, "SwingSlow")
		StateManager:SetClientState("Swinging", nil)
		SyncActionState()
		Vanguard:TryConsumePrimaryBuffer()
	end)
end

function Vanguard:StopAllAttackAnimations()
	local animHandler = AnimationHandler.GetShared()
	animHandler:StopAnimation(Animations.Swing1.Name)
	animHandler:StopAnimation(Animations.Swing2.Name)
	animHandler:StopAnimation(Animations.Swing3.Name)
	animHandler:StopAnimation(Animations.Swing4.Name)
	animHandler:StopAnimation(Animations.Aerial.Name)
	animHandler:StopAnimation(Animations.Heavy.Name)
	animHandler:StopAnimation(Animations.CritFollowUp.Name)
end

function Vanguard:PlayParriedReaction()
	if not Animations.Parried then return end
	local animHandler = AnimationHandler.GetShared()
	animHandler:LoadAnimation(Animations.Parried)
	animHandler:PlayAnimation(Animations.Parried.Name, 1, 0.05, 1, nil, nil)
end

function Vanguard:RefreshParryLock(duration: number)
	parryLockToken += 1
	local token = parryLockToken
	parryLocked = true
	StateManager:SetClientState("Interrupted", true)
	local now = os.clock()
	local finalDuration = duration + PARRY_RELEASE_GRACE
	parryLockEndsAt = math.max(parryLockEndsAt, now + finalDuration)
	predictedLockUntil = math.max(predictedLockUntil, now + finalDuration)
	SyncPredictedLockState()
	task.delay(finalDuration, function()
		if parryLockToken ~= token then return end
		parryLocked = false
		SyncPredictedLockState()
		self:TryReleasePredictedLock()
	end)
end

function Vanguard:ApplyLocalHitLock(duration: number)
	local now = os.clock()
	predictedLockUntil = math.max(predictedLockUntil, now + duration)
	StateManager:SetClientState("Interrupted", true)
	SyncPredictedLockState()
	local character = Players.LocalPlayer.Character
	if character then
		self:CancelAllLocal(character)
	end
	task.delay(duration, function()
		self:TryReleasePredictedLock()
	end)
end

local function ResetLocalCombatState(clearServerState: boolean?)
	table.clear(PendingActions)
	table.clear(PredictedFX)
	table.clear(PredictedParryBuckets)
	for _, bucket in pairs(PredictedContactTasks) do
		for _, taskRef in pairs(bucket) do
			task.cancel(taskRef)
		end
	end
	table.clear(PredictedContactTasks)
	Vanguard:ClearPrimaryBuffer()
	primaryActionToken += 1
	swingNum = 1
	comboId = 0
	Cooldowns:ClearLocal("Crit")
	Cooldowns:ClearLocal("Aerial")
	Cooldowns:ClearLocal("Parry")
	blockHeld = false
	followUpWindow = false
	HitboxModule = nil
	predictedLockUntil = 0
	parryLockEndsAt = 0
	parryLocked = false
	parryLockToken = 0
	localActionActive = false
	serverActionActive = false
	parrySucceeded = false
	Vanguard:ClearForcedBlock()
	StateManager:SetClientState("Action", nil)
	StateManager:SetClientState("Swinging", nil)
	StateManager:SetClientState("Critical", nil)
	StateManager:SetClientState("Locked", nil)
	StateManager:SetClientState("Blocking", nil)
	StateManager:SetClientState("Parrying", nil)
	StateManager:SetClientState("Interrupted", nil)
	if clearServerState then
		serverStunned = false
		StateManager:SetClientState("Stunned", nil)
	end
	SyncPredictedLockState()
	SyncActionState()
end

local function GetWeapon(char)
	local id = char:GetAttribute("EquippedWeaponID")
	if not id or id == "None" then return nil end
	local data = WeaponData[id]
	local modelName = data and data.Name or "Weapon1"
	return char:FindFirstChild(modelName) or char:FindFirstChild("Weapon1")
end

local CLIENT_POSTURE_FALLBACK = {
	BasePercent = 0.08,
	DamageScalar = 0.4,
}

local function ReadCombatProfile(source)
	if typeof(source) ~= "table" then
		return nil
	end
	return source.CombatProfile or source.Combat or source.PostureProfile or source.Posture
end

local function PredictBlockPostureDamage(targetChar, weaponData, formData)
	if typeof(weaponData) ~= "table" then
		return 0
	end

	local maxPosture = targetChar:GetAttribute("PostureMax")
		or targetChar:GetAttribute("MaxPosture")
		or targetChar:GetAttribute("Posture")
		or 0
	local baseDamage = weaponData.SwingDamage or 0
	local weaponCombat = ReadCombatProfile(weaponData)
	local formCombat = ReadCombatProfile(formData)
	local profile = CLIENT_POSTURE_FALLBACK

	if typeof(weaponCombat) == "table" and typeof(weaponCombat.PostureProfile) == "table" then
		profile = weaponCombat.PostureProfile
	elseif typeof(weaponCombat) == "table" then
		profile = weaponCombat
	end

	local percent = weaponData.PostureDamagePercent or profile.BasePercent or CLIENT_POSTURE_FALLBACK.BasePercent
	local scalar = weaponData.PostureDamageScalar or profile.DamageScalar or CLIENT_POSTURE_FALLBACK.DamageScalar
	local multiplier = weaponData.PostureDamageMultiplier or weaponData.PostureMultiplier or 1

	if typeof(formCombat) == "table" then
		multiplier *= formCombat.PostureDamageMultiplier or 1
	end

	return math.max(0, ((maxPosture * percent) + (baseDamage * scalar)) * multiplier)
end

local function PerformHitboxCheck(character, swingName, visual, bucketKey: string)
	if not HitboxModule then
		HitboxModule = SharedHitbox.new()
	end
	local formData = FormsData["FormNameIndex"][FORM_NAME]
	local hitboxParams = formData.Hitboxes[swingName] or formData.Hitboxes["Swing1"]
	if not hitboxParams then return {} end
	local offsetVector = Vector3.new(unpack(hitboxParams.HitboxOffset))
	local hitboxSize = Vector3.new(unpack(hitboxParams.HitboxSize))
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root then return {} end
	local hitboxCFrame = root.CFrame * CFrame.new(offsetVector)
	local hits = HitboxModule:CreateHitbox(character, {
		CFrame = hitboxCFrame,
		Size = hitboxSize,
		Filter = { character },
		Visualize = visual or false,
		IncludeNPCs = true,
		Creator = Players.LocalPlayer,
	})
	local predictedResults = {}
	local attackerWeaponID = character:GetAttribute("EquippedWeaponID")
	local weaponName = (WeaponData[attackerWeaponID] and WeaponData[attackerWeaponID].Name) or "EnergyBlade"
	PredictedFX[bucketKey] = PredictedFX[bucketKey] or {}
	for _, hit in ipairs(hits) do
		local targetChar = nil
		local targetId: any = nil
		local targetType = "NPC"
		if hit.Player then
			targetChar = hit.Player.Character
			targetId = hit.Player.UserId
			targetType = "Player"
		elseif hit.NPC then
			targetChar = hit.NPC
			targetId = CombatantUtil.GetCombatantIdFromCharacter(hit.NPC)
			targetType = "NPC"
		elseif hit.IsNPC and hit.Model then
			targetChar = hit.Model
			targetId = CombatantUtil.GetCombatantIdFromCharacter(hit.Model)
			targetType = "NPC"
		end
		if not targetChar or targetId == nil then continue end
		local defenderRoot = targetChar:FindFirstChild("HumanoidRootPart")
		if not defenderRoot then continue end
		local toAttacker = (root.Position - defenderRoot.Position).Unit
		local dot = toAttacker:Dot(defenderRoot.CFrame.LookVector)
		local hitType = "Hit"
		local isParrying = StateManager:IsInWindow(targetChar, "Parrying")
		local isBlocking = StateManager:IsInWindow(targetChar, "Blocking")
		local isDefenderClashing = StateManager:IsInWindow(targetChar, "ClashWindow")
		local isAttackerClashing = StateManager:GetClientState("ClashWindow") == true
		if isAttackerClashing and isDefenderClashing then
			hitType = "Clash"
		elseif isParrying and dot >= -0.4 then
			hitType = "Parry"
		elseif isBlocking and dot >= -0.4 then
			local weaponData = weapons[attackerWeaponID]
			local postureDamage = PredictBlockPostureDamage(targetChar, weaponData, formData)
			if (targetChar:GetAttribute("PostureTarget") or targetChar:GetAttribute("Posture") or math.huge) - postureDamage <= 0 then
				hitType = "BlockBreak"
			else
				hitType = "Block"
			end
		end
		table.insert(predictedResults, {
			TargetId = targetId,
			TargetType = targetType,
			HitType = hitType,
			EnemyChar = targetChar,
		})
		PredictedFX[bucketKey][tostring(targetId)] = {
			Type = hitType,
			At = os.clock(),
		}
		if CombatConfig.UseNeutralContact then
			SchedulePredictedContact(character, targetChar, attackerWeaponID, weaponName, bucketKey, targetId)
		end
	end
	return predictedResults
end

function Vanguard:PlayActionVisuals(character, actionName, data)
	local weapon = GetWeapon(character)
	local color = data.Color or GetSaberColor(character)
	local weaponName = "EnergyBlade"
	if weapon then weaponName = weapon.Name end
	local fxName = weaponName .. "FX"
	if actionName == "LightAttack" then
		if weapon then
			FXManager.Play(fxName, character, {
				Type = "Swing",
				WeaponModelName = weapon.Name,
				Color = color,
				WeaponType = "Saber",
			})
		end
	elseif actionName == "HeavyAttack" then
		if weapon then
			FXManager.Play(fxName, character, {
				Type = "Heavy",
				WeaponModelName = weapon.Name,
				Color = color,
				Perilous = not data.FollowUp,
			})
		end
	elseif actionName == "Block" then
		if weapon then
			FXManager.Play(fxName, character, {
				Type = "Block",
				WeaponModelName = weapon.Name,
				Color = color,
			})
		end
	end
end

function Vanguard:Primary(character)
	if localActionActive then
		BufferPrimary(character)
		return
	end

	if os.clock() - lastPrimaryStartedAt < GetPrimaryStartInterval() then
		BufferPrimary(character)
		return
	end

	if not self:CanStartPrimaryAction(character) then return end
	self:ClearPrimaryBuffer()
	local humanoid = character:FindFirstChild("Humanoid")
	if not humanoid then return end
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root then return end
	local lp = Players.LocalPlayer
	local InputHandler = require(lp:WaitForChild("PlayerScripts").Client.input.inputs)
	InputHandler:StopRun()
	local now = os.clock()
	local aerialAllowed, aerialInfo = GetAerialM1Info(character, humanoid, root)
	local isAerial = false
	if aerialAllowed and not Cooldowns:IsOnCooldown("Aerial") then
		isAerial = true
		StartAerialCooldown(now)
	end
	local swingNameToUse = isAerial and "Aerial" or ("Swing" .. swingNum)
	if isAerial then swingNum = 1 end
	local animInstance = Animations[swingNameToUse] or Animations.Swing1
	local currentTimestamp = workspace:GetServerTimeNow()
	local bucketKey = MakeActionKeyFromTimestamp(currentTimestamp)
	if not bucketKey then return end
	AdvanceLightComboAfterSwingStart(swingNameToUse)
	local actionData = {
		Category = "forms",
		Style = "Vanguard",
		IsAerial = isAerial,
		timestamp = currentTimestamp,
		Color = GetSaberColor(character),
		SwingName = swingNameToUse,
		ActionId = bucketKey,
		Aerial = aerialInfo,
	}
	StateManager:PredictAction("LightAttack", actionData)
	primaryActionToken += 1
	local actionToken = primaryActionToken
	lastPrimaryStartedAt = os.clock()
	primaryBufferOpensAt = math.huge
	self:SetLocalActionActive(true)
	StateManager:SetClientState("Swinging", true)
	SpeedService:AddModifier(character, "SwingSlow", "Base", 12.5, 10)
	PendingActions[bucketKey] = { Type = "Primary", Swing = swingNameToUse }
	Network:SendAction("Combat", "RequestLight", actionData)
	local holdAtN, holdDur = FormsData.GetWindupHold("Vanguard", swingNameToUse)
	holdDur = holdDur or 0
	task.delay(holdAtN, function()
		TryPlayActionVisuals(self, character, "LightAttack", actionData)
	end)
	local AnimHandler = AnimationHandler.GetShared()
	AnimHandler:LoadAnimation(animInstance, { "AttackEvent", "MoveEvent" })
	local track = AnimHandler:PlayAnimation(animInstance.Name, 1, 0.1, 1, nil, { HoldAtN = holdAtN, HoldDuration = holdDur })
	SchedulePrimaryComboRelease(character, track, actionToken, holdDur)
	if isAerial then
		root.Velocity += Vector3.new(root.CFrame.LookVector.X * 50, -50, root.CFrame.LookVector.Z * 50)
	end
	local hitRequested = false
	local function requestHitConfirm()
		if hitRequested then return end
		if not self:CanContinueAction(character) then return end
		hitRequested = true
		self:OpenLocalClashWindow()
		if not self:CanContinueAction(character) then
			self:CloseLocalClashWindow()
			return
		end
		PerformHitboxCheck(character, swingNameToUse, false, bucketKey)
		Network:SendAction("Combat", "RequestLightAttack", {
			Category = "forms",
			Style = "Vanguard",
			SwingNum = swingNum,
			IsAerial = isAerial,
			timestamp = currentTimestamp,
			ActionId = bucketKey,
			SwingName = swingNameToUse,
			Aerial = aerialInfo,
		})
	end
	AnimHandler:ConnectToMarker(animInstance.Name, "AttackEvent", requestHitConfirm)
	task.delay(math.max(PRIMARY_HIT_CONFIRM_FALLBACK_DELAY, (tonumber(holdAtN) or 0) + 0.12), requestHitConfirm)
	AnimHandler:ConnectToStopped(animInstance.Name, function()
		if actionToken ~= primaryActionToken then return end
		CleanupActions.Primary(character)
		Vanguard:TryConsumePrimaryBuffer()
	end)
end

function Vanguard:ForcePlayPrimary(character, swingName, timestamp)
	local animInstance = Animations[swingName] or Animations.Swing1
	local humanoid = character:FindFirstChild("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root then return end
	local isAerial = swingName == "Aerial"
	local bucketKey = MakeActionKeyFromTimestamp(timestamp) or MakeActionKeyFromTimestamp(workspace:GetServerTimeNow())
	if not bucketKey then return end
	self:ClearPrimaryBuffer()
	TryPlayActionVisuals(self, character, "LightAttack", { Color = GetSaberColor(character), SwingName = swingName })
	primaryActionToken += 1
	local actionToken = primaryActionToken
	lastPrimaryStartedAt = os.clock()
	primaryBufferOpensAt = math.huge
	self:SetLocalActionActive(true)
	StateManager:SetClientState("Swinging", true)
	SpeedService:AddModifier(character, "SwingSlow", "Base", 12.5, 10)
	local AnimHandler = AnimationHandler.GetShared()
	AnimHandler:LoadAnimation(animInstance, { "AttackEvent", "MoveEvent" })
	local track = AnimHandler:PlayAnimation(animInstance.Name, 1, 0.1, 1, nil, nil)
	SchedulePrimaryComboRelease(character, track, actionToken, 0)
	if isAerial then
		root.Velocity += Vector3.new(root.CFrame.LookVector.X * 50, -50, root.CFrame.LookVector.Z * 50)
	end
	local hitRequested = false
	local function requestHitConfirm()
		if hitRequested then return end
		if not self:CanContinueAction(character) then return end
		hitRequested = true
		self:OpenLocalClashWindow()
		if not self:CanContinueAction(character) then
			self:CloseLocalClashWindow()
			return
		end
		PerformHitboxCheck(character, swingName, false, bucketKey)
	end
	AnimHandler:ConnectToMarker(animInstance.Name, "AttackEvent", requestHitConfirm)
	task.delay(PRIMARY_HIT_CONFIRM_FALLBACK_DELAY, requestHitConfirm)
	AnimHandler:ConnectToStopped(animInstance.Name, function()
		if actionToken ~= primaryActionToken then return end
		CleanupActions.Primary(character)
		Vanguard:TryConsumePrimaryBuffer()
	end)
end

function Vanguard:Secondary(character)
	if not self:CanStartAction(character) then return end
	if self:IsActionActive() then return end
	if Cooldowns:IsOnCooldown("Crit") then return end
	local InputHandler = require(Players.LocalPlayer.PlayerScripts.Client.input.inputs)
	InputHandler:StopRun()
	local stageName = followUpWindow and "FollowUp" or "Initial"
	local animInstance = followUpWindow and Animations.CritFollowUp or Animations.Heavy
	local hitboxType = followUpWindow and "HeavyFollowUp" or "Heavy"
	local currentTimestamp = workspace:GetServerTimeNow()
	local bucketKey = MakeActionKeyFromTimestamp(currentTimestamp)
	if not bucketKey then return end
	local actionData = {
		Category = "forms",
		Style = "Vanguard",
		timestamp = currentTimestamp,
		FollowUp = followUpWindow,
		Color = GetSaberColor(character),
		ActionId = bucketKey,
		Stage = stageName,
	}
	StateManager:PredictAction("HeavyAttack", actionData)
	self:SetLocalActionActive(true)
	StateManager:SetClientState("Critical", true)
	PendingActions[bucketKey] = { Type = "Secondary", Stage = stageName, Swing = hitboxType }
	Network:SendAction("Combat", "RequestHeavy", actionData)
	TryPlayActionVisuals(self, character, "HeavyAttack", actionData)
	local AnimHandler = AnimationHandler.GetShared()
	AnimHandler:LoadAnimation(animInstance, { "MoveEvent", "AttackEvent" })
	AnimHandler:PlayAnimation(animInstance.Name, 1, 0.1, 1, nil, nil)
	local hitRequested = false
	AnimHandler:ConnectToMarker(animInstance.Name, "MoveEvent", function()
		local r = character:FindFirstChild("HumanoidRootPart")
		if r then
			local rolltime, rolldistance = 0.12, 6
			local startTime, lastTime = os.clock(), os.clock()
			local dashInterrupted = false
			task.spawn(function()
				while task.wait() do
					if dashInterrupted then return end
					if StateManager:GetClientState("Stunned") or StateManager:GetClientState("Ragdoll") then
						dashInterrupted = true
						return
					end
				end
			end)
			task.spawn(function()
				while os.clock() - startTime < rolltime do
					if dashInterrupted then break end
					local now2 = os.clock()
					local step = now2 - lastTime
					lastTime = now2
					local alpha = math.clamp((now2 - startTime) / rolltime, 0, 1)
					local distance = rolldistance * (1.5 - 1 * alpha) * (step / rolltime)
					local offset = r.CFrame.LookVector * Vector3.new(1, 0, 1) * distance
					local params = RaycastParams.new()
					params.FilterType = Enum.RaycastFilterType.Exclude
					params.FilterDescendantsInstances = { character, workspace.Debris }
					if not workspace:Raycast(r.Position, offset, params) then
						r.CFrame = r.CFrame + offset
					end
					RunService.Heartbeat:Wait()
				end
				dashInterrupted = true
			end)
		end
	end)
	AnimHandler:ConnectToMarker(animInstance.Name, "AttackEvent", function()
		if hitRequested then return end
		if not self:CanContinueAction(character) then return end
		hitRequested = true
		self:OpenLocalClashWindow()
		if not self:CanContinueAction(character) then
			self:CloseLocalClashWindow()
			return
		end
		PerformHitboxCheck(character, hitboxType, false, bucketKey)
		Network:SendAction("Combat", "RequestHeavyAttack", {
			Category = "forms",
			Style = "Vanguard",
			timestamp = currentTimestamp,
			ActionId = bucketKey,
			FollowUp = followUpWindow,
			Stage = stageName,
		})
	end)
	task.delay(HEAVY_HIT_CONFIRM_FALLBACK_DELAY, function()
		if hitRequested then return end
		if not self:CanContinueAction(character) then return end
		hitRequested = true
		self:OpenLocalClashWindow()
		if not self:CanContinueAction(character) then
			self:CloseLocalClashWindow()
			return
		end
		PerformHitboxCheck(character, hitboxType, false, bucketKey)
		Network:SendAction("Combat", "RequestHeavyAttack", {
			Category = "forms",
			Style = "Vanguard",
			timestamp = currentTimestamp,
			ActionId = bucketKey,
			FollowUp = followUpWindow,
			Stage = stageName,
		})
	end)
	AnimHandler:ConnectToStopped(animInstance.Name, function()
		StateManager:SetClientState("Critical", nil)
		self:SetLocalActionActive(false)
		self:CloseLocalClashWindow()
		if stageName == "Initial" then
			followUpWindow = true
			task.delay(0.5, function()
				if followUpWindow then
					followUpWindow = false
					StartCritCooldown()
				end
			end)
		else
			followUpWindow = false
			StartCritCooldown()
		end
	end)
end

function Vanguard:StartForcedBlock(character: Model)
	local remaining = Cooldowns:GetLocalRemaining("Parry")
	if remaining <= 0 or not blockHeld then
		self:ClearForcedBlock()
		self:SetLocalActionActive(false)
		StateManager:SetClientState("Parrying", nil)
		StateManager:SetClientState("Blocking", nil)
		SpeedService:RemoveModifier(character, "BlockSlow")
		AnimationHandler.GetShared():StopAnimation(Animations.Block.Name, 0.05)
		SendBlockEnd()
		return
	end

	forcedBlockActive = true
	forcedBlockUntil = os.clock() + remaining
	StateManager:SetClientState("Parrying", nil)
	StateManager:SetClientState("Blocking", true)
	self:SetLocalActionActive(true)
	SpeedService:AddModifier(character, "BlockSlow", "Base", 6, 100)
	Network:SendAction("Combat", "Block", {
		Category = "forms",
		Style = "Vanguard",
		Stage = "Start",
		timestamp = workspace:GetServerTimeNow(),
	})
	local AnimHandler = AnimationHandler.GetShared()
	AnimHandler:LoadAnimation(Animations.Block)
	AnimHandler:PlayAnimation(Animations.Block.Name, 1, 0.1, 1, nil, nil)
	if forcedBlockTask then
		task.cancel(forcedBlockTask)
	end
	forcedBlockTask = task.delay(remaining, function()
		forcedBlockTask = nil
		if not forcedBlockActive then return end
		forcedBlockActive = false
		forcedBlockUntil = 0
		if not blockHeld then
			StateManager:SetClientState("Blocking", nil)
			self:SetLocalActionActive(false)
			SpeedService:RemoveModifier(character, "BlockSlow")
			AnimationHandler.GetShared():StopAnimation(Animations.Block.Name, 0.1)
			Network:SendAction("Combat", "Block", {
				Category = "forms",
				Style = "Vanguard",
				Stage = "End",
				timestamp = workspace:GetServerTimeNow(),
			})
		end
	end)
end

function Vanguard:Tertiary(character, state)
	local AnimHandler = AnimationHandler.GetShared()
	local now = os.clock()
	if state == Enum.UserInputState.Begin then
		if not self:CanStartAction(character) or blockHeld then return end
		if self:IsActionActive() then return end
		local lp = Players.LocalPlayer
		local InputHandler = require(lp:WaitForChild("PlayerScripts").Client.input.inputs)
		InputHandler:StopRun()
		blockHeld = true
		local currentTimestamp = workspace:GetServerTimeNow()
		local bucketKey = MakeActionKeyFromTimestamp(currentTimestamp)
		if not bucketKey then return end
		local parryOnCooldown = Cooldowns:IsOnCooldown("Parry")
		AnimHandler:StopAnimation(Animations.Block.Name)
		if not parryOnCooldown then
			StartParryCooldown(now)
			parrySucceeded = false
			parryWindowToken += 1
			local token = parryWindowToken
			self:SetLocalActionActive(true)
			StateManager:SetClientState("Parrying", true)
			PendingActions[bucketKey] = { Type = "Parry" }
			StateManager:PredictAction("Parry", {
				Category = "forms",
				Style = "Vanguard",
				timestamp = currentTimestamp,
				ActionId = bucketKey,
			})
			Network:SendAction("Combat", "Parry", {
				Category = "forms",
				Style = "Vanguard",
				Stage = "Start",
				timestamp = currentTimestamp,
				ActionId = bucketKey,
			})
			AnimHandler:LoadAnimation(Animations.Parry)
			local parryTrack = AnimHandler:PlayAnimation(Animations.Parry.Name, 1, 0.1, 1, nil, nil)
			self:ExpireLocalParry(character, token)
			if parryTrack then
				AnimHandler:ConnectToStopped(Animations.Parry.Name, function()
					if token ~= parryWindowToken then return end
					if not StateManager:GetClientState("Parrying") then return end

					StateManager:SetClientState("Parrying", nil)
					if parrySucceeded then
						if blockHeld then
							self:StartLocalBlock(character)
						else
							self:SetLocalActionActive(false)
						end
					else
						if blockHeld then
							if DEFENSE_CONFIG.ParryMissForcedBlock == true then
								self:StartForcedBlock(character)
							else
								StateManager:SetClientState("Parrying", nil)
								StateManager:SetClientState("Blocking", nil)
								SpeedService:RemoveModifier(character, "BlockSlow")
								self:SetLocalActionActive(false)
								AnimHandler:StopAnimation(Animations.Block.Name, 0.05)
								SendBlockEnd()
							end
						else
							StateManager:SetClientState("Parrying", nil)
							StateManager:SetClientState("Blocking", nil)
							SpeedService:RemoveModifier(character, "BlockSlow")
							self:SetLocalActionActive(false)
							AnimHandler:StopAnimation(Animations.Block.Name, 0.05)
							SendBlockEnd()
						end
					end
				end)
			end
		else
			self:SetLocalActionActive(true)
			StateManager:SetClientState("Blocking", true)
			SpeedService:AddModifier(character, "BlockSlow", "Base", 6, 100)
			PendingActions[bucketKey] = { Type = "Block" }
			StateManager:PredictAction("Block", {
				Category = "forms",
				Style = "Vanguard",
				timestamp = currentTimestamp,
				ActionId = bucketKey,
			})
			Network:SendAction("Combat", "Block", {
				Category = "forms",
				Style = "Vanguard",
				Stage = "Start",
				timestamp = currentTimestamp,
				ActionId = bucketKey,
			})
			AnimHandler:LoadAnimation(Animations.Block)
			AnimHandler:PlayAnimation(Animations.Block.Name, 1, 0.1, 1, nil, nil)
		end
	elseif state == Enum.UserInputState.End then
		if not blockHeld then return end
		blockHeld = false
		if self:IsForcedBlocking() then
			self:ClearForcedBlock()
		end
		if StateManager:GetClientState("Blocking") then
			StateManager:SetClientState("Blocking", nil)
			self:SetLocalActionActive(false)
			StateManager:SetClientState("Locked", nil)
			SpeedService:RemoveModifier(character, "BlockSlow")
			SendBlockEnd()
			AnimHandler:StopAnimation(Animations.Block.Name, 0.1)
		elseif StateManager:GetClientState("Parrying") then
			StateManager:SetClientState("Parrying", nil)
			self:SetLocalActionActive(false)
			SendBlockEnd()
		else
			self:SetLocalActionActive(false)
			StateManager:SetClientState("Locked", nil)
			SpeedService:RemoveModifier(character, "BlockSlow")
			SendBlockEnd()
			AnimHandler:StopAnimation(Animations.Block.Name, 0.1)
		end
	end
end

function Vanguard:OnReconcileActionParrySuccess(data: any, context: any)
	self:ConfirmParrySuccess(context.LocalCharacter)
end

function Vanguard:OnReconcileActionPrimaryStarted(data: any, context: any)
	if context.IsMine ~= true then return end
	-- Server confirmation should not advance the local visible combo.
	-- The local swing already advanced at prediction start; advancing here can skip inputs when server combo state lags behind.
end

function Vanguard:OnReconcileActionPrimaryCanceled(data: any, context: any)
	if context.IsMine ~= true then return end
	self:ResetLightCombo()
end

function Vanguard:OnReconcileInterruptParried(data: any, context: any)
	local localChar = context.LocalCharacter
	local alreadyHandled = self:IsLocallyActionBlocked()
	self:RefreshParryLock(self.PARRIED_RECOVERY_TIME)
	if not alreadyHandled then
		self:ResetLightCombo()
		self:CancelAllLocal(localChar)
		self:StopAllAttackAnimations()
		self:PlayParriedReaction()
	end
end

function Vanguard:OnReconcileInterruptHit(data: any, context: any)
	local localChar = context.LocalCharacter
	if not localChar then return end
	self:CancelAllLocal(localChar)
	self:ApplyPredictedLock(0.35)
end

function Vanguard:OnReconcileEffectHit(data: any, context: any)
	if context.Target ~= context.LocalCharacter then return end
	local args = context.Args or {}
	local stun = args.Stun
	local duration = 0.35
	if typeof(stun) == "table" and typeof(stun.Duration) == "number" then
		duration = stun.Duration
	end
	self:CancelAllLocal(context.LocalCharacter)
	self:ApplyPredictedLock(duration)
end

function Vanguard:OnReconcileEffectBlock(data: any, context: any)
	if context.Target ~= context.LocalCharacter then return end

	parrySucceeded = false
	parryWindowToken += 1
	self:ClearForcedBlock()
	StateManager:SetClientState("Parrying", nil)

	if blockHeld then
		StateManager:SetClientState("Blocking", true)
		self:SetLocalActionActive(true)
	else
		StateManager:SetClientState("Blocking", nil)
		self:SetLocalActionActive(false)
		StateManager:SetClientState("Locked", nil)
		SpeedService:RemoveModifier(context.LocalCharacter, "BlockSlow")
		AnimationHandler.GetShared():StopAnimation(Animations.Block.Name, 0.1)
		SendBlockEnd()
	end
end

function Vanguard:ClearLocalBlockBreakState(character: Model?)
	if not character then return end
	CleanupActions.Tertiary(character)
	self:StopAllAttackAnimations()
	self:CloseLocalClashWindow()
end

function Vanguard:OnReconcileEffectBlockBreak(data: any, context: any)
	if context.Target ~= context.LocalCharacter then return end
	self:ClearLocalBlockBreakState(context.LocalCharacter)
	self:ApplyPredictedLock(0.6)
end

function Vanguard:OnReconcileInterruptBlockBreak(data: any, context: any)
	self:ClearLocalBlockBreakState(context.LocalCharacter)
	self:ApplyPredictedLock(0.6)
end

function Vanguard:OnReconcileEffectClash(data: any, context: any)
	self:CloseLocalClashWindow()
end

local lp = Players.LocalPlayer
lp.CharacterAdded:Connect(function(char)
	task.defer(function()
		local hum = char:FindFirstChildOfClass("Humanoid")
		if not hum then return end
		hum.Died:Connect(function()
			ResetLocalCombatState()
		end)
	end)
end)

CombatReconciler:Init(Vanguard)
ActionEffectReconciler:Init(Vanguard)

return Vanguard
