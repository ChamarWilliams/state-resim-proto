--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DataService = require(script.Parent.Parent.data.data)
local Remote = require(script.Parent.Parent.NetworkService.network.remotes)

local SettingsService = {}
SettingsService.remotes = nil
SettingsService._pendingSaves = {} :: {[Player]: boolean}

local function loadSettingsCatalog()
	local shared = ReplicatedStorage:WaitForChild("Shared")
	local metaData = shared:WaitForChild("metaData")
	local dataFolder = metaData:WaitForChild("data")
	local catalogModule = dataFolder:WaitForChild("settings")
	local catalog = require(catalogModule :: ModuleScript)

	if typeof(catalog) ~= "table"
		or typeof(catalog.Version) ~= "number"
		or typeof(catalog.GetDefaultSettings) ~= "function"
		or typeof(catalog.GetClientSchema) ~= "function"
		or typeof(catalog.ApplyMissingDefaults) ~= "function"
		or typeof(catalog.ValidateValue) ~= "function" then
		error("SettingsCatalog is invalid. Expected ReplicatedStorage.Shared.metaData.data.Settings")
	end

	return catalog
end

local SettingsCatalog = loadSettingsCatalog()

local OLD_V5_KEYBINDS = {
	Tertiary = "MouseButton2",
	EquipPrimary = "One",
	EquipSecondary = "Two",
	Ignite = "Z",
	ToggleStance = "X",
}

local function deepCopy(value: any): any
	if typeof(value) ~= "table" then
		return value
	end

	local copy = {}
	for k, v in pairs(value) do
		copy[k] = deepCopy(v)
	end
	return copy
end

local function isValidPath(keyPath: any): boolean
	if typeof(keyPath) ~= "table" or #keyPath == 0 or #keyPath > 6 then
		return false
	end

	for _, key in ipairs(keyPath) do
		if typeof(key) ~= "string" or key == "" then
			return false
		end
	end

	return true
end

local function getSettingsTable(player: Player)
	local charData = DataService:GetActiveCharacterData(player)
	if not charData then
		return nil
	end

	charData.Settings = SettingsCatalog.ApplyMissingDefaults(charData.Settings)
	if (tonumber(charData.SettingsVersion) or 0) < SettingsCatalog.Version then
		local defaults = SettingsCatalog.GetDefaultSettings()
		local keybinds = charData.Settings.Keybinds
		local migrated = false
		if typeof(keybinds) == "table" and typeof(defaults.Keybinds) == "table" then
			for actionName, oldValue in pairs(OLD_V5_KEYBINDS) do
				if keybinds[actionName] == oldValue then
					keybinds[actionName] = defaults.Keybinds[actionName]
					migrated = true
				end
			end
		end
		if migrated and typeof(DataService.MarkDirty) == "function" then
			DataService:MarkDirty(player)
		end
	end
	charData.SettingsVersion = SettingsCatalog.Version
	charData.SettingsOrder = SettingsCatalog.SettingsOrder
	charData.SettingsSchema = SettingsCatalog.GetClientSchema()

	return charData.Settings
end

-- Client fires GetSettings:InvokeServer() as soon as its UI controller script runs, which
-- can easily race ahead of LoadProfile finishing (a DataStore round trip, worse under
-- retries/contention). GetActiveCharacterData returning nil here used to fail the whole
-- request immediately, and the client had no nil-guard on the response, crashing
-- SettingsUI.init downstream. Wait briefly for data to actually finish loading first.
local GET_SETTINGS_WAIT_TIMEOUT = 8

function SettingsService:GetSettings(player: Player)
	local deadline = os.clock() + GET_SETTINGS_WAIT_TIMEOUT
	while not DataService:IsDataLoaded(player) and os.clock() < deadline do
		if not player.Parent then
			return nil
		end
		task.wait(0.1)
	end

	local charData = DataService:GetActiveCharacterData(player)
	if not charData then return nil end

	local settings = getSettingsTable(player)
	if not settings then return nil end

	return {
		Settings = deepCopy(settings),
		SettingsVersion = SettingsCatalog.Version,
		SettingsOrder = deepCopy(SettingsCatalog.SettingsOrder),
		SettingsSchema = SettingsCatalog.GetClientSchema(),
	}
end

function SettingsService:SetSetting(player: Player, keyPath: {string}, value: any)
	if not isValidPath(keyPath) then
		warn("[SettingsService] Rejected invalid settings path from", player.Name)
		return
	end

	local ok, normalizedValue = SettingsCatalog.ValidateValue(keyPath, value)
	if not ok then
		warn("[SettingsService] Rejected invalid setting", player.Name, table.concat(keyPath, "."), tostring(value))
		return
	end

	local settings = getSettingsTable(player)
	if not settings then return end

	local t = settings
	for i = 1, #keyPath - 1 do
		local key = keyPath[i]
		if typeof(t[key]) ~= "table" then
			t[key] = {}
		end
		t = t[key]
	end

	local finalKey = keyPath[#keyPath]
	t[finalKey] = normalizedValue

	if self._pendingSaves[player] then
		return
	end

	self._pendingSaves[player] = true
	task.delay(2, function()
		self._pendingSaves[player] = nil
		if player.Parent and typeof(DataService.SaveNow) == "function" then
			DataService:SaveNow(player)
		end
	end)
end

local function onGetSettings(player: Player)
	return SettingsService:GetSettings(player)
end

local function onSetSetting(player: Player, keyPath: {string}, value: any)
	SettingsService:SetSetting(player, keyPath, value)
end

function SettingsService:Init()
	self.remotes = {
		SetSetting = Remote:GetEvent("SetSetting"),
		GetSettings = Remote:GetFunction("GetSettings"),
	}

	self.remotes.SetSetting.OnServerEvent:Connect(onSetSetting)
	self.remotes.GetSettings.OnServerInvoke = onGetSettings

	game:GetService("Players").PlayerRemoving:Connect(function(player)
		self._pendingSaves[player] = nil
	end)

end

return SettingsService
