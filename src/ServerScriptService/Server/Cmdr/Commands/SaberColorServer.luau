--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local DataService = require(ServerScriptService.Server.services.data.data)
local SaberColorInfo = require(ReplicatedStorage.Shared.metaData.data.sabercolor)

return function(context, player: Player, colorName: string)
	local charData = DataService:GetActiveCharacterData(player)
	if not charData then return "Error: Player data not found." end

	if not charData.Cosmetics then charData.Cosmetics = {} end

	local success = SaberColorInfo.SetSaberColorData(charData.Cosmetics, colorName)
	if not success then
		return ("Error: Saber color '%s' not found."):format(colorName)
	end

	return ("Set saber color for %s to %s."):format(player.Name, colorName)
end