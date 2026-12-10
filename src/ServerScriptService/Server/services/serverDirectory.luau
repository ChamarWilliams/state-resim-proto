--!strict

--| Services |--
local HttpService = game:GetService("HttpService")
local MemoryStoreService = game:GetService("MemoryStoreService")
local MessagingService = game:GetService("MessagingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

--| Modules |--
local DataService = require(script.Parent.data.data)
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

--| Module |--
local ServerDirectory = {}

--| Constants |--
local DIRECTORY_CONFIG = GameConfig.Framework.ServerDirectory
local MAP_NAME = DIRECTORY_CONFIG.MapName
local SHUTDOWN_TOPIC = DIRECTORY_CONFIG.ShutdownTopic
local HEARTBEAT_SECONDS = DIRECTORY_CONFIG.HeartbeatSeconds
local ENTRY_EXPIRATION_SECONDS = DIRECTORY_CONFIG.EntryExpirationSeconds
local EMPTY_SHUTDOWN_SECONDS = DIRECTORY_CONFIG.EmptyShutdownSeconds
local MAX_RESULTS = DIRECTORY_CONFIG.MaxResults

local ADJECTIVES = {
	"Ancient", "Ashen", "Bold", "Crimson", "Furious", "Hidden", "Iron", "Luminous",
	"Restless", "Scarlet", "Silent", "Stalwart", "Unstoppable", "Vigilant", "Wild", "Azure", "Dexterous", "Invigorating", "Architectural",
	"Amazing", "Bolty", "Energized", "Archie", "Bass", "Riff", "Blasted", "Preposterous", "Imperial", "Sharp", "Wretched", "Noble", "Mighty",
	"Galactic","Imposing","Impeccable","Destructive","Liberated","Majestic","Regal","Burdened"
}

local SUBJECTS = {
	"Bantha", "Consular", "Hutt", "Order", "Krayt", "Mandalorian", "Rancor", "Rebel",
	"Sentinel", "Shadowborn", "Smuggler", "Trooper", "Ursinee", "Wraith", "Youngling","Wampa","Womprat","Warrior","Coat","Bird","Wyyschokk","Knobby-White",
	"Destroyer", "Venator", "Warship", "Fleet", "Rakghoul",
}

--| Variables |--
local directory = MemoryStoreService:GetSortedMap(MAP_NAME)
local startedAt = os.time()
local initialized = false
local shuttingDown = false
local hasHadPlayer = false
local emptyGeneration = 0
local reservedAccessCode: string? = nil
local serverName = ""
local detectedRegion: string? = nil
local detectedLocationName: string? = nil
local regionDetectionStarted = false
local remote: RemoteFunction
local publish: (() -> ())?

--| Local Functions |--
local function hashText(value: string): number
	local hash = 2166136261
	for index = 1, #value do
		hash = bit32.bxor(hash, string.byte(value, index))
		hash = bit32.band(hash * 16777619, 0xFFFFFFFF)
	end
	return hash
end

local function getNameCandidate(hash: number, offset: number): string
	local index = ((hash % (#ADJECTIVES * #SUBJECTS)) + offset) % (#ADJECTIVES * #SUBJECTS)
	local adjective = ADJECTIVES[(index % #ADJECTIVES) + 1]
	local subject = SUBJECTS[(math.floor(index / #ADJECTIVES) % #SUBJECTS) + 1]
	return adjective .. " " .. subject
end

local function getServerNameSeed(): string
	if game.PrivateServerId ~= "" then
		return game.PrivateServerId
	end
	if game.JobId ~= "" then
		return game.JobId
	end
	return tostring(game.PlaceId) .. ":" .. tostring(startedAt)
end

local function resolveUniqueServerName()
	if serverName ~= "" and not string.find(serverName, ",", 1, true) then
		game:SetAttribute("ServerName", serverName)
		return
	end

	local name = getNameCandidate(hashText(getServerNameSeed()), 0)
	serverName = name
	game:SetAttribute("ServerName", name)
end

local function getRegion(): string
	local configured = game:GetAttribute("ServerRegion")
	if typeof(configured) == "string" and configured ~= "" then
		return configured
	end
	if typeof(detectedRegion) == "string" and detectedRegion ~= "" then
		return detectedRegion
	end
	return DIRECTORY_CONFIG.DetectingRegionText
end

local function getMaxPlayers(): number
	local configured = DIRECTORY_CONFIG.DisplayMaxPlayers
	if typeof(configured) == "number" and configured > 0 then
		return math.floor(configured)
	end
	return Players.MaxPlayers
end

local function getIpPrefix(ip: any): string?
	if typeof(ip) ~= "string" then
		return nil
	end

	local first, second, third = string.match(ip, "^(%d+)%.(%d+)%.(%d+)%.%d+$")
	if not first or not second or not third then
		return nil
	end

	return first .. "." .. second .. "." .. third
end

local function normalizeRegionKey(value: any): string
	if typeof(value) ~= "string" then
		return ""
	end
	return string.gsub(value, "[^%w]", "")
end

local function getCidrRegionDisplay(ip: any): string?
	local prefix = getIpPrefix(ip)
	if not prefix then
		return nil
	end

	local map = DIRECTORY_CONFIG.CidrRegionMap
	if typeof(map) ~= "table" then
		return nil
	end

	local display = map[prefix]
	return if typeof(display) == "string" and display ~= "" then display else nil
end

local function getGeoFallbackRegionDisplay(city: any, region: any, country: any): string?
	local fallbackMap = DIRECTORY_CONFIG.GeoRegionFallbackMap
	if typeof(fallbackMap) ~= "table" then
		return nil
	end

	local countryKey = normalizeRegionKey(country)
	if countryKey == "US" or countryKey == "USA" or countryKey == "UnitedStates" or countryKey == "UnitedStatesofAmerica" then
		countryKey = "UnitedStates"
	elseif countryKey == "CA" or countryKey == "CAN" then
		countryKey = "Canada"
	end

	local countryMap = fallbackMap[countryKey]
	if typeof(countryMap) ~= "table" then
		return nil
	end

	for _, rawKey in ipairs({ region, city }) do
		local key = normalizeRegionKey(rawKey)
		local display = countryMap[key]
		if typeof(display) == "string" and display ~= "" then
			return display
		end
	end

	return nil
end

local function getCountryDisplay(country: any): string?
	if typeof(country) ~= "string" or country == "" then
		return nil
	end

	if country == "US" or country == "USA" or country == "United States" or country == "United States of America" then
		return DIRECTORY_CONFIG.DefaultCountryRegionText or "United States"
	end

	if country == "GB" or country == "UK" then
		return "United Kingdom"
	end

	return country
end

local function normalizeRegion(data: any): string?
	if typeof(data) ~= "table" then
		return nil
	end

	local cidrDisplay = getCidrRegionDisplay(data.ip)
	if cidrDisplay then
		return cidrDisplay
	end

	local country = data.country_name or data.country
	local geoFallback = getGeoFallbackRegionDisplay(data.city, data.region or data.regionName, country)
	if geoFallback then
		return geoFallback
	end

	return getCountryDisplay(country)
end

local function detectServerRegion()
	if regionDetectionStarted then
		return
	end
	regionDetectionStarted = true

	task.spawn(function()
		local override = DIRECTORY_CONFIG.RegionOverride
		if typeof(override) == "string" and override ~= "" then
			detectedRegion = override
			detectedLocationName = override
			game:SetAttribute("ServerRegion", override)
			resolveUniqueServerName()
			if publish then
				publish()
			end
			return
		end

		local endpoints = {
			"https://ipapi.co/json/",
			"https://ipinfo.io/json",
		}

		for _, endpoint in ipairs(endpoints) do
			local ok, response = pcall(function()
				return HttpService:GetAsync(endpoint)
			end)
			if ok and typeof(response) == "string" and response ~= "" then
				local decodedOk, decoded = pcall(function()
					return HttpService:JSONDecode(response)
				end)
				local displayLocation = nil
				if decodedOk then
					displayLocation = normalizeRegion(decoded)
				end
				if typeof(displayLocation) == "string" and displayLocation ~= "" then
					detectedRegion = displayLocation
					detectedLocationName = detectedRegion
					game:SetAttribute("ServerRegion", detectedRegion)
					resolveUniqueServerName()
					if publish then
						publish()
					end
					return
				end
			end
		end

		detectedRegion = DIRECTORY_CONFIG.UnknownRegionText
		detectedLocationName = DIRECTORY_CONFIG.UnknownLocationName
		game:SetAttribute("ServerRegion", detectedRegion)
		resolveUniqueServerName()
		if publish then
			publish()
		end
	end)
end

local function getDominantFaction(): string
	local counts: {[string]: number} = {}
	local bestFaction = "Unaffiliated"
	local bestCount = 0

	for _, player in ipairs(Players:GetPlayers()) do
		local data = DataService:GetActiveCharacterData(player)
		local faction = data and data.Info and data.Info.Faction
		if typeof(faction) == "string" and faction ~= "" then
			counts[faction] = (counts[faction] or 0) + 1
			if counts[faction] > bestCount then
				bestFaction = faction
				bestCount = counts[faction]
			end
		end
	end

	return bestFaction
end

local function makeEntry()
	return {
		JobId = game.JobId,
		PlaceId = game.PlaceId,
		PrivateServerId = game.PrivateServerId,
		AccessCode = reservedAccessCode,
		Name = serverName,
		PlayerCount = #Players:GetPlayers(),
		MaxPlayers = getMaxPlayers(),
		DominantFaction = getDominantFaction(),
		AgeSeconds = math.max(0, os.time() - startedAt),
		Region = getRegion(),
		UpdatedAt = os.time(),
	}
end

publish = function()
	if game.JobId == "" or shuttingDown then
		return
	end
	if game.PrivateServerId ~= "" and not reservedAccessCode then
		return
	end

	local ok, err = pcall(function()
		directory:SetAsync(game.JobId, makeEntry(), ENTRY_EXPIRATION_SECONDS, os.time())
	end)
	if not ok then
		warn("[ServerDirectory] Publish failed:", err)
	end
end

local function adoptReservedDirectoryEntry(player: Player)
	if game.PrivateServerId == "" or reservedAccessCode then
		return
	end

	local joinData = player:GetJoinData()
	local teleportData = joinData and joinData.TeleportData
	local pendingKey = typeof(teleportData) == "table" and teleportData.DirectoryPendingKey
	if typeof(pendingKey) ~= "string" or pendingKey == "" then
		return
	end

	local ok, entry = pcall(function()
		return directory:GetAsync(pendingKey)
	end)
	if not ok or typeof(entry) ~= "table" or typeof(entry.AccessCode) ~= "string" then
		return
	end

	reservedAccessCode = entry.AccessCode
	if typeof(entry.Name) == "string" and entry.Name ~= "" then
		serverName = entry.Name
		game:SetAttribute("ServerName", serverName)
	end
	pcall(function()
		directory:RemoveAsync(pendingKey)
	end)
	publish()
end

local function sanitizeEntry(entry: any)
	return {
		JobId = entry.JobId,
		PlaceId = entry.PlaceId,
		PrivateServerId = entry.PrivateServerId,
		Name = entry.Name,
		PlayerCount = entry.PlayerCount,
		MaxPlayers = entry.MaxPlayers,
		DominantFaction = entry.DominantFaction,
		AgeSeconds = entry.AgeSeconds,
		Region = entry.Region,
		UpdatedAt = entry.UpdatedAt,
		IsReserved = entry.AccessCode ~= nil,
	}
end

local function listServers()
	local ok, pages = pcall(function()
		return directory:GetRangeAsync(Enum.SortDirection.Descending, MAX_RESULTS)
	end)

	local servers = {}
	local currentFound = false
	if ok then
		for _, item in ipairs(pages) do
			local entry = item.value
			if typeof(entry) == "table"
				and entry.PlaceId == game.PlaceId
				and typeof(entry.JobId) == "string"
				and os.time() - (entry.UpdatedAt or 0) <= ENTRY_EXPIRATION_SECONDS
			then
				if entry.JobId == game.JobId then
					currentFound = true
				end
				table.insert(servers, sanitizeEntry(entry))
			end
		end
	end

	if not currentFound then
		table.insert(servers, 1, sanitizeEntry(makeEntry()))
	end

	return {
		Ok = true,
		CurrentJobId = game.JobId,
		Servers = servers,
		DirectoryAvailable = ok,
	}
end

local function findServer(identifier: string): any?
	local ok, direct = pcall(function()
		return directory:GetAsync(identifier)
	end)
	if ok and typeof(direct) == "table" then
		return direct
	end

	local rangeOk, entries = pcall(function()
		return directory:GetRangeAsync(Enum.SortDirection.Descending, MAX_RESULTS)
	end)
	if not rangeOk then
		return nil
	end

	local normalized = string.lower(identifier)
	for _, item in ipairs(entries) do
		local entry = item.value
		if typeof(entry) == "table"
			and (string.lower(tostring(entry.Name or "")) == normalized
				or string.lower(tostring(entry.JobId or "")) == normalized)
		then
			return entry
		end
	end
	return nil
end

local function teleportToEntry(player: Player, entry: any, force: boolean?): (boolean, string?)
	if entry.JobId == game.JobId then
		return false, "You are already in this server."
	end
	if not force and (entry.PlayerCount or 0) >= (entry.MaxPlayers or getMaxPlayers()) then
		return false, "That server is full."
	end

	local teleportOk, teleportError = pcall(function()
		if typeof(entry.AccessCode) == "string" and entry.AccessCode ~= "" then
			TeleportService:TeleportToPrivateServer(game.PlaceId, entry.AccessCode, { player })
		else
			TeleportService:TeleportToPlaceInstance(game.PlaceId, entry.JobId, player)
		end
	end)
	if not teleportOk then
		return false, "Unable to join: " .. tostring(teleportError)
	end
	return true, nil
end

local function joinServer(player: Player, identifier: any, force: boolean?): {[string]: any}
	if typeof(identifier) ~= "string" or identifier == "" then
		return { Ok = false, Error = "That server is no longer available." }
	end

	local entry = findServer(identifier)
	if typeof(entry) ~= "table" or entry.PlaceId ~= game.PlaceId then
		return { Ok = false, Error = "That server is no longer available." }
	end

	local ok, err = teleportToEntry(player, entry, force)
	if not ok then
		return { Ok = false, Error = err }
	end

	return { Ok = true }
end

local function removeDirectoryEntry()
	if game.JobId ~= "" then
		pcall(function()
			directory:RemoveAsync(game.JobId)
		end)
	end
end

local function shutdownCurrentServer(reason: string?)
	if shuttingDown then
		return
	end
	shuttingDown = true
	removeDirectoryEntry()

	local notification = require(script.Parent.systemNotification)
	notification.ShowServerShutdownNotification()
	task.wait(0.25)

	for _, player in ipairs(Players:GetPlayers()) do
		player:Kick(reason or "This server is shutting down.")
	end

	if not RunService:IsStudio() then
		pcall(function()
			game:Shutdown()
		end)
	end
end

local function scheduleEmptyShutdown()
	emptyGeneration += 1
	local generation = emptyGeneration
	task.delay(EMPTY_SHUTDOWN_SECONDS, function()
		if initialized and hasHadPlayer and #Players:GetPlayers() == 0 and generation == emptyGeneration then
			shutdownCurrentServer("The empty server has closed.")
		end
	end)
end

--| Module Functions |--
function ServerDirectory.CreateServer(players: {Player}?): (boolean, string)
	local targets = players or {}
	if #targets == 0 then
		return false, "At least one player is required to start a server."
	end

	local ok, accessCode, privateServerId = pcall(function()
		return TeleportService:ReserveServer(game.PlaceId)
	end)
	if not ok then
		return false, "Unable to reserve a server: " .. tostring(accessCode)
	end

	local pendingKey = "reserved:" .. tostring(privateServerId)
	local pendingEntry = {
		JobId = pendingKey,
		PlaceId = game.PlaceId,
		PrivateServerId = privateServerId,
		AccessCode = accessCode,
		Name = getNameCandidate(hashText(tostring(privateServerId)), 0),
		PlayerCount = 0,
		MaxPlayers = getMaxPlayers(),
		DominantFaction = "Unaffiliated",
		AgeSeconds = 0,
		Region = DIRECTORY_CONFIG.StartingRegionText,
		UpdatedAt = os.time(),
	}
	pcall(function()
		directory:SetAsync(pendingKey, pendingEntry, ENTRY_EXPIRATION_SECONDS, os.time())
	end)

	local teleportOk, teleportError = pcall(function()
		TeleportService:TeleportToPrivateServer(game.PlaceId, accessCode, targets, nil, {
			DirectoryPendingKey = pendingKey,
		})
	end)
	if not teleportOk then
		pcall(function()
			directory:RemoveAsync(pendingKey)
		end)
		return false, "Unable to start the server: " .. tostring(teleportError)
	end

	return true, pendingEntry.Name
end

function ServerDirectory.GotoServer(player: Player, identifier: string, force: boolean?): (boolean, string?)
	local result = joinServer(player, identifier, force)
	return result.Ok == true, result.Error
end

function ServerDirectory.ListServers(): {any}
	return listServers().Servers
end

function ServerDirectory.ShutdownServer(identifier: string, reason: string?): (boolean, string?)
	local entry = findServer(identifier)
	if not entry then
		return false, "Server not found."
	end
	if entry.JobId == game.JobId then
		task.spawn(shutdownCurrentServer, reason)
		return true, nil
	end

	local ok, err = pcall(function()
		MessagingService:PublishAsync(SHUTDOWN_TOPIC, {
			JobId = entry.JobId,
			Reason = reason,
		})
	end)
	return ok, if ok then nil else tostring(err)
end

function ServerDirectory.ShutdownCurrentServer(reason: string?)
	task.spawn(shutdownCurrentServer, reason)
end

function ServerDirectory.Init()
	if initialized then return end
	initialized = true
	game:SetAttribute("ServerStartedAtUnix", startedAt)
	serverName = ""
	resolveUniqueServerName()

	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local existing = remotes:FindFirstChild("ServerDirectory")
	if existing and existing:IsA("RemoteFunction") then
		remote = existing
	else
		if existing then existing:Destroy() end
		remote = Instance.new("RemoteFunction")
		remote.Name = "ServerDirectory"
		remote.Parent = remotes
	end

	remote.OnServerInvoke = function(player: Player, action: string, value: any)
		if action == "List" then
			return listServers()
		elseif action == "Join" then
			return joinServer(player, value)
		end
		return { Ok = false, Error = "Unknown server directory request." }
	end

	pcall(function()
		MessagingService:SubscribeAsync(SHUTDOWN_TOPIC, function(message)
			local data = message.Data
			if typeof(data) == "table" and data.JobId == game.JobId then
				task.spawn(shutdownCurrentServer, data.Reason)
			end
		end)
	end)

	Players.PlayerAdded:Connect(function(player)
		adoptReservedDirectoryEntry(player)
		hasHadPlayer = true
		emptyGeneration += 1
	end)
	Players.PlayerRemoving:Connect(function()
		task.defer(function()
			if #Players:GetPlayers() == 0 then
				scheduleEmptyShutdown()
			end
		end)
	end)
	if #Players:GetPlayers() > 0 then
		hasHadPlayer = true
		for _, player in ipairs(Players:GetPlayers()) do
			adoptReservedDirectoryEntry(player)
		end
	end

	TeleportService.TeleportInitFailed:Connect(function(player, _, errorMessage)
		local notify = remotes:FindFirstChild("Notify")
		if notify and notify:IsA("RemoteEvent") then
			notify:FireClient(player, "Server Join Failed", errorMessage)
		end
	end)

	task.spawn(function()
		detectServerRegion()
		resolveUniqueServerName()
		if publish then
			publish()
		end
		while initialized do
			task.wait(HEARTBEAT_SECONDS)
			if publish then
				publish()
			end
		end
	end)

	game:BindToClose(function()
		initialized = false
		removeDirectoryEntry()
	end)
end

return ServerDirectory
