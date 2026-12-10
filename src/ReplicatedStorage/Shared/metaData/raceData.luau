--!strict
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local ServerStorage: any = nil
local InsertService: any = nil

if RunService:IsServer() then
	ServerStorage = game:GetService("ServerStorage")
	InsertService = game:GetService("InsertService")
end

local racesOk, racesResult = pcall(require, ReplicatedStorage.Shared.metaData.data.races)
local Races = racesOk and racesResult or {List = {}, NameIndex = {}}
if not racesOk then
	warn("[RaceData] Failed to load race metadata:", racesResult)
end

local RaceData = {}
RaceData.DEBUG = false

local appearanceInfoCache: {[number]: any} = {}
local lastAppearanceWarn: {[number]: number} = {}

local function debugPrint(...)
	if RaceData.DEBUG then
		print(...)
	end
end

local function warnAppearanceFailure(userId: number, message: string)
	local now = os.clock()
	local last = lastAppearanceWarn[userId]
	if last and now - last < 30 then
		return
	end

	lastAppearanceWarn[userId] = now
	warn("[RaceData] Unable to load Roblox appearance hair for", userId, message)
end

local function getCharacterAppearanceInfo(player: Player): any?
	local cached = appearanceInfoCache[player.UserId]
	if cached then
		return cached
	end

	local ok, info = pcall(function()
		return Players:GetCharacterAppearanceInfoAsync(player.UserId)
	end)
	if not ok or typeof(info) ~= "table" then
		warnAppearanceFailure(player.UserId, tostring(info))
		return nil
	end

	appearanceInfoCache[player.UserId] = info
	return info
end

local function buildRaceList()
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

local function buildNameIndex(list: {any})
	if typeof(Races.NameIndex) == "table" then
		return Races.NameIndex
	end

	local index = {}
	for _, race in ipairs(list) do
		local name = race.Name or race.RaceName
		if typeof(name) == "string" then
			index[name] = race
		end
	end

	return index
end

RaceData.List = buildRaceList()
RaceData.NameIndex = buildNameIndex(RaceData.List)

local RACE_ATTRIBUTE = "EquippedRace"

local function getRaceName(raceInfo: any): string
	return typeof(raceInfo) == "table" and (raceInfo.Name or raceInfo.RaceName or "") or ""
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

local function getAssets(options: any?)
	if options and options.Assets then
		return options.Assets
	end

	if RunService:IsServer() and ServerStorage then
		return ServerStorage.Assets
	end

	return ReplicatedStorage:WaitForChild("Assets")
end

local function getFaceAssets(options: any?)
	if options and options.FaceAssets then
		return options.FaceAssets
	end

	return getAssets(options):WaitForChild("Faces")
end

local function getColorAsset(options: any?)
	if options and options.ColorAsset then
		return options.ColorAsset
	end

	return getAssets(options):FindFirstChild("Color")
end

local function colorFromData(colorData: any): Color3
	if typeof(colorData) == "Color3" then
		return colorData
	end

	if typeof(colorData) == "table" then
		return Color3.fromRGB(colorData.R or colorData.r or 255, colorData.G or colorData.g or 255, colorData.B or colorData.b or 255)
	end

	return Color3.fromRGB(255, 255, 255)
end

local function getIndexedChild(folder: Instance?, index: any): Instance?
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

local function getChildrenCount(folder: Instance?): number
	return folder and #folder:GetChildren() or 0
end

local function randomIndex(max: number): number
	if max <= 0 then
		return 0
	end

	return math.random(1, max)
end

local function getRaceCosmetics(raceInfo: any)
	if not raceInfo then
		return nil
	end

	if typeof(raceInfo.Cosmetics) == "function" then
		local ok, cosmetics = pcall(raceInfo.Cosmetics)
		if ok then
			return cosmetics
		end
	elseif typeof(raceInfo.Cosmetics) == "table" then
		return raceInfo.Cosmetics
	end

	local assets = getAssets(nil)
	local racesFolder = assets and assets:FindFirstChild("Races")
	local raceFolder = racesFolder and racesFolder:FindFirstChild(getRaceName(raceInfo))
	local cosmeticsFolder = raceFolder and raceFolder:FindFirstChild("Cosmetics")
	return cosmeticsFolder and cosmeticsFolder:GetChildren() or nil
