--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local WeaponModule = require(ReplicatedStorage.Shared.metaData.data.weapons)
local FormModule = require(ReplicatedStorage.Shared.metaData.data.forms)
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local SpeedManager = require(ReplicatedStorage.Shared.speed.speed)
local FXManager = require(ReplicatedStorage.Shared.fx.fxManager)
local DamageHandler = require(ServerScriptService.Server.services.combat.damageHandler)
local SharedHitbox = require(ReplicatedStorage.Shared.hitbox.SharedHitbox)
local CombatantUtil = require(ReplicatedStorage.Shared.combat.CombatantUtil)
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

local AnimationBroadcast = ReplicatedStorage.Remotes:WaitForChild("AnimationBroadcast")

local NPCVanguard = {}
local hitboxManager = SharedHitbox.new()

local FORM_NAME = "Vanguard"
local COMBO_RESET_TIME = 1.2
local CLASH_ACTIVE_TIME = 0.1
local CLASH_REJECT_TIME = 0.2

local LIGHT_COOLDOWN = 0.75
-- NPCs play the exact same clips as players (FormAnimations = ReplicatedStorage.Animations.
-- Forms[FORM_NAME]), but where the player's hit confirm is driven by an in-clip "AttackEvent"
-- animation marker (fallback ~0.22s if the marker doesn't fire in time -- see
-- PRIMARY_HIT_CONFIRM_FALLBACK_DELAY in the player Vanguard module), the server can't listen
-- for markers on NPCs since it never actually plays their AnimationTracks (NoServerAnimator =
-- true, animations are client-only broadcasts). This was hardcoded to 0.42s -- nearly double
-- the player's timing for the identical clip -- so damage landed well after the swing had
-- already visually finished. Matched to the player's real timing instead.
local LIGHT_HIT_DELAY = 0.22
local LIGHT_END_DELAY = 0.9
NPCVanguard.LIGHT_HIT_DELAY = LIGHT_HIT_DELAY

local BLOCK_WALKSPEED = 6
local DEFENSE_CONFIG = GameConfig.Combat.Defense
local PARRY_WINDOW = DEFENSE_CONFIG.ParryWindowSeconds
local PARRY_COOLDOWN = DEFENSE_CONFIG.ParryCooldownSeconds
local PARRY_STUN_LOCK = 0.35

local NPCSwingData: { [string]: {
	Count: number,
	LastSwing: number,
		NextLightTime: number,
		LightToken: number,
		HeavyToken: number,
		HeavyStage: string,
		LastHeavyTime: number,
		ActiveLightTrackId: string?,
		ActiveHeavyTrackId: string?,
	} } = {}

local NPCDefenseData: { [string]: {
	LastParryTime: number,
	LastParryMissTime: number,
	LastParrySuccessTime: number,
	LastParrySucceeded: boolean,
	ParryToken: number,
	Blocking: boolean,
} } = {}

local ClashPairs: { [string]: number } = {}

local FormAnimations = ReplicatedStorage.Animations.Forms[FORM_NAME]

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

local function GetMaxPostureValueForCharacter(char: Model): number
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

local function CalculatePredictedBlockPostureDamage(char: Model, damageTable: any): number
	if not damageTable then
		return 0
	end

	local maxPosture = GetMaxPostureValueForCharacter(char)
	local override = ResolvePostureOverride(damageTable.PostureDamage, maxPosture)
	if override then
		return math.max(0, override)
	end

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

local function GetId(char: Model): string?
	return CombatantUtil.GetCombatantIdFromCharacter(char)
end

local function HasState(char: Model, stateName: string): boolean
	local id = GetId(char)
	local npcId = char:GetAttribute("NPC_ID")
	return (id ~= nil and StateManager:GetServerState(id, stateName) ~= nil)
		or StateManager:GetServerState(char.Name, stateName) ~= nil
		or (npcId ~= nil and StateManager:GetServerState(tostring(npcId), stateName) ~= nil)
end

local function CanAct(char: Model): boolean
	local id = GetId(char)
	if not id then return false end
	if char:GetAttribute("Dead") == true or char:GetAttribute("NPCDead") == true then return false end
	if HasState(char, "Stun") then return false end
	if HasState(char, "Stunned") then return false end
	if HasState(char, "Dead") then return false end
	if HasState(char, "DeathBlowState") then return false end
	if HasState(char, "Knocked") then return false end
	if HasState(char, "BeingGripped") then return false end
	if HasState(char, "Action") then return false end
	return true
