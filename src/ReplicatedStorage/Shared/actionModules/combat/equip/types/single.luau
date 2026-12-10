--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local AnimationHandler = require(ReplicatedStorage.Shared.animationHandler.animations)
local Network = require(Players.LocalPlayer.PlayerScripts.Client.services.NetworkService.client)
local FXManager = require(ReplicatedStorage.Shared.fx.fxManager)
local WeaponInfo = require(ReplicatedStorage.Shared.metaData.data.weapons)
local CombatLockService = require(ReplicatedStorage.Shared.combat.CombatLockService)
local AnimStack = require(ReplicatedStorage.Shared.animationHandler.AnimStack)

local Single = {}

local FORCE_AUTO_IGNITE = false
local EQUIP_MARKER_FAILSAFE_SECONDS = 1.6
local SETTINGS_CACHE_SECONDS = 1
local cachedSettings: any = nil
local cachedSettingsAt = 0

local function hasState(name: string): boolean
	return StateManager:GetClientState(name) ~= nil
end

local function isLocalBusy(): boolean
	return hasState("Equipping")
		or hasState("Unequipping")
		or hasState("Igniting")
		or hasState("DeIgniting")
		or hasState("DeIgnitingForUnequip")
end

local function canStartEquipAction(skipLockCheck: boolean?): boolean
	if isLocalBusy() then
		return false
	end
	if skipLockCheck then
		return true
	end
	if CombatLockService:BlocksNewActions() then
		return false
	end
	return true
end

local function updateWeaponStack(character, meta, form, active)
	if not active then
		AnimStack.Pop(character, "WeaponEquipped")
		return
	end

	local Animations = ReplicatedStorage:FindFirstChild("Animations")
	if not Animations then return end

	local data = {
		Priority = 5,
		idle = "",
		walk = "",
		run = ""
	}

	if meta.WeaponType == "Blaster" then
		local blasterAnims = Animations:FindFirstChild("BlasterAnimations")
		local typeFolder = blasterAnims and blasterAnims:FindFirstChild(meta.BlasterType or "Handgun")
		if typeFolder then
			data.idle = typeFolder.RestIdle.AnimationId
			data.walk = typeFolder.Walk.AnimationId
			data.run = typeFolder.Run.AnimationId
		end
	else
		local Forms = Animations:FindFirstChild("Forms")
		local formFolder = Forms and Forms:FindFirstChild(form)
		if formFolder then
			data.idle = formFolder.Idle.AnimationId
			data.walk = formFolder.Walk.AnimationId
			data.run = Animations.SaberRun.AnimationId
		end
	end

	AnimStack.Push(character, "WeaponEquipped", data)
end

local function GetEquipData(meta)
	if meta.SheathType == "Back" then
		return "EquipBack", "EquipBackCrux"
	end
	return "EquipSide", "EquipSideCrux"
end

local function resolveEquippedSlot(character: Model): string?
	local equippedSlot = character:GetAttribute("EquippedWeaponSlot")
	if typeof(equippedSlot) == "string" and equippedSlot ~= "" and equippedSlot ~= "None" then
		return equippedSlot
	end

	if character:GetAttribute("PrimaryWeaponID") then
		return "Primary"
	end
	if character:GetAttribute("SecondaryWeaponID") then
		return "Secondary"
	end

	return nil
end

local function resolveWeaponId(character: Model, slotName: string?): any
	if slotName and slotName ~= "" then
		local slotWeaponId = character:GetAttribute(slotName .. "WeaponID")
		if slotWeaponId and slotWeaponId ~= "None" then
			return slotWeaponId
		end
	end

	local equippedWeaponId = character:GetAttribute("EquippedWeaponID")
	if equippedWeaponId and equippedWeaponId ~= "None" then
		return equippedWeaponId
	end

	return nil
end

local function getClientSettings(): any
	local now = os.clock()
	if cachedSettings and (now - cachedSettingsAt) < SETTINGS_CACHE_SECONDS then
		return cachedSettings
	end

	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local getSettings = remotes and remotes:FindFirstChild("GetSettings")
	if getSettings and getSettings:IsA("RemoteFunction") then
		local ok, bundle = pcall(function()
			return getSettings:InvokeServer()
		end)
		if ok and typeof(bundle) == "table" then
			cachedSettings = bundle.Settings or bundle
			cachedSettingsAt = now
			return cachedSettings
		end
	end

	cachedSettings = {}
	cachedSettingsAt = now
	return cachedSettings
end

