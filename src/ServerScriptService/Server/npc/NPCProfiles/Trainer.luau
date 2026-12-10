--!strict

--| Services |--
local ReplicatedStorage = game:GetService("ReplicatedStorage")

--| Modules |--
local BaseNPC = require(script.Parent.Parent.BaseNPC)
local NPCMovement = require(script.Parent.Parent.npcActions.movement.NPCMovement)
local NPCVanguard = require(script.Parent.Parent.npcActions.form.NPCVanguard)
local NPCSingleEquip = require(script.Parent.Parent.npcActions.equip.NPCSingleEquip)
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)

--| Module |--
local Trainer = {}
Trainer.__index = Trainer
setmetatable(Trainer, BaseNPC)

--| Local Functions |--
local function createStatusLabel(model: Model): TextLabel?
	local head = model:FindFirstChild("Head")
	if not head or not head:IsA("BasePart") then
		return nil
	end

	local gui = Instance.new("BillboardGui")
	gui.Name = "TrainerStatus"
	gui.Size = UDim2.fromOffset(260, 90)
	gui.StudsOffset = Vector3.new(0, 3.5, 0)
	gui.AlwaysOnTop = true
	gui.Parent = head

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = Color3.fromRGB(12, 14, 16)
	label.BackgroundTransparency = 0.15
	label.BorderSizePixel = 0
	label.Font = Enum.Font.Code
	label.TextColor3 = Color3.fromRGB(230, 235, 240)
	label.TextSize = 15
	label.TextWrapped = true
	label.Parent = gui
	return label
end

function Trainer.new(model: Model, config: any)
	local self = setmetatable(BaseNPC.new(model, config), Trainer)
	self.StatusLabel = nil
	self.NextResponse = "Parry"
	self.HomePosition = nil
	self.ReturningHome = false
	return self
end

function Trainer:CanFaceTarget(): boolean
	return true
end

function Trainer:EnsureCombatReady()
	local equippedId = self.Model:GetAttribute("EquippedWeaponID")
	if not equippedId or equippedId == "None" or equippedId == "nil" then
		NPCSingleEquip.RequestEquip(self.Model, "Primary")
	end
	if not StateManager:GetServerState(self.Model.Name, "Ignited") then
		NPCSingleEquip.RequestIgnite(self.Model)
	end
end

function Trainer:ReturnHome(): string
	if not self.HomePosition then
		self.HomePosition = self.Root.Position
		return "HOME"
	end
	if StateManager:GetServerState(self.Model.Name, "Action")
		or StateManager:GetServerState(self.Model.Name, "Stun")
		or StateManager:GetServerState(self.Model.Name, "Stunned") then
		return "WAIT"
	end

	local homeOffset = Vector3.new(
		self.HomePosition.X - self.Root.Position.X,
		0,
		self.HomePosition.Z - self.Root.Position.Z
	)
	if homeOffset.Magnitude > 1.25 then
		self.ReturningHome = true
		NPCMovement.MoveToward(self.Model, self.HomePosition, false)
		return "RETURNING HOME"
	elseif self.ReturningHome then
		self.ReturningHome = false
		NPCMovement.Stop(self.Model)
	end
	return "HOME"
end

function Trainer:OnDecision()
	if not self.StatusLabel then
		self.StatusLabel = createStatusLabel(self.Model)
	end
	if not self.HomePosition then
		self.HomePosition = self.Root.Position
	end

	if not self.Target or not self.Target.Character then
		self:AcquireTarget()
		if self.StatusLabel then
			self.StatusLabel.Text = ("TARGET: FALSE\nATTACK: FALSE\nRESPONSE: %s"):format(self:ReturnHome())
		end
		return
	end

	local targetRoot = self.Target.Character:FindFirstChild("HumanoidRootPart")
	local attacking = StateManager:GetServerState(self.Target.Character.Name, "Swinging")
		or StateManager:GetServerState(self.Target.Character.Name, "Critical")
	local inRange = targetRoot and targetRoot:IsA("BasePart")
		and (targetRoot.Position - self.Root.Position).Magnitude <= 16
	local response = "WAIT"
	self:EnsureCombatReady()

	if attacking and inRange and targetRoot and targetRoot:IsA("BasePart") then
		self.ReturningHome = false
		if self.NextResponse == "Parry" then
			response = if NPCVanguard.Parry(self.Model) then "PARRY" else "PARRY COOLDOWN"
			self.NextResponse = "Dodge"
		else
			response = if NPCMovement.Dodge(self.Model, targetRoot.Position) then "DODGE" else "DODGE COOLDOWN"
			self.NextResponse = "Parry"
		end
	else
		response = self:ReturnHome()
	end

	if self.StatusLabel then
		self.StatusLabel.Text = ("TARGET: %s\nATTACK: %s\nRESPONSE: %s"):format(
			tostring(inRange == true):upper(),
			tostring(attacking ~= nil):upper(),
			response
		)
	end
end

return Trainer