end

local function CanContinueAction(char: Model): boolean
	local id = GetId(char)
	if not id then return false end
	if char:GetAttribute("Dead") == true or char:GetAttribute("NPCDead") == true then return false end
	if HasState(char, "Stun") then return false end
	if HasState(char, "Stunned") then return false end
	if HasState(char, "Dead") then return false end
	if HasState(char, "DeathBlowState") then return false end
	if HasState(char, "Knocked") then return false end
	if HasState(char, "BeingGripped") then return false end
	return true
end

local function HasIFrames(char: Model): boolean
	local id = GetId(char)
	if id then
		if StateManager:GetServerState(id, "IFrame") then return true end
		if StateManager:GetServerState(id, "IFrames") then return true end
		local dashState = StateManager:GetServerState(id, "Dashing")
		if dashState and dashState.DodgeImmune == true then return true end
	end
	if char:GetAttribute("IFrame") == true then return true end
	if char:GetAttribute("IFrames") == true then return true end
	if char:GetAttribute("DodgeImmune") == true then return true end
	return false
end

local function MakePairKey(a: string, b: string): string
	return if a < b then a .. "|" .. b else b .. "|" .. a
end

local function MarkClashPair(a: string, b: string)
	ClashPairs[MakePairKey(a, b)] = Workspace:GetServerTimeNow() + CLASH_REJECT_TIME
end

local function IsClashPairActive(a: string, b: string): boolean
	local key = MakePairKey(a, b)
	local exp = ClashPairs[key]
	if not exp then return false end
	if exp <= Workspace:GetServerTimeNow() then
		ClashPairs[key] = nil
		return false
	end
	return true
end

local function FireNPCAnimation(payload: any)
	payload.AnimationType = payload.AnimationType or "NPCReplicated"
	payload.NoServerAnimator = true
	if payload.SyncTime == true then
		payload.NoTimeSync = false
	else
		payload.NoTimeSync = true
		payload.SyncTime = false
	end
	AnimationBroadcast:FireAllClients(payload)
end

local function GetSwingData(id: string)
	if not NPCSwingData[id] then
		NPCSwingData[id] = {
			Count = 1,
			LastSwing = 0,
			NextLightTime = 0,
			LightToken = 0,
			HeavyToken = 0,
			HeavyStage = "Idle",
			LastHeavyTime = 0,
			ActiveLightTrackId = nil,
			ActiveHeavyTrackId = nil,
		}
	end
	return NPCSwingData[id]
end

local function GetDefenseData(id: string)
	if not NPCDefenseData[id] then
		NPCDefenseData[id] = {
			LastParryTime = 0,
			LastParryMissTime = 0,
			LastParrySuccessTime = 0,
			LastParrySucceeded = false,
			ParryToken = 0,
			Blocking = false,
		}
	end
	return NPCDefenseData[id]
end

local function CancelNPCParry(npc: Model)
	local id = npc.Name
	local dd = GetDefenseData(id)

	dd.ParryToken += 1
	dd.LastParrySucceeded = false

	npc:SetAttribute("Parrying", false)
	StateManager:AddState(npc, "Parrying", nil)
end

local function StopNPCBlock(npc: Model)
	local id = npc.Name
	local dd = GetDefenseData(id)

	dd.Blocking = false

	StateManager:AddState(npc, "Blocking", nil)
	SpeedManager:RemoveModifier(npc, "BlockSlow")

	local blockAnim = FormAnimations:FindFirstChild("Block")
	if blockAnim then
		FireNPCAnimation({
			Character = npc,
			AnimationId = blockAnim.AnimationId,
			Name = blockAnim.Name,
			TrackId = "NPCBlock_" .. npc.Name,
			Action = "Stop",
			Looped = true,
			Priority = Enum.AnimationPriority.Action,
			Speed = 1,
		})
	end
end

local function CancelLightAttack(npc: Model)
	local id = npc.Name
	local sd = GetSwingData(id)
	sd.LightToken += 1
	sd.HeavyToken += 1

	local function stopTrack(trackId: string?)
		if not trackId then return end
		FireNPCAnimation({
			Character = npc,
			TrackId = trackId,
			Action = "Stop",
			TransitionTime = 0.05,
		})
	end
	stopTrack(sd.ActiveLightTrackId)
	stopTrack(sd.ActiveHeavyTrackId)
	sd.ActiveLightTrackId = nil
	sd.ActiveHeavyTrackId = nil

	StateManager:AddState(npc, "Action", nil)
	StateManager:AddState(npc, "Swinging", nil)
	SpeedManager:RemoveModifier(npc, "SwingSlow")
	npc:SetAttribute("ClashWindow", false)
	StateManager:AddState(npc, "ClashWindow", nil)
