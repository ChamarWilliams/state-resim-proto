--!strict
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer

local MOVEMENT_PATH = ReplicatedStorage.Shared.actionModules.movement

local ABILITY_DATA = require(ReplicatedStorage.Shared.metaData.data.abilities)
local WEAPON_DATA = require(ReplicatedStorage.Shared.metaData.data.weapons)
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

local WeaponController = require(ReplicatedStorage.Shared.actionModules.combat.equip.WeaponController)
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)

local SettingsCatalog: any = nil
pcall(function()
	SettingsCatalog = require(ReplicatedStorage.Shared.metaData.data.settings)
end)

local function DeepCopy(value: any): any
	if typeof(value) ~= "table" then
		return value
	end

	local copy = {}
	for key, child in pairs(value) do
		copy[key] = DeepCopy(child)
	end

	return copy
end

local DEFAULT_KEYBINDS = DeepCopy(GameConfig.Input.DefaultKeybinds)
local KEYBIND_ORDER = DeepCopy(GameConfig.Input.KeybindOrder)

local function LoadCatalogKeybindDefaults()
	if typeof(SettingsCatalog) ~= "table" or typeof(SettingsCatalog.Schema) ~= "table" then
		return
	end

	local keybinds = SettingsCatalog.Schema.Keybinds
	if typeof(keybinds) ~= "table" then
		return
	end

	table.clear(DEFAULT_KEYBINDS)
	table.clear(KEYBIND_ORDER)

	local ordered = {}
	for actionName, def in pairs(keybinds) do
		if typeof(actionName) == "string" and typeof(def) == "table" and def.type == "Keybind" then
			DEFAULT_KEYBINDS[actionName] = tostring(def.default or "")
			table.insert(ordered, {
				name = actionName,
				order = tonumber(def.order) or 9999,
			})
		end
	end

	table.sort(ordered, function(a, b)
		if a.order == b.order then
			return a.name < b.name
		end
		return a.order < b.order
	end)

	for _, item in ipairs(ordered) do
		table.insert(KEYBIND_ORDER, item.name)
	end
end

LoadCatalogKeybindDefaults()

local function NormalizeKeybind(value: any): string
	local raw = tostring(value or ""):gsub("%s+", "")
	local lowered = raw:lower()
	local aliases = {
		lmb = "MouseButton1",
		leftmouse = "MouseButton1",
		leftclick = "MouseButton1",
		rmb = "MouseButton2",
		rightmouse = "MouseButton2",
		rightclick = "MouseButton2",
		mmb = "MouseButton3",
		middlemouse = "MouseButton3",
		middleclick = "MouseButton3",
		mousemiddle = "MouseButton3",
		mouse3 = "MouseButton3",
		mouse4 = "MouseButton4",
		mouse5 = "MouseButton5",
		side1 = "MouseButton4",
		side2 = "MouseButton5",
		sidemouse1 = "MouseButton4",
		sidemouse2 = "MouseButton5",
	}

	if aliases[lowered] then
		return aliases[lowered]
	end
	if lowered:match("^mousebutton%d$") then
		return "MouseButton" .. lowered:sub(-1)
	end
	if #raw == 1 then
		return raw:upper()
	end

	return raw
end

local function GetEnumItem(enumType: Enum, name: string): EnumItem?
	local enumItem = enumType[name]
	return if enumItem and enumItem.EnumType == enumType then enumItem else nil
end

local function BindNameToInputSource(bindName: string): EnumItem?
	local normalized = NormalizeKeybind(bindName)
	if normalized == "" then
		return nil
	end

	if normalized:match("^MouseButton%d$") then
		local inputType = GetEnumItem(Enum.UserInputType, normalized)
		if inputType then
			return inputType
		end
	end

	local keyCode = GetEnumItem(Enum.KeyCode, normalized)
	if keyCode then
		return keyCode
	end

	local inputType = GetEnumItem(Enum.UserInputType, normalized)
	if inputType then
		return inputType
	end

	return nil
end

local function IsSettingsOpen(): boolean
	local playerGui = player:FindFirstChild("PlayerGui")
	local primaryUI = playerGui and playerGui:FindFirstChild("PrimaryUI")
	local systemGui = primaryUI and primaryUI:FindFirstChild("System")
	local settingsFrame = systemGui and systemGui:FindFirstChild("Settings")
	return settingsFrame ~= nil and settingsFrame:GetAttribute("SettingsOpen") == true
end

