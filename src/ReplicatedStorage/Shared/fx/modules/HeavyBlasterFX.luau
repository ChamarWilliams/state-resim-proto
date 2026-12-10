--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SaberColors = require(ReplicatedStorage.Shared.metaData.data.sabercolor)
local WeaponInfo = require(ReplicatedStorage.Shared.metaData.data.weapons)

local WeaponFX = {}

local function CreateHandMotor(character, weapon, handName, gripOffset)
	local torso = character:FindFirstChild("Torso") or character:FindFirstChild("UpperTorso")
	local arm = character:FindFirstChild(handName) or character:FindFirstChild(handName == "Right Arm" and "RightHand" or "LeftHand")

	if not torso or not arm or not weapon then return end

	local weldName = weapon.Name .. "Motor"

	for _, v in pairs(torso:GetChildren()) do
		if v.Name == weldName or v.Name == weapon.Name.."Weld" then v:Destroy() end
	end

	weapon.Parent = character 

	local motor = Instance.new("Motor6D")
	motor.Name = weldName
	motor.Part0 = arm
	motor.Part1 = weapon:FindFirstChild("WeaponAttach") or weapon.PrimaryPart
	motor.Parent = torso

	if gripOffset then
		motor.C0 = gripOffset
	else
		local isLeft = (handName == "Left Arm" or handName == "LeftHand")
		motor.C0 = CFrame.new(0, -1, 0) * CFrame.Angles(0, math.rad(isLeft and 90 or -90), math.rad(isLeft and 180 or 0))
	end
end

local function CreateSheathWeld(character, weapon, position, sheathOffset)
	local torso = character:FindFirstChild("Torso") or character:FindFirstChild("UpperTorso")
	if not torso or not weapon then return end

	local weldName = weapon.Name .. "Weld"


	for _, v in pairs(torso:GetChildren()) do
		if v.Name == weapon.Name.."Motor" or v.Name == weldName then v:Destroy() end
	end

	weapon.Parent = torso
	local attachPart = weapon:FindFirstChild("WeaponAttach") or weapon.PrimaryPart

	local finalOffset = sheathOffset
	if not finalOffset then
		finalOffset = CFrame.new(1, -1, 0) 
	end

	attachPart.CFrame = torso.CFrame * finalOffset

	local weld = Instance.new("WeldConstraint")
	weld.Name = weldName
	weld.Part0 = torso
	weld.Part1 = attachPart
	weld.Parent = torso
	weld:SetAttribute("Position", position)
end

local Handlers = {}

function Handlers.AttachWeapon(character, data)
	local weaponName = data.WeaponModelName
	if not weaponName or weaponName == "None" then return end

	local weaponID = data.WeaponID or character:GetAttribute(data.Slot .. "WeaponID")
	local meta = WeaponInfo[weaponID]

	local stance = data.Stance or "Single"

	if stance ~= "Dual" then
		local potentialOffhand = character:FindFirstChild(weaponName .. "_Offhand")
		if potentialOffhand then
			potentialOffhand:Destroy()
		end
	end

	local primaryWeapon = character:FindFirstChild(weaponName, true)
	if primaryWeapon then

		local grip = meta and meta.UnsheathOffsets and meta.UnsheathOffsets.Right
		CreateHandMotor(character, primaryWeapon, "Right Arm", grip)
	end

	if stance == "Dual" then
		local offhandName = weaponName .. "_Offhand"
		local offhandWeapon = character:FindFirstChild(offhandName)

		if not offhandWeapon and primaryWeapon then
			offhandWeapon = primaryWeapon:Clone()
			offhandWeapon.Name = offhandName
			offhandWeapon.Parent = character

			--[[for _, v in pairs(offhandWeapon:GetDescendants()) do
				if v:IsA("Weld") or v:IsA("Motor6D") or v:IsA("WeldConstraint") then v:Destroy() end
			end]]
		end

		if offhandWeapon then
			local grip = meta and meta.UnsheathOffsets and meta.UnsheathOffsets.Left
			CreateHandMotor(character, offhandWeapon, "Left Arm", grip)
		end

	elseif stance == "Cross" then
		local secID = character:GetAttribute("SecondaryWeaponID")
		local secWeapon = nil

		for _, child in pairs(character:GetChildren()) do
			if child:IsA("Model") and child:GetAttribute("ID") == secID and child ~= primaryWeapon then
				secWeapon = child
				break
			end
		end

		if secWeapon then
			local secMeta = WeaponInfo[secID]
			local grip = secMeta and secMeta.UnsheathOffsets and secMeta.UnsheathOffsets.Left
			CreateHandMotor(character, secWeapon, "Left Arm", grip)
		end
	end
end

function Handlers.DetachWeapon(character, data)
	local weaponName = data.WeaponModelName
	local stance = data.Stance or "Single"
	local weaponID = data.WeaponID or character:GetAttribute(data.Slot .. "WeaponID")
	local meta = WeaponInfo[weaponID]

	local primaryWeapon = character:FindFirstChild(weaponName)

	if primaryWeapon then
		local side = "Right"

		if data.Slot == "Secondary" then
			local mainID = character:GetAttribute("PrimaryWeaponID")
			local mainMeta = WeaponInfo[mainID]
			if mainMeta and mainMeta.SheathType == "Side" then
				side = "Left"
			end
		end

		local offset = meta and meta.SheathOffsets and (meta.SheathOffsets[side] or meta.SheathOffsets.Default)
		CreateSheathWeld(character, primaryWeapon, side, offset)
	end

	if stance == "Dual" then
		local offhandName = weaponName .. "_Offhand"
		local offhandWeapon = character:FindFirstChild(offhandName)
		print(offhandName, offhandWeapon)
		if offhandWeapon then
			offhandWeapon:Destroy()
		end

	elseif stance == "Cross" then
		local secID = character:GetAttribute("SecondaryWeaponID")
		local secWeapon = nil

		for _, child in pairs(character:GetChildren()) do
			if child:IsA("Model") and child:GetAttribute("ID") == secID and child ~= primaryWeapon then
				secWeapon = child
				break
			end
		end

		if secWeapon then
			local secMeta = WeaponInfo[secID]
			local offset = secMeta and secMeta.SheathOffsets and secMeta.SheathOffsets.Left
			CreateSheathWeld(character, secWeapon, "Left", offset)
		end
	end
end

function WeaponFX.Play(target: Instance, data: any)
	if not target or not data or not data.Type then return end

	local handler = Handlers[data.Type]
	if handler then
		handler(target, data)
	end
end

return WeaponFX
