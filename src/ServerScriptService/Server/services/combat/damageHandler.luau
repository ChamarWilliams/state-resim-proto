--!strict
local players = game:GetService("Players")
local runService = game:GetService("RunService")
local serverScriptService = game:GetService("ServerScriptService")
local replicatedStorage = game:GetService("ReplicatedStorage")

local StateManager = require(replicatedStorage.Shared.state.StateManager)
local SpeedManager = require(replicatedStorage.Shared.speed.speed)
local StatManager = require(serverScriptService.Server.services.stats.stats)
local FXManager = require(replicatedStorage.Shared.fx.fxManager)
local CombatantUtil = require(replicatedStorage.Shared.combat.CombatantUtil)
local DamageTracker = require(serverScriptService.Server.services.combat.DamageTracker)
local GameConfig = require(replicatedStorage.Shared.config.GameConfig)

local RemotesFolder = replicatedStorage:WaitForChild("Remotes")
local AnimationBroadcast = RemotesFolder:WaitForChild("AnimationBroadcast")

local DamageModule = {}

local damageTypes = {
	Slash = "Slash",
	Blunt = "Blunt",
	Saber = "Saber",
	Fall = "Fall",
}

local POSTURE_REGEN_PAUSE_AFTER_BLOCK = GameConfig.Combat.Posture.RegenPauseAfterBlockSeconds
local DEFAULT_POSTURE_PROFILE = GameConfig.Combat.Posture.DefaultProfile

local activeStuns: {[string]: number} = {}
local hitReactionCounter = 0

local function GetStateId(character: Model?): string?
	if not character then return nil end
	return CombatantUtil.GetCombatantIdFromCharacter(character)
end

local function GetAttackerCharacter(attacker: any, sourceCharacter: Model?): Model?
	if sourceCharacter and sourceCharacter:IsA("Model") then
		return sourceCharacter
	end

	if typeof(attacker) == "Instance" then
		if attacker:IsA("Player") then
			return attacker.Character
		elseif attacker:IsA("Model") then
			return attacker
		end
	end

	return nil
end

local function GetAttackerPlayer(attacker: any): Player?
	if typeof(attacker) == "Instance" and attacker:IsA("Player") then
		return attacker
	end
	return nil
end

local function IsImmune(character: Model)
	local stateId = GetStateId(character)
	if character:GetAttribute("InCustomization") == true then return true end
	if character:GetAttribute("SpawnProtected") == true then return true end
	if stateId and StateManager:GetServerState(stateId, "Knocked") then return true end
	if stateId and StateManager:GetServerState(stateId, "IFrame") then return true end
	if stateId and StateManager:GetServerState(stateId, "SpawnProtected") then return true end
	if stateId and StateManager:GetServerState(stateId, "Customizing") then return true end
	return false
end

local function IsAlive(character: Model): boolean
	if not character or not character.Parent then return false end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0
end

local function IsTrueStateInvulnerable(character: Model?): boolean
	return character ~= nil and character:GetAttribute("TrueStateInvulnerable") == true
end

local function StabilizeTrueState(character: Model, humanoid: Humanoid?)
	local highValue = 1000000000
	character:SetAttribute("Health", highValue)
	character:SetAttribute("Posture", highValue)
	character:SetAttribute("PostureTarget", highValue)
	character:SetAttribute("PostureMax", highValue)
	character:SetAttribute("Knocked", false)
	character:SetAttribute("DeathBlowState", false)
	character:SetAttribute("Ragdoll", false)

	StateManager:AddState(character, "Knocked", false)
	StateManager:AddState(character, "DeathBlowState", false)
	StateManager:AddState(character, "Ragdoll", false)
	StateManager:AddState(character, "NoPostureRegen", false)

	if humanoid then
		humanoid.MaxHealth = highValue
		humanoid.Health = highValue
	end
end

local function GetVanguardBlockAnimation(): Animation?
	local animations = replicatedStorage:FindFirstChild("Animations")
	local forms = animations and animations:FindFirstChild("Forms")
	local shiiCho = forms and forms:FindFirstChild("Vanguard")
	local block = shiiCho and shiiCho:FindFirstChild("Block")
	if block and block:IsA("Animation") then
		return block
	end
	return nil
end

local function GetVanguardBlockBreakAnimation(): Animation?
	local animations = replicatedStorage:FindFirstChild("Animations")
	local forms = animations and animations:FindFirstChild("Forms")
	local shiiCho = forms and forms:FindFirstChild("Vanguard")
	if not shiiCho then
		return nil
	end

	for _, animationName in ipairs({ "Blockbreak", "BlockBreak", "BlockBroken" }) do
		local animation = shiiCho:FindFirstChild(animationName)
		if animation and animation:IsA("Animation") then
			return animation
		end
	end

	return nil