end

local function CancelCombatStates(npc: Model)
	CancelLightAttack(npc)
	StopNPCBlock(npc)
	CancelNPCParry(npc)

	for _, s in ipairs({ "Locked", "Critical" }) do
		StateManager:AddState(npc, s, nil)
	end

	npc:SetAttribute("Parrying", false)
	SpeedManager:RemoveModifier(npc, "BlockSlow")
	SpeedManager:RemoveModifier(npc, "StunSlow")
end

local function ApplyStun(npc: Model, duration: number)
	CancelLightAttack(npc)
	StopNPCBlock(npc)
	CancelNPCParry(npc)

	StateManager:AddState(npc, "Locked", nil)

	StateManager:AddState(npc, "Stunned", true, { Duration = duration })
	SpeedManager:AddModifier(npc, "StunSlow", "Mult", 0, 100)

	task.delay(duration, function()
		if npc and npc.Parent then
			SpeedManager:RemoveModifier(npc, "StunSlow")
			StateManager:AddState(npc, "Stunned", nil)
		end
	end)
end

local function ReconcileAction(npc: Model, actionName: string, actionType: string, timestamp: number, actionId: any, extra: any?)
	local d: any = {
		ActionName = actionName,
		ActionType = actionType,
		Sender = npc,
		Timestamp = timestamp,
		ActionId = actionId,
	}

	if typeof(extra) == "table" then
		for k, v in pairs(extra) do
			if d[k] == nil then
				d[k] = v
			end
		end
	end

	StateManager:Reconcile(npc, "Action", d)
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

local function ReconcileEffect(npc: Model, timestamp: number, actionId: any, hitIndex: number, fx: any)
	StateManager:Reconcile(npc, "Effect", {
		ActionName = fx.ActionName,
		Sender = npc,
		Target = fx.Target,
		Timestamp = timestamp,
		ActionId = actionId,
		HitIndex = hitIndex,
		WeaponName = fx.WeaponName,
		Args = fx.Args,
	})
end

local function StartClashWindow(npc: Model, duration: number)
	StateManager:AddState(npc, "ClashWindow", true, { Public = true, Duration = duration })
	npc:SetAttribute("ClashWindow", true)

	task.delay(duration, function()
		if npc and npc.Parent then
			npc:SetAttribute("ClashWindow", false)
			StateManager:AddState(npc, "ClashWindow", nil)
		end
	end)
end

local function GetStats(npc: Model): (any?, any?)
	local weaponID = npc:GetAttribute("EquippedWeaponID")
	return WeaponModule[weaponID], FormModule.FormNameIndex[FORM_NAME]
end