local function IsCmdrOpenOrFocused(): boolean
	local focusedTextBox = UserInputService:GetFocusedTextBox()
	if focusedTextBox and focusedTextBox:FindFirstAncestor("Cmdr") then
		return true
	end

	local playerGui = player:FindFirstChild("PlayerGui")
	local cmdrGui = playerGui and playerGui:FindFirstChild("Cmdr")
	if cmdrGui and cmdrGui:IsA("ScreenGui") then
		local frame = cmdrGui:FindFirstChild("Frame")
		return frame ~= nil and frame:IsA("GuiObject") and frame.Visible == true
	end

	return false
end

local InputHandler = {
	BindingMap = {},
	ActionBinds = {},
	Settings = nil,
	Actions = {},
	ActiveModules = {},
	UnlockedStances = { ["Single"] = true },
	CanSwapStance = false,

	Config = {
		DefaultBufferWindow = GameConfig.Input.DefaultBufferWindow,
		Buffer = DeepCopy(GameConfig.Input.Buffer),
		Hold = DeepCopy(GameConfig.Input.Hold),
		HoldEndImmediate = DeepCopy(GameConfig.Input.HoldEndImmediate),
	},

	_Buffer = {},
	_Held = {},
	_LastFire = {},
	_LastForwardTap = 0,
	_DoubleTapRunning = false,
	_BufferConn = nil,

	_RunController = nil,
	_CarryOverrideKey = nil,
}

function InputHandler:HasStanceSwapPermission(): boolean
	return self.CanSwapStance == true
end

function InputHandler:ResetRuntime()
	table.clear(self._Buffer)
	table.clear(self._Held)
	table.clear(self._LastFire)
end

function InputHandler:UnbindAction(actionName)
	for key, action in pairs(self.BindingMap) do
		if action == actionName then
			self.BindingMap[key] = nil
		end
	end
	self.ActionBinds[actionName] = nil
end

function InputHandler:RebindAction(actionName, newKeyCode)
	local inputSource = if typeof(newKeyCode) == "string" then BindNameToInputSource(newKeyCode) else newKeyCode
	if not inputSource then
		self:UnbindAction(actionName)
		return false
	end

	self:UnbindAction(actionName)
	self.BindingMap[inputSource] = actionName
	self.ActionBinds[actionName] = inputSource
	return true
end

function InputHandler:ApplySettings(settingsBundle)
	local settings = settingsBundle
	if typeof(settingsBundle) == "table" and typeof(settingsBundle.Settings) == "table" then
		settings = settingsBundle.Settings
	end
	if typeof(settings) ~= "table" then
		settings = {}
	end

	self.Settings = settings
	table.clear(self.BindingMap)
	table.clear(self.ActionBinds)

	local keybinds = if typeof(settings.Keybinds) == "table" then settings.Keybinds else {}
	for _, actionName in ipairs(KEYBIND_ORDER) do
		local inputSource = BindNameToInputSource(keybinds[actionName] or DEFAULT_KEYBINDS[actionName])
		if inputSource then
			self.ActionBinds[actionName] = inputSource
			if self.BindingMap[inputSource] == nil then
				self.BindingMap[inputSource] = actionName
			end
		else
			self.ActionBinds[actionName] = nil
		end
	end

	if self._CarryOverrideKey then
		self:RebindAction("Carry", self._CarryOverrideKey)
	end

	local gameplay = if typeof(settings.Gameplay) == "table" then settings.Gameplay else {}
	local bufferWindow = tonumber(gameplay.InputBuffer)
	if bufferWindow then
		self.Config.DefaultBufferWindow = math.clamp(bufferWindow, 0, 0.35)
	end
end

function InputHandler:RefreshSettings()
	local remotes = ReplicatedStorage:FindFirstChild("Remotes") or ReplicatedStorage:WaitForChild("Remotes", 5)
	local getSettings = remotes and remotes:FindFirstChild("GetSettings")
	if getSettings and getSettings:IsA("RemoteFunction") then
		local ok, bundle = pcall(function()
			return getSettings:InvokeServer()
		end)
		if ok and typeof(bundle) == "table" then
			self:ApplySettings(bundle)
			return
		end
	end

	self:ApplySettings({ Keybinds = DEFAULT_KEYBINDS })
end

function InputHandler:IsActionInputDown(actionName: string): boolean
	local inputSource = self.ActionBinds[actionName]
	if not inputSource then
		return false
	end

	if inputSource.EnumType == Enum.KeyCode then
		return UserInputService:IsKeyDown(inputSource)
	elseif inputSource.EnumType == Enum.UserInputType then
		return UserInputService:IsMouseButtonPressed(inputSource)
	end

	return false
