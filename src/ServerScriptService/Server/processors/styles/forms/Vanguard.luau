--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")
local KeyframeSequenceProvider = game:GetService("KeyframeSequenceProvider")
local RunService = game:GetService("RunService")

local WeaponModule = require(ReplicatedStorage.Shared.metaData.data.weapons)
local FormModule = require(ReplicatedStorage.Shared.metaData.data.forms)
local FormInfo = FormModule.FormInfo
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local DataStore = require(ServerScriptService.Server.services.data.data)
local SharedHitbox = require(ReplicatedStorage.Shared.hitbox.SharedHitbox)
local SpeedManager = require(ReplicatedStorage.Shared.speed.speed)
local FXManager = require(ReplicatedStorage.Shared.fx.fxManager)
local DamageHandler = require(ServerScriptService.Server.services.combat.damageHandler)
local data = require(ServerScriptService.Server.services.data.data)
local stats = require(ServerScriptService.Server.services.stats.stats)
local CombatantUtil = require(ReplicatedStorage.Shared.combat.CombatantUtil)
local Cooldowns = require(ReplicatedStorage.Shared.cooldown.cooldowns)
local CombatFairness = require(ServerScriptService.Server.services.combat.CombatFairness)
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)
local PingCurve = require(ReplicatedStorage.Shared.combat.PingCurve)

local AnimationBroadcast = ReplicatedStorage.Remotes:WaitForChild("AnimationBroadcast")

local Vanguard = {}
local PendingActions = {}
local PendingAnimations = {}
local PlayerStates = {}
local ParryWindows = {} :: {[number]: {startTick: number, rawStartTick: number?, endTick: number, cleanupAt: number?}}
local ClashWindows = {} :: {[number]: {startTick: number, endTick: number, token: number}}
local ClashPairs = {} :: {[string]: number}
local HitRegistry = {}

Vanguard.FormName = "Vanguard"
Vanguard.ActiveSlot = nil
Vanguard.BlockingState = {}

local FORM_INDEX = 1
local AERIAL_COOLDOWN = 2
local SWING_RESET_TIME = 1.45
local CLASH_REJECT_TIME = 0.2
local REWIND_GRACE_TICKS = 2
local CLASH_ACTIVE_TIME = 0.1
local HITBOX_FALLBACK_TICK_OFFSETS = { -1, 1, -2, 2 }
local AERIAL_MIN_VY = -14
local AERIAL_MIN_GROUND_CLEARANCE = 1.75
local AERIAL_GROUND_RAY_LENGTH = 8
local AERIAL_SNAPSHOT_GRACE_TICKS = 3

local FormAnimations = ReplicatedStorage.Animations.Forms[Vanguard.FormName]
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

local hitboxManager = SharedHitbox.new()

local function GetCombatantIdFromCharacter(char: Model): any
	return CombatantUtil.GetCombatantIdFromCharacter(char)
end

local function GetStateIdFromCharacter(char: Model?): string?
	if not char then return nil end
	return CombatantUtil.GetCombatantIdFromCharacter(char)
end

local function GetPostureValueForCharacter(char: Model, player: Player?): number
	if player then
		return stats.GetCurrent(player, "Posture") or math.huge
	end
	return char:GetAttribute("PostureTarget") or char:GetAttribute("Posture") or math.huge
end

local FALLBACK_WEAPON_POSTURE_PROFILE = {
	BasePercent = 0.08,
	DamageScalar = 0.4,
	RestorePercent = 0.1,
	RestoreDamageScalar = 0.18,
	AttackerPercent = 0.04,
	AttackerDamageScalar = 0.2,
}

local function MergeInto(base: {[any]: any}, overlay: any): {[any]: any}
	if typeof(overlay) ~= "table" then
		return base
	end

	for key, value in pairs(overlay) do
		if typeof(value) == "table" and typeof(base[key]) == "table" then
			MergeInto(base[key], value)
		else
			base[key] = value
		end
	end

	return base
end

local function ReadCombatProfile(source: any): any
	if typeof(source) ~= "table" then
		return nil
	end
	return source.CombatProfile or source.Combat or source.PostureProfile or source.Posture
end

local function BuildWeaponPostureProfile(weaponStats: any): {[string]: number}
	local profile = table.clone(FALLBACK_WEAPON_POSTURE_PROFILE)
	local weaponProfile = ReadCombatProfile(weaponStats)
	if typeof(weaponProfile) == "table" and typeof(weaponProfile.PostureProfile) == "table" then
		MergeInto(profile, weaponProfile.PostureProfile)
	elseif typeof(weaponProfile) == "table" then
		MergeInto(profile, weaponProfile)
	end

	local direct = {
		BasePercent = weaponStats.PostureDamagePercent,
		DamageScalar = weaponStats.PostureDamageScalar,
		RestorePercent = weaponStats.ParryPostureRestorePercent,
		RestoreDamageScalar = weaponStats.ParryPostureRestoreScalar,
		AttackerPercent = weaponStats.ParriedAttackerPosturePercent,
		AttackerDamageScalar = weaponStats.ParriedAttackerPostureScalar,
	}

	for key, value in pairs(direct) do
		if typeof(value) == "number" then
			profile[key] = value
		end
	end

	return profile
end

local function ApplyCombatTuning(damageTable: any, weaponStats: any, formData: any, attackKind: string)
	local weaponCombat = ReadCombatProfile(weaponStats)
	local formCombat = ReadCombatProfile(formData)
	local formAttacks = typeof(formCombat) == "table" and formCombat.Attacks or nil
	local attackCombat = typeof(formAttacks) == "table" and formAttacks[attackKind] or nil

	damageTable.PostureProfile = BuildWeaponPostureProfile(weaponStats)
	damageTable.PostureDamageMultiplier = weaponStats.PostureDamageMultiplier
		or weaponStats.PostureMultiplier
		or (typeof(weaponCombat) == "table" and weaponCombat.PostureDamageMultiplier)
		or 1
	damageTable.ParryPostureRestoreMultiplier = weaponStats.ParryPostureRestoreMultiplier
		or (typeof(weaponCombat) == "table" and weaponCombat.ParryPostureRestoreMultiplier)
		or 1
	damageTable.ParriedAttackerPostureMultiplier = weaponStats.ParriedAttackerPostureMultiplier
		or (typeof(weaponCombat) == "table" and weaponCombat.ParriedAttackerPostureMultiplier)
		or 1
	damageTable.HeavyPostureMultiplier = weaponStats.HeavyPostureMultiplier
		or (typeof(weaponCombat) == "table" and weaponCombat.HeavyPostureMultiplier)
		or damageTable.HeavyPostureMultiplier
	damageTable.AerialPostureMultiplier = weaponStats.AerialPostureMultiplier
		or (typeof(weaponCombat) == "table" and weaponCombat.AerialPostureMultiplier)
		or damageTable.AerialPostureMultiplier

	if typeof(formCombat) == "table" then
		damageTable.PostureDamageMultiplier *= formCombat.PostureDamageMultiplier or 1
		damageTable.ParryPostureRestoreMultiplier *= formCombat.ParryPostureRestoreMultiplier or 1
		damageTable.ParriedAttackerPostureMultiplier *= formCombat.ParriedAttackerPostureMultiplier or 1
		damageTable.HeavyPostureMultiplier = (damageTable.HeavyPostureMultiplier or 1.2) * (formCombat.HeavyPostureMultiplier or 1)
		damageTable.AerialPostureMultiplier = (damageTable.AerialPostureMultiplier or 0.9) * (formCombat.AerialPostureMultiplier or 1)
	end

	if typeof(attackCombat) == "table" then
		damageTable.PostureDamageMultiplier *= attackCombat.PostureDamageMultiplier or 1
		damageTable.HeavyPostureMultiplier = (damageTable.HeavyPostureMultiplier or 1.2) * (attackCombat.HeavyPostureMultiplier or 1)
		damageTable.AerialPostureMultiplier = (damageTable.AerialPostureMultiplier or 0.9) * (attackCombat.AerialPostureMultiplier or 1)
	end

	if attackKind == "Heavy" then
		local weaponBreak = weaponStats.HeavyGuardBreak or weaponStats.GuardBreakOnHeavy or weaponStats.BlockBreakOnHeavy
		local formBreak = typeof(formCombat) == "table" and (formCombat.HeavyGuardBreak or formCombat.GuardBreakOnHeavy or formCombat.BlockBreakOnHeavy)
		local attackBreak = typeof(attackCombat) == "table" and (attackCombat.GuardBreak or attackCombat.GuardBreakOnBlock or attackCombat.BlockBreak)
		damageTable.BlockBreak = attackBreak == true or formBreak == true or weaponBreak == true
	end
end

local function GetMoveTiming(formData: any, moveName: string): any
	local defaults = GameConfig.Combat.MoveTimingDefaults or {}
	local timing = if typeof(formData) == "table" and typeof(formData.Timing) == "table"
		then formData.Timing[moveName]
		else nil

	local merged = table.clone(defaults)
	if typeof(timing) == "table" then
		for key, value in pairs(timing) do
			merged[key] = value
		end
	end

	if merged.Parryable == nil then
		merged.Parryable = merged.Unparryable ~= true
	end

	return merged
end

local function BuildAttackInstanceId(player: Player?, swingName: string, clientActionId: any?, unifiedActionId: any?, targetTick: number): string
	local owner = player and tostring(player.UserId) or "NPC"
	local sourceId = clientActionId or unifiedActionId or targetTick
	return string.format("%s:%s:%s", owner, swingName, tostring(sourceId))
end

local function GetMaxPostureValueForCharacter(char: Model, player: Player?): number
	if player then
		return stats.GetMax(player, "Posture") or 0
	end

	local maxPosture = char:GetAttribute("PostureMax")
		or char:GetAttribute("MaxPosture")
		or char:GetAttribute("Posture")
		or 0

	return if typeof(maxPosture) == "number" then maxPosture else 0
end

local function ResolvePostureOverride(value: any, maxPosture: number): number?
	if typeof(value) == "number" then
		return value
	end

	if typeof(value) == "table" then
		local amount = value.Amount or value.Flat
		local percent = value.Percent
		local total = 0

		if typeof(amount) == "number" then
			total += amount
		end
		if typeof(percent) == "number" then
			total += maxPosture * percent
		end

		return total
	end

	return nil
end

local function CalculatePredictedBlockPostureDamage(char: Model, player: Player?, damageTable: any): number
	if not damageTable then
		return 0
	end

	local maxPosture = GetMaxPostureValueForCharacter(char, player)
	local override = ResolvePostureOverride(damageTable.PostureDamage, maxPosture)
	if override then
		return math.max(0, override)
	end

	local damageType = damageTable.DamageType or "Default"
	local profile = damageTable.PostureProfile or FALLBACK_WEAPON_POSTURE_PROFILE
	local sourceDamage = damageTable.PostureDamageBase
		or damageTable.DamageRaw
		or damageTable.RawDamage
		or damageTable.Damage
		or 0
	local percent = damageTable.PostureDamagePercent or profile.BasePercent
	local scalar = damageTable.PostureDamageScalar or profile.DamageScalar
	local multiplier = damageTable.PostureDamageMultiplier or damageTable.PostureMultiplier or 1

	if damageTable.Heavy == true or damageTable.Ragdoll ~= nil then
		multiplier *= damageTable.HeavyPostureMultiplier or 1.2
	end
	if damageTable.Aerial == true then
		multiplier *= damageTable.AerialPostureMultiplier or 0.9
	end

	return math.max(0, ((maxPosture * percent) + (sourceDamage * scalar)) * multiplier)
