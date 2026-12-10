--!strict

--| Modules |--
local BaseNPC = require(script.Parent.Parent.BaseNPC)
local NPCMovement = require(script.Parent.Parent.npcActions.movement.NPCMovement)
local StateManager = require(game:GetService("ReplicatedStorage").Shared.state.StateManager)

--| Module |--
local TrueState = {}
TrueState.__index = TrueState
setmetatable(TrueState, BaseNPC)

--| Variables |--
local RETURN_STOP_DISTANCE = 2.25
local RETURN_RUN_DISTANCE = 14
local TRUE_HEALTH = 1000000000

--| Local Functions |--
local function makeHighlight(model: Model): Highlight
	local existing = model:FindFirstChild("TrueStateHighlight")
	if existing and existing:IsA("Highlight") then
		return existing
	end

	local highlight = Instance.new("Highlight")
	highlight.Name = "TrueStateHighlight"
	highlight.Adornee = model
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.FillTransparency = 0.72
	highlight.OutlineTransparency = 0.12
	highlight.Parent = model
	return highlight
end

local function hasStun(model: Model): boolean
	return StateManager:GetServerState(model.Name, "Stun") ~= nil
		or StateManager:GetServerState(model.Name, "Stunned") ~= nil
end

local function setHighlightState(highlight: Highlight, stunned: boolean)
	if stunned then
		highlight.FillColor = Color3.fromRGB(255, 58, 58)
		highlight.OutlineColor = Color3.fromRGB(255, 120, 120)
	else
		highlight.FillColor = Color3.fromRGB(80, 255, 118)
		highlight.OutlineColor = Color3.fromRGB(160, 255, 180)
	end
end

local function stabilize(model: Model)
	model:SetAttribute("TrueStateInvulnerable", true)
	model:SetAttribute("Health", TRUE_HEALTH)
	model:SetAttribute("Posture", TRUE_HEALTH)
	model:SetAttribute("PostureTarget", TRUE_HEALTH)
	model:SetAttribute("PostureMax", TRUE_HEALTH)

	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.MaxHealth = TRUE_HEALTH
		humanoid.Health = TRUE_HEALTH
	end

	StateManager:AddState(model, "Knocked", false)
	StateManager:AddState(model, "DeathBlowState", false)
	StateManager:AddState(model, "Ragdoll", false)
	StateManager:AddState(model, "NoPostureRegen", false)
	model:SetAttribute("Knocked", false)
	model:SetAttribute("DeathBlowState", false)
	model:SetAttribute("Ragdoll", false)
end

--| Module Functions |--
function TrueState.new(model: Model, config: any)
	local self = setmetatable(BaseNPC.new(model, config), TrueState)
	self.Origin = nil :: Vector3?
	self.WasStunned = false
	self.RecoveryRollUntil = 0
	self.Highlight = makeHighlight(model)
	stabilize(model)
	return self
end

function TrueState:CanFaceTarget(): boolean
	return false
end

function TrueState:OnDecision()
	stabilize(self.Model)

	if not self.Origin then
		self.Origin = self.Root.Position
	end

	local stunned = hasStun(self.Model)
	setHighlightState(self.Highlight, stunned)

	if stunned then
		self.WasStunned = true
		NPCMovement.Stop(self.Model)
		return
	end

	local now = workspace:GetServerTimeNow()
	if self.WasStunned then
		self.WasStunned = false
		if NPCMovement.RollBackward(self.Model) then
			self.RecoveryRollUntil = now + 0.34
			return
		end
	end

	if now < self.RecoveryRollUntil then
		return
	end

	local origin = self.Origin
	if not origin then
		return
	end

	local distance = (Vector3.new(origin.X, self.Root.Position.Y, origin.Z) - self.Root.Position).Magnitude
	if distance <= RETURN_STOP_DISTANCE then
		NPCMovement.Stop(self.Model)
		return
	end

	NPCMovement.MoveToward(self.Model, origin, distance >= RETURN_RUN_DISTANCE)
end

return TrueState
