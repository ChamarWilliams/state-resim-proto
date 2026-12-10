--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ServerStorage
if RunService:IsServer() then
	ServerStorage = game:GetService("ServerStorage")
end

local WeaponInfo = require(ReplicatedStorage.Shared.metaData.data.weapons)

local WeaponData = {}

function WeaponData.SetEquippedWeaponAttributes(weaponsTable, Character, preserveSavedEquipped: boolean?)
	if not Character or not weaponsTable then return end

	local equippedSlotType = "None"
	local equippedID = "None"
	
	if preserveSavedEquipped then
		if weaponsTable.Primary and weaponsTable.Primary.Equipped then
			equippedSlotType = "Primary"
			equippedID = weaponsTable.Primary.ID
		elseif weaponsTable.Secondary and weaponsTable.Secondary.Equipped then
			equippedSlotType = "Secondary"
			equippedID = weaponsTable.Secondary.ID
		end
	end

	Character:SetAttribute("EquippedWeaponSlot", equippedSlotType)
	Character:SetAttribute("EquippedWeaponID", equippedID)
	
	local primaryID = (weaponsTable.Primary and weaponsTable.Primary.ID) or "None"
	local secondaryID = (weaponsTable.Secondary and weaponsTable.Secondary.ID) or "None"
	
	Character:SetAttribute("PrimaryWeaponID", primaryID)
	Character:SetAttribute("SecondaryWeaponID", secondaryID)
	
	if weaponsTable.ActiveStance then
		Character:SetAttribute("ActiveStance", weaponsTable.ActiveStance)
	end
end

function WeaponData.AddWeaponToSlot(weaponsTable, slotType, _unusedSlotIndex, weaponID, _unusedEquipped, position)
	if slotType ~= "Primary" and slotType ~= "Secondary" then return end
	
	local meta = WeaponInfo[weaponID]
	local weaponName = meta and meta.Name or "None"
	
	local defaultPosition = "Right"
	if slotType == "Secondary" then defaultPosition = "Left" end

	weaponsTable[slotType] = {
		ID = weaponID,
		Name = weaponName,
		Position = position or defaultPosition,
		Equipped = false
	}
end

local function SpawnModel(Character, ModelName, Suffix, Position, WeaponMeta)
	if not ServerStorage then return end
	
	local Torso = Character:FindFirstChild("Torso") or Character:FindFirstChild("UpperTorso")
	if not Torso then return end

	local sourceModel = ServerStorage.Assets.Weapons:FindFirstChild(ModelName)
	if not sourceModel then 
		warn("Weapon Model not found:", ModelName)
		return 
	end
	
	local NewWeapon = sourceModel:Clone()
	if Suffix then 
		NewWeapon.Name = NewWeapon.Name .. Suffix 
	end
	
	NewWeapon.Parent = Torso
	NewWeapon:SetAttribute("Position", tostring(Position))
	NewWeapon:SetAttribute("ID", WeaponMeta.ID)

	local finalOffset = WeaponMeta.SheathOffsets and WeaponMeta.SheathOffsets.Right or CFrame.new(0.6, 0, 0)
	local posString = tostring(Position or "Right"):lower()

	if WeaponMeta.SheathOffsets then
		if posString:find("left") and WeaponMeta.SheathOffsets.Left then
			finalOffset = WeaponMeta.SheathOffsets.Left
		elseif posString:find("right") and WeaponMeta.SheathOffsets.Right then
			finalOffset = WeaponMeta.SheathOffsets.Right
		elseif posString:find("back") and WeaponMeta.SheathOffsets.Default then
			finalOffset = WeaponMeta.SheathOffsets.Default
		end
	end
	
	if NewWeapon:FindFirstChild("WeaponAttach") then
		NewWeapon.WeaponAttach.CFrame = Torso.CFrame * finalOffset
		
		local weldName = NewWeapon.Name .. "Weld"
		for _, v in pairs(Torso:GetChildren()) do
			if v:IsA("WeldConstraint") and v.Name == weldName then v:Destroy() end
		end

		local NewWeld = Instance.new("WeldConstraint")
		NewWeld.Name = weldName
		NewWeld.Parent = Torso
		NewWeld.Part0 = Torso
		NewWeld.Part1 = NewWeapon.WeaponAttach
		NewWeld:SetAttribute("Position", tostring(Position))
	else
		NewWeapon:Destroy()
	end
end

function WeaponData.LoadWeapon(WeaponID, Position, Character, Stance)
	if not ServerStorage then return end

	local WeaponMeta = WeaponInfo[WeaponID]
	if not WeaponMeta or not Character then return end
	
	SpawnModel(Character, WeaponMeta.Name, nil, Position, WeaponMeta)

	local supportsDual = WeaponMeta.AllowedStances and table.find(WeaponMeta.AllowedStances, "Dual")
	local hasSpecificOffhand = WeaponMeta.OffhandName ~= nil
	
	local isDualContext = (Stance == "Dual")

	if hasSpecificOffhand or (supportsDual and isDualContext) then
		local offhandName = WeaponMeta.OffhandName or WeaponMeta.Name
		local offhandSuffix = WeaponMeta.OffhandName and "" or "_Offhand"
		
		SpawnModel(Character, offhandName, offhandSuffix, "Left", WeaponMeta)
	end
end

function WeaponData.LoadAllWeapons(weaponsTable, Character, options)
	if not ServerStorage then return end
	WeaponData.ClearWeapons(Character)

	local currentStance = weaponsTable.ActiveStance or "Single"

	for _, slotKey in ipairs({"Primary", "Secondary"}) do
		local slotData = weaponsTable[slotKey]
		if slotData and slotData.ID and slotData.ID ~= "None" then
			WeaponData.LoadWeapon(slotData.ID, slotData.Position, Character, currentStance)
		end
	end
	WeaponData.SetEquippedWeaponAttributes(weaponsTable, Character, options and options.PreserveSavedEquipped == true)
end

function WeaponData.ClearWeapons(Character)
	local Torso = Character and (Character:FindFirstChild("Torso") or Character:FindFirstChild("UpperTorso"))
	if not Torso then return end
	
	for _, child in pairs(Torso:GetChildren()) do
		local isWeapon = false
		for _, meta in pairs(WeaponInfo) do
			if meta.Name == child.Name or 
			   (meta.OffhandName == child.Name) or 
			   (child.Name == meta.Name .. "_Offhand") then
				isWeapon = true
				break
			end
		end
		if child:IsA("Model") and isWeapon then child:Destroy() end
	end
end

return WeaponData