end

local function GetHitReactionAnimation(variant: number?): Animation?
	local animations = replicatedStorage:FindFirstChild("Animations")
	if not animations then
		return nil
	end

	local requested = if typeof(variant) == "number" then math.clamp(math.floor(variant), 1, 3) else nil
	if requested then
		local named = animations:FindFirstChild("GettingHit" .. tostring(requested))
		if named and named:IsA("Animation") then
			return named
		end
	end

	for i = 1, 3 do
		local named = animations:FindFirstChild("GettingHit" .. tostring(i))
		if named and named:IsA("Animation") then
			return named
		end
	end

	return nil
end

local function PlayHitReaction(character: Model, options: any?)
	local stateId = GetStateId(character)
	local now = os.clock()
	local lastReaction = character:GetAttribute("LastHitReactionClock")
	if typeof(lastReaction) == "number" and now - lastReaction < 0.08 then
		return
	end

	character:SetAttribute("LastHitReactionClock", now)
	hitReactionCounter += 1

	local variant = typeof(options) == "table" and options.ReactionVariant or nil
	local animation = GetHitReactionAnimation(variant or ((hitReactionCounter % 3) + 1))
	if not animation then
		return
	end

	local trackId = "HitReaction_" .. tostring(stateId or character.Name)

	AnimationBroadcast:FireAllClients({
		Character = character,
		AnimationId = animation.AnimationId,
		Name = animation.Name,
		TrackId = trackId,
		Action = "Play",
		Looped = false,
		Priority = Enum.AnimationPriority.Action4,
		Speed = 1,
		BaseSpeed = 1,
		ForceLocal = true,
		ForceRestart = true,
		NoTimeSync = true,
		TransitionTime = 0.035,
		StartServerTime = workspace:GetServerTimeNow(),
		Reason = "HitReaction",
	})
end

local function StopBlockingVisuals(character: Model, damageTable: any?)
	local player = players:GetPlayerFromCharacter(character)
	if not player then
		return
	end

	local trackId = "Vanguard_Block_" .. tostring(player.UserId)
	local network = typeof(damageTable) == "table" and damageTable.NetworkService or nil
	if network and typeof(network.RemovePersistentAction) == "function" then
		network:RemovePersistentAction(player, "Anim_" .. trackId)
	end

	local blockAnim = GetVanguardBlockAnimation()
	AnimationBroadcast:FireAllClients({
		Character = character,
		AnimationId = blockAnim and blockAnim.AnimationId or nil,
		Name = blockAnim and blockAnim.Name or "Block",
		TrackId = trackId,
		Action = "Stop",
		Looped = true,
		Priority = Enum.AnimationPriority.Action,
		Speed = 1,
		ForceLocal = true,
		TransitionTime = 0.05,
		Reason = "BlockBreak",
	})
end

local function PlayBlockBreakReaction(character: Model)
	local animation = GetVanguardBlockBreakAnimation()
	if not animation then
		return
	end

	local stateId = GetStateId(character)
	local trackId = "BlockBreak_" .. tostring(stateId or character.Name)
	AnimationBroadcast:FireAllClients({
		Character = character,
		AnimationId = animation.AnimationId,
		Name = animation.Name,
		TrackId = trackId,
		Action = "Play",
		Looped = false,
		Priority = Enum.AnimationPriority.Action4,
		Speed = 1,
		BaseSpeed = 1,
		ForceLocal = true,
		ForceRestart = true,
		NoTimeSync = true,
		TransitionTime = 0.05,
		StartServerTime = workspace:GetServerTimeNow(),
		Reason = "BlockBreak",
	})
end

local function ClearBlockingForInterrupt(character: Model, damageTable: any?)
	StateManager:AddState(character, "Blocking", nil)
	StateManager:AddState(character, "Parrying", nil)
	character:SetAttribute("Blocking", false)
	character:SetAttribute("Parrying", false)
	SpeedManager:RemoveModifier(character, "BlockSlow")
	SpeedManager:RemoveModifier(character, "BlockSpeed")
	StopBlockingVisuals(character, damageTable)
end

local function GetMaxPosture(character: Model): number
	local player = players:GetPlayerFromCharacter(character)
	if player then
		return StatManager.GetMax(player, "Posture") or 0
	end

	local maxPosture = character:GetAttribute("PostureMax")
		or character:GetAttribute("MaxPosture")
		or character:GetAttribute("Posture")
		or 0

	return if typeof(maxPosture) == "number" then maxPosture else 0
end

