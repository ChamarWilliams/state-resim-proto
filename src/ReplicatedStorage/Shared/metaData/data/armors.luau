local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Armors = {}
Armors.DEBUG = false

local function debugPrint(...)
	if Armors.DEBUG then
		print(...)
	end
end

local function ToId(name)
	local parts = {}
	for word in string.gmatch(name, "[%w_]+") do
		local lower = string.lower(word)
		table.insert(parts, string.upper(string.sub(lower, 1, 1)) .. string.sub(lower, 2))
	end
	return table.concat(parts, "")
end

local function GetBool(folder, name, default)
	local obj = folder:FindFirstChild(name)
	if obj and obj:IsA("BoolValue") then
		return obj.Value
	end
	return default
end

local function GetRarity(folder)
	local rarityNames = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic" }

	for _, rarityName in ipairs(rarityNames) do
		local obj = folder:FindFirstChild(rarityName)
		if obj and obj:IsA("BoolValue") and obj.Value == true then
			return rarityName
		end
	end

	local rarityValue = folder:FindFirstChild("Rarity")
	if rarityValue and rarityValue:IsA("StringValue") and rarityValue.Value ~= "" then
		return rarityValue.Value
	end

	return "Common"
end

local function ReadStats(folder)
	local stats = {}
	local statsFolder = folder:FindFirstChild("Stats")
	if not statsFolder then
		return stats
	end

	for _, obj in ipairs(statsFolder:GetChildren()) do
		if obj:IsA("NumberValue") or obj:IsA("IntValue") then
			stats[obj.Name] = obj.Value
		end
	end

	return stats
end

local function ReadSlots(folder)
	local slots = {}
	local slotsFolder = folder:FindFirstChild("Slots")
	if not slotsFolder then
		return slots
	end

	for _, obj in ipairs(slotsFolder:GetChildren()) do
		if obj:IsA("BoolValue") and obj.Value == true then
			table.insert(slots, obj.Name)
		elseif obj:IsA("StringValue") and obj.Value ~= "" then
			table.insert(slots, obj.Value)
		end
	end

	return slots
end

local function CountDefinitions()
	local count = 0
	for _ in pairs(Armors.Definitions) do
		count += 1
	end
	return count
end

function Armors.BuildDefinitionFromFolder(folder)
	local armorType = "Full"
	local typeObj = folder:FindFirstChild("Type")
	if typeObj then
		if typeObj:IsA("StringValue") and typeObj.Value ~= "" then
			armorType = typeObj.Value
		elseif typeObj:IsA("BoolValue") then
			armorType = typeObj.Name
		end
	end

	local modelName = folder.Name
	local modelObj = folder:FindFirstChild("Model")
	if modelObj and modelObj:IsA("StringValue") and modelObj.Value ~= "" then
		modelName = modelObj.Value
	end

	return {
		ID = ToId(folder.Name),
		Type = armorType,
		Name = folder.Name,
		Rarity = GetRarity(folder),
		Slots = ReadSlots(folder),
		Stats = ReadStats(folder),
		Model = modelName,
		IsStarter = GetBool(folder, "IsStarter", false),
		Hair = GetBool(folder, "Hair", true),
	}
end

function Armors.BuildDefinitionsFromRoot(rootFolder)
	local definitions = {}

	for _, child in ipairs(rootFolder:GetChildren()) do
		if child:IsA("Folder") or child:IsA("Model") then
			local def = Armors.BuildDefinitionFromFolder(child)
			definitions[def.ID] = def
		end
	end
	
	return definitions
end

