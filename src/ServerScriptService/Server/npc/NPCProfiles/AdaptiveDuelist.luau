--!strict

--| Services |--
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

--| Modules |--
local BaseNPC = require(script.Parent.Parent.BaseNPC)
local ObservationBuffer = require(script.Parent.Parent.ObservationBuffer)
local WeightTable = require(script.Parent.Parent.WeightTable)
local NPCMovement = require(script.Parent.Parent.npcActions.movement.NPCMovement)
local NPCVanguard = require(script.Parent.Parent.npcActions.form.NPCVanguard)
local NPCSingleEquip = require(script.Parent.Parent.npcActions.equip.NPCSingleEquip)
local NPCExecute = require(script.Parent.Parent.npcActions.interactions.NPCExecute)
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local CombatantUtil = require(ReplicatedStorage.Shared.combat.CombatantUtil)

--| Module |--
local AdaptiveDuelist = {}
AdaptiveDuelist.__index = AdaptiveDuelist
setmetatable(AdaptiveDuelist, BaseNPC)

local EXECUTE_APPROACH_DISTANCE = 6.5
local EXECUTE_SEARCH_DISTANCE = 60
local ATTACK_MIN_DISTANCE = 3.75
local ATTACK_IDEAL_DISTANCE = 5.5
local ATTACK_MAX_DISTANCE = 6.75
local REACTIVE_RANGE = 18
local RUN_START_DISTANCE = 12
local RUN_STOP_DISTANCE = 8
local TARGET_CHAIN_MEMORY = 0.85
local PARRY_PUNISH_DELAY = 0.35
local PRESSURE_PARRY_RATE = 0.42
local ACTIVE_SWING_PARRY_RATE = 0.68
local hasState

--| Local Functions |--
local function isAlive(character: Model?): boolean
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not humanoid or humanoid.Health <= 0 then
		return false
	end
	if character:GetAttribute("Dead") == true
		or character:GetAttribute("NPCDead") == true
		or character:GetAttribute("IFrame") == true
		or character:GetAttribute("IFrames") == true
		or character:GetAttribute("SpawnProtected") == true
	then
		return false
	end
	return not hasState(character, "Dead")
		and not hasState(character, "BeingGripped")
		and not hasState(character, "IFrame")
		and not hasState(character, "SpawnProtected")
end

local function getFlatDirection(from: Vector3, to: Vector3): Vector3
	local direction = Vector3.new(to.X - from.X, 0, to.Z - from.Z)
	return if direction.Magnitude > 0.001 then direction.Unit else Vector3.zero
end

local function isBusy(model: Model): boolean
	for _, stateName in ipairs({ "Action", "Stun", "Stunned", "Dashing", "Ragdoll", "Knocked", "BeingGripped", "DeathBlowState", "Dead" }) do
		if hasState(model, stateName) then
			return true
		end
	end
	return false
end

local function getCombatantId(character: Model): string
	return CombatantUtil.GetCombatantIdFromCharacter(character) or character.Name
end

function hasState(character: Model, stateName: string): boolean
	local combatantId = getCombatantId(character)
	local npcGuid = character:GetAttribute("NPC_GUID")
	return character:GetAttribute(stateName) == true
		or StateManager:GetServerState(combatantId, stateName) ~= nil
		or StateManager:GetServerState(character.Name, stateName) ~= nil
		or (npcGuid ~= nil and StateManager:GetServerState(tostring(npcGuid), stateName) ~= nil)
end

local function isPotentialExecuteTarget(character: Model): boolean
	if not isAlive(character) then
		return false
	end
	if hasState(character, "BeingGripped") then
		return false
	end
	return hasState(character, "Knocked") or hasState(character, "DeathBlowState")
end

