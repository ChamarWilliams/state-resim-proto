local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RaceData = require(ReplicatedStorage.Shared.metaData.raceData)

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
	Name = "Race";
	Aliases = {"giverace", "setrace"};
	Description = "Grant a race and optional variant to a player.";
	Group = "DefaultDebug";
	Args = {
		{
			Type = "player";
			Name = "Player";
			Description = "Player receiving the race.";
		},
		{
			Type = "raceName";
			Name = "Race";
			Description = "Race to grant.";
		},
		function(command)
			local raceArgument = command.RawArguments[2] or ""
			local argument = command.Arguments[2]
			if argument then
				local ok, value = pcall(function()
					return argument:GetValue()
				end)
				if ok and type(value) == "string" then
					raceArgument = value
				end
			end

			return {
				Type = makeRaceVariantType(raceArgument);
				Name = "Variant";
				Description = "Race variant. Leave blank to randomize.";
				Optional = true;
			}
		end,
	};
}