local function PerformHitboxCheck(npc: Model, swingName: string, damageTable: any)
	local root = npc:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then return end

	local formDataShared = FormModule.FormNameIndex[FORM_NAME]
	local hitboxParams = formDataShared and (formDataShared.Hitboxes[swingName] or formDataShared.Hitboxes["Swing1"])
	if not hitboxParams then return end

	local offsetVector = Vector3.new(unpack(hitboxParams.HitboxOffset))
	local hitboxSize = Vector3.new(unpack(hitboxParams.HitboxSize))
	local hitboxCFrame = root.CFrame * CFrame.new(offsetVector)

	local weaponID = npc:GetAttribute("EquippedWeaponID")
	local weaponMeta = WeaponModule[weaponID]
	local weaponName = weaponMeta and weaponMeta.Name or "Weapon"
	local fxName = weaponName .. "FX"

	local hits = hitboxManager:CreateHitbox(npc, {
		CFrame = hitboxCFrame,
		Size = hitboxSize,
		Filter = { npc },
		IncludeNPCs = true,
	})

	local attackerId = GetId(npc) or npc.Name
	local timestamp = Workspace:GetServerTimeNow()
	local actionId = tostring(math.floor(timestamp * 1000 + 0.5))

	for i, hit in ipairs(hits) do
		local targetChar: Model? = hit.Player and hit.Player.Character or hit.Model
		if not targetChar then continue end
		if HasIFrames(targetChar) then continue end

		local targetId = GetId(targetChar) or targetChar.Name
		local targetRoot = targetChar:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not targetRoot then continue end

		local snapshotStates = hit.Snapshot and hit.Snapshot.States or {}

		local isParrying = (snapshotStates["Parrying"] ~= nil and snapshotStates["Parrying"].Value == true)
			or targetChar:GetAttribute("Parrying") == true
			or StateManager:GetServerState(targetId, "Parrying") ~= nil

		local isBlocking = (snapshotStates["Blocking"] ~= nil and snapshotStates["Blocking"].Value == true)
			or targetChar:GetAttribute("Blocking") == true
			or StateManager:GetServerState(targetId, "Blocking") ~= nil

		local defenderClashing = (snapshotStates["ClashWindow"] ~= nil and snapshotStates["ClashWindow"].Value == true)
			or targetChar:GetAttribute("ClashWindow") == true
			or StateManager:GetServerState(targetId, "ClashWindow") ~= nil

		local attackerClashing = npc:GetAttribute("ClashWindow") == true
			or StateManager:GetServerState(attackerId, "ClashWindow") ~= nil

		local toAttacker = (root.Position - targetRoot.Position).Unit
		local dot = toAttacker:Dot(targetRoot.CFrame.LookVector)

		local hitType = "Hit"
		local fxArgs: any = {}
		local forcedClash = IsClashPairActive(attackerId, tostring(targetId))

		if forcedClash or (attackerClashing and defenderClashing) then
			hitType = "Clash"
			fxArgs = {
				Type = "Clash",
				Attacker = npc,
				WeaponID = targetChar:GetAttribute("EquippedWeaponID"),
				AttackerWeaponID = weaponID,
				Form = targetChar:GetAttribute("CurrentForm") or FORM_NAME,
				DataSync = math.random(1, 2),
			}
			MarkClashPair(attackerId, tostring(targetId))
		elseif isParrying and dot >= -0.4 then
			hitType = "Parry"
			fxArgs = {
				Type = "Parry",
				Attacker = npc,
				AttackerWeaponID = weaponID,
				WeaponID = targetChar:GetAttribute("EquippedWeaponID"),
				DataSync = math.random(1, 2),
			}
		elseif isBlocking and dot >= -0.4 then
			local postureDamage = CalculatePredictedBlockPostureDamage(targetChar, damageTable)
			local posture = targetChar:GetAttribute("Posture") or math.huge
			if posture - postureDamage <= 0 then
				hitType = "BlockBreak"
				fxArgs = {
					Type = "BlockBreak",
					WeaponID = targetChar:GetAttribute("EquippedWeaponID"),
					Form = targetChar:GetAttribute("CurrentForm") or FORM_NAME,
				}
			else
				hitType = "Block"
				fxArgs = {
					Type = "Block",
					Attacker = npc,
					WeaponID = targetChar:GetAttribute("EquippedWeaponID"),
					AttackerWeaponID = weaponID,
					Form = targetChar:GetAttribute("CurrentForm") or FORM_NAME,
					DataSync = math.random(1, 2),
				}
			end
		else
			hitType = "Hit"
			fxArgs = {
				Type = "Hit",
				WeaponID = weaponID,
				DataSync = math.random(1, 3),
				Knockback = damageTable.Knockback or nil,
				Stun = damageTable.Stun or nil,
			}
		end

		if hitType == "Parry" then
			CancelCombatStates(npc)
			ApplyStun(npc, 0.5)
			ReconcileInterrupt(npc, timestamp, actionId, "Parried", targetChar, weaponName)
		elseif hitType == "Hit" then
			CancelCombatStates(targetChar)
			local stunDur = (typeof(damageTable.Stun) == "table" and damageTable.Stun.Duration) or 0.35
			ApplyStun(targetChar, stunDur)
			ReconcileInterrupt(targetChar, timestamp, actionId, "Hit", npc, weaponName)
		elseif hitType == "BlockBreak" then
			CancelCombatStates(targetChar)
			ApplyStun(targetChar, 0.6)
			ReconcileInterrupt(targetChar, timestamp, actionId, "BlockBreak", npc, weaponName)
		end

		FXManager.Play(fxName, targetChar, fxArgs)
		ReconcileEffect(npc, timestamp, actionId, i, {
			ActionName = fxArgs.Type,
			Target = targetId,
			WeaponName = weaponName,
			Args = fxArgs,
		})

		if hitType == "Clash" then continue end

		task.spawn(function()
			if HasIFrames(targetChar) then return end

			local finalDT = table.clone(damageTable)
			finalDT.KnockbackTemplate = nil

			if damageTable.KnockbackTemplate and targetRoot then
				local kb = table.clone(damageTable.KnockbackTemplate)
				kb.Direction = (targetRoot.Position - root.Position).Unit
				finalDT.Knockback = kb
			end

			if hitType == "Parry" then
				finalDT.Damage = 0
				finalDT.Stun = nil
				finalDT.Knockback = nil
				finalDT.Ragdoll = nil
				finalDT.ForceParry = true
			elseif hitType == "Block" then
				finalDT.Stun = nil
				finalDT.Knockback = nil
				finalDT.Ragdoll = nil
				finalDT.ForceBlock = true
			elseif hitType == "Hit" then
				finalDT.IgnoreParry = true
			end

			DamageHandler.CalculateDamage(npc, targetChar, finalDT, npc)
		end)
	end