end

local function ResetPlayerCombat(player: Player)
	local uid = player.UserId
	PendingActions[uid] = nil
	PendingAnimations[uid] = nil
	PlayerStates[uid] = nil
	ParryWindows[uid] = nil
	Cooldowns:Clear(player, "Aerial")
	Cooldowns:Clear(player, "Crit")
	Cooldowns:Clear(player, "Parry")
	ClashWindows[uid] = nil

	for bucketKey, attackers in pairs(HitRegistry) do
		attackers[uid] = nil
		attackers[tostring(uid)] = nil
		if not next(attackers) then
			HitRegistry[bucketKey] = nil
		end
	end

	local character = player.Character
	if character and character.Parent then
		character:SetAttribute("ClashWindow", false)
		character:SetAttribute("Parrying", false)
		StateManager:AddState(character, "ClashWindow", nil)
		StateManager:AddState(character, "Parrying", nil)
	end
end

local function SecondsToTicks(seconds: number, tickDt: number): number
	return math.floor((seconds / tickDt) + 0.5)
end

local IsTickInsideWindow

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

local function ResolveUnifiedActionId(context: any?): any?
	if typeof(context) == "table" then
		return context.actionId
	end
	return nil
end

local function GetResolveTick(net: any, player: Player, clientTick: number): number
	local cfg = net.CombatConfig
	local mode = (cfg and cfg.Mode) or "Defender"

	local serverNow = net:GetTick()
	local maxRewindTicks = SecondsToTicks((cfg and cfg.MaxRewindSeconds) or 0.15, net.TICK_DT)
	local minTick = serverNow - maxRewindTicks

	local offset = net:GetClientTickOffset(player)
	local attackerTickS = clientTick + offset

	if mode == "Attacker" then
		local favor = SecondsToTicks((cfg and cfg.AttackerFavorSeconds) or 0.06, net.TICK_DT)
		return math.clamp(attackerTickS - favor, minTick, serverNow)
	end

	local favor = SecondsToTicks((cfg and cfg.DefenderFavorSeconds) or 0.06, net.TICK_DT)
	return math.clamp(serverNow - favor, minTick, serverNow)
end

local function GetDefenderInputTick(net: any, player: Player, clientTick: number?): number
	local cfg = net.CombatConfig
	local serverNow = net:GetTick()
	local maxRewindTicks = SecondsToTicks((cfg and cfg.MaxRewindSeconds) or 0.15, net.TICK_DT)
	local minTick = serverNow - maxRewindTicks

	if typeof(clientTick) ~= "number" then
		return serverNow
	end

	local offset = net:GetClientTickOffset(player)
	return math.clamp(math.floor(clientTick + offset), minTick, serverNow + 1)
end

local function GetStudioSimulatedRTT(): number?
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

local function GetMeasuredRTT(net: any, player: Player): number
	local combatConfig = net.CombatConfig or {}

	-- DebugRTTOverrideMs (set by the CombatPing/ReplicatedPing Cmdr commands) used to
	-- short-circuit here and return immediately, ignoring Studio's own Network Simulation
	-- lag entirely. That's wrong when both are active at once: Studio's simulated lag is a
	-- REAL delay on every replicated packet (including the ones this whole compensation
	-- system depends on), on top of whatever RTT the debug override claims. Stacking both
	-- to test, e.g., "200ms combat ping + 200ms simulated" meant the server only compensated
	-- for 200ms while the player was really experiencing something closer to 400ms -- a
	-- correctly-timed parry against what they actually saw would read as too early/late.
	-- Add the override on top of whatever real/simulated RTT is present instead.
	local overrideSeconds = 0
	local overrideMs = tonumber(combatConfig.DebugRTTOverrideMs)
	if overrideMs and overrideMs > 0 then
		overrideSeconds = overrideMs / 1000
	end

	local realSeconds = 0
	local studioRTT = GetStudioSimulatedRTT()
	if studioRTT then
		realSeconds = studioRTT
	else
		if typeof(net.LastRTT) == "table" then
			realSeconds = math.max(realSeconds, tonumber(net.LastRTT[player]) or 0)
		end

		if typeof(net.RawRTT) == "table" then
			realSeconds = math.max(realSeconds, tonumber(net.RawRTT[player]) or 0)
		end

		local ok, networkPing = pcall(function()
			return player:GetNetworkPing()
		end)
		if ok and typeof(networkPing) == "number" then
			realSeconds = math.max(realSeconds, networkPing * 2)
		end
	end

	return math.clamp(overrideSeconds + realSeconds, 0, 1)
end

function Vanguard.DebugGetMeasuredRTT(net: any, player: Player): number
	return GetMeasuredRTT(net, player)
end

local function GetParryLatencyGraceTicks(net: any, player: Player): number
	if not net then
		return 0
	end

	local rtt = GetMeasuredRTT(net, player)
	local jitter = 0
	if typeof(net.RTTJitter) == "table" then
		jitter = tonumber(net.RTTJitter[player]) or 0
	end

	local defenseConfig = CombatFairness.GetDefenseConfig()
	local latencyOnly = math.max(0, rtt - defenseConfig.ParryLatencyGraceStartRTT) * 0.5
	local graceSeconds = math.min(
		defenseConfig.ParryMaxLatencyGraceSeconds,
		latencyOnly + (jitter * defenseConfig.ParryJitterGraceScale)
	)
	return SecondsToTicks(graceSeconds, net.TICK_DT or (1 / 30))
end

local function GetParryPreGraceTicks(latencyGraceTicks: number): number
	local defenseConfig = CombatFairness.GetDefenseConfig()
	return math.min(
		defenseConfig.ParryPreGraceMaxTicks,
		math.max(defenseConfig.ParryBaseGraceTicks, latencyGraceTicks)
	)
end

local function GetDefenderCompensationTicks(net: any?, player: Player?): (number, number)
	if not net or not player then
		return 0, 0
	end

	local defenseConfig = CombatFairness.GetDefenseConfig()
	local combatConfig = net.CombatConfig or {}
	local rtt = GetMeasuredRTT(net, player)
	local jitter = 0

	if typeof(net.RTTJitter) == "table" then
		jitter = tonumber(net.RTTJitter[player]) or 0
	end

	if typeof(combatConfig.DefenderParryShiftCurve) == "table" then
		local curveValue = PingCurve.Evaluate(combatConfig.DefenderParryShiftCurve, rtt, 0)
		return SecondsToTicks(curveValue, net.TICK_DT or (1 / 30)), curveValue
	end

	local oneWay = math.max(0, rtt * 0.5)
	local presentationDelay = tonumber(combatConfig.DefenderPresentationDelaySeconds)
		or defenseConfig.DefenderPresentationDelaySeconds
		or 0
	local cap = tonumber(combatConfig.MaxDefenderCompensationSeconds)
		or defenseConfig.MaxDefenderCompensationSeconds
		or 0.15
	local compensationSeconds = math.min(cap, oneWay + presentationDelay + (jitter * defenseConfig.ParryJitterGraceScale))

	return SecondsToTicks(compensationSeconds, net.TICK_DT or (1 / 30)), compensationSeconds
end

local function GetDefenderInputSettleSeconds(net: any?, player: Player?): number
	if not net or not player then
		return 0
	end

	local combatConfig = net.CombatConfig or {}
	local rtt = GetMeasuredRTT(net, player)
	local maxSettle = tonumber(combatConfig.DefenderInputSettleMaxSeconds)
		or GameConfig.Framework.CombatNet.DefenderInputSettleMaxSeconds
		or 0.16
	if typeof(combatConfig.DefenderInputSettleCurve) == "table" then
		return math.clamp(PingCurve.Evaluate(combatConfig.DefenderInputSettleCurve, rtt, 0), 0, maxSettle)
	end

	local startRTT = tonumber(combatConfig.DefenderInputSettleStartRTT)
		or GameConfig.Framework.CombatNet.DefenderInputSettleStartRTT
		or 0.12
	local scalar = tonumber(combatConfig.DefenderInputSettleScale)
		or GameConfig.Framework.CombatNet.DefenderInputSettleScale
		or 0.8
	local settleSeconds = math.max(0, rtt - startRTT) * scalar

	return math.clamp(settleSeconds, 0, maxSettle)
end

local function BuildParryTrace(
	defenderPlayer: Player?,
	targetTick: number,
	windowData: {startTick: number, rawStartTick: number?, endTick: number, cleanupAt: number?}?,
	latencyGraceTicks: number,
	preGraceTicks: number,
	compensationTicks: number,
	compensationSeconds: number,
	isParrying: boolean,
	isPerfect: boolean
): {[string]: any}?
	local defenseConfig = CombatFairness.GetDefenseConfig()
	if not defenseConfig.ParryDebugTrace then
		return nil
	end

	return {
		mode = CombatFairness.GetMode(),
		defender = defenderPlayer and defenderPlayer.Name or "NPC",
		hasWindow = windowData ~= nil,
		contactTick = targetTick,
		perceivedContactTick = targetTick + compensationTicks,
		parryStartTick = windowData and (windowData.rawStartTick or windowData.startTick) or nil,
		parryEndTick = windowData and windowData.endTick or nil,
		windowRetainedUntil = windowData and windowData.cleanupAt or nil,
		latencyGraceTicks = latencyGraceTicks,
		preGraceTicks = preGraceTicks,
		compensationTicks = compensationTicks,
		compensationMs = math.floor((compensationSeconds * 1000) + 0.5),
		result = if isPerfect then "PerfectParry" elseif isParrying then "Parry" else "NoParry",
	}
end

local function EvaluatePlayerParryWindow(
	net: any?,
	defenderPlayer: Player?,
	targetId: any,
	targetTick: number
): (boolean, boolean, {[string]: any}?)
	local w = ParryWindows[targetId]
	local latencyGraceTicks = if net and defenderPlayer then GetParryLatencyGraceTicks(net, defenderPlayer) else 0
	local preGraceTicks = GetParryPreGraceTicks(latencyGraceTicks)
	local compensationTicks, compensationSeconds = GetDefenderCompensationTicks(net, defenderPlayer)
	local perceivedContactTick = targetTick + compensationTicks
	local isParrying = IsTickInsideWindow(w, perceivedContactTick, preGraceTicks)
	local isPerfect = false

	if isParrying and w then
		local defenseConfig = CombatFairness.GetDefenseConfig()
		local startTick = w.rawStartTick or w.startTick
		local perfectTicks = math.max(1, SecondsToTicks(defenseConfig.PerfectParryWindowSeconds, net and net.TICK_DT or (1 / 30)))
		isPerfect = perceivedContactTick <= (startTick + perfectTicks)
	end

	local trace = BuildParryTrace(
		defenderPlayer,
		targetTick,
		w,
		latencyGraceTicks,
		preGraceTicks,
		compensationTicks,
		compensationSeconds,
		isParrying,
		isPerfect
	)
	if trace and net and defenderPlayer then
		trace.rttMs = math.floor((GetMeasuredRTT(net, defenderPlayer) * 1000) + 0.5)
		local overrideMs = tonumber((net.CombatConfig or {}).DebugRTTOverrideMs)
		if overrideMs and overrideMs > 0 then
			trace.overrideRttMs = math.floor(overrideMs + 0.5)
		end
		if typeof(net.RawRTT) == "table" then
			trace.rawRttMs = math.floor(((tonumber(net.RawRTT[defenderPlayer]) or 0) * 1000) + 0.5)
		end
		trace.settleMs = math.floor((GetDefenderInputSettleSeconds(net, defenderPlayer) * 1000) + 0.5)
	end

	return isParrying, isPerfect, trace
