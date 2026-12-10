local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SaberData = ReplicatedStorage.Shared.metaData.data.sabercolor

local PeekPresents = {}

PeekPresents.Saber = {
	Return = function(playerstats)
		local saberColor = playerstats and playerstats.Cosmetics and playerstats.Cosmetics.SaberColor or {}
		local saberForm = playerstats and playerstats.Cosmetics and playerstats.Cosmetics.SaberForm or "Unknown"
		local colorName = saberColor.Color or "None"
		local SaberColorInfo = require(SaberData)
		local metaInfo = SaberColorInfo[colorName]
		return {
			Color = colorName,
			HSV = metaInfo or {},
			SaberForm = saberForm
		}
	end,
	UseData = true
}

PeekPresents.Weapons = {
	Return = function(playerstats)
		local filter = function(slot)
			return {
				Name = slot.Name,
				ID = slot.ID,
				Equipped = slot.Equipped,
				Position = slot.Position
			}
		end
		
		local p = playerstats and playerstats.Weapons and playerstats.Weapons.Primary or {}
		local s = playerstats and playerstats.Weapons and playerstats.Weapons.Secondary or {}

		return {
			Primary = {
				Slot1 = filter(p.Slot1 or {}),
				Slot2 = filter(p.Slot2 or {})
			},
			Secondary = {
				Slot1 = filter(s.Slot1 or {}),
				Slot2 = filter(s.Slot2 or {})
			}
		}
	end,
	ReturnValue = "Weapon slot info (Name, ID, Equipped)",
	UseData = true
}

PeekPresents.Settings = {
	Return = function(playerstats)
		local Settings = playerstats and playerstats.Settings or "Unknown"

		return {
			Settings = Settings,
		}
	end,
	UseData = true
}
return PeekPresents