end

function NPCVanguard.StartBlock(npc: Model)
	if not npc or not npc.Parent then return false end
	if StateManager:GetServerState(npc.Name, "Stun") or StateManager:GetServerState(npc.Name, "Stunned") then return false end
	if StateManager:GetServerState(npc.Name, "Dead") then return false end
	if StateManager:GetServerState(npc.Name, "Knocked") then return false end
	if StateManager:GetServerState(npc.Name, "BeingGripped") then return false end
	if StateManager:GetServerState(npc.Name, "Blocking") then return false end
	if StateManager:GetServerState(npc.Name, "Parrying") then return false end
	if StateManager:GetServerState(npc.Name, "Swinging") then return false end
	if StateManager:GetServerState(npc.Name, "Critical") then return false end

	local dd = GetDefenseData(npc.Name)
	dd.Blocking = true

	StateManager:AddState(npc, "Blocking", true, { Public = true })
	StateManager:AddState(npc, "Action", true, { Public = true })
	SpeedManager:AddModifier(npc, "BlockSlow", "Base", BLOCK_WALKSPEED, 100)

	local blockAnim = FormAnimations:FindFirstChild("Block")
	if blockAnim then
		FireNPCAnimation({
			Character = npc,
			AnimationId = blockAnim.AnimationId,
			Name = blockAnim.Name,
			TrackId = "NPCBlock_" .. npc.Name,
			Action = "Play",
			Looped = true,
			Priority = Enum.AnimationPriority.Action,
			Speed = 1,
		})
	end

	return true
end

function NPCVanguard.EndBlock(npc: Model)
	if not npc or not npc.Parent then return false end
	if not StateManager:GetServerState(npc.Name, "Blocking") then return false end

	StopNPCBlock(npc)
	StateManager:AddState(npc, "Action", nil)

	return true
end

function NPCVanguard.Parry(npc: Model)
	if not npc or not npc.Parent then return false end
	if StateManager:GetServerState(npc.Name, "Stun") or StateManager:GetServerState(npc.Name, "Stunned") then return false end
	if StateManager:GetServerState(npc.Name, "Dead") then return false end
	if StateManager:GetServerState(npc.Name, "Knocked") then return false end
	if StateManager:GetServerState(npc.Name, "BeingGripped") then return false end
	if StateManager:GetServerState(npc.Name, "Action") then return false end
	if StateManager:GetServerState(npc.Name, "Blocking") then
		StopNPCBlock(npc)
	end

	local dd = GetDefenseData(npc.Name)
	local now = Workspace:GetServerTimeNow()

	if (now - dd.LastParryTime) < PARRY_COOLDOWN then
		return false
	end

	dd.LastParryTime = now
	dd.LastParrySucceeded = false
	dd.ParryToken += 1
	local parryToken = dd.ParryToken

	npc:SetAttribute("Parrying", true)
	StateManager:AddState(npc, "Parrying", true, { Public = true, Duration = PARRY_WINDOW })
	StateManager:AddState(npc, "Action", true, { Public = true, Duration = PARRY_STUN_LOCK })

	local parryAnim = FormAnimations:FindFirstChild("Parry")
	if parryAnim then
		FireNPCAnimation({
			Character = npc,
			AnimationId = parryAnim.AnimationId,
			Name = parryAnim.Name,
			TrackId = "NPCParry_" .. npc.Name,
			Action = "Play",
			StartServerTime = now,
			Looped = false,
			Priority = Enum.AnimationPriority.Action,
			Speed = 1,
			SyncTime = true,
		})
	end

	task.delay(PARRY_WINDOW, function()
		if not npc or not npc.Parent then return end

		local current = GetDefenseData(npc.Name)
		if current.ParryToken ~= parryToken then return end
		if not current.LastParrySucceeded then
			current.LastParryMissTime = Workspace:GetServerTimeNow()
		end

		npc:SetAttribute("Parrying", false)
		StateManager:AddState(npc, "Parrying", nil)
	end)

	task.delay(PARRY_STUN_LOCK, function()
		if not npc or not npc.Parent then return end

		local current = GetDefenseData(npc.Name)
		if current.ParryToken ~= parryToken then return end

		if not StateManager:GetServerState(npc.Name, "Blocking") then
			StateManager:AddState(npc, "Action", nil)
		end
	end)

	return true
