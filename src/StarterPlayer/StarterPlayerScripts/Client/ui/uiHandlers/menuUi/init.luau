--!strict
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Players = game:GetService("Players")

local CameraHelper = require(ReplicatedStorage.Modules.CameraHelper)
local Menu = require(script.Menu)
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local Armors: any = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("metaData"):WaitForChild("data"):WaitForChild("armors"))
local racesModule = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("metaData"):WaitForChild("data"):WaitForChild("races")
local racesOk, racesResult = pcall(require, racesModule)
local Races: any = racesOk and racesResult or {List = {}, NameIndex = {}}
if not racesOk then
	warn("[MenuUI] Failed to load race metadata on the client:", racesResult)
end

local SoundManager: any = nil
pcall(function()
	local shared = ReplicatedStorage:FindFirstChild("Shared")
	local audioFolder = shared and (shared:FindFirstChild("audio") or shared:FindFirstChild("Audio"))
	local soundModule = (audioFolder and (audioFolder:FindFirstChild("sound") or audioFolder:FindFirstChild("SoundManager")))
		or (shared and (shared:FindFirstChild("sound") or shared:FindFirstChild("SoundManager")))
		or ReplicatedStorage:FindFirstChild("sound")
		or ReplicatedStorage:FindFirstChild("SoundManager")

	if soundModule and soundModule:IsA("ModuleScript") then
		local manager = require(soundModule)
		if typeof(manager) == "table" then
			SoundManager = manager
			if typeof(SoundManager.Init) == "function" then
				SoundManager:Init()
			end
		end
	end
end)

local MenuUI: any = {}
local otherCharacterConnections: {RBXScriptConnection} = {}

local isActive = false
local introFinished = false
local serverReady = false
local debugVisible = true
local enableViewportCharacterRotation: ((ScreenGui) -> ())? = nil

local beginConnection: RBXScriptConnection? = nil
local serverListConnection: RBXScriptConnection? = nil
local serverListRefreshToken = 0
local returnMenuConnections: {[GuiButton]: {RBXScriptConnection}} = setmetatable({}, { __mode = "k" }) :: any
local returnToMenuPending = false
local menuLifecycleToken = 0
local dragConnection: RBXScriptConnection? = nil
local customizationMenu: any = nil
local customizationSectionModules: {[string]: any} = {}
local customizationSectionContext: any = nil
local customizationCharacterClone: Model? = nil
local rotationConnections: {RBXScriptConnection} = {}
local characterHiddenConnection: RBXScriptConnection? = nil
local characterHiddenRenderConnection: RBXScriptConnection? = nil
local viewportAnimationConnection: RBXScriptConnection? = nil
local customizationSoundConnections: {any} = {}
local creatorMusic: Sound? = nil

local CameraLocation = "Test"
local FADE_TIME = 1
local ROTATION_SPEED = 0.5
local CUSTOMIZATION_VIEWPORT_Y_OFFSET = 2.25
local SERVER_READY_TIMEOUT = 15

local PlayerSession = ReplicatedStorage.Remotes:WaitForChild("PlayerSession") :: RemoteEvent
local ServerDirectory = ReplicatedStorage.Remotes:WaitForChild("ServerDirectory") :: RemoteFunction
local customizationOriginalProps: {[Instance]: {[string]: any}}? = nil
local customizationDataSnapshot: any = nil
local Assets = ReplicatedStorage:WaitForChild("Assets")
local ArmorModels = Assets:WaitForChild("Armors")
local FaceAssets = Assets:WaitForChild("Faces")

local function resolveIdleAnimation(): Animation?
	local direct = ReplicatedStorage:FindFirstChild("Idle")
	if direct and direct:IsA("Animation") then
		return direct
	end

	local animations = ReplicatedStorage:FindFirstChild("Animations")
	local idle = animations and animations:FindFirstChild("Idle")
	if idle and idle:IsA("Animation") then
		return idle
	end

	local forms = animations and animations:FindFirstChild("Forms")
	local shiiCho = forms and forms:FindFirstChild("Vanguard")
	local formIdle = shiiCho and shiiCho:FindFirstChild("Idle")
	if formIdle and formIdle:IsA("Animation") then
		return formIdle
	end

	local fallback = Instance.new("Animation")
	fallback.Name = "CustomizationIdleFallback"
	fallback.AnimationId = "http://www.roblox.com/asset/?id=140274267083281"
	return fallback
end

local idleAnimation = resolveIdleAnimation()

local function clonePlainTable(value: any)
	if typeof(value) ~= "table" then
		return value
	end

	local copy = {}
	for key, child in pairs(value) do
		copy[key] = clonePlainTable(child)
	end

	return copy
end

local function setCustomizationPayload(payload: any)
	if typeof(payload) ~= "table" then
		return
	end

	if typeof(payload.CameraLocation) == "string" then
		local menuCameraParts = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("MenuCameraParts")
		if menuCameraParts:FindFirstChild(payload.CameraLocation) then
			CameraLocation = payload.CameraLocation
		end
	end

	if typeof(payload.CharacterData) == "table" then
		customizationDataSnapshot = clonePlainTable(payload.CharacterData)
	elseif typeof(payload.Info) == "table" or typeof(payload.Race) == "table" or typeof(payload.Equipment) == "table" then
		customizationDataSnapshot = clonePlainTable(payload)
	end
end

local function getServerCharacterData()
	return customizationDataSnapshot
end

local OriginsList = {
	{Name = "Order Purist", Description = "The Code is foundation. A purist of ancient teachings, you enforce balance through discipline and absolute morality."},
	{Name = "Shadow Bruiser", Description = "Peace is a lie. Trained to use rage as a kinetic engine, you shatter Order resolve with raw, overwhelming dark power."},
	{Name = "Order Sentinel", Description = "The Force is a tool, but so is technology. You blend Force sensitivity with technical mastery for pragmatic problem solving."},
	{Name = "Shadow Warrior", Description = "Honor is for the dead. A predator of the battlefield, you move with grace to conquer the strongest foes in the galaxy."},
	{Name = "Insurgent Conscript", Description = "One spark burns an Empire. A soldier by necessity, relying on resourcefulness and a stubborn refusal to give up."},
	{Name = "Imperial Trooper", Description = "Order through uniformity. Encased in white plastoid, you bring the law of the rim through Imperial firepower and logistics."}
}

local function getSavedFaceColor(face: any, key: string)
	local value = typeof(face) == "table" and face[key] or nil
	if typeof(value) == "table" or typeof(value) == "Color3" then
		return value
	end

	return nil
end

local function getRaceList()
	if typeof(Races.List) == "table" then
		return Races.List
	end

	local list = {}
	for id, race in pairs(Races) do
		if typeof(id) == "number" and typeof(race) == "table" then
			race.ID = race.ID or id
			race.Name = race.Name or race.RaceName
			table.insert(list, race)
		end
	end

	table.sort(list, function(a, b)
		return (a.ID or 0) < (b.ID or 0)
	end)

	return list
end

local function getRaceName(raceInfo: any)
	if typeof(raceInfo) ~= "table" then
		return ""
	end

	return raceInfo.Name or raceInfo.RaceName or ""
end

local function getRaceDescription(raceInfo: any)
	if typeof(raceInfo) ~= "table" then
		return ""
	end

	return raceInfo.Description or raceInfo.Desc or ""
end

local function getRaceColorList(raceInfo: any, key: string, nestedKey: string?)
	if typeof(raceInfo) ~= "table" then
		return nil
	end

	local value = raceInfo[key] or (nestedKey and raceInfo[nestedKey])
	if typeof(value) ~= "table" then
		return nil
	end

	if typeof(value[1]) == "table" and typeof(value[1].R) ~= "number" and typeof(value[1].r) ~= "number" and typeof(value[1][1]) == "table" then
		return value[1]
	end

	return value
end

local function getRaceSkinColors(raceInfo: any)
	return getRaceColorList(raceInfo, "SkinColors", "SkinColor")
end

local function getRaceHairColors(raceInfo: any)
	return getRaceColorList(raceInfo, "HairColors")
end

local function getRacePupilColors(raceInfo: any)
	return getRaceColorList(raceInfo, "PupilColors")
end

local function getRaceSocketColors(raceInfo: any)
	return getRaceColorList(raceInfo, "SocketColors")
end

local function getRaceBuffs(raceInfo: any)
	if typeof(raceInfo) ~= "table" or typeof(raceInfo.Buffs) ~= "table" then
		return {}
	end

	if typeof(raceInfo.Buffs.Buffs) == "table" then
		return raceInfo.Buffs.Buffs
	end

	return raceInfo.Buffs
end

local function formatRaceStats(raceInfo: any)
	local buffs = getRaceBuffs(raceInfo)
	local parts = {}

	for stat, value in pairs(buffs) do
		if typeof(value) == "number" then
			local sign = value > 0 and "+" or ""
			table.insert(parts, tostring(stat) .. " " .. sign .. tostring(value))
		end
	end

	table.sort(parts)
	return #parts > 0 and table.concat(parts, "  ") or "BALANCED"
end

local function getRaceCosmeticsFromInfo(raceInfo: any)
	if typeof(raceInfo) ~= "table" then
		return nil
	end

	if typeof(raceInfo.Cosmetics) == "function" then
		local ok, cosmetics = pcall(raceInfo.Cosmetics)
		if ok and typeof(cosmetics) == "table" then
			return cosmetics
		end
	elseif typeof(raceInfo.Cosmetics) == "table" then
		return raceInfo.Cosmetics
	end

	local racesFolder = Assets:FindFirstChild("Races")
	local raceFolder = racesFolder and racesFolder:FindFirstChild(getRaceName(raceInfo))
	local cosmeticsFolder = raceFolder and raceFolder:FindFirstChild("Cosmetics")
	return cosmeticsFolder and cosmeticsFolder:GetChildren() or nil
end

local function findRaceInfo(raceValue: any)
	if typeof(raceValue) == "table" and raceValue.Race then
		return raceValue.Race
	end

	if typeof(raceValue) == "table" and typeof(raceValue.Meta) == "table" then
		return raceValue.Meta
	end

	if typeof(raceValue) == "table" and typeof(raceValue.RaceInfo) == "table" then
		return raceValue.RaceInfo
	end

	if typeof(raceValue) == "table" and raceValue.ID then
		local numericId = tonumber(raceValue.ID)
		for _, race in ipairs(getRaceList()) do
			if race.ID == raceValue.ID or (numericId and race.ID == numericId) then
				return race
			end
		end
	end

	local raceName = typeof(raceValue) == "table" and (raceValue.Name or raceValue.RaceName) or raceValue
	local numericName = tonumber(raceName)
	if numericName then
		for _, race in ipairs(getRaceList()) do
			if race.ID == numericName then
				return race
			end
		end
	end

	if typeof(raceName) == "string" and Races.NameIndex then
		return Races.NameIndex[raceName]
	end

	if typeof(raceName) == "string" then
		for _, race in ipairs(getRaceList()) do
			if getRaceName(race) == raceName then
				return race
			end
		end
	end

	return nil
end

local function getCharacterRaceInfo(characterData: any?)
	if typeof(characterData) == "table" and typeof(characterData.Race) == "table" then
		local raceInfo = findRaceInfo(characterData.Race)
		if raceInfo then
			return raceInfo
		end
	end

	local raceList = getRaceList()
	if #raceList > 0 then
		return raceList[1]
	end

	return nil
end

local function getRaceItems(characterData: any?, character: Model?)
	local items = {}
	local raceInfo = getCharacterRaceInfo(characterData)
	local savedRace = typeof(characterData) == "table" and characterData.Race or nil

	if raceInfo then
		local skinColors = getRaceSkinColors(raceInfo)
		local raceName = getRaceName(raceInfo)
		local description = getRaceDescription(raceInfo)
		local stats = formatRaceStats(raceInfo)
		local savedFace = savedRace and savedRace.Face or nil
		local cosmeticVariant = savedFace and savedFace.Variant or 1

		if skinColors and #skinColors > 0 then
			for index, _skinColor in ipairs(skinColors) do
				table.insert(items, {
					Id = tostring(index),
					Name = "Variant " .. tostring(index),
					Description = description,
					Stats = stats,
					Race = raceInfo,
					Variant = index,
					Face = {
						Eyebrow = savedFace and savedFace.Eyebrow or nil,
						Mouth = savedFace and savedFace.Mouth or nil,
						Hair = savedFace and savedFace.Hair or nil,
						PupilColor = getSavedFaceColor(savedFace, "PupilColor"),
						SocketColor = getSavedFaceColor(savedFace, "SocketColor"),
						SkinColor = index,
						Variant = cosmeticVariant or 1
					}
				})
			end
		else
			table.insert(items, {
				Id = "1",
				Name = "Variant 1",
				Description = description,
				Stats = stats,
				Race = raceInfo,
				Variant = 1,
				Face = {
					Eyebrow = savedFace and savedFace.Eyebrow or nil,
					Mouth = savedFace and savedFace.Mouth or nil,
					Hair = savedFace and savedFace.Hair or nil,
					PupilColor = getSavedFaceColor(savedFace, "PupilColor"),
					SocketColor = getSavedFaceColor(savedFace, "SocketColor"),
					SkinColor = savedRace and (savedRace.SelectedSkinColor or (savedFace and savedFace.SkinColor) or savedRace.Variant) or 1,
					Variant = cosmeticVariant or 1
				}
			})
		end
	end

	return items
end

local function getRaceItemFromCharacterData(characterData: any?)
	if typeof(characterData) ~= "table" or typeof(characterData.Race) ~= "table" then
		return nil
	end

	local savedRace = characterData.Race
	local raceInfo = findRaceInfo(savedRace)
	if not raceInfo then
		return nil
	end

	local face = savedRace.Face or {}
	local skinVariant = savedRace.SelectedSkinColor or face.SkinColor or savedRace.Variant or 1
	return {
		Id = tostring(skinVariant),
		Name = savedRace.Name or getRaceName(raceInfo),
		Description = getRaceDescription(raceInfo),
		Stats = formatRaceStats(raceInfo),
		Race = raceInfo,
		Variant = skinVariant,
		Face = {
			Variant = face.Variant or 1,
			SkinColor = skinVariant,
			Hair = savedRace.SelectedHairColor or face.Hair,
			Eyebrow = face.Eyebrow,
			Mouth = face.Mouth,
			PupilColor = getSavedFaceColor(face, "PupilColor"),
			SocketColor = getSavedFaceColor(face, "SocketColor")
		}
	}
end

local NAV_ORDER = {"Origin", "Clothing", "Race"}

local function getArmorName(armorData: any, fallbackName: any?)
	if typeof(armorData) == "string" then
		return armorData
	end

	if typeof(armorData) == "table" then
		local name = armorData.Name or armorData.name or armorData.Id or armorData.id or armorData.DisplayName or armorData.displayName
		if typeof(name) == "string" then
			return name
		end
	end

	if typeof(fallbackName) == "string" then
		return fallbackName
	end

	return tostring(armorData)
end

local function findArmorModel(armorData: any, armorName: string)
	local candidates = {armorName}

	if typeof(armorData) == "table" then
		local fields = {
			armorData.ModelName,
			armorData.modelName,
			armorData.ArmorName,
			armorData.armorName,
			armorData.AssetName,
			armorData.assetName,
			armorData.Id,
			armorData.id,
			armorData.Name,
			armorData.name,
			armorData.DisplayName,
			armorData.displayName
		}

		for _, value in ipairs(fields) do
			if typeof(value) == "string" and value ~= "" then
				table.insert(candidates, value)
			end
		end
	end

	for _, candidate in ipairs(candidates) do
		local model = ArmorModels:FindFirstChild(candidate)
		if model then
			return model
		end
	end

	return nil