end

local function GetPlayerState(player: Player)
	if not PlayerStates[player.UserId] then
		PlayerStates[player.UserId] = {
			swingNum = 1,
			lastSwingTime = 0,
			comboId = 0,
			heavyStage = "Idle",
			lastHeavyTime = 0,
			lastHitReceivedTime = 0,
		}
	end
	return PlayerStates[player.UserId]
end

local function GetProfile(player: Player)
	return DataStore:GetActiveCharacterData(player)
end

local function DetectWeapon(character: Model, weaponID: any)
	if not character or not WeaponModule then return nil, nil, nil end
	local weaponMeta = WeaponModule[weaponID]
	if not weaponMeta then return nil, nil, nil end

	local equipPoints = { "RightHand", "LeftHand", "Right Arm", "Left Arm", "Torso", "Back" }
	for _, pointName in ipairs(equipPoints) do
		local attachment = character:FindFirstChild(pointName)
		if attachment then
			for _, child in ipairs(attachment:GetChildren()) do
				if (child:IsA("Model") or child:IsA("Tool")) and child.Name == weaponMeta.Name then
					return child, child.Name, weaponMeta
				end
			end
		end
	end
	return nil, nil, nil
end

local function CanPerformAction(character: Model?)
	if not character then return false end
	local combatantId = GetStateIdFromCharacter(character)
	if not combatantId then return false end

	if character:GetAttribute("SpawnProtected") == true
		or character:GetAttribute("BlockBroken") == true
		or character:GetAttribute("Dead") == true
	then
		return false
	end

	local blockingStates = {
		"SpawnProtected",
		"Stunned",
		"Stun",
		"Dead",
		"Action",
		"Locked",
		"BlockBroken",
		"Knocked",
		"BeingGripped",
		"DeathBlowState",
		"Ragdoll",
	}

	for _, stateName in ipairs(blockingStates) do
		if StateManager:GetServerState(combatantId, stateName) then
			return false
		end
	end

	return true
end

local function ConsumeAnimEntry(userId: number, actionId: any)
	local animTable = PendingAnimations[userId]
	if not animTable then return nil end

	local key = tostring(actionId)
	local entry = animTable[key]
	if not entry then return nil end

	animTable[key] = nil
	if not next(animTable) then
		PendingAnimations[userId] = nil
	end
	return entry
end

local function StorePendingAnimation(player: Player, actionKey: string, entry: {[string]: any}, ttl: number)
	local userId = player.UserId
	PendingAnimations[userId] = PendingAnimations[userId] or {}
	PendingAnimations[userId][actionKey] = entry

	task.delay(ttl, function()
		local animTable = PendingAnimations[userId]
		if not animTable then return end
		if animTable[actionKey] ~= entry then return end

		animTable[actionKey] = nil
		if not next(animTable) then
			PendingAnimations[userId] = nil
		end
	end)
end

local function GetAnimMetaData(anim: Animation?)
	local meta = { Duration = 0.7, Markers = {} }

	if not anim or not anim:IsA("Animation") then return meta end

	local success, keyframeSequence = pcall(function()
		return KeyframeSequenceProvider:GetKeyframeSequenceAsync(anim.AnimationId)
	end)

	if success and keyframeSequence then
		local keyframes = keyframeSequence:GetKeyframes()
		local maxTime = 0

		for _, keyframe in ipairs(keyframes) do
			if keyframe.Time > maxTime then
				maxTime = keyframe.Time
			end
			for _, marker in ipairs(keyframe:GetMarkers()) do
				(meta.Markers :: any)[marker.Name] = keyframe.Time
			end
		end

		meta.Duration = maxTime > 0 and maxTime or 0.7
		keyframeSequence:Destroy()
	end

	return meta
end

local function BuildTargetAllowSet(pathData: any): {[any]: boolean}?
	local targets = pathData and pathData.Targets
	if typeof(targets) ~= "table" then return nil end
	local set: {[any]: boolean} = {}
	for _, t in ipairs(targets) do
		if typeof(t) == "table" and t.TargetId ~= nil then
			set[t.TargetId] = true
			set[tostring(t.TargetId)] = true
		end
	end
	return set
end

local function GetGroundedHitboxCFrame(root: BasePart, baseCF: CFrame, rayUp: number, rayDown: number, rootCF: CFrame?): CFrame
	local rootFrame = rootCF or root.CFrame
	local look = Vector3.new(baseCF.LookVector.X, 0, baseCF.LookVector.Z)
	if look.Magnitude < 1e-4 then
		look = Vector3.new(rootFrame.LookVector.X, 0, rootFrame.LookVector.Z)
	end
	if look.Magnitude < 1e-4 then
		look = Vector3.new(0, 0, -1)
	else
		look = look.Unit
	end

	local origin = baseCF.Position + Vector3.new(0, rayUp, 0)
	local dir = Vector3.new(0, -(rayUp + rayDown), 0)

	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	rp.FilterDescendantsInstances = { root.Parent, workspace.Debris }
	rp.IgnoreWater = true

	local hit = Workspace:Raycast(origin, dir, rp)
	if hit then
		local pos = Vector3.new(baseCF.Position.X, hit.Position.Y, baseCF.Position.Z)
		return CFrame.lookAt(pos, pos + look)
	end

	local pos = Vector3.new(baseCF.Position.X, rootFrame.Position.Y, baseCF.Position.Z)
	return CFrame.lookAt(pos, pos + look)
end

local function GetHistoricalRootCFrame(net: any?, player: Player, targetTick: number): CFrame?
	if not net or targetTick <= 0 then
		return nil
	end

	local unifiedSnapshot = nil
	if typeof(net.GetPlayerUnifiedSnapshotAtTick) == "function" then
		local ok, result = pcall(function()
			return net:GetPlayerUnifiedSnapshotAtTick(player, targetTick)
		end)
		if ok then
			unifiedSnapshot = result
		end
	end

	if unifiedSnapshot
		and unifiedSnapshot.physics
		and typeof(unifiedSnapshot.physics.cframe) == "CFrame"
	then
		return unifiedSnapshot.physics.cframe
	end

	if typeof(net.GetStateAtTick) == "function" then
		local ok, result = pcall(function()
			return net:GetStateAtTick(player, targetTick)
		end)
		if ok and result and typeof(result.cframe) == "CFrame" then
			return result.cframe
		end
	end

	return nil
end

local function GetGroundClearanceAtCFrame(character: Model, rootCFrame: CFrame): number
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude

	local debris = Workspace:FindFirstChild("Debris")
	if debris then
		params.FilterDescendantsInstances = { character, debris }
	else
		params.FilterDescendantsInstances = { character }
	end

	local hit = Workspace:Raycast(rootCFrame.Position, Vector3.new(0, -AERIAL_GROUND_RAY_LENGTH, 0), params)
	if hit then
		return (rootCFrame.Position - hit.Position).Magnitude
	end

	return math.huge
end

local function CleanDistance(distance: number): number?
	if distance == math.huge or distance ~= distance then
		return nil
	end
	return distance
end

local function GetAttackerSnapshotTick(net: any?, player: Player, clientTick: number?): number?
	if not net or typeof(clientTick) ~= "number" then
		return nil
	end

	local offset = 0
	if typeof(net.GetClientTickOffset) == "function" then
		local ok, result = pcall(function()
			return net:GetClientTickOffset(player)
		end)
		if ok and typeof(result) == "number" then
			offset = result
		end
	end

	local serverTick = 0
	if typeof(net.GetTick) == "function" then
		serverTick = net:GetTick()
	end

	return math.clamp(math.floor(clientTick + offset + 0.5), 0, serverTick)
end

local function GetUnifiedSnapshotSafe(net: any?, player: Player, tick: number)
	if not net or typeof(net.GetPlayerUnifiedSnapshotAtTick) ~= "function" then
		return nil
	end

	local ok, result = pcall(function()
		return net:GetPlayerUnifiedSnapshotAtTick(player, tick)
	end)

	if ok then
		return result
	end

	return nil
end

local function IsAirborneHumanoidState(humanoidState: any): boolean
	return humanoidState == Enum.HumanoidStateType.Freefall
		or humanoidState == Enum.HumanoidStateType.FallingDown
end

local function ValidateAerialInfo(character: Model, rootCFrame: CFrame, velocity: Vector3?, inAir: boolean?, floorMaterial: any?, humanoidState: any?)
	local verticalVelocity = velocity and velocity.Y or 0
	local floorAir = floorMaterial == Enum.Material.Air
	local airborneState = IsAirborneHumanoidState(humanoidState)
	local groundClearance = GetGroundClearanceAtCFrame(character, rootCFrame)
	local allowed = (inAir == true or floorAir or airborneState) and verticalVelocity >= AERIAL_MIN_VY

	local info: {[string]: any} = {
		floorAir = floorAir,
		inAir = inAir == true,
		airborneState = airborneState,
		humanoidState = tostring(humanoidState),
		verticalVelocity = verticalVelocity,
		groundClearance = CleanDistance(groundClearance),
		minGroundClearance = AERIAL_MIN_GROUND_CLEARANCE,
		minVerticalVelocity = AERIAL_MIN_VY,
	}

	return allowed, info
end

local function ValidateAerialM1(player: Player, character: Model, net: any?, clientTick: number?, state: any, now: number)
	if Cooldowns:Has(player, "Aerial", now) then
		return false, {
			reason = "Cooldown",
			remaining = Cooldowns:GetRemaining(player, "Aerial", now),
		}
	end

	local targetTick = GetAttackerSnapshotTick(net, player, clientTick)
	local attempts: {any} = {}
	if targetTick then
		for _, offset in ipairs({ 0, -1, 1, -2, 2, -3, 3 }) do
			if math.abs(offset) <= AERIAL_SNAPSHOT_GRACE_TICKS then
				local sampleTick = targetTick + offset
				local snapshot = GetUnifiedSnapshotSafe(net, player, sampleTick)
				if snapshot and snapshot.physics and typeof(snapshot.physics.cframe) == "CFrame" then
					local allowed, info = ValidateAerialInfo(
						character,
						snapshot.physics.cframe,
						snapshot.physics.velocity,
						snapshot.gameplay and snapshot.gameplay.inAir,
						snapshot.humanoid and snapshot.humanoid.floorMaterial,
						snapshot.humanoid and snapshot.humanoid.state
					)
					info.tick = sampleTick
					info.offset = offset
					table.insert(attempts, info)
					if allowed then
						info.reason = "Snapshot"
						return true, info
					end
				end
			end
		end
	end

	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if root and humanoid then
		local allowed, info = ValidateAerialInfo(
			character,
			root.CFrame,
			root.AssemblyLinearVelocity,
			humanoid.FloorMaterial == Enum.Material.Air,
			humanoid.FloorMaterial,
			humanoid:GetState()
		)
		info.reason = allowed and "Current" or "Grounded"
		info.tick = targetTick
		info.attempts = attempts
		return allowed, info
	end

	return false, {
		reason = "MissingRootOrHumanoid",
		tick = targetTick,
		attempts = attempts,
	}
end

