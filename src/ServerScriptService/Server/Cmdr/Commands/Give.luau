local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RaceData = require(ReplicatedStorage.Shared.metaData.raceData)

local function getGrantItem(command)
	local argument = command.Arguments[2]
	if argument then
		local ok, value = pcall(function()
			return argument:GetValue()
		end)
		if ok and type(value) == "string" then
			return value
		end
	end

	return command.RawArguments[2] or ""
end

local function makeRaceVariantType(raceName)
	local variants = RaceData.GetVariants(raceName)

	return {
		DisplayName = "raceVariant";
		Transform = function(text)
			local results = {}
			for index = 1, #variants do
				local value = tostring(index)
				if string.sub(value, 1, #text) == text then
					table.insert(results, value)
				end
			end
			return results
		end;
		Validate = function(results)
			return #results > 0, ("Variant must be between 1 and %d."):format(#variants)
		end;
		Autocomplete = function(results)
			return results
		end;
		Parse = function(results)
			return tonumber(results[1])
		end;
	}
end

return {
	Name = "Give";
	Aliases = {"grant", "g"};
	Description = "Grant a weapon, ability, race, or armor to a player.";
	Group = "DefaultDebug";
	Args = {
		{
			Type = "player";
			Name = "Player";
			Description = "Player receiving the grant.";
		},
		{
			Type = "grantItem";
			Name = "Item";
			Description = "Choose a weapon, ability, race, or armor from autocomplete.";
		},
		function(command)
			local grantItem = getGrantItem(command)
			local category, item = string.match(grantItem, "^([^:]+):(.+)$")
			category = string.lower(category or "")

			if category == "weapon" then
				return {
					Type = "slot";
					Name = "WeaponSlot";
					Description = "Primary or Secondary.";
					Default = "Primary";
				}
			elseif category == "race" then
				return {
					Type = makeRaceVariantType(item);
					Name = "Variant";
					Description = "Race variant. Leave blank to randomize.";
					Optional = true;
				}
			end

			return nil
		end,
	};
}
