local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local RagdollInfo = require(ReplicatedStorage.Shared.metaData.data.ragdollInfo)

local RagdollRequest = ReplicatedStorage.Remotes.RagdollRequest
local UnragdollRequest = ReplicatedStorage.Remotes.UnragdollRequest

local module = {}
local RagdollTimers = {}

function module:HumanoidSetup(hum: Humanoid)
	hum.BreakJointsOnDeath = false
	hum.RequiresNeck = false
end

function module:BuildCollisionParts(char: Model)
	for _,v in pairs(char:GetChildren()) do
		if v:IsA("BasePart") and v.Name ~= "HumanoidRootPart" then
			local p = v:Clone()
			p.Parent = v
			p.CanCollide = false
			p.Massless = true
			p.Size = Vector3.one
			p.Name = "Collide"
			p.Transparency = 1
			p:ClearAllChildren()

			local weld = Instance.new("Weld")
			weld.Parent = p
			weld.Part0 = v
			weld.Part1 = p
		end
	end
end

function module:Initialize()
	for i, v in workspace:GetChildren() do
		if v:IsA("Model") and v:GetAttribute("NPC") == true then
			print("Init NPC Ragdoll: ", v.Name)
			local hum = v:FindFirstChildOfClass("Humanoid")
			module:HumanoidSetup(hum)
			module:BuildCollisionParts(v)
		end
	end

	Players.PlayerAdded:Connect(function(plr)
		plr.CharacterAdded:Connect(function(char)
			print("Init Player Ragdoll: ", plr)
			module:HumanoidSetup(char:WaitForChild("Humanoid"))
			module:BuildCollisionParts(char)
			print("Finished")
		end)
	end)
end

function module:EnableMotor6D(char: Model, enable: boolean)
	for i, v in pairs(char:GetDescendants()) do
		if v.Name == "Handle" or v.Name == "RootJoint" or v.Name == "Neck" or v.Name == "WeaponMotor6D" or v.Name == "WeaponAttach" then
			continue
		end
		if v:IsA("Motor6D") then
			v.Enabled = enable
		end
	end
end

function module:BuildJoints(char: Model)
	local hrp = char:FindFirstChild("HumanoidRootPart")

	for _, v in pairs(char:GetDescendants()) do
		if not v:IsA("BasePart") or v:FindFirstAncestorOfClass("Accessory") or v.Name == "Handle" or v.Name == "Torso" or v.Name == "HumanoidRootPart" then continue end
		if not RagdollInfo[v.Name] then continue end

		local a0: Attachment, a1: Attachment = Instance.new("Attachment"), Instance.new("Attachment")
		local joint: Constraint = Instance.new("BallSocketConstraint")

		a0.Name = "RAGDOLL_ATTACHMENT"
		a0.Parent = v
		a0.CFrame = RagdollInfo[v.Name].CFrame[2]

		a1.Name = "RAGDOLL_ATTACHMENT"
		a1.Parent = hrp
		a1.CFrame = RagdollInfo[v.Name].CFrame[1]

		joint.Name = "RAGDOLL_CONSTRAINT"
		joint.Parent = v
		joint.Attachment0 = a0
		joint.Attachment1 = a1

		v.Massless = true
	end
end

function module:BuildTorsoJoint(char: Model)
	local hrp = char:FindFirstChild("HumanoidRootPart")
	local torso = char:FindFirstChild("Torso")
	if not hrp or not torso then return end

	local weld = Instance.new("WeldConstraint")
	weld.Name = "RAGDOLL_CONSTRAINT"
	weld.Part0 = hrp
	weld.Part1 = torso
	weld.Parent = hrp

	hrp.Massless = true
end

function module:RemoveJoints(char: Model)
	local hrp = char:FindFirstChild("HumanoidRootPart")
	local torso = char:FindFirstChild("Torso")

	if hrp then hrp.Massless = false end
	if torso then torso.Massless = false end

	for i, v in pairs(char:GetDescendants()) do
		if v.Name == "RAGDOLL_ATTACHMENT" or v.Name == "RAGDOLL_CONSTRAINT" then
			v:Destroy()
		end
	end
end

function module:EnableCollisionParts(char: Model, enable: boolean)
	for _,v in pairs(char:GetChildren()) do
		if v:IsA("BasePart") and v.Name ~= "HumanoidRootPart" then
			v.CanCollide = not enable
			v.Collide.CanCollide = enable
		end
	end
end

function module:RagdollEnd(char: Model)
	local plr = Players:GetPlayerFromCharacter(char)
	local hum = char:FindFirstChildOfClass("Humanoid")
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if not hrp then return end

	print("Ending Ragdoll")

	if plr then
		UnragdollRequest:FireClient(plr)
	else
		if hum:GetState() == Enum.HumanoidStateType.Dead then return end
		hum.PlatformStand = false
		hum.AutoRotate = true
		hum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
		hum:ChangeState(Enum.HumanoidStateType.GettingUp)
	end

	module:RemoveJoints(char)
	module:EnableMotor6D(char, true)
	module:EnableCollisionParts(char, false)

	hum.PlatformStand = false
	hum.AutoRotate = true

	StateManager:AddState(char, "Ragdoll", false)
	StateManager:AddState(char, "Locked", false)
	StateManager:AddState(char, "Action", false)
	StateManager:AddState(char, "NoLean", false)
end

function module:RagdollStart(char: Model, duration: number)
	if StateManager:GetServerState(char.Name, "Ragdoll") then return end

	local plr = Players:GetPlayerFromCharacter(char)
	local hum = char:FindFirstChildOfClass("Humanoid")
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if not hrp then return end

	StateManager:AddState(char, "Ragdoll", true, {Duration = duration})
	StateManager:AddState(char, "Locked", true, {Duration = duration})
	StateManager:AddState(char, "Action", true, {Duration = duration})
	StateManager:AddState(char, "NoLean", true, {Duration = duration})

	module:EnableMotor6D(char, false)
	module:BuildJoints(char)
	module:BuildTorsoJoint(char)
	module:EnableCollisionParts(char, true)

	hum.PlatformStand = true
	hum.AutoRotate = false

	if plr then
		hrp:SetNetworkOwner(plr)
		RagdollRequest:FireClient(plr)
	else
		hrp:SetNetworkOwner(nil)
	end

	if not duration then return end

	if RagdollTimers[char] then coroutine.close(RagdollTimers[char]) end
	RagdollTimers[char] = coroutine.create(function()
		task.wait(duration)
		print("Ending Ragdoll")
		if StateManager:GetServerState(char.Name, "Knocked") then return end
		module:RagdollEnd(char)
	end)

	coroutine.resume(RagdollTimers[char])
end

return module