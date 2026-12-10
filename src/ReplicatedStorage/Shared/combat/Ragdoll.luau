--!strict
local RagdollUtil = {}

local RagdollInfo = {
	["RootJoint"] = {CFrame.new(0, 0, 0, -1, 0, 0, 0, 0, 1, 0, 1, -0), CFrame.new(0, 0, 0, -1, 0, 0, 0, 0, 1, 0, 1, -0)},
	["Neck"] = {CFrame.new(0, 1, 0, 0, -1, 0, 1, 0, -0, 0, 0, 1), CFrame.new(0, -0.5, 0, 0, -1, 0, 1, 0, -0, 0, 0, 1)},
	["Right Arm"] = {CFrame.new(1.3, 0.75, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1), CFrame.new(-0.2, 0.75, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1)},
	["Left Arm"] = {CFrame.new(-1.3, 0.75, 0, -1, 0, 0, 0, -1, 0, 0, 0, 1), CFrame.new(0.2, 0.75, 0, -1, 0, 0, 0, -1, 0, 0, 0, 1)},
	["Right Leg"] = {CFrame.new(0.5, -1, 0, 0, 1, -0, -1, 0, 0, 0, 0, 1), CFrame.new(0, 1, 0, 0, 1, -0, -1, 0, 0, 0, 0, 1)},
	["Left Leg"] = {CFrame.new(-0.5, -1, 0, 0, 1, -0, -1, 0, 0, 0, 0, 1), CFrame.new(0, 1, 0, 0, 1, -0, -1, 0, 0, 0, 0, 1)}
}

local function cleanCollisionParts(part: BasePart)
	local existing = part:FindFirstChild("ColliderPart")
	if existing then existing:Destroy() end
end

local function buildCollisionParts(part: BasePart)
	if part.Name == "HumanoidRootPart" then return end
	cleanCollisionParts(part)

	local p = Instance.new("Part")
	p.Name = "ColliderPart"
	p.Size = part.Size * 0.7
	p.CanCollide = true
	p.Massless = true
	p.Transparency = 1
	p.CFrame = part.CFrame

	local weld = Instance.new("WeldConstraint")
	weld.Part0 = part
	weld.Part1 = p
	weld.Parent = p
	p.Parent = part
end

function RagdollUtil.Apply(character: Model)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.PlatformStand = true
		humanoid:ChangeState(Enum.HumanoidStateType.Physics)
		humanoid.AutoRotate = false
	end

	for _, motor in ipairs(character:GetDescendants()) do
		if motor:IsA("Motor6D") and motor.Enabled then
			local jointName = motor.Name
			if not RagdollInfo[jointName] then continue end

			motor.Enabled = false

			local a0 = Instance.new("Attachment")
			local a1 = Instance.new("Attachment")
			a0.Name = "RAGDOLL_ATTACHMENT"
			a1.Name = "RAGDOLL_ATTACHMENT"

			a0.CFrame = RagdollInfo[jointName][1]
			a1.CFrame = RagdollInfo[jointName][2]

			a0.Parent = motor.Part0
			a1.Parent = motor.Part1

			local b = Instance.new("BallSocketConstraint")
			b.Name = "RAGDOLL_CONSTRAINT"
			b.Attachment0 = a0
			b.Attachment1 = a1
			b.Radius = 0.15
			b.LimitsEnabled = true
			b.TwistLimitsEnabled = false
			b.MaxFrictionTorque = 0.4
			b.Parent = motor.Parent

			if motor.Part1 then
				buildCollisionParts(motor.Part1)
				motor.Part1.CanCollide = false
			end
		end
	end
end

function RagdollUtil.Remove(character: Model)
	for _, v in ipairs(character:GetDescendants()) do
		if v.Name == "RAGDOLL_ATTACHMENT" or v.Name == "RAGDOLL_CONSTRAINT" or v.Name == "ColliderPart" then
			v:Destroy()
		end
		if v:IsA("Motor6D") then
			v.Enabled = true
		end
		if v:IsA("BasePart") and v.Name ~= "HumanoidRootPart" then
			v.CanCollide = true
		end
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.PlatformStand = false
		humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
		humanoid.AutoRotate = true
	end
end

return RagdollUtil