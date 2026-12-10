--!strict

--| Services |--
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local ServerScriptService = game:GetService("ServerScriptService")
local RunService = game:GetService("RunService")

--| Modules |--
local MetadataManager = require(ReplicatedStorage.Shared.metaData.metaData)
local ArmorManager = require(ReplicatedStorage.Shared.metaData.armorData)
local RaceManager = require(ReplicatedStorage.Shared.metaData.raceData)
local WeaponManager = require(ReplicatedStorage.Shared.metaData.weaponData)
local AbilityManager = require(ReplicatedStorage.Shared.metaData.abilityData)

local ServerNetworkService = require(script.services.NetworkService.server)
local DataService = require(script.services.data.data)
local SettingService = require(script.services.settings.settings)
local StatsService = require(script.Parent.Server.services.stats.stats)
local ResourcesService = require(script.services.stats.resources)
local SpeedService = require(ReplicatedStorage.Shared.speed.speed)
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local StatResolver = require(ReplicatedStorage.Shared.stats.statResolver)
local Cmdr = require(script.Cmdr)
local FXManager = require(ReplicatedStorage.Shared.fx.fxManager)
local SpawnManager = require(script.services.spawn.spawn)
local SystemNotificationService = require(script.services.systemNotification)
local CurrencyService = require(script.services.economy.currency)
local RagdollServer = require(ServerScriptService.Server.services.combat.Ragdoll)
local DamageTracker = require(ServerScriptService.Server.services.combat.DamageTracker)

--| Remotes |--
local RemotesFolder = ReplicatedStorage:WaitForChild("Remotes")
local PlayerSession = RemotesFolder:WaitForChild("PlayerSession")
local NotifyRemote = RemotesFolder:FindFirstChild("Notify")
if not NotifyRemote then
	NotifyRemote = Instance.new("RemoteEvent")
	NotifyRemote.Name = "Notify"
	NotifyRemote.Parent = RemotesFolder
end

--| Variables |--
local cmdrRegistered = false

--| Local Functions |--
local function TryCmdrStep(label: string, callback: () -> ())
	local ok, err = pcall(callback)
	if not ok then
		warn(("[Cmdr] %s failed: %s"):format(label, tostring(err)))
	end
end

local function RegisterCmdr()
	if cmdrRegistered then
		return
	end
	cmdrRegistered = true

	task.defer(function()
		TryCmdrStep("RegisterDefaultCommands", function()
			Cmdr:RegisterDefaultCommands()
		end)
		TryCmdrStep("RegisterCommandsIn", function()
			Cmdr:RegisterCommandsIn(script.Cmdr.Commands)
		end)
		TryCmdrStep("RegisterHooksIn", function()
			Cmdr:RegisterHooksIn(script.Cmdr.Hooks)
		end)
	end)
end

local function InitOptionalService(name: string, callback: () -> ())
	task.defer(function()
		local ok, err = pcall(callback)
		if not ok then
			warn(("[ServerBoot] %s initialization failed: %s"):format(name, tostring(err)))
		end
	end)
end

local aliveFolder = Workspace:FindFirstChild("Alive") or Instance.new("Folder")
aliveFolder.Name = "Alive"
aliveFolder.Parent = Workspace

DataService:Init()
ServerNetworkService:Init()
SettingService:Init()
FXManager.Init()
SpawnManager.Init()
SystemNotificationService.Init()
CurrencyService:Init()
InitOptionalService("ServerDirectory", function()
	require(script.services.serverDirectory).Init()
end)
InitOptionalService("NPCBootstrap", function()
	require(ServerScriptService.Server.npc.NPCBootstrap).Init()
end)

local function waitForCharacterData(player: Player, timeout: number?)
	local deadline = os.clock() + (timeout or 20)
	while os.clock() < deadline do
		if DataService:IsDataLoaded(player) then
			local charData = DataService:GetActiveCharacterData(player)
			if charData then
				return charData
			end
		end
		task.wait(0.2)
	end
	return nil
end

