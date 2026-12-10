--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Network = require(Players.LocalPlayer.PlayerScripts.Client.services.NetworkService.client)
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local WeaponInfo = require(ReplicatedStorage.Shared.metaData.data.weapons)
local Cooldowns = require(ReplicatedStorage.Shared.cooldown.cooldowns)

local WeaponController = {}

local TypesFolder = script.Parent.types
local EQUIP_COOLDOWN = 0.45
local IGNITION_COOLDOWN = 0.45
local SWITCH_TIMEOUT = 5
local SWITCH_COOLDOWN_GRACE = 0.03
local STALE_EQUIP_STATE_SECONDS = 2.25

WeaponController.StanceModules = {
	Single = require(TypesFolder.single),
	Dual = require(TypesFolder.dual),
	Cross = require(TypesFolder.single),
}

WeaponController.ActiveModule = nil
WeaponController._switchToken = 0

local function isEquipBusy(): boolean
	return StateManager:GetClientState("Equipping") ~= nil
		or StateManager:GetClientState("Unequipping") ~= nil
		or StateManager:GetClientState("Igniting") ~= nil
		or StateManager:GetClientState("DeIgniting") ~= nil
		or StateManager:GetClientState("DeIgnitingForUnequip") ~= nil
end

local function clearStaleEquipPrediction(character: Model)
	local equippedState = StateManager:GetClientState("Equipped")
	local equippedSlot = character:GetAttribute("EquippedWeaponSlot")
	local equippedWeaponID = character:GetAttribute("EquippedWeaponID")
	local hasAuthoritativeEquip = equippedSlot
		and equippedSlot ~= "None"
		and equippedWeaponID
		and equippedWeaponID ~= "None"

	if equippedState and not hasAuthoritativeEquip and not isEquipBusy() then
		StateManager:SetClientState("Equipped", nil)
	end

	for _, stateName in ipairs({ "Equipping", "Unequipping", "Igniting", "DeIgniting", "DeIgnitingForUnequip" }) do
		local state = StateManager:GetClientState(stateName)
		local startedAt = typeof(state) == "table" and tonumber(state.PredictTime or state.StartTime) or nil
		if startedAt and os.clock() - startedAt > STALE_EQUIP_STATE_SECONDS then
			StateManager:SetClientState(stateName, nil)
		end
	end
end

function WeaponController:GetModuleForStance(stanceName)
	return self.StanceModules[stanceName] or self.StanceModules.Single
end

function WeaponController:ResolveEquipped()
	local char = Players.LocalPlayer.Character
	if not char then return nil, nil, nil, nil end
	clearStaleEquipPrediction(char)

	local slotName = char:GetAttribute("EquippedWeaponSlot")
	if not slotName or slotName == "None" then
		return char, nil, nil, nil
	end

	local weaponID = char:GetAttribute("EquippedWeaponID")
	if not weaponID or weaponID == "None" then
		weaponID = char:GetAttribute(slotName .. "WeaponID")
	end
	if not weaponID or weaponID == "None" then
		return char, slotName, nil, nil
	end

	local stanceName = char:GetAttribute("ActiveStance") or char:GetAttribute(slotName .. "Stance") or "Single"
	local module = self:GetModuleForStance(stanceName)
	self.ActiveModule = module

	return char, slotName, weaponID, module
end

function WeaponController:_queueEquipAfterUnequip(slotName, stanceName)
	self._switchToken += 1
	local token = self._switchToken

	task.spawn(function()
		local startTime = os.clock()
		while token == self._switchToken and os.clock() - startTime < SWITCH_TIMEOUT do
			local char = Players.LocalPlayer.Character
			if not char or not char.Parent then
				return
			end
			clearStaleEquipPrediction(char)

			local equippedSlot = char:GetAttribute("EquippedWeaponSlot")
			if not isEquipBusy()
				and not StateManager:GetClientState("Equipped")
				and not Cooldowns:IsOnCooldown("Equip")
				and (not equippedSlot or equippedSlot == "None")
			then
				task.delay(SWITCH_COOLDOWN_GRACE, function()
					if token ~= self._switchToken then
						return
					end

					local latestChar = Players.LocalPlayer.Character
					if not latestChar or not latestChar.Parent then
						return
					end

					clearStaleEquipPrediction(latestChar)
					if isEquipBusy() or StateManager:GetClientState("Equipped") or Cooldowns:IsOnCooldown("Equip") then
						return
					end

					self:RequestEquip(slotName, stanceName)
				end)
				return
			end

			task.wait()
		end
	end)
