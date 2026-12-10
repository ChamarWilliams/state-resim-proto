--!strict

--| Services |--
local ReplicatedStorage = game:GetService("ReplicatedStorage")

--| Modules |--
local StatResolver = require(ReplicatedStorage.Shared.stats.statResolver)

--| Tables |--
local StatsService = {}

--| Types |--
export type StatTable = { [string]: number }

type PlayerEntry = {
	base: StatTable,
	categories: { [string]: StatTable },
	final: StatTable,
	current: StatTable,
}

--| Variables |--
StatsService._players = {} :: { [Player]: PlayerEntry }
StatsService.DEBUG = false

--| Local Functions |--
local function ensureEntry(player: Player): PlayerEntry
	local entry = StatsService._players[player]
	if not entry then
		entry = {
			base = {},
			categories = {},
			final = {},
			current = {},
		}
		StatsService._players[player] = entry
	end
	return entry
end

local function logFinalStats(player: Player, final: StatTable)
	if not StatsService.DEBUG then
		return
	end

	print("-------------------------------------------")
	print(string.format("FINAL MAX STATS FOR: %s", player.Name:upper()))
	for statName, value in pairs(final) do
		local displayValue = math.floor(value * 100) / 100
		print(string.format("   > %-18s : %s", statName, tostring(displayValue)))
	end
	print("-------------------------------------------")
end

--| Module Functions |--
function StatsService.SetBase(player: Player, baseStats: StatTable)
	local entry = ensureEntry(player)
	entry.base = StatResolver.NormalizeStats(baseStats)
	StatsService.Recalculate(player)
end

function StatsService.SetCategory(player: Player, categoryName: string, stats: StatTable?)
	local entry = ensureEntry(player)
	if stats and next(stats) ~= nil then
		entry.categories[categoryName] = StatResolver.NormalizeStats(stats)
	else
		entry.categories[categoryName] = nil
	end
	StatsService.Recalculate(player)
end

function StatsService.RemoveCategory(player: Player, categoryName: string)
	local entry = ensureEntry(player)
	entry.categories[categoryName] = nil
	StatsService.Recalculate(player)
end

function StatsService.ApplySnapshot(player: Player, baseStats: StatTable, categories: {[string]: StatTable}?): StatTable
	local entry = ensureEntry(player)
	entry.base = StatResolver.NormalizeStats(baseStats)
	entry.categories = {}

	if categories then
		for categoryName, stats in pairs(categories) do
			local normalized = StatResolver.NormalizeStats(stats)
			if next(normalized) then
				entry.categories[categoryName] = normalized
			end
		end
	end

	return StatsService.Recalculate(player)
end

function StatsService.Recalculate(player: Player): StatTable
	local entry = ensureEntry(player)
	local final = StatResolver.CalculateFinal(entry.base, entry.categories)

	entry.final = final

	for statName, currentVal in pairs(entry.current) do
		local maxVal = final[statName] or 0
		if currentVal > maxVal then
			entry.current[statName] = maxVal
		end
	end

	logFinalStats(player, final)
	return final
end

function StatsService.GetCurrent(player: Player, statName: string): number
	local entry = ensureEntry(player)
	
	if entry.current[statName] ~= nil then
		return entry.current[statName]
	end
	
	return entry.final[statName] or 0
end

function StatsService.GetMax(player: Player, statName: string): number
	local entry = ensureEntry(player)
	return entry.final[statName] or 0
end

function StatsService.SetCurrent(player: Player, statName: string, value: number)
	local entry = ensureEntry(player)
	local maxVal = entry.final[statName] or 0
	
	entry.current[statName] = math.clamp(value, 0, maxVal)
end

function StatsService.IncrementCurrent(player: Player, statName: string, delta: number)
	local entry = ensureEntry(player)
	
	local currentVal = entry.current[statName]
	if currentVal == nil then
		currentVal = entry.final[statName] or 0
	end
	
	local maxVal = entry.final[statName] or 0
	
	local newValue = math.clamp(currentVal + delta, 0, maxVal)
	entry.current[statName] = newValue
	
	return newValue
end

function StatsService.ResetToMax(player: Player, statName: string)
	local entry = ensureEntry(player)
	entry.current[statName] = nil
end

function StatsService.GetFinal(player: Player): StatTable
	local entry = ensureEntry(player)
	return entry.final
end

function StatsService.Cleanup(player: Player)
	StatsService._players[player] = nil
end

return StatsService