local function RegisterShortMovementOverride(
	net: any,
	player: Player,
	name: string,
	character: Model,
	duration: number,
	maxDrift: number,
	maxVerticalDrift: number
)
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then return end

	local startTime = os.clock()
	local startPos = root.Position
	local lastPos = startPos

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = { character, Workspace.Debris }
	rayParams.IgnoreWater = true

	local function validator(_: number, currentPhysics: { Position: Vector3, Velocity: Vector3 })
		if os.clock() - startTime >= duration then
			net:RemoveMovementOverride(player, name)
			return true
		end

		local pos = currentPhysics.Position
		local delta = pos - lastPos

		if delta.Magnitude > 1e-4 then
			local hit = Workspace:Raycast(lastPos, delta, rayParams)
			if hit then
				local clamped = hit.Position - delta.Unit * 0.15
				lastPos = clamped
				return false, CFrame.lookAt(clamped, clamped + root.CFrame.LookVector)
			end
		end

		local offset = pos - startPos
		local horizontal = Vector3.new(offset.X, 0, offset.Z)
		local vertical = offset.Y

		if horizontal.Magnitude > maxDrift or math.abs(vertical) > maxVerticalDrift then
			local clampedHorizontal = horizontal
			if horizontal.Magnitude > maxDrift then
				clampedHorizontal = horizontal.Unit * maxDrift
			end

			local clamped = startPos
				+ clampedHorizontal
				+ Vector3.new(0, math.clamp(vertical, -maxVerticalDrift, maxVerticalDrift), 0)

			lastPos = clamped
			return false, CFrame.lookAt(clamped, clamped + root.CFrame.LookVector)
		end

		lastPos = pos
		return true
	end

	net:RegisterMovementOverride(player, {
		Name = name,
		Fn = validator,
		SuppressCorrection = true,
		RefreshApprovedPosition = true,
	})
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

local function ReconcileEffect(character: Model, timestamp: number, actionId: any, hitIndex: number, fx: any)
	StateManager:Reconcile(character, "Effect", {
		ActionName = fx.ActionName,
		Sender = character,
		Target = fx.Target,
		Timestamp = timestamp,
		ActionId = actionId,
		HitIndex = hitIndex,
		WeaponName = fx.WeaponName,
		Args = fx.Args,
	})
end

local function ReconcileInterrupt(targetChar: Model, timestamp: number, actionId: any, reason: string, attackerChar: Model?, weaponName: string?)
	StateManager:Reconcile(targetChar, "Interrupt", {
		Reason = reason,
		Timestamp = timestamp,
		ActionId = actionId,
		Sender = attackerChar,
		WeaponName = weaponName,
	})
end

local function MakePairKey(a: any, b: any): string
	local sa = tostring(a)
	local sb = tostring(b)
	if sa < sb then
		return sa .. "|" .. sb
	end
	return sb .. "|" .. sa
end

local function MarkClashPair(a: any, b: any)
	ClashPairs[MakePairKey(a, b)] = Workspace:GetServerTimeNow() + CLASH_REJECT_TIME
end

local function IsClashPairActive(a: any, b: any): boolean
	local key = MakePairKey(a, b)
	local expiresAt = ClashPairs[key]
	if not expiresAt then return false end
	if expiresAt <= Workspace:GetServerTimeNow() then
		ClashPairs[key] = nil
		return false
	end
	return true
end

function IsTickInsideWindow(
	windowData: {startTick: number, rawStartTick: number?, endTick: number}?,
	testTick: number,
	preGraceTicks: number,
	postGraceTicks: number?
): boolean
	if not windowData then return false end
	local startTick = windowData.rawStartTick or windowData.startTick
	return testTick >= (startTick - preGraceTicks) and testTick <= (windowData.endTick + (postGraceTicks or 0))
end

function Vanguard.IsCharacterInParryWindow(character: Model?, player: Player?, testTick: number?, net: any?): boolean
	if not character or not character.Parent then
		return false
	end

	if player and typeof(testTick) == "number" then
		local graceTicks = if net then GetParryLatencyGraceTicks(net, player) else CombatFairness.GetDefenseConfig().ParryBaseGraceTicks
		if IsTickInsideWindow(ParryWindows[player.UserId], testTick, GetParryPreGraceTicks(graceTicks)) then
			return true
		end
	end

	return false
end

local function ConsumeParryWindow(player: Player?, character: Model?, net: any?)
	if not player then return end

	ParryWindows[player.UserId] = nil

	if character and character.Parent then
		character:SetAttribute("Parrying", false)
		StateManager:AddState(character, "Parrying", nil)
	end

	if net then
		net:RemovePersistentAction(player, "Anim_Vanguard_Parry_" .. tostring(player.UserId))
	end
end

local function HasIFrames(targetChar: Model, snapshotStates: any?): boolean
	if not targetChar then return false end

	if snapshotStates then
		local iframeState = snapshotStates["IFrame"] or snapshotStates["IFrames"]
		if iframeState and iframeState.Value == true then return true end
		local dashState = snapshotStates["Dashing"]
		if dashState and dashState.Value == true and dashState.DodgeImmune == true then return true end
		local spawnProtected = snapshotStates["SpawnProtected"]
		if spawnProtected and spawnProtected.Value == true then return true end
	end

	local targetId = GetStateIdFromCharacter(targetChar)
	if targetId then
		if StateManager:GetServerState(targetId, "IFrame") then return true end
		if StateManager:GetServerState(targetId, "IFrames") then return true end
		if StateManager:GetServerState(targetId, "SpawnProtected") then return true end
		local dashState = StateManager:GetServerState(targetId, "Dashing")
		if dashState and dashState.DodgeImmune == true then return true end
	end

	if targetChar:GetAttribute("IFrame") == true then return true end
	if targetChar:GetAttribute("IFrames") == true then return true end
	if targetChar:GetAttribute("SpawnProtected") == true then return true end
	if targetChar:GetAttribute("DodgeImmune") == true then return true end

	return false
end

local function StartClashWindow(player: Player, character: Model, duration: number, net: any)
	local uid = player.UserId
	local previousToken = 0
	if ClashWindows[uid] then
		previousToken = ClashWindows[uid].token
	end

	local token = previousToken + 1
	local startTick = net:GetTick()
	local endTick = startTick + SecondsToTicks(duration, net.TICK_DT)

	ClashWindows[uid] = {
		startTick = startTick,
		endTick = endTick,
		token = token,
	}

	character:SetAttribute("ClashWindow", true)
	StateManager:AddState(character, "ClashWindow", true, { Public = true, Duration = duration })

	task.delay(duration, function()
		if not character or not character.Parent then return end
		local current = ClashWindows[uid]
		if not current or current.token ~= token then return end

		character:SetAttribute("ClashWindow", false)
		StateManager:AddState(character, "ClashWindow", nil)
	end)

	task.delay(duration, function()
		local current = ClashWindows[uid]
		if not current or current.token ~= token then return end
		ClashWindows[uid] = nil
	end)
end

local function ClearClashWindow(player: Player, character: Model?)
	if character and character.Parent then
		character:SetAttribute("ClashWindow", false)
		StateManager:AddState(character, "ClashWindow", nil)
	end
end

local function ServerCancelCombatStates(char: Model)
	StateManager:AddState(char, "Action", nil)
	StateManager:AddState(char, "Swinging", nil)
	StateManager:AddState(char, "Locked", nil)
	StateManager:AddState(char, "Critical", nil)
	StateManager:AddState(char, "Blocking", nil)
	StateManager:AddState(char, "Parrying", nil)
	StateManager:AddState(char, "ClashWindow", nil)

	char:SetAttribute("Blocking", false)
	char:SetAttribute("ClashWindow", false)
	char:SetAttribute("Parrying", false)

	local plr = Players:GetPlayerFromCharacter(char)
	if plr then
		local existing = ClashWindows[plr.UserId]
		if existing then
			ClashWindows[plr.UserId] = {
				startTick = existing.startTick,
				endTick = existing.endTick,
				token = existing.token + 1,
			}
		end
	end

	SpeedManager:RemoveModifier(char, "SwingSlow")
	SpeedManager:RemoveModifier(char, "BlockSlow")
end

local function StopServerBlock(player: Player?, char: Model, net: any?, timestamp: number, actionId: any)
	if not player then
		return
	end

	StateManager:AddState(char, "Blocking", nil)
	StateManager:AddState(char, "Parrying", nil)
	StateManager:AddState(char, "Action", nil)
	char:SetAttribute("Blocking", false)
	char:SetAttribute("Parrying", false)
	SpeedManager:RemoveModifier(char, "BlockSlow")

	local trackId = "Vanguard_Block_" .. tostring(player.UserId)
	if net and typeof(net.RemovePersistentAction) == "function" then
		net:RemovePersistentAction(player, "Anim_" .. trackId)
	end

	ReconcileAction(char, "TertiaryEnded", "Block", timestamp, actionId, {
		Reason = "BlockBreak",
	})

	AnimationBroadcast:FireAllClients({
		Character = char,
		AnimationId = Animations.Block.AnimationId,
		Name = Animations.Block.Name,
		TrackId = trackId,
		Action = "Stop",
		Looped = true,
		Priority = Enum.AnimationPriority.Action,
		Speed = 1,
		ForceLocal = true,
		TransitionTime = 0.05,
		ActionId = actionId,
		Reason = "BlockBreak",
	})
end

local function ApplyImmediateHitStun(targetChar: Model, stunData: any?)
	local duration = 0.25
	local slowMult = 0.65

	if typeof(stunData) == "table" then
		if typeof(stunData.Duration) == "number" then
			duration = stunData.Duration
		end
		if typeof(stunData.SlowMult) == "number" then
			slowMult = stunData.SlowMult
		end
	end

	StateManager:AddState(targetChar, "Stunned", true, { Duration = duration })
	SpeedManager:AddModifier(targetChar, "StunSlow", "Mult", slowMult, 100)

	task.delay(duration, function()
		if targetChar and targetChar.Parent then
			SpeedManager:RemoveModifier(targetChar, "StunSlow")
			StateManager:AddState(targetChar, "Stunned", nil)
		end
	end)
end