end

local function getArmorId(armorData: any, fallbackName: any?)
	if typeof(armorData) == "string" then
		return armorData
	end

	if typeof(armorData) == "table" then
		local fields = {
			armorData.ID,
			armorData.Id,
			armorData.id,
			armorData.ArmorId,
			armorData.armorId,
			armorData.Name,
			armorData.name
		}

		for _, value in ipairs(fields) do
			if typeof(value) == "string" and value ~= "" then
				return value
			end
		end
	end

	if typeof(fallbackName) == "string" then
		return fallbackName
	end

	return tostring(armorData)
end

local function addStarterArmorItem(items: {any}, armorData: any, fallbackName: any?)
	local armorName = getArmorName(armorData, fallbackName)
	local armorId = getArmorId(armorData, armorName)
	local armorDef = Armors.Definitions and Armors.Definitions[armorId]
	local item: any = {
		Id = armorId,
		Name = armorDef and armorDef.Name or armorName,
		Model = armorDef and ArmorModels:FindFirstChild(armorDef.Model) or findArmorModel(armorData, armorName),
		ArmorDefinition = armorDef,
		Data = armorData
	}

	if typeof(armorData) == "table" then
		for key, value in pairs(armorData) do
			item[key] = value
		end
		item.Id = item.Id or armorName
		if typeof(item.Name) ~= "string" or item.Name == "" then
			item.Name = armorName
		end
		if typeof(item.Model) ~= "Instance" then
			item.Model = findArmorModel(item, armorName)
		end
	end

	table.insert(items, item)
end

local MENU_ARMOR_ATTRIBUTE = "MenuPreviewArmor"

local function clearLocalArmor(character: Model)
	for _, child in ipairs(character:GetChildren()) do
		if child:GetAttribute(MENU_ARMOR_ATTRIBUTE) == true or child:IsA("Shirt") or child:IsA("Pants") or child:IsA("ShirtGraphic") then
			child:Destroy()
		end
	end

	for _, partName in ipairs({"Left Leg", "Left Arm", "Torso", "Right Arm", "Right Leg", "Head"}) do
		local part = character:FindFirstChild(partName)
		if part then
			for _, child in ipairs(part:GetChildren()) do
				if child:GetAttribute(MENU_ARMOR_ATTRIBUTE) == true or ((child:IsA("Model") or child:IsA("Accessory")) and child:FindFirstChild("Middle")) then
					child:Destroy()
				end
			end
		end
	end
end

local function getArmorDefinition(armorItem: any)
	local armorId = getArmorId(armorItem.Data or armorItem, armorItem.Id or armorItem.Name)
	local armorDef = armorItem.ArmorDefinition

	if not armorDef and Armors.Definitions then
		armorDef = Armors.Definitions[armorId]
	end

	return armorId, armorDef
end

local function weldArmorModelToPart(armorPiece: Instance, characterPart: BasePart)
	local middle = armorPiece:FindFirstChild("Middle", true)
	if not middle or not middle:IsA("BasePart") then
		return
	end

	for _, descendant in ipairs(armorPiece:GetDescendants()) do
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

	middle.CFrame = characterPart.CFrame
	local weldToChar = Instance.new("WeldConstraint")
	weldToChar.Part0 = characterPart
	weldToChar.Part1 = middle
	weldToChar.Parent = characterPart
end

local function applyArmorToCharacter(targetCharacter: Model, armorItem: any)
	local armorId, armorDef = getArmorDefinition(armorItem)
	local armorName = getArmorName(armorItem.Data or armorItem, armorItem.Name)
	local armorAsset = armorDef and ArmorModels:FindFirstChild(armorDef.Model) or armorItem.Model

	if typeof(armorAsset) ~= "Instance" then
		armorAsset = findArmorModel(armorItem, armorName)
	end

	clearLocalArmor(targetCharacter)

	if typeof(armorAsset) ~= "Instance" then
		return
	end

	local slotMap = {
		LeftLeg = "Left Leg",
		LeftArm = "Left Arm",
		Chest = "Torso",
		RightArm = "Right Arm",
		RightLeg = "Right Leg",
		Helmet = "Head"
	}

	if armorDef and armorDef.Slots then
		for _, slotName in ipairs(armorDef.Slots) do
			if armorDef.Type == "FullSet" and slotName ~= "Chest" then
				continue
			end

			local bodyPartName = slotMap[slotName]
			local characterPart = bodyPartName and targetCharacter:FindFirstChild(bodyPartName)
			local modularPart = bodyPartName and armorAsset:FindFirstChild(bodyPartName)

			if characterPart and characterPart:IsA("BasePart") and modularPart then
				local armorPiece = modularPart:Clone()
				armorPiece:SetAttribute(MENU_ARMOR_ATTRIBUTE, true)
				armorPiece.Parent = characterPart
				weldArmorModelToPart(armorPiece, characterPart)
			end
		end
	end

	for _, assetName in ipairs({"Shirt", "Pants", "ShirtGraphic"}) do
		local asset = armorAsset:FindFirstChild(assetName)
		if asset then
			local clone = asset:Clone()
			clone:SetAttribute(MENU_ARMOR_ATTRIBUTE, true)
			clone.Parent = targetCharacter
		end
	end

	if not armorDef and armorId then
		local humanoid = targetCharacter:FindFirstChildOfClass("Humanoid")
		for _, child in ipairs(armorAsset:GetChildren()) do
			if child:IsA("Accessory") then
				local accessory = child:Clone()
				accessory:SetAttribute(MENU_ARMOR_ATTRIBUTE, true)
				if humanoid then
					humanoid:AddAccessory(accessory)
				else
					accessory.Parent = targetCharacter
				end
			end
		end
	end
end

local SYNCED_VIEWPORT_ITEM_ATTRIBUTE = "SyncedViewportItem"
local MENU_RACE_ATTRIBUTE = "MenuPreviewRace"

local function getIndexedChild(folder: Instance?, index: any)
	if not folder then
		return nil
	end

	if typeof(index) == "number" then
		return folder:FindFirstChild(tostring(index)) or folder:GetChildren()[index]
	end

	if typeof(index) == "string" then
		return folder:FindFirstChild(index)
	end

	return nil
end

local function colorFromRaceValue(value: any)
	if typeof(value) == "Color3" then
		return value
	end

	if typeof(value) == "table" then
		return Color3.fromRGB(value.R or value.r or 255, value.G or value.g or 255, value.B or value.b or 255)
	end

	return Color3.fromRGB(255, 255, 255)
end

local function getRaceCosmetics(raceInfo: any)
	return getRaceCosmeticsFromInfo(raceInfo)
end

local function isLocalRaceCosmetic(instance: Instance)
	if instance:GetAttribute(MENU_RACE_ATTRIBUTE) == true then
		return true
	end

	return false
end

local function clearRaceFromCharacterLocal(character: Model)
	local head2 = character:FindFirstChild("Head2")
	if head2 then
		for _, child in ipairs(head2:GetChildren()) do
			if child:GetAttribute(MENU_RACE_ATTRIBUTE) == true or child:IsA("Decal") then
				child:Destroy()
			end
		end
	end

	local head = character:FindFirstChild("Head")
	if head then
		for _, child in ipairs(head:GetChildren()) do
			if isLocalRaceCosmetic(child) then
				child:Destroy()
			end
		end
	end

	for _, child in ipairs(character:GetChildren()) do
		if child:GetAttribute(MENU_RACE_ATTRIBUTE) == true then
			child:Destroy()
		end
	end
end

local function colorExistingHair(character: Model, hairColor: Color3?)
	if not hairColor then
		return
	end

	for _, accessory in ipairs(character:GetDescendants()) do
		if accessory:IsA("Accessory") and (accessory.AccessoryType == Enum.AccessoryType.Hair or accessory.Name == "Hair") then
			local handle = accessory:FindFirstChild("Handle")
			if handle and handle:IsA("BasePart") then
				handle.Color = hairColor
				local mesh = handle:FindFirstChildOfClass("SpecialMesh")
				if mesh then
					mesh.TextureId = "rbxassetid://0"
				end
			end
		end
	end
end

local function applyRaceFace(character: Model, raceInfo: any, face: any)
	local head2 = character:FindFirstChild("Head2")
	if not head2 or raceInfo.HasFace == false then
		return
	end

	local eyebrows = FaceAssets:FindFirstChild("Eyebrows")
	local eyesFolder = FaceAssets:FindFirstChild("Eyes")
	local pupils = FaceAssets:FindFirstChild("Pupils")
	local mouths = FaceAssets:FindFirstChild("Mouths")

	local noSocket = raceInfo.NoSocket == true or raceInfo.HasSocket == false
	local noPupil = raceInfo.NoPupil == true or raceInfo.HasPupil == false
	local noMouth = raceInfo.NoMouth == true

	if not noSocket then
		local eyebrow = getIndexedChild(eyebrows, face.Eyebrow)
		if eyebrow then
			local clone = eyebrow:Clone()
			clone:SetAttribute(MENU_RACE_ATTRIBUTE, true)
			clone.Parent = head2
		end

		local eyes = eyesFolder and eyesFolder:FindFirstChild("Eyes")
		if eyes then
			local clone = eyes:Clone()
			clone:SetAttribute(MENU_RACE_ATTRIBUTE, true)
			clone.Parent = head2
		end

		local socket = eyesFolder and eyesFolder:FindFirstChild("Socket")
		if socket then
			local clone = socket:Clone()
			clone:SetAttribute(MENU_RACE_ATTRIBUTE, true)
			if clone:IsA("Decal") and face.SocketColor then
				clone.Color3 = colorFromRaceValue(face.SocketColor)
			end
			clone.Parent = head2
		end
	end

	if not noPupil then
		local pupil = pupils and pupils:FindFirstChild("Pupil")
		if pupil then
			local clone = pupil:Clone()
			clone:SetAttribute(MENU_RACE_ATTRIBUTE, true)
			if clone:IsA("Decal") and face.PupilColor then
				clone.Color3 = colorFromRaceValue(face.PupilColor)
			end
			clone.Parent = head2
		end
	end

	if not noMouth then
		local mouth = getIndexedChild(mouths, face.Mouth)
		if mouth then
			local clone = mouth:Clone()
			clone:SetAttribute(MENU_RACE_ATTRIBUTE, true)
			clone.Parent = head2
		end
	end
end

local function hasColorMarker(instance: Instance)
	local value = instance:GetAttribute("Colored")
	return value == true or value == "true" or value == 1
end

local function applyColorToVisualInstance(instance: Instance, skinColor: Color3)
	if instance:IsA("BasePart") then
		instance.Color = skinColor
		print("[MenuUI RaceColor] BasePart", instance:GetFullName(), skinColor)
	elseif instance:IsA("SpecialMesh") then
		instance.VertexColor = Vector3.new(skinColor.R, skinColor.G, skinColor.B)
		print("[MenuUI RaceColor] SpecialMesh", instance:GetFullName(), instance.VertexColor)
	elseif instance:IsA("Decal") or instance:IsA("Texture") then
		instance.Color3 = skinColor
		print("[MenuUI RaceColor] Decal/Texture", instance:GetFullName(), skinColor)
	end
end

local function hasColoredAttribute(instance: Instance, root: Instance)
	local current: Instance? = instance

	while current and current ~= root.Parent do
		if hasColorMarker(current) then
			return true
		end

		if current == root then
			break
		end

		current = current.Parent
	end

	return false
end

local function colorNearestBasePart(instance: Instance, root: Instance, skinColor: Color3)
	local current: Instance? = instance

	while current and current ~= root.Parent do
		if current:IsA("BasePart") then
			applyColorToVisualInstance(current, skinColor)
			for _, child in ipairs(current:GetDescendants()) do
				if child:IsA("SpecialMesh") or child:IsA("Decal") or child:IsA("Texture") then
					applyColorToVisualInstance(child, skinColor)
				end
			end
			return
		end

		if current == root then
			break
		end

		current = current.Parent
	end
end

local function applySkinColorToColoredParts(root: Instance, skinColor: Color3)
	print("[MenuUI RaceColor] Begin", root:GetFullName(), skinColor)
	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant:IsA("BasePart") and hasColoredAttribute(descendant, root) then
			print("[MenuUI RaceColor] BasePart has Colored marker in ancestry", descendant:GetFullName())
			applyColorToVisualInstance(descendant, skinColor)
			for _, child in ipairs(descendant:GetDescendants()) do
				if child:IsA("SpecialMesh") or child:IsA("Decal") or child:IsA("Texture") then
					applyColorToVisualInstance(child, skinColor)
				end
			end
		elseif hasColorMarker(descendant) then
			print("[MenuUI RaceColor] Found Colored marker", descendant:GetFullName(), descendant.ClassName)
			applyColorToVisualInstance(descendant, skinColor)
			colorNearestBasePart(descendant, root, skinColor)
			for _, child in ipairs(descendant:GetDescendants()) do
				if child:IsA("BasePart") or child:IsA("SpecialMesh") or child:IsA("Decal") or child:IsA("Texture") then
					applyColorToVisualInstance(child, skinColor)
				end
			end
		end
	end
	print("[MenuUI RaceColor] End", root:GetFullName())
end

local function getExistingRaceCosmetic(head: Instance)
	for _, child in ipairs(head:GetChildren()) do
		if child:IsA("Model") and child:FindFirstChild("Main") and child:GetAttribute(MENU_RACE_ATTRIBUTE) ~= true then
			return child
		end
	end

	return nil
end