end

function WeaponController:RequestEquip(slotName, stanceName, bypassCooldown: boolean?)
	local char = Players.LocalPlayer.Character
	if not char then return end
	clearStaleEquipPrediction(char)
	if Cooldowns:IsOnCooldown("Equip") and not bypassCooldown then return end

	local weaponID = char:GetAttribute(slotName .. "WeaponID")
	if not weaponID or weaponID == "None" then return end

	local weaponMeta = WeaponInfo[weaponID]
	if not weaponMeta then return end

	if StateManager:GetClientState("Action") then return end

	if StateManager:GetClientState("Equipped") then
		local currentSlot = char:GetAttribute("EquippedWeaponSlot")
		if currentSlot and currentSlot ~= "None" then
			if currentSlot == slotName then
				local currentStance = char:GetAttribute("ActiveStance")

				if stanceName and stanceName ~= currentStance then
					StateManager:SetClientState("Equipped", nil)
				else
					self:RequestUnequip(currentSlot)
					return
				end
			else
				if self:RequestUnequip(currentSlot) ~= false then
					self:_queueEquipAfterUnequip(slotName, stanceName)
				end
				return
			end
		end
	end

	local finalStance = stanceName 
	if not finalStance then
		finalStance = char:GetAttribute(slotName .. "Stance") or weaponMeta.DefaultForm
	end

	if not table.find(weaponMeta.AllowedStances, finalStance) then
		finalStance = "Single"
	end

	local module = self:GetModuleForStance(finalStance)
	self.ActiveModule = module

	if module:Equip(char, slotName, weaponID) ~= false then
		Cooldowns:StartCooldown("Equip", EQUIP_COOLDOWN)
	end

	--[[Network:SendAction("Combat", "RequestEquip", {
		Slot = slotName,
		WeaponID = weaponID,
		Stance = finalStance
	})]]
end

function WeaponController:RequestUnequip(slotName, bypassCooldown: boolean?, forceBypassLock: boolean?)
	local char, equippedSlot, equippedWeaponID, module = self:ResolveEquipped()
	if not char then return end
	clearStaleEquipPrediction(char)
	if Cooldowns:IsOnCooldown("Equip") and not bypassCooldown then return false end

	slotName = slotName or equippedSlot
	if not slotName or slotName == "None" then return end

	local weaponID = equippedWeaponID or char:GetAttribute(slotName.."WeaponID")
	if not weaponID or weaponID == "None" then return end

	module = module or self.ActiveModule or self.StanceModules.Single
	if module:Unequip(char, slotName, weaponID, forceBypassLock == true) ~= false then
		Cooldowns:StartCooldown("Equip", EQUIP_COOLDOWN)
		return true
	end

	return false

	--char:SetAttribute("EquippedWeaponSlot", "None")

	--[[Network:SendAction("Combat", "RequestUnequip", {
		Slot = slotName
	})]]
end

function WeaponController:RequestIgnite()
	local char, currentSlot, weaponID, module = self:ResolveEquipped()
	if not char then return end
	if Cooldowns:IsOnCooldown("Ignition") then return end

	if StateManager:GetClientState("Action") then return end

	if not currentSlot or currentSlot == "None" then return end
	if not weaponID or weaponID == "None" then return end

	local isIgnited = StateManager:GetClientState("Ignited")
	local targetState = not isIgnited

	module = module or self.ActiveModule or self.StanceModules.Single
	if module.Ignite then
		Cooldowns:StartCooldown("Ignition", IGNITION_COOLDOWN)
		module:Ignite(char, currentSlot, targetState)
	end
end

function WeaponController:RequestStanceSwitch(slotName, newStance)
	local char = Players.LocalPlayer.Character
	if not char then return end

	local weaponID = char:GetAttribute(slotName .. "WeaponID")
	if not weaponID or weaponID == "None" then return end

	local weaponMeta = WeaponInfo[weaponID]
	if not weaponMeta or not table.find(weaponMeta.AllowedStances, newStance) then return end

	--[[Network:SendAction("Combat", "SetStance", {
		Slot = slotName,
		Stance = newStance
	})]]

	local isEquipped = StateManager:GetClientState("Equipped")
	local currentSlot = char:GetAttribute("EquippedWeaponSlot")

	if isEquipped and currentSlot == slotName then
		self:RequestEquip(slotName, newStance)
	else
		--char:SetAttribute(slotName .. "Stance", newStance)
	end
end

return WeaponController