end

function NPCVanguard.MarkParrySuccess(npc: Model)
	if not npc or not npc.Parent then return end
	local dd = GetDefenseData(npc.Name)
	dd.LastParrySucceeded = true
	dd.LastParryTime = 0
	dd.LastParryMissTime = 0
	dd.LastParrySuccessTime = Workspace:GetServerTimeNow()
	StateManager:AddState(npc, "Action", nil)
end

function NPCVanguard.DidRecentlyParry(npc: Model): boolean
	local dd = GetDefenseData(npc.Name)
	return dd.LastParrySuccessTime > 0 and (Workspace:GetServerTimeNow() - dd.LastParrySuccessTime) <= 0.8
end

function NPCVanguard.IsParryOnCooldown(npc: Model): boolean
	local dd = GetDefenseData(npc.Name)
	return (Workspace:GetServerTimeNow() - dd.LastParryTime) < PARRY_COOLDOWN
end

function NPCVanguard.DidRecentlyMissParry(npc: Model): boolean
	local dd = GetDefenseData(npc.Name)
	return dd.LastParryMissTime > 0 and (Workspace:GetServerTimeNow() - dd.LastParryMissTime) <= PARRY_COOLDOWN
end

function NPCVanguard.CanHeavyAttack(npc: Model): boolean
	if not npc or not npc.Parent then
		return false
	end
	if not CanAct(npc) then
		return false
	end

	local sd = GetSwingData(npc.Name)
	local now = Workspace:GetServerTimeNow()
	if now < sd.NextLightTime then
		return false
	end
	if (now - sd.LastSwing) < LIGHT_END_DELAY then
		return false
	end

	return true
end

function NPCVanguard.StartConstantParry(npc: Model)
	if not npc or not npc.Parent then return false end
	if StateManager:GetServerState(npc.Name, "Stun") or StateManager:GetServerState(npc.Name, "Stunned") then return false end
	if StateManager:GetServerState(npc.Name, "Dead") then return false end
	if StateManager:GetServerState(npc.Name, "Knocked") then return false end
	if StateManager:GetServerState(npc.Name, "BeingGripped") then return false end
	if StateManager:GetServerState(npc.Name, "Blocking") then
		StopNPCBlock(npc)
	end

	local dd = GetDefenseData(npc.Name)
	if npc:GetAttribute("Parrying") == true or StateManager:GetServerState(npc.Name, "Parrying") then
		return true
	end
	if (Workspace:GetServerTimeNow() - dd.LastParryTime) < PARRY_COOLDOWN then
		return false
	end

	dd.LastParryTime = Workspace:GetServerTimeNow()
	dd.LastParrySucceeded = false
	dd.ParryToken += 1

	npc:SetAttribute("Parrying", true)
	StateManager:AddState(npc, "Parrying", true, { Public = true })

	return true
end

function NPCVanguard.EndConstantParry(npc: Model)
	if not npc or not npc.Parent then return false end

	local dd = GetDefenseData(npc.Name)
	dd.ParryToken += 1

	npc:SetAttribute("Parrying", false)
	StateManager:AddState(npc, "Parrying", nil)

	return true
end