local function ServerPerformHitboxCheck(
	attackerChar: Model,
	swingName: string,
	visual: boolean,
	player: Player,
	damageTable: any,
	targetTick: number,
	allowSet: {[any]: boolean}?,
	clientActionId: any?,
	unifiedActionId: any?,
	attackerCFrame: CFrame?,
	net: any?
)
	local formDataShared = FormModule.FormNameIndex[Vanguard.FormName]
	if not formDataShared then return {}, {}, nil end

	local hitboxParams = formDataShared.Hitboxes[swingName] or formDataShared.Hitboxes["Swing1"]
	if not hitboxParams then return {}, {}, nil end
	local moveTiming = GetMoveTiming(formDataShared, swingName)
	local isMoveParryable = moveTiming.Unparryable ~= true and moveTiming.Parryable ~= false
	local attackInstanceId = BuildAttackInstanceId(player, swingName, clientActionId, unifiedActionId, targetTick)

	local weaponID = attackerChar:GetAttribute("EquippedWeaponID")
	local _, weaponName, weaponMeta = DetectWeapon(attackerChar, weaponID)
	local weaponType = weaponMeta and weaponMeta.WeaponType or "Saber"

	local offsetVector = Vector3.new(unpack(hitboxParams.HitboxOffset))
	local hitboxSize = Vector3.new(unpack(hitboxParams.HitboxSize))
	local root = attackerChar:FindFirstChild("HumanoidRootPart")
	if not root then return {}, {}, nil end

	local rootCFrame = attackerCFrame or root.CFrame
	local baseCF = rootCFrame * CFrame.new(offsetVector)
	local hitboxCFrame = baseCF

	if swingName == "Aerial" then
		hitboxCFrame = GetGroundedHitboxCFrame(root, baseCF, 8, 120, rootCFrame)
	end

	local hits = hitboxManager:CreateHitbox(attackerChar, {
		CFrame = hitboxCFrame,
		Size = hitboxSize,
		Filter = { attackerChar },
		Visualize = visual or false,
		IncludeNPCs = true,
		Creator = player,
		Tick = targetTick,
	})

	local predictedResults = {}
	local fxPayloads = {}
	local hitboxRecord = {
		form = Vanguard.FormName,
		swingName = swingName,
		resolveTick = targetTick,
		contactTick = targetTick,
		attackInstanceId = attackInstanceId,
		actionId = clientActionId,
		clientActionId = clientActionId,
		unifiedActionId = unifiedActionId,
		moveTiming = moveTiming,
		cframe = hitboxCFrame,
		size = hitboxSize,
		visual = visual == true,
		originTick = targetTick,
		usingHistoricalOrigin = attackerCFrame ~= nil,
		targets = {},
	}
	local now = Workspace:GetServerTimeNow()
	local attackerId = GetCombatantIdFromCharacter(attackerChar)
	local attackerPlayer = Players:GetPlayerFromCharacter(attackerChar)

	for _, hit in ipairs(hits) do
		local targetChar: Model? = nil
		local targetId: any = nil
		local targetType = "NPC"

		if hit.Player then
			targetChar = hit.Player.Character
			targetId = hit.Player.UserId
			targetType = "Player"
			GetPlayerState(hit.Player).lastHitReceivedTime = now
		elseif hit.IsNPC and hit.Model then
			targetChar = hit.Model
			targetId = GetCombatantIdFromCharacter(hit.Model)
			targetType = "NPC"
		end

		if not targetChar or targetId == nil then continue end
		if allowSet and allowSet[targetId] ~= true and allowSet[tostring(targetId)] ~= true then continue end

		local defenderRoot = targetChar:FindFirstChild("HumanoidRootPart")
		if not defenderRoot then continue end

		local snapshotStates = hit.Snapshot and hit.Snapshot.States or {}
		if HasIFrames(targetChar, snapshotStates) then continue end

		local defenderPlayer = hit.Player

		local isParrying = false
		local isPerfectParry = false
		local parryTrace = nil
		if targetType == "Player" then
			isParrying, isPerfectParry, parryTrace = EvaluatePlayerParryWindow(net, defenderPlayer, targetId, targetTick)
		else
			local snapParry = snapshotStates["Parrying"] ~= nil and snapshotStates["Parrying"].Value == true
			local attrParry = targetChar:GetAttribute("Parrying") == true
			local smParry = StateManager:GetServerState(GetStateIdFromCharacter(targetChar), "Parrying") ~= nil
			isParrying = snapParry or attrParry or smParry
		end

		local isBlocking = (snapshotStates["Blocking"] ~= nil and snapshotStates["Blocking"].Value == true)
			or targetChar:GetAttribute("Blocking") == true
			or (StateManager:GetServerState(GetStateIdFromCharacter(targetChar), "Blocking") ~= nil)

		local isDefenderClashing = false
		if targetType == "Player" then
			local w = ClashWindows[targetId]
			if IsTickInsideWindow(w, targetTick, REWIND_GRACE_TICKS) then
				isDefenderClashing = true
			end
		else
			local snapClash = snapshotStates["ClashWindow"] ~= nil and snapshotStates["ClashWindow"].Value == true
			local attrClash = targetChar:GetAttribute("ClashWindow") == true
			local smClash = StateManager:GetServerState(GetStateIdFromCharacter(targetChar), "ClashWindow") ~= nil
			isDefenderClashing = snapClash or attrClash or smClash
		end

		local isAttackerClashing = false
		if attackerPlayer then
			local w = ClashWindows[attackerPlayer.UserId]
			if IsTickInsideWindow(w, targetTick, REWIND_GRACE_TICKS) then
				isAttackerClashing = true
			end
		else
			isAttackerClashing = StateManager:GetServerState(GetStateIdFromCharacter(attackerChar), "ClashWindow") ~= nil
				or attackerChar:GetAttribute("ClashWindow") == true
		end

		local attackerOffset = rootCFrame.Position - defenderRoot.Position
		local toAttacker = attackerOffset.Magnitude > 1e-4 and attackerOffset.Unit or rootCFrame.LookVector
		local dot = toAttacker:Dot(defenderRoot.CFrame.LookVector)

		local hitType = "Hit"
		local fxArgs: any = {}
		local forcedClash = IsClashPairActive(attackerId, targetId)

		local defenderData = defenderPlayer and data:GetActiveCharacterData(defenderPlayer) or nil
		local attackerData = attackerPlayer and data:GetActiveCharacterData(attackerPlayer) or nil

		if forcedClash or (isAttackerClashing and isDefenderClashing) then
			hitType = "Clash"
			fxArgs = {
				Type = "Clash",
				Attacker = attackerChar,
				WeaponID = targetChar:GetAttribute("EquippedWeaponID"),
				AttackerWeaponID = weaponID,
				Form = targetChar:GetAttribute("CurrentForm") or Vanguard.FormName,
				DataSync = math.random(1, 2),
			}
			MarkClashPair(attackerId, targetId)
		elseif isMoveParryable and isParrying and dot >= -0.4 then
			hitType = if isPerfectParry then "PerfectParry" else "Parry"
			fxArgs = {
				Type = "Parry",
				PerfectParry = isPerfectParry,
				Attacker = attackerChar,
				AttackerWeaponID = weaponID,
				WeaponID = targetChar:GetAttribute("EquippedWeaponID"),
				DefenderForm = defenderData and defenderData.Cosmetics and defenderData.Cosmetics.SaberForm or nil,
				AttackerForm = attackerData and attackerData.Cosmetics and attackerData.Cosmetics.SaberForm or nil,
				DataSync = math.random(1, 2),
			}
		elseif isBlocking and dot >= -0.4 then
			local posture = GetPostureValueForCharacter(targetChar, defenderPlayer)
			local postureDamage = CalculatePredictedBlockPostureDamage(targetChar, defenderPlayer, damageTable)
			if posture - postureDamage <= 0 then
				hitType = "BlockBreak"
				fxArgs = {
					Type = "BlockBreak",
					WeaponID = targetChar:GetAttribute("EquippedWeaponID"),
					Form = targetChar:GetAttribute("CurrentForm") or Vanguard.FormName,
				}
			else
				hitType = "Block"
				fxArgs = {
					Type = "Block",
					Attacker = attackerChar,
					WeaponID = targetChar:GetAttribute("EquippedWeaponID"),
					AttackerWeaponID = weaponID,
					Form = targetChar:GetAttribute("CurrentForm") or Vanguard.FormName,
					DataSync = math.random(1, 2),
				}
			end
		else
			hitType = "Hit"
			fxArgs = {
				Type = "Hit",
				WeaponID = weaponID,
				WeaponType = weaponType,
				DataSync = math.random(1, 3),
				Knockback = damageTable.Knockback or nil,
				Stun = damageTable.Stun or nil,
			}
		end

		if parryTrace then
			parryTrace.hitType = hitType
			parryTrace.dot = dot
			parryTrace.attacker = attackerPlayer and attackerPlayer.Name or attackerChar.Name
			parryTrace.swingName = swingName
			parryTrace.attackInstanceId = attackInstanceId
			parryTrace.moveParryable = isMoveParryable
			print("[ParryTrace]", parryTrace)
		end

		local interruptTimestamp = Workspace:GetServerTimeNow()
		local interruptActionId = targetTick

		if hitType == "Parry" or hitType == "PerfectParry" then
			if defenderPlayer then
				if CombatFairness.GetDefenseConfig().ParrySuccessClearsCooldown ~= false then
					Cooldowns:Clear(defenderPlayer, "Parry")
				end
				ConsumeParryWindow(defenderPlayer, targetChar, net)

				ReconcileAction(targetChar, "ParrySuccess", "Parry", interruptTimestamp, interruptActionId, {
					Attacker = attackerChar,
					PerfectParry = hitType == "PerfectParry",
				})
			elseif targetChar:GetAttribute("NPC_ID") ~= nil then
				pcall(function()
					require(ServerScriptService.Server.npc.npcActions.form.NPCVanguard).MarkParrySuccess(targetChar)
				end)
			end

			ServerCancelCombatStates(attackerChar)
		elseif hitType == "Hit" then
			if isBlocking or targetChar:GetAttribute("Blocking") == true then
				StopServerBlock(defenderPlayer, targetChar, net, interruptTimestamp, interruptActionId)
			end
			ServerCancelCombatStates(targetChar)
			ApplyImmediateHitStun(targetChar, damageTable and damageTable.Stun)
			ReconcileInterrupt(targetChar, interruptTimestamp, interruptActionId, hitType, attackerChar, weaponName)
		elseif hitType == "BlockBreak" then
			StopServerBlock(defenderPlayer, targetChar, net, interruptTimestamp, interruptActionId)
			ReconcileInterrupt(targetChar, interruptTimestamp, interruptActionId, hitType, attackerChar, weaponName)
		end

		table.insert(fxPayloads, {
			Target = targetId,
			ActionName = fxArgs.Type,
			Args = fxArgs,
			WeaponName = weaponName,
		})

		table.insert(predictedResults, {
			TargetId = targetId,
			TargetType = targetType,
			HitType = hitType,
			EnemyChar = targetChar,
			WeaponName = weaponName,
			AttackInstanceId = attackInstanceId,
			MoveTiming = moveTiming,
		})
		table.insert(hitboxRecord.targets, {
			TargetId = targetId,
			TargetType = targetType,
			HitType = hitType,
			WeaponName = weaponName,
			AttackInstanceId = attackInstanceId,
		})
	end

	return predictedResults, fxPayloads, hitboxRecord
end

local function ServerPerformHitboxCheckWithFallback(
	attackerChar: Model,
	swingName: string,
	visual: boolean,
	player: Player,
	damageTable: any,
	targetTick: number,
	allowSet: {[any]: boolean}?,
	clientActionId: any?,
	unifiedActionId: any?,
	net: any?
)
	local attackerCFrame = GetHistoricalRootCFrame(net, player, targetTick)
	local predictedHits, fxPayloads, hitboxRecord = ServerPerformHitboxCheck(
		attackerChar,
		swingName,
		visual,
		player,
		damageTable,
		targetTick,
		allowSet,
		clientActionId,
		unifiedActionId,
		attackerCFrame,
		net
	)

	if #predictedHits > 0 or targetTick <= 0 then
		return predictedHits, fxPayloads, hitboxRecord
	end

	local fallbackAttempts = {}
	for _, offset in ipairs(HITBOX_FALLBACK_TICK_OFFSETS) do
		local fallbackTick = targetTick + offset
		if fallbackTick > 0 then
			local fallbackAttackerCFrame = GetHistoricalRootCFrame(net, player, fallbackTick)
			local fallbackHits, fallbackFX, fallbackRecord = ServerPerformHitboxCheck(
				attackerChar,
				swingName,
				visual,
				player,
				damageTable,
				fallbackTick,
				allowSet,
				clientActionId,
				unifiedActionId,
				fallbackAttackerCFrame,
				net
			)

			table.insert(fallbackAttempts, {
				tick = fallbackTick,
				offset = offset,
				hits = #fallbackHits,
			})

			if #fallbackHits > 0 then
				if fallbackRecord then
					fallbackRecord.primaryResolveTick = targetTick
					fallbackRecord.fallbackOffset = offset
					fallbackRecord.fallbackAttempts = fallbackAttempts
				end
				return fallbackHits, fallbackFX, fallbackRecord
			end
		end
	end

	if hitboxRecord then
		hitboxRecord.fallbackAttempts = fallbackAttempts
	end

	return predictedHits, fxPayloads, hitboxRecord