local function GetPostureProfile(damageTable: any)
	if typeof(damageTable) == "table" then
		local profile = damageTable.PostureProfile or damageTable.WeaponPostureProfile or damageTable.Posture
		if typeof(profile) == "table" then
			return profile
		end
	end
	return DEFAULT_POSTURE_PROFILE
end

local function GetPostureSourceDamage(damageTable: any, finalDamage: number): number
	local sourceDamage = damageTable.PostureDamageBase
		or damageTable.DamageRaw
		or damageTable.RawDamage
		or finalDamage

	return if typeof(sourceDamage) == "number" then sourceDamage else finalDamage
end

local function ResolvePostureAmountOverride(value: any, maxPosture: number): number?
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

local function CalculateBlockPostureDamage(character: Model, damageTable: any, finalDamage: number, damageType: string): number
	local maxPosture = GetMaxPosture(character)
	local override = ResolvePostureAmountOverride(damageTable.PostureDamage, maxPosture)
	if override then
		return math.max(0, override)
	end

	local profile = GetPostureProfile(damageTable)
	local sourceDamage = GetPostureSourceDamage(damageTable, finalDamage)
	local percent = damageTable.PostureDamagePercent or profile.BasePercent
	local scalar = damageTable.PostureDamageScalar or profile.DamageScalar
	local multiplier = damageTable.PostureDamageMultiplier or damageTable.PostureMultiplier or 1
	multiplier *= damageTable.ExternalPostureMultiplier or damageTable.PostureExternalMultiplier or 1

	if damageTable.Heavy == true or damageTable.Ragdoll ~= nil then
		multiplier *= damageTable.HeavyPostureMultiplier or 1.2
	end
	if damageTable.Aerial == true then
		multiplier *= damageTable.AerialPostureMultiplier or 0.9
	end

	return math.max(0, ((maxPosture * percent) + (sourceDamage * scalar)) * multiplier)
end

local function CalculateParryPostureRestore(character: Model, damageTable: any, finalDamage: number, damageType: string): number
	local maxPosture = GetMaxPosture(character)
	local override = ResolvePostureAmountOverride(damageTable.ParryPostureRestore, maxPosture)
	if override then
		return math.max(0, override)
	end

	local profile = GetPostureProfile(damageTable)
	local sourceDamage = GetPostureSourceDamage(damageTable, finalDamage)
	local percent = damageTable.ParryPostureRestorePercent or profile.RestorePercent
	local scalar = damageTable.ParryPostureRestoreScalar or profile.RestoreDamageScalar
	local multiplier = damageTable.ParryPostureRestoreMultiplier or 1
	multiplier *= damageTable.ExternalParryPostureRestoreMultiplier or 1

	return math.max(0, ((maxPosture * percent) + (sourceDamage * scalar)) * multiplier)
end

local function CalculateParriedAttackerPostureDamage(character: Model, damageTable: any, finalDamage: number, damageType: string): number
	local maxPosture = GetMaxPosture(character)
	local override = ResolvePostureAmountOverride(damageTable.ParriedAttackerPostureDamage, maxPosture)
	if override then
		return math.max(0, override)
	end

	local profile = GetPostureProfile(damageTable)
	local sourceDamage = GetPostureSourceDamage(damageTable, finalDamage)
	local percent = damageTable.ParriedAttackerPosturePercent or profile.AttackerPercent
	local scalar = damageTable.ParriedAttackerPostureScalar or profile.AttackerDamageScalar
	local multiplier = damageTable.ParriedAttackerPostureMultiplier or 1
	multiplier *= damageTable.ExternalParriedAttackerPostureMultiplier or 1

	return math.max(0, ((maxPosture * percent) + (sourceDamage * scalar)) * multiplier)
end

local function ApplyRagdoll(character: Model, ragdollTime: number)
	StateManager:AddState(character, "Ragdoll", true, { Duration = ragdollTime })
	StateManager:AddState(character, "Action", true, { Duration = ragdollTime })
	StateManager:AddState(character, "NoLean", true, { Duration = ragdollTime })
	StateManager:AddState(character, "Locked", true, { Duration = ragdollTime })

	task.delay(ragdollTime, function()
		if not IsAlive(character) then return end
		local stateId = GetStateId(character)
		if stateId and StateManager:GetServerState(stateId, "Knocked") then return end
		StateManager:AddState(character, "Ragdoll", false)
		StateManager:AddState(character, "Action", false)
		StateManager:AddState(character, "NoLean", false)
		StateManager:AddState(character, "Locked", false)
	end)
end

