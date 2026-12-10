--!strict
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local DamageTracker = require(ServerScriptService.Server.services.combat.DamageTracker)
local DataService = require(ServerScriptService.Server.services.data.data)
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local SpeedService = require(ReplicatedStorage.Shared.speed.speed)
local RaceInfo = require(ReplicatedStorage.Shared.metaData.data.races)
local ArmorData = require(ReplicatedStorage.Shared.metaData.data.armors)

local SpawnManager = {}

local SPAWN_HEIGHT_OFFSET = 0
local CUSTOMIZATION_HEIGHT_OFFSET = 0
local SPAWN_FORCEFIELD_DURATION = 10
local SPAWN_FORCEFIELD_RADIUS = 12
local SPAWN_FORCEFIELD_INPUT_EPSILON = 0.05
local SPAWN_PIPELINE_FAILSAFE_SECONDS = 12
local SAVED_POSITION_GROUND_CHECK_HEIGHT = 1
local SAVED_POSITION_GROUND_CHECK_DEPTH = 16
local SAVED_POSITION_CLEARANCE = Vector3.new(3.5, 5, 3.5)
local MAX_SAVED_POSITION_COORDINATE = 100000
local SPAWN_FOLDER = Workspace:WaitForChild("Spawns")
local DEATH_ANIMATION = ReplicatedStorage:WaitForChild("Animations"):WaitForChild("Dead")
local TEXT_GUI_TEMPLATE = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("FX"):WaitForChild("TextGui")
local DefaultFunctions = ReplicatedStorage.Remotes:WaitForChild("DefaultFunctions")
local PlayerSession = ReplicatedStorage.Remotes:WaitForChild("PlayerSession")

local aliveFolder = Workspace:FindFirstChild("Alive") or Instance.new("Folder")
aliveFolder.Name = "Alive"
aliveFolder.Parent = Workspace

local RESET_COOLDOWN = 5
local RESET_WAIT_TIME = 5
local resetDebounces = {}
local activeResetTasks = {}
local pendingCustomization = {}
local pendingResumeLocation = {}
local activeSpawnProtections = {}
local activeSpawnRequests = {}
local PROTECTION_HIGHLIGHT_FILL = Color3.fromRGB(60, 165, 255)
local PROTECTION_HIGHLIGHT_OUTLINE = Color3.fromRGB(130, 215, 255)

local ORIGIN_NAMES = {
	"Order Purist",
	"Shadow Bruiser",
	"Order Sentinel",
	"Shadow Warrior",
	"Insurgent Conscript",
	"Imperial Trooper",
}

local function DeepCopyTable(value: any): any
	if typeof(value) ~= "table" then
		return value
	end

	local copy = {}
	for key, child in pairs(value) do
		copy[key] = DeepCopyTable(child)
	end

	return copy
end

local function GetRaceDefinition(race: any)
	if typeof(race) ~= "table" then
		return nil
	end

	local raceId = tonumber(race.ID)
	if raceId and typeof(RaceInfo[raceId]) == "table" then
		return RaceInfo[raceId]
	end

	local raceName = race.Name or race.RaceName
	if typeof(raceName) == "string" then
		for id, raceDef in pairs(RaceInfo) do
			if typeof(id) == "number" and typeof(raceDef) == "table" and (raceDef.RaceName == raceName or raceDef.Name == raceName) then
				return raceDef
			end
		end
	end

	return nil
end

local function BuildRaceMeta(race: any)
	local raceDef = GetRaceDefinition(race)
	if not raceDef then
		return nil
	end

	return {
		ID = raceDef.ID or race.ID,
		RaceName = raceDef.RaceName or raceDef.Name or race.Name,
		Description = raceDef.Description,
		Rarity = raceDef.Rarity,
		HasHair = raceDef.HasHair,
		HasFace = raceDef.HasFace,
		HasPupil = raceDef.HasPupil,
		HasSocket = raceDef.HasSocket,
		NoPupil = raceDef.NoPupil,
		NoSocket = raceDef.NoSocket,
		NoMouth = raceDef.NoMouth,
		SkinColor = DeepCopyTable(raceDef.SkinColor or raceDef.SkinColors),
		HairColors = DeepCopyTable(raceDef.HairColors),
		PupilColors = DeepCopyTable(raceDef.PupilColors),
		SocketColors = DeepCopyTable(raceDef.SocketColors),
		Buffs = DeepCopyTable(raceDef.Buffs),
	}
end

