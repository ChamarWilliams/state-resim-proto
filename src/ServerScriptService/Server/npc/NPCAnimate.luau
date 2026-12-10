--!strict
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local StateManager = require(ReplicatedStorage.Shared.state.StateManager)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local AnimationBroadcast = Remotes:WaitForChild("AnimationBroadcast")

local NPCAnimate = {}
NPCAnimate.__index = NPCAnimate

local LOCOMOTION_SAMPLE_INTERVAL = 1 / 30
local LOCOMOTION_SWITCH_HOLD = 0.12
local AIR_SWITCH_HOLD = 0.08
local JUMP_MIN_HOLD = 0.2

export type WeightedAnimationEntry = {
	id: string,
	weight: number?,
}

export type AnimationSlot = string | {WeightedAnimationEntry}

export type AnimationMap = {
	[string]: AnimationSlot
}

export type NPCAnimateConfig = {
	Default: AnimationMap,
}

local function normalizeName(name: string): string
	return string.lower(name)
end

local function getTrackId(character: Model, key: string): string
	local npcId = character:GetAttribute("NPC_ID")
	return "NPCLocomotion_" .. tostring(npcId or character.Name) .. ":" .. key
end

local function suppressServerAnimators(humanoid: Humanoid)
	for _, child in ipairs(humanoid:GetChildren()) do
		if child:IsA("Animator") then
			child:Destroy()
		end
	end
end

local function disableDefaultAnimateScripts(character: Model)
	for _, descendant in ipairs(character:GetDescendants()) do
		if (descendant:IsA("Script") or descendant:IsA("LocalScript")) and descendant.Name == "Animate" then
			descendant.Disabled = true
		end
	end
end

local function pickWeighted(list: {WeightedAnimationEntry}): string?
	local total = 0
	for _, entry in ipairs(list) do
		total += entry.weight or 1
	end

	if total <= 0 then
		return list[1] and list[1].id or nil
	end

	local roll = math.random() * total
	local cumulative = 0

	for _, entry in ipairs(list) do
		cumulative += entry.weight or 1
		if roll <= cumulative then
			return entry.id
		end
	end

	return list[1] and list[1].id or nil
end

function NPCAnimate.new(character: Model, config: NPCAnimateConfig)
	local humanoid = character:FindFirstChildOfClass("Humanoid")

	assert(humanoid, "NPCAnimate requires humanoid")

	local self = setmetatable({}, NPCAnimate)

	self.Character = character
	self.Humanoid = humanoid
	self.Config = config

	self.Overrides = {}
	self.CurrentLocomotion = ""
	self.CurrentPlaying = nil
	self.OverrideActive = false
	self.HeartbeatConnection = nil
	self.AnimatorConnection = nil
	self.PendingLocomotion = nil
	self.PendingLocomotionSince = 0
	self.LastLocomotionChange = 0

	return self
end

function NPCAnimate:SetOverrides(overrides: AnimationMap?)
	self.Overrides = {}
	if not overrides then
		return
	end

	for name, slot in pairs(overrides) do
		self.Overrides[normalizeName(name)] = slot
	end
end

function NPCAnimate:GetAnimationSlot(name: string): AnimationSlot?
	local key = normalizeName(name)
	return self.Overrides[key] or (self.Config.Default and self.Config.Default[key]) or nil
end

function NPCAnimate:ResolveAnimationId(name: string): string?
	local slot = self:GetAnimationSlot(name)
	if not slot then return nil end
	return (typeof(slot) == "string") and slot or pickWeighted(slot :: {WeightedAnimationEntry})
end

function NPCAnimate:Play(name: string, speed: number?, fadeTime: number?, weight: number?)
	local key = normalizeName(name)
	local animationId = self:ResolveAnimationId(key)

	if not animationId or animationId == "" then
		return nil
	end

	if self.CurrentPlaying == key then
		return animationId
	end

	if self.CurrentPlaying then
		self:Stop(self.CurrentPlaying, fadeTime or 0.1)
	end
	self.CurrentPlaying = key
	local looped = key == "idle" or key == "walk" or key == "run"
	local priority = if key == "jump" or key == "fall" then Enum.AnimationPriority.Action else Enum.AnimationPriority.Movement

	AnimationBroadcast:FireAllClients({
		Character = self.Character,
		AnimationId = animationId,
		TrackId = getTrackId(self.Character, key),
		Name = key,
		Action = "Play",
		Tag = "NPC",
		StartServerTime = workspace:GetServerTimeNow(),
		Time = os.time(),
		Speed = speed or 1,
		Looped = looped,
		Priority = priority,
		TransitionTime = fadeTime or 0.1,
		Weight = weight or 1,
		Pose = "Locomotion",
		AnimationType = "NPCReplicated",
		NoServerAnimator = true,
		NoTimeSync = true,
		SyncTime = false,
	})

	return animationId