end

local function hasColorMarker(instance: Instance): boolean
	local value = instance:GetAttribute("Colored")
	return value == true or value == "true" or value == 1
end

local function applyColorToVisualInstance(instance: Instance, skinColor: Color3)
	if instance:IsA("BasePart") then
		instance.Color = skinColor
		debugPrint("[RaceData RaceColor] BasePart", instance:GetFullName(), skinColor)
	elseif instance:IsA("SpecialMesh") then
		instance.VertexColor = Vector3.new(skinColor.R, skinColor.G, skinColor.B)
		debugPrint("[RaceData RaceColor] SpecialMesh", instance:GetFullName(), instance.VertexColor)
	elseif instance:IsA("Decal") or instance:IsA("Texture") then
		instance.Color3 = skinColor
		debugPrint("[RaceData RaceColor] Decal/Texture", instance:GetFullName(), skinColor)
	end
end

local function hasColoredAttribute(instance: Instance, root: Instance): boolean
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

local function applyColoredParts(root: Instance, skinColor: Color3)
	debugPrint("[RaceData RaceColor] Begin", root:GetFullName(), skinColor)
	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant:IsA("BasePart") and hasColoredAttribute(descendant, root) then
			debugPrint("[RaceData RaceColor] BasePart has Colored marker in ancestry", descendant:GetFullName())
			applyColorToVisualInstance(descendant, skinColor)
			for _, child in ipairs(descendant:GetDescendants()) do
				if child:IsA("SpecialMesh") or child:IsA("Decal") or child:IsA("Texture") then
					applyColorToVisualInstance(child, skinColor)
				end
			end
		elseif hasColorMarker(descendant) then
			debugPrint("[RaceData RaceColor] Found Colored marker", descendant:GetFullName(), descendant.ClassName)
			applyColorToVisualInstance(descendant, skinColor)
			colorNearestBasePart(descendant, root, skinColor)
			for _, child in ipairs(descendant:GetDescendants()) do
				if child:IsA("BasePart") or child:IsA("SpecialMesh") or child:IsA("Decal") or child:IsA("Texture") then
					applyColorToVisualInstance(child, skinColor)
				end
			end
		end
	end
	debugPrint("[RaceData RaceColor] End", root:GetFullName())
end

