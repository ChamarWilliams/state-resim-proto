local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterPlayer = game:GetService("StarterPlayer")
local StarterGui = game:GetService("StarterGui")

local localPlayer = Players.LocalPlayer

local ClientNetworkService = require(script.services.NetworkService.client)
local InputHandler = require(script.input.inputs)
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local AnimationManager = require(ReplicatedStorage.Shared.animationHandler.animations)
local RagdollClient = require(ReplicatedStorage.Shared.state.Ragdoll)
local SpeedService = require(ReplicatedStorage.Shared.speed.speed)
local Cooldowns = require(ReplicatedStorage.Shared.cooldown.cooldowns)
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)
local Cmdr = require(ReplicatedStorage:WaitForChild("CmdrClient"))

local function getKeyCode(name: string): Enum.KeyCode?
	local keyCode = Enum.KeyCode[name]
	return if keyCode and keyCode.EnumType == Enum.KeyCode then keyCode else nil
end

local cmdrKeys = {}
for _, keyName in ipairs(GameConfig.Framework.Cmdr.ActivationKeyNames) do
	local keyCode = getKeyCode(keyName)
	if keyCode then
		table.insert(cmdrKeys, keyCode)
	end
end
Cmdr:SetActivationKeys(if #cmdrKeys > 0 then cmdrKeys else { Enum.KeyCode.F2 })

local PlayerModule = require(localPlayer:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule"))
local Controls = PlayerModule:GetControls()
Controls:Disable()

local DefaultFunctions = ReplicatedStorage.Remotes:WaitForChild("DefaultFunctions")
local resetBindable = Instance.new("BindableEvent")

ClientNetworkService:Init()

local keysPressed = { W = false, A = false, S = false, D = false, Space = false }
local JUMP_COOLDOWN = GameConfig.Cooldowns.Jump

local lastCombatState = nil 
local resetLocked = false

local animHandler = nil
local deathConn: RBXScriptConnection? = nil
local activeCharacter: Model? = nil

local function waitForWorkspaceCharacter(char: Model, timeout: number?): boolean
	local deadline = os.clock() + (timeout or 8)
	while os.clock() < deadline do
		if char.Parent and char:IsDescendantOf(Workspace) then
			return true
		end
		task.wait()
	end

	return char.Parent ~= nil and char:IsDescendantOf(Workspace)
end

local function getReadyCharacter(): Model?
	local char = localPlayer.Character
	if not char or char ~= activeCharacter or not char.Parent then
		return nil
	end

	if not char:FindFirstChildOfClass("Humanoid") or not char:FindFirstChild("HumanoidRootPart") then
		return nil
	end

	return char
end

local function isTextInputFocused(): boolean
	return UserInputService:GetFocusedTextBox() ~= nil
end

local function clearMovementInput()
	local changed = false
	for key in pairs(keysPressed) do
		if keysPressed[key] then
			keysPressed[key] = false
			changed = true
		end
	end

	if changed then
		ClientNetworkService.MoveDir = Vector3.zero
		local char = getReadyCharacter()
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum then
			hum:Move(Vector3.zero, false)
		end
	end
end

local function FetchProfileData()
	local getDataRemote = ReplicatedStorage.Remotes:FindFirstChild("getData")
	if not getDataRemote then return nil end

	local fullData = getDataRemote:InvokeServer()
	if not fullData or not fullData.CharacterSlots then return nil end

	local activeSlotIndex = fullData.ActiveSlot or 1
	local activeSlot = fullData.CharacterSlots[activeSlotIndex]
	if not activeSlot or not activeSlot.Active then return nil end

	local characterData = activeSlot.CharacterData
	local equipment = characterData.Equipment
	local abilities = characterData.Abilities
	local cosmetics = characterData.Cosmetics
	local race = characterData.Race
	local baseStats = characterData.PlayerStatsBase

	return {
		equipment = equipment or {},
		abilities = abilities or {},
		cosmetics = cosmetics or {},
		race = race or {},
		baseStats = baseStats or {},
	}
end

local function requestReset()
	local character = localPlayer.Character
	if not character then return end

	local combatState = StateManager.Peek(character, "CombatTag")
	local inCombat = combatState and combatState.Sources and next(combatState.Sources) ~= nil

	if inCombat then
		return
	end

	DefaultFunctions:FireServer("RequestReset")
end

local function updateResetState()
	local character = localPlayer.Character
	if not character then return end

	local combatState = StateManager.Peek(character, "CombatTag")
	local inCombat = (combatState and combatState.Sources and next(combatState.Sources) ~= nil) == true

	if inCombat == lastCombatState then
		return
	end

	lastCombatState = inCombat

	local success = false
	while not success do
		success = pcall(function()
			if inCombat then
				StarterGui:SetCore("ResetButtonCallback", false)
			else
				StarterGui:SetCore("ResetButtonCallback", resetBindable)
			end
		end)
		if not success then task.wait(0.1) end
	end
end

local function ClearLocalCombatState()
	StateManager:ClearAllStates(localPlayer)
	Cooldowns:ClearAll(localPlayer)
	InputHandler._Held.Primary = false
	InputHandler._Held.Secondary = false
	InputHandler:ResetRuntime()
	for key in pairs(keysPressed) do
		keysPressed[key] = false
	end
	ClientNetworkService.MoveDir = Vector3.zero
	if typeof(ClientNetworkService.ClearRollbackLocalTransientStates) == "function" then
		ClientNetworkService:ClearRollbackLocalTransientStates()
	end
	local char = localPlayer.Character
	if char then
		SpeedService:ClearAllModifiers(char)
	end
end

local function doJump()
	local char = getReadyCharacter()
	if not char then return end

	if Cooldowns:IsOnCooldown("Jump") then return end
	if StateManager:GetClientState("WallRunning") then return end
	if StateManager:GetClientState("Locked") then return end
	if StateManager:GetClientState("Stunned") then return end

	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum then return end

	hum.UseJumpPower = true
	hum.JumpPower = StarterPlayer.CharacterJumpPower
	hum.Jump = true

	local st = hum:GetState()
	if st == Enum.HumanoidStateType.Running
		or st == Enum.HumanoidStateType.RunningNoPhysics
		or st == Enum.HumanoidStateType.Landed then
		hum:ChangeState(Enum.HumanoidStateType.Jumping)
	end

	Cooldowns:StartCooldown("Jump", JUMP_COOLDOWN)
end

local function RecomputeMoveDir(): Vector3
	local camera = Workspace.CurrentCamera
	if not camera then
		ClientNetworkService.MoveDir = Vector3.zero
		return ClientNetworkService.MoveDir
	end

	local camCF = camera.CFrame
	local camForward = Vector3.new(camCF.LookVector.X, 0, camCF.LookVector.Z)
	local camRight = Vector3.new(camCF.RightVector.X, 0, camCF.RightVector.Z)

	if camForward.Magnitude > 0 then camForward = camForward.Unit end
	if camRight.Magnitude > 0 then camRight = camRight.Unit end

	local dir = Vector3.zero
	if keysPressed.W then dir += camForward end
	if keysPressed.S then dir -= camForward end
	if keysPressed.D then dir += camRight end
	if keysPressed.A then dir -= camRight end
	if dir.Magnitude > 0 then dir = dir.Unit end

	ClientNetworkService.MoveDir = dir
	return dir
end

UserInputService.InputBegan:Connect(function(input, _gp)
	if isTextInputFocused() then
		clearMovementInput()
		return
	end

	local kc = input.KeyCode

	if kc == Enum.KeyCode.W then keysPressed.W = true; if getReadyCharacter() then RecomputeMoveDir() end; return end
	if kc == Enum.KeyCode.A then keysPressed.A = true; if getReadyCharacter() then RecomputeMoveDir() end; return end
	if kc == Enum.KeyCode.S then keysPressed.S = true; if getReadyCharacter() then RecomputeMoveDir() end; return end
	if kc == Enum.KeyCode.D then keysPressed.D = true; if getReadyCharacter() then RecomputeMoveDir() end; return end
	if kc == Enum.KeyCode.Space then keysPressed.Space = true; return end
end)

UserInputService.InputEnded:Connect(function(input, _gp)
	if isTextInputFocused() then
		clearMovementInput()
		return
	end

	local kc = input.KeyCode

	if kc == Enum.KeyCode.W then keysPressed.W = false; if getReadyCharacter() then RecomputeMoveDir() end; return end
	if kc == Enum.KeyCode.A then keysPressed.A = false; if getReadyCharacter() then RecomputeMoveDir() end; return end
	if kc == Enum.KeyCode.S then keysPressed.S = false; if getReadyCharacter() then RecomputeMoveDir() end; return end
	if kc == Enum.KeyCode.D then keysPressed.D = false; if getReadyCharacter() then RecomputeMoveDir() end; return end
	if kc == Enum.KeyCode.Space then keysPressed.Space = false; return end
end)

UserInputService.JumpRequest:Connect(function()
	if isTextInputFocused() then return end
	doJump()
end)

local function SetupClientAnimator(humanoid: Humanoid)
	for _, child in ipairs(humanoid:GetChildren()) do
		if child:IsA("Animator") then
			child:Destroy()
		end
	end

	local clientAnimator = Instance.new("Animator")
	clientAnimator.Name = "ClientAnimator"
	clientAnimator.Parent = humanoid
	return clientAnimator
end

local function onCharacterAdded(char)
	if not waitForWorkspaceCharacter(char, 8) then return end

	local humanoid = char:WaitForChild("Humanoid", 5)
	local root = char:WaitForChild("HumanoidRootPart", 5)

	if not humanoid or not root then return end

	if humanoid:GetState() == Enum.HumanoidStateType.Dead then return end
	activeCharacter = char

	ClearLocalCombatState()
	SetupClientAnimator(humanoid)

	animHandler = AnimationManager.New(humanoid)

	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	humanoid.AutoRotate = true
	humanoid.WalkSpeed = StarterPlayer.CharacterWalkSpeed

	RagdollClient:Init(char)

	InputHandler.Actions = {}
	InputHandler.ActiveModules = {}
	InputHandler:ResetRuntime()
	InputHandler:LoadDefaults()

	local thisDeathConn
	thisDeathConn = humanoid.Died:Connect(function()
		if activeCharacter == char then
			activeCharacter = nil
		end
		ClearLocalCombatState()
		if thisDeathConn then 
			thisDeathConn:Disconnect() 
		end
	end)

	task.spawn(function()
		local profile = FetchProfileData()
		if not profile or char ~= localPlayer.Character then return end

		if profile.abilities then
			InputHandler:LoadAbilities(profile.abilities)
		end

		if profile.cosmetics and profile.cosmetics.SaberForm then
			InputHandler:LoadForm(profile.cosmetics.SaberForm)
		end

		local speed = (profile.baseStats and profile.baseStats.Speed) or StarterPlayer.CharacterWalkSpeed
		SpeedService:AddModifier(char, "BaseStats", "Mult", speed / StarterPlayer.CharacterWalkSpeed)
	end)

	lastCombatState = nil
end

local function onOtherCharacterAdded(char)
	if not waitForWorkspaceCharacter(char, 8) then return end
	local humanoid = char:WaitForChild("Humanoid", 5)
	if not humanoid then return end

	SetupClientAnimator(humanoid)
end

local function trackPlayer(player)
	if player == localPlayer then return end
	player.CharacterAdded:Connect(onOtherCharacterAdded)
	if player.Character then
		onOtherCharacterAdded(player.Character)
	end
end

Players.PlayerAdded:Connect(trackPlayer)
for _, player in ipairs(Players:GetPlayers()) do
	trackPlayer(player)
end

localPlayer.CharacterAdded:Connect(onCharacterAdded)
localPlayer.CharacterRemoving:Connect(function(character)
	if activeCharacter == character then
		activeCharacter = nil
	end
	ClearLocalCombatState()
	ClientNetworkService.MoveDir = Vector3.zero
	for key in pairs(keysPressed) do
		keysPressed[key] = false
	end
end)
if localPlayer.Character then onCharacterAdded(localPlayer.Character) end

RunService.RenderStepped:Connect(function()
	local char = getReadyCharacter()
	if not char then return end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart")
	if not hum or not root then return end

	RecomputeMoveDir()

	if keysPressed.Space then
		doJump()
	end

	if root.Anchored then
		hum.AutoRotate = false
		hum:Move(Vector3.zero, false)
		return
	end

	local targetSpeed = SpeedService:GetCalculatedSpeed(char)
	local isStunned = StateManager:GetClientState("Stunned")
	local isLocked = StateManager:GetClientState("Locked")
	local isRotationLocked = StateManager:GetClientState("RotationLock")

	if isRotationLocked then
		hum.AutoRotate = false
	else
		hum.AutoRotate = true
	end

	if isLocked then
		hum.WalkSpeed = 0
		hum:Move(Vector3.zero, false)
		return
	end

	if isStunned then
		targetSpeed = math.max(6, targetSpeed * 0.55)
	end

	hum.WalkSpeed = targetSpeed
	hum:Move(ClientNetworkService.MoveDir, false)
end)

resetBindable.Event:Connect(function()
	requestReset()
end)

task.spawn(function()
	while true do
		updateResetState()
		task.wait(0.5)
	end
end)

task.spawn(function()
	local success = false
	while not success do
		success = pcall(function()
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
		end)
		task.wait(0.1)
	end
end)