local function BuildCustomizationPayload(charData: any)
	if typeof(charData) ~= "table" then
		return nil
	end

	local info = charData.Info or {}
	local race = charData.Race or {}
	local face = race.Face or {}
	local equipment = charData.Equipment or {}
	local armor = equipment.Armor or {}

	return {
		CameraLocation = info.SpawnLocation,
		CharacterData = {
			Info = {
				Name = info.Name,
				Surname = info.Surname,
				Gender = info.Gender,
				Origin = info.Origin,
			},
			Race = {
				ID = race.ID,
				Name = race.Name,
				Variant = race.Variant,
				SelectedSkinColor = race.SelectedSkinColor,
				SelectedHairColor = race.SelectedHairColor,
				Face = DeepCopyTable(face),
				Meta = BuildRaceMeta(race),
			},
			Equipment = {
				Armor = {
					ID = armor.ID,
					Name = armor.Name,
				},
			},
		},
	}
end

local function GetArmorId(armorData: any, fallbackName: any?): string?
	if typeof(armorData) == "string" then
		return armorData
	end

	if typeof(armorData) == "table" then
		local id = armorData.ID or armorData.Id or armorData.id or armorData.Name or armorData.name
		if typeof(id) == "string" then
			return id
		end
	end

	return typeof(fallbackName) == "string" and fallbackName or nil
end

local function BuildStarterArmorIds()
	local ids = {}
	local starterArmors = ArmorData.GetStarterArmor()

	if typeof(starterArmors) == "table" then
		if #starterArmors > 0 then
			for _, armorData in ipairs(starterArmors) do
				local armorId = GetArmorId(armorData, nil)
				if armorId then
					table.insert(ids, armorId)
				end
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
				local armorId = GetArmorId(starterArmors[armorName], armorName)
				if armorId then
					table.insert(ids, armorId)
				end
			end
		end
	elseif starterArmors ~= nil then
		local armorId = GetArmorId(starterArmors, nil)
		if armorId then
			table.insert(ids, armorId)
		end
	end

	return ids
end

local function MarkCustomizationDirty(player: Player)
	if typeof(DataService.MarkDirty) == "function" then
		DataService:MarkDirty(player)
	end
end