local function shouldAutoIgnite(): boolean
	if FORCE_AUTO_IGNITE then
		return true
	end

	local settings = getClientSettings()
	local gameplay = if typeof(settings) == "table" and typeof(settings.Gameplay) == "table" then settings.Gameplay else nil
	return gameplay and gameplay.AutoSheatheOutOfCombat == true
end

function Single:Equip(character, slotName, weaponID): boolean
	if hasState("Equipped") then return false end
	if not canStartEquipAction(false) then return false end

	local meta = WeaponInfo[weaponID]
	if not meta then return false end

	local animName, markerName = GetEquipData(meta)
	local fxName = (meta.Name or "Weapon") .. "FX"
	local AnimHandler = AnimationHandler.GetShared()
	local finished = false

	StateManager:SetClientState("Equipping", true)
	Network:SendAction("Combat", "RequestEquip", {
		Category = "equip",
		Style = "singleEquip",
		Slot = slotName,
		WeaponID = weaponID,
		Stance = "Single",
	})

	AnimHandler:LoadAnimation(animName, { markerName })
	AnimHandler:ConnectToMarker(animName, markerName, function()
		if finished then return end
		finished = true

		FXManager.Play(fxName, character, {
			Type = "AttachWeapon",
			Slot = slotName,
			WeaponModelName = meta.Name,
			Stance = "Single",
			SheathType = meta.SheathType,
		})

		character:SetAttribute("EquippedWeaponSlot", slotName)
		character:SetAttribute("EquippedWeaponID", weaponID)
		StateManager:SetClientState("Equipped", true)
		StateManager:SetClientState("Equipping", nil)

		if meta.WeaponType == "Blaster" then
			updateWeaponStack(character, meta, "None", true)
		elseif shouldAutoIgnite() then
			self:Ignite(character, slotName, true)
		end
	end)

	AnimHandler:PlayAnimation(animName)
	task.delay(EQUIP_MARKER_FAILSAFE_SECONDS, function()
		if finished then return end
		if not character or not character.Parent then return end
		if hasState("Equipping") then
			finished = true
			character:SetAttribute("EquippedWeaponSlot", slotName)
			character:SetAttribute("EquippedWeaponID", weaponID)
			StateManager:SetClientState("Equipped", true)
			StateManager:SetClientState("Equipping", nil)
			if meta.WeaponType ~= "Blaster" and shouldAutoIgnite() then
				self:Ignite(character, slotName, true)
			elseif meta.WeaponType == "Blaster" then
				updateWeaponStack(character, meta, "None", true)
			end
		end
	end)
	return true
end

function Single:Unequip(character, slotName, weaponID, forceBypassLock: boolean?): boolean
	if not hasState("Equipped") then return false end
	if not canStartEquipAction(forceBypassLock) then return false end

	local restoredSlot = resolveEquippedSlot(character)
	slotName = restoredSlot or slotName
	local restoredWeaponId = resolveWeaponId(character, slotName)
	weaponID = restoredWeaponId or weaponID

	local meta = WeaponInfo[weaponID]
	if not meta then return false end

	local fxName = (meta.Name or "Weapon") .. "FX"
	local animName, markerName = GetEquipData(meta)
	local AnimHandler = AnimationHandler.GetShared()
	local finished = false

	local function finishUnequip()
		if finished then return end
		finished = true
		updateWeaponStack(character, meta, "None", false)

		StateManager:SetClientState("Equipped", nil)
		StateManager:SetClientState("Unequipping", nil)
		StateManager:SetClientState("DeIgnitingForUnequip", nil)
		character:SetAttribute("EquippedWeaponSlot", "None")
		character:SetAttribute("EquippedWeaponID", "None")
	end

	local function runDetach()
		StateManager:SetClientState("Unequipping", true)
		Network:SendAction("Combat", "RequestUnequip", {
			Category = "equip",
			Style = "singleEquip",
			Slot = slotName,
			WeaponID = weaponID,
			Force = forceBypassLock == true,
		})

		AnimHandler:LoadAnimation(animName, { markerName })
		AnimHandler:ConnectToMarker(animName, markerName, function()
			if finished then return end

			FXManager.Play(fxName, character, {
				Type = "DetachWeapon",
				Slot = slotName,
				WeaponModelName = meta.Name,
				Stance = "Single",
				SheathType = meta.SheathType,
			})

			finishUnequip()
		end)

		local track = AnimHandler:PlayAnimation(animName, -1, 0.1, 1)
		if track then
			track.TimePosition = track.Length * 0.99
		end
	end

	if hasState("Ignited") then
		StateManager:SetClientState("DeIgnitingForUnequip", true)
		self:Ignite(character, slotName, false, function()
			if not character or not character.Parent then return end
			task.delay(0.45, function()
				if not character or not character.Parent then return end
				runDetach()
			end)
		end, true)
	else
		runDetach()
	end

	task.delay(EQUIP_MARKER_FAILSAFE_SECONDS, function()
		if finished then return end
		if not character or not character.Parent then return end
		if hasState("Unequipping") or hasState("DeIgnitingForUnequip") then
			finishUnequip()
		end
	end)

	return true
end

function Single:Ignite(character, slotName, active, callback, skipLockCheck)
	local restoredSlot = resolveEquippedSlot(character)
	slotName = restoredSlot or slotName
	local weaponID = resolveWeaponId(character, slotName)
	local meta = weaponID and WeaponInfo[weaponID] or nil

	if meta and meta.WeaponType == "Blaster" then
		if callback then callback() end
		return
	end

	if active and hasState("Ignited") then return end
	if not active and not hasState("Ignited") then
		if callback then callback() end
		return
	end

	if not canStartEquipAction(skipLockCheck) and not hasState("DeIgnitingForUnequip") then
		return
	end

	if active then
		StateManager:SetClientState("Igniting", true)
		StateManager:SetClientState("Ignited", true)
	else
		if not hasState("DeIgnitingForUnequip") then
			StateManager:SetClientState("DeIgniting", true)
		end
		StateManager:SetClientState("Ignited", nil)
	end

	if not meta then
		warn("Ignite Failed: Missing meta for weaponID:", weaponID)
		StateManager:SetClientState("Igniting", nil)
		StateManager:SetClientState("DeIgniting", nil)
		StateManager:SetClientState("DeIgnitingForUnequip", nil)
		if callback then callback() end
		return
	end

	local fxName = (meta.Name or "Saber") .. "FX"
	local animHandler = AnimationHandler.GetShared()

	if active then
		local actualForm = character:GetAttribute("ActiveForm") or "Vanguard"
		local formsFolder = ReplicatedStorage:FindFirstChild("Animations") and ReplicatedStorage.Animations:FindFirstChild("Forms")

		if formsFolder and formsFolder:FindFirstChild(actualForm) then
			local animData = formsFolder[actualForm]
			if animData:FindFirstChild("Ignite") then
				animHandler:LoadAnimation(animData.Ignite, { "Ignite" }, Enum.AnimationPriority.Idle)
				animHandler:PlayAnimation("Ignite")
			end
		end

		updateWeaponStack(character, meta, actualForm, true)
	else
		animHandler:StopAnimation("Ignite")
	end

	FXManager.Play(fxName, character, {
		Type = active and "Ignite" or "DeIgnite",
		Slot = slotName,
		WeaponModelName = meta.Name,
		Stance = "Single",
		Color = character:GetAttribute("SaberColor") or "Blue",
	})

	if active then
		Network:SendAction("Combat", "RequestIgnite", {
			Category = "equip",
			Style = "singleEquip",
			Slot = slotName,
			Active = true,
		})
	else
		Network:SendAction("Combat", "RequestDeIgnite", {
			Category = "equip",
			Style = "singleEquip",
			Slot = slotName,
			Active = false,
			Force = skipLockCheck == true,
		})
	end

	local function onComplete()
		if not active then
			updateWeaponStack(character, meta, "None", false)
		end

		StateManager:SetClientState("Igniting", nil)
		StateManager:SetClientState("DeIgniting", nil)

		if callback then callback() end
	end

	if active then
		animHandler:ConnectToStopped("Ignite", onComplete)
	else
		task.delay(0.3, onComplete)
	end
end

StateManager:OnState(function(stateName, value, isAdded)
	if stateName ~= "DeathBlowState" or not isAdded then
		return
	end

	local char = Players.LocalPlayer.Character
	if not char or not char.Parent then
		return
	end

	if not hasState("Equipped") then
		return
	end

	local slotName = resolveEquippedSlot(char)
	if not slotName then
		return
	end

	local weaponID = resolveWeaponId(char, slotName)
	if not weaponID then
		return
	end

	StateManager:SetClientState("Equipping", nil)
	StateManager:SetClientState("Unequipping", nil)
	StateManager:SetClientState("Igniting", nil)

	if hasState("Ignited") then
		Single:Ignite(char, slotName, false, function()
			if not char or not char.Parent then return end
			task.delay(0.45, function()
				if not char or not char.Parent then return end
				Single:Unequip(char, slotName, weaponID, true)
			end)
		end, true)
	else
		Single:Unequip(char, slotName, weaponID, true)
	end
end)

return Single