end

function NPCAnimate:Stop(name: string?, fadeTime: number?)
	local key = name and normalizeName(name) or self.CurrentPlaying
	if not key then return end

	AnimationBroadcast:FireAllClients({
		Character = self.Character,
		Name = key,
		TrackId = getTrackId(self.Character, key),
		Action = "Stop",
		Tag = "NPC",
		TransitionTime = fadeTime or 0.1,
		AnimationType = "NPCReplicated",
		NoServerAnimator = true,
		NoTimeSync = true,
		SyncTime = false,
	})

	if self.CurrentPlaying == key then
		self.CurrentPlaying = nil
	end
end

function NPCAnimate:GetDesiredLocomotion(): string?
	if self.OverrideActive then return end
	local stateId = self.Character:GetAttribute("NPC_GUID") or self.Character.Name
	for _, stateName in ipairs({ "Action", "Ragdoll", "Knocked", "BeingGripped", "DeathBlowState", "Dead" }) do
		if StateManager:GetServerState(stateId, stateName) or StateManager:GetServerState(self.Character.Name, stateName) then
			return nil
		end
	end

	local root = self.Character:FindFirstChild("HumanoidRootPart")
	if not root then return end

	local velocity = root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)
	local moveMag = velocity.Magnitude
	local state = self.Humanoid:GetState()

	if state == Enum.HumanoidStateType.Jumping then
		return "jump"
	elseif state == Enum.HumanoidStateType.Freefall then
		return "fall"
	end

	if moveMag <= 0.5 then
		return "idle"
	end

	return (self.Humanoid.WalkSpeed >= 18) and "run" or "walk"
end

function NPCAnimate:UpdateLocomotion()
	local desired = self:GetDesiredLocomotion()
	if not desired then
		self.PendingLocomotion = nil
		self.PendingLocomotionSince = 0
		self.CurrentLocomotion = ""
		if self.CurrentPlaying then
			self:Stop(self.CurrentPlaying, 0.08)
		end
		return
	end

	if desired == self.CurrentLocomotion then
		self.PendingLocomotion = nil
		self.PendingLocomotionSince = 0
		return
	end

	local now = workspace:GetServerTimeNow()
	local elapsed = now - self.LastLocomotionChange

	if self.CurrentLocomotion == "jump" and desired == "fall" and elapsed < JUMP_MIN_HOLD then
		return
	end

	local requiredHold = if desired == "jump" then 0 else if desired == "fall" then AIR_SWITCH_HOLD else LOCOMOTION_SWITCH_HOLD
	if requiredHold > 0 then
		if self.PendingLocomotion ~= desired then
			self.PendingLocomotion = desired
			self.PendingLocomotionSince = now
			return
		end

		if now - self.PendingLocomotionSince < requiredHold then
			return
		end
	end

	self.PendingLocomotion = nil
	self.PendingLocomotionSince = 0
	self.CurrentLocomotion = desired
	self.LastLocomotionChange = now
	self:Play(desired)
end

function NPCAnimate:Start()
	if self.HeartbeatConnection then self.HeartbeatConnection:Disconnect() end
	if self.AnimatorConnection then self.AnimatorConnection:Disconnect() end
	disableDefaultAnimateScripts(self.Character)
	suppressServerAnimators(self.Humanoid)
	self.AnimatorConnection = self.Humanoid.ChildAdded:Connect(function(child)
		if child:IsA("Animator") then
			child:Destroy()
		end
	end)

	local accumulator = 0
	self.HeartbeatConnection = RunService.Heartbeat:Connect(function(dt)
		if not self.Character.Parent then
			self:Destroy()
			return
		end
		accumulator += dt
		if accumulator < LOCOMOTION_SAMPLE_INTERVAL then return end
		accumulator = 0
		self:UpdateLocomotion()
	end)
end

function NPCAnimate:Destroy()
	if self.HeartbeatConnection then 
		self.HeartbeatConnection:Disconnect() 
		self.HeartbeatConnection = nil
	end
	if self.AnimatorConnection then
		self.AnimatorConnection:Disconnect()
		self.AnimatorConnection = nil
	end
	if self.CurrentPlaying and self.Character.Parent then
		self:Stop(self.CurrentPlaying, 0.05)
	end
end

return NPCAnimate
