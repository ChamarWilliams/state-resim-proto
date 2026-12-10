--!strict
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ServerStorage: any = nil
local ServerScriptService: any = nil

if RunService:IsServer() then
	ServerStorage = game:GetService("ServerStorage")
	ServerScriptService = game:GetService("ServerScriptService")
end

local ArmorData = require(ReplicatedStorage.Shared.metaData.data.armors)

local ArmorManager = {}

local ARMOR_ATTRIBUTE = "EquippedArmor"

local SLOT_MAP = {
	LeftLeg = "Left Leg",
	LeftArm = "Left Arm",
	Chest = "Torso",
	RightArm = "Right Arm",
	RightLeg = "Right Leg",
	Helmet = "Head",
}

local function getArmorAssets(options: any?)
	if options and options.ArmorAssets then
		return options.ArmorAssets
	end

	if RunService:IsServer() and ServerStorage then
		return ServerStorage.Assets.Armors
	end

	return ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Armors")
end

local function getArmorModel(armorId: string, visual: string?, options: any?)
	local armorDef = ArmorData.Definitions[armorId]
	if not armorDef then
		return nil, nil
	end

	local armorAssets = getArmorAssets(options)
	return armorAssets:FindFirstChild(visual or armorDef.Model), armorDef
end

local function weldModelToBodyPart(model: Instance, bodyPart: BasePart)
	local middle = model:FindFirstChild("Middle", true)
	if not middle or not middle:IsA("BasePart") then
		return
	end

	for _, descendant in ipairs(model:GetDescendants()) do
		if descendant:IsA("BasePart") then
			descendant.Anchored = false
			descendant.CanCollide = false
			descendant.CanQuery = false
			descendant.CanTouch = false

			if descendant ~= middle then
				local weld = Instance.new("WeldConstraint")
				weld.Part0 = middle
				weld.Part1 = descendant
				weld.Parent = middle
			end
		end
	end

	model:SetAttribute(ARMOR_ATTRIBUTE, true)
	middle.CFrame = bodyPart.CFrame

	local weldToChar = Instance.new("WeldConstraint")
	weldToChar.Part0 = bodyPart
	weldToChar.Part1 = middle
	weldToChar.Parent = bodyPart
end

local function cloneClothing(armorModel: Instance, character: Model)
	for _, assetName in ipairs({"Shirt", "Pants", "ShirtGraphic"}) do
		local asset = armorModel:FindFirstChild(assetName)
		if asset then
			local clone = asset:Clone()
			clone:SetAttribute(ARMOR_ATTRIBUTE, true)
			clone.Parent = character
		end
	end
end

function ArmorManager.BuildEquipmentForArmor(armorId: string, baseEquipment: any?): any?
	local armorDef = ArmorData.Definitions[armorId]
	if not armorDef then
		return nil
	end

	local equipmentTable = baseEquipment or {}
	equipmentTable.Armor = equipmentTable.Armor or {}
	equipmentTable.Armor.ID = armorId
	equipmentTable.Armor.Name = armorDef.Name
	equipmentTable.Armor.Stats = armorDef.Stats
	equipmentTable.Armor.Visual = armorDef.Model
	equipmentTable.Slots = equipmentTable.Slots or {}

	for _, slot in ipairs(armorDef.Slots or {}) do
		if armorDef.Type ~= "FullSet" or slot == "Chest" then
			if not equipmentTable.Slots[slot] or not equipmentTable.Slots[slot].ID or equipmentTable.Slots[slot].ID == "None" then
				equipmentTable.Slots[slot] = {
					ID = armorId,
					Name = armorDef.Name,
					Visual = armorDef.Model,
				}
			end
		end
	end

	return equipmentTable
end

function ArmorManager.GetEquippedStats(equipmentTable: any): {[string]: number}
	local stats: {[string]: number} = {}
	if not equipmentTable then
		return stats
	end

	local armorId = equipmentTable.Armor and equipmentTable.Armor.ID
	local armorDef = armorId and ArmorData.Definitions[armorId]
	if armorDef and armorDef.Stats then
		for stat, value in pairs(armorDef.Stats) do
			stats[stat] = (stats[stat] or 0) + value
		end
	end

	for _, slotData in pairs(equipmentTable.Slots or {}) do
		local slotDef = slotData.ID and ArmorData.Definitions[slotData.ID]
		if slotDef and slotDef.Stats and slotData.ID ~= armorId then
			for stat, value in pairs(slotDef.Stats) do
				stats[stat] = (stats[stat] or 0) + value
			end
		end
	end

	return stats