function NPCVanguard.LightAttack(npc: Model)
	if not CanAct(npc) then return false end

	local weaponStats, formData = GetStats(npc)
	if not weaponStats then return false end

	local id = npc.Name
	local sd = GetSwingData(id)
	local now = Workspace:GetServerTimeNow()

	if now < sd.NextLightTime then
		return false
	end

	if (now - sd.LastSwing) > COMBO_RESET_TIME then
		sd.Count = 1
	end

	local swingNum = sd.Count
	local swingName = "Swing" .. swingNum
	local anim = FormAnimations:FindFirstChild(swingName)

	if not anim then
		sd.Count = 1
		swingNum = 1
		swingName = "Swing1"
		anim = FormAnimations:FindFirstChild(swingName)
	end
	if not anim then return false end

	sd.LastSwing = now
	sd.NextLightTime = now + LIGHT_COOLDOWN
	sd.Count = (swingNum % 4) + 1
	sd.LightToken += 1

	local lightToken = sd.LightToken
	local timestamp = now
	local actionId = tostring(math.floor(timestamp * 1000 + 0.5))
	local trackId = actionId .. ":NPCPrimary:" .. swingName
	sd.ActiveLightTrackId = trackId

	StateManager:AddState(npc, "Action", true)
	StateManager:AddState(npc, "Swinging", true)
	SpeedManager:AddModifier(npc, "SwingSlow", "Base", 12.5, 10)

	ReconcileAction(npc, "PrimaryStarted", "LightAttack", timestamp, actionId, {
		SwingName = swingName,
		IsNPC = true,
	})

	FireNPCAnimation({
		Character = npc,
		AnimationId = anim.AnimationId,
		Name = anim.Name,
		Action = "Play",
		TrackId = trackId,
		Tag = "Combat",
		StartServerTime = timestamp,
		BaseSpeed = 1,
		Looped = false,
		Priority = Enum.AnimationPriority.Action,
		TransitionTime = 0.05,
		SyncTime = true,
		Duration = LIGHT_END_DELAY,
		ActionId = actionId,
		SwingName = swingName,
	})

	task.delay(LIGHT_HIT_DELAY, function()
		if not npc or not npc.Parent then return end

		local currentData = GetSwingData(id)
		if currentData.LightToken ~= lightToken then return end
		if not CanContinueAction(npc) then return end
		if StateManager:GetServerState(id, "Stunned") then return end
		if not StateManager:GetServerState(id, "Action") then return end
		if not StateManager:GetServerState(id, "Swinging") then return end

		local damageMult = formData and formData.DamageMultiplier or 1
		local damageTable: any = {
			Damage = weaponStats.SwingDamage * damageMult,
			DamageRaw = weaponStats.SwingDamage,
			DamageType = weaponStats.WeaponType,
			Stun = { Duration = 0.35 },
		}

		ApplyCombatTuning(damageTable, weaponStats, formData, "Light")
		if swingName == "Swing4" then
			damageTable.Ragdoll = { RagdollTime = 1 }
			damageTable.KnockbackTemplate = { Strength = 25, UpwardForce = 0.1, Duration = 0.1 }
		end

		StartClashWindow(npc, CLASH_ACTIVE_TIME)
		PerformHitboxCheck(npc, swingName, damageTable)
	end)

	task.delay(LIGHT_END_DELAY, function()
		if not npc or not npc.Parent then return end

		local currentData = GetSwingData(id)
		if currentData.LightToken ~= lightToken then return end
		if StateManager:GetServerState(id, "Dead") or StateManager:GetServerState(id, "Knocked") then return end

		StateManager:AddState(npc, "Action", nil)
		StateManager:AddState(npc, "Swinging", nil)
		SpeedManager:RemoveModifier(npc, "SwingSlow")
		npc:SetAttribute("ClashWindow", false)
		StateManager:AddState(npc, "ClashWindow", nil)
		if currentData.ActiveLightTrackId == trackId then
			currentData.ActiveLightTrackId = nil
		end

		ReconcileAction(npc, "PrimaryEnded", "LightAttack", timestamp, actionId, {
			SwingName = swingName,
			IsNPC = true,
		})
	end)

	return true
end

