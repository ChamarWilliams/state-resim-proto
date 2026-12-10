--!strict
local ServerScriptService = game:GetService("ServerScriptService")

local ServerNetworkService = require(ServerScriptService.Server.services.NetworkService.server)

local MODE_ALIASES = {
	restoreticks = "RestoreTicksAgo",
	restoreticksago = "RestoreTicksAgo",
	ticksago = "RestoreTicksAgo",
	backticks = "RestoreTicksAgo",

	restoreseconds = "RestoreSecondsAgo",
	restoresecondsago = "RestoreSecondsAgo",
	secondsago = "RestoreSecondsAgo",
	backseconds = "RestoreSecondsAgo",

	restoretick = "RestoreTick",
	settick = "RestoreTick",
	tick = "RestoreTick",

	restoretime = "RestoreTime",
	settime = "RestoreTime",
	time = "RestoreTime",

	rewindticks = "RewindTicksAgo",
	rewindticksago = "RewindTicksAgo",
	rewindbackticks = "RewindTicksAgo",

	rewindseconds = "RewindSecondsAgo",
	rewindsecondsago = "RewindSecondsAgo",
	rewindbackseconds = "RewindSecondsAgo",

	rewindtick = "RewindTick",
	rewindtotick = "RewindTick",

	rewindtime = "RewindTime",
	rewindtotime = "RewindTime",
}

local function normalizeMode(mode: string): string?
	local cleaned = string.lower(mode)
	cleaned = string.gsub(cleaned, "%s+", "")
	cleaned = string.gsub(cleaned, "_", "")
	cleaned = string.gsub(cleaned, "-", "")
	return MODE_ALIASES[cleaned]
end

return function(
	context,
	player: Player,
	mode: string,
	value: number,
	stepDelay: number?,
	restoreGameplayStates: boolean?
)
	local executor = context.Executor
	if not executor then
		return "Error: No executor found."
	end

	if not player then
		return "Error: No target player provided."
	end

	local resolvedMode = normalizeMode(mode)
	if not resolvedMode then
		return ("Error: Unknown rollback mode '%s'."):format(tostring(mode))
	end

	local shouldRestoreGameplayStates = restoreGameplayStates
	if shouldRestoreGameplayStates == nil then
		shouldRestoreGameplayStates = true
	end

	local success = false

	if resolvedMode == "RestoreTicksAgo" then
		success = ServerNetworkService:RestorePlayerTicksAgo(player, value, shouldRestoreGameplayStates)

	elseif resolvedMode == "RestoreSecondsAgo" then
		success = ServerNetworkService:RestorePlayerSecondsAgo(player, value, shouldRestoreGameplayStates)

	elseif resolvedMode == "RestoreTick" then
		success = ServerNetworkService:RestorePlayerToUnifiedTick(player, math.floor(value), shouldRestoreGameplayStates)

	elseif resolvedMode == "RestoreTime" then
		success = ServerNetworkService:RestorePlayerToUnifiedTime(player, value, shouldRestoreGameplayStates)

	elseif resolvedMode == "RewindTicksAgo" then
		success = ServerNetworkService:RewindPlayerTicksAgo(player, value, stepDelay, shouldRestoreGameplayStates)

	elseif resolvedMode == "RewindSecondsAgo" then
		success = ServerNetworkService:RewindPlayerSecondsAgo(player, value, stepDelay, shouldRestoreGameplayStates)

	elseif resolvedMode == "RewindTick" then
		success = ServerNetworkService:RewindPlayerToUnifiedTick(player, math.floor(value), stepDelay, shouldRestoreGameplayStates)

	elseif resolvedMode == "RewindTime" then
		local state = ServerNetworkService:GetUnifiedStateAtTime(value)
		if state then
			success = ServerNetworkService:RewindPlayerToUnifiedTick(player, state.tick, stepDelay, shouldRestoreGameplayStates)
		end
	end

	if not success then
		return ("Error: No unified snapshot found for %s using mode '%s' and value %s. Oldest buffered tick: %d. Current tick: %d."):format(
			player.Name,
			resolvedMode,
			tostring(value),
			ServerNetworkService:GetOldestUnifiedTick(),
			ServerNetworkService:GetTick()
		)
	end

	return ("Unified rollback '%s' applied to %s with value %s."):format(
		resolvedMode,
		player.Name,
		tostring(value)
	)
end
