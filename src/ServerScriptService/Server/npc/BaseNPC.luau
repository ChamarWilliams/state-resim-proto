--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local NPCRegistry = require(script.Parent.NPCRegistry)
local NPCDataLoader = require(script.Parent.NPCDataLoader)
local NPCDataPresets = require(script.Parent.NPCDataPresets)
local NPCDataUtil = require(script.Parent.NPCDataUtil)
local NPCAnimate = require(script.Parent.NPCAnimate)
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local AnimationWarmup = require(ReplicatedStorage.Shared.animationHandler.AnimationWarmup)

local BaseNPC = {}
BaseNPC.__index = BaseNPC

export type NPCConfig = {
	Name: string?,
	Form: string?,
	DashType: string?,
	ForceAbilities: {string}?,
	ReactionTime: number?,
	MaxHealth: number?,
	DamageMultiplier: number?,
	DefenseMultiplier: number?,
	PhaseThresholds: {number}?,
	TurnSpeed: number?,
	DataPreset: string?,
	DataOverrides: {[string]: any}?,
	AnimationOverrides: {[string]: any}?,
}

local function GenerateNPCId(): string
	return HttpService:GenerateGUID(false)
end

-- AcquireTarget scans every player; while a target is invalid this used to run
-- every single Heartbeat frame per NPC (O(NPCs x Players) at up to 60Hz). Throttling
-- retries to this interval keeps target pickup responsive without re-scanning every frame.
local TARGET_ACQUIRE_RETRY_INTERVAL = 0.5

function BaseNPC.new(model: Model, config: NPCConfig)
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local root = model:FindFirstChild("HumanoidRootPart")

	assert(humanoid, "NPC missing Humanoid")
	assert(root, "NPC missing HumanoidRootPart")

	local self = setmetatable({}, BaseNPC)

	self.Id = GenerateNPCId()
	self.Model = model
	self.Humanoid = humanoid
	self.Root = root
	self.Config = config or {}
	self.Data = nil

	self.Target = nil
	self._lastAcquireAttempt = 0
	self.Running = false
	self.DecisionConnection = nil
	self.DiedConnection = nil
	self.FacingAttachment = nil
	self.FacingConstraint = nil

	model.Name = self.Id

	self.Animator = NPCAnimate.new(model, {
		Default = {
			idle = {
				{ id = "rbxassetid://140274267083281", weight = 9 },
			},
			walk = {
				{ id = "rbxassetid://14769651830", weight = 10 },
			},
			run = {
				{ id = "rbxassetid://14809750935", weight = 11 },
			},
			jump = {
				{ id = "rbxassetid://125750702", weight = 10 },
			},
			fall = {
				{ id = "rbxassetid://180436148", weight = 10 },
			},
		},
	})

	if self.Config.AnimationOverrides then
		self.Animator:SetOverrides(self.Config.AnimationOverrides)
	end

	model:SetAttribute("NPC_ID", self.Id)
	humanoid:SetAttribute("NPC_ID", self.Id)

	return self
end