local function normalizeFace(raceInfo: any, raceTable: any, options: any?)
	raceTable.Face = raceTable.Face or {}
	local face = raceTable.Face
	local faceAssets = getFaceAssets(options)
	local raceVariant = getRaceSkinColors(raceInfo)
	local hairVariant = getRaceHairColors(raceInfo)
	local pupilColors = getRacePupilColors(raceInfo)
	local socketColors = getRaceSocketColors(raceInfo)
	local cosmetics = getRaceCosmetics(raceInfo)
	local hasFace = raceInfo.HasFace ~= false
	local noPupil = raceInfo.NoPupil == true or raceInfo.HasPupil == false
	local noSocket = raceInfo.NoSocket == true or raceInfo.HasSocket == false
	local noMouth = raceInfo.NoMouth == true

	if hasFace then
		if not face.Eyebrow or face.Eyebrow == 0 then
			face.Eyebrow = randomIndex(getChildrenCount(faceAssets:FindFirstChild("Eyebrows")))
		end

		if not noPupil and (not face.PupilColor or face.PupilColor == 0) then
			face.PupilColor = pupilColors and pupilColors[randomIndex(#pupilColors)]
		end

		if not noSocket and (not face.SocketColor or face.SocketColor == 0) then
			face.SocketColor = socketColors and socketColors[randomIndex(#socketColors)]
		end

		if not noMouth and (not face.Mouth or face.Mouth == 0) then
			face.Mouth = randomIndex(getChildrenCount(faceAssets:FindFirstChild("Mouths")))
		end
	end

	local selectedSkinColor = raceTable.SelectedSkinColor or face.SkinColor or raceTable.Variant
	if not face.SkinColor or face.SkinColor == 0 then
		face.SkinColor = selectedSkinColor
	end

	if not face.SkinColor or face.SkinColor == 0 then
		face.SkinColor = randomIndex(#(raceVariant or {}))
	end

	if hairVariant and raceInfo.HasHair and (not face.Hair or face.Hair == 0) then
		face.Hair = raceTable.SelectedHairColor
	end

	if hairVariant and raceInfo.HasHair and (not face.Hair or face.Hair == 0) then
		face.Hair = randomIndex(#hairVariant)
	end

	if cosmetics and #cosmetics > 0 then
		if not face.Variant or face.Variant == 0 then
			face.Variant = 1
		end
	else
		face.Variant = 0
	end

	raceTable.Variant = face.SkinColor
	raceTable.SelectedSkinColor = face.SkinColor
	raceTable.SelectedHairColor = face.Hair or raceTable.SelectedHairColor

	return face, raceVariant, hairVariant, cosmetics
end

function RaceData.GetRace(raceValOrName: any)
	if type(raceValOrName) == "number" then
		for _, race in ipairs(RaceData.List) do
			if race.ID == raceValOrName then
				return race
			end
		end
	elseif type(raceValOrName) == "string" then
		local numericId = tonumber(raceValOrName)
		if numericId then
			return RaceData.GetRace(numericId)
		end

		return RaceData.NameIndex[raceValOrName]
	elseif type(raceValOrName) == "table" then
		return RaceData.GetRace(raceValOrName.ID or raceValOrName.Name or raceValOrName.RaceName)
	end

	return nil
end

function RaceData.GetRaceStats(raceValOrName: any)
	local raceInfo = RaceData.GetRace(raceValOrName)
	return raceInfo and getRaceBuffs(raceInfo) or {}
end

function RaceData.GetVariants(raceValOrName: any)
	local raceInfo = RaceData.GetRace(raceValOrName)
	if not raceInfo then
		return {}
	end

	return getRaceSkinColors(raceInfo) or {}
end

function RaceData.ClearRaceFromCharacter(character: Model, options: any?)
	local clearAll = if options and options.ClearAll ~= nil then options.ClearAll else RunService:IsServer()

	local head2 = character:FindFirstChild("Head2")
	if head2 then
		for _, child in ipairs(head2:GetChildren()) do
			if child:GetAttribute(RACE_ATTRIBUTE) == true or (clearAll and child:IsA("Decal")) then
				child:Destroy()
			end
		end
	end

	for _, accessory in ipairs(character:GetChildren()) do
		if accessory:IsA("Accessory") and accessory.Name == "Hair" and (clearAll or accessory:GetAttribute(RACE_ATTRIBUTE) == true) then
			accessory:Destroy()
		end
	end

	local head = character:FindFirstChild("Head")
	if head then
		for _, cosmetic in ipairs(head:GetChildren()) do
			local isRacePiece = cosmetic:GetAttribute(RACE_ATTRIBUTE) == true
			local isLegacyRacePiece = clearAll and ((cosmetic:IsA("Model") and cosmetic:FindFirstChild("Main")) or (cosmetic:IsA("Weld") and cosmetic.Name == "AccessoryWeld"))
			if isRacePiece or isLegacyRacePiece then
				cosmetic:Destroy()
			end
		end
	end

	for _, part in ipairs(character:GetChildren()) do
		if part:IsA("BasePart") and clearAll then
			part.Color = Color3.fromRGB(255, 255, 255)
		end
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.AutoRotate = true
	end
end

function RaceData.ClearRace(player: Player, options: any?)
	local character = player.Character or player.CharacterAdded:Wait()
	RaceData.ClearRaceFromCharacter(character, options)
end

function RaceData.ApplyFace(character: Model, raceInfo: any, face: any, options: any?)
	if raceInfo.HasFace == false then
		return
	end

	local head2 = character:FindFirstChild("Head2")
	if not head2 then
		return
	end

	local faceAssets = getFaceAssets(options)
	local eyebrows = faceAssets:FindFirstChild("Eyebrows")
	local eyesFolder = faceAssets:FindFirstChild("Eyes")
	local pupils = faceAssets:FindFirstChild("Pupils")
	local mouths = faceAssets:FindFirstChild("Mouths")

	local noSocket = raceInfo.NoSocket == true or raceInfo.HasSocket == false
	local noPupil = raceInfo.NoPupil == true or raceInfo.HasPupil == false
	local noMouth = raceInfo.NoMouth == true

	if not noSocket then
		local eyebrow = getIndexedChild(eyebrows, face.Eyebrow)
		if eyebrow then
			local clone = eyebrow:Clone()
			clone:SetAttribute(RACE_ATTRIBUTE, true)
			clone.Parent = head2
		end

		local eyes = eyesFolder and eyesFolder:FindFirstChild("Eyes")
		if eyes then
			local clone = eyes:Clone()
			clone:SetAttribute(RACE_ATTRIBUTE, true)
			clone.Parent = head2
		end

		local socket = eyesFolder and eyesFolder:FindFirstChild("Socket")
		if socket then
			local clone: any = socket:Clone()
			clone:SetAttribute(RACE_ATTRIBUTE, true)
			if clone:IsA("Decal") and face.SocketColor then
				clone.Color3 = colorFromData(face.SocketColor)
			end
			clone.Parent = head2
		end
	end

	if not noPupil then
		local pupil = pupils and pupils:FindFirstChild("Pupil")
		if pupil then
			local clone: any = pupil:Clone()
			clone:SetAttribute(RACE_ATTRIBUTE, true)
			if clone:IsA("Decal") and face.PupilColor then
				clone.Color3 = colorFromData(face.PupilColor)
			end
			clone.Parent = head2
		end
	end

	if not noMouth then
		local mouth = getIndexedChild(mouths, face.Mouth)
		if mouth then
			local clone = mouth:Clone()
			clone:SetAttribute(RACE_ATTRIBUTE, true)
			clone.Parent = head2
		end
	end
end

function RaceData.ApplyHair(player: Player?, character: Model, raceInfo: any, data: any, skinColorData: any, hairColorData: any, options: any?)
	if not RunService:IsServer() or not player or not InsertService or not raceInfo.HasHair then
		return
	end

	local raceTable = data.Race
	local face = raceTable.Face
	if getRaceName(raceInfo) == "Sightless" and face.Variant == 12 then
		return
	end

	if player.UserId <= 0 then
		return
	end

	if data.Equipment and data.Equipment.HairRestrictedArmor and table.find(data.Equipment.HairRestrictedArmor, data.Equipment.Armor) then
		return
	end

	local colorAsset = getColorAsset(options)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end

	local appearanceInfo = getCharacterAppearanceInfo(player)
	local assets = appearanceInfo and appearanceInfo.assets
	if typeof(assets) ~= "table" then
		return
	end

	for _, asset in ipairs(assets) do
		if asset.assetType and asset.assetType.name == "HairAccessory" then
			local loadedOk, loaded = pcall(function()
				return InsertService:LoadAsset(asset.id)
			end)
			if not loadedOk or not loaded then
				warnAppearanceFailure(player.UserId, "LoadAsset failed for " .. tostring(asset.id) .. ": " .. tostring(loaded))
				continue
			end

			local accessory = loaded:GetChildren()[1]
			if not accessory or not accessory:IsA("Accessory") then
				loaded:Destroy()
				continue
			end
			accessory.Name = "Hair"
			accessory:SetAttribute(RACE_ATTRIBUTE, true)

			local head2 = character:FindFirstChild("Head2")
			accessory.Parent = head2 or character
			humanoid:AddAccessory(accessory)

			local handle = accessory:FindFirstChild("Handle")
			if handle and handle:IsA("BasePart") then
				if colorAsset then
					local color: any = colorAsset:Clone()
					color.Color3 = Color3.new((hairColorData.R or skinColorData.R) / 255, (hairColorData.G or skinColorData.G) / 255, (hairColorData.B or skinColorData.B) / 255)
					color.Parent = handle
				else
					handle.Color = colorFromData(hairColorData or skinColorData)
				end

				handle.CanCollide = false
				handle.CanQuery = false
				handle.CanTouch = false

				local mesh = handle:FindFirstChildOfClass("SpecialMesh")
				if mesh then
					mesh.TextureId = "rbxassetid://0"
				end
			end

			loaded:Destroy()
		end
	end
end

function RaceData.ApplyCosmetic(character: Model, raceInfo: any, data: any, cosmetics: any, skinColor: Color3)
	local face = data.Race.Face
	if not cosmetics or not cosmetics[face.Variant] then
		return
	end

	if data.Equipment and data.Equipment.HairRestrictedArmor and table.find(data.Equipment.HairRestrictedArmor, data.Equipment.Armor) then
		return
	end

	local head = character:FindFirstChild("Head")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not head or not head:IsA("BasePart") then
		return
	end

	local cosmetic = cosmetics[face.Variant]:Clone()
	cosmetic:SetAttribute(RACE_ATTRIBUTE, true)
	cosmetic.Parent = head

	local main = cosmetic:FindFirstChild("Main")
	if not main or not main:IsA("BasePart") then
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

	local raceVector = Vector3.new(0, 0, 1)
	if typeof(Races.RaceVector) == "function" then
		raceVector = Races.RaceVector(getRaceName(raceInfo))
	end

	main.CFrame = head.CFrame
	main.CFrame = CFrame.lookAt(head.Position, head.Position - head.CFrame:VectorToWorldSpace(raceVector))

	local weld = Instance.new("Weld")
	weld.Name = "AccessoryWeld"
	weld:SetAttribute(RACE_ATTRIBUTE, true)
	weld.Part0 = head
	weld.Part1 = main
	weld.Parent = head

	applyColoredParts(cosmetic, skinColor)

	if humanoid then
		humanoid.AutoRotate = true
	end
end

function RaceData.ApplyExistingCosmeticColors(character: Model, skinColor: Color3)
	local head = character:FindFirstChild("Head")
	if not head then
		debugPrint("[RaceData ExistingCosmetic] Missing Head", character:GetFullName())
		return
	end

	for _, child in ipairs(head:GetChildren()) do
		if child:IsA("Model") and child:FindFirstChild("Main") then
			debugPrint("[RaceData ExistingCosmetic] Coloring existing cosmetic", child:GetFullName())
			applyColoredParts(child, skinColor)
		end
	end
end

function RaceData.EquipRaceToCharacter(player: Player?, character: Model, data: any, options: any?)
	if not data or not data.Race then
		return
	end

	RaceData.ClearRaceFromCharacter(character, options)

	local raceTable = data.Race
	local raceInfo = RaceData.GetRace(raceTable.ID or raceTable.Name)
	if not raceInfo then
		return
	end

	local face, raceVariant, hairVariant, cosmetics = normalizeFace(raceInfo, raceTable, options)
	local skinColorData = raceVariant and raceVariant[face.SkinColor]
	if not skinColorData then
		return
	end

	local hairColorData = hairVariant and face.Hair and hairVariant[face.Hair]
	local skinColor = colorFromData(skinColorData)

	for _, part in ipairs(character:GetChildren()) do
		if part:IsA("BasePart") then
			part.Color = skinColor
		end
	end

	RunService.Heartbeat:Wait()

	RaceData.ApplyFace(character, raceInfo, face, options)
	RaceData.ApplyHair(player, character, raceInfo, data, skinColorData, hairColorData or skinColorData, options)
	RaceData.ApplyCosmetic(character, raceInfo, data, cosmetics, skinColor)
	RaceData.ApplyExistingCosmeticColors(character, skinColor)
end

function RaceData.EquipRace(player: Player, character: Model?, data: any, options: any?)
	local targetCharacter = character or player.Character or player.CharacterAdded:Wait()
	RaceData.EquipRaceToCharacter(player, targetCharacter, data, options)
end

function RaceData.EquipNPCRace(character: Model, data: any, options: any?)
	RaceData.EquipRaceToCharacter(nil, character, data, options)
end

return RaceData