function NPCVanguard.HeavyAttack(npc: Model)
	if not NPCVanguard.CanHeavyAttack(npc) then return end

	local weaponStats, formData = GetStats(npc)
	if not weaponStats then return end

	local id = npc.Name
	local sd = GetSwingData(id)
	local now = Workspace:GetServerTimeNow()

	local isFollowUp = (sd.HeavyStage == "Initial" and (now - sd.LastHeavyTime) < 0.9)
	local stageName = isFollowUp and "FollowUp" or "Initial"
	local swingName = isFollowUp and "CritFollowUp" or "Heavy"
	local anim = FormAnimations:FindFirstChild(isFollowUp and "CritFollowUp" or "HeavySwing")
	if not anim then return end

	sd.HeavyStage = stageName
	sd.LastHeavyTime = now

	local timestamp = now
	local actionId = tostring(math.floor(timestamp * 1000 + 0.5))
	local trackId = actionId .. ":NPCSecondary:" .. swingName
	sd.HeavyToken += 1
	local heavyToken = sd.HeavyToken
	sd.ActiveHeavyTrackId = trackId

	StateManager:AddState(npc, "Action", true)
	StateManager:AddState(npc, "Locked", true)

	ReconcileAction(npc, "SecondaryStarted", "HeavyAttack", timestamp, actionId, {
		SwingName = swingName,
		Stage = stageName,
		IsNPC = true,
	})

	FireNPCAnimation({
		Character = npc,
		AnimationId = anim.AnimationId,
		Name = anim.Name,
		Action = "Play",
		TrackId = trackId,
		Tag = "Combat",
		StartServerTime = timestamp,
		BaseSpeed = 1,
		Looped = false,
		Priority = Enum.AnimationPriority.Action,
		TransitionTime = 0.05,
		SyncTime = true,
		Duration = isFollowUp and 0.55 or 0.8,
		ActionId = actionId,
		SwingName = swingName,
		Stage = stageName,
	})

	local hitDelay = isFollowUp and 0.2 or 0.4

	task.delay(hitDelay, function()
		if not npc or not npc.Parent then return end
		if GetSwingData(id).HeavyToken ~= heavyToken then return end
		if not CanContinueAction(npc) then return end
		if StateManager:GetServerState(id, "Stun") or StateManager:GetServerState(id, "Stunned") then return end

		local heavyMult = formData and formData.HeavyDamageMultiplier or 1.5
		local damageTable: any = {
			Damage = weaponStats.SwingDamage * heavyMult,
			DamageRaw = weaponStats.SwingDamage,
			DamageType = weaponStats.WeaponType,
			Heavy = true,
			Stun = { Duration = 0.6 },
			BlockBreak = not isFollowUp,
		}
		ApplyCombatTuning(damageTable, weaponStats, formData, "Heavy")

		if isFollowUp then
			damageTable.Damage = damageTable.Damage * 0.5
			damageTable.BlockBreak = false
		else
			damageTable.Ragdoll = { RagdollTime = 1 }
			damageTable.KnockbackTemplate = { Strength = 35, UpwardForce = 0.2, Duration = 0.1 }
		end

		StartClashWindow(npc, CLASH_ACTIVE_TIME)
		PerformHitboxCheck(npc, swingName, damageTable)
	end)

	local endDelay = isFollowUp and 0.5 or 0.8
	task.delay(endDelay, function()
		if not npc or not npc.Parent then return end
		if GetSwingData(id).HeavyToken ~= heavyToken then return end
		if StateManager:GetServerState(id, "Dead") or StateManager:GetServerState(id, "Knocked") then return end
		StateManager:AddState(npc, "Action", nil)
		StateManager:AddState(npc, "Locked", nil)
		npc:SetAttribute("ClashWindow", false)
		StateManager:AddState(npc, "ClashWindow", nil)
		ReconcileAction(npc, "SecondaryEnded", "HeavyAttack", timestamp, actionId, {
			SwingName = swingName,
			Stage = stageName,
			IsNPC = true,
		})
		sd.HeavyStage = if stageName == "FollowUp" then "Idle" else "Initial"
		if sd.ActiveHeavyTrackId == trackId then
			sd.ActiveHeavyTrackId = nil
		end
	end)
end

function NPCVanguard.Interrupt(npc: Model)
	if not npc or not npc.Parent then return end
	local data = NPCSwingData[npc.Name]
	if data then
		data.LightToken += 1
		data.HeavyToken += 1
		data.ActiveLightTrackId = nil
		data.ActiveHeavyTrackId = nil
	end
	CancelCombatStates(npc)
	StateManager:AddState(npc, "Action", nil)
end

function NPCVanguard.CleanUp(npc: Model)
	NPCVanguard.Interrupt(npc)
	NPCSwingData[npc.Name] = nil
	NPCDefenseData[npc.Name] = nil
end

return NPCVanguard
