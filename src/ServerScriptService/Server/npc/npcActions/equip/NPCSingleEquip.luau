--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local FXManager = require(ReplicatedStorage.Shared.fx.fxManager)
local WeaponInfo = require(ReplicatedStorage.Shared.metaData.data.weapons)
local NPCRegistry = require(script.Parent.Parent.Parent.NPCRegistry)

local ServerNetworkService

local NPCSingleEquip = {}

local function GetServerNetworkService()
	if not ServerNetworkService then
		ServerNetworkService = require(ServerScriptService.Server.services.NetworkService.server)
	end
	return ServerNetworkService
end

local function GetNPCData(npcOrModel: any)
	local npc = npcOrModel
	if typeof(npcOrModel) == "Instance" then
		npc = NPCRegistry.GetByModel(npcOrModel)
	end
	return npc and npc.Data or nil, npc
end

local function GetGuid(model: Model): string
	return model.Name
end

local function GetSaberColor(charData): string
	if charData and charData.Cosmetics and charData.Cosmetics.SaberColor then
		return charData.Cosmetics.SaberColor.Color or "Blue"
	end
	return "Blue"
end

local function CanUseEquipment(guid: string, char: Model): boolean
	return StateManager:GetServerState(guid, "Action") == nil
		and StateManager:GetServerState(guid, "Stun") == nil
		and StateManager:GetServerState(guid, "Stunned") == nil
		and StateManager:GetServerState(guid, "Knocked") == nil
		and StateManager:GetServerState(guid, "DeathBlowState") == nil
		and StateManager:GetServerState(guid, "BeingGripped") == nil
		and StateManager:GetServerState(guid, "Dead") == nil
		and char:GetAttribute("Dead") ~= true
		and char:GetAttribute("NPCDead") ~= true
end

function NPCSingleEquip.RequestEquip(npcOrModel: any, slotName: string?)
	local charData, npc = GetNPCData(npcOrModel)
	if not npc or not charData then return false end

	local char = npc.Model
	if not char or not char.Parent then return false end

	local guid = GetGuid(char)
	if not CanUseEquipment(guid, char) then return false end
	if StateManager:GetServerState(guid, "Equipped") then return true end

	local weapons = charData.Weapons
	if not weapons then return false end

	local slot = slotName or "Primary"
	local weaponData = weapons[slot]

	if not weaponData or weaponData.ID == nil or weaponData.ID == "None" or weaponData.ID == "nil" then
		return false
	end

	local meta = WeaponInfo[weaponData.ID]
	if not meta then return false end

	weaponData.Equipped = true
	local otherSlot = (slot == "Primary") and "Secondary" or "Primary"
	if weapons[otherSlot] then
		weapons[otherSlot].Equipped = false
	end
	weapons.ActiveStance = "Single"

	char:SetAttribute("EquippedWeaponSlot", slot)
	char:SetAttribute("EquippedWeaponID", weaponData.ID)
	StateManager:AddState(guid, "Equipped", true)

	local saberColor = GetSaberColor(charData)
	local fxName = (meta.Name or "Weapon") .. "FX"

	FXManager.Play(fxName, char, {
		Type = "AttachWeapon",
		Slot = slot,
		WeaponModelName = meta.Name,
		Stance = "Single",
		SheathType = meta.SheathType,
		Color = saberColor,
		WeaponID = weaponData.ID,
		FXName = fxName,
	})
	return true
end

function NPCSingleEquip.RequestIgnite(npcOrModel: any)
	local charData, npc = GetNPCData(npcOrModel)
	if not npc or not charData then return false end

	local char = npc.Model
	if not char or not char.Parent then return false end

	local guid = GetGuid(char)
	if not StateManager:GetServerState(guid, "Equipped") then return false end
	if StateManager:GetServerState(guid, "Ignited") then return true end
	if not CanUseEquipment(guid, char) then return false end

	local weapons = charData.Weapons
	if not weapons then return false end

	local equippedWeaponData, equippedSlot
	for slotName, weapon in pairs(weapons) do
		if type(weapon) == "table" and weapon.Equipped then
			equippedWeaponData = weapon
			equippedSlot = slotName
			break
		end
	end

	if not equippedWeaponData or not equippedSlot then return false end

	local meta = WeaponInfo[equippedWeaponData.ID]
	if not meta then return false end

	StateManager:AddState(guid, "Ignited", true)

	local saberColor = GetSaberColor(charData)
	local fxName = (meta.Name or "Weapon") .. "FX"

	FXManager.Play(fxName, char, {
		Type = "Ignite",
		WeaponModelName = meta.Name,
		Slot = equippedSlot,
		Stance = "Single",
		Color = saberColor,
		FXName = fxName,
	})
	return true
end

function NPCSingleEquip.RequestDeIgnite(npcOrModel: any)
	local charData, npc = GetNPCData(npcOrModel)
	if not npc or not charData then return false end

	local char = npc.Model
	if not char or not char.Parent then return false end

	local guid = GetGuid(char)
	if not StateManager:GetServerState(guid, "Ignited") then return true end

	local weapons = charData.Weapons
	if not weapons then return false end

	local equippedWeaponData, equippedSlot
	for slotName, weapon in pairs(weapons) do
		if type(weapon) == "table" and weapon.Equipped then
			equippedWeaponData = weapon
			equippedSlot = slotName
			break
		end
	end

	if not equippedWeaponData or not equippedSlot then return false end

	local meta = WeaponInfo[equippedWeaponData.ID]
	if not meta then return false end

	StateManager:AddState(guid, "Ignited", nil)

	local saberColor = GetSaberColor(charData)
	local fxName = (meta.Name or "Weapon") .. "FX"

	FXManager.Play(fxName, char, {
		Type = "DeIgnite",
		WeaponModelName = meta.Name,
		Slot = equippedSlot,
		Stance = "Single",
		Color = saberColor,
	})
	return true
end

function NPCSingleEquip.RequestUnequip(npcOrModel: any)
	local charData, npc = GetNPCData(npcOrModel)
	if not npc or not charData then return false end

	local char = npc.Model
	if not char or not char.Parent then return false end

	local guid = GetGuid(char)
	if not CanUseEquipment(guid, char) then return false end

	local weapons = charData.Weapons
	if weapons then
		if weapons.Primary then weapons.Primary.Equipped = false end
		if weapons.Secondary then weapons.Secondary.Equipped = false end
	end

	char:SetAttribute("EquippedWeaponSlot", "None")
	char:SetAttribute("EquippedWeaponID", "None")

	StateManager:AddState(guid, "Ignited", nil)
	StateManager:AddState(guid, "Equipped", nil)

	FXManager.Play("WeaponFX", char, {
		Type = "DetachWeapon",
		Action = "Unequip"
	})

	return true
end

return NPCSingleEquip