function BaseNPC:LoadData(): boolean
	local finalData = nil
	local presetData = nil

	if self.Config.DataPreset then
		presetData = NPCDataPresets[self.Config.DataPreset]
		if not presetData then
			warn("[BaseNPC] Missing NPC data preset:", self.Config.DataPreset)
			return false
		end

		if presetData.PresetChoices then
			local choices = presetData.PresetChoices
			local pickedName = choices[math.random(1, #choices)]
			presetData = NPCDataPresets[pickedName]
			if not presetData then
				warn("[BaseNPC] Missing NPC data preset choice:", pickedName)
				return false
			end
		end

		if presetData.Overrides then
			finalData = NPCDataUtil.DeepClone(presetData.Overrides)
		else
			finalData = NPCDataUtil.DeepClone(presetData)
		end
	else
		finalData = NPCDataUtil.DeepClone(require(script.Parent.NPCTemplate))
	end

	if self.Config.DataOverrides then
		finalData = NPCDataUtil.DeepMerge(finalData, self.Config.DataOverrides)
	end

	if self.Config.Name then
		finalData.Info = finalData.Info or {}
		finalData.Info.Name = self.Config.Name
	end

	if self.Config.Form then
		finalData.Cosmetics = finalData.Cosmetics or {}
		finalData.Cosmetics.SaberForm = self.Config.Form
	end

	if self.Config.MaxHealth then
		finalData.PlayerStatsBase = finalData.PlayerStatsBase or {}
		finalData.Resources = finalData.Resources or {}
		finalData.PlayerStatsBase.MaxHealth = self.Config.MaxHealth
		finalData.Resources.Health = self.Config.MaxHealth
	end

	self.Data = finalData

	local applyPayload = finalData
	if presetData and presetData.Randomize then
		applyPayload = {
			Overrides = finalData,
			Randomize = presetData.Randomize,
		}
	end

	local ok, err = NPCDataLoader.Apply(self, applyPayload)
	if not ok then
		warn("[BaseNPC] Failed to apply NPC data:", err)
		return false
	end

	local loadedHumanoid = self.Model:FindFirstChildOfClass("Humanoid")
	local loadedRoot = self.Model:FindFirstChild("HumanoidRootPart")

	if loadedHumanoid then
		self.Humanoid = loadedHumanoid
	end

	if loadedRoot then
		self.Root = loadedRoot
	end

	return true
end

function BaseNPC:Start()
	if self.Running then return end

	if not self:LoadData() then
		return
	end

	NPCRegistry.Register(self)
	self.Running = true

	self:BindHumanoid()
	if self.Animator then
		self.Animator:Start()
	end

	AnimationWarmup.PreloadAnimations(nil, "NPC server")
	AnimationWarmup.WarmCharacter(self.Model, "NPC " .. self.Id)
	task.wait(tonumber(GameConfig.NPC.AnimationWarmupDelaySeconds) or 0)

	self:AcquireTarget()
	self:DecisionStep(0)
	self:StartDecisionLoop()
end

function BaseNPC:BindHumanoid()
	if self.DiedConnection then
		self.DiedConnection:Disconnect()
	end

	self.DiedConnection = self.Humanoid.Died:Connect(function()
		self:OnDied()
	end)
end

function BaseNPC:OnDied()
	self:Destroy(false)
end

function BaseNPC:Destroy(removeModel: boolean?)
	NPCRegistry.Unregister(self)
	self.Running = false
	self.Model:SetAttribute("Dead", true)
	self.Model:SetAttribute("NPCDead", true)
	StateManager:AddState(self.Model, "Dead", true, {
		Public = true,
		ReplicateToClient = true,
	})

	pcall(function()
		require(script.Parent.npcActions.movement.NPCMovement).Cancel(self.Model)
	end)
	pcall(function()
		require(script.Parent.npcActions.equip.NPCSingleEquip).RequestDeIgnite(self)
	end)
	pcall(function()
		require(script.Parent.npcActions.form.NPCVanguard).CleanUp(self.Model)
	end)
	pcall(function()
		require(script.Parent.npcActions.interactions.NPCExecute).Cancel(self.Model)
	end)

	if self.DecisionConnection then
		self.DecisionConnection:Disconnect()
		self.DecisionConnection = nil
	end

	if self.Animator then
		self.Animator:Destroy()
	end

	if self.DiedConnection then
		self.DiedConnection:Disconnect()
		self.DiedConnection = nil
	end

	if self.FacingConstraint then
		self.FacingConstraint:Destroy()
		self.FacingConstraint = nil
	end
	if self.FacingAttachment then
		self.FacingAttachment:Destroy()
		self.FacingAttachment = nil
	end

	if removeModel == true and self.Model then
		self.Model:Destroy()
	elseif self.Model then
		local corpse = self.Model
		local debris = workspace:FindFirstChild("Debris")
		if debris then
			corpse.Name = corpse.Name .. "_Corpse"
			corpse.Parent = debris
		end
		local lifetime = self.Config.CorpseLifetimeSeconds or GameConfig.NPC.DefaultConfig.CorpseLifetimeSeconds or 12
		task.delay(lifetime, function()
			if corpse and corpse.Parent and corpse:GetAttribute("NPCDead") == true then
				corpse:Destroy()
			end
		end)
	end
end

function BaseNPC:IsValidTargetCharacter(character: Model?): boolean
	if not character or character:GetAttribute("Dead") == true or character:GetAttribute("NPCDead") == true then
		return false
	end

	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid or humanoid.Health <= 0 then
		return false
	end

	local stateId = character:GetAttribute("NPC_GUID") or character.Name
	if StateManager:GetServerState(stateId, "Dead")
		or StateManager:GetServerState(stateId, "Knocked")
		or StateManager:GetServerState(stateId, "BeingGripped")
		or StateManager:GetServerState(stateId, "IFrame")
		or StateManager:GetServerState(stateId, "SpawnProtected")
	then
		return false
	end

	if character:GetAttribute("IFrame") == true
		or character:GetAttribute("IFrames") == true
		or character:GetAttribute("SpawnProtected") == true
	then
		return false
	end

	return true
end

function BaseNPC:AcquireTarget()
	local nearestPlayer = nil
	local nearestDistance = math.huge

	for _, player in ipairs(Players:GetPlayers()) do
		local char = player.Character
		if self:IsValidTargetCharacter(char) then
			local root = char:FindFirstChild("HumanoidRootPart")
			if root then
				local dist = (root.Position - self.Root.Position).Magnitude
				if dist < nearestDistance then
					nearestDistance = dist
					nearestPlayer = player
				end
			end
		end
	end

	self.Target = nearestPlayer
end

function BaseNPC:CanFaceTarget(): boolean
	return false
end

function BaseNPC:FaceTarget(dt: number)
	if not self.Target then return end

	local char = self.Target.Character
	if not char then return end

	local targetRoot = char:FindFirstChild("HumanoidRootPart")
	if not targetRoot then return end

	local currentPos = self.Root.Position
	local targetPos = targetRoot.Position
	local flatTarget = Vector3.new(targetPos.X, currentPos.Y, targetPos.Z)
	local direction = flatTarget - currentPos

	if direction.Magnitude <= 0.001 then
		return
	end

	if not self.FacingAttachment or not self.FacingAttachment.Parent then
		local attachment = Instance.new("Attachment")
		attachment.Name = "NPCFacingAttachment"
		attachment.Parent = self.Root
		self.FacingAttachment = attachment

		local constraint = Instance.new("AlignOrientation")
		constraint.Name = "NPCFacing"
		constraint.Mode = Enum.OrientationAlignmentMode.OneAttachment
		constraint.Attachment0 = attachment
		constraint.MaxTorque = 50000
		constraint.Responsiveness = math.max(5, self.Config.TurnSpeed or GameConfig.NPC.DefaultConfig.TurnSpeed)
		constraint.RigidityEnabled = false
		constraint.Parent = self.Root
		self.FacingConstraint = constraint
	end

	self.Humanoid.AutoRotate = false
	local targetCFrame = CFrame.lookAt(currentPos, flatTarget)
	self.FacingConstraint.CFrame = targetCFrame - targetCFrame.Position
end

function BaseNPC:StartDecisionLoop()
	local reaction = self.Config.ReactionTime or GameConfig.NPC.DefaultConfig.ReactionTime
	local accumulator = 0

	self.DecisionConnection = RunService.Heartbeat:Connect(function(dt)
		if not self.Running then return end
		if self.Humanoid.Health <= 0 then return end
		if StateManager:GetServerState(self.Model.Name, "Knocked")
			or StateManager:GetServerState(self.Model.Name, "BeingGripped")
			or StateManager:GetServerState(self.Model.Name, "DeathBlowState")
			or StateManager:GetServerState(self.Model.Name, "Dead")
		then
			return
		end

		if not self.Target or not self:IsValidTargetCharacter(self.Target.Character) then
			local now = os.clock()
			if now - (self._lastAcquireAttempt or 0) >= TARGET_ACQUIRE_RETRY_INTERVAL then
				self._lastAcquireAttempt = now
				self:AcquireTarget()
			end
		end

		if self:CanFaceTarget() then
			self:FaceTarget(dt)
		end

		accumulator += dt
		if accumulator < reaction then
			return
		end

		accumulator = 0
		self:DecisionStep(dt)
	end)
end

function BaseNPC:DecisionStep(_dt: number)
	self:OnDecision()
end

function BaseNPC:OnDecision()
end

function BaseNPC:GetBaseWeights()
	return {
		Idle = 1
	}
end

return BaseNPC