local function restoreSavedResources(player: Player, characterData: any)
	local savedResources = if typeof(characterData) == "table" and typeof(characterData.Resources) == "table"
		then characterData.Resources
		else {}

	for _, resourceName in ipairs({ "Health", "Force", "Hunger", "Thirst", "Posture", "DashCount" }) do
		local maxValue = StatsService.GetMax(player, resourceName) or 0
		local savedValue = savedResources[resourceName]
		if resourceName == "Health" and (typeof(savedValue) ~= "number" or savedValue <= 0) then
			StatsService.ResetToMax(player, resourceName)
		elseif typeof(savedValue) == "number" then
			StatsService.SetCurrent(player, resourceName, math.clamp(savedValue, 0, maxValue))
		else
			StatsService.ResetToMax(player, resourceName)
		end
	end
end

Players.PlayerAdded:Connect(function(player)
	task.spawn(function()
		local charData = waitForCharacterData(player, 25)
		if charData then
			local spawnLoc = (charData.Info and charData.Info.SpawnLocation) or "Default"
			PlayerSession:FireClient(player, "DataReady", spawnLoc)
		end
	end)
end)

function _G.StartCharacterPipeline(player: Player, character: Model)
	local charData = waitForCharacterData(player, 15)
	if not charData then 
		return 
	end

	ServerNetworkService:SetValidationReady(player, false)
	character:SetAttribute("DataLoaded", false)

	SpeedService:ClearAllModifiers(character)
	StateManager:ClearAllStates(character)

	local baseStats = StatResolver.NormalizeStats(charData.PlayerStatsBase)
	local statCategories = StatResolver.BuildCategories(charData)
	local finalMaxStats = StatsService.ApplySnapshot(player, baseStats, statCategories)

	MetadataManager.Manager.Init(player)

	if charData.Equipment then
		ArmorManager.EquipArmor(charData.Equipment, character)
	end

	RaceManager.ClearRace(player)
	RaceManager.EquipRace(player, character, charData)

	AbilityManager.Cleanup(player)
	AbilityManager.LoadPlayer(player)
	finalMaxStats = StatsService.GetFinal(player)

	WeaponManager.ClearWeapons(character)
	if charData.Weapons then
		WeaponManager.LoadAllWeapons(charData.Weapons, character)
	end

	local humanoid = character:WaitForChild("Humanoid", 10)
	if not humanoid then return end

	DamageTracker:BindCharacter(character)
	RagdollServer:Init(character)

	humanoid.Died:Connect(function()
		if character:GetAttribute("SpawnInitializing") == true or character:GetAttribute("DataLoaded") ~= true then
			return
		end
		if character:GetAttribute("InCustomization") == true then
			return
		end

		SpeedService:ClearAllModifiers(character)
		StateManager:ClearAllStates(character)
		task.delay(3, function()
			if character then character:Destroy() end
		end)
	end)

	ServerNetworkService:SuppressServerAnimator(character)

	charData.PlayerStats = finalMaxStats

	restoreSavedResources(player, charData)

	humanoid.MaxHealth = finalMaxStats.Health or 100
	humanoid.Health = StatsService.GetCurrent(player, "Health") or humanoid.MaxHealth

	local speedStat = baseStats.Speed or 16
	local baseStatSpeed = speedStat / 16
	SpeedService:AddModifier(character, "BaseStats", "Mult", baseStatSpeed, 0)

	character.Parent = aliveFolder
	character:SetAttribute("DataLoaded", true)
	character:SetAttribute("SpawnInitializing", false)
	ServerNetworkService:SetValidationReady(player, true)

	local spawnLoc = (charData.Info and charData.Info.SpawnLocation) or "Default"

	if character:GetAttribute("InCustomization") ~= true then
		PlayerSession:FireClient(player, "DataReady", spawnLoc)
	end
end

Players.PlayerRemoving:Connect(function(player)
	StatsService.Cleanup(player)
	AbilityManager.Cleanup(player)
end)

task.defer(RegisterCmdr)

game:BindToClose(function()
	SystemNotificationService.ShowServerShutdownNotification()
	task.wait(0.15)
end)
