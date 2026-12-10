--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

local Settings = {}
local inputConfig = GameConfig.Input
local settingsConfig = GameConfig.Settings
local keybindDefaults = inputConfig.DefaultKeybinds

Settings.Version = 10

Settings.SettingsOrder = {
	"Gameplay",
	"Keybinds",
	"Combat",
	"Camera",
	"Interface",
	"VideoFX",
	"Audio",
	"Performance",
	"Leaderboard",
}

Settings.Schema = {
	Gameplay = {
		SprintInput = {
			type = "Dropdown",
			options = { "Shift", "Double Tap" },
			default = settingsConfig.Gameplay.SprintInputDefault,
			order = 20,
			label = "Sprint Input",
		},
		CrouchInput = {
			type = "Dropdown",
			options = { "Hold", "Toggle"} ,
			default = settingsConfig.Gameplay.CrouchInputDefault,
			order = 30,
			label = "Crouch Input",
		},
		AutoSheatheOutOfCombat = {
			type = "Toggle",
			default = settingsConfig.Gameplay.AutoSheatheOutOfCombatDefault,
			order = 40,
			label = "Auto Ignite",
		},
	},

	Keybinds = {
		Primary = { type = "Keybind", default = keybindDefaults.Primary, order = 10, label = "Primary Attack" },
		Secondary = { type = "Keybind", default = keybindDefaults.Secondary, order = 20, label = "Heavy Attack" },
		Tertiary = { type = "Keybind", default = keybindDefaults.Tertiary, order = 30, label = "Block / Parry" },
		Dash = { type = "Keybind", default = keybindDefaults.Dash, order = 40, label = "Dash" },
		Run = { type = "Keybind", default = keybindDefaults.Run, order = 50, label = "Run" },
		Crouch = { type = "Keybind", default = keybindDefaults.Crouch, order = 60, label = "Crouch / Slide" },
		Jump = { type = "Keybind", default = keybindDefaults.Jump, order = 70, label = "Jump / Wallrun" },
		EquipPrimary = { type = "Keybind", default = keybindDefaults.EquipPrimary, order = 80, label = "Equip Primary" },
		EquipSecondary = { type = "Keybind", default = keybindDefaults.EquipSecondary, order = 90, label = "Equip Secondary" },
		Ignite = { type = "Keybind", default = keybindDefaults.Ignite, order = 100, label = "Ignite" },
		ToggleStance = { type = "Keybind", default = keybindDefaults.ToggleStance, order = 110, label = "Toggle Stance", requiresStanceSwap = true },
		Execute = { type = "Keybind", default = keybindDefaults.Execute, order = 120, label = "Execute" },
		Carry = { type = "Keybind", default = keybindDefaults.Carry, order = 130, label = "Carry" },
		Interact = { type = "Keybind", default = keybindDefaults.Interact, order = 140, label = "Interact" },
		Menu = { type = "Keybind", default = keybindDefaults.Menu, order = 150, label = "Menu" },
	},

	Combat = {
		ShowIFrameIndicator = { type = "Toggle", default = false, order = 60, label = "I-Frame Indicator" },
	},

	Camera = {
		Sensitivity = { type = "Slider", min = settingsConfig.Camera.Sensitivity.Min, max = settingsConfig.Camera.Sensitivity.Max, step = settingsConfig.Camera.Sensitivity.Step, decimals = 2, default = settingsConfig.Camera.Sensitivity.Default, order = 20, label = "Camera Sensitivity" },
		AimSensitivity = { type = "Slider", min = settingsConfig.Camera.AimSensitivity.Min, max = settingsConfig.Camera.AimSensitivity.Max, step = settingsConfig.Camera.AimSensitivity.Step, decimals = 2, default = settingsConfig.Camera.AimSensitivity.Default, order = 30, label = "Aim Sensitivity" },
	},

	Interface = {
		ShowDisplayNumbers = { type = "Toggle", default = settingsConfig.Interface.ShowDisplayNumbersDefault, order = 10, label = "Display Numbers" },
		SyncedAnimations = { type = "Toggle", default = settingsConfig.Interface.SyncedAnimationsDefault, order = 20, label = "Synced Animations" },
		ShowCooldowns = { type = "Toggle", default = settingsConfig.Interface.ShowCooldownsDefault, order = 50, label = "Cooldown Display" },
		ShowTooltips = { type = "Toggle", default = settingsConfig.Interface.ShowTooltipsDefault, order = 60, label = "Tooltips" },
		ChatTimestamps = { type = "Toggle", default = settingsConfig.Interface.ChatTimestampsDefault, order = 70, label = "Chat Timestamps" },
		CombatTextSize = { type = "Slider", min = settingsConfig.Interface.CombatTextSize.Min, max = settingsConfig.Interface.CombatTextSize.Max, step = settingsConfig.Interface.CombatTextSize.Step, decimals = 2, default = settingsConfig.Interface.CombatTextSize.Default, order = 80, label = "Combat Text Size" },
	},

	VideoFX = {
		EffectDetail = { type = "Dropdown", options = { "Low", "Medium", "High" }, default = settingsConfig.VideoFX.EffectDetailDefault, order = 10, label = "Graphics Detail" },
		CombatVFX = { type = "Dropdown", options = { "Low", "Medium", "High" }, default = settingsConfig.VideoFX.CombatVFXDefault, order = 20, label = "Combat VFX" },
		WeaponTrails = { type = "Toggle", default = settingsConfig.VideoFX.WeaponTrailsDefault, order = 30, label = "Weapon Trails" },
		DamageFlash = { type = "Toggle", default = settingsConfig.VideoFX.DamageFlashDefault, order = 40, label = "Damage Flash" },
		BloodFX = { type = "Toggle", default = settingsConfig.VideoFX.BloodFXDefault, order = 50, label = "Blood FX" },
	},

	Audio = {
		MasterVolume = { type = "Slider", min = settingsConfig.Audio.VolumeMin, max = settingsConfig.Audio.VolumeMax, step = settingsConfig.Audio.VolumeStep, decimals = 2, default = settingsConfig.Audio.MasterVolumeDefault, order = 10, label = "Master Volume" },
		AreaVolume = { type = "Slider", min = settingsConfig.Audio.VolumeMin, max = settingsConfig.Audio.VolumeMax, step = settingsConfig.Audio.VolumeStep, decimals = 2, default = settingsConfig.Audio.AreaVolumeDefault, order = 20, label = "Area Volume" },
		SoundEffectVolume = { type = "Slider", min = settingsConfig.Audio.VolumeMin, max = settingsConfig.Audio.VolumeMax, step = settingsConfig.Audio.VolumeStep, decimals = 2, default = settingsConfig.Audio.SoundEffectVolumeDefault, order = 30, label = "Sound Effects" },
		UserInterfaceVolume = { type = "Slider", min = settingsConfig.Audio.VolumeMin, max = settingsConfig.Audio.VolumeMax, step = settingsConfig.Audio.VolumeStep, decimals = 2, default = settingsConfig.Audio.UserInterfaceVolumeDefault, order = 40, label = "UI Sounds" },
		MusicVolume = { type = "Slider", min = settingsConfig.Audio.VolumeMin, max = settingsConfig.Audio.VolumeMax, step = settingsConfig.Audio.VolumeStep, decimals = 2, default = settingsConfig.Audio.MusicVolumeDefault, order = 50, label = "Music Volume" },
		AmbientVolume = { type = "Slider", min = settingsConfig.Audio.VolumeMin, max = settingsConfig.Audio.VolumeMax, step = settingsConfig.Audio.VolumeStep, decimals = 2, default = settingsConfig.Audio.AmbientVolumeDefault, order = 60, label = "Ambient Volume" },
		CombatVolume = { type = "Slider", min = settingsConfig.Audio.VolumeMin, max = settingsConfig.Audio.VolumeMax, step = settingsConfig.Audio.VolumeStep, decimals = 2, default = settingsConfig.Audio.CombatVolumeDefault, order = 70, label = "Combat Volume" },
	},

	Performance = {
		CharacterDetail = { type = "Dropdown", options = { "Low", "Medium", "High" }, default = settingsConfig.Performance.CharacterDetailDefault, order = 10, label = "Character Detail" },
		MaxVisibleFX = { type = "Dropdown", options = { "Low", "Medium", "High" }, default = settingsConfig.Performance.MaxVisibleFXDefault, order = 20, label = "Max Visible FX" },
	},

	Leaderboard = {
		NameSort_Mode = {
			type = "Toggle",
			path = { "Leaderboard", "NameSort", "Mode" },
			labels = { on = "Character Name", off = "Username" },
			default = settingsConfig.Leaderboard.NameModeDefault,
			order = 10,
			label = "Name Display",
		},
		NameSort_Direction = {
			type = "Toggle",
			path = { "Leaderboard", "NameSort", "Direction" },
			labels = { on = "Ascending", off = "Descending" },
			default = settingsConfig.Leaderboard.NameDirectionDefault,
			order = 20,
			label = "Name Order",
		},
	},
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

local function getPath(def: any, sectionName: string, id: string): {string}
	return def.path or { sectionName, id }
end

local function setNested(tbl: any, path: {string}, value: any)
	local cursor = tbl
	for i = 1, #path - 1 do
		local key = path[i]
		cursor[key] = cursor[key] or {}
		cursor = cursor[key]
	end
	cursor[path[#path]] = value
end

local function getNested(tbl: any, path: {string}): any
	local cursor = tbl
	for _, key in ipairs(path) do
		if typeof(cursor) ~= "table" then
			return nil
		end
		cursor = cursor[key]
	end
	return cursor
end

local function roundToStep(value: number, step: number?): number
	if not step or step <= 0 then
		return value
	end
	return math.floor((value / step) + 0.5) * step
end

function Settings.GetDefaultSettings(): {[string]: any}
	local defaults = {}

	for sectionName, fields in pairs(Settings.Schema) do
		defaults[sectionName] = defaults[sectionName] or {}
		for id, def in pairs(fields) do
			if typeof(def) == "table" then
				setNested(defaults, getPath(def, sectionName, id), deepCopy(def.default))
			end
		end
	end

	return defaults
end

function Settings.GetClientSchema(): {[string]: any}
	return deepCopy(Settings.Schema)
end

function Settings.GetDefinition(path: {string}): (any?, string?, string?)
	for sectionName, fields in pairs(Settings.Schema) do
		for id, def in pairs(fields) do
			if typeof(def) == "table" then
				local defPath = getPath(def, sectionName, id)
				if #defPath == #path then
					local matched = true
					for i, part in ipairs(defPath) do
						if part ~= path[i] then
							matched = false
							break
						end
					end
					if matched then
						return def, sectionName, id
					end
				end
			end
		end
	end

	return nil, nil, nil
end

function Settings.ValidateValue(path: {string}, value: any): (boolean, any)
	local def = Settings.GetDefinition(path)
	if not def then
		return false, nil
	end

	if def.type == "Toggle" then
		if def.labels then
			if value == def.labels.on or value == def.labels.off then
				return true, value
			end
			return false, nil
		end
		return typeof(value) == "boolean", value == true
	elseif def.type == "Slider" then
		local n = tonumber(value)
		if not n then
			return false, nil
		end
		n = math.clamp(n, def.min or n, def.max or n)
		n = roundToStep(n, def.step)
		if def.decimals then
			local scale = 10 ^ def.decimals
			n = math.floor(n * scale + 0.5) / scale
		end
		return true, n
	elseif def.type == "Dropdown" then
		if typeof(def.options) ~= "table" then
			return false, nil
		end
		return table.find(def.options, value) ~= nil, value
	elseif def.type == "Keybind" then
		if typeof(value) ~= "string" then
			return false, nil
		end
		return true, value
	elseif def.type == "TextBox" then
		return typeof(value) == "string", value
	end

	return false, nil
end

function Settings.ApplyMissingDefaults(settings: {[string]: any}?): {[string]: any}
	local merged = if typeof(settings) == "table" then settings else {}
	local defaults = Settings.GetDefaultSettings()

	local function mergeMissing(dst, src)
		for k, v in pairs(src) do
			if typeof(v) == "table" then
				dst[k] = if typeof(dst[k]) == "table" then dst[k] else {}
				mergeMissing(dst[k], v)
			elseif dst[k] == nil then
				dst[k] = v
			end
		end
	end

	mergeMissing(merged, defaults)
	return merged
end

return Settings
