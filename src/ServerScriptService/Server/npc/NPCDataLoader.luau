--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local RunService = game:GetService("RunService")

local MetaPackage = require(ReplicatedStorage.Shared.metaData.metaData)
local MetaData = MetaPackage.Metadata
local ArmorManager = require(ReplicatedStorage.Shared.metaData.armorData)
local WeaponManager = require(ReplicatedStorage.Shared.metaData.weaponData)
local RaceManager = require(ReplicatedStorage.Shared.metaData.raceData)

local SpeedService = require(ReplicatedStorage.Shared.speed.speed)
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local RagdollServer = require(ServerScriptService.Server.services.combat.Ragdoll)
local DamageTracker = require(ServerScriptService.Server.services.combat.DamageTracker)
local NPCSingleEquip = require(script.Parent.npcActions.equip.NPCSingleEquip)

local NPCTemplate = require(script.Parent.NPCTemplate)
local NPCDataUtil = require(script.Parent.NPCDataUtil)

local NPCDataLoader = {}

local function stepYield()
	RunService.Heartbeat:Wait()
end

local function destroyIfExists(inst: Instance?)
	if inst and inst.Parent then
		inst:Destroy()
	end
end

local function sanitizeStatTable(src: { [string]: number }): { [string]: number }
	local newStats: { [string]: number } = {}

	for k, v in pairs(src) do
		local cleanKey = k
		if k == "MaxHealth" or k == "Health" then
			cleanKey = "Health"
		elseif k == "ForceCapacity" or k == "Force" then
			cleanKey = "Force"
		elseif k == "MaxPosture" or k == "Posture" then
			cleanKey = "Posture"
		elseif k == "MaxHunger" or k == "Hunger" then
			cleanKey = "Hunger"
		elseif k == "MaxDashCount" or k == "DashCount" then
			cleanKey = "DashCount"
		elseif k == "ForceRegeneration"
			or k == "Speed"
			or k == "Regeneration"
			or k == "DashRegenRate"
			or k == "ColdResistance"
			or k == "HeatResistance" then
			cleanKey = k
		end

		newStats[cleanKey] = v
	end

	return newStats
end



