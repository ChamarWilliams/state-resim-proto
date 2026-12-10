--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

local FXManager = {}
local FX_MODULES_PATH = script.Parent:WaitForChild("modules")

local ModuleCache = {}
local IsServer = RunService:IsServer()
local PresentationConfig = GameConfig.Framework.Network.Presentation
local FXPresentationConfig = GameConfig.Framework.Network.FXPresentation or {}
local RecentEffects = {} :: {[string]: number}
local ActivePersistentEffects = {} :: {[string]: any}
local RangeLoopStarted = false
local CurrentSettings = {
	EffectDetail = GameConfig.Settings.VideoFX.EffectDetailDefault,
	CombatVFX = GameConfig.Settings.VideoFX.CombatVFXDefault,
	WeaponTrails = GameConfig.Settings.VideoFX.WeaponTrailsDefault,
}

local FXRemote: RemoteEvent

function FXManager.Init()
	if not IsServer then return end

	local Registry = require(ServerScriptService.Server.services.NetworkService.network.remotes)
	FXRemote = Registry:GetEvent("FXRemote")
	print("[FXManager] Remote Initialized")
end

local function getRemote()
	if FXRemote then return FXRemote end

	if IsServer then
		warn("[FXManager] Warning: ServerInit was not called! Initializing now...")
		FXManager.Init()
		return FXRemote
	else
		local remotes = ReplicatedStorage:WaitForChild("Remotes")
		FXRemote = remotes:WaitForChild("FXRemote") :: RemoteEvent
		return FXRemote
	end
end

local function GetModule(name: string)
	if ModuleCache[name] then return ModuleCache[name] end

	local modScript = FX_MODULES_PATH:FindFirstChild(name)
	if modScript and modScript:IsA("ModuleScript") then
		local mod = require(modScript)
		ModuleCache[name] = mod
		return mod
	end
	return nil
end

local function ResolvePresentationTarget(target: Instance): Instance
	if IsServer or not PresentationConfig or not PresentationConfig.Enabled then
		return target
	end

	if not target:IsA("Model") then
		return target
	end

	local owner = Players:GetPlayerFromCharacter(target)
	if not owner or owner == Players.LocalPlayer then
		return target
	end

	local folder = Workspace:FindFirstChild(PresentationConfig.ProxyFolderName)
	if not folder then
		return target
	end

	local proxy = folder:FindFirstChild(PresentationConfig.ProxyNamePrefix .. tostring(owner.UserId))
	if proxy and proxy:IsA("Model") then
		return proxy
	end

	return target
end

local function GetTargetPosition(target: Instance?): Vector3?
	if not target then
		return nil
	end

	if target:IsA("Model") then
		local root = target:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			return root.Position
		end

		return target:GetPivot().Position
	end

	if target:IsA("BasePart") then
		return target.Position
	end

	return nil
end

local function GetLocalRootPosition(): Vector3?
	local localPlayer = Players.LocalPlayer
	local character = localPlayer and localPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root.Position
	end

	local camera = Workspace.CurrentCamera
	return camera and camera.CFrame.Position or nil
end

local function IsClearType(data: any): boolean
	if typeof(data) ~= "table" then
		return false
	end

	local clearTypes = FXPresentationConfig.ClearTypes or {}
	return data.Clear == true or data.Active == false or clearTypes[tostring(data.Type or "")] == true
end

local function IsPersistentType(data: any): boolean
	if typeof(data) ~= "table" then
		return false
	end

	if data.Persistent == true or data.StateKey ~= nil or data.FXStateKey ~= nil then
		return true
	end

	local persistentTypes = FXPresentationConfig.PersistentTypes or {}
	return persistentTypes[tostring(data.Type or "")] == true
end

local function IsImportantType(data: any): boolean
	if typeof(data) ~= "table" then
		return false
	end

	if data.Important == true then
		return true
	end

	local importantTypes = FXPresentationConfig.ImportantTypes or {}
	return importantTypes[tostring(data.Type or "")] == true
end

local function GetQualityScale(value: any): number
	local normalized = string.lower(tostring(value or "High"))
	if normalized == "low" then
		return 0.45
	end
	if normalized == "medium" then
		return 0.7
	end
	return 1
end

local function IsWeaponTrailType(data: any): boolean
	if typeof(data) ~= "table" then
		return false
	end

	local descriptor = string.lower(
		tostring(data.Type or "")
			.. " "
			.. tostring(data.FXType or "")
			.. " "
			.. tostring(data.TrailType or "")
	)

	return string.find(descriptor, "trail", 1, true) ~= nil
end

local function IsCombatFX(fxName: string, data: any): boolean
	if fxName == "EnergyBladeFX" or fxName == "HeavyBlasterFX" then
		return true
	end

	if typeof(data) == "table" then
		if data.Tag == "Combat" or data.Combat == true then
			return true
		end

		local descriptor = string.lower(tostring(data.Type or "") .. " " .. tostring(data.FXType or ""))
		return string.find(descriptor, "hit", 1, true) ~= nil
			or string.find(descriptor, "block", 1, true) ~= nil
			or string.find(descriptor, "parry", 1, true) ~= nil
			or string.find(descriptor, "clash", 1, true) ~= nil
	end

	return false