local function ApplyKnockedState(humanoid: Humanoid, character: Model)
	if not IsAlive(character) then return end
	if IsTrueStateInvulnerable(character) then
		StabilizeTrueState(character, humanoid)
		return
	end

	local stateId = GetStateId(character)

	local ragdollTime = 15
	local recoveryTime = os.clock() + ragdollTime

	StateManager:AddState(character, "Knocked", true, {
		Public = true, 
		RecoveryTime = recoveryTime
	})

	StateManager:AddState(character, "Ragdoll", true)
	StateManager:AddState(character, "Action", true)

	task.spawn(function()
		while IsAlive(character) do
			local currentState = StateManager:GetServerState(stateId, "Knocked")
			if not currentState then break end

			local isOver = os.clock() >= recoveryTime
			local beingGripped = StateManager:GetServerState(stateId, "BeingGripped")

			if isOver and not beingGripped then
				StateManager:AddState(character, "Knocked", false)
				StateManager:AddState(character, "Ragdoll", false)
				StateManager:AddState(character, "Action", false)
				break
			end

			task.wait(0.5)
		end
	end)
end

local function HandleBlockBreak(humanoid: Humanoid, character: Model, damageTable: any?)
	local player = players:GetPlayerFromCharacter(character)

	StateManager:AddState(character, "Blocking", nil)
	StateManager:AddState(character, "Parrying", nil)
	StateManager:AddState(character, "BlockBroken", true)
	StateManager:AddState(character, "NoPostureRegen", true)
	StateManager:AddState(character, "NoLean", true)
	StateManager:AddState(character, "Action", true)
	StateManager:AddState(character, "Locked", true)
	character:SetAttribute("Blocking", false)
	character:SetAttribute("Parrying", false)
	character:SetAttribute("BlockBroken", true)
	character:SetAttribute("NoPostureRegen", true)
	SpeedManager:RemoveModifier(character, "BlockSlow")
	SpeedManager:RemoveModifier(character, "BlockSpeed")
	SpeedManager:AddModifier(character, "BlockBreakSlow", "Mult", 0, 100)
	StopBlockingVisuals(character, damageTable)
	PlayBlockBreakReaction(character)

	task.delay(2, function()
		local stateId = GetStateId(character)
		if stateId and StateManager:GetServerState(stateId, "BlockBroken") then
			StateManager:AddState(character, "BlockBroken", false)
			StateManager:AddState(character, "NoPostureRegen", false)
			StateManager:AddState(character, "NoLean", false)
			StateManager:AddState(character, "Action", false)
			StateManager:AddState(character, "Locked", false)
		end
		character:SetAttribute("BlockBroken", false)
		character:SetAttribute("NoPostureRegen", false)
		character:SetAttribute("PostureRegenPausedUntil", nil)
		SpeedManager:RemoveModifier(character, "BlockBreakSlow")

		if player then
			local maxPosture = StatManager.GetMax(player, "Posture") or 0
			StatManager.SetCurrent(player, "Posture", maxPosture)
			character:SetAttribute("PostureTarget", maxPosture)
			character:SetAttribute("PostureMax", maxPosture)
		else
			local maxPosture = character:GetAttribute("PostureMax")
				or character:GetAttribute("MaxPosture")
				or character:GetAttribute("Posture")
			if typeof(maxPosture) == "number" then
				character:SetAttribute("PostureTarget", maxPosture)
				character:SetAttribute("PostureMax", maxPosture)
				if typeof(character:GetAttribute("Posture")) ~= "number" then
					character:SetAttribute("Posture", maxPosture)
				end
			end
		end
	end)
end

local function MarkNPCParrySuccess(character: Model)
	if character:GetAttribute("NPC_ID") == nil then
		return
	end

	pcall(function()
		require(serverScriptService.Server.npc.npcActions.form.NPCVanguard).MarkParrySuccess(character)
	end)
end

local function HandleParry(attackerCharacter: Model?, character: Model)
	local defenderIsNPC = character:GetAttribute("NPC_ID") ~= nil
	MarkNPCParrySuccess(character)

	StateManager:AddState(character, "Blocking", false)
	StateManager:AddState(character, "Parrying", false)
	StateManager:AddState(character, "NoLean", false)
	StateManager:AddState(character, "Action", false)
	StateManager:AddState(character, "NoPostureRegen", false)
	character:SetAttribute("Blocking", false)
	character:SetAttribute("Parrying", false)

	SpeedManager:RemoveModifier(character, "BlockSlow")
	SpeedManager:RemoveModifier(character, "BlockSpeed")
	SpeedManager:RemoveModifier(character, "StunSpeed")

	if attackerCharacter then
		StateManager:AddState(attackerCharacter, "Parried", true)
		StateManager:AddState(attackerCharacter, "Locked", true)
	end

	task.delay(0.5, function()
		if attackerCharacter and attackerCharacter.Parent then
			StateManager:AddState(attackerCharacter, "Parried", false)
			StateManager:AddState(attackerCharacter, "Locked", false)
		end
	end)