Armors.Definitions = {
	--[[Asserter = {
		Type = "Full",
		Name = "Asserter Outfit",
		Rarity = "Common",
		Slots = {"Chest", "Helmet", "LeftArm", "RightArm", "LeftLeg", "RightLeg"},
		Stats = {ColdResistance = 0.15, ForceCapacity = 0.1, ForceRegeneration = 0.5, Health = 50, HeatResistance = -0.1, Regeneration = 0.5, Speed = 0.1},
		Model = "Asserter",
		IsStarter = true,
		Hair = true,
	},]]
	StrongestMandalorian = {
		Type = "Modular",
		Name = "Strongest Mandalorian Armor",
		Rarity = "Legendary",
		Slots = {"Chest", "Helmet", "LeftArm", "RightArm", "LeftLeg", "RightLeg"},
		Stats = {ColdResistance = 0.3, ForceCapacity = 2.0, ForceRegeneration = 2.5, Health = 200, HeatResistance = 0.4, Regeneration = 1.5, Speed = 0.5},
		Model = "StrongestMandalorian",
		Hair = false,
		IsStarter = false,
	},
	Mando1 = {
		Type = "Modular",
		Name = "Mandalorian Armor I",
		Rarity = "Epic",
		Slots = {"Chest", "Helmet", "LeftArm", "RightArm", "LeftLeg", "RightLeg"},
		Stats = {ColdResistance = 0.22, ForceCapacity = 1.25, ForceRegeneration = 1.2, Health = 130, HeatResistance = 0.18, Regeneration = 0.7, Speed = 0.14},
		Model = "Mando1",
		Hair = false,
		IsStarter = false,
	},
	Mando2 = {
		Type = "Modular",
		Name = "Mandalorian Armor II",
		Rarity = "Rare",
		Slots = {"Chest", "Helmet", "LeftArm", "RightArm", "LeftLeg", "RightLeg"},
		Stats = {ColdResistance = 0.18, ForceCapacity = 0.8, ForceRegeneration = 0.9, Health = 95, HeatResistance = 0.12, Regeneration = 0.5, Speed = 0.12},
		Model = "Mando2",
		Hair = false,
		IsStarter = false,
	},
	SombreroHunter = {
		Type = "Modular",
		Name = "Sombrero Hunter",
		Rarity = "Rare",
		Slots = {"Chest", "Helmet", "LeftArm", "RightArm", "LeftLeg", "RightLeg"},
		Stats = {ColdResistance = 0.18, ForceCapacity = 0.8, ForceRegeneration = 0.9, Health = 95, HeatResistance = 0.12, Regeneration = 0.5, Speed = 0.12},
		Model = "SombreroHunter",
		Hair = false,
		IsStarter = false,
	},
	Grandmaster = {
		Type = "Modular",
		Name = "Grand master",
		Rarity = "Rare",
		Slots = {"Chest", "Helmet", "LeftArm", "RightArm", "LeftLeg", "RightLeg"},
		Stats = {ColdResistance = 0.18, ForceCapacity = 0.8, ForceRegeneration = 0.9, Health = 95, HeatResistance = 0.12, Regeneration = 0.5, Speed = 0.12},
		Model = "Grandmaster",
		Hair = true,
		IsStarter = false,
	},
}

function Armors.FillDefinitionsFromFolder(rootFolder)
	local built = Armors.BuildDefinitionsFromRoot(rootFolder)
	for id, def in pairs(built) do
		Armors.Definitions[id] = def
	end
	return Armors.Definitions
end

function Armors.ReplaceDefinitionsFromFolder(rootFolder)
	Armors.Definitions = Armors.BuildDefinitionsFromRoot(rootFolder)
	return Armors.Definitions
end

function Armors.GetRandomStarterArmor()
	local starterList = {}
	for id, data in pairs(Armors.Definitions) do
		if data.IsStarter then
			table.insert(starterList, id)
		end
	end
	if #starterList == 0 then return nil end
	return starterList[math.random(1, #starterList)]
end

function Armors.GetStarterArmor()
	local starterList = {}
	for id, data in pairs(Armors.Definitions) do
		if data.IsStarter then
			table.insert(starterList, id)
		end
	end
	
	debugPrint(starterList)
	return starterList
end

local function TryAutoLoad()
	local autoRoot = ReplicatedStorage:FindFirstChild("Assets")
	if not autoRoot then
		warn("[Armors] ServerStorage.Assets not found.")
		return
	end

	local armorRoot = autoRoot:FindFirstChild("Armors")
	if not armorRoot or not armorRoot:IsA("Folder") then
		warn("[Armors] ServerStorage.Assets.Armors not found.")
		return
	end

	debugPrint("[Armors] Auto-loading generated definitions from:", armorRoot:GetFullName())
	Armors.FillDefinitionsFromFolder(armorRoot)
	debugPrint("[Armors] Total definitions after auto-load:", CountDefinitions())
end

TryAutoLoad()

return Armors