end

function Vanguard.RequestLight(player: Player, pathData: any, tickID: number, net: any)
	local context = net
	net = ResolveNetwork(net)
	for _, attackers in pairs(HitRegistry) do
		attackers[player.UserId] = nil
		attackers[tostring(player.UserId)] = nil
	end

	local clientTime = pathData.timestamp
	local character = player.Character
	if not character or not CanPerformAction(character) then
		if character then
			ReconcileAction(character, "PrimaryCanceled", "LightAttack", clientTime, ResolveActionId(pathData, tickID, context))
		end
		return MakeResult(false, "CannotPerformLight")
	end

	local state = GetPlayerState(player)
	local now = Workspace:GetServerTimeNow()

	local requestedSwingName = pathData.SwingName
	local requestedIsAerial = (requestedSwingName == "Aerial")

	local aerialApproved = false
	local aerialValidation: any = nil
	if requestedIsAerial then
		aerialApproved, aerialValidation = ValidateAerialM1(player, character, net, tickID, state, now)
	end

	local function ExecuteAttack(finalSwingName: string, isAerial: boolean)
		if now - state.lastSwingTime > SWING_RESET_TIME then
			state.swingNum = 1
		end
		state.lastSwingTime = now

		if isAerial then
			Cooldowns:Start(player, "Aerial", AERIAL_COOLDOWN, now)
			state.swingNum = 1
		end

		local swingAnim = Animations[finalSwingName] or Animations.Swing1
		local animMeta = GetAnimMetaData(swingAnim)
		local formDataShared = FormModule.FormNameIndex[Vanguard.FormName]
		local moveTiming = GetMoveTiming(formDataShared, finalSwingName)
		local actionId = ResolveActionId(pathData, tickID, context)
		local actionKey = tostring(actionId)

		StorePendingAnimation(player, actionKey, {
			startTime = pathData.timestamp,
			trackId = swingAnim.Name,
			intent = "LightAttack",
			swingNum = state.swingNum,
			meta = animMeta,
			swingName = finalSwingName,
		}, (animMeta.Duration > 0 and animMeta.Duration or 0.7) + 1)

		if not isAerial then
			local usedSwingNumber = tonumber(string.match(finalSwingName, "^Swing(%d+)$"))
			if usedSwingNumber then
				state.swingNum = (usedSwingNumber < 4) and (usedSwingNumber + 1) or 1
			else
				state.swingNum = (state.swingNum % 4) + 1
			end
		end

		if isAerial then
			RegisterShortMovementOverride(
				net,
				player,
				"Vanguard_Aerial",
				character,
				0.45,
				28,
				35
			)
		else
			net:RemoveMovementOverride(player, "Vanguard_Aerial")
		end

		local startTick = net:GetTick()
		local dur = animMeta.Duration > 0 and animMeta.Duration or 0.7
		local endTick = startTick + SecondsToTicks(math.max(0.05, dur - 0.3), net.TICK_DT)
		StateManager:AddState(character, "Action", true, { StartTick = startTick, EndTick = endTick, ReplicateToClient = true })
		StateManager:AddState(character, "Swinging", true, { StartTick = startTick, EndTick = endTick, ReplicateToClient = true })
		SpeedManager:AddModifier(character, "SwingSlow", "Base", 12.5, 10)

		ReconcileAction(character, "PrimaryStarted", "LightAttack", clientTime, actionId, { SwingName = finalSwingName })

		local trackId = "Vanguard_" .. tostring(actionId) .. ":Primary:" .. finalSwingName
		local holdAtN, holdDur = FormModule.GetWindupHold("Vanguard", finalSwingName)
		holdDur = holdDur or 0

		local startServerTime = Workspace:GetServerTimeNow()

		local animationPayload = {
			Character = character,
			AnimationId = swingAnim.AnimationId,
			Name = swingAnim.Name,
			Action = "Play",
			TrackId = trackId,
			Tag = "Combat",
			StartServerTime = startServerTime,
			BaseSpeed = 1,
			Looped = false,
			Priority = Enum.AnimationPriority.Action,
			TransitionTime = 0.05,
			SyncTime = true,
			Duration = dur,
			ActionId = actionId,
			SwingName = finalSwingName,
			HoldAtN = holdAtN,
			HoldDuration = holdDur,
			MoveTiming = moveTiming,
		}
		StateManager:AddState(character, "Swinging", true, {
			StartTick = startTick,
			EndTick = endTick,
			ReplicateToClient = true,
			Animation = animationPayload,
		})
		net:AddPersistentAction(player, "Anim_" .. trackId, nil, animationPayload, dur)

		local endActionId = actionId
		task.delay(math.max(0, dur - 0.3), function()
			if not character.Parent then return end
			StateManager:AddState(character, "Action", nil)
			StateManager:AddState(character, "Swinging", nil)
			SpeedManager:RemoveModifier(character, "SwingSlow")
			net:RemoveMovementOverride(player, "Vanguard_Aerial")
			net:RemovePersistentAction(player, "Anim_" .. trackId)
			ClearClashWindow(player, character)
			ReconcileAction(character, "PrimaryEnded", "LightAttack", clientTime, endActionId)
		end)

		return {
			swingName = finalSwingName,
			isAerial = isAerial,
			trackId = trackId,
			animation = animationPayload,
			startTick = startTick,
			endTick = endTick,
		}
	end

	local attackInfo
	if requestedIsAerial and aerialApproved then
		attackInfo = ExecuteAttack("Aerial", true)
	else
		local groundSwingName = requestedSwingName
		if requestedIsAerial then
			groundSwingName = "Swing" .. state.swingNum
		end
		if not Animations[groundSwingName] then
			groundSwingName = "Swing" .. state.swingNum
		end
		attackInfo = ExecuteAttack(groundSwingName, false)
	end

	return MakeResult(true, nil, {
		combat = "RequestLight",
		attack = attackInfo,
		animation = attackInfo and attackInfo.animation or nil,
		aerialValidation = aerialValidation,
		clientTick = tickID,
	})
end

function Vanguard.RequestLightAttack(player: Player, pathData: any, tick: number, net: any)
	local context = net
	net = ResolveNetwork(net)
	local clientTime = pathData.timestamp
	local character = player.Character
	if not character or not tick then
		return MakeResult(false, "CharacterNotReady")
	end

	local combatantId = GetStateIdFromCharacter(character)
	if combatantId then
		if StateManager:GetServerState(combatantId, "Stunned") then return MakeResult(false, "Stunned") end
		if StateManager:GetServerState(combatantId, "Dead") then return MakeResult(false, "Dead") end
	end

	local actionId = ResolveActionId(pathData, tick, context)
	local actionKey = tostring(actionId)
	local animEntry = ConsumeAnimEntry(player.UserId, actionKey)
	if not animEntry or animEntry.intent ~= "LightAttack" then
		ReconcileAction(character, "PrimaryCanceled", "LightAttack", clientTime, actionId)
		return MakeResult(false, "MissingLightWindup")
	end

	local swingName = (animEntry.swingName :: any) or pathData.SwingName or ("Swing" .. animEntry.swingNum)
	local isTrueAerial = (swingName == "Aerial")

	local profile = GetProfile(player)
	if not profile or not profile.Weapons then return MakeResult(false, "MissingProfile") end

	local equippedSlot = character:GetAttribute("EquippedWeaponSlot")
	local slot = (equippedSlot == "Primary" or equippedSlot == "Secondary") and equippedSlot or "Primary"

	local slotData = profile.Weapons[slot]
	if not slotData then return MakeResult(false, "MissingWeaponSlot") end

	local _, _, weaponStats = DetectWeapon(character, slotData.ID)
	if not weaponStats then return MakeResult(false, "WeaponNotAttached") end

	local formData = FormInfo[FORM_INDEX]
	local damageMult = formData and formData.DamageMultiplier or 1

	local damageTable: any = {
		Damage = weaponStats.SwingDamage * damageMult,
		DamageRaw = weaponStats.SwingDamage,
		DamageType = weaponStats.WeaponType,
		Stun = {
			Duration = 0.25,
			SlowMult = 0.65,
		},
	}
	ApplyCombatTuning(damageTable, weaponStats, formData, "Light")

	if swingName == "Swing4" then
		damageTable.Heavy = true
		damageTable.Ragdoll = { RagdollTime = 1 }
		damageTable.KnockbackTemplate = {
			Strength = 25,
			UpwardForce = 0.1,
			Duration = 0.1,
		}
	end

	if isTrueAerial then
		damageTable.Aerial = true
		damageTable.Stun = {
			Duration = 0.35,
			SlowMult = 0.55,
		}
	end

	if not character.Parent then return MakeResult(false, "CharacterRemoved") end

	local settleSeconds = GetDefenderInputSettleSeconds(net, player)
	if settleSeconds > 0 then
		task.wait(settleSeconds)
		if not character.Parent then return MakeResult(false, "CharacterRemoved") end
	end

	local resolveTick = GetResolveTick(net, player, tick)

	local cfg = net.CombatConfig
	local mode = cfg and cfg.Mode or "Defender"
	local allowSet = (mode == "Attacker") and BuildTargetAllowSet(pathData) or nil

	local attackerRoot = character:FindFirstChild("HumanoidRootPart")
	StartClashWindow(player, character, CLASH_ACTIVE_TIME, net)
	local predictedHits, fxPayloads, hitboxRecord = ServerPerformHitboxCheckWithFallback(character, swingName, false, player, damageTable, resolveTick, allowSet, actionId, ResolveUnifiedActionId(context), net)

	for i, result in ipairs(predictedHits) do
		if result.TargetId and result.EnemyChar then
			if HasIFrames(result.EnemyChar, nil) then continue end

			local fx = fxPayloads[i]

			if damageTable.KnockbackTemplate then
				local defenderRoot = result.EnemyChar:FindFirstChild("HumanoidRootPart")
				if attackerRoot and defenderRoot then
					local kb = table.clone(damageTable.KnockbackTemplate)
					kb.Direction = (defenderRoot.Position - attackerRoot.Position).Unit
					damageTable.Knockback = kb
				end
			end

			if fx then
				FXManager.Play((fx.WeaponName or "EnergyBlade") .. "FX", result.EnemyChar, fx.Args)
				ReconcileEffect(character, clientTime, actionId, i, fx)
			end

			if result.HitType == "Clash" then continue end

			task.spawn(function()
				if HasIFrames(result.EnemyChar, nil) then return end

				local finalDamageTable = table.clone(damageTable)
				finalDamageTable.KnockbackTemplate = nil

				if result.HitType == "Parry" or result.HitType == "PerfectParry" then
					finalDamageTable.Stun = nil
					finalDamageTable.Knockback = nil
					finalDamageTable.Ragdoll = nil
					finalDamageTable.ForceParry = true
					finalDamageTable.PerfectParry = result.HitType == "PerfectParry"
				elseif result.HitType == "Block" then
					finalDamageTable.Stun = nil
					finalDamageTable.Knockback = nil
					finalDamageTable.Ragdoll = nil
					finalDamageTable.ForceBlock = true
				elseif result.HitType == "Hit" then
					finalDamageTable.IgnoreParry = true
				end

				finalDamageTable.NetworkService = net
				DamageHandler.CalculateDamage(player, result.EnemyChar, finalDamageTable)
			end)
		end
	end

	PendingActions[player.UserId] = PendingActions[player.UserId] or {}
	PendingActions[player.UserId][tick] = {
		actionType = "LightAttack",
		resolveTick = resolveTick,
		swingName = swingName,
	}

	return MakeResult(true, nil, {
		combat = "RequestLightAttack",
		swingName = swingName,
		resolveTick = resolveTick,
		hitbox = hitboxRecord,
		hits = hitboxRecord and hitboxRecord.targets or {},
		fx = fxPayloads,
		clientTick = tick,
	})