local function ApplyArmorIndex(charData: any, index: number)
	local armorIds = BuildStarterArmorIds()
	if #armorIds == 0 then
		return false
	end
	index = math.clamp(index, 1, #armorIds)
	local armorId = armorIds[index]
	local armorDef = armorId and ArmorData.Definitions and ArmorData.Definitions[armorId]
	if not armorId or not armorDef then
		return false
	end

	local equipment = charData.Equipment
	if typeof(equipment) ~= "table" then
		equipment = {}
		charData.Equipment = equipment
	end

	equipment.Armor = equipment.Armor or {}
	equipment.Armor.ID = armorId
	equipment.Armor.Name = armorDef.Name
	equipment.Armor.Stats = armorDef.Stats
	equipment.Armor.Visual = armorDef.Model

	equipment.Slots = equipment.Slots or {}
	for _, slot in ipairs(armorDef.Slots or {}) do
		if armorDef.Type ~= "FullSet" or slot == "Chest" then
			equipment.Slots[slot] = {
				ID = armorId,
				Name = armorDef.Name,
				Visual = armorDef.Model,
			}
		end
	end

	return true
end

local function ApplyRaceVariantIndex(charData: any, index: number)
	local race = charData.Race
	if typeof(race) ~= "table" then
		return false
	end

	local raceDef = GetRaceDefinition(race)
	local skinColors = raceDef and (raceDef.SkinColor or raceDef.SkinColors)
	if typeof(skinColors) ~= "table" or #skinColors == 0 then
		return false
	end

	index = math.clamp(index, 1, #skinColors)
	race.SelectedSkinColor = index
	race.Variant = index
	race.Face = race.Face or {}
	race.Face.SkinColor = index
	if not race.Face.Variant or race.Face.Variant == 0 then
		race.Face.Variant = 1
	end

	return true
end

local function ApplyOriginIndex(charData: any, index: number)
	index = math.clamp(index, 1, #ORIGIN_NAMES)
	charData.Info = charData.Info or {}
	charData.Info.Origin = ORIGIN_NAMES[index]
	return true
end

local function ApplyCustomizationIndex(player: Player, sectionName: any, selectedIndex: any)
	if typeof(sectionName) ~= "string" then
		return
	end

	local charData = DataService:GetActiveCharacterData(player)
	if not charData then
		return
	end

	local index = math.floor(tonumber(selectedIndex) or 1)
	local changed = false
	if sectionName == "Clothing" then
		changed = ApplyArmorIndex(charData, index)
	elseif sectionName == "Race" then
		changed = ApplyRaceVariantIndex(charData, index)
	elseif sectionName == "Origin" then
		changed = ApplyOriginIndex(charData, index)
	end

	if changed then
		MarkCustomizationDirty(player)
	end
end

local function GetSpawnPoint()
	local spawns = {}
	for _, obj in ipairs(SPAWN_FOLDER:GetChildren()) do
		if obj:IsA("BasePart") and obj.Name ~= "Customization" then
			table.insert(spawns, obj)
		end
	end
	return #spawns > 0 and spawns[math.random(1, #spawns)] or nil
end

local function GetConfiguredSpawnPoint(player: Player): BasePart?
	local charData = DataService:GetActiveCharacterData(player)
	local spawnName = charData and charData.Info and charData.Info.SpawnLocation
	if typeof(spawnName) == "string" and spawnName ~= "" then
		local configured = SPAWN_FOLDER:FindFirstChild(spawnName)
		if configured and configured:IsA("BasePart") then
			return configured
		end
	end

	return GetSpawnPoint()
end

local function SaveLastPosition(player: Player, character: Model?)
	local charData = DataService:GetActiveCharacterData(player)
	local info = charData and charData.Info
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not info or not root or not root:IsA("BasePart") then
		return
	end

	local position = root.Position
	info.LastPosition = {
		X = math.round(position.X * 10) / 10,
		Y = math.round(position.Y * 10) / 10,
		Z = math.round(position.Z * 10) / 10,
		Yaw = math.round(math.deg(math.atan2(-root.CFrame.LookVector.X, -root.CFrame.LookVector.Z)) * 10) / 10,
	}
	DataService:MarkDirty(player)
end

local function ResolveSavedPosition(player: Player): CFrame?
	local charData = DataService:GetActiveCharacterData(player)
	local saved = charData and charData.Info and charData.Info.LastPosition
	if typeof(saved) ~= "table" then
		return nil
	end

	local x = tonumber(saved.X)
	local y = tonumber(saved.Y)
	local z = tonumber(saved.Z)
	if not x or not y or not z then
		return nil
	end
	if x ~= x or y ~= y or z ~= z then
		return nil
	end
	if math.abs(x) > MAX_SAVED_POSITION_COORDINATE
		or math.abs(y) > MAX_SAVED_POSITION_COORDINATE
		or math.abs(z) > MAX_SAVED_POSITION_COORDINATE
	then
		return nil
	end

	local savedPosition = Vector3.new(x, y, z)
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = { aliveFolder, Workspace:FindFirstChild("Debris") }

	local groundResult = Workspace:Raycast(
		savedPosition + Vector3.new(0, SAVED_POSITION_GROUND_CHECK_HEIGHT, 0),
		Vector3.new(0, -(SAVED_POSITION_GROUND_CHECK_HEIGHT + SAVED_POSITION_GROUND_CHECK_DEPTH), 0),
		rayParams
	)
	if not groundResult or not groundResult.Instance.CanCollide then
		return nil
	end

	local overlapParams = OverlapParams.new()
	overlapParams.FilterType = Enum.RaycastFilterType.Exclude
	overlapParams.FilterDescendantsInstances = { aliveFolder, Workspace:FindFirstChild("Debris") }
	for _, part in ipairs(Workspace:GetPartBoundsInBox(CFrame.new(savedPosition), SAVED_POSITION_CLEARANCE, overlapParams)) do
		if part.CanCollide and part ~= groundResult.Instance then
			return nil
		end
	end

	local yaw = math.rad(tonumber(saved.Yaw) or 0)
	return CFrame.new(savedPosition) * CFrame.Angles(0, yaw, 0)
end

local function ResolveSpawnCFrame(player: Player)
	if pendingCustomization[player] then
		local customPart = SPAWN_FOLDER:FindFirstChild("Customization")
		if customPart and customPart:IsA("BasePart") then
			return customPart.CFrame + Vector3.new(0, CUSTOMIZATION_HEIGHT_OFFSET, 0)
		end
	end

	if pendingResumeLocation[player] then
		pendingResumeLocation[player] = nil
		local savedCFrame = ResolveSavedPosition(player)
		if savedCFrame then
			return savedCFrame
		end

		local charData = DataService:GetActiveCharacterData(player)
		if charData and charData.Info and typeof(charData.Info.LastPosition) == "table" then
			charData.Info.LastPosition = { X = nil, Y = nil, Z = nil }
			DataService:MarkDirty(player)
		end
	end

	local spawnPart = GetConfiguredSpawnPoint(player)
	return spawnPart and (spawnPart.CFrame + Vector3.new(0, SPAWN_HEIGHT_OFFSET, 0)) or CFrame.new(0, SPAWN_HEIGHT_OFFSET, 0)
end

local function SyncResetButton(player: Player, enabled: boolean)
	DefaultFunctions:FireClient(player, "SetResetEnabled", enabled)
end

local function SetProtectionHighlight(character: Model, name: string, enabled: boolean)
	local existing = character:FindFirstChild(name)
	if not enabled then
		if existing then
			if existing:IsA("Highlight") then
				existing.Enabled = false
				existing.Adornee = nil
			end
			existing:Destroy()
		end
		return
	end

	local highlight = existing
	if not highlight or not highlight:IsA("Highlight") then
		if existing then
			existing:Destroy()
		end

		highlight = Instance.new("Highlight")
		highlight.Name = name
		highlight.DepthMode = Enum.HighlightDepthMode.Occluded
		highlight.Parent = character
	end

	highlight.Adornee = character
	highlight.Enabled = true
	highlight.FillColor = PROTECTION_HIGHLIGHT_FILL
	highlight.FillTransparency = 0.76
	highlight.OutlineColor = PROTECTION_HIGHLIGHT_OUTLINE
	highlight.OutlineTransparency = 0.12
end

local function SetCustomizationProtection(player: Player, character: Model, enabled: boolean)
	character:SetAttribute("InCustomization", enabled)
	character:SetAttribute("SpawnProtected", enabled)
	character:SetAttribute("IFrame", enabled)
	character:SetAttribute("IFrames", enabled)

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if humanoid and enabled then
		if humanoid.MaxHealth <= 0 then
			humanoid.MaxHealth = 100
		end
		humanoid.Health = humanoid.MaxHealth
		humanoid:SetAttribute("IsDead", false)
		humanoid.PlatformStand = false
		humanoid.AutoRotate = false
		pcall(function()
			humanoid:SetStateEnabled(Enum.HumanoidStateType.Freefall, false)
			humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
			humanoid:ChangeState(Enum.HumanoidStateType.RunningNoPhysics)
		end)
	end

	if root and enabled then
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
	end

	if enabled then
		SetProtectionHighlight(character, "CustomizationProtectionHighlight", true)

		StateManager:AddState(character, "Customizing", true, {
			Public = false,
			ReplicateToClient = false,
		})
		StateManager:AddState(character, "SpawnProtected", true, {
			Public = true,
			ReplicateToClient = true,
		})
		StateManager:AddState(character, "IFrame", true, {
			Public = true,
			ReplicateToClient = true,
		})
		StateManager:AddState(character, "IFrames", true, {
			Public = true,
			ReplicateToClient = true,
		})
	else
		SetProtectionHighlight(character, "CustomizationProtectionHighlight", false)
		if humanoid then
			humanoid.AutoRotate = true
			pcall(function()
				humanoid:SetStateEnabled(Enum.HumanoidStateType.Freefall, true)
				humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, true)
			end)
		end

		StateManager:AddState(character, "Customizing", nil)
		StateManager:AddState(character, "SpawnProtected", nil)
		StateManager:AddState(character, "IFrame", nil)
		StateManager:AddState(character, "IFrames", nil)
	end
end

local function ClearSpawnProtection(player: Player, character: Model?, token: any?)
	if token and activeSpawnProtections[player] ~= token then
		return
	end

	activeSpawnProtections[player] = nil

	if not character or not character.Parent then
		return
	end

	character:SetAttribute("SpawnProtected", false)
	character:SetAttribute("SpawnProtectionCenter", nil)
	character:SetAttribute("SpawnProtectionExpiresAt", nil)
	character:SetAttribute("IFrame", false)
	character:SetAttribute("IFrames", false)

	SetProtectionHighlight(character, "SpawnProtectionHighlight", false)
	SetProtectionHighlight(character, "CustomizationProtectionHighlight", false)

	StateManager:AddState(character, "SpawnProtected", nil)
	StateManager:AddState(character, "IFrame", nil)
	StateManager:AddState(character, "IFrames", nil)

	local cleanupStates = {
		"Action",
		"Locked",
		"Stunned",
		"Stun",
		"Ragdoll",
		"Knocked",
		"BlockBroken",
		"Dashing",
		"Sliding",
		"WallRunning",
		"NoLean",
		"RotationLock",
	}

	for _, stateName in ipairs(cleanupStates) do
		StateManager:AddState(character, stateName, nil)
	end
end

local function StartSpawnProtection(player: Player, character: Model, spawnCFrame: CFrame)
	ClearSpawnProtection(player, player.Character)

	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid or humanoid.Health <= 0 then
		return
	end

	local token = {}
	local expiresAt = os.clock() + SPAWN_FORCEFIELD_DURATION
	local center = spawnCFrame.Position
	activeSpawnProtections[player] = token

	character:SetAttribute("SpawnProtected", true)
	character:SetAttribute("SpawnProtectionCenter", center)
	character:SetAttribute("SpawnProtectionExpiresAt", expiresAt)
	character:SetAttribute("IFrame", true)
	character:SetAttribute("IFrames", true)

	StateManager:AddState(character, "SpawnProtected", true, {
		Public = true,
		ReplicateToClient = true,
		Duration = SPAWN_FORCEFIELD_DURATION,
	})
	StateManager:AddState(character, "IFrame", true, {
		Public = true,
		ReplicateToClient = true,
		Duration = SPAWN_FORCEFIELD_DURATION,
	})
	StateManager:AddState(character, "IFrames", true, {
		Public = true,
		ReplicateToClient = true,
		Duration = SPAWN_FORCEFIELD_DURATION,
	})

	SetProtectionHighlight(character, "SpawnProtectionHighlight", true)

	task.delay(SPAWN_FORCEFIELD_DURATION + 0.25, function()
		ClearSpawnProtection(player, character, token)
	end)

	task.spawn(function()
		local ServerNetworkService = require(ServerScriptService.Server.services.NetworkService.server)

		while activeSpawnProtections[player] == token do
			if not player.Parent or not character.Parent or not root.Parent or humanoid.Health <= 0 then
				ClearSpawnProtection(player, character, token)
				return
			end

			if os.clock() >= expiresAt then
				ClearSpawnProtection(player, character, token)
				return
			end

			local input = ServerNetworkService.CurrentInputs[player] or Vector3.zero
			local flatOffset = Vector3.new(root.Position.X - center.X, 0, root.Position.Z - center.Z)
			local distance = flatOffset.Magnitude
			local movingOutward = false

			if input.Magnitude > SPAWN_FORCEFIELD_INPUT_EPSILON and distance > 1e-3 then
				movingOutward = input.Unit:Dot(flatOffset.Unit) > 0.25
			end

			if movingOutward and distance >= SPAWN_FORCEFIELD_RADIUS then
				ClearSpawnProtection(player, character, token)
				return
			end

			if not movingOutward and distance > SPAWN_FORCEFIELD_RADIUS then
				local clamped = center + flatOffset.Unit * SPAWN_FORCEFIELD_RADIUS
				local rotation = root.CFrame - root.CFrame.Position
				root.CFrame = CFrame.new(clamped.X, root.Position.Y, clamped.Z) * rotation
				root.AssemblyLinearVelocity = Vector3.new(0, root.AssemblyLinearVelocity.Y, 0)
				root.AssemblyAngularVelocity = Vector3.zero
			end

			RunService.Heartbeat:Wait()
		end
	end)
end

function SpawnManager.CreateIdenticalClone(character: Model, States: any?): Model?
	local combatState = States.CombatTag

	if not combatState then return nil end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?

	if not humanoid or not rootPart then return nil end

	character.Archivable = true
	local clone = character:Clone()
	character.Archivable = false

	for _, obj in ipairs(clone:GetDescendants()) do
		if obj:IsA("LuaSourceContainer") or obj:IsA("Sound") then obj:Destroy() end
		if obj.Name == "RagdollAttachment" or obj.Name == "RagdollConstraint" or obj.Name == "ColliderPart" or obj.Name == "IsRagdoll" then
			obj:Destroy()
		end
		if obj:IsA("Motor6D") then obj.Enabled = true end
	end

	local cloneHum = clone:FindFirstChildOfClass("Humanoid")
	local cloneRoot = clone:FindFirstChild("HumanoidRootPart") :: BasePart?

	if cloneHum then
		cloneHum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		cloneHum.BreakJointsOnDeath = false
		cloneHum.RequiresNeck = false
		cloneHum:SetStateEnabled(Enum.HumanoidStateType.Physics, true)
		cloneHum:ChangeState(Enum.HumanoidStateType.None)
		cloneHum.PlatformStand = true
	end

	clone.Name = character.Name .. "_Corpse"
	clone:PivotTo(character:GetPivot())
	clone.Parent = Workspace:FindFirstChild("Debris")

	if cloneRoot then
		cloneRoot.Anchored = true
		cloneRoot.CanCollide = false
	end

	local animator = cloneHum and (cloneHum:FindFirstChildOfClass("Animator") or Instance.new("Animator", cloneHum))
	if animator then
		local track = animator:LoadAnimation(DEATH_ANIMATION)
		task.defer(function()
			track.Priority = Enum.AnimationPriority.Action4
			track:Play()
			track.Looped = true
		end)
	end

	task.delay(30, function()
		if clone then clone:Destroy() end
	end)
	return clone
end

local function ClearReset(player: Player, shouldCancelThread: boolean)
	local resetTask = activeResetTasks[player]
	if not resetTask then
		return
	end

	activeResetTasks[player] = nil

	if shouldCancelThread and resetTask.Thread then
		pcall(task.cancel, resetTask.Thread)
	end

	if resetTask.Gui then
		resetTask.Gui:Destroy()
	end

	SyncResetButton(player, true)
end

local function CancelReset(player: Player)
	ClearReset(player, true)
end

function SpawnManager.RequestReset(player: Player)
	local character = player.Character
	if not character then return end
	if character:GetAttribute("InCustomization") == true then return end

	local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
	local combatState = StateManager:GetServerState(character.Name, "CombatTag")
	if combatState and combatState.Sources and next(combatState.Sources) ~= nil then return end

	local now = os.clock()
	if resetDebounces[player] and now - resetDebounces[player] < RESET_COOLDOWN then return end
	resetDebounces[player] = now

	CancelReset(player)

	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid then return end

	local startPos = root.Position
	local billboard = TEXT_GUI_TEMPLATE:Clone()
	local label = billboard:FindFirstChildOfClass("TextLabel")
	billboard.Parent = character.Head

	local resetThread = task.delay(RESET_WAIT_TIME, function()
		local currentCharacter = player.Character
		if currentCharacter then
			local hum = currentCharacter:FindFirstChildOfClass("Humanoid")
			if hum then hum.Health = 0 end
		end
		ClearReset(player, false)
	end)

	SyncResetButton(player, false)

	activeResetTasks[player] = {
		Thread = resetThread,
		Gui = billboard,
		StartPos = startPos,
	}

	task.spawn(function()
		for i = RESET_WAIT_TIME, 1, -1 do
			if not activeResetTasks[player] then break end
			if label then label.Text = tostring(i) end
			task.wait(1)
		end
	end)
end

function SpawnManager.OnCharacterAdded(player: Player, character: Model)
	local ServerNetworkService = require(ServerScriptService.Server.services.NetworkService.server)

	activeSpawnRequests[player] = nil
	character:SetAttribute("SpawnInitializing", true)
	character:SetAttribute("DataLoaded", false)

	local root = character:WaitForChild("HumanoidRootPart", 5) :: BasePart?
	if not root then return end

	root.Anchored = true

	local inCustomization = pendingCustomization[player]
	local spawnCFrame = ResolveSpawnCFrame(player)
	pendingCustomization[player] = nil

	character:PivotTo(spawnCFrame)
	StateManager:ClearAllStates(character)
	character:SetAttribute("InCustomization", inCustomization == true)

	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if not humanoid then
		if not inCustomization then
			root.Anchored = false
		end
		return
	end

	humanoid.BreakJointsOnDeath = false
	humanoid:SetAttribute("IsDead", false)
	if humanoid.MaxHealth <= 0 then
		humanoid.MaxHealth = 100
	end
	if humanoid.Health <= 0 then
		humanoid.Health = humanoid.MaxHealth
	end

	if inCustomization then
		SetCustomizationProtection(player, character, true)
	else
		StartSpawnProtection(player, character, spawnCFrame)
	end

	humanoid.Died:Connect(function()
		CancelReset(player)
		if character:GetAttribute("InCustomization") == true then
			humanoid:SetAttribute("IsDead", false)
			pendingCustomization[player] = true
			task.defer(function()
				if player.Parent then
					player:LoadCharacter()
					local charData = DataService:GetActiveCharacterData(player)
					PlayerSession:FireClient(player, "DataReady", false, BuildCustomizationPayload(charData))
				end
			end)
			return
		end
		if character:GetAttribute("SpawnInitializing") == true or character:GetAttribute("DataLoaded") ~= true then
			humanoid:SetAttribute("IsDead", false)
			return
		end
		if humanoid:GetAttribute("IsDead") then return end
		humanoid:SetAttribute("IsDead", true)

		local tick = ServerNetworkService:GetTick()
		local snapshot = ServerNetworkService:GetSnapshotAtTick(player, tick - 1) or ServerNetworkService:GetLatestSnapshot(player)

		if snapshot then
			SpawnManager.CreateIdenticalClone(character, snapshot.smStates)
		end

		DefaultFunctions:FireClient(player, "DeathData", DamageTracker:GetDeathData(character))
		character.Parent = nil

		task.delay(1, function() if character then character:Destroy() end end)
		task.delay(6.5, function() if player.Parent then player:LoadCharacter() end end)
	end)

	task.spawn(function()
		while character.Parent and humanoid.Health > 0 do
			local resetData = activeResetTasks[player]
			if resetData then
				local combatState = StateManager:GetServerState(character.Name, "CombatTag")
				local inCombat = combatState and combatState.Sources and next(combatState.Sources) ~= nil
				local moved = (root.Position - resetData.StartPos).Magnitude > 0.5
				if inCombat or moved then CancelReset(player) end
			end
			task.wait(0.1)
		end
	end)

	ServerNetworkService:SetValidationReady(player, false)
	pcall(function() ServerNetworkService:HardResetCharacter(player, character, spawnCFrame) end)

	root.Anchored = true

	task.defer(function()
		if _G.StartCharacterPipeline then _G.StartCharacterPipeline(player, character) end
		if character and character.Parent then
			character:SetAttribute("SpawnInitializing", false)
			if inCustomization then
				SetCustomizationProtection(player, character, true)
				root.Anchored = true
			else
				root.Anchored = false
			end
		end
	end)

	task.delay(SPAWN_PIPELINE_FAILSAFE_SECONDS, function()
		if not character or not character.Parent then
			return
		end
		if inCustomization then
			return
		end
		if root and root.Parent and root.Anchored then
			root.Anchored = false
		end
		if character:GetAttribute("SpawnInitializing") == true then
			character:SetAttribute("SpawnInitializing", false)
		end
	end)
end

local function cleanupDuplicateScreenGuis(playerGui: PlayerGui)
	local buckets: {[string]: {ScreenGui}} = {}
	local legacyNames = {
		["PrimaryUI (Old)"] = true,
		CharacterCustomizationOld = true,
	}

	for _, child in ipairs(playerGui:GetChildren()) do
		if child:IsA("ScreenGui") then
			if legacyNames[child.Name] then
				child:Destroy()
				continue
			end
			buckets[child.Name] = buckets[child.Name] or {}
			table.insert(buckets[child.Name], child)
		end
	end

	for _, guis in pairs(buckets) do
		if #guis <= 1 then
			continue
		end

		local keep: ScreenGui? = nil
		if guis[1].Name == "MenuUI" then
			for _, gui in ipairs(guis) do
				if gui:GetAttribute("ServerInjectedMenuUI") == true then
					keep = gui
					break
				end
			end
		end

		for _, gui in ipairs(guis) do
			if not keep and gui:GetAttribute("ServerInjectedMenuUI") ~= true then
				keep = gui
				break
			end
		end
		keep = keep or guis[1]

		for _, gui in ipairs(guis) do
			if gui ~= keep then
				gui:Destroy()
			end
		end
	end
end

local function watchScreenGuiCleanup(playerGui: PlayerGui)
	if playerGui:GetAttribute("ScreenGuiCleanupWatcher") == true then
		return
	end

	playerGui:SetAttribute("ScreenGuiCleanupWatcher", true)
	playerGui.ChildAdded:Connect(function(child)
		if child:IsA("ScreenGui") then
			task.defer(cleanupDuplicateScreenGuis, playerGui)
		end
	end)

	task.defer(cleanupDuplicateScreenGuis, playerGui)
end

local function ensureMenuUI(player: Player)
	local playerGui = player:WaitForChild("PlayerGui")
	watchScreenGuiCleanup(playerGui)

	local naturalMenu = playerGui:WaitForChild("MenuUI", 2)
	if naturalMenu then
		cleanupDuplicateScreenGuis(playerGui)
		return
	end

	local starterGui = game:GetService("StarterGui")
	local menuTemplate = starterGui:FindFirstChild("MenuUI")
	if not menuTemplate or not menuTemplate:IsA("ScreenGui") then
		warn("[SpawnManager] Missing StarterGui.MenuUI template for", player.Name)
		return
	end

	local clonedMenu = menuTemplate:Clone()
	clonedMenu:SetAttribute("ServerInjectedMenuUI", true)
	clonedMenu.ResetOnSpawn = false
	clonedMenu.Parent = playerGui
	cleanupDuplicateScreenGuis(playerGui)
end

function SpawnManager.Init()
	Players.CharacterAutoLoads = false

	DefaultFunctions.OnServerEvent:Connect(function(player, actionType, ...)
		if actionType == "RequestReset" then
			SpawnManager.RequestReset(player)
		end
	end)

	Players.PlayerAdded:Connect(function(player)
		task.spawn(function()
			local playerGui = player:WaitForChild("PlayerGui")
			watchScreenGuiCleanup(playerGui)
		end)
		task.spawn(ensureMenuUI, player)

		player.CharacterAdded:Connect(function(character)
			SpawnManager.OnCharacterAdded(player, character)
		end)
	end)

	Players.PlayerRemoving:Connect(function(player)
		SaveLastPosition(player, player.Character)
		ClearSpawnProtection(player, player.Character)
		pendingResumeLocation[player] = nil
		activeSpawnRequests[player] = nil
	end)

	PlayerSession.OnServerEvent:Connect(function(player, action, ...)
		if action == "RequestMenuReady" then
			task.spawn(function()
				local deadline = os.clock() + 10
				local charData = DataService:GetActiveCharacterData(player)

				while not charData and os.clock() < deadline do
					task.wait(0.2)
					charData = DataService:GetActiveCharacterData(player)
				end

				if not player.Parent then
					return
				end

				if charData and charData.CharacterCreated then
					local spawnLoc = (charData.Info and charData.Info.SpawnLocation) or "Default"
					PlayerSession:FireClient(player, "DataReady", spawnLoc)
				else
					PlayerSession:FireClient(player, "DataReady", false, BuildCustomizationPayload(charData))
				end
			end)
		elseif action == "RequestSpawn" then
			local currentCharacter = player.Character
			if activeSpawnRequests[player]
				or (currentCharacter
					and currentCharacter.Parent
					and currentCharacter:GetAttribute("ReturningToMenu") ~= true)
			then
				return
			end

			activeSpawnRequests[player] = true
			local charData = DataService:GetActiveCharacterData(player)
			local isComplete = false

			if charData and charData.CharacterCreated then
				isComplete = true
				pendingResumeLocation[player] = true
			else
				pendingCustomization[player] = true
				pendingResumeLocation[player] = nil
			end

			local payload = BuildCustomizationPayload(charData)
			player:LoadCharacter()
			task.delay(10, function()
				if activeSpawnRequests[player] then
					activeSpawnRequests[player] = nil
				end
			end)
			PlayerSession:FireClient(player, "DataReady", isComplete, payload)
		elseif action == "ReturnToMenu" then
			local character = player.Character
			if not character or character:GetAttribute("InCustomization") == true then
				PlayerSession:FireClient(player, "ReturnToMenuDenied", "Your character is not ready.")
				return
			end

			local combatState = StateManager:GetServerState(character.Name, "CombatTag")
			local inCombat = combatState and combatState.Sources and next(combatState.Sources) ~= nil
			if inCombat then
				PlayerSession:FireClient(player, "ReturnToMenuDenied", "You cannot return while in combat.")
				return
			end

			SaveLastPosition(player, character)
			character:SetAttribute("ReturningToMenu", true)
			character:SetAttribute("DataLoaded", false)

			local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if root then
				root.AssemblyLinearVelocity = Vector3.zero
				root.AssemblyAngularVelocity = Vector3.zero
				root.Anchored = true
			end

			ClearSpawnProtection(player, character)
			StateManager:ClearAllStates(character)
			SpeedService:ClearAllModifiers(character)

			local ServerNetworkService = require(ServerScriptService.Server.services.NetworkService.server)
			ServerNetworkService:SetValidationReady(player, false)

			if player.Character == character then
				player.Character = nil
			end
			if character.Parent then
				character:Destroy()
			end

			PlayerSession:FireClient(player, "ReturnedToMenu")
			task.spawn(function()
				DataService:SaveNow(player)
			end)
		elseif action == "SetCustomizationIndex" then
			local sectionName, selectedIndex = ...
			ApplyCustomizationIndex(player, sectionName, selectedIndex)
		elseif action == "CompleteCustomization" then
			local charData = DataService:GetActiveCharacterData(player)
			if charData then
				charData.CharacterCreated = true
				if typeof(DataService.MarkDirty) == "function" then
					DataService:MarkDirty(player)
				end
				if typeof(DataService.SaveNow) == "function" then
					task.spawn(function()
						DataService:SaveNow(player)
					end)
				end
			end

			local currentCharacter = player.Character
			if currentCharacter then
				SetCustomizationProtection(player, currentCharacter, false)
				StateManager:ClearAllStates(currentCharacter)
				SpeedService:ClearAllModifiers(currentCharacter)

				local root = currentCharacter:FindFirstChild("HumanoidRootPart") :: BasePart?
				local humanoid = currentCharacter:FindFirstChildOfClass("Humanoid")
				if root then
					root.Anchored = false
					root.AssemblyLinearVelocity = Vector3.zero
					root.AssemblyAngularVelocity = Vector3.zero
				end
				if humanoid then
					humanoid.PlatformStand = false
					humanoid.AutoRotate = true
				end
			end

			pendingCustomization[player] = nil

			task.defer(function()
				if player.Parent then
					player:LoadCharacter()
					PlayerSession:FireClient(player, "CustomizationComplete")
				end
			end)
		end
	end)
end

return SpawnManager