end

function InputHandler:GetModule(category)
	return self.ActiveModules[category]
end

function InputHandler:Register(category, callback, moduleRef)
	self.Actions[category] = callback
	if moduleRef then
		self.ActiveModules[category] = moduleRef
	end
end

function InputHandler:SetRunController(runController)
	self._RunController = runController
end

function InputHandler:SetCarryOverrideKey(key: string?)
	self._CarryOverrideKey = key
end

function InputHandler:StopRun()
	local char = player.Character
	if not char then return end

	local runController = self._RunController
	if runController and runController.StopRunning then
		runController.StopRunning(char, nil, nil, nil)
		return
	end

	local runAction = self.Actions.Run
	if runAction then
		runAction(Enum.UserInputState.End, nil)
	end
end

function InputHandler:_GameplaySetting(name: string, fallback: any): any
	local settings = self.Settings
	local gameplay = if typeof(settings) == "table" and typeof(settings.Gameplay) == "table" then settings.Gameplay else nil
	local value = gameplay and gameplay[name]
	return if value ~= nil then value else fallback
end

function InputHandler:_SprintInputMode(): string
	local mode = tostring(self:_GameplaySetting("SprintInput", "Shift"))
	if mode == "Hold" then
		return "Shift"
	end
	if mode == "Double Tap" then
		return "Double Tap"
	end
	return "Shift"
end

function InputHandler:_CrouchInputMode(): string
	local mode = tostring(self:_GameplaySetting("CrouchInput", "Hold"))
	return if mode == "Toggle" then "Toggle" else "Hold"
end

function InputHandler:_IsForwardInputDown(): boolean
	return UserInputService:IsKeyDown(Enum.KeyCode.W)
end

function InputHandler:_CanKeepDoubleTapSprint(): boolean
	local char = player.Character
	if not char then
		return false
	end

	local humanoid = char:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.MoveDirection.Magnitude <= 0 then
		return false
	end

	if not self:_IsForwardInputDown() then
		return false
	end

	if StateManager:GetClientState("Locked")
		or StateManager:GetClientState("Action")
		or StateManager:GetClientState("Stunned")
		or StateManager:GetClientState("Ragdoll") then
		return false
	end

	return true
end

function InputHandler:_TryDoubleTapSprint(inputObject: InputObject)
	if self:_SprintInputMode() ~= "Double Tap" then
		return
	end
	if inputObject.KeyCode ~= Enum.KeyCode.W then
		return
	end

	local now = os.clock()
	if now - self._LastForwardTap <= GameConfig.Input.Sprint.DoubleTapWindowSeconds then
		local runAction = self.Actions.Run
		if runAction then
			if self._DoubleTapRunning then
				return
			end
			self._DoubleTapRunning = true
			runAction(Enum.UserInputState.Begin, inputObject)
		end
	end
	self._LastForwardTap = now
end

local function CheckStancePermission(stanceName)
	if stanceName == "Single" then return true end
	return InputHandler.UnlockedStances[stanceName] == true
end

local function GetCurrentValidStance(char, slotName)
	local weaponID = char:GetAttribute(slotName .. "WeaponID")
	if not weaponID or weaponID == "None" then return nil end

	local meta = WEAPON_DATA[weaponID]
	if not meta then return "Single" end

	local savedStance = char:GetAttribute(slotName .. "Stance") or "Single"
	local allowed = meta.AllowedStances or { "Single" }
	local isValid = false

	for _, s in ipairs(allowed) do
		if s == savedStance then
			isValid = true
			break
		end
	end

	if not isValid or not CheckStancePermission(savedStance) then
		return "Single"
	end

	if savedStance == "Cross" then
		local otherSlot = (slotName == "Primary") and "Secondary" or "Primary"
		local otherID = char:GetAttribute(otherSlot .. "WeaponID")
		if not otherID or otherID == "None" then
			return "Single"
		end

		local otherStance = char:GetAttribute(otherSlot .. "Stance")
		if otherStance == "Dual" then
			return "Single"
		end
	end

	return savedStance
end