end

local function GetOwnerId(target: Instance?, data: any): string
	if typeof(data) == "table" then
		if data.OwnerId ~= nil then
			return tostring(data.OwnerId)
		end

		if data.UserId ~= nil then
			return tostring(data.UserId)
		end
	end

	if target and target:IsA("Model") then
		local owner = Players:GetPlayerFromCharacter(target)
		if owner then
			return tostring(owner.UserId)
		end

		local attr = target:GetAttribute("UserId") or target:GetAttribute("OwnerUserId") or target:GetAttribute("NPC_ID")
		if attr ~= nil then
			return tostring(attr)
		end

		return target.Name
	end

	return "World"
end

local function GetStateKey(fxName: string, target: Instance?, data: any): string?
	if typeof(data) ~= "table" then
		return nil
	end

	if data.StateKey ~= nil then
		return tostring(data.StateKey)
	end

	if data.FXStateKey ~= nil then
		return tostring(data.FXStateKey)
	end

	if not IsPersistentType(data) and not IsClearType(data) then
		return nil
	end

	local ownerId = GetOwnerId(target, data)
	local clearStateTypes = FXPresentationConfig.ClearStateTypes or {}
	local rawTypeName = tostring(data.Type or "Default")
	local typeName = if IsClearType(data) then tostring(clearStateTypes[rawTypeName] or rawTypeName) else rawTypeName
	local slot = data.Slot ~= nil and tostring(data.Slot) or ""
	return ownerId .. ":" .. fxName .. ":" .. typeName .. ":" .. slot
end

local function GetEffectId(fxName: string, target: Instance?, data: any): string
	if typeof(data) == "table" then
		if data.EffectId ~= nil then
			return tostring(data.EffectId)
		end

		if data.ActionId ~= nil then
			return GetOwnerId(target, data) .. ":" .. fxName .. ":" .. tostring(data.ActionId) .. ":" .. tostring(data.Type or "")
		end
	end

	local stateKey = GetStateKey(fxName, target, data)
	if stateKey then
		return stateKey
	end

	local typeName = "Default"
	if typeof(data) == "table" and data.Type ~= nil then
		typeName = tostring(data.Type)
	end

	return GetOwnerId(target, data) .. ":" .. fxName .. ":" .. typeName .. ":" .. string.format("%.3f", Workspace:GetServerTimeNow())
end

local function MakePayload(fxName: string, target: Instance?, data: any?): any
	local payload = if typeof(data) == "table" then table.clone(data) else {}
	payload.FXName = payload.FXName or fxName
	payload.OwnerId = payload.OwnerId or GetOwnerId(target, payload)
	payload.StartServerTime = tonumber(payload.StartServerTime) or Workspace:GetServerTimeNow()
	payload.StateKey = payload.StateKey or GetStateKey(fxName, target, payload)
	payload.EffectId = payload.EffectId or GetEffectId(fxName, target, payload)
	payload.Persistent = payload.Persistent == true or payload.StateKey ~= nil
	return payload
end

local function PruneRecentEffects(now: number)
	local retention = tonumber(FXPresentationConfig.RecentEffectRetentionSeconds) or 8
	for effectId, timestamp in pairs(RecentEffects) do
		if now - timestamp > retention then
			RecentEffects[effectId] = nil
		end
	end
end

local function ShouldPlayTarget(fxName: string, target: Instance?, data: any): boolean
	if not FXPresentationConfig.Enabled then
		return true
	end

	if IsWeaponTrailType(data) and CurrentSettings.WeaponTrails == false then
		return false
	end

	if IsCombatFX(fxName, data) and string.lower(tostring(CurrentSettings.CombatVFX or "High")) == "low" and not IsImportantType(data) then
		local typeName = string.lower(tostring(if typeof(data) == "table" then data.Type else ""))
		if string.find(typeName, "spark", 1, true)
			or string.find(typeName, "dust", 1, true)
			or string.find(typeName, "trail", 1, true)
		then
			return false
		end
	end

	if IsImportantType(data) then
		return true
	end

	local localPosition = GetLocalRootPosition()
	local targetPosition = GetTargetPosition(target)
	if not localPosition or not targetPosition then
		return true
	end

	local maxDistance = if IsPersistentType(data)
		then tonumber(FXPresentationConfig.MaxPersistentDistance) or 260
		else tonumber(FXPresentationConfig.MaxOneShotDistance) or 180
	maxDistance *= math.min(GetQualityScale(CurrentSettings.EffectDetail), GetQualityScale(CurrentSettings.CombatVFX))

	return (localPosition - targetPosition).Magnitude <= maxDistance
