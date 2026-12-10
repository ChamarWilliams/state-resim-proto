--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RunController = require(ReplicatedStorage.Shared.actionModules.movement.run.runController)

local BaseStyle = require(ReplicatedStorage.Shared.actionModules.movement.run.styles.base)
local SaberStyle = require(ReplicatedStorage.Shared.actionModules.movement.run.styles.saber)

local WEAPON_DATA = require(ReplicatedStorage.Shared.metaData.data.weapons)

local function resolveStyle(ctx)
	local char = ctx.Character
	local slot = char:GetAttribute("EquippedWeaponSlot")

	if not slot or slot == "None" then return "Base" end

	local weaponID = char:GetAttribute(slot .. "WeaponID")
	if not weaponID or weaponID == "None" then return "Base" end

	local meta = WEAPON_DATA[weaponID]
	if not meta then return "Base" end

	if meta.WeaponType == "Saber" or meta.RangeType == "Melee" then
		return "Saber"
	end

	return "Base"
end

local controller = RunController.new({
	Base = BaseStyle,
	Saber = SaberStyle,
}, resolveStyle)

local Run = {}

function Run.Start(_, character, primaryStats, secondaryStats, currentTick)
	controller:Start(character, primaryStats, secondaryStats, currentTick)
end

function Run.Stop(_, character, primaryStats, secondaryStats, currentTick)
	controller:Stop(character, primaryStats, secondaryStats, currentTick)
end

function Run.IsRunning()
	return controller:IsRunning()
end

return Run