end

local function RestorePosture(character: Model, amount: number)
	if amount <= 0 then return end
	character:SetAttribute("PostureRegenPausedUntil", nil)

	local player = players:GetPlayerFromCharacter(character)
	if player then
		local maxPosture = StatManager.GetMax(player, "Posture") or 0
		local current = StatManager.GetCurrent(player, "Posture") or 0
		local nextPosture = math.clamp(current + amount, 0, maxPosture)

		StatManager.SetCurrent(player, "Posture", nextPosture)
		character:SetAttribute("PostureTarget", nextPosture)
		character:SetAttribute("PostureMax", maxPosture)
		return
	end

	local maxPosture = character:GetAttribute("PostureMax")
		or character:GetAttribute("MaxPosture")
		or character:GetAttribute("Posture")
		or 0
	local current = character:GetAttribute("PostureTarget") or character:GetAttribute("Posture") or 0

	if typeof(maxPosture) ~= "number" or typeof(current) ~= "number" then
		return
	end

	local nextPosture = math.clamp(current + amount, 0, maxPosture)
	character:SetAttribute("PostureTarget", nextPosture)
	character:SetAttribute("PostureMax", maxPosture)
	if typeof(character:GetAttribute("Posture")) ~= "number" then
		character:SetAttribute("Posture", nextPosture)
	end
end

local function HandleDeathBlow(humanoid: Humanoid, character: Model)
	if not IsAlive(character) then return end
	if IsTrueStateInvulnerable(character) then
		StabilizeTrueState(character, humanoid)
		return true
	end

	StateManager:AddState(character, "DeathBlowState", true)
	StateManager:AddState(character, "Action", true)
	StateManager:AddState(character, "NoLean", true)
	StateManager:AddState(character, "Locked", true)
	StateManager:AddState(character, "NoHeal", true)
	StateManager:AddState(character, "NoForceRegen", true)
	StateManager:AddState(character, "IFrame", true)

	FXManager.Play("GeneralFX", character, { Type = "DeathBlow", Added = true })

	task.delay(2, function()
		if not IsAlive(character) then
			FXManager.Play("GeneralFX", character, { Type = "DeathBlow", Added = false })
			return
		end

		local stateId = GetStateId(character)
		if stateId and StateManager:GetServerState(stateId, "DeathBlowState") then
			StateManager:AddState(character, "DeathBlowState", false)
			StateManager:AddState(character, "Action", false)
			StateManager:AddState(character, "NoLean", false)
			StateManager:AddState(character, "Locked", false)
		end
		if stateId and StateManager:GetServerState(stateId, "IFrame") then
			StateManager:AddState(character, "IFrame", false)
		end

		if not (stateId and StateManager:GetServerState(stateId, "DeathBlowState")) then
			FXManager.Play("GeneralFX", character, { Type = "DeathBlow", Added = false })
			ApplyKnockedState(humanoid, character)
		end
	end)

	return true
end

local function DealPostureDamage(Attacker: any, humanoid: Humanoid, damage: number)
	local character = humanoid.Parent
	if not character then return end
	if IsTrueStateInvulnerable(character) then
		StabilizeTrueState(character, humanoid)
		return
	end
	if damage <= 0 then return end

	character:SetAttribute("PostureRegenPausedUntil", os.clock() + POSTURE_REGEN_PAUSE_AFTER_BLOCK)

	local player = players:GetPlayerFromCharacter(character)
	if player then
		local current = StatManager.GetCurrent(player, "Posture") or 0
		local nextPosture = math.max(0, current - damage)
		StatManager.SetCurrent(player, "Posture", nextPosture)
		character:SetAttribute("PostureTarget", nextPosture)
		character:SetAttribute("PostureMax", StatManager.GetMax(player, "Posture") or 0)
		local attackerName = if Attacker and Attacker.Name then Attacker.Name else "Unknown"
		StateManager:AddCombatTag(character, "Player_Combat", 1, 30, "PvP", attackerName)
	else
		local current = character:GetAttribute("PostureTarget") or character:GetAttribute("Posture") or 0
		local nextPosture = math.max(0, current - damage)
		character:SetAttribute("PostureTarget", nextPosture)
		if typeof(character:GetAttribute("Posture")) ~= "number" then
			character:SetAttribute("Posture", nextPosture)
		end
	end
end

local function DealDamage(Attacker: Model?, humanoid: Humanoid, damage: number)
	if not humanoid or not humanoid:IsA("Humanoid") then return false end

	local character = humanoid.Parent
	if not character then return false end
	if IsTrueStateInvulnerable(character) then
		StabilizeTrueState(character, humanoid)
		return true
	end

	local player = players:GetPlayerFromCharacter(character)
	local attackerName = if Attacker then Attacker.Name else "Unknown"

	if player then
		local current = StatManager.GetCurrent(player, "Health")
		StatManager.SetCurrent(player, "Health", math.max(1, current - damage))
		StateManager:AddCombatTag(character, "Player_Combat", 1, 30, "PvP", attackerName)
	else
		local current = character:GetAttribute("Health") or humanoid.Health
		local nextHealth = math.max(1, current - damage)
		character:SetAttribute("Health", nextHealth)
		humanoid.Health = math.min(humanoid.Health, nextHealth)
	end

	if Attacker and Attacker ~= character then
		DamageTracker:RecordDamage(character, Attacker, damage)
	end

	return true
end

local function InterruptNPC(character: Model)
	if character:GetAttribute("NPC_ID") == nil then
		return
	end

	pcall(function()
		require(serverScriptService.Server.npc.npcActions.movement.NPCMovement).Cancel(character)
	end)
	pcall(function()
		require(serverScriptService.Server.npc.npcActions.form.NPCVanguard).Interrupt(character)
	end)
end

local function ApplyStun(character: Model, duration: number, _options: {}?)
	if not character or not character:IsA("Model") then return end

	local player = players:GetPlayerFromCharacter(character)
	local humanoid = character:FindFirstChild("Humanoid")
	if not humanoid or humanoid.Health <= 0 then return end

	local stateId = GetStateId(character)
	if stateId and StateManager:GetServerState(stateId, "Hyperarmor") then return end

	local characterKey = stateId or character.Name
	InterruptNPC(character)

	if activeStuns[characterKey] then
		local remainingTime = activeStuns[characterKey] - os.clock()
		if duration > remainingTime then
			activeStuns[characterKey] = os.clock() + duration
			StateManager:AddState(character, "Stun", true, { Duration = duration })
			StateManager:AddState(character, "Stunned", true, { Duration = duration })
			StateManager:AddState(character, "Action", true, { Duration = duration })
			StateManager:AddState(character, "CannotJump", true, { Duration = duration })
			StateManager:AddState(character, "NoLean", true, { Duration = duration })
			SpeedManager:AddModifier(character, "StunSpeed", "Base", 5, 10)
			PlayHitReaction(character, _options)
		elseif _options and _options.ForceReaction == true then
			StateManager:AddState(character, "Stun", true, { Duration = duration })
			StateManager:AddState(character, "Stunned", true, { Duration = duration })
			StateManager:AddState(character, "Action", true, { Duration = duration })
			StateManager:AddState(character, "CannotJump", true, { Duration = duration })
			StateManager:AddState(character, "NoLean", true, { Duration = duration })
			SpeedManager:AddModifier(character, "StunSpeed", "Base", 5, 10)
			PlayHitReaction(character, _options)
		end
		return
	end

	activeStuns[characterKey] = os.clock() + duration

	PlayHitReaction(character, _options)
	StateManager:AddState(character, "Stun", true, { Duration = duration })
	StateManager:AddState(character, "Stunned", true, { Duration = duration })
	StateManager:AddState(character, "Action", true, { Duration = duration })
	StateManager:AddState(character, "CannotJump", true, { Duration = duration })
	StateManager:AddState(character, "NoLean", true, { Duration = duration })
	SpeedManager:AddModifier(character, "StunSpeed", "Base", 5, 10)

	local heartbeatConnection: RBXScriptConnection?
	heartbeatConnection = runService.Heartbeat:Connect(function()
		if os.clock() >= activeStuns[characterKey] then
			StateManager:AddState(character, "Stun", false, { Duration = duration })
			StateManager:AddState(character, "Stunned", false, { Duration = duration })
			StateManager:AddState(character, "Action", false, { Duration = duration })
			StateManager:AddState(character, "CannotJump", false, { Duration = duration })
			StateManager:AddState(character, "NoLean", false, { Duration = duration })
			SpeedManager:RemoveModifier(character, "StunSpeed")
			activeStuns[characterKey] = nil
			if heartbeatConnection then heartbeatConnection:Disconnect() end
		end
	end)

	local function Cleanup()
		StateManager:AddState(character, "Stun", false, { Duration = duration })
		StateManager:AddState(character, "Stunned", false, { Duration = duration })
		StateManager:AddState(character, "Action", false, { Duration = duration })
		StateManager:AddState(character, "CannotJump", false, { Duration = duration })
		StateManager:AddState(character, "NoLean", false, { Duration = duration })
		SpeedManager:RemoveModifier(character, "StunSpeed")
		activeStuns[characterKey] = nil
		if heartbeatConnection then heartbeatConnection:Disconnect() end
	end

	humanoid.Died:Connect(Cleanup)
	if player then
		player.CharacterRemoving:Connect(Cleanup)
	end
end

local function ApplyKnockback(target: Model, attacker: Model?, direction: Vector3?, upwardForce: number?, params: {})
	if not target or not target:IsA("Model") then return end
	if IsTrueStateInvulnerable(target) then
		local humanoid = target:FindFirstChildOfClass("Humanoid")
		StabilizeTrueState(target, humanoid)
		return
	end

	local humanoid = target:FindFirstChild("Humanoid")
	local rootPart = target:FindFirstChild("HumanoidRootPart")
	if not humanoid or not rootPart or humanoid.Health <= 0 then return end

	local attackerRoot = attacker and attacker:FindFirstChild("HumanoidRootPart")
	local knockbackDir = direction and direction.Unit or (rootPart.Position - (attackerRoot and attackerRoot.Position or rootPart.Position)).Unit
	local knockbackVector = (knockbackDir * Vector3.new(1, 0, 1)) + Vector3.new(0, upwardForce or 0.25, 0)

	local stateId = GetStateId(target)
	if stateId and (StateManager:GetServerState(stateId, "Knocked") or StateManager:GetServerState(stateId, "DeathBlowState")) then
		return
	end

	local strength = params.Strength or 50
	if rootPart:FindFirstChild("KBV") ~= nil then
		rootPart:FindFirstChild("KBV"):Destroy()
	end

	local duration = params.Duration
	if not duration then return end

	local bodyVelocity = Instance.new("BodyVelocity")
	bodyVelocity.MaxForce = Vector3.new(100000, 100000, 100000)
	bodyVelocity.Velocity = knockbackVector * strength
	bodyVelocity.P = 10000
	bodyVelocity.Parent = rootPart
	bodyVelocity.Name = "KBV"

	task.delay(duration, function()
		if bodyVelocity.Parent then
			bodyVelocity:Destroy()
		end
	end)
end