end

local function PlayModule(fxName: string, target: Instance, data: any)
	local module = GetModule(fxName)
	if not module then
		warn("FX Module not found:", fxName)
		return
	end

	local resolvedTarget = ResolvePresentationTarget(target)
	task.spawn(function()
		module.Play(resolvedTarget, data or {})
	end)
end

local function PlayReplicated(fxName: string, target: Instance, data: any?)
	local payload = MakePayload(fxName, target, data)
	local now = Workspace:GetServerTimeNow()
	local effectId = tostring(payload.EffectId)
	local stateKey = payload.StateKey and tostring(payload.StateKey) or nil

	PruneRecentEffects(now)

	if IsClearType(payload) then
		if stateKey then
			ActivePersistentEffects[stateKey] = nil
		end
		RecentEffects[effectId] = now
		PlayModule(fxName, target, payload)
		return
	end

	if RecentEffects[effectId] and not stateKey then
		return
	end

	payload.Elapsed = math.max(0, now - (tonumber(payload.StartServerTime) or now))

	if stateKey then
		local existing = ActivePersistentEffects[stateKey]
		if existing and existing.effectId == effectId and existing.started == true then
			return
		end

		ActivePersistentEffects[stateKey] = {
			fxName = fxName,
			target = target,
			data = payload,
			effectId = effectId,
			started = false,
		}
	end

	if not ShouldPlayTarget(fxName, target, payload) then
		if not stateKey then
			RecentEffects[effectId] = now
		end
		return
	end

	if not stateKey then
		local grace = tonumber(FXPresentationConfig.LateOneShotGraceSeconds) or 0.65
		if payload.Elapsed > grace and not IsImportantType(payload) then
			RecentEffects[effectId] = now
			return
		end
	end

	RecentEffects[effectId] = now
	if stateKey and ActivePersistentEffects[stateKey] then
		ActivePersistentEffects[stateKey].started = true
	end
	PlayModule(fxName, target, payload)
end

local function StartRangeLoop()
	if RangeLoopStarted or IsServer then
		return
	end
	RangeLoopStarted = true

	task.spawn(function()
		while true do
			task.wait(tonumber(FXPresentationConfig.RangeCheckIntervalSeconds) or 0.25)

			for stateKey, entry in pairs(ActivePersistentEffects) do
				if not entry.target or not entry.target.Parent then
					ActivePersistentEffects[stateKey] = nil
					continue
				end

				if not entry.started and ShouldPlayTarget(entry.fxName, entry.target, entry.data) then
					local payload = table.clone(entry.data)
					payload.Elapsed = math.max(0, Workspace:GetServerTimeNow() - (tonumber(payload.StartServerTime) or Workspace:GetServerTimeNow()))
					entry.started = true
					PlayModule(entry.fxName, entry.target, payload)
				end
			end
		end
	end)
end

function FXManager.Play(fxName: string, target: Instance, data: any?)
	local payload = MakePayload(fxName, target, data)

	if not IsServer then
		local now = Workspace:GetServerTimeNow()
		local effectId = tostring(payload.EffectId)
		PruneRecentEffects(now)
		RecentEffects[effectId] = now

		if payload.StateKey then
			local stateKey = tostring(payload.StateKey)
			if IsClearType(payload) then
				ActivePersistentEffects[stateKey] = nil
			else
				ActivePersistentEffects[stateKey] = {
					fxName = fxName,
					target = target,
					data = payload,
					effectId = effectId,
					started = true,
				}
			end
		end

		PlayModule(fxName, target, payload)
	end

	if IsServer then
		local remote = getRemote()

		if payload and payload.ExcludePlayer then
			for _, player in ipairs(Players:GetPlayers()) do
				if player ~= payload.ExcludePlayer then
					remote:FireClient(player, fxName, target, payload)
				end
			end
		else
			remote:FireAllClients(fxName, target, payload)
		end
	end
end

function FXManager.ApplySettings(settings: any)
	local resolved = settings
	if typeof(settings) == "table" and typeof(settings.Settings) == "table" then
		resolved = settings.Settings
	end

	if typeof(resolved) ~= "table" then
		return
	end

	local videoFX = resolved.VideoFX
	if typeof(videoFX) ~= "table" then
		return
	end

	if videoFX.EffectDetail ~= nil then
		CurrentSettings.EffectDetail = videoFX.EffectDetail
	end
	if videoFX.CombatVFX ~= nil then
		CurrentSettings.CombatVFX = videoFX.CombatVFX
	end
	if videoFX.WeaponTrails ~= nil then
		CurrentSettings.WeaponTrails = videoFX.WeaponTrails == true
	end
end

if not IsServer then
	task.spawn(function()
		local remote = getRemote()

		remote.OnClientEvent:Connect(function(fxName, target, data)
			PlayReplicated(fxName, target, data)
		end)
	end)

	StartRangeLoop()
end

return FXManager
