--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")

local MetaPackage = require(ReplicatedStorage.Shared.metaData.metaData)
local WeaponData = require(ReplicatedStorage.Shared.metaData.weaponData)
local StartingData = require(script.Parent.startingData)
local Properties = require(script.Parent.properties)
local Remote = require(script.Parent.Parent.NetworkService.network.remotes)
local StatsService = require(script.Parent.Parent.stats.stats)

local MetaData = MetaPackage.Metadata

local DataStore = DataStoreService:GetDataStore(Properties.Name)
local Testing = Properties.Testing
local StudioSave = Properties.StudioSave

local LOAD_MAX_RETRIES = 6
local SAVE_MAX_RETRIES = 6
local BASE_RETRY_DELAY = 1
local AUTOSAVE_INTERVAL = 90
-- Must stay comfortably above AUTOSAVE_INTERVAL: every autosave refreshes the lock,
-- so this is the max time another server waits to claim a profile after a crash
-- (no BindToClose) before treating the previous lock as abandoned.
local LOCK_TIMEOUT_SECONDS = 240

type PlayerProfile = {
	Data: any,
	Loaded: boolean,
	Dirty: boolean,
	Saving: boolean,
	LastSaveClock: number,
	SessionId: string,
	LastDataSignature: string,
}

local PlayerData: { [number]: PlayerProfile } = {}

local Methods = {}
Methods.remotes = nil

local ServerSessionId = game.JobId ~= "" and game.JobId or ("studio_" .. HttpService:GenerateGUID(false))

local function DeepCopyTable(tbl: any): any
	if typeof(tbl) ~= "table" then
		return tbl
	end

	local newTable = {}
	for k, v in pairs(tbl) do
		if typeof(v) == "table" then
			newTable[k] = DeepCopyTable(v)
		else
			newTable[k] = v
		end
	end
	return newTable
end

local function GetKey(player: Player): string
	return "player_" .. tostring(math.abs(player.UserId))
end

local function WaitForBudget(requestType: Enum.DataStoreRequestType, minBudget: number?)
	minBudget = minBudget or 1
	while DataStoreService:GetRequestBudgetForRequestType(requestType) < minBudget do
		task.wait(0.25)
	end
end

local function RetryDelay(attempt: number): number
	local jitter = math.random() * 0.5
	return (BASE_RETRY_DELAY * (2 ^ (attempt - 1))) + jitter
end