-- Combines the old findExecutableTarget + findPotentialExecuteTarget into a single pass
-- over Workspace.Alive. Both used to independently scan every alive entity every decision
-- tick (up to 30x/sec per NPC) -- with N NPCs that's O(N x aliveCount) x2 per second.
-- One shared scan computing both results is strictly cheaper (same cost when an
-- executable target exists, half the iteration when it doesn't, which is the common case).
local function findTargets(executor: Model): (Model?, Model?, number)
	local alive = Workspace:FindFirstChild("Alive")
	if not alive then
		return nil, nil, math.huge
	end

	local executorRoot = executor:FindFirstChild("HumanoidRootPart")
	if not executorRoot or not executorRoot:IsA("BasePart") then
		return nil, nil, math.huge
	end

	local nearestExecutable = nil
	local nearestExecutableDistance = math.huge
	local nearestPotential = nil
	local nearestPotentialDistance = math.huge

	for _, candidate in ipairs(alive:GetChildren()) do
		if candidate:IsA("Model") and candidate ~= executor then
			if NPCExecute.CanExecute(executor, candidate) then
				local root = candidate:FindFirstChild("HumanoidRootPart")
				if root and root:IsA("BasePart") then
					local distance = (root.Position - executorRoot.Position).Magnitude
					if distance < nearestExecutableDistance then
						nearestExecutableDistance = distance
						nearestExecutable = candidate
					end
				end
			end

			if isPotentialExecuteTarget(candidate) then
				local humanoid = candidate:FindFirstChildOfClass("Humanoid")
				local root = candidate:FindFirstChild("HumanoidRootPart")
				if humanoid and humanoid.Health > 0 and root and root:IsA("BasePart") then
					local distance = (root.Position - executorRoot.Position).Magnitude
					if distance <= EXECUTE_SEARCH_DISTANCE and distance < nearestPotentialDistance then
						nearestPotentialDistance = distance
						nearestPotential = candidate
					end
				end
			end
		end
	end

	return nearestExecutable, nearestPotential, nearestPotentialDistance
end

function AdaptiveDuelist.new(model: Model, config: any)
	local self = setmetatable(BaseNPC.new(model, config), AdaptiveDuelist)
	self.Config.ReactionTime = math.min(self.Config.ReactionTime or 0.25, 1 / 30)
	self.Observations = ObservationBuffer.new(120)
	self.Policy = WeightTable.new({
		Light = 1.45,
		Heavy = 0.85,
		Parry = 3.4,
		Dodge = 1.2,
		Dash = 0.2,
		Advance = 1.4,
		Retreat = 0.45,
		Strafe = 0.7,
		Execute = 3,
	})
	self.LastHealth = self.Humanoid.Health
	self.LastAction = nil
	self.MovementCommitUntil = 0
	self.ChaseRunning = false
	self.LastTargetAttackTime = 0
	self.LastParryPunishTime = 0
	self.StrafeDirection = if math.random() < 0.5 then -1 else 1
	return self
end

function AdaptiveDuelist:CanFaceTarget(): boolean
	return true
end

function AdaptiveDuelist:EnsureCombatReady()
	local equippedId = self.Model:GetAttribute("EquippedWeaponID")
	if not equippedId or equippedId == "None" or equippedId == "nil" then
		NPCSingleEquip.RequestEquip(self.Model, "Primary")
	end
	if not StateManager:GetServerState(self.Model.Name, "Ignited") then
		NPCSingleEquip.RequestIgnite(self.Model)
	end
end

function AdaptiveDuelist:LearnFromHealth()
	local current = self.Humanoid.Health
	if current < self.LastHealth and self.LastAction then
		self.Policy:Adjust(self.LastAction, -0.18)
		self.Observations:Push("Damaged", self.LastAction)
	elseif current > self.LastHealth and self.LastAction then
		self.Policy:Adjust(self.LastAction, 0.05)
	end
	self.LastHealth = current
end

function AdaptiveDuelist:ShouldRunChase(distance: number): boolean
	if self.ChaseRunning then
		self.ChaseRunning = distance > RUN_STOP_DISTANCE
	else
		self.ChaseRunning = distance >= RUN_START_DISTANCE
	end
	return self.ChaseRunning
end

function AdaptiveDuelist:GetPursuitDestination(targetRoot: BasePart, distance: number): Vector3
	local targetVelocity = targetRoot.AssemblyLinearVelocity
	local lead = Vector3.new(targetVelocity.X, 0, targetVelocity.Z) * math.clamp(distance / 80, 0.06, 0.18)
	local predicted = targetRoot.Position + lead
	local toward = getFlatDirection(self.Root.Position, predicted)
	if toward == Vector3.zero then
		return predicted
	end
	return predicted - toward * ATTACK_IDEAL_DISTANCE
end

function AdaptiveDuelist:OnDecision()
	self:LearnFromHealth()

	local executeTarget, potentialExecuteTarget, executeDistance = findTargets(self.Model)
	if executeTarget then
		self:EnsureCombatReady()
		NPCMovement.Stop(self.Model)
		if NPCExecute.TryExecute(self.Model, executeTarget) then
			self.LastAction = "Execute"
		end
		return
	end

	if potentialExecuteTarget then
		self:EnsureCombatReady()
		local targetRoot = potentialExecuteTarget:FindFirstChild("HumanoidRootPart")
		if targetRoot and targetRoot:IsA("BasePart") then
			if executeDistance > EXECUTE_APPROACH_DISTANCE then
				NPCMovement.MoveToward(self.Model, targetRoot.Position, executeDistance > 18)
			else
				NPCMovement.Stop(self.Model)
				NPCExecute.TryExecute(self.Model, potentialExecuteTarget)
			end
		end
		self.LastAction = "Execute"
		return
	end

	if not self.Target or not isAlive(self.Target.Character) then
		self:AcquireTarget()
		NPCMovement.Stop(self.Model)
		return
	end

	local targetCharacter = self.Target.Character
	local targetRoot = targetCharacter and targetCharacter:FindFirstChild("HumanoidRootPart")
	if not targetCharacter or not targetRoot or not targetRoot:IsA("BasePart") then
		return
	end

	self:EnsureCombatReady()

	local distance = (targetRoot.Position - self.Root.Position).Magnitude
	local targetCritical = hasState(targetCharacter, "Critical")
	local targetAttacking = hasState(targetCharacter, "Swinging") or targetCritical
	local targetBlocking = hasState(targetCharacter, "Blocking")
	local targetPunishable = hasState(targetCharacter, "Parried")
		or hasState(targetCharacter, "Stun")
		or hasState(targetCharacter, "Stunned")
	local parryOnCooldown = NPCVanguard.IsParryOnCooldown(self.Model)
	local missedParryCooldown = parryOnCooldown and NPCVanguard.DidRecentlyMissParry(self.Model)
	local canHeavy = NPCVanguard.CanHeavyAttack(self.Model)
	local now = workspace:GetServerTimeNow()
	local targetRecentlyAttacked = false

	if targetAttacking then
		self.LastTargetAttackTime = now
		self.Observations:Push(if targetCritical then "TargetCritical" else "TargetLight", true)
	end

	targetRecentlyAttacked = (now - (self.LastTargetAttackTime or 0)) <= TARGET_CHAIN_MEMORY

	if targetPunishable and distance <= ATTACK_MAX_DISTANCE + 2 and not isBusy(self.Model) then
		if self.Model:GetAttribute("Parrying") == true or hasState(self.Model, "Parrying") then
			NPCVanguard.EndConstantParry(self.Model)
		end
		NPCMovement.Stop(self.Model)
		if NPCVanguard.LightAttack(self.Model) then
			self.LastParryPunishTime = now
			self.LastTargetAttackTime = 0
			self.LastAction = "Light"
			return
		end
	end

	if targetAttacking and distance <= REACTIVE_RANGE then
		if targetCritical then
			if isBusy(self.Model) then
				return
			end

			if NPCMovement.Dodge(self.Model, targetRoot.Position) then
				self.LastAction = "Dodge"
				return
			end
			local away = getFlatDirection(targetRoot.Position, self.Root.Position)
			if away ~= Vector3.zero then
				NPCMovement.MoveToward(self.Model, self.Root.Position + away * 7, false)
				self.LastAction = "Retreat"
				return
			end
		else
			if math.random() < ACTIVE_SWING_PARRY_RATE and NPCVanguard.StartConstantParry(self.Model) then
				NPCMovement.Stop(self.Model)
				self.LastAction = "Parry"
				return
			end

			if missedParryCooldown and not isBusy(self.Model) and NPCMovement.Dodge(self.Model, targetRoot.Position) then
				self.LastAction = "Dodge"
				return
			end

			return
		end
	end

	if targetRecentlyAttacked and distance <= REACTIVE_RANGE then
		if math.random() < PRESSURE_PARRY_RATE and NPCVanguard.StartConstantParry(self.Model) then
			NPCMovement.Stop(self.Model)
			self.LastAction = "Parry"
			return
		end

		if missedParryCooldown and not isBusy(self.Model) and NPCMovement.Dodge(self.Model, targetRoot.Position) then
			self.LastAction = "Dodge"
			return
		end

		if not isBusy(self.Model) then
			local toward = getFlatDirection(self.Root.Position, targetRoot.Position)
			if toward ~= Vector3.zero and distance > ATTACK_MIN_DISTANCE then
				if math.random() < 0.5 then
					self.StrafeDirection *= -1
				end
				local tangent = Vector3.new(-toward.Z, 0, toward.X) * self.StrafeDirection
				local destination = self.Root.Position + tangent * math.random(2, 4)
				NPCMovement.MoveToward(self.Model, destination, false)
				self.LastAction = "Strafe"
			else
				NPCMovement.Stop(self.Model)
				self.LastAction = "Hold"
			end
		end
		return
	end

	if self.Model:GetAttribute("Parrying") == true or hasState(self.Model, "Parrying") then
		NPCVanguard.EndConstantParry(self.Model)
	end
	if hasState(self.Model, "Blocking") then
		NPCVanguard.EndBlock(self.Model)
	end

	if isBusy(self.Model) then
		return
	end

	if targetAttacking then
		if distance <= REACTIVE_RANGE then
			if targetCritical then
				if NPCMovement.Dodge(self.Model, targetRoot.Position) then
					self.LastAction = "Dodge"
					return
				end
				local away = getFlatDirection(targetRoot.Position, self.Root.Position)
				if away ~= Vector3.zero then
					NPCMovement.MoveToward(self.Model, self.Root.Position + away * 7, false)
					self.LastAction = "Retreat"
					return
				end
			elseif not parryOnCooldown then
				NPCMovement.Stop(self.Model)
				if NPCVanguard.Parry(self.Model) then
					self.LastAction = "Parry"
					return
				end
			elseif missedParryCooldown and NPCMovement.Dodge(self.Model, targetRoot.Position) then
				self.LastAction = "Dodge"
				return
			end
		end
	end

	if NPCVanguard.DidRecentlyParry(self.Model)
		and not targetRecentlyAttacked
		and now - (self.LastParryPunishTime or 0) >= PARRY_PUNISH_DELAY
		and distance <= ATTACK_MAX_DISTANCE + 2
	then
		NPCMovement.Stop(self.Model)
		if NPCVanguard.LightAttack(self.Model) then
			self.LastParryPunishTime = now
			self.LastAction = "Light"
			return
		end
	end

	local candidates = {}
	local utility = {}

	if targetAttacking and distance <= REACTIVE_RANGE then
		if targetCritical then
			if parryOnCooldown or missedParryCooldown then
				table.insert(candidates, "Dodge")
				utility.Dodge = 1.8
			else
				table.insert(candidates, "Retreat")
				utility.Retreat = 1.2
			end
		else
			if not parryOnCooldown then
				table.insert(candidates, "Parry")
				utility.Parry = 1 + self.Observations:CountRecent("TargetLight", 4) * 0.15
			elseif missedParryCooldown then
				table.insert(candidates, "Dodge")
				utility.Dodge = 1.15
			end
		end
	elseif distance > RUN_START_DISTANCE then
		table.insert(candidates, "Advance")
		utility.Advance = 1.8
	elseif distance > ATTACK_MAX_DISTANCE then
		table.insert(candidates, "Advance")
		table.insert(candidates, "Strafe")
		utility.Advance = 1.4
	elseif distance < ATTACK_MIN_DISTANCE then
		table.insert(candidates, "Retreat")
		utility.Retreat = 1.35
	else
		table.insert(candidates, "Light")
		if canHeavy then
			table.insert(candidates, "Heavy")
		end
		table.insert(candidates, "Strafe")
		utility.Heavy = if targetBlocking then 2.4 else 0.65
		utility.Light = if targetBlocking then 0.35 else 1.25
		utility.Strafe = if targetBlocking then 0.65 else 1.05
	end

	local action = self.Policy:Choose(candidates, utility)
	if not action then return end
	self.LastAction = action

	if action == "Parry" then
		NPCVanguard.Parry(self.Model)
	elseif action == "Dodge" then
		NPCMovement.Dodge(self.Model, targetRoot.Position)
	elseif action == "Dash" then
		if parryOnCooldown or targetCritical then
			NPCMovement.DashToward(self.Model, targetRoot.Position)
		end
	elseif action == "Advance" then
		local destination = self:GetPursuitDestination(targetRoot, distance)
		NPCMovement.MoveToward(self.Model, destination, self:ShouldRunChase(distance))
		self.MovementCommitUntil = now + 0.08
	elseif action == "Retreat" then
		if now >= self.MovementCommitUntil then
			local away = getFlatDirection(targetRoot.Position, self.Root.Position)
			if away ~= Vector3.zero then
				NPCMovement.MoveToward(self.Model, self.Root.Position + away * 7, false)
				self.MovementCommitUntil = now + math.random(30, 50) / 100
			end
		end
	elseif action == "Strafe" then
		if now >= self.MovementCommitUntil then
			local toward = getFlatDirection(self.Root.Position, targetRoot.Position)
			if toward ~= Vector3.zero then
				if math.random() < 0.22 then
					self.StrafeDirection *= -1
				end
				local tangent = Vector3.new(-toward.Z, 0, toward.X) * self.StrafeDirection
				local rangeCorrection = toward * math.clamp(distance - ATTACK_IDEAL_DISTANCE, -1.5, 2)
				local destination = self.Root.Position + tangent * math.random(3, 5) + rangeCorrection
				NPCMovement.MoveToward(self.Model, destination, false)
				self.MovementCommitUntil = now + math.random(40, 70) / 100
			end
		end
	elseif action == "Heavy" then
		if canHeavy then
			NPCMovement.Stop(self.Model)
			NPCVanguard.HeavyAttack(self.Model)
		end
	else
		NPCMovement.Stop(self.Model)
		NPCVanguard.LightAttack(self.Model)
	end
end

return AdaptiveDuelist