local function applyRaceCosmetic(character: Model, raceInfo: any, face: any, skinColor: Color3)
	local cosmetics = getRaceCosmetics(raceInfo)
	if not cosmetics or not cosmetics[face.Variant] then
		print("[MenuUI RaceCosmetic] Missing cosmetic", raceInfo and getRaceName(raceInfo), "variant", face and face.Variant, "cosmetics", cosmetics and #cosmetics or "nil")
		return
	end

	local head = character:FindFirstChild("Head")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not head or not head:IsA("BasePart") then
		print("[MenuUI RaceCosmetic] Missing Head", character:GetFullName())
		return
	end

	local existingCosmetic = getExistingRaceCosmetic(head)
	if existingCosmetic then
		print("[MenuUI RaceCosmetic] Reusing positioned cosmetic", existingCosmetic:GetFullName())
		applySkinColorToColoredParts(existingCosmetic, skinColor)
		return
	end

	local cosmetic = cosmetics[face.Variant]:Clone()
	print("[MenuUI RaceCosmetic] Cloned", cosmetic:GetFullName(), "from variant", face.Variant)
	cosmetic:SetAttribute(MENU_RACE_ATTRIBUTE, true)
	cosmetic.Parent = head

	local main = cosmetic:FindFirstChild("Main")
	if not main or not main:IsA("BasePart") then
		print("[MenuUI RaceCosmetic] Missing Main", cosmetic:GetFullName())
		return
	end

	for _, part in ipairs(cosmetic:GetDescendants()) do
		if part:IsA("BasePart") then
			part.Anchored = false
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			if part ~= main then
				local weld = Instance.new("WeldConstraint")
				weld.Part0 = main
				weld.Part1 = part
				weld.Parent = main
			end
		end
	end

	applySkinColorToColoredParts(cosmetic, skinColor)

	local raceVector = Vector3.new(0, 0, 1)
	if typeof(Races.RaceVector) == "function" then
		raceVector = Races.RaceVector(getRaceName(raceInfo))
	end

	main.CFrame = CFrame.lookAt(head.Position, head.Position - head.CFrame:VectorToWorldSpace(raceVector))

	local weldToHead = Instance.new("Weld")
	weldToHead.Name = "AccessoryWeld"
	weldToHead:SetAttribute(MENU_RACE_ATTRIBUTE, true)
	weldToHead.Part0 = head
	weldToHead.Part1 = main
	weldToHead.Parent = head

	if humanoid then
		humanoid.AutoRotate = true
	end
end

local function applySkinColorToExistingCosmetics(character: Model, skinColor: Color3)
	local head = character:FindFirstChild("Head")
	if not head then
		print("[MenuUI RaceExistingCosmetic] Missing Head", character:GetFullName())
		return
	end

	for _, child in ipairs(head:GetChildren()) do
		if child:IsA("Model") and child:FindFirstChild("Main") then
			print("[MenuUI RaceExistingCosmetic] Coloring existing cosmetic", child:GetFullName())
			applySkinColorToColoredParts(child, skinColor)
		end
	end
end

local function applyRaceToCharacter(targetCharacter: Model, raceItem: any)
	print("[MenuUI RaceApply] Begin", targetCharacter:GetFullName(), raceItem and raceItem.Name, raceItem and raceItem.Variant)
	local raceInfo = findRaceInfo(raceItem)
	if not raceInfo then
		print("[MenuUI RaceApply] No raceInfo", raceItem and raceItem.Name)
		return
	end

	clearRaceFromCharacterLocal(targetCharacter)

	local raceVariant = getRaceSkinColors(raceInfo)
	if not raceVariant or #raceVariant == 0 then
		print("[MenuUI RaceApply] No skin colors", getRaceName(raceInfo))
		return
	end

	local hairVariant = getRaceHairColors(raceInfo)
	local pupilColors = getRacePupilColors(raceInfo)
	local socketColors = getRaceSocketColors(raceInfo)
	local cosmetics = getRaceCosmetics(raceInfo)
	local face = raceItem.Face or {}
	raceItem.Face = face
	print("[MenuUI RaceApply] Race", getRaceName(raceInfo), "cosmetics", cosmetics and #cosmetics or "nil", "incoming face variant", face.Variant)

	face.SkinColor = face.SkinColor and face.SkinColor ~= 0 and face.SkinColor or 1
	face.Hair = face.Hair and face.Hair ~= 0 and face.Hair or 1
	face.Variant = face.Variant and face.Variant ~= 0 and face.Variant or (cosmetics and #cosmetics > 0 and 1 or 0)
	face.Eyebrow = face.Eyebrow and face.Eyebrow ~= 0 and face.Eyebrow or 1
	face.Mouth = face.Mouth and face.Mouth ~= 0 and face.Mouth or 1
	face.PupilColor = face.PupilColor or (pupilColors and pupilColors[1])
	face.SocketColor = face.SocketColor or (socketColors and socketColors[1])

	local skinColor = colorFromRaceValue(raceVariant[face.SkinColor] or raceVariant[1])
	local hairColor = hairVariant and colorFromRaceValue(hairVariant[face.Hair] or hairVariant[1]) or nil
	print("[MenuUI RaceApply] Final face", "SkinColor", face.SkinColor, "Hair", face.Hair, "Variant", face.Variant, "Skin", skinColor)

	for _, child in ipairs(targetCharacter:GetChildren()) do
		if child:IsA("BasePart") and child.Name ~= "HumanoidRootPart" then
			child.Color = skinColor
		end
	end

	applyRaceFace(targetCharacter, raceInfo, face)
	colorExistingHair(targetCharacter, hairColor)
	applyRaceCosmetic(targetCharacter, raceInfo, face, skinColor)
	applySkinColorToExistingCosmetics(targetCharacter, skinColor)
	for _, descendant in ipairs(targetCharacter:GetDescendants()) do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
			descendant.LocalTransparencyModifier = 0
			descendant.Transparency = descendant.Name == "HumanoidRootPart" and 1 or descendant.Transparency
		elseif descendant:IsA("Decal") then
			descendant.Transparency = 0
		end
	end
	print("[MenuUI RaceApply] End", targetCharacter:GetFullName())
end

local function setCharacterLocalVisible(character: Model, visible: boolean)
	for _, descendant in ipairs(character:GetDescendants()) do
		if descendant:IsA("BasePart") then
			descendant.LocalTransparencyModifier = visible and 0 or 1
		elseif descendant:IsA("Decal") or descendant:IsA("Texture") then
			local originalTransparency = descendant:GetAttribute("MenuOriginalTransparency")
			if visible then
				descendant.Transparency = typeof(originalTransparency) == "number" and originalTransparency or 0
			else
				if originalTransparency == nil then
					descendant:SetAttribute("MenuOriginalTransparency", descendant.Transparency)
				end
				descendant.Transparency = 1
			end
		end
	end
end

local function hideOtherCharacterVisuals(character: Model)
	for _, descendant in ipairs(character:GetDescendants()) do
		if descendant:IsA("BasePart") then
			if descendant:GetAttribute("MenuOriginalLTM") == nil then
				descendant:SetAttribute("MenuOriginalLTM", descendant.LocalTransparencyModifier)
			end
			descendant.LocalTransparencyModifier = 1
		elseif descendant:IsA("Decal") or descendant:IsA("Texture") then
			if descendant:GetAttribute("MenuOriginalTransparency") == nil then
				descendant:SetAttribute("MenuOriginalTransparency", descendant.Transparency)
			end
			descendant.Transparency = 1
		end
	end
end

local function keepOtherPlayersHidden()
	for _, conn in ipairs(otherCharacterConnections) do conn:Disconnect() end
	table.clear(otherCharacterConnections)
	local localPlayer = Players.LocalPlayer
	local function watchPlayer(player: Player)
		if player == localPlayer then return end
		local function bindCharacter(character: Model)
			hideOtherCharacterVisuals(character)
			table.insert(otherCharacterConnections, character.DescendantAdded:Connect(function(d)
				if d:IsA("BasePart") then
					if d:GetAttribute("MenuOriginalLTM") == nil then
						d:SetAttribute("MenuOriginalLTM", d.LocalTransparencyModifier)
					end
					d.LocalTransparencyModifier = 1
				elseif d:IsA("Decal") or d:IsA("Texture") then
					if d:GetAttribute("MenuOriginalTransparency") == nil then
						d:SetAttribute("MenuOriginalTransparency", d.Transparency)
					end
					d.Transparency = 1
				end
			end))
		end
		if player.Character then bindCharacter(player.Character) end
		table.insert(otherCharacterConnections, player.CharacterAdded:Connect(bindCharacter))
	end
	for _, player in ipairs(Players:GetPlayers()) do watchPlayer(player) end
	table.insert(otherCharacterConnections, Players.PlayerAdded:Connect(watchPlayer))
	table.insert(otherCharacterConnections, RunService.RenderStepped:Connect(function()
		for _, player in ipairs(Players:GetPlayers()) do
			if player ~= localPlayer and player.Character then
				for _, d in ipairs(player.Character:GetDescendants()) do
					if d:IsA("BasePart") then
						d.LocalTransparencyModifier = 1
					end
				end
			end
		end
	end))
end

local function stopHidingOtherPlayers()
	for _, conn in ipairs(otherCharacterConnections) do
		conn:Disconnect()
	end
	table.clear(otherCharacterConnections)

	local localPlayer = Players.LocalPlayer
	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= localPlayer and player.Character then
			for _, d in ipairs(player.Character:GetDescendants()) do
				if d:IsA("BasePart") then
					local originalLTM = d:GetAttribute("MenuOriginalLTM")
					d.LocalTransparencyModifier = typeof(originalLTM) == "number" and originalLTM or 0

					d:SetAttribute("MenuOriginalLTM", nil)
				elseif d:IsA("Decal") or d:IsA("Texture") then
					local originalTransparency = d:GetAttribute("MenuOriginalTransparency")
					d.Transparency = typeof(originalTransparency) == "number" and originalTransparency or 0
					d:SetAttribute("MenuOriginalTransparency", nil)
				end
			end
		end
	end
end

local function forceHideCharacterVisuals(character: Model)
	for _, descendant in ipairs(character:GetDescendants()) do
		if descendant:IsA("BasePart") then
			descendant.LocalTransparencyModifier = 1
		elseif descendant:IsA("Decal") or descendant:IsA("Texture") then
			if descendant:GetAttribute("MenuOriginalTransparency") == nil then
				descendant:SetAttribute("MenuOriginalTransparency", descendant.Transparency)
			end
			descendant.Transparency = 1
		end
	end
end

local function keepCharacterLocallyHidden(character: Model)
	if characterHiddenConnection then
		characterHiddenConnection:Disconnect()
		characterHiddenConnection = nil
	end
	if characterHiddenRenderConnection then
		characterHiddenRenderConnection:Disconnect()
		characterHiddenRenderConnection = nil
	end

	forceHideCharacterVisuals(character)

	characterHiddenConnection = character.DescendantAdded:Connect(function(descendant)
		if descendant:IsA("BasePart") then
			descendant.LocalTransparencyModifier = 1
		elseif descendant:IsA("Decal") or descendant:IsA("Texture") then
			descendant:SetAttribute("MenuOriginalTransparency", descendant.Transparency)
			descendant.Transparency = 1
		end
	end)

	characterHiddenRenderConnection = RunService.RenderStepped:Connect(function()
		if not character.Parent then
			if characterHiddenRenderConnection then
				characterHiddenRenderConnection:Disconnect()
				characterHiddenRenderConnection = nil
			end
			return
		end

		forceHideCharacterVisuals(character)
	end)
end

local RIG_CHILDREN = {
	Humanoid = true,
	HumanoidRootPart = true,
	Head = true,
	Torso = true,
	UpperTorso = true,
	LowerTorso = true,
	["Left Arm"] = true,
	["Right Arm"] = true,
	["Left Leg"] = true,
	["Right Leg"] = true,
	LeftUpperArm = true,
	LeftLowerArm = true,
	LeftHand = true,
	RightUpperArm = true,
	RightLowerArm = true,
	RightHand = true,
	LeftUpperLeg = true,
	LeftLowerLeg = true,
	LeftFoot = true,
	RightUpperLeg = true,
	RightLowerLeg = true,
	RightFoot = true,
	Animate = true
}

local function isCustomAppearanceChild(child: Instance)
	if RIG_CHILDREN[child.Name] then
		return false
	end

	if child:IsA("Script") or child:IsA("LocalScript") or child:IsA("ModuleScript") then
		return false
	end

	if child:IsA("Shirt") or child:IsA("Pants") or child:IsA("ShirtGraphic") or child:IsA("Accessory") or child:IsA("BodyColors") or child:IsA("CharacterMesh") then
		return false
	end

	return child:IsA("Model") or child:IsA("Folder") or child:IsA("BasePart") or child:IsA("MeshPart")
end

local function transformCopiedItem(sourceItem: Instance, copiedItem: Instance, sourceOrigin: CFrame, targetOrigin: CFrame)
	if sourceItem:IsA("BasePart") and copiedItem:IsA("BasePart") then
		copiedItem.CFrame = targetOrigin * sourceOrigin:ToObjectSpace(sourceItem.CFrame)
		return
	end

	local function getRelativePath(root: Instance, descendant: Instance)
		local path = {}
		local current = descendant

		while current and current ~= root do
			table.insert(path, 1, current.Name)
			current = current.Parent
		end

		return path
	end

	local function findByPath(root: Instance, path: {string})
		local current: Instance? = root

		for _, name in ipairs(path) do
			current = current and current:FindFirstChild(name)
			if not current then
				return nil
			end
		end

		return current
	end

	for _, copiedDescendant in ipairs(copiedItem:GetDescendants()) do
		if copiedDescendant:IsA("BasePart") then
			local sourceDescendant = findByPath(sourceItem, getRelativePath(copiedItem, copiedDescendant))
			if not sourceDescendant then
				sourceDescendant = sourceItem:FindFirstChild(copiedDescendant.Name, true)
			end

			if sourceDescendant and sourceDescendant:IsA("BasePart") then
				copiedDescendant.CFrame = targetOrigin * sourceOrigin:ToObjectSpace(sourceDescendant.CFrame)
			end
		end
	end
end

local function clearViewportAppearance(character: Model)
	for _, child in ipairs(character:GetChildren()) do
		if child:GetAttribute(SYNCED_VIEWPORT_ITEM_ATTRIBUTE) == true or child:IsA("Shirt") or child:IsA("Pants") or child:IsA("ShirtGraphic") or child:IsA("Accessory") or child:IsA("BodyColors") or child:IsA("CharacterMesh") or isCustomAppearanceChild(child) then
			child:Destroy()
		end
	end
end

local function copyCharacterAppearance(sourceCharacter: Model, targetCharacter: Model)
	clearViewportAppearance(targetCharacter)
	local targetHumanoid = targetCharacter:FindFirstChildOfClass("Humanoid")

	for _, child in ipairs(sourceCharacter:GetChildren()) do
		if child:IsA("Shirt") or child:IsA("Pants") or child:IsA("ShirtGraphic") or child:IsA("Accessory") or child:IsA("BodyColors") or child:IsA("CharacterMesh") then
			local clone = child:Clone()
			clone:SetAttribute(SYNCED_VIEWPORT_ITEM_ATTRIBUTE, true)
			if clone:IsA("Accessory") and targetHumanoid then
				targetHumanoid:AddAccessory(clone)
			else
				clone.Parent = targetCharacter
			end
		elseif isCustomAppearanceChild(child) then
			local clone = child:Clone()
			clone:SetAttribute(SYNCED_VIEWPORT_ITEM_ATTRIBUTE, true)
			clone.Parent = targetCharacter
			transformCopiedItem(child, clone, sourceCharacter:GetPivot(), targetCharacter:GetPivot())
		end
	end

	for _, sourcePart in ipairs(sourceCharacter:GetDescendants()) do
		if sourcePart:IsA("BasePart") and sourcePart.Name ~= "HumanoidRootPart" then
			local targetPart = targetCharacter:FindFirstChild(sourcePart.Name, true)
			if targetPart and targetPart:IsA("BasePart") then
				targetPart.Color = sourcePart.Color
				targetPart.Material = sourcePart.Material
				targetPart.Transparency = sourcePart.Transparency
				targetPart.LocalTransparencyModifier = 0
			end
		end
	end

	local sourceHead = sourceCharacter:FindFirstChild("Head")
	local targetHead = targetCharacter:FindFirstChild("Head")
	if sourceHead and targetHead then
		for _, child in ipairs(targetHead:GetChildren()) do
			if child:GetAttribute(SYNCED_VIEWPORT_ITEM_ATTRIBUTE) == true or child:IsA("Decal") or child:IsA("Texture") or isCustomAppearanceChild(child) then
				child:Destroy()
			end
		end

		for _, child in ipairs(sourceHead:GetChildren()) do
			if child:IsA("Decal") or child:IsA("Texture") then
				local clone = child:Clone()
				clone.Transparency = 0
				clone:SetAttribute(SYNCED_VIEWPORT_ITEM_ATTRIBUTE, true)
				clone.Parent = targetHead
			elseif isCustomAppearanceChild(child) then
				local clone = child:Clone()
				clone:SetAttribute(SYNCED_VIEWPORT_ITEM_ATTRIBUTE, true)
				clone.Parent = targetHead
				if sourceHead:IsA("BasePart") and targetHead:IsA("BasePart") then
					transformCopiedItem(child, clone, sourceHead.CFrame, targetHead.CFrame)
				end
			end
		end
	end
end

local function prepareViewportCharacter(character: Model)
	for _, descendant in ipairs(character:GetDescendants()) do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
			descendant.LocalTransparencyModifier = 0
			descendant.Transparency = descendant.Name == "HumanoidRootPart" and 1 or descendant.Transparency
		elseif descendant:IsA("Motor6D") then
			descendant.Transform = CFrame.identity
		elseif descendant:IsA("Decal") then
			descendant.Transparency = 0
		end
	end
end

local function resetViewportRigPose(character: Model)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.PlatformStand = false
		humanoid.AutoRotate = false
		pcall(function()
			humanoid:ChangeState(Enum.HumanoidStateType.RunningNoPhysics)
		end)
	end

	for _, descendant in ipairs(character:GetDescendants()) do
		if descendant:IsA("Motor6D") then
			descendant.Transform = CFrame.identity
		end
	end
end

local function playViewportIdle(character: Model)
	if not idleAnimation or not idleAnimation:IsA("Animation") then
		return
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end

	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator", humanoid)
	if character:GetAttribute("ViewportAnimationSignature") == "idle" then
		return
	end

	resetViewportRigPose(character)
	for _, playingTrack in ipairs(animator:GetPlayingAnimationTracks()) do
		playingTrack:Stop(0)
	end

	local track = animator:LoadAnimation(idleAnimation)
	track.Looped = true
	track.Priority = Enum.AnimationPriority.Idle
	track:Play(0)
	track.TimePosition = 0
	character:SetAttribute("ViewportAnimationSignature", "idle")
end

local function syncViewportAnimation(sourceCharacter: Model, viewportCharacter: Model)
	local sourceHumanoid = sourceCharacter:FindFirstChildOfClass("Humanoid")
	local targetHumanoid = viewportCharacter:FindFirstChildOfClass("Humanoid")
	if not sourceHumanoid or not targetHumanoid then
		return
	end

	local sourceAnimator = sourceHumanoid:FindFirstChildOfClass("Animator")
	local targetAnimator = targetHumanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator", targetHumanoid)
	if not sourceAnimator then
		playViewportIdle(viewportCharacter)
		return
	end

	local sourceTracks = sourceAnimator:GetPlayingAnimationTracks()
	local signatureParts = {}
	for _, sourceTrack in ipairs(sourceTracks) do
		local animation = sourceTrack.Animation
		if animation and animation.AnimationId ~= "" then
			table.insert(signatureParts, animation.AnimationId .. ":" .. tostring(sourceTrack.Priority))
		end
	end

	if #signatureParts == 0 then
		playViewportIdle(viewportCharacter)
		return
	end

	table.sort(signatureParts)
	local signature = table.concat(signatureParts, "|")
	if viewportCharacter:GetAttribute("ViewportAnimationSignature") == signature then
		return
	end

	for _, track in ipairs(targetAnimator:GetPlayingAnimationTracks()) do
		track:Stop(0.1)
	end

	for _, sourceTrack in ipairs(sourceTracks) do
		local animation = sourceTrack.Animation
		if animation and animation.AnimationId ~= "" then
			local track = targetAnimator:LoadAnimation(animation)
			track.Looped = sourceTrack.Looped
			track.Priority = sourceTrack.Priority
			track:Play(0.1, math.max(sourceTrack.WeightCurrent, 0.001), sourceTrack.Speed)
			track.TimePosition = sourceTrack.TimePosition
		end
	end

	viewportCharacter:SetAttribute("ViewportAnimationSignature", signature)
end

local function startViewportAnimationSync(sourceCharacter: Model, viewportCharacter: Model)
	if viewportAnimationConnection then
		viewportAnimationConnection:Disconnect()
		viewportAnimationConnection = nil
	end

	local elapsed = 0
	syncViewportAnimation(sourceCharacter, viewportCharacter)

	viewportAnimationConnection = RunService.RenderStepped:Connect(function(dt)
		elapsed += dt
		if elapsed < 0.2 then
			return
		end

		elapsed = 0
		if not sourceCharacter.Parent or not viewportCharacter.Parent then
			if viewportAnimationConnection then
				viewportAnimationConnection:Disconnect()
				viewportAnimationConnection = nil
			end
			return
		end

		syncViewportAnimation(sourceCharacter, viewportCharacter)
	end)
end

local function playCustomizationIdleOnly(viewportCharacter: Model)
	if viewportAnimationConnection then
		viewportAnimationConnection:Disconnect()
		viewportAnimationConnection = nil
	end

	viewportCharacter:SetAttribute("ViewportAnimationSignature", nil)
	playViewportIdle(viewportCharacter)
end

local function getStarterArmorItems()
	local items: {any} = {}
	local starterArmors = Armors.GetStarterArmor()

	if typeof(starterArmors) == "table" then
		if #starterArmors > 0 then
			for _, armorData in ipairs(starterArmors) do
				addStarterArmorItem(items, armorData, nil)
			end
		else
			local armorNames = {}
			for armorName in pairs(starterArmors) do
				table.insert(armorNames, armorName)
			end
			table.sort(armorNames, function(a, b)
				return tostring(a) < tostring(b)
			end)
			for _, armorName in ipairs(armorNames) do
				local armorData = starterArmors[armorName]
				addStarterArmorItem(items, armorData, armorName)
			end
		end
	elseif starterArmors ~= nil then
		addStarterArmorItem(items, starterArmors, nil)
	end

	return items
end

local function tween(
	obj: Instance,
	props: {[string]: any},
	time: number,
	easingStyle: Enum.EasingStyle?,
	easingDirection: Enum.EasingDirection?
)
	local t = TweenService:Create(
		obj,
		TweenInfo.new(
			time,
			easingStyle or Enum.EasingStyle.Quad,
			easingDirection or Enum.EasingDirection.Out
		),
		props
	)
	t:Play()
	return t
end

local function getSoundsFolder(root: Instance?)
	if root then
		local folder = root:FindFirstChild("Sounds", true) or root:FindFirstChild("Sound", true)
		if folder then
			return folder
		end
	end

	return ReplicatedStorage:FindFirstChild("Sounds") or ReplicatedStorage:FindFirstChild("Sound") or Assets:FindFirstChild("Sounds") or Assets:FindFirstChild("Sound")
end

local function getMenuSound(root: Instance?, soundName: string): Sound?
	local soundsFolder = getSoundsFolder(root)
	local sound = soundsFolder and soundsFolder:FindFirstChild(soundName)
	return sound and sound:IsA("Sound") and sound or nil
end

local function playMenuSound(root: Instance?, soundName: string)
	local sound = getMenuSound(root, soundName)
	if sound then
		if SoundManager and typeof(SoundManager.Play) == "function" then
			SoundManager:Play(sound, nil, "UI")
		else
			sound:Play()
		end
	end
end

local function findNamed(root: Instance, targetName: string): Instance?
	local normalizedTarget = string.lower((string.gsub(targetName, "%s+", "")))
	for _, descendant in ipairs(root:GetDescendants()) do
		local normalizedName = string.lower((string.gsub(descendant.Name, "%s+", "")))
		if normalizedName == normalizedTarget then
			return descendant
		end
	end
	return nil
end

local function formatServerAge(seconds: number): string
	local totalMinutes = math.max(0, math.floor(seconds / 60))
	local days = math.floor(totalMinutes / 1440)
	local hours = math.floor((totalMinutes % 1440) / 60)
	local minutes = totalMinutes % 60
	return string.format("%02dd %02dh %02dm", days, hours, minutes)
end

local function notify(title: string, body: string)
	if typeof(_G.GameNotify) == "function" then
		_G.GameNotify(title, body)
	end
end

local function fitServerListText(object: TextLabel | TextButton)
	object.TextWrapped = false
	object.TextTruncate = Enum.TextTruncate.None
	object.TextScaled = true

	local constraint = object:FindFirstChild("ServerListTextSize")
	if not constraint then
		constraint = Instance.new("UITextSizeConstraint")
		constraint.Name = "ServerListTextSize"
		constraint.Parent = object
	end

	if constraint:IsA("UITextSizeConstraint") then
		constraint.MinTextSize = 8
		constraint.MaxTextSize = math.max(12, object.TextSize)
	end
end

local function setText(root: Instance, name: string, value: string)
	local object = root:FindFirstChild(name, true)
	if object and (object:IsA("TextLabel") or object:IsA("TextButton")) then
		object.Text = value
		if name == "ServerName" or name == "ServerRegion" then
			fitServerListText(object)
		end
	end
end

local function getDisplayServerName(server: any): string
	local name = if typeof(server.Name) == "string" then server.Name else ""
	if name == "" or string.find(name, ",", 1, true) then
		return "Unknown Server"
	end
	return name
end

local function normalizeUiText(value: string): string
	return string.lower((string.gsub(value, "[%s_%-]+", "")))
end

local function findServerList(root: ScreenGui): ScrollingFrame?
	local direct = root:FindFirstChild("ServerList")
	if direct and direct:IsA("ScrollingFrame") then
		return direct
	end

	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant:IsA("ScrollingFrame") and normalizeUiText(descendant.Name) == "serverlist" then
			return descendant
		end
	end
	return nil
end

local function findServerListButton(root: ScreenGui, list: ScrollingFrame): GuiButton?
	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant:IsA("GuiButton") and not descendant:IsDescendantOf(list) then
			local nameMatches = normalizeUiText(descendant.Name) == "serverlist"
			local textMatches = descendant:IsA("TextButton")
				and normalizeUiText(descendant.Text) == "serverlist"
			if nameMatches or textMatches then
				return descendant
			end
		end
	end
	return nil
end

local function disableTemplateScripts(template: Instance)
	for _, descendant in ipairs(template:GetDescendants()) do
		if descendant:IsA("LocalScript") then
			descendant.Enabled = false
		end
	end
end

local function getOrCreateScale(gui: GuiObject, name: string): UIScale
	local existing = gui:FindFirstChild(name)
	if existing and existing:IsA("UIScale") then
		return existing
	end

	local scale = Instance.new("UIScale")
	scale.Name = name
	scale.Parent = gui
	return scale
end

local function getSavedTransparency(instance: Instance, property: string, current: number): number
	local attribute = "ServerListBase" .. property
	local saved = instance:GetAttribute(attribute)
	if typeof(saved) == "number" then
		return saved
	end

	instance:SetAttribute(attribute, current)
	return current
end

local function tweenTransparency(instance: Instance, property: string, target: number, duration: number)
	local ok = pcall(function()
		tween(instance, {[property] = target}, duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	end)
	if not ok then
		pcall(function()
			(instance :: any)[property] = target
		end)
	end
end

local function setServerListTransparency(list: ScrollingFrame, alpha: number, duration: number?)
	local objects = { list :: Instance }
	for _, descendant in ipairs(list:GetDescendants()) do
		table.insert(objects, descendant)
	end

	for _, object in ipairs(objects) do
		if object:IsA("GuiObject") then
			local base = getSavedTransparency(object, "BackgroundTransparency", object.BackgroundTransparency)
			local target = base + (1 - base) * alpha
			if duration and duration > 0 then
				tweenTransparency(object, "BackgroundTransparency", target, duration)
			else
				object.BackgroundTransparency = target
			end
		end

		if object:IsA("TextLabel") or object:IsA("TextButton") then
			local textBase = getSavedTransparency(object, "TextTransparency", object.TextTransparency)
			local textTarget = textBase + (1 - textBase) * alpha
			local strokeBase = getSavedTransparency(object, "TextStrokeTransparency", object.TextStrokeTransparency)
			local strokeTarget = strokeBase + (1 - strokeBase) * alpha
			if duration and duration > 0 then
				tweenTransparency(object, "TextTransparency", textTarget, duration)
				tweenTransparency(object, "TextStrokeTransparency", strokeTarget, duration)
			else
				object.TextTransparency = textTarget
				object.TextStrokeTransparency = strokeTarget
			end
		end

		if object:IsA("ImageLabel") or object:IsA("ImageButton") then
			local imageBase = getSavedTransparency(object, "ImageTransparency", object.ImageTransparency)
			local imageTarget = imageBase + (1 - imageBase) * alpha
			if duration and duration > 0 then
				tweenTransparency(object, "ImageTransparency", imageTarget, duration)
			else
				object.ImageTransparency = imageTarget
			end
		end

		if object:IsA("UIStroke") then
			local strokeBase = getSavedTransparency(object, "Transparency", object.Transparency)
			local strokeTarget = strokeBase + (1 - strokeBase) * alpha
			if duration and duration > 0 then
				tweenTransparency(object, "Transparency", strokeTarget, duration)
			else
				object.Transparency = strokeTarget
			end
		end
	end
end

local function animateServerListEntry(entry: GuiObject, index: number)
	local scale = getOrCreateScale(entry, "ServerListEntryScale")
	scale.Scale = 0.94
	task.delay(math.min((index - 1) * 0.045, 0.3), function()
		if entry.Parent then
			tween(scale, { Scale = 1 }, 0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		end
	end)
end

local function getServerListKey(server: any, index: number): string
	local jobId = server.JobId
	if typeof(jobId) == "string" and jobId ~= "" then
		return jobId
	end

	local name = server.Name
	if typeof(name) == "string" and name ~= "" then
		return name
	end

	return "ServerIndex_" .. tostring(index)
end

local function showServerList(list: ScrollingFrame)
	list:SetAttribute("ServerListOpen", true)
	local scale = getOrCreateScale(list, "ServerListScale")
	list.Visible = true
	scale.Scale = 0.88
	setServerListTransparency(list, 1, 0)
	tween(scale, { Scale = 1 }, 0.24, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
end

local function hideServerList(list: ScrollingFrame, transitionToken: number)
	list:SetAttribute("ServerListOpen", false)
	local scale = getOrCreateScale(list, "ServerListScale")
	local closeTween = tween(scale, { Scale = 0.9 }, 0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	setServerListTransparency(list, 1, 0.14)
	closeTween.Completed:Connect(function()
		if transitionToken == serverListRefreshToken and list:GetAttribute("ServerListOpen") ~= true then
			list.Visible = false
			scale.Scale = 1
			setServerListTransparency(list, 0, 0)
		end
	end)
end

local function closeServerListForTransition(root: ScreenGui)
	local list = findServerList(root)
	if not list or list:GetAttribute("ServerListOpen") ~= true then
		return
	end

	serverListRefreshToken += 1
	hideServerList(list, serverListRefreshToken)
end

local function refreshServerList(root: ScreenGui, list: ScrollingFrame)
	local template = list:FindFirstChild("Template")
	if not template or not template:IsA("GuiObject") then
		notify("Server List", "The server list template is missing.")
		return
	end
	disableTemplateScripts(template)

	local existingEntries: {[string]: GuiObject} = {}
	for _, child in ipairs(list:GetChildren()) do
		if child:IsA("GuiObject") and child ~= template and child:GetAttribute("ServerListEntry") == true then
			local key = child:GetAttribute("ServerListKey")
			if typeof(key) == "string" and key ~= "" then
				if existingEntries[key] then
					child:Destroy()
				else
					existingEntries[key] = child
				end
			else
				child:Destroy()
			end
		end
	end

	local ok, response = pcall(function()
		return ServerDirectory:InvokeServer("List")
	end)
	if not ok or typeof(response) ~= "table" or response.Ok ~= true then
		notify("Server List", if typeof(response) == "table" then response.Error else "Unable to load servers.")
		return
	end

	local seenEntries: {[string]: boolean} = {}
	local seenNames: {[string]: boolean} = {}
	for index, server in ipairs(response.Servers or {}) do
		local key = getServerListKey(server, index)
		local displayName = getDisplayServerName(server)
		if seenEntries[key] then
			continue
		end
		if seenNames[displayName] then
			continue
		end

		local entry = existingEntries[key]
		local isNewEntry = false
		seenEntries[key] = true
		seenNames[displayName] = true

		if not entry then
			entry = template:Clone()
			disableTemplateScripts(entry)
			entry.Name = "Server_" .. tostring(index)
			entry:SetAttribute("ServerListEntry", true)
			entry:SetAttribute("ServerListKey", key)
			entry.Parent = list
			isNewEntry = true
		end

		entry.Visible = true
		entry.LayoutOrder = index

		setText(entry, "ServerName", displayName)
		setText(entry, "ServerRegion", server.Region or "Unknown Region")
		setText(entry, "ServerInfo", string.format(
			"Players: %d/%d\nDominant Faction: %s\nServer Age: %s",
			server.PlayerCount or 0,
			server.MaxPlayers or 0,
			server.DominantFaction or "Unaffiliated",
			formatServerAge(server.AgeSeconds or 0)
		))

		local joinButton = entry:FindFirstChild("JoinButton", true)
		if joinButton and joinButton:IsA("GuiButton") then
			if server.JobId == response.CurrentJobId then
				joinButton.Active = false
				if joinButton:IsA("TextButton") then joinButton.Text = "CURRENT" end
			else
				joinButton.Active = true
				if joinButton:IsA("TextButton") then joinButton.Text = "JOIN" end
			end

			if isNewEntry then
				joinButton.MouseEnter:Connect(function()
					playMenuSound(root, "Hover")
				end)
				joinButton.MouseButton1Click:Connect(function()
					playMenuSound(root, "SelectIcon")
					local jobId = entry:GetAttribute("ServerListJobId")
					if typeof(jobId) ~= "string" or jobId == "" then
						notify("Server Join Failed", "That server is no longer available.")
						return
					end

					local joined, result = pcall(function()
						return ServerDirectory:InvokeServer("Join", jobId)
					end)
					if not joined or typeof(result) ~= "table" or result.Ok ~= true then
						notify("Server Join Failed", if typeof(result) == "table" then result.Error else "Unable to join that server.")
					end
				end)
			end
		end

		entry:SetAttribute("ServerListJobId", server.JobId)

		if isNewEntry then
			animateServerListEntry(entry, index)
		end
	end

	for key, entry in pairs(existingEntries) do
		if not seenEntries[key] then
			entry:Destroy()
		end
	end

	local layout = list:FindFirstChildOfClass("UIListLayout")
	if layout then
		list.CanvasSize = UDim2.fromOffset(0, layout.AbsoluteContentSize.Y)
	end
end

local function bindServerList(root: ScreenGui)
	if serverListConnection then return end

	local list = findServerList(root)
	if not list then
		warn("[MenuUI] Missing MenuUI.ServerList ScrollingFrame.")
		return
	end

	local button = findServerListButton(root, list)
	if not button then
		warn("[MenuUI] Missing SERVER LIST menu button.")
		return
	end

	local template = list:FindFirstChild("Template")
	if template and template:IsA("GuiObject") then
		disableTemplateScripts(template)
		template.Visible = false
	else
		warn("[MenuUI] Missing MenuUI.ServerList.Template.")
	end
	list.Visible = false
	list:SetAttribute("ServerListOpen", false)

	button.MouseEnter:Connect(function()
		playMenuSound(root, "Hover")
	end)
	serverListConnection = button.MouseButton1Click:Connect(function()
		playMenuSound(root, "SelectIcon")
		serverListRefreshToken += 1
		local token = serverListRefreshToken
		if list:GetAttribute("ServerListOpen") ~= true then
			showServerList(list)
			refreshServerList(root, list)
			setServerListTransparency(list, 0, 0.2)
			task.spawn(function()
				while list:GetAttribute("ServerListOpen") == true and token == serverListRefreshToken do
					task.wait(10)
					if list:GetAttribute("ServerListOpen") == true and token == serverListRefreshToken then
						refreshServerList(root, list)
					end
				end
			end)
		else
			hideServerList(list, token)
		end
	end)
end

local function stopCustomizationSounds()
	for _, connection in ipairs(customizationSoundConnections) do
		connection:Disconnect()
	end
	table.clear(customizationSoundConnections)
end

local function tweenCreatorMusic(root: Instance, play: boolean)
	local music = getMenuSound(root, "CreatorMusic")
	if not music then
		return
	end

	creatorMusic = music
	if SoundManager and typeof(SoundManager.SetSoundGroup) == "function" then
		SoundManager:SetSoundGroup(music, "Music")
	end
	if play then
		music.Volume = 0
		music:Play()
		tween(music, {Volume = 1}, 1)
	else
		local fadeOut = tween(music, {Volume = 0}, 0.6)
		fadeOut.Completed:Connect(function()
			if music.Volume <= 0.01 then
				music:Stop()
			end
		end)
	end
end

local function bindCustomizationSounds(root: ScreenGui, menu: any, navButtons: {[string]: GuiButton}, main: Instance, onComplete: (() -> ())?)
	stopCustomizationSounds()

	for _, button in pairs(navButtons) do
		table.insert(customizationSoundConnections, button.MouseEnter:Connect(function()
			playMenuSound(root, "Hover")
		end))
		table.insert(customizationSoundConnections, button.MouseButton1Click:Connect(function()
			playMenuSound(root, "SelectIcon")
		end))
	end

	local completeButton = main:FindFirstChild("Finish", true) or main:FindFirstChild("Complete", true)
	if completeButton and completeButton:IsA("GuiButton") then
		table.insert(customizationSoundConnections, completeButton.MouseEnter:Connect(function()
			playMenuSound(root, "Hover")
		end))
		table.insert(customizationSoundConnections, completeButton.MouseButton1Click:Connect(function()
			playMenuSound(root, "Complete")
			tweenCreatorMusic(root, false)
			if onComplete then
				onComplete()
			end
		end))
	end

	if menu then
		table.insert(customizationSoundConnections, menu.OnItemHover:Connect(function()
			playMenuSound(root, "Hover")
		end))
		table.insert(customizationSoundConnections, menu.OnItemSelected:Connect(function()
			playMenuSound(root, "SelectCard")
		end))
	end
end

local function getOrCreateBlackScreen(root: ScreenGui)
	local playerGui = root.Parent
	local transitionGui = playerGui and playerGui:FindFirstChild("CustomizationTransition")
	if not transitionGui and playerGui then
		transitionGui = Instance.new("ScreenGui")
		transitionGui.Name = "CustomizationTransition"
		transitionGui.IgnoreGuiInset = true
		transitionGui.ResetOnSpawn = false
		transitionGui.DisplayOrder = 10000
		transitionGui.Parent = playerGui
	end

	if transitionGui and transitionGui:IsA("ScreenGui") then
		transitionGui.Enabled = true
	end

	local black = transitionGui and transitionGui:FindFirstChild("BlackScreen")
	if black and black:IsA("Frame") then
		return black
	end

	black = Instance.new("Frame")
	black.Name = "BlackScreen"
	black.BackgroundColor3 = Color3.new(0, 0, 0)
	black.BackgroundTransparency = 1
	black.BorderSizePixel = 0
	black.Size = UDim2.fromScale(1, 1)
	black.Position = UDim2.fromScale(0, 0)
	black.ZIndex = 10000
	black.Parent = transitionGui or root

	return black
end

local function finishCustomization(root: ScreenGui, ctx: any)
	if root:GetAttribute("CompletingCustomization") == true then
		return
	end
	root:SetAttribute("CompletingCustomization", true)

	local black = getOrCreateBlackScreen(root)
	black.Visible = true
	black.ZIndex = 10000
	tweenCreatorMusic(root, false)
	tween(black, {BackgroundTransparency = 0}, FADE_TIME).Completed:Wait()

	stopCustomizationSounds()
	stopHidingOtherPlayers()
	if dragConnection then
		dragConnection:Disconnect()
		dragConnection = nil
	end
	for _, connection in ipairs(rotationConnections) do
		connection:Disconnect()
	end
	table.clear(rotationConnections)

	local completed = false
	local completionConnection: RBXScriptConnection? = nil
	completionConnection = PlayerSession.OnClientEvent:Connect(function(action)
		if action == "CustomizationComplete" then
			completed = true
			if completionConnection then
				completionConnection:Disconnect()
				completionConnection = nil
			end
		end
	end)

	PlayerSession:FireServer("CompleteCustomization")

	local start = os.clock()
	while not completed and os.clock() - start < 5 do
		task.wait()
	end

	if completionConnection then
		completionConnection:Disconnect()
	end

	local player = Players.LocalPlayer
	local character = player.Character or player.CharacterAdded:Wait()
	local humanoid = character:WaitForChild("Humanoid", 5)

	CameraHelper.StopCurrentTween()
	CameraHelper.SetMode(false)
	workspace.CurrentCamera.CameraType = Enum.CameraType.Custom
	if humanoid and humanoid:IsA("Humanoid") then
		workspace.CurrentCamera.CameraSubject = humanoid
	end
	StateManager:SetClientState("Action", false)

	local primaryUI = ctx.playerGui:WaitForChild("PrimaryUI")
	primaryUI:SetAttribute("WasEnabled", true)

	task.wait(0.2)
	primaryUI.Enabled = true
	ctx.setUIVisible(true, FADE_TIME, true)
	root.Enabled = false
	root:SetAttribute("CompletingCustomization", false)

	task.delay(FADE_TIME + 0.1, function()
		if root:GetAttribute("CompletingCustomization") ~= true then
			ctx.setUIVisible(true, 0.05, true)
		end
	end)

	local fadeOut = tween(black, {BackgroundTransparency = 1}, FADE_TIME)
	fadeOut.Completed:Connect(function()
		local transitionGui = black:FindFirstAncestorOfClass("ScreenGui")
		if transitionGui then
			transitionGui.Enabled = false
		end
	end)
end

local function applyShine(logo: ImageLabel)
	local gradient = logo:FindFirstChildOfClass("UIGradient")
	if not gradient then return end
	gradient.Offset = Vector2.new(-1, 0)
	local tweenInfo = TweenInfo.new(2.5, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1)
	TweenService:Create(gradient, tweenInfo, {Offset = Vector2.new(1, 0)}):Play()
end

local function startRotations(root: Instance)
	for _, obj in ipairs(root:GetDescendants()) do
		if obj.Name == "Circle" and obj:IsA("GuiObject") then
			local speed = math.random(10, 40)
			local dir = math.random() > 0.5 and 1 or -1
			local conn = RunService.RenderStepped:Connect(function(dt)
				obj.Rotation += speed * dir * dt
			end)
			table.insert(rotationConnections, conn)
		end
	end
end

local function stopRotations()
	for _, c in ipairs(rotationConnections) do c:Disconnect() end
	table.clear(rotationConnections)
end

local function getMenuCameraParts(cameraName: string)
	local assets = ReplicatedStorage:WaitForChild("Assets")
	local menuCameraParts = assets:WaitForChild("MenuCameraParts")
	return menuCameraParts:WaitForChild(cameraName)
end

local function getCustomizationCameraParts()
	local customizationFolder = getMenuCameraParts("Customization")
	local startPart = customizationFolder:WaitForChild("Start") :: BasePart
	local endPart = customizationFolder:FindFirstChild("End") :: BasePart?

	return customizationFolder, startPart, endPart
end

local function setMenuHidden(root: ScreenGui)
	local textGroup = root:FindFirstChild("Text", true)
	if textGroup and textGroup:IsA("CanvasGroup") then textGroup.GroupTransparency = 1 end
	local orbitals = root:FindFirstChild("Orbitals", true)
	if orbitals and orbitals:IsA("CanvasGroup") then orbitals.GroupTransparency = 1 end
	local vignette = root:FindFirstChild("Vignette", true)
	if vignette then
		if vignette:IsA("Frame") then
			vignette.BackgroundTransparency = 0.03
		elseif vignette:IsA("ImageLabel") or vignette:IsA("ImageButton") then
			vignette.ImageTransparency = 0.03
		end
	end
end

local function getLiveMenuRoot(playerGui: PlayerGui, fallback: ScreenGui): ScreenGui
	local liveRoot = playerGui:FindFirstChild("MenuUI")
	if liveRoot and liveRoot:IsA("ScreenGui") then
		MenuUI._root = liveRoot
		return liveRoot
	end

	MenuUI._root = fallback
	return fallback
end

local function resetMainMenuVisuals(root: ScreenGui)
	local logo = root:FindFirstChild("Logo", true)
	if logo and logo:IsA("GuiObject") then
		logo.Visible = false
		if logo:IsA("ImageLabel") or logo:IsA("ImageButton") then
			logo.ImageTransparency = 1
		end
	end

	local textGroup = root:FindFirstChild("Text", true)
	if textGroup and textGroup:IsA("GuiObject") then
		textGroup.Visible = true
		if textGroup:IsA("CanvasGroup") then
			textGroup.GroupTransparency = 0
		end
	end

	local orbitals = root:FindFirstChild("Orbitals", true)
	if orbitals and orbitals:IsA("GuiObject") then
		orbitals.Visible = true
		if orbitals:IsA("CanvasGroup") then
			orbitals.GroupTransparency = 0
		end
	end

	local beginButton = root:FindFirstChild("BEGIN", true)
	if beginButton and beginButton:IsA("GuiButton") then
		beginButton.Visible = true
		beginButton.Active = true
	end

	local serverList = root:FindFirstChild("ServerList", true)
	if serverList and serverList:IsA("GuiObject") then
		serverList.Visible = false
	end
end

local function setButtonTransparency(button: GuiObject, transparency: number)
	button.BackgroundTransparency = transparency

	if button:IsA("TextButton") or button:IsA("TextLabel") or button:IsA("TextBox") then
		button.TextTransparency = transparency
		button.TextStrokeTransparency = 1
	end

	if button:IsA("ImageButton") or button:IsA("ImageLabel") then
		button.ImageTransparency = transparency
	end

	for _, obj in ipairs(button:GetDescendants()) do
		if obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("TextBox") then
			obj.TextTransparency = transparency
			obj.TextStrokeTransparency = 1
		elseif obj:IsA("ImageLabel") or obj:IsA("ImageButton") then
			obj.ImageTransparency = transparency
		elseif obj:IsA("GuiObject") then
			obj.BackgroundTransparency = math.max(obj.BackgroundTransparency, transparency)
		elseif obj:IsA("UIStroke") then
			obj.Transparency = transparency
		end
	end
end

local function tweenButtonTransparency(button: GuiObject, transparency: number, time: number)
	local props: {[string]: any} = {
		BackgroundTransparency = transparency
	}

	if button:IsA("TextButton") or button:IsA("TextLabel") or button:IsA("TextBox") then
		props.TextTransparency = transparency
	end

	if button:IsA("ImageButton") or button:IsA("ImageLabel") then
		props.ImageTransparency = transparency
	end

	tween(button, props, time)

	for _, obj in ipairs(button:GetDescendants()) do
		local childProps: {[string]: any} = {}

		if obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("TextBox") then
			childProps.TextTransparency = transparency
		elseif obj:IsA("ImageLabel") or obj:IsA("ImageButton") then
			childProps.ImageTransparency = transparency
		elseif obj:IsA("UIStroke") then
			childProps.Transparency = transparency
		end

		if next(childProps) then
			tween(obj, childProps, time)
		end
	end
end

local function getOrCreateNavButton(buttonContainer: Instance, name: string, order: number)
	local existing = buttonContainer:FindFirstChild(name)
	if existing and existing:IsA("GuiButton") then
		return existing
	end

	if not buttonContainer:IsA("GuiObject") then
		error("ButtonContainer must be a GuiObject")
	end

	local button = Instance.new("TextButton")
	button.Name = name
	button.Text = name
	button.AutoButtonColor = false
	button.AnchorPoint = Vector2.new(0, 0.5)
	button.Position = UDim2.new(0, 0, 0, 48 + ((order - 1) * 56))
	button.Size = UDim2.fromOffset(150, 42)
	button.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
	button.BackgroundTransparency = 0.2
	button.TextColor3 = Color3.fromRGB(255, 255, 255)
	button.TextSize = 16
	button.Font = Enum.Font.GothamMedium
	button.Parent = buttonContainer

	return button
end

local function getNavigationButtons(buttonContainer: Instance)
	local buttons: {[string]: GuiButton} = {}

	for order, name in ipairs(NAV_ORDER) do
		buttons[name] = getOrCreateNavButton(buttonContainer, name, order)
	end

	return buttons
end

local function revealNavigationButtons(buttons: {[string]: GuiButton}, originalProps: {[Instance]: {[string]: any}})
	for index, name in ipairs(NAV_ORDER) do
		local button = buttons[name]
		local finalPosition = button.Position
		local buttonWidth = button.AbsoluteSize.X
		local containerLeft = 0
		local parent = button.Parent
		if parent and parent:IsA("GuiObject") then
			containerLeft = parent.AbsolutePosition.X
		end
		local offscreenOffset = -(containerLeft + buttonWidth + 24)
		local savedButtonProps = originalProps[button]
		local buttonProps: {[string]: any} = {
			BackgroundTransparency = savedButtonProps and savedButtonProps.BackgroundTransparency or button.BackgroundTransparency
		}
		local descendantProps: {[Instance]: {[string]: any}} = {}

		if button:IsA("TextButton") then
			buttonProps.TextTransparency = savedButtonProps and savedButtonProps.TextTransparency or button.TextTransparency
		elseif button:IsA("ImageButton") then
			buttonProps.ImageTransparency = savedButtonProps and savedButtonProps.ImageTransparency or button.ImageTransparency
		end

		for _, obj in ipairs(button:GetDescendants()) do
			local savedProps = originalProps[obj]
			local props: {[string]: any} = {}

			if obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("TextBox") then
				props.TextTransparency = savedProps and savedProps.TextTransparency or obj.TextTransparency
				props.BackgroundTransparency = savedProps and savedProps.BackgroundTransparency or obj.BackgroundTransparency
			elseif obj:IsA("ImageLabel") or obj:IsA("ImageButton") then
				props.ImageTransparency = savedProps and savedProps.ImageTransparency or obj.ImageTransparency
				props.BackgroundTransparency = savedProps and savedProps.BackgroundTransparency or obj.BackgroundTransparency
			elseif obj:IsA("GuiObject") then
				props.BackgroundTransparency = savedProps and savedProps.BackgroundTransparency or obj.BackgroundTransparency
			elseif obj:IsA("UIStroke") then
				props.Transparency = savedProps and savedProps.Transparency or obj.Transparency
			end

			if next(props) then
				descendantProps[obj] = props
			end
		end

		button.Visible = true
		button.Position = finalPosition + UDim2.fromOffset(offscreenOffset, 0)
		setButtonTransparency(button, 1)

		task.delay((index - 1) * 0.08, function()
			if button.Parent then
				tween(button, {Position = finalPosition}, 0.45)
				tween(button, buttonProps, 0.45)

				for obj, props in pairs(descendantProps) do
					if obj.Parent then
						tween(obj, props, 0.45)
					end
				end
			end
		end)
	end
end

local function findCustomizationParts(root: ScreenGui)
	local main = root:FindFirstChild("MainScreen") or root:FindFirstChild("MenuScreen") or root:WaitForChild("MainScreen")
	local buttonContainer = main:FindFirstChild("ButtonContainer") or main:FindFirstChild("ButtonCinatainer") or main:WaitForChild("ButtonContainer")

	local originFrame = main:WaitForChild("OriginFrame")
	local clothingFrame = main:WaitForChild("ClothingFrame")
	local raceFrame = main:WaitForChild("RaceFrame")

	return main, buttonContainer, originFrame, clothingFrame, raceFrame
end

local function setCustomizationLayering(root: ScreenGui, main: Instance)
	local viewportFrame = root:FindFirstChild("ViewportFrame")
	if viewportFrame and viewportFrame:IsA("GuiObject") then
		viewportFrame.ZIndex = 50
	end

	for _, frameName in ipairs({"OriginFrame", "ClothingFrame", "RaceFrame"}) do
		local frame = main:FindFirstChild(frameName)
		if frame and frame:IsA("GuiObject") then
			frame.ZIndex = 10
		end

		local cardContainer = frame and frame:FindFirstChild("CardContainer")
		if cardContainer and cardContainer:IsA("GuiObject") then
			cardContainer.ZIndex = 10

			for _, descendant in ipairs(cardContainer:GetDescendants()) do
				if descendant:IsA("GuiObject") then
					descendant.ZIndex = math.min(descendant.ZIndex, 20)
				end
			end
		end
	end
end

local function captureCustomizationProps(main: Instance)
	local props: {[Instance]: {[string]: any}} = {}
	local targets = {main}

	for _, obj in ipairs(main:GetDescendants()) do
		table.insert(targets, obj)
	end

	for _, obj in ipairs(targets) do
		local itemProps: {[string]: any} = {}

		if obj:IsA("GuiObject") then
			itemProps.Visible = obj.Visible
			itemProps.BackgroundTransparency = obj.BackgroundTransparency
		end

		if obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("TextBox") then
			itemProps.TextTransparency = obj.TextTransparency
			itemProps.TextStrokeTransparency = obj.TextStrokeTransparency
		end

		if obj:IsA("ImageLabel") or obj:IsA("ImageButton") then
			itemProps.ImageTransparency = obj.ImageTransparency
		end

		if obj:IsA("CanvasGroup") then
			itemProps.GroupTransparency = obj.GroupTransparency
		end

		if obj:IsA("UIStroke") then
			itemProps.Transparency = obj.Transparency
		end

		if next(itemProps) then
			props[obj] = itemProps
		end
	end

	return props
end

local function setCustomizationHidden(props: {[Instance]: {[string]: any}})
	for obj, itemProps in pairs(props) do
		if obj:IsA("GuiObject") then
			obj.Visible = itemProps.Visible
			obj.BackgroundTransparency = 1
		end

		if obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("TextBox") then
			obj.TextTransparency = 1
			obj.TextStrokeTransparency = 1
		end

		if obj:IsA("ImageLabel") or obj:IsA("ImageButton") then
			obj.ImageTransparency = 1
		end

		if obj:IsA("CanvasGroup") then
			obj.GroupTransparency = 1
		end

		if obj:IsA("UIStroke") then
			obj.Transparency = 1
		end
	end
end

local function tweenCustomizationToOriginal(props: {[Instance]: {[string]: any}}, time: number)
	for obj, itemProps in pairs(props) do
		local tweenProps: {[string]: any} = {}

		if obj:IsA("GuiObject") then
			obj.Visible = itemProps.Visible
			tweenProps.BackgroundTransparency = itemProps.BackgroundTransparency
		end

		if obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("TextBox") then
			tweenProps.TextTransparency = itemProps.TextTransparency
			tweenProps.TextStrokeTransparency = itemProps.TextStrokeTransparency
		end

		if obj:IsA("ImageLabel") or obj:IsA("ImageButton") then
			tweenProps.ImageTransparency = itemProps.ImageTransparency
		end

		if obj:IsA("CanvasGroup") then
			tweenProps.GroupTransparency = itemProps.GroupTransparency
		end

		if obj:IsA("UIStroke") then
			tweenProps.Transparency = itemProps.Transparency
		end

		if next(tweenProps) then
			tween(obj, tweenProps, time)
		end
	end
end

local function withoutNavigationProps(props: {[Instance]: {[string]: any}}, buttons: {[string]: GuiButton})
	local filtered: {[Instance]: {[string]: any}} = {}

	for obj, itemProps in pairs(props) do
		local isNavigationObject = false

		for _, button in pairs(buttons) do
			if obj == button or obj:IsDescendantOf(button) then
				isNavigationObject = true
				break
			end
		end

		if not isNavigationObject then
			filtered[obj] = itemProps
		end
	end

	return filtered
end

local function getCharacterDisplayName(character: Model, characterData: any?)
	local info = typeof(characterData) == "table" and characterData.Info or nil
	local firstName = info and info.Name
	local surname = info and info.Surname
	local parts = {}

	if typeof(firstName) == "string" and firstName ~= "" then
		table.insert(parts, firstName)
	end

	if typeof(surname) == "string" and surname ~= "" then
		table.insert(parts, surname)
	end

	if #parts == 0 then
		return character.Name
	end

	return table.concat(parts, " ")
end

local function prepareCustomizationHeader(main: Instance, character: Model, characterData: any?)
	local characterName = main:FindFirstChild("CharacterName") or main:FindFirstChild("CharacterName", true)
	local title = main:FindFirstChild("TiTle") or main:FindFirstChild("Title") or main:FindFirstChild("TiTle", true) or main:FindFirstChild("Title", true)

	if characterName and characterName:IsA("TextLabel") then
		characterName.Text = getCharacterDisplayName(character, characterData)
	end

	if characterName and characterName:IsA("GuiObject") then
		characterName.Visible = true
	end

	if title and title:IsA("GuiObject") then
		title.Visible = true
	end
end

local function tweenTextVisible(label: TextLabel, visible: boolean)
	label.Visible = true
	tween(label, {TextTransparency = visible and 0 or 1}, 0.5)

	local stroke = label:FindFirstChildOfClass("UIStroke")
	if stroke then
		tween(stroke, {Transparency = visible and 0 or 1}, 0.5)
	end
end

local function tweenTextGroupVisible(root: Instance, names: {string}, visible: boolean)
	for _, name in ipairs(names) do
		local label = root:FindFirstChild(name)
		if label and label:IsA("TextLabel") then
			tweenTextVisible(label, visible)
		end
	end
end

local function tweenClothingLabelsVisible(clothingFrame: Instance, visible: boolean)
	tweenTextGroupVisible(clothingFrame, {"Index", "ArmorName"}, visible)
end

local function tweenRaceLabelsVisible(raceFrame: Instance, visible: boolean)
	tweenTextGroupVisible(raceFrame, {"Race", "Description", "Stats"}, visible)
end

local function setInstanceFade(instance: Instance, transparency: number)
	if instance:IsA("GuiObject") then
		instance.Visible = true
	end

	if instance:IsA("Frame") or instance:IsA("TextButton") or instance:IsA("ImageButton") then
		instance.BackgroundTransparency = transparency
	end

	if instance:IsA("TextLabel") or instance:IsA("TextButton") or instance:IsA("TextBox") then
		instance.TextTransparency = transparency
		instance.TextStrokeTransparency = transparency
	end

	if instance:IsA("ImageLabel") or instance:IsA("ImageButton") then
		instance.ImageTransparency = transparency
	end

	if instance:IsA("UIStroke") then
		instance.Transparency = transparency
	end
end

local function tweenInstanceFade(instance: Instance, transparency: number, time: number)
	local tweenProps: {[string]: any} = {}

	if instance:IsA("Frame") or instance:IsA("TextButton") or instance:IsA("ImageButton") then
		tweenProps.BackgroundTransparency = transparency
	end

	if instance:IsA("TextLabel") or instance:IsA("TextButton") or instance:IsA("TextBox") then
		tweenProps.TextTransparency = transparency
		tweenProps.TextStrokeTransparency = transparency
	end

	if instance:IsA("ImageLabel") or instance:IsA("ImageButton") then
		tweenProps.ImageTransparency = transparency
	end

	if instance:IsA("UIStroke") then
		tweenProps.Transparency = transparency
	end

	if next(tweenProps) then
		tween(instance, tweenProps, time)
	end
end

local function fadeCompleteButtonIn(main: Instance)
	local completeButton = main:FindFirstChild("Finish", true) or main:FindFirstChild("Complete", true)
	if not completeButton then
		return
	end

	setInstanceFade(completeButton, 1)
	for _, descendant in ipairs(completeButton:GetDescendants()) do
		setInstanceFade(descendant, 1)
	end

	task.delay(0.15, function()
		if not completeButton.Parent then
			return
		end

		tweenInstanceFade(completeButton, 0, 0.55)
		for _, descendant in ipairs(completeButton:GetDescendants()) do
			tweenInstanceFade(descendant, 0, 0.55)
		end
	end)
end

local function updateClothingLabels(clothingFrame: Instance, menu: any)
	local indexLabel = clothingFrame:FindFirstChild("Index")
	local nameLabel = clothingFrame:FindFirstChild("ArmorName")

	if not indexLabel or not indexLabel:IsA("TextLabel") or not nameLabel or not nameLabel:IsA("TextLabel") then
		return
	end

	local clothingCards = menu.CardOrder and menu.CardOrder.Clothing
	if not clothingCards or #clothingCards == 0 then
		indexLabel.Text = "0 | 0"
		nameLabel.Text = ""
		return
	end

	local index = math.clamp(menu.LastIndexes.Clothing or 1, 1, #clothingCards)
	local cardData = clothingCards[index]
	local data = cardData and cardData.Data

	indexLabel.Text = tostring(index) .. " | " .. tostring(#clothingCards)
	nameLabel.Text = data and data.Name or ""

	tweenTextVisible(indexLabel, true)
	tweenTextVisible(nameLabel, true)
end

local function getCurrentRaceCardData(menu: any)
	local raceCards = menu and menu.CardOrder and menu.CardOrder.Race
	if not raceCards or #raceCards == 0 then
		return nil, 0, 0
	end

	local index = math.clamp(menu.LastIndexes.Race or 1, 1, #raceCards)
	local cardData = raceCards[index]
	return cardData and cardData.Data or nil, index, #raceCards
end

local function updateRaceLabels(raceFrame: Instance, menu: any, data: any?)
	local raceLabel = raceFrame:FindFirstChild("Race")
	local descriptionLabel = raceFrame:FindFirstChild("Description")
	local statsLabel = raceFrame:FindFirstChild("Stats")
	local currentData = data or getCurrentRaceCardData(menu)
	local raceInfo = currentData and findRaceInfo(currentData)

	if raceLabel and raceLabel:IsA("TextLabel") then
		raceLabel.Text = raceInfo and getRaceName(raceInfo) or (currentData and currentData.Name) or ""
		tweenTextVisible(raceLabel, true)
	end

	if descriptionLabel and descriptionLabel:IsA("TextLabel") then
		descriptionLabel.Text = currentData and (currentData.Description or currentData.Desc) or (raceInfo and getRaceDescription(raceInfo)) or ""
		tweenTextVisible(descriptionLabel, true)
	end

	if statsLabel and statsLabel:IsA("TextLabel") then
		statsLabel.Text = currentData and currentData.Stats or (raceInfo and formatRaceStats(raceInfo)) or ""
		tweenTextVisible(statsLabel, true)
	end
end

local function replaceMenuSection(menu: any, sectionId: string, sectionConfig: {[string]: any})
	if menu.Cards and menu.Cards[sectionId] then
		for _, cardData in pairs(menu.Cards[sectionId]) do
			local view = cardData.View
			if view and view.Parent then
				view:Destroy()
			end
		end
	end

	menu.Sections[sectionId] = sectionConfig
	menu.Cards[sectionId] = {}
	menu.CardOrder[sectionId] = {}
	menu.LastIndexes[sectionId] = 1
	menu.State.SelectedItems[sectionId] = nil
	menu:BuildSection(sectionId, sectionConfig)
end

local function getSectionModulesRoot()
	local modulesRoot = script:FindFirstChild("Sections") or script:FindFirstChild("MenuSections")
	if not modulesRoot then
		error("Missing menu section modules folder. Expected a Folder named Sections under this MenuUI script.", 3)
	end

	return modulesRoot
end

local function loadSectionModule(sectionId: string)
	local modulesRoot = getSectionModulesRoot()
	local moduleScript = modulesRoot:FindFirstChild(sectionId)
	if not moduleScript or not moduleScript:IsA("ModuleScript") then
		error("No corresponding menu section module found for " .. sectionId .. ". Expected script.Sections." .. sectionId .. ".", 3)
	end

	local sectionModule = require(moduleScript)
	if typeof(sectionModule) ~= "table" or typeof(sectionModule.Build) ~= "function" then
		error("Menu section module " .. sectionId .. " must return a table with a Build(context) function.", 3)
	end

	return sectionModule
end

local function buildSectionContext(root: ScreenGui, main: Instance, frames: {[string]: Instance}, player: Player, character: Model, characterData: any?, previewCharacter: Model?)
	local context: any = {}
	context.Root = root
	context.Main = main
	context.Frames = frames
	context.Player = player
	context.Character = character
	context.CharacterData = characterData
	context.PreviewCharacter = previewCharacter
	context.PlayerSession = PlayerSession
	context.DirtySections = {}
	context.RefreshCharacterData = function()
		local latestCharacterData = getServerCharacterData()
		if latestCharacterData then
			context.CharacterData = latestCharacterData
		end

		return context.CharacterData
	end
	context.GetPreviewCharacter = function()
		return customizationCharacterClone
	end
	context.SetPreviewCharacter = function(model: Model?)
		customizationCharacterClone = model
		context.PreviewCharacter = model
		if customizationMenu and model then
			for _, section in pairs(customizationMenu.Sections) do
				section.PreviewCharacter = model
			end
		end
	end
	context.SetViewportFocus = function(mode: string)
		local viewportFrame = root:FindFirstChild("ViewportFrame")
		if not viewportFrame or not viewportFrame:IsA("ViewportFrame") then
			return
		end

		if mode == "Cards" then
			viewportFrame.ZIndex = 5
			if main:IsA("GuiObject") then
				main.ZIndex = 20
			end

			local originFrame = frames.Origin
			local originContainer = originFrame and originFrame:FindFirstChild("CardContainer")
			for _, layer in ipairs({originFrame, originContainer}) do
				if layer and layer:IsA("GuiObject") then
					layer.ZIndex = 95
				end
			end

			if originContainer then
				for _, descendant in ipairs(originContainer:GetDescendants()) do
					if descendant:IsA("GuiObject") then
						descendant.ZIndex = math.max(descendant.ZIndex, 95)
					end
				end
			end

			tween(viewportFrame, {ImageTransparency = 0}, 0.2)
			viewportFrame.Ambient = Color3.fromRGB(230, 230, 230)
			viewportFrame.LightColor = Color3.fromRGB(255, 255, 255)
		else
			viewportFrame.ZIndex = 50
			if main:IsA("GuiObject") then
				main.ZIndex = 10
			end
			tween(viewportFrame, {ImageTransparency = 0}, 0.35)
			viewportFrame.Ambient = Color3.fromRGB(230, 230, 230)
			viewportFrame.LightColor = Color3.fromRGB(255, 255, 255)
		end
	end
	context.RebuildSection = function(sectionId: string)
		if not customizationMenu then
			return
		end

		local sectionModule = customizationSectionModules[sectionId]
		if not sectionModule then
			error("No loaded menu section module for rebuild section " .. sectionId .. ".", 2)
		end

		replaceMenuSection(customizationMenu, sectionId, sectionModule.Build(context))
		context.DirtySections[sectionId] = nil
	end
	context.MarkSectionDirty = function(sectionId: string)
		context.DirtySections[sectionId] = true
	end
	context.RebuildSectionIfDirty = function(sectionId: string)
		if context.DirtySections[sectionId] then
			context.RebuildSection(sectionId)
		end
	end
	context.RebuildPreviewSections = function(exceptSectionId: string?)
		if not customizationMenu then
			return
		end

		for sectionId, section in pairs(customizationMenu.Sections) do
			if sectionId ~= exceptSectionId and section.PreviewCharacter then
				context.MarkSectionDirty(sectionId)
			end
		end
	end
	context.Helpers = {
		GetOrigins = function()
			return OriginsList
		end,
		GetStarterArmorItems = getStarterArmorItems,
		GetRaceItems = getRaceItems,
		ApplyArmorToCharacter = applyArmorToCharacter,
		ApplyRaceToCharacter = applyRaceToCharacter,
		UpdateClothingLabels = updateClothingLabels,
		UpdateRaceLabels = updateRaceLabels,
		FadeClothingLabels = tweenClothingLabelsVisible,
		FadeRaceLabels = tweenRaceLabelsVisible,
	}

	return context
end

local function buildCustomizationSections(frames: {[string]: Instance}, context: any)
	local sections: {[string]: any} = {}
	local modules: {[string]: any} = {}

	for sectionId, frame in pairs(frames) do
		if frame then
			local sectionModule = loadSectionModule(sectionId)
			modules[sectionId] = sectionModule
			sections[sectionId] = sectionModule.Build(context)
		end
	end

	return sections, modules
end

local function waitForCharacterCopyReady(character: Model)
	character:WaitForChild("Humanoid", 5)
	character:WaitForChild("Head", 5)

	local start = os.clock()
	while os.clock() - start < 1.5 do
		local hasAppearanceItem = false
		for _, child in ipairs(character:GetChildren()) do
			if child:IsA("Accessory") or child:IsA("Shirt") or child:IsA("Pants") or child:IsA("ShirtGraphic") or child:IsA("BodyColors") or isCustomAppearanceChild(child) then
				hasAppearanceItem = true
				break
			end
		end

		if hasAppearanceItem then
			break
		end

		RunService.RenderStepped:Wait()
	end

	for _ = 1, 8 do
		RunService.RenderStepped:Wait()
	end
end

local function setupCustomizationViewportCharacter(root: ScreenGui, character: Model, cameraCFrame: CFrame, forceCopy: boolean?)
	local viewportFrame = root:FindFirstChild("ViewportFrame")
	if not viewportFrame or not viewportFrame:IsA("ViewportFrame") then
		return nil
	end

	local worldModel = viewportFrame:FindFirstChild("WorldModel")
	if not worldModel then
		worldModel = Instance.new("WorldModel")
		worldModel.Name = "WorldModel"
		worldModel.Parent = viewportFrame
	end

	local clone = worldModel:FindFirstChild("ViewportCharacter")
	if forceCopy and clone then
		clone:Destroy()
		clone = nil
	end

	if not clone or not clone:IsA("Model") then
		waitForCharacterCopyReady(character)
		character.Archivable = true
		clone = character:Clone()
		clone.Name = "ViewportCharacter"
		clone.Parent = worldModel
		clone:PivotTo(character:GetPivot())
	end

	local currentPivot = clone:GetPivot()
	copyCharacterAppearance(character, clone)
	prepareViewportCharacter(clone)
	local sourcePivot = character:GetPivot()
	local currentRotation = currentPivot - currentPivot.Position
	local raisedPosition = sourcePivot.Position + Vector3.new(0, CUSTOMIZATION_VIEWPORT_Y_OFFSET, 0)
	clone:PivotTo(CFrame.new(raisedPosition) * currentRotation)
	playCustomizationIdleOnly(clone)

	local camera = viewportFrame.CurrentCamera
	if not camera then
		camera = Instance.new("Camera")
		camera.Parent = viewportFrame
		viewportFrame.CurrentCamera = camera
	end

	camera.CFrame = cameraCFrame
	camera.FieldOfView = 55
	viewportFrame.BackgroundTransparency = 1
	viewportFrame.Ambient = Color3.fromRGB(230, 230, 230)
	viewportFrame.LightColor = Color3.fromRGB(255, 255, 255)
	viewportFrame.LightDirection = Vector3.new(-0.4, -1, -0.6)

	customizationCharacterClone = clone
	return clone
end

local function refreshCustomizationViewportCharacter(root: ScreenGui, character: Model, cameraCFrame: CFrame, forceCopy: boolean?)
	return setupCustomizationViewportCharacter(root, character, cameraCFrame, forceCopy)
end

local function updateCustomizationCharacter(root: ScreenGui, character: Model, cameraCFrame: CFrame, armorItem: any?, forceCopy: boolean?)
	RunService.RenderStepped:Wait()
	keepOtherPlayersHidden()
	keepCharacterLocallyHidden(character)
	local previewCharacter = refreshCustomizationViewportCharacter(root, character, cameraCFrame, forceCopy)
	if armorItem and previewCharacter then
		applyArmorToCharacter(previewCharacter, armorItem)
	end
	return previewCharacter
end

local function openCustomizationMenu(ctx: any)
	local root = ctx.playerGui:WaitForChild("CharacterCustomization") :: ScreenGui
	local main, buttonContainer, originFrame, clothingFrame, raceFrame = findCustomizationParts(root)
	local navButtons = getNavigationButtons(buttonContainer)
	local player = Players.LocalPlayer
	local character = player.Character or player.CharacterAdded:Wait()
	local characterData = getServerCharacterData()
	if not characterData then
		warn("[MenuUI] Missing scoped customization payload from DataReady.")
	end
	local _, startPart = getCustomizationCameraParts()
	CameraHelper.StopCurrentTween()
	CameraHelper.SetMode(false)
	workspace.CurrentCamera.CameraType = Enum.CameraType.Scriptable
	workspace.CurrentCamera.CFrame = startPart.CFrame
	local previewCharacter = updateCustomizationCharacter(root, character, startPart.CFrame, nil, true)
	local savedRaceItem = getRaceItemFromCharacterData(characterData)
	if previewCharacter and savedRaceItem then
		applyRaceToCharacter(previewCharacter, savedRaceItem)
	end
	local sectionFrames = {
		Origin = originFrame,
		Clothing = clothingFrame,
		Race = raceFrame
	}
	customizationSectionContext = buildSectionContext(root, main, sectionFrames, player, character, characterData, previewCharacter)
	local sectionConfigs, sectionModules = buildCustomizationSections(sectionFrames, customizationSectionContext)
	customizationSectionModules = sectionModules

	setCustomizationLayering(root, main)
	prepareCustomizationHeader(main, character, characterData)

	if main:IsA("GuiObject") then
		main.Visible = true
	end

	if customizationMenu then
		customizationSectionContext.Menu = customizationMenu
		for sectionId, sectionConfig in pairs(sectionConfigs) do
			replaceMenuSection(customizationMenu, sectionId, sectionConfig)
		end
		if not customizationOriginalProps then
			customizationOriginalProps = captureCustomizationProps(main)
		end
		local originalProps = customizationOriginalProps :: {[Instance]: {[string]: any}}
		local nonNavigationProps = withoutNavigationProps(originalProps, navButtons)
		setCustomizationHidden(originalProps)
		root.Enabled = true
		customizationMenu:Open()
		customizationMenu:ClearSection()
		tweenCustomizationToOriginal(nonNavigationProps, FADE_TIME)
		fadeCompleteButtonIn(main)
		tweenCreatorMusic(root, true)
		bindCustomizationSounds(root, customizationMenu, navButtons, main, function()
			task.spawn(finishCustomization, root, ctx)
		end)
		task.delay(0.25, function()
			revealNavigationButtons(navButtons, originalProps)
		end)
		if enableViewportCharacterRotation then
			enableViewportCharacterRotation(root)
		end
		return customizationMenu
	end

	customizationMenu = Menu.new({
		Root = root,
		Navigation = {
			Origin = navButtons.Origin,
			Clothing = navButtons.Clothing,
			Race = navButtons.Race
		},
		Sections = sectionConfigs
	})
	customizationSectionContext.Menu = customizationMenu

	customizationOriginalProps = captureCustomizationProps(main)
	local originalProps = customizationOriginalProps :: {[Instance]: {[string]: any}}
	local nonNavigationProps = withoutNavigationProps(originalProps, navButtons)

	customizationMenu.OnItemSelected:Connect(function(sectionId: string, itemId: string, data: any, view: Instance, selectedIndex: number?, previousIndex: number?, direction: number?)
		local sectionModule = customizationSectionModules[sectionId]
		if not sectionModule then
			error("No loaded menu section module for selected section " .. sectionId .. ".", 2)
		end
		if typeof(sectionModule.OnSelected) == "function" then
			sectionModule.OnSelected(customizationSectionContext, itemId, data, view, selectedIndex, previousIndex, direction)
		end
	end)

	customizationMenu.OnSectionLeaving:Connect(function(sectionId: string)
		local sectionModule = customizationSectionModules[sectionId]
		if not sectionModule then
			return
		end
		if typeof(sectionModule.OnSectionLeaving) == "function" then
			sectionModule.OnSectionLeaving(customizationSectionContext)
		end
	end)

	customizationMenu.OnSectionChanged:Connect(function(sectionId: string)
		local sectionModule = customizationSectionModules[sectionId]
		if not sectionModule then
			error("No loaded menu section module for changed section " .. sectionId .. ".", 2)
		end
		if typeof(sectionModule.OnSectionChanged) == "function" then
			sectionModule.OnSectionChanged(customizationSectionContext)
		end
	end)

	setCustomizationHidden(originalProps)
	root.Enabled = true
	customizationMenu:Open()
	tweenCustomizationToOriginal(nonNavigationProps, FADE_TIME)
	fadeCompleteButtonIn(main)
	tweenCreatorMusic(root, true)
	bindCustomizationSounds(root, customizationMenu, navButtons, main, function()
		task.spawn(finishCustomization, root, ctx)
	end)
	task.delay(0.25, function()
		revealNavigationButtons(navButtons, originalProps)
	end)
	if enableViewportCharacterRotation then
		enableViewportCharacterRotation(root)
	end

	return customizationMenu
end

enableViewportCharacterRotation = function(root: ScreenGui)
	local viewportFrame = root:FindFirstChild("ViewportFrame")
	if not viewportFrame or not viewportFrame:IsA("ViewportFrame") then
		return
	end

	local isDragging = false
	local lastMousePos: Vector2? = nil

	if dragConnection then dragConnection:Disconnect() end

	dragConnection = UserInputService.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			local position = Vector2.new(input.Position.X, input.Position.Y)
			local viewportPosition = viewportFrame.AbsolutePosition
			local viewportSize = viewportFrame.AbsoluteSize
			local canRotate = position.X >= viewportPosition.X and position.X <= viewportPosition.X + viewportSize.X and position.Y >= viewportPosition.Y and position.Y <= viewportPosition.Y + viewportSize.Y

			if customizationMenu then
				local activeSection = customizationMenu.State.ActiveSection
				local section = activeSection and customizationMenu.Sections[activeSection]
				if section and section.MoveCardsOnDrag ~= false then
					local container = section.Container
					if container and container:IsA("GuiObject") then
						local containerPosition = container.AbsolutePosition
						local containerSize = container.AbsoluteSize
						if position.X >= containerPosition.X and position.X <= containerPosition.X + containerSize.X and position.Y >= containerPosition.Y and position.Y <= containerPosition.Y + containerSize.Y then
							return
						end
					end
				end

				if section and section.RotateCharacterOnDrag == true then
					local frame = section and section.Frame
					if not canRotate and frame and frame:IsA("GuiObject") then
						local framePosition = frame.AbsolutePosition
						local frameSize = frame.AbsoluteSize
						canRotate = position.X >= framePosition.X and position.X <= framePosition.X + frameSize.X and position.Y >= framePosition.Y and position.Y <= framePosition.Y + frameSize.Y
					end
				end
			end

			if not canRotate then
				return
			end

			isDragging = true
			lastMousePos = position
		end
	end)

	local endedConn = UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			isDragging = false
		end
	end)

	local updateConn = RunService.RenderStepped:Connect(function()
		if isDragging and customizationCharacterClone and customizationCharacterClone.Parent then
			local currentPos = UserInputService:GetMouseLocation()
			if lastMousePos then
				local deltaX = currentPos.X - lastMousePos.X
				customizationCharacterClone:PivotTo(customizationCharacterClone:GetPivot() * CFrame.Angles(0, math.rad(-deltaX * ROTATION_SPEED), 0))
			end
			lastMousePos = currentPos
		end
	end)

	if dragConnection then table.insert(rotationConnections, dragConnection) end
	table.insert(rotationConnections, endedConn)
	table.insert(rotationConnections, updateConn)
end

local function showMenu(root: ScreenGui, ctx: any)
	if isActive then return end
	isActive = true
	root.Enabled = true
	resetMainMenuVisuals(root)

	local black = root:WaitForChild("BlackScreen") :: Frame
	local beginButton = root:FindFirstChild("BEGIN", true) :: TextButton?
	local textGroup = root:FindFirstChild("Text", true)
	local orbitals = root:FindFirstChild("Orbitals", true)
	local vignette = root:FindFirstChild("Vignette", true)
	local music = root:FindFirstChild("MenuMusic") :: Sound?
	bindServerList(root)

	if textGroup and textGroup:IsA("GuiObject") then
		textGroup.Visible = true
		if textGroup:IsA("CanvasGroup") then
			tween(textGroup, {GroupTransparency = 0}, 0.8)
		end
	end
	if orbitals and orbitals:IsA("GuiObject") then
		orbitals.Visible = true
		if orbitals:IsA("CanvasGroup") then
			tween(orbitals, {GroupTransparency = 0}, 0.8)
		end
	end
	if beginButton then
		beginButton.Visible = true
		beginButton.Active = true
	end

	if beginButton then
		beginConnection = beginButton.MouseButton1Click:Connect(function()
			if beginConnection then beginConnection:Disconnect() end
			beginConnection = nil

			closeServerListForTransition(root)
			if music then tween(music, {Volume = 0}, FADE_TIME) end
			if textGroup and textGroup:IsA("CanvasGroup") then tween(textGroup, {GroupTransparency = 1}, FADE_TIME) end
			if orbitals and orbitals:IsA("CanvasGroup") then tween(orbitals, {GroupTransparency = 1}, FADE_TIME) end

			if vignette then
				if vignette:IsA("Frame") then
					tween(vignette, {BackgroundTransparency = 0}, FADE_TIME)
				elseif vignette:IsA("ImageLabel") or vignette:IsA("ImageButton") then
					tween(vignette, {ImageTransparency = 0}, FADE_TIME)
				end
			end

			tween(black, {BackgroundTransparency = 0}, FADE_TIME).Completed:Wait()

			CameraHelper.StopCurrentTween()
			CameraHelper.SetMode(false)
			stopRotations()
			if music then music:Stop() end

			local dataReceived = false
			local isComplete = false
			local tempConn: RBXScriptConnection? = nil
			tempConn = PlayerSession.OnClientEvent:Connect(function(action, completeStatus, payload)
				if action == "DataReady" then
					isComplete = completeStatus
					setCustomizationPayload(payload)
					dataReceived = true
					if tempConn then tempConn:Disconnect() end
				end
			end)

			PlayerSession:FireServer("RequestSpawn")

			local start = os.clock()
			while not dataReceived and (os.clock() - start) < 5 do
				task.wait()
			end

			if not isComplete then
				local _, startPart, endPart = getCustomizationCameraParts()

				StateManager:SetClientState("Action", true)

				local player = Players.LocalPlayer
				local character = player.Character or player.CharacterAdded:Wait()
				local rootPart = character:WaitForChild("HumanoidRootPart") :: BasePart

				workspace.CurrentCamera.CameraType = Enum.CameraType.Scriptable
				workspace.CurrentCamera.CFrame = startPart.CFrame

				if endPart then
					local lookPos = Vector3.new(endPart.Position.X, rootPart.Position.Y, endPart.Position.Z)
					rootPart.CFrame = CFrame.lookAt(rootPart.Position, lookPos)
				end

				keepOtherPlayersHidden()
				keepCharacterLocallyHidden(character)

				RunService.RenderStepped:Wait()

				ctx.setUIVisible(false, 0.05)
				isActive = false
				openCustomizationMenu(ctx)
				CameraHelper.StopCurrentTween()
				CameraHelper.SetMode(false)
				workspace.CurrentCamera.CameraType = Enum.CameraType.Scriptable
				workspace.CurrentCamera.CFrame = startPart.CFrame

				local customizationFadeOut = tween(black, {BackgroundTransparency = 1}, FADE_TIME)
				if vignette then
					if vignette:IsA("Frame") then
						tween(vignette, {BackgroundTransparency = 1}, FADE_TIME)
					elseif vignette:IsA("ImageLabel") or vignette:IsA("ImageButton") then
						tween(vignette, {ImageTransparency = 1}, FADE_TIME)
					end
				end

				customizationFadeOut.Completed:Wait()
				if vignette and vignette:IsA("GuiObject") then vignette.Visible = false end
				root.Enabled = false
			else
				local primaryUI = ctx.playerGui:WaitForChild("PrimaryUI")
				primaryUI.Enabled = false
				primaryUI:SetAttribute("WasEnabled", true)
				ctx.tweenElementByOrder(primaryUI, false, 0.01)

				task.wait(0.2)
				primaryUI.Enabled = true
				ctx.setUIVisible(true, FADE_TIME)

				local fadeOutTween = tween(black, {BackgroundTransparency = 1}, FADE_TIME)
				if vignette then
					if vignette:IsA("Frame") then
						tween(vignette, {BackgroundTransparency = 1}, FADE_TIME)
					elseif vignette:IsA("ImageLabel") or vignette:IsA("ImageButton") then
						tween(vignette, {ImageTransparency = 1}, FADE_TIME)
					end
				end

				fadeOutTween.Completed:Wait()
				if vignette and vignette:IsA("GuiObject") then vignette.Visible = false end
				root.Enabled = false
				isActive = false
			end

			if MenuUI._onBegin then MenuUI._onBegin() end
		end)
	end
end

local MENU_PERSISTENT_GUIS = {
	MenuUI = true,
	LoadingUI = true,
	Cmdr = true,
	CmdrUI = true,
}

local function clearCharacterSessionGuis(playerGui: PlayerGui, menuRoot: ScreenGui)
	for _, child in ipairs(playerGui:GetChildren()) do
		if child:IsA("ScreenGui")
			and child ~= menuRoot
			and not MENU_PERSISTENT_GUIS[child.Name]
		then
			child:Destroy()
		end
	end
end

local function bindReturnToMenu(root: ScreenGui)
	local function bindButton(button: Instance)
		if not button:IsA("GuiButton") or button.Name ~= "MenuButton" or returnMenuConnections[button] then
			return
		end

		local connections = {}
		returnMenuConnections[button] = connections
		table.insert(connections, button.MouseEnter:Connect(function()
			playMenuSound(root, "Hover")
		end))
		table.insert(connections, button.Activated:Connect(function()
			if returnToMenuPending then
				return
			end
			returnToMenuPending = true
			playMenuSound(root, "SelectIcon")

			root.Enabled = true
			local black = root:FindFirstChild("BlackScreen")
			if black and black:IsA("Frame") then
				black.Visible = true
				black.ZIndex = 10000
				black.BackgroundTransparency = 1
				tween(black, {BackgroundTransparency = 0}, FADE_TIME)
			end
			PlayerSession:FireServer("ReturnToMenu")
		end))
		table.insert(connections, button.Destroying:Connect(function()
			for _, connection in ipairs(connections) do
				connection:Disconnect()
			end
			returnMenuConnections[button] = nil
		end))
	end

	local playerGui = root.Parent
	if not playerGui then
		return
	end

	local primaryUI = playerGui:FindFirstChild("PrimaryUI")
	local existing = primaryUI and primaryUI:FindFirstChild("MenuButton", true)
	if existing then
		bindButton(existing)
	end

	playerGui.DescendantAdded:Connect(function(descendant)
		if descendant.Name == "MenuButton" then
			task.defer(bindButton, descendant)
		end
	end)
end

local function returnToMainMenu(root: ScreenGui, ctx: any)
	menuLifecycleToken += 1
	local token = menuLifecycleToken
	root = getLiveMenuRoot(ctx.playerGui, root)
	returnToMenuPending = false

	local loadingUI = ctx.playerGui:FindFirstChild("LoadingUI")
	if loadingUI and loadingUI:IsA("ScreenGui") then
		loadingUI.Enabled = false
	end

	clearCharacterSessionGuis(ctx.playerGui, root)
	stopCustomizationSounds()
	stopRotations()
	stopHidingOtherPlayers()
	if characterHiddenConnection then
		characterHiddenConnection:Disconnect()
		characterHiddenConnection = nil
	end
	if characterHiddenRenderConnection then
		characterHiddenRenderConnection:Disconnect()
		characterHiddenRenderConnection = nil
	end
	if customizationCharacterClone then
		if customizationCharacterClone.Parent then
			customizationCharacterClone:Destroy()
		end
		customizationCharacterClone = nil
	end
	customizationMenu = nil
	customizationSectionContext = nil
	table.clear(customizationSectionModules)

	root.Enabled = true
	isActive = false
	introFinished = true
	serverReady = true
	resetMainMenuVisuals(root)
	bindReturnToMenu(root)

	local black = root:FindFirstChild("BlackScreen") :: Frame?
	local vignette = root:FindFirstChild("Vignette", true)
	local music = root:FindFirstChild("MenuMusic") :: Sound?
	if black then
		black.BackgroundTransparency = 0
		black.Visible = true
		black.ZIndex = 10000
	end
	if vignette and vignette:IsA("GuiObject") then
		vignette.Visible = true
	end

	local cameraFolder = getMenuCameraParts(CameraLocation)
	if cameraFolder then
		local ok, err = pcall(function()
			CameraHelper.SetSequenceStart(cameraFolder)
			CameraHelper.PlaySpawnSequence(cameraFolder, 15, 2, 0)
		end)
		if not ok then
			warn("[MenuUI] Failed to start menu camera sequence:", err)
		end
	end
	startRotations(root)
	if music then
		music.Volume = 0
		music:Play()
		tween(music, { Volume = 0.5 }, 0.8)
	end
	if black then
		local fade = tween(black, {BackgroundTransparency = 1}, 0.8)
		fade.Completed:Connect(function()
			if token == menuLifecycleToken and root.Parent then
				root.Enabled = true
				black.Visible = false
			end
		end)
	end
	showMenu(root, ctx)
end

local function startIntro(root: ScreenGui, ctx: any)
	menuLifecycleToken += 1
	local token = menuLifecycleToken
	local black = root:WaitForChild("BlackScreen") :: Frame
	local logo = root:FindFirstChild("Logo", true)
	local music = root:FindFirstChild("MenuMusic") :: Sound?

	root.Enabled = true
	setMenuHidden(root)
	task.wait(0.5)

	local cameraFolder = getMenuCameraParts(CameraLocation)

	if cameraFolder then
		CameraHelper.PlaySpawnSequence(cameraFolder, 15, 2, 1, function(isFadingIn: boolean)
			if introFinished then tween(black, {BackgroundTransparency = isFadingIn and 0 or 1}, 1) end
		end)
	end

	if music then
		music.Volume = 0
		music:Play()
		tween(music, {Volume = .5}, 1)
	end

	startRotations(root)

	task.spawn(function()
		task.wait(1)
		if token ~= menuLifecycleToken then return end
		if logo and logo:IsA("ImageLabel") then
			logo.Visible = true
			applyShine(logo)
			tween(logo, {ImageTransparency = 0}, 1).Completed:Wait()
			local waitStarted = os.clock()
			while not serverReady and token == menuLifecycleToken and os.clock() - waitStarted < SERVER_READY_TIMEOUT do task.wait() end
			if not serverReady then
				warn("[MenuUI] Server readiness timed out; showing menu anyway.")
				serverReady = true
			end
			if token ~= menuLifecycleToken then return end
			task.wait(2)
			if token ~= menuLifecycleToken then return end
			tween(logo, {ImageTransparency = 1}, 1).Completed:Wait()
		else
			local waitStarted = os.clock()
			while not serverReady and token == menuLifecycleToken and os.clock() - waitStarted < SERVER_READY_TIMEOUT do task.wait() end
			if not serverReady then
				warn("[MenuUI] Server readiness timed out; showing menu anyway.")
				serverReady = true
			end
		end

		if token ~= menuLifecycleToken then return end
		tween(black, {BackgroundTransparency = 1}, 1).Completed:Wait()
		if token ~= menuLifecycleToken then return end
		introFinished = true
		if MenuUI._root then showMenu(MenuUI._root, ctx) end
	end)
end

function MenuUI.init(ctx: any)
	local root = ctx.playerGui:WaitForChild("MenuUI") :: ScreenGui
	MenuUI._root = root
	if SoundManager and typeof(SoundManager.ApplySettings) == "function" and ctx.settings then
		local settings = ctx.settings.Settings or ctx.settings
		SoundManager:ApplySettings(settings)
	end

	PlayerSession.OnClientEvent:Connect(function(action, extra, payload)
		if action == "DataReady" then
			if typeof(extra) == "table" then
				setCustomizationPayload(extra)
			else
				setCustomizationPayload(payload)
				local menuCameraParts = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("MenuCameraParts")
				if typeof(extra) == "string" and menuCameraParts:FindFirstChild(extra) then
					CameraLocation = extra
				end
			end
			serverReady = true
		elseif action == "ReturnToMenuDenied" then
			returnToMenuPending = false
			local liveRoot = getLiveMenuRoot(ctx.playerGui, root)
			local black = liveRoot:FindFirstChild("BlackScreen")
			if black and black:IsA("Frame") then
				local fade = tween(black, {BackgroundTransparency = 1}, 0.25)
				fade.Completed:Connect(function()
					if not returnToMenuPending and not isActive then
						liveRoot.Enabled = false
					end
				end)
			else
				liveRoot.Enabled = false
			end
			notify("Cannot Return to Menu", tostring(extra or "You cannot return right now."))
		elseif action == "ReturnedToMenu" then
			returnToMainMenu(getLiveMenuRoot(ctx.playerGui, root), ctx)
		end
	end)

	task.defer(function()
		PlayerSession:FireServer("RequestMenuReady")
	end)

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then return end
		if input.KeyCode == Enum.KeyCode.G then
			local primaryUI = ctx.playerGui:FindFirstChild("PrimaryUI")
			if not primaryUI then return end

			debugVisible = not debugVisible

			if debugVisible then
				primaryUI.Enabled = true
				ctx.setUIVisible(true, FADE_TIME)
			else
				ctx.setUIVisible(false, FADE_TIME)
			end
		end
	end)

	startIntro(root, ctx)
	bindReturnToMenu(root)
end

return MenuUI