end

function ArmorManager.ClearArmor(character: Model, options: any?)
	local clearAllBodyAttachments = if options and options.ClearAllBodyAttachments ~= nil then options.ClearAllBodyAttachments else RunService:IsServer()

	for _, partName in ipairs({"Left Leg", "Left Arm", "Torso", "Right Arm", "Right Leg", "Head"}) do
		local part = character:FindFirstChild(partName)
		if part then
			for _, child in ipairs(part:GetChildren()) do
				local isArmor = child:GetAttribute(ARMOR_ATTRIBUTE) == true
				local canClear = child:IsA("Model") or child:IsA("Accessory")
				if canClear and not child:GetAttribute("WeaponSlot") and (isArmor or clearAllBodyAttachments) then
					child:Destroy()
				end
			end
		end
	end

	for _, child in ipairs(character:GetChildren()) do
		if child:IsA("Shirt") or child:IsA("Pants") or child:IsA("ShirtGraphic") then
			if child:GetAttribute(ARMOR_ATTRIBUTE) == true or clearAllBodyAttachments then
				child:Destroy()
			end
		end
	end
end

function ArmorManager.EquipCharacterArmor(equipmentTable: any, character: Model, options: any?)
	if not equipmentTable then
		return
	end

	for equipSlot, bodyPartName in pairs(SLOT_MAP) do
		local slotData = equipmentTable.Slots and equipmentTable.Slots[equipSlot]
		if slotData and slotData.ID and slotData.ID ~= "None" then
			local armorModel = getArmorModel(slotData.ID, slotData.Visual, options)
			local modularPart = armorModel and armorModel:FindFirstChild(bodyPartName)
			local bodyPart = character:FindFirstChild(bodyPartName)

			if modularPart and bodyPart and bodyPart:IsA("BasePart") then
				local clone = modularPart:Clone()
				clone.Parent = bodyPart
				weldModelToBodyPart(clone, bodyPart)
			end
		end
	end

	local armorId = equipmentTable.Armor and equipmentTable.Armor.ID
	if armorId then
		local armorModel = getArmorModel(armorId, equipmentTable.Armor.Visual, options)
		if armorModel then
			cloneClothing(armorModel, character)
		end
	end
end

function ArmorManager.EquipArmor(equipmentTable: any, character: Model, options: any?)
	ArmorManager.ClearArmor(character, options)
	ArmorManager.EquipCharacterArmor(equipmentTable, character, options)
end

function ArmorManager.EquipArmorId(character: Model, armorId: string, options: any?)
	local equipmentTable = ArmorManager.BuildEquipmentForArmor(armorId)
	if not equipmentTable then
		return false
	end

	ArmorManager.EquipArmor(equipmentTable, character, options)
	return true
end

function ArmorManager.EquipArmorForPlayer(player: Player, armorId: string): boolean
	if not RunService:IsServer() or not ServerScriptService then
		return false
	end

	local dataService = require(ServerScriptService.Server.services.data.data)
	local statsService = require(ServerScriptService.Server.services.stats.stats)
	local charData = dataService:GetActiveCharacterData(player)
	if not charData then
		return false
	end

	local equipmentTable = ArmorManager.BuildEquipmentForArmor(armorId, charData.Equipment)
	if not equipmentTable then
		return false
	end

	charData.Equipment = equipmentTable

	local character = player.Character
	if character then
		ArmorManager.EquipArmor(equipmentTable, character, {ClearAllBodyAttachments = true})
	end

	local statResolver = require(ReplicatedStorage.Shared.stats.statResolver)
	local baseStats = statResolver.NormalizeStats(charData.PlayerStatsBase)
	local categories = statResolver.BuildCategories(charData)
	charData.PlayerStats = statsService.ApplySnapshot(player, baseStats, categories)

	return true
end

return ArmorManager