local function SerializeValue(value: any): string
	local valueType = typeof(value)

	if valueType == "nil" then
		return "nil"
	elseif valueType == "number" or valueType == "boolean" then
		return tostring(value)
	elseif valueType == "string" then
		return string.format("%q", value)
	elseif valueType == "table" then
		local keys = {}
		for k in pairs(value) do
			table.insert(keys, k)
		end

		table.sort(keys, function(a, b)
			local ta = typeof(a)
			local tb = typeof(b)
			if ta == tb then
				if ta == "number" then
					return a < b
				end
				return tostring(a) < tostring(b)
			end
			return ta < tb
		end)

		local parts = table.create(#keys)
		for i, k in ipairs(keys) do
			parts[i] = "[" .. SerializeValue(k) .. "]=" .. SerializeValue(value[k])
		end

		return "{" .. table.concat(parts, ",") .. "}"
	end

	return "\"<unsupported>\""
end

local function GetDataSignature(data: any): string
	return SerializeValue(data)
end

local function ClearRuntimeWeaponState(characterData: any)
	local weapons = characterData and characterData.Weapons
	if typeof(weapons) ~= "table" then
		return
	end

	for _, slotName in ipairs({ "Primary", "Secondary" }) do
		local slot = weapons[slotName]
		if typeof(slot) == "table" then
			slot.Equipped = false
		end
	end
end

local function ClearAllRuntimeWeaponState(data: any)
	if typeof(data) ~= "table" or typeof(data.CharacterSlots) ~= "table" then
		return
	end

	for _, slot in ipairs(data.CharacterSlots) do
		ClearRuntimeWeaponState(slot and slot.CharacterData)
	end
end

local function CaptureCharacterPosition(player: Player, data: any)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return
	end

	local activeSlot = data.ActiveSlot or 1
	local slot = data.CharacterSlots and data.CharacterSlots[activeSlot]
	local info = slot and slot.CharacterData and slot.CharacterData.Info
	if not info then
		return
	end

	local position = root.Position
	info.LastPosition = {
		X = math.round(position.X * 10) / 10,
		Y = math.round(position.Y * 10) / 10,
		Z = math.round(position.Z * 10) / 10,
		Yaw = math.round(math.deg(math.atan2(-root.CFrame.LookVector.X, -root.CFrame.LookVector.Z)) * 10) / 10,
	}
end

local function CaptureCharacterResources(player: Player, data: any)
	local activeSlot = data.ActiveSlot or 1
	local slot = data.CharacterSlots and data.CharacterSlots[activeSlot]
	local charData = slot and slot.CharacterData
	if not charData then
		return
	end

	charData.Resources = charData.Resources or {}
	for _, resourceName in ipairs({ "Health", "Force", "Hunger", "Thirst", "Posture", "DashCount" }) do
		local current = StatsService.GetCurrent(player, resourceName)
		if typeof(current) == "number" then
			charData.Resources[resourceName] = current
		end
	end
end

local function CaptureRuntimeCharacterData(player: Player, data: any)
	CaptureCharacterPosition(player, data)
	CaptureCharacterResources(player, data)
end

local function CreateCharacterSlots(data: any, numSlots: number, characterTemplate: any)
	data.CharacterSlots = {}
	for i = 1, numSlots do
		data.CharacterSlots[i] = DeepCopyTable(characterTemplate)
		data.CharacterSlots[i].Active = false
	end
	data.ActiveSlot = 1
end

local function FillMissingDefaults(target: any, defaults: any): boolean
	if typeof(target) ~= "table" or typeof(defaults) ~= "table" then
		return false
	end

	local changed = false
	for key, defaultValue in pairs(defaults) do
		if target[key] == nil then
			target[key] = DeepCopyTable(defaultValue)
			changed = true
		elseif typeof(target[key]) == "table" and typeof(defaultValue) == "table" then
			if FillMissingDefaults(target[key], defaultValue) then
				changed = true
			end
		end
	end

	return changed
end

local function EnsureDataShape(data: any): any
	local finalData = data or DeepCopyTable(StartingData)

	if FillMissingDefaults(finalData, StartingData) then
		finalData._MigratedAt = os.time()
	end

	if finalData.CharacterSlots == nil then
		CreateCharacterSlots(finalData, 2, finalData.CharacterTemplate)
	end

	if finalData.ActiveSlot == nil then
		finalData.ActiveSlot = 1
	end

	for i, slot in ipairs(finalData.CharacterSlots) do
		slot.Active = (i == finalData.ActiveSlot)
		if typeof(slot) == "table" and typeof(slot.CharacterData) == "table" then
			if FillMissingDefaults(slot.CharacterData, StartingData.CharacterTemplate.CharacterData) then
				finalData._MigratedAt = os.time()
			end
		end
	end

	ClearAllRuntimeWeaponState(finalData)

	return finalData
end

local function BuildNewPlayerData()
	local data = DeepCopyTable(StartingData)
	CreateCharacterSlots(data, 2, data.CharacterTemplate)

	local slotIndex = data.ActiveSlot or 1
	data.CharacterSlots[slotIndex].Active = true
	local randomArmorID = MetaData.Armors.GetRandomStarterArmor()
	local def = MetaData.Armors.Definitions[randomArmorID]
	local randomRace = MetaData.Races.GetRandomRaceByRarity()
	local gender = math.random() < 0.5 and "Male" or "Female"

	local charData = data.CharacterSlots[slotIndex].CharacterData
	charData.Info.Gender = gender
	charData.Info.Name = MetaData.Names.GetName(gender)
	charData.Info.Surname = MetaData.Names.GetSurname()
	charData.Equipment.Armor.ID = randomArmorID
	charData.Equipment.Armor.Name = def.Name
	charData.Equipment.Armor.Stats = def.Stats
	charData.Race.ID = randomRace.ID
	charData.Race.Name = randomRace.Name
	charData.Cosmetics.SaberForm = "Vanguard"
	MetaData.Sabercolor.SetSaberColorData(charData, "Blue")

	for _, equipSlot in ipairs(def.Slots) do
		charData.Equipment.Slots[equipSlot].ID = randomArmorID
		charData.Equipment.Slots[equipSlot].Name = def.Name
		charData.Equipment.Slots[equipSlot].Visual = def.Model
	end

	return data
end

local function ApplyCharacterAttributes(player: Player, character: Model)
	local profile = PlayerData[player.UserId]
	if not profile or not profile.Data then
		return
	end

	local data = profile.Data
	local activeSlot = data.ActiveSlot or 1
	local slot = data.CharacterSlots and data.CharacterSlots[activeSlot]
	local charData = slot and slot.CharacterData
	if not charData then
		return
	end

	character:SetAttribute("SaberColor", charData.Cosmetics.SaberColor.Color)
	character:SetAttribute("CurrentForm", charData.Cosmetics.SaberForm)
	character:SetAttribute("Name", charData.Info.Name)
	character:SetAttribute("Surname", charData.Info.Surname)

	if typeof(charData.Weapons) == "table" then
		WeaponData.SetEquippedWeaponAttributes(charData.Weapons, character, false)
	end
end

local function MarkDirty(player: Player)
	local profile = PlayerData[player.UserId]
	if profile then
		profile.Dirty = true
	end
end

local function RefreshDirtyState(player: Player)
	local profile = PlayerData[player.UserId]
	if not profile or not profile.Loaded or not profile.Data then
		return
	end

	local currentSignature = GetDataSignature(profile.Data)
	if currentSignature ~= profile.LastDataSignature then
		profile.Dirty = true
	end
end

-- Atomically claims this DataStore key for `sessionId` (one Roblox server instance),
-- migrating legacy (pre-lock) entries transparently. Returns:
--   success        - the DataStore call ultimately went through
--   data           - the player's game data (nil for a brand-new player)
--   lockedByOther  - true if a different, still-live session already holds the lock
-- Using UpdateAsync (not GetAsync) makes the read-and-claim a single atomic op, so two
-- servers racing to load the same player can't both believe they won.
local function RawClaimSession(player: Player, sessionId: string): (boolean, any, boolean)
	local key = GetKey(player)
	local lockedByOther = false
	local claimedData: any = nil

	for attempt = 1, LOAD_MAX_RETRIES do
		WaitForBudget(Enum.DataStoreRequestType.UpdateAsync, 1)

		local ok = pcall(function()
			DataStore:UpdateAsync(key, function(oldEntry)
				lockedByOther = false
				claimedData = nil

				if oldEntry == nil then
					return {
						Version = 1,
						Data = nil,
						Lock = { SessionId = sessionId, UpdatedAt = os.time() },
					}
				end

				-- Legacy flat-data entry (written before session locking existed): adopt it as-is.
				if typeof(oldEntry) ~= "table" or oldEntry.Version ~= 1 then
					claimedData = oldEntry
					return {
						Version = 1,
						Data = oldEntry,
						Lock = { SessionId = sessionId, UpdatedAt = os.time() },
					}
				end

				local lock = oldEntry.Lock
				-- Session locking exists to stop two separate LIVE servers loading the same
				-- profile at once (teleport race, rejoin during shutdown). In Studio that
				-- can't happen -- there's only ever one local test session -- and game.JobId
				-- is always "" there, so every playtest mints a brand-new random SessionId
				-- that can never recognize a previous run's lock as "itself". Combined with
				-- BindToClose skipping the release-save when StudioSave is off, stopping and
				-- restarting a playtest would otherwise lock you out of your own data for up
				-- to LOCK_TIMEOUT_SECONDS every time. Never enforce the lock in Studio.
				local heldByLiveOther = not RunService:IsStudio()
					and typeof(lock) == "table"
					and typeof(lock.SessionId) == "string"
					and lock.SessionId ~= ""
					and lock.SessionId ~= sessionId
					and typeof(lock.UpdatedAt) == "number"
					and (os.time() - lock.UpdatedAt) < LOCK_TIMEOUT_SECONDS

				if heldByLiveOther then
					lockedByOther = true
					return nil -- cancels the write; nothing is touched
				end

				claimedData = oldEntry.Data
				oldEntry.Lock = { SessionId = sessionId, UpdatedAt = os.time() }
				return oldEntry
			end)
		end)

		if ok then
			return not lockedByOther, claimedData, lockedByOther
		end

		task.wait(RetryDelay(attempt))
	end

	return false, nil, false
end

-- Compare-and-swap save: only writes if `sessionId` still owns the lock (or the entry
-- has no live lock), so a server that lost its claim can never blindly overwrite fresher
-- data from whichever server actually holds it. `release` clears the lock (used on
-- clean leave/shutdown) so the next server can claim immediately instead of waiting
-- out LOCK_TIMEOUT_SECONDS.
local function RawSave(player: Player, sessionId: string, dataToSave: any, release: boolean?): boolean
	local key = GetKey(player)

	for attempt = 1, SAVE_MAX_RETRIES do
		WaitForBudget(Enum.DataStoreRequestType.UpdateAsync, 1)

		local lostLock = false

		local ok = pcall(function()
			DataStore:UpdateAsync(key, function(oldEntry)
				if not RunService:IsStudio() and typeof(oldEntry) == "table" and oldEntry.Version == 1 and typeof(oldEntry.Lock) == "table" then
					local lock = oldEntry.Lock
					local heldByLiveOther = typeof(lock.SessionId) == "string"
						and lock.SessionId ~= ""
						and lock.SessionId ~= sessionId
						and typeof(lock.UpdatedAt) == "number"
						and (os.time() - lock.UpdatedAt) < LOCK_TIMEOUT_SECONDS

					if heldByLiveOther then
						lostLock = true
						return nil
					end
				end

				return {
					Version = 1,
					Data = dataToSave,
					Lock = { SessionId = (release and "") or sessionId, UpdatedAt = os.time() },
				}
			end)
		end)

		if ok then
			return not lostLock
		end

		task.wait(RetryDelay(attempt))
	end

	return false
end

local function SaveProfile(player: Player, reason: string?): boolean
	local profile = PlayerData[player.UserId]
	if not profile or not profile.Loaded or not profile.Data then
		return false
	end

	if profile.Saving then
		return false
	end

	CaptureRuntimeCharacterData(player, profile.Data)

	-- "autosave" always writes (not just when Dirty) so it doubles as the lock heartbeat -
	-- otherwise an idle-but-connected player's lock could go stale while they're still on this server.
	local forceSave = reason == "shutdown" or reason == "leaving" or reason == "autosave" or reason == "manual"
	if not forceSave then
		-- Only bother computing the (recursive, full-table) dirty signature when the
		-- outcome actually matters -- every current caller passes a forceSave reason,
		-- so this used to run every autosave (every 90s/player) purely to be ignored.
		RefreshDirtyState(player)
		if not profile.Dirty then
			return true
		end
	end

	profile.Saving = true
	local snapshot = DeepCopyTable(profile.Data)
	ClearAllRuntimeWeaponState(snapshot)
	local signature = GetDataSignature(snapshot)
	local release = reason == "leaving" or reason == "shutdown"
	local ok = RawSave(player, profile.SessionId, snapshot, release)

	if ok then
		profile.Dirty = false
		profile.LastSaveClock = os.clock()
		profile.LastDataSignature = signature
	else
		profile.Dirty = true
	end

	profile.Saving = false
	return ok
end

local function LoadProfile(player: Player)
	local userId = player.UserId

	PlayerData[userId] = {
		Data = nil,
		Loaded = false,
		Dirty = false,
		Saving = false,
		LastSaveClock = 0,
		SessionId = ServerSessionId,
		LastDataSignature = "",
	}

	if Testing then
		local built = BuildNewPlayerData()
		PlayerData[userId].Data = built
		PlayerData[userId].Loaded = true
		PlayerData[userId].Dirty = true
		PlayerData[userId].LastDataSignature = GetDataSignature(built)
		return
	end

	local success, loadedData, lockedByOther = RawClaimSession(player, ServerSessionId)
	if not success then
		if lockedByOther then
			player:Kick("Your character data is active on another server. Please wait a moment and rejoin.")
		else
			player:Kick("Failed to load data. Please rejoin.")
		end
		PlayerData[userId] = nil
		return
	end

	local finalData = loadedData
	if finalData == nil then
		finalData = BuildNewPlayerData()
		PlayerData[userId].Dirty = true
	else
		finalData = EnsureDataShape(finalData)
	end

	PlayerData[userId].Data = finalData
	PlayerData[userId].Loaded = true
	PlayerData[userId].LastDataSignature = GetDataSignature(finalData)
end

local function SetupPlayer(player: Player)
	if PlayerData[player.UserId] then return end
	LoadProfile(player)

	if not PlayerData[player.UserId] then
		return
	end

	player.CharacterAdded:Connect(function(character)
		ApplyCharacterAttributes(player, character)
	end)

	if player.Character then
		ApplyCharacterAttributes(player, player.Character)
	end
end

local function GetProfile(player: Player): PlayerProfile?
	return PlayerData[player.UserId]
end

local function GetPlayerDataNow(player: Player)
	local profile = GetProfile(player)
	return profile and profile.Data or nil
end

local function Replicate(player: Player)
	if Methods.remotes and Methods.remotes.replicate then
		Methods.remotes.replicate:FireClient(player, GetPlayerDataNow(player))
	end
end

function Methods:getPlayerData(player: Player)
	return GetPlayerDataNow(player)
end

function Methods:Replicate(player: Player)
	return Replicate(player)
end

function Methods:IsDataLoaded(player: Player)
	local profile = PlayerData[player.UserId]
	return profile ~= nil and profile.Loaded == true
end

function Methods:GetActiveSlot(player: Player)
	local data = GetPlayerDataNow(player)
	if not data then
		return nil
	end

	local slot = data.ActiveSlot or 1
	if type(data.CharacterSlots) == "table" and data.CharacterSlots[slot] then
		return data.CharacterSlots[slot]
	end

	return nil
end

function Methods:GetActiveCharacterData(player: Player)
	local slotTable = Methods:GetActiveSlot(player)
	if slotTable and slotTable.CharacterData then
		return slotTable.CharacterData
	end
	return nil
end

function Methods:MarkDirty(player: Player)
	MarkDirty(player)
end

function Methods:SaveNow(player: Player)
	return SaveProfile(player, "manual")
end

function Methods:Init()
	self.remotes = {
		replicate = Remote:GetEvent("Replicate"),
		getData = Remote:GetFunction("getData"),
	}

	self.remotes.getData.OnServerInvoke = function(player: Player)
		return GetPlayerDataNow(player)
	end

	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(SetupPlayer, player)
	end
end

Players.PlayerAdded:Connect(SetupPlayer)

Players.PlayerRemoving:Connect(function(player: Player)
	local profile = PlayerData[player.UserId]
	if profile and profile.Loaded and profile.Data then
		CaptureRuntimeCharacterData(player, profile.Data)
		profile.Dirty = true
		SaveProfile(player, "leaving")
	end
	PlayerData[player.UserId] = nil
end)

task.spawn(function()
	while true do
		task.wait(AUTOSAVE_INTERVAL)

		if Testing then
			continue
		end

		if RunService:IsStudio() and not StudioSave then
			continue
		end

		for _, player in ipairs(Players:GetPlayers()) do
			local profile = PlayerData[player.UserId]
			if profile and profile.Loaded and profile.Data and not profile.Saving then
				SaveProfile(player, "autosave")
				task.wait(0.2)
			end
		end
	end
end)

game:BindToClose(function()
	if (RunService:IsStudio() and not StudioSave) or Testing then
		return
	end

	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(function()
			SaveProfile(player, "shutdown")
		end)
	end

	local deadline = os.clock() + 25
	while os.clock() < deadline do
		local anySaving = false
		for _, profile in pairs(PlayerData) do
			if profile.Saving then
				anySaving = true
				break
			end
		end
		if not anySaving then
			break
		end
		task.wait(0.1)
	end
end)

return Methods