end

function Vanguard.RequestHeavy(player: Player, pathData: any, tickID: number, net: any)
	local context = net
	net = ResolveNetwork(net)
	for _, attackers in pairs(HitRegistry) do
		attackers[player.UserId] = nil
		attackers[tostring(player.UserId)] = nil
	end

	local clientTime = pathData.timestamp
	local actionId = ResolveActionId(pathData, tickID, context)
	local character = player.Character
	if not character or not CanPerformAction(character) then
		if character then
			ReconcileAction(character, "SecondaryCanceled", "HeavyAttack", clientTime, actionId)
		end
		return MakeResult(false, "CannotPerformHeavy")
	end

	local state = GetPlayerState(player)
	local now = Workspace:GetServerTimeNow()

	local timeSinceLast = now - (state.lastHeavyTime or 0)
	local isFollowUp = (state.heavyStage == "Initial" and timeSinceLast < 0.9)
	if not isFollowUp and Cooldowns:Has(player, "Crit", now) then
		return MakeResult(false, "CritCooldown", {
			remaining = Cooldowns:GetRemaining(player, "Crit", now),
		})
	end

	local stageName = isFollowUp and "FollowUp" or "Initial"
	local swingName = isFollowUp and "CritFollowUp" or "Heavy"
	local swingAnim = Animations[swingName]
	local animMeta = GetAnimMetaData(swingAnim)
	local formDataShared = FormModule.FormNameIndex[Vanguard.FormName]
	local moveTiming = GetMoveTiming(formDataShared, swingName)

	state.heavyStage = stageName
	state.lastHeavyTime = now

	local actionKey = tostring(actionId)

	StorePendingAnimation(player, actionKey, {
		startTime = pathData.timestamp,
		trackId = swingAnim.Name,
		intent = "HeavyAttack",
		stage = stageName,
		meta = animMeta,
	}, (animMeta.Duration > 0 and animMeta.Duration or 0.7) + 1)

	RegisterShortMovementOverride(
		net,
		player,
		"Vanguard_HeavyLunge",
		character,
		0.35,
		12,
		6
	)

	local startTick = net:GetTick()
	local dur = animMeta.Duration > 0 and animMeta.Duration or 0.7
	local endTick = startTick + SecondsToTicks(math.max(0.05, dur - 0.15), net.TICK_DT)

	StateManager:AddState(character, "Action", true, { StartTick = startTick, EndTick = endTick, ReplicateToClient = true })

	ReconcileAction(character, "SecondaryStarted", "HeavyAttack", clientTime, actionId, { SwingName = swingName, Stage = stageName })

	local trackId = "Vanguard_" .. tostring(actionId) .. ":Secondary:" .. swingName
	local startServerTime = Workspace:GetServerTimeNow()

	local animationPayload = {
		Character = character,
		AnimationId = swingAnim.AnimationId,
		Name = swingAnim.Name,
		Action = "Play",
		TrackId = trackId,
		Tag = "Combat",
		StartServerTime = startServerTime,
		BaseSpeed = 1,
		Looped = false,
		Priority = Enum.AnimationPriority.Action,
		TransitionTime = 0.05,
		SyncTime = true,
		Duration = dur,
		ActionId = actionId,
		SwingName = swingName,
		Stage = stageName,
		MoveTiming = moveTiming,
	}
	StateManager:AddState(character, "Action", true, {
		StartTick = startTick,
		EndTick = endTick,
		ReplicateToClient = true,
		Animation = animationPayload,
	})
	net:AddPersistentAction(player, "Anim_" .. trackId, nil, animationPayload, dur)

	local endActionId = actionId

	task.delay(math.max(0, dur - 0.15), function()
		if not character.Parent then return end

		if state.lastHeavyTime == now then
			StateManager:AddState(character, "Action", nil)
			net:RemoveMovementOverride(player, "Vanguard_HeavyLunge")
			net:RemovePersistentAction(player, "Anim_" .. trackId)
			ClearClashWindow(player, character)

			ReconcileAction(character, "SecondaryEnded", "HeavyAttack", clientTime, endActionId)

			if stageName == "FollowUp" then
				state.heavyStage = "Idle"
				Cooldowns:Start(player, "Crit", 3, Workspace:GetServerTimeNow())
			else
				state.heavyStage = "Initial"
				task.delay(0.9, function()
					if state.heavyStage == "Initial" and state.lastHeavyTime == now then
						state.heavyStage = "Idle"
						Cooldowns:Start(player, "Crit", 3, Workspace:GetServerTimeNow())
					end
				end)
			end
		end
	end)

	return MakeResult(true, nil, {
		combat = "RequestHeavy",
		attack = {
			swingName = swingName,
			stage = stageName,
			trackId = trackId,
			animation = animationPayload,
			startTick = startTick,
			endTick = endTick,
		},
		animation = animationPayload,
		clientTick = tickID,
	})
end

function Vanguard.RequestHeavyAttack(player: Player, pathData: any, tick: number, net: any)
	local context = net
	net = ResolveNetwork(net)
	local actionId = ResolveActionId(pathData, tick, context)
	local character = player.Character
	if not character or not tick then
		return MakeResult(false, "CharacterNotReady")
	end

	local combatantId = GetStateIdFromCharacter(character)
	if combatantId then
		if StateManager:GetServerState(combatantId, "Stunned") then return MakeResult(false, "Stunned") end
		if StateManager:GetServerState(combatantId, "Dead") then return MakeResult(false, "Dead") end
	end

	local actionKey = tostring(actionId)
	local animEntry = ConsumeAnimEntry(player.UserId, actionKey)
	if not animEntry or animEntry.intent ~= "HeavyAttack" then
		return MakeResult(false, "MissingHeavyWindup")
	end

	local profile = GetProfile(player)
	if not profile or not profile.Weapons then return MakeResult(false, "MissingProfile") end

	local slotData = profile.Weapons["Primary"]
	if not slotData then return MakeResult(false, "MissingWeaponSlot") end

	local _, _, weaponStats = DetectWeapon(character, slotData.ID)
	if not weaponStats then return MakeResult(false, "WeaponNotAttached") end

	local formData = FormInfo[FORM_INDEX]
	local heavyMult = formData and formData.HeavyDamageMultiplier or 1.5
	local isFollowUp = animEntry.stage == "FollowUp"

	local damageTable: any = {
		Damage = weaponStats.SwingDamage * heavyMult,
		DamageRaw = weaponStats.SwingDamage,
		DamageType = weaponStats.WeaponType,
		Heavy = true,
		Stun = { Duration = 0.6 },
	}
	ApplyCombatTuning(damageTable, weaponStats, formData, "Heavy")

	if isFollowUp then
		damageTable.Damage = damageTable.Damage * 0.5
		damageTable.BlockBreak = false
	else
		damageTable.Ragdoll = { RagdollTime = 1 }
		damageTable.KnockbackTemplate = {
			Strength = 25,
			UpwardForce = 0.1,
			Duration = 0.1,
		}
	end

	local swingName = isFollowUp and "CritFollowUp" or "Heavy"
	local resolveTick = GetResolveTick(net, player, tick)
	local clientTime = pathData.timestamp

	local cfg = net.CombatConfig
	local mode = cfg and cfg.Mode or "Defender"
	local allowSet = (mode == "Attacker") and BuildTargetAllowSet(pathData) or nil

	local attackerRoot = character:FindFirstChild("HumanoidRootPart")
	StartClashWindow(player, character, CLASH_ACTIVE_TIME, net)
	local predictedHits, fxPayloads, hitboxRecord = ServerPerformHitboxCheckWithFallback(character, swingName, true, player, damageTable, resolveTick, allowSet, actionId, ResolveUnifiedActionId(context), net)

	for i, result in ipairs(predictedHits) do
		if result.EnemyChar then
			if HasIFrames(result.EnemyChar, nil) then continue end

			local fx = fxPayloads[i]

			if damageTable.KnockbackTemplate then
				local defenderRoot = result.EnemyChar:FindFirstChild("HumanoidRootPart")
				if attackerRoot and defenderRoot then
					local kb = table.clone(damageTable.KnockbackTemplate)
					kb.Direction = (defenderRoot.Position - attackerRoot.Position).Unit
					damageTable.Knockback = kb
				end
			end

			if fx then
				FXManager.Play((fx.WeaponName or "EnergyBlade") .. "FX", result.EnemyChar, fx.Args)
				ReconcileEffect(character, clientTime, actionId, i, fx)
			end

			if result.HitType == "Clash" then continue end

			task.spawn(function()
				if HasIFrames(result.EnemyChar, nil) then return end

				local finalDamageTable = table.clone(damageTable)
				finalDamageTable.KnockbackTemplate = nil

				if result.HitType == "Parry" or result.HitType == "PerfectParry" then
					finalDamageTable.Damage = 0
					finalDamageTable.Stun = nil
					finalDamageTable.Knockback = nil
					finalDamageTable.Ragdoll = nil
					finalDamageTable.ForceParry = true
					finalDamageTable.PerfectParry = result.HitType == "PerfectParry"
				elseif result.HitType == "Block" then
					finalDamageTable.Damage = 0
					finalDamageTable.Stun = nil
					finalDamageTable.Knockback = nil
					finalDamageTable.Ragdoll = nil
					finalDamageTable.ForceBlock = true
				elseif result.HitType == "Hit" then
					finalDamageTable.IgnoreParry = true
				end

				finalDamageTable.NetworkService = net
				DamageHandler.CalculateDamage(player, result.EnemyChar, finalDamageTable)
			end)
		end
	end

	return MakeResult(true, nil, {
		combat = "RequestHeavyAttack",
		swingName = swingName,
		resolveTick = resolveTick,
		hitbox = hitboxRecord,
		hits = hitboxRecord and hitboxRecord.targets or {},
		fx = fxPayloads,
		clientTick = tick,
	})
end