local function GetNextStance(char, slotName)
	local currentStance = GetCurrentValidStance(char, slotName)
	if not currentStance then return nil end

	local weaponID = char:GetAttribute(slotName .. "WeaponID")
	local meta = WEAPON_DATA[weaponID]
	local allowed = meta.AllowedStances or { "Single" }

	local validOptions = {}
	for _, s in ipairs(allowed) do
		if CheckStancePermission(s) then
			local canUse = true
			if s == "Cross" then
				local otherSlot = (slotName == "Primary") and "Secondary" or "Primary"
				local otherID = char:GetAttribute(otherSlot .. "WeaponID")
				if not otherID or otherID == "None" then canUse = false end
				local otherStance = char:GetAttribute(otherSlot .. "Stance")
				if otherStance == "Dual" then canUse = false end
			end
			if canUse then table.insert(validOptions, s) end
		end
	end

	local nextStance = currentStance
	for i, s in ipairs(validOptions) do
		if s == currentStance then
			nextStance = validOptions[(i % #validOptions) + 1]
			break
		end
	end

	return nextStance
end

local function GetFormModule(formName)
	local formsFolder = ReplicatedStorage.Shared.actionModules.combat.forms
	return formsFolder:FindFirstChild(formName)
end

function InputHandler:_BufferWindowFor(_: string): number
	return self.Config.DefaultBufferWindow
end

function InputHandler:_QueueBuffered(category: string, state: Enum.UserInputState, io: any?)
	if state == Enum.UserInputState.End then
		return
	end
	if not self.Config.Buffer[category] then return end
	self._Buffer[category] = { t = os.clock(), state = state, io = io }
end

function InputHandler:_ConsumeBuffered(category: string): boolean
	local b = self._Buffer[category]
	if not b then return false end
	self._Buffer[category] = nil

	if (os.clock() - b.t) > self:_BufferWindowFor(category) then
		return false
	end

	local fn = self.Actions[category]
	if fn then
		fn(b.state, b.io)
		return true
	end
	return false
end

function InputHandler:_CanExecute(category: string): boolean
	local char = player.Character
	if not char then return false end

	if category == "Primary" or category == "Secondary" or category == "Tertiary" then
		local form = self.ActiveModules.Primary
		if category == "Primary" and form and form.CanBufferAction then
			local ok, res = pcall(function()
				return form:CanBufferAction(char, category)
			end)
			if ok and res == true then
				return true
			end
		end

		if form and form.CanPerformAction then
			local ok, res = pcall(function()
				return form:CanPerformAction(char, category)
			end)
			if ok then return res == true end
		end

		if StateManager:GetClientState("Action") then return false end
		if StateManager:GetClientState("Stunned") then return false end
		if StateManager:GetClientState("Ragdoll") then return false end
	end

	return true
end

function InputHandler:_TryExecuteOrBuffer(category: string, state: Enum.UserInputState, io: any?)
	if state == Enum.UserInputState.End then
		self._Buffer[category] = nil
		local fn = self.Actions[category]
		if fn then fn(state, io) end
		return
	end

	if self:_CanExecute(category) then
		local fn = self.Actions[category]
		if fn then fn(state, io) end
	else
		self:_QueueBuffered(category, state, io)
	end
end

function InputHandler:_StartPoll()
	if self._BufferConn then return end

	self._BufferConn = RunService.Heartbeat:Connect(function()
		local now = os.clock()

		if IsSettingsOpen() then
			table.clear(self._Buffer)
			table.clear(self._Held)
			table.clear(self._LastFire)
			return
		end

		if self._Held.Primary and not self:IsActionInputDown("Primary") then
			self._Held.Primary = false
			self._Buffer.Primary = nil
		end
		if self._Held.Secondary and not self:IsActionInputDown("Secondary") then
			self._Held.Secondary = false
			self._Buffer.Secondary = nil
		end

		for category, b in pairs(self._Buffer) do
			if b and (now - b.t) > self:_BufferWindowFor(category) then
				self._Buffer[category] = nil
			end
		end

		for category, held in pairs(self._Held) do
			if held then
				local holdCfg = self.Config.Hold[category]
				if holdCfg and holdCfg.Enabled then
					local last = self._LastFire[category] or 0
					local delay = holdCfg.RepeatDelay or 0.08
					if (now - last) >= delay then
						self._LastFire[category] = now
						self:_TryExecuteOrBuffer(category, Enum.UserInputState.Begin, nil)
					end
				end
			end
		end

		for category, _ in pairs(self._Buffer) do
			if self:_CanExecute(category) then
				self:_ConsumeBuffered(category)
			end
		end

		if self._DoubleTapRunning and not self:_CanKeepDoubleTapSprint() then
			self._DoubleTapRunning = false
			self:StopRun()
		end
	end)
end

function InputHandler:LoadForm(formName)
	if not formName then return end

	local formModulePath = GetFormModule(formName)
	if not formModulePath then return end

	local ok, module = pcall(require, formModulePath)
	if not ok then return end

	self:Register("Primary", function(state, _)
		if state ~= Enum.UserInputState.Begin then return end
		if module.Primary then module:Primary(player.Character) end
	end, module)

	self:Register("Secondary", function(state, _)
		if state ~= Enum.UserInputState.Begin then return end
		if module.Secondary then module:Secondary(player.Character) end
	end, module)

	self:Register("Tertiary", function(state, _)
		if module.Tertiary then module:Tertiary(player.Character, state) end
	end, module)

	self.ActiveForm = formName
	self:_StartPoll()
end

local Executors = {
	Passive = function(module, state, category)
		local char = player.Character
		if not char then return end

		local root = char:FindFirstChild("HumanoidRootPart")
		local hum = char:FindFirstChildOfClass("Humanoid")
		if not root or not hum then return end

		if state == Enum.UserInputState.Begin then
			if module.Start then
				module.Start(module, char, root, hum)
			end
		elseif state == Enum.UserInputState.End then
			local stopFn = module.Stop or module.End
			if stopFn then
				stopFn(module, char, root, hum)
			end
		end
	end,

	Equip = function(slotName, state)
		if state ~= Enum.UserInputState.Begin then return end
		local char = player.Character
		if not char then return end

		if slotName == "Secondary" then
			local primStance = char:GetAttribute("PrimaryStance")
			local primEquipped = (char:GetAttribute("EquippedWeaponSlot") == "Primary")
			if primEquipped and primStance == "Dual" then
				return
			end
		end

		local stanceToEquip = GetCurrentValidStance(char, slotName)
		print("Equip")
		WeaponController:RequestEquip(slotName, stanceToEquip)
	end,

	Ignite = function(state)
		if state ~= Enum.UserInputState.Begin then return end
		WeaponController:RequestIgnite()
	end,

	ToggleStance = function(state)
		if state ~= Enum.UserInputState.Begin then return end
		if not InputHandler:HasStanceSwapPermission() then return end

		local char = player.Character
		if not char then return end

		local currentSlot = char:GetAttribute("EquippedWeaponSlot")
		if not currentSlot or currentSlot == "None" then return end

		local nextStance = GetNextStance(char, currentSlot)
		if nextStance then
			WeaponController:RequestStanceSwitch(currentSlot, nextStance)
		end
	end,
}

function InputHandler:LoadAbilities(abilityList)
	if not abilityList then return end

	for _, abilityName in ipairs(abilityList) do
		local profile = ABILITY_DATA[abilityName]
		if not profile then continue end

		if profile.Category == "StanceUnlock" and profile.UnlockKey then
			self.UnlockedStances[profile.UnlockKey] = true
		elseif profile.Category == "StanceSwapUnlock" then
			self.CanSwapStance = true
		elseif profile.Category == "CarryOverride" then
			self:SetCarryOverrideKey(profile.OverrideKey)
		elseif profile.ClientModule then
			local ok, module = pcall(require, profile.ClientModule)
			if ok then
				if profile.OverrideKey then
					self:RebindAction(profile.Category, profile.OverrideKey)
				end

				self:Register(profile.Category, function(state, io)
					Executors.Passive(module, state, profile.Category)
				end, module)
			end
		end
	end
end

function InputHandler:LoadDefaults()
	local okRun, RunMod = pcall(require, MOVEMENT_PATH.run.run)
	if okRun then
		self:SetRunController(RunMod)
		self:Register("Run", function(state, io) Executors.Passive(RunMod, state, "Run") end, RunMod)
	end

	local okDash, DashMod = pcall(require, MOVEMENT_PATH.dash.dash)
	if okDash then
		self:Register("Dash", function(state, io) Executors.Passive(DashMod, state, "Dash") end, DashMod)
	end

	local okCrouch, CrouchMod = pcall(require, MOVEMENT_PATH.crouch.crouch)
	if okCrouch then
		self:Register("Crouch", function(state, io) Executors.Passive(CrouchMod, state, "Crouch") end, CrouchMod)
	end

	local okGrip, GripMod = pcall(require, ReplicatedStorage.Shared.actionModules.combat.interactions.Execute)
	if okGrip then
		self:Register("Execute", function(state) Executors.Passive(GripMod, state, "Execute") end, GripMod)
	end

	local okCarry, CarryMod = pcall(require, ReplicatedStorage.Shared.actionModules.combat.interactions.Carry)
	if okCarry then
		self:Register("Carry", function(state) Executors.Passive(CarryMod, state, "Carry") end, CarryMod)
	end

	local okWR, WallRunMod = pcall(require, MOVEMENT_PATH.wallrun.wallrun)
	if okWR then
		self:Register("Jump", function(state, io)
			local char = player.Character
			if not char or state ~= Enum.UserInputState.Begin then return end
			local root = char:FindFirstChild("HumanoidRootPart")
			local hum = char:FindFirstChildOfClass("Humanoid")
			if not root or not hum then return end
			local handled = false
			if WallRunMod and WallRunMod.Start then handled = WallRunMod:Start(char, root, hum) end
			if not handled and hum then hum.Jump = true end
		end, WallRunMod)
	end

	self:Register("EquipPrimary", function(state, io) Executors.Equip("Primary", state) end)
	self:Register("EquipSecondary", function(state, io) Executors.Equip("Secondary", state) end)
	self:Register("Ignite", Executors.Ignite)
	self:Register("ToggleStance", Executors.ToggleStance)

	self:_StartPoll()
end

local function Dispatch(inputObject, inputState)
	if IsSettingsOpen() or IsCmdrOpenOrFocused() then
		return
	end

	if inputState == Enum.UserInputState.Begin then
		InputHandler:_TryDoubleTapSprint(inputObject)
	elseif inputObject.KeyCode == Enum.KeyCode.W and InputHandler._DoubleTapRunning then
		InputHandler._DoubleTapRunning = false
		InputHandler:StopRun()
	end

	local inputSource = (inputObject.KeyCode ~= Enum.KeyCode.Unknown) and inputObject.KeyCode or inputObject.UserInputType
	local category = InputHandler.BindingMap[inputSource]

	if not category then return end

	if category == "Run" and InputHandler:_SprintInputMode() == "Double Tap" then
		return
	end

	if category == "Crouch" then
		local fn = InputHandler.Actions.Crouch
		if not fn then return end

		if InputHandler:_CrouchInputMode() == "Toggle" then
			if inputState == Enum.UserInputState.Begin then
				fn(inputState, inputObject)
			end
			return
		end

		fn(inputState, inputObject)
		return
	end

	if category == "Primary" then
		if inputState == Enum.UserInputState.Begin then
			InputHandler._Held.Primary = true
			InputHandler._LastFire.Primary = 0
			InputHandler:_TryExecuteOrBuffer("Primary", inputState, inputObject)
		else
			InputHandler._Held.Primary = false
			InputHandler._Buffer.Primary = nil
		end
		return
	end

	if category == "Secondary" then
		if inputState == Enum.UserInputState.Begin then
			InputHandler._Held.Secondary = true
			InputHandler._LastFire.Secondary = 0
			InputHandler:_TryExecuteOrBuffer("Secondary", inputState, inputObject)
		else
			InputHandler._Held.Secondary = false
			InputHandler._Buffer.Secondary = nil
		end
		return
	end

	if category == "Tertiary" then
		if inputState == Enum.UserInputState.End then
			InputHandler._Buffer.Tertiary = nil
		end
		InputHandler:_TryExecuteOrBuffer("Tertiary", inputState, inputObject)
		return
	end

	if inputState == Enum.UserInputState.Begin and InputHandler.Config.Buffer[category] then
		InputHandler:_TryExecuteOrBuffer(category, inputState, inputObject)
		return
	end

	local fn = InputHandler.Actions[category]
	if fn then
		fn(inputState, inputObject)
	end
end

UserInputService.InputBegan:Connect(function(io, gp)
	if IsCmdrOpenOrFocused() then return end
	if gp and io.KeyCode ~= Enum.KeyCode.Space then return end
	Dispatch(io, Enum.UserInputState.Begin)
end)

UserInputService.InputEnded:Connect(function(io, gp)
	if IsCmdrOpenOrFocused() then return end
	if gp and io.KeyCode ~= Enum.KeyCode.Space then return end
	Dispatch(io, Enum.UserInputState.End)
end)

UserInputService.JumpRequest:Connect(function()
	if IsCmdrOpenOrFocused() then return end
	Dispatch({ KeyCode = Enum.KeyCode.Space, UserInputType = Enum.UserInputType.Keyboard }, Enum.UserInputState.Begin)
end)

InputHandler:RefreshSettings()

return InputHandler