local function PickOne(list)
	if not list or #list == 0 then
		return nil
	end
	return list[math.random(1, #list)]
end

local function StringContainsAny(str: string, fragments: {string}): boolean
	local lower = string.lower(str)
	for _, fragment in ipairs(fragments) do
		if string.find(lower, string.lower(fragment), 1, true) then
			return true
		end
	end
	return false
end

local function CollectArmorIdsByNameFragments(fragments: {string}): {string}
	local out = {}
	
	for armorId, def in pairs(MetaData.Armors.Definitions) do
		local armorName = def.Name or armorId
		if StringContainsAny(armorName, fragments) then
			table.insert(out, armorId)
		end
	end
	return out
end

local function PickRandomArmorByNameFragments(fragments: {string})
	local candidates = CollectArmorIdsByNameFragments(fragments)
	local pickedId = PickOne(candidates)

	if not pickedId then
		return nil, nil
	end
	return pickedId, MetaData.Armors.Definitions[pickedId]
end

local function PickRaceByNames(raceNames: {string})
	local candidates = {}

	for _, raceName in ipairs(raceNames) do
		local raceInfo = MetaData.Races.NameIndex[raceName]
		if raceInfo then
			table.insert(candidates, raceInfo)
		end
	end

	return PickOne(candidates)
end

local function ApplyRandomizationRules(charData, randomize)
	if not randomize then
		return
	end

	if randomize.RaceNames and (not charData.Race or charData.Race.ID == 0) then
		local pickedRace = PickRaceByNames(randomize.RaceNames)
		if pickedRace then
			charData.Race.ID = pickedRace.ID
			charData.Race.Name = pickedRace.Name
		end
	end

	if randomize.ArmorNameIncludes then
		local armorId, armorDef = PickRandomArmorByNameFragments(randomize.ArmorNameIncludes)
		if armorId and armorDef then
			charData.Equipment.Armor.ID = armorId
			charData.Equipment.Armor.Name = armorDef.Name
			charData.Equipment.Armor.Stats = armorDef.Stats or {}

			for _, equipSlot in ipairs(armorDef.Slots or {}) do
				if charData.Equipment.Slots[equipSlot] then
					charData.Equipment.Slots[equipSlot].ID = armorId
					charData.Equipment.Slots[equipSlot].Name = armorDef.Name
					charData.Equipment.Slots[equipSlot].Visual = armorDef.Model
				end
			end
		end
	end

	if randomize.SaberForms and charData.Cosmetics then
		local pickedForm = PickOne(randomize.SaberForms)
		if pickedForm then
			charData.Cosmetics.SaberForm = pickedForm
		end
	end

	if randomize.SaberColors and charData.Cosmetics then
		local pickedColor = PickOne(randomize.SaberColors)
		if pickedColor and MetaData.Sabercolor and MetaData.Sabercolor.SetSaberColorData then
			MetaData.Sabercolor.SetSaberColorData(charData, pickedColor)
		end
	end
end

local function buildRawNPCData(presetData: {[string]: any}?, customOverrides: {[string]: any}?)
	local raw = NPCDataUtil.DeepClone(NPCTemplate)

	local overrides = nil
	local randomize = nil

	if presetData and presetData.Overrides then
		overrides = presetData.Overrides
		randomize = presetData.Randomize
	else
		overrides = presetData
	end

	if overrides then
		raw = NPCDataUtil.DeepMerge(raw, overrides)
	end

	if customOverrides then
		raw = NPCDataUtil.DeepMerge(raw, customOverrides)
	end

	local charData = raw

	local gender = charData.Info.Gender
	if gender == nil or gender == "" then
		gender = math.random() < 0.5 and "Male" or "Female"
		charData.Info.Gender = gender
	end

	if charData.Info.Name == nil or charData.Info.Name == "" then
		charData.Info.Name = MetaData.Names.GetName(gender)
	end

	if charData.Info.Surname == nil or charData.Info.Surname == "" then
		charData.Info.Surname = MetaData.Names.GetSurname()
	end

	if randomize then
		ApplyRandomizationRules(charData, randomize)
	end

	if not charData.Race or not charData.Race.ID or charData.Race.ID == 0 then
		local randomRace = MetaData.Races.GetRandomRaceByRarity()
		charData.Race = charData.Race or {}
		charData.Race.ID = randomRace.ID
		charData.Race.Name = randomRace.Name
	end

	if not charData.Equipment 
		or not charData.Equipment.Armor 
		or not charData.Equipment.Armor.ID 
		or charData.Equipment.Armor.ID == 0 
	then
		local randomArmorID = MetaData.Armors.GetRandomStarterArmor()
		local armorDef = MetaData.Armors.Definitions[randomArmorID]

		if randomArmorID and armorDef then
			charData.Equipment.Armor = charData.Equipment.Armor or {}
			charData.Equipment.Armor.ID = randomArmorID
			charData.Equipment.Armor.Name = armorDef.Name
			charData.Equipment.Armor.Stats = armorDef.Stats or {}

			charData.Equipment.Slots = charData.Equipment.Slots or {}
			for _, equipSlot in ipairs(armorDef.Slots or {}) do
				charData.Equipment.Slots[equipSlot] = charData.Equipment.Slots[equipSlot] or {}
				charData.Equipment.Slots[equipSlot].ID = randomArmorID
				charData.Equipment.Slots[equipSlot].Name = armorDef.Name
				charData.Equipment.Slots[equipSlot].Visual = armorDef.Model
			end
		end
	end

	if not charData.Cosmetics or not charData.Cosmetics.SaberForm or charData.Cosmetics.SaberForm == "" then
		charData.Cosmetics = charData.Cosmetics or {}
		charData.Cosmetics.SaberForm = "Vanguard"
	end

	if not charData.Cosmetics 
		or not charData.Cosmetics.SaberColor 
		or not charData.Cosmetics.SaberColor.Color 
		or charData.Cosmetics.SaberColor.Color == "" 
	then
		if MetaData.SaberColor and MetaData.SaberColor.SetSaberColorData then
			MetaData.SaberColor.SetSaberColorData(charData, "Blue")
		end
	end

	return raw
end

local function setCharacterResourceAttributes(character: Model, resources: {[string]: number})
	for statName, value in pairs(resources) do
		character:SetAttribute(statName, value)
	end
end

local function applyInfo(character: Model, info: {[string]: any})
	for key, value in pairs(info) do
		if key ~= "LastPosition" then
			character:SetAttribute(key, value)
		end
	end

	if info.LastPosition then
		character:SetAttribute("LastPosX", info.LastPosition.X)
		character:SetAttribute("LastPosY", info.LastPosition.Y)
		character:SetAttribute("LastPosZ", info.LastPosition.Z)
	end
end

local function applyRace(character: Model, raceData: {[string]: any}, npcData: {[string]: any})
	character:SetAttribute("RaceID", raceData.ID)
	character:SetAttribute("RaceName", raceData.Name)
	character:SetAttribute("RaceVariant", raceData.Variant)
	character:SetAttribute("SelectedSkinColor", raceData.SelectedSkinColor)
	character:SetAttribute("SelectedHairColor", raceData.SelectedHairColor)

	if raceData.Face then
		for key, value in pairs(raceData.Face) do
			character:SetAttribute("Face_" .. key, value)
		end
	end
	
	RaceManager.EquipNPCRace(character, npcData)
end

local function applyCosmetics(character: Model, cosmetics: {[string]: any})
	if cosmetics.SaberForm then
		character:SetAttribute("CurrentForm", cosmetics.SaberForm)
		character:SetAttribute("SaberForm", cosmetics.SaberForm)
	end

	if cosmetics.SaberColor then
		local saberColor = cosmetics.SaberColor
		if saberColor.Color then
			character:SetAttribute("SaberColor", saberColor.Color)
		end

		if saberColor.HSV then
			character:SetAttribute("SaberHue", saberColor.HSV.Hue)
			character:SetAttribute("SaberSaturation", saberColor.HSV.Saturation)
			character:SetAttribute("SaberSaturation2", saberColor.HSV.Saturation2)
		end
	end
end

local function applyWeapons(character: Model, weaponsData: {[string]: any})
	WeaponManager.ClearWeapons(character)
	stepYield()

	if weaponsData then
		WeaponManager.LoadAllWeapons(weaponsData, character, { PreserveSavedEquipped = true })
	end

	local activeStance = weaponsData and weaponsData.ActiveStance or "Single"
	character:SetAttribute("ActiveStance", activeStance)

	if weaponsData and weaponsData.Primary then
		character:SetAttribute("PrimaryWeaponID", weaponsData.Primary.ID)
		character:SetAttribute("PrimaryWeaponName", weaponsData.Primary.Name)
	end

	if weaponsData and weaponsData.Secondary then
		character:SetAttribute("SecondaryWeaponID", weaponsData.Secondary.ID)
		character:SetAttribute("SecondaryWeaponName", weaponsData.Secondary.Name)
	end

	local equippedId = nil
	if weaponsData then
		if weaponsData.Primary and weaponsData.Primary.Equipped and weaponsData.Primary.ID ~= "nil" then
			equippedId = weaponsData.Primary.ID
		elseif weaponsData.Secondary and weaponsData.Secondary.Equipped and weaponsData.Secondary.ID ~= "nil" then
			equippedId = weaponsData.Secondary.ID
		end
	end

	character:SetAttribute("EquippedWeaponID", equippedId or "None")
end

local function applyEquipment(character: Model, equipmentData: {[string]: any})
	if equipmentData then
		ArmorManager.EquipArmor(equipmentData, character)
	end
end

local function applyReputation(character: Model, repData: {[string]: any})
	for key, value in pairs(repData) do
		character:SetAttribute("Rep_" .. key, value)
	end
end

local function applyAtonement(character: Model, atonementData: {[string]: any})
	character:SetAttribute("Morality", atonementData.Morality or 0)
	character:SetAttribute("AtonementState", atonementData.State or "Neutral")
end

function NPCDataLoader.BuildData(presetOverrides: {[string]: any}?): {[string]: any}
	return buildRawNPCData(presetOverrides)
end

function NPCDataLoader.Apply(npc, presetOverrides: {[string]: any}?)
	local character = npc.Model
	if not character or not character.Parent then
		return false, "Character missing"
	end

	local ok, err = pcall(function()
		local rawData = buildRawNPCData(presetOverrides)

		npc.Data = rawData
		npc.Runtime = npc.Runtime or {}
		npc.Runtime.DataLoaded = false

		character:SetAttribute("DataLoaded", false)

		SpeedService:ClearAllModifiers(character)
		StateManager:ClearAllStates(character)

		stepYield()
		
		local info = rawData.Info
		local race = rawData.Race
		local classData = rawData.Class
		local playerStatsBase = sanitizeStatTable(rawData.PlayerStatsBase)
		local resources = rawData.Resources
		local cosmetics = rawData.Cosmetics
		local weaponsData = rawData.Weapons
		local equipmentData = rawData.Equipment
		local repData = rawData.Reputation
		local atonementData = rawData.Atonement

		applyInfo(character, info)
		applyCosmetics(character, cosmetics)
		applyEquipment(character, equipmentData)
		--applyReputation(character, repData)
		--applyAtonement(character, atonementData)
		applyWeapons(character, weaponsData)
		applyRace(character, race, rawData)

		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if not humanoid then
			error("NPC humanoid missing")
		end

		RagdollServer:Init(character)
		DamageTracker:BindCharacter(character)

		humanoid.Died:Connect(function()
			pcall(function()
				NPCSingleEquip.RequestDeIgnite(npc)
			end)
			SpeedService:ClearAllModifiers(character)
			StateManager:ClearAllStates(character)
			character:SetAttribute("Dead", true)
			character:SetAttribute("NPCDead", true)
			StateManager:AddState(character, "Dead", true, {
				Public = true,
				ReplicateToClient = true,
			})
		end)

		humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		local root = character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			pcall(function()
				root:SetNetworkOwner(nil)
			end)
		end

		local animator = humanoid:FindFirstChildOfClass("Animator")
		if animator then
			animator:Destroy()
		end

		stepYield()

		local maxHealth = character:GetAttribute("HealthMax") or 100
		local currentHealth = character:GetAttribute("Health") or maxHealth

		humanoid.MaxHealth = maxHealth
		humanoid.Health = currentHealth

		local baseSpeed = character:GetAttribute("Speed") or 16
		local baseStatSpeed = baseSpeed / 16
		SpeedService:AddModifier(character, "BaseStats", "Mult", baseStatSpeed, 0)

		humanoid.HealthChanged:Connect(function(newHealth)
			local currentStat = character:GetAttribute("Health") or humanoid.MaxHealth
			if newHealth < currentStat then
				character:SetAttribute("Health", newHealth)
				if npc.Data and npc.Data.Resources then
					npc.Data.Resources.Health = newHealth
				end
			end
		end)

		npc.Runtime.DataLoaded = true
		character:SetAttribute("DataLoaded", true)
	end)

	if not ok then
		warn("[NPCDataLoader] Failed for", character.Name, err)
		if character and character.Parent then
			character:SetAttribute("DataLoaded", false)
		end
		if npc then
			npc.Runtime = npc.Runtime or {}
			npc.Runtime.DataLoaded = false
		end
		return false, err
	end

	return true
end

return NPCDataLoader