function DamageModule.CalculateDamage(attacker: Player | Model | nil, character: Model, damageTable: {}, sourceCharacter: Model?)
	if not character then return false end

	local attackerCharacter = GetAttackerCharacter(attacker, sourceCharacter)
	local attackerPlayer = GetAttackerPlayer(attacker)

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then return false end

	local defPlayer = players:GetPlayerFromCharacter(character)

	if not damageTable.IgnoreIFrames then
		if IsImmune(character) then return false end
	end

	local targetPlayer = players:GetPlayerFromCharacter(character)
	local damage = damageTable.Damage or 0
	local damageType = damageTable.DamageType or damageTypes.Slash
	local trueStateInvulnerable = IsTrueStateInvulnerable(character)

	if damageType == "Fire" then
		damage = damage * 1.2
	end

	local isCritical = false
	if damageTable.Crit then
		local critChance = damageTable.Crit.CritChance or 0.1
		if math.random() <= critChance then
			damage = damage * (damageTable.Crit.CritMultiplier or 1.5)
			isCritical = true
		end
	end

	if character:GetAttribute("DamageResistance") then
		damage = damage * (1 - character:GetAttribute("DamageResistance"))
	end

	if trueStateInvulnerable then
		StabilizeTrueState(character, humanoid)
		if damageTable.Stun then
			ApplyStun(character, damageTable.Stun.Duration, damageTable.Stun)
		end
		if attackerCharacter then
			StateManager:AddState(attackerCharacter, "ClashWindow", false)
		end
		return true
	end

	local targetStateId = GetStateId(character)
	local parrying = damageTable.ForceParry == true or (targetStateId and StateManager:GetServerState(targetStateId, "Parrying"))
	local blocking = damageTable.ForceBlock == true or (targetStateId and StateManager:GetServerState(targetStateId, "Blocking"))
	local wasDefending = parrying or blocking or character:GetAttribute("Blocking") == true or character:GetAttribute("Parrying") == true

	if damageTable.IgnoreParry then
		if wasDefending then
			ClearBlockingForInterrupt(character, damageTable)
		end
		parrying = false
		blocking = false
	end

	if parrying then
		local restoreAmount = CalculateParryPostureRestore(character, damageTable, damage, damageType)
		RestorePosture(character, restoreAmount)

		if attackerCharacter and attackerCharacter:FindFirstChild("Humanoid") then
			local attackerPostureDamage = CalculateParriedAttackerPostureDamage(attackerCharacter, damageTable, damage, damageType)
			DealPostureDamage(attacker, attackerCharacter.Humanoid, attackerPostureDamage)
		end

		if damageType ~= "Blaster" then
			HandleParry(attackerCharacter, character)
			if attackerCharacter then
				ApplyStun(attackerCharacter, 1, { ForceReaction = true })
			end
		end

		if attackerCharacter then
			StateManager:AddState(attackerCharacter, "ClashWindow", false)
		end
		return
	end

	if blocking then
		local attackHRP = attackerCharacter and attackerCharacter:FindFirstChild("HumanoidRootPart")
		local defendHRP = character:FindFirstChild("HumanoidRootPart")
		local isFlanked = attackHRP and defendHRP and (attackHRP.Position - defendHRP.Position):Dot(defendHRP.CFrame.LookVector) < -0.3

		if not isFlanked then
			if damageTable.BlockBreak == true then
				DealPostureDamage(attacker, humanoid, 99999)
				HandleBlockBreak(humanoid, character, damageTable)
			else
				local postureDamage = CalculateBlockPostureDamage(character, damageTable, damage, damageType)
				DealPostureDamage(attacker, humanoid, postureDamage)
				local postureZero = false
				if targetPlayer then
					postureZero = (StatManager.GetCurrent(targetPlayer, "Posture") or 0) <= 0
				else
					postureZero = (character:GetAttribute("PostureTarget") or character:GetAttribute("Posture") or 0) <= 0
				end

				if postureZero and not (targetStateId and StateManager:GetServerState(targetStateId, "BlockBroken")) then
					HandleBlockBreak(humanoid, character, damageTable)
				else
					if damageTable.AntiBlockStun == false and attackerCharacter then
						ApplyStun(attackerCharacter, 0.3)
					end

					if damageTable.AntiBlockKB == true and damageTable.Knockback then
						ApplyKnockback(character, attackerCharacter, damageTable.Knockback.Direction, damageTable.Knockback.UpwardForce, {
							Strength = damageTable.Knockback.Strength,
							Duration = damageTable.Knockback.Duration,
						})
					end
				end
			end

			if attackerCharacter then
				StateManager:AddState(attackerCharacter, "ClashWindow", false)
			end
			return

		elseif damageTable.BlockBreak == true then
			DealPostureDamage(attacker, humanoid, 99999)
			HandleBlockBreak(humanoid, character, damageTable)
			return
		else
			local postureDamage = CalculateBlockPostureDamage(character, damageTable, damage, damageType)
			DealPostureDamage(attacker, humanoid, postureDamage)
			local postureNow = defPlayer and StatManager.GetCurrent(defPlayer, "Posture")
				or character:GetAttribute("PostureTarget")
				or character:GetAttribute("Posture")
				or 0
			if postureNow <= 0 and not (targetStateId and StateManager:GetServerState(targetStateId, "BlockBroken")) then
				HandleBlockBreak(humanoid, character, damageTable)
				return
			else
				if damageTable.AntiBlockStun == false and attackerCharacter then
					ApplyStun(attackerCharacter, 0.3)
				end

				if damageTable.AntiBlockKB == true and damageTable.Knockback then
					ApplyKnockback(character, attackerCharacter, damageTable.Knockback.Direction, damageTable.Knockback.UpwardForce, {
						Strength = damageTable.Knockback.Strength,
						Duration = damageTable.Knockback.Duration,
					})
				end
				return
			end
		end
	end

	if targetStateId and StateManager:GetServerState(targetStateId, "ClashWindow") then
		if attackerCharacter then
			StateManager:AddState(attackerCharacter, "ClashWindow", false)
		end
		return
	end

	if humanoid.Health <= humanoid.MaxHealth * 0.05 then
		DealDamage(attacker, humanoid, humanoid.Health - 1)
		return HandleDeathBlow(humanoid, character)
	end

	DealDamage(attacker, humanoid, damage)

	if damageTable.Knockback then
		ApplyKnockback(character, attackerCharacter, damageTable.Knockback.Direction, damageTable.Knockback.UpwardForce, {
			Strength = damageTable.Knockback.Strength,
			Duration = damageTable.Knockback.Duration,
		})
	end

	if damageTable.Ragdoll then
		local ragdollTime = damageTable.Ragdoll.RagdollTime or 5
		ApplyRagdoll(character, ragdollTime)
	end

	if damageTable.Stun then
		ApplyStun(character, damageTable.Stun.Duration, damageTable.Stun)
	end

	if attackerCharacter then
		StateManager:AddState(attackerCharacter, "ClashWindow", false)
	end

	if damageType ~= "Blaster" and targetPlayer then
		replicatedStorage.Remotes.ShakeEvent:FireClient(targetPlayer, "Bump")
	end

	return {
		DamageDealt = damage,
		CriticalHit = isCritical,
		TargetHealth = humanoid.Health,
		TargetDied = humanoid.Health <= 0,
	}
end

return DamageModule