function Vanguard.Block(player: Player, pathData: any, tick: number, net: any)
	local context = net
	net = ResolveNetwork(net)
	local character = player.Character
	if not character then return MakeResult(false, "CharacterNotReady") end

	local clientRequestedStage = pathData.Stage
	local clientTime = pathData.timestamp
	local actionId = ResolveActionId(pathData, tick or pathData.Tick or pathData.tick or math.floor((clientTime or 0) * 1000), context)
	local isCurrentlyBlocking = StateManager:GetServerState(GetStateIdFromCharacter(character), "Blocking")

	if clientRequestedStage == "Start" then
		if not CanPerformAction(character) then return MakeResult(false, "CannotBlock") end
		if isCurrentlyBlocking then return MakeResult(false, "AlreadyBlocking") end

		local startTick = net:GetTick()
		StateManager:AddState(character, "Blocking", true, { Public = true, StartTick = startTick, ReplicateToClient = true })
		StateManager:AddState(character, "Action", true, { Public = true, StartTick = startTick, ReplicateToClient = true })
		character:SetAttribute("Blocking", true)
		SpeedManager:AddModifier(character, "BlockSlow", "Base", 6, 100)

		ReconcileAction(character, "TertiaryStarted", "Block", clientTime, actionId)

		local animationPayload = {
			Character = character,
			AnimationId = Animations.Block.AnimationId,
			Name = Animations.Block.Name,
			TrackId = "Vanguard_Block_" .. tostring(player.UserId),
			Action = "Play",
			Looped = true,
			Priority = Enum.AnimationPriority.Action,
			Speed = 1,
			StartServerTime = Workspace:GetServerTimeNow(),
			ActionId = actionId,
		}
		StateManager:AddState(character, "Blocking", true, {
			Public = true,
			StartTick = startTick,
			ReplicateToClient = true,
			Animation = animationPayload,
		})
		net:AddPersistentAction(player, "Anim_" .. animationPayload.TrackId, nil, animationPayload, -1)

		return MakeResult(true, nil, {
			combat = "Block",
			stage = "Start",
			animation = animationPayload,
			clientTick = tick,
		})

	elseif clientRequestedStage == "End" then
		if not isCurrentlyBlocking and character:GetAttribute("Blocking") ~= true then
			return MakeResult(false, "NotBlocking")
		end

		StateManager:AddState(character, "Blocking", nil)
		StateManager:AddState(character, "Action", nil)
		character:SetAttribute("Blocking", false)
		SpeedManager:RemoveModifier(character, "BlockSlow")

		ReconcileAction(character, "TertiaryEnded", "Block", clientTime, actionId)

		local animationPayload = {
			Character = character,
			AnimationId = Animations.Block.AnimationId,
			Name = Animations.Block.Name,
			TrackId = "Vanguard_Block_" .. tostring(player.UserId),
			Action = "Stop",
			Looped = true,
			Priority = Enum.AnimationPriority.Action,
			Speed = 1,
			ActionId = actionId,
		}
		net:RemovePersistentAction(player, "Anim_" .. animationPayload.TrackId)
		AnimationBroadcast:FireAllClients(animationPayload, player)

		return MakeResult(true, nil, {
			combat = "Block",
			stage = "End",
			animation = animationPayload,
			clientTick = tick,
		})
	end

	return MakeResult(false, "InvalidBlockStage")
end

function Vanguard.Parry(player: Player, pathData: any, tick: number, net: any)
	local context = net
	net = ResolveNetwork(net)
	local character = player.Character
	if not character or not CanPerformAction(character) then return MakeResult(false, "CannotParry") end

	local clientTime = pathData.timestamp
	local nowTick = net:GetTick()
	local actionId = ResolveActionId(pathData, tick or pathData.Tick or pathData.tick or nowTick, context)

	local defenseConfig = CombatFairness.GetDefenseConfig()
	local parryCooldown = defenseConfig.ParryCooldownSeconds
	local now = Workspace:GetServerTimeNow()
	if Cooldowns:Has(player, "Parry", now) then
		return MakeResult(false, "ParryCooldown", {
			remaining = Cooldowns:GetRemaining(player, "Parry", now),
		})
	end
	Cooldowns:Start(player, "Parry", parryCooldown, now)

	local windowSeconds = defenseConfig.ParryWindowSeconds
	local tickDt = net.TICK_DT or (1 / 30)
	local windowTicks = SecondsToTicks(windowSeconds, tickDt)
	local latencyGraceTicks = GetParryLatencyGraceTicks(net, player)

	local startTick = GetDefenderInputTick(net, player, tick or pathData.Tick or pathData.tick)
	local preGraceTicks = GetParryPreGraceTicks(latencyGraceTicks)
	local endTick = startTick + windowTicks + latencyGraceTicks
	local activeDuration = windowSeconds + (latencyGraceTicks * tickDt)
	local combatConfig = net.CombatConfig or {}
	local retentionSeconds = activeDuration
		+ (tonumber(combatConfig.MaxRewindSeconds) or 0.3)
		+ (tonumber(combatConfig.MaxDefenderCompensationSeconds) or defenseConfig.MaxDefenderCompensationSeconds or 0.15)
		+ 0.1

	ParryWindows[player.UserId] = {
		startTick = startTick - preGraceTicks,
		rawStartTick = startTick,
		endTick = endTick,
		cleanupAt = os.clock() + retentionSeconds,
	}

	character:SetAttribute("Parrying", true)
	StateManager:AddState(character, "Parrying", true, {
		Public = true,
		Duration = activeDuration,
		StartTick = startTick,
		EndTick = endTick,
		ReplicateToClient = true,
	})

	ReconcileAction(character, "TertiaryStarted", "Parry", clientTime, actionId)

	local animationPayload = {
		Character = character,
		AnimationId = Animations.Parry.AnimationId,
		Name = Animations.Parry.Name,
		TrackId = "Vanguard_Parry_" .. tostring(player.UserId),
		Action = "Play",
		Priority = Enum.AnimationPriority.Action,
		Speed = 1,
		StartServerTime = Workspace:GetServerTimeNow(),
		ActionId = actionId,
	}
	StateManager:AddState(character, "Parrying", true, {
		Public = true,
		Duration = activeDuration,
		StartTick = startTick,
		EndTick = endTick,
		ReplicateToClient = true,
		Animation = animationPayload,
	})
	net:AddPersistentAction(player, "Anim_" .. animationPayload.TrackId, nil, animationPayload, activeDuration)

	task.delay(activeDuration, function()
		if character and character.Parent then
			character:SetAttribute("Parrying", false)
			StateManager:AddState(character, "Parrying", nil)
			net:RemovePersistentAction(player, "Anim_" .. animationPayload.TrackId)
			ReconcileAction(character, "TertiaryEnded", "Parry", clientTime, actionId)
		end
	end)

	task.delay(retentionSeconds, function()
		local windowData = ParryWindows[player.UserId]
		if windowData and windowData.rawStartTick == startTick then
			ParryWindows[player.UserId] = nil
		end
	end)

	return MakeResult(true, nil, {
		combat = "Parry",
		startTick = startTick,
		endTick = endTick,
		animation = animationPayload,
		clientTick = tick,
	})
end

Players.PlayerAdded:Connect(function(player)
	player.CharacterAdded:Connect(function(character)
		ResetPlayerCombat(player)

		local humanoid = character:WaitForChild("Humanoid")
		humanoid.Died:Connect(function()
			if character:GetAttribute("InCustomization") == true then
				return
			end
			ResetPlayerCombat(player)
		end)
	end)
end)

function Vanguard.NPCLightAttack(npcCharacter: Model, targetCharacter: Model?)
	if not npcCharacter or not npcCharacter.Parent then return false end
	if not CanPerformAction(npcCharacter) then return false end

	local humanoid = npcCharacter:FindFirstChildOfClass("Humanoid")
	local root = npcCharacter:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root then return false end

	local swingName = "Swing1"
	local swingAnim = Animations[swingName]
	if not swingAnim then return false end

	local timestamp = Workspace:GetServerTimeNow()
	local actionId = tostring(math.floor(timestamp * 1000 + 0.5))

	StateManager:AddState(npcCharacter, "Action", true)
	StateManager:AddState(npcCharacter, "Swinging", true)
	SpeedManager:AddModifier(npcCharacter, "SwingSlow", "Base", 12.5, 10)

	ReconcileAction(npcCharacter, "PrimaryStarted", "LightAttack", timestamp, actionId, {
		SwingName = swingName,
		IsNPC = true,
	})

	AnimationBroadcast:FireAllClients({
		Character = npcCharacter,
		AnimationId = swingAnim.AnimationId,
		Name = swingAnim.Name,
		Action = "Play",
		TrackId = actionId .. ":NPCPrimary:" .. swingName,
		Tag = "Combat",
		StartServerTime = timestamp,
		BaseSpeed = 1,
		Looped = false,
		Priority = Enum.AnimationPriority.Action,
		TransitionTime = 0.05,
		SyncTime = true,
		ActionId = actionId,
		SwingName = swingName,
	}, nil)

	local formData = FormInfo[FORM_INDEX]
	local weaponID = npcCharacter:GetAttribute("EquippedWeaponID")
	local weaponStats = WeaponModule[weaponID]
	if not weaponStats then
		StateManager:AddState(npcCharacter, "Action", nil)
		StateManager:AddState(npcCharacter, "Swinging", nil)
		SpeedManager:RemoveModifier(npcCharacter, "SwingSlow")
		return false
	end

	task.delay(0.22, function()
		if not npcCharacter or not npcCharacter.Parent then return end
		if not CanPerformAction(npcCharacter) then return end

		StateManager:AddState(npcCharacter, "ClashWindow", true, { Public = true, Duration = CLASH_ACTIVE_TIME })

		local damageMult = formData and formData.DamageMultiplier or 1
		local damageTable = {
			Damage = weaponStats.SwingDamage * damageMult,
			DamageRaw = weaponStats.SwingDamage,
			DamageType = weaponStats.WeaponType,
			Stun = { Duration = 0.35 },
		}
		ApplyCombatTuning(damageTable, weaponStats, formData, "Light")

		local predictedHits, fxPayloads = ServerPerformHitboxCheck(
			npcCharacter,
			swingName,
			false,
			nil :: any,
			damageTable,
			0,
			nil
		)

		local attackerRoot = npcCharacter:FindFirstChild("HumanoidRootPart")

		for i, result in ipairs(predictedHits) do
			if result.EnemyChar then
				if HasIFrames(result.EnemyChar, nil) then continue end

				local fx = fxPayloads[i]

				if fx then
					FXManager.Play((fx.WeaponName or "EnergyBlade") .. "FX", result.EnemyChar, fx.Args)
					ReconcileEffect(npcCharacter, timestamp, actionId, i, fx)
				end

				if result.HitType == "Clash" then continue end

				task.spawn(function()
					if HasIFrames(result.EnemyChar, nil) then return end

					local finalDamageTable = table.clone(damageTable)

					if attackerRoot and finalDamageTable.KnockbackTemplate then
						local defenderRoot = result.EnemyChar:FindFirstChild("HumanoidRootPart")
						if defenderRoot then
							local kb = table.clone(finalDamageTable.KnockbackTemplate)
							kb.Direction = (defenderRoot.Position - attackerRoot.Position).Unit
							finalDamageTable.Knockback = kb
						end
					end

					if result.HitType == "Parry" or result.HitType == "PerfectParry" then
						finalDamageTable.Stun = nil
						finalDamageTable.Knockback = nil
						finalDamageTable.Ragdoll = nil
						finalDamageTable.ForceParry = true
						finalDamageTable.PerfectParry = result.HitType == "PerfectParry"
					elseif result.HitType == "Block" then
						finalDamageTable.Stun = nil
						finalDamageTable.Knockback = nil
						finalDamageTable.Ragdoll = nil
						finalDamageTable.ForceBlock = true
					elseif result.HitType == "Hit" then
						finalDamageTable.IgnoreParry = true
					end

					DamageHandler.CalculateDamage(nil :: any, result.EnemyChar, finalDamageTable, npcCharacter)
				end)
			end
		end
	end)

	task.delay(0.5, function()
		if not npcCharacter or not npcCharacter.Parent then return end
		StateManager:AddState(npcCharacter, "Action", nil)
		StateManager:AddState(npcCharacter, "Swinging", nil)
		SpeedManager:RemoveModifier(npcCharacter, "SwingSlow")
		StateManager:AddState(npcCharacter, "ClashWindow", nil)
		ReconcileAction(npcCharacter, "PrimaryEnded", "LightAttack", timestamp, actionId, {
			SwingName = swingName,
			IsNPC = true,
		})
	end)

	return true
end

return Vanguard
