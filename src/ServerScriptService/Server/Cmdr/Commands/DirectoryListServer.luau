local ServerDirectory = require(script.Parent.Parent.Parent.services.serverDirectory)

return function()
	local servers = ServerDirectory.ListServers()
	if #servers == 0 then
		return "No active servers were found."
	end

	local lines = {}
	for _, server in ipairs(servers) do
		table.insert(lines, ("%s | %d/%d | %s"):format(
			tostring(server.Name or "Unknown Server"),
			tonumber(server.PlayerCount) or 0,
			tonumber(server.MaxPlayers) or 0,
			tostring(server.JobId or "Unknown JobId")
		))
	end
	return table.concat(lines, "\n")
end
