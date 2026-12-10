local ServerDirectory = require(script.Parent.Parent.Parent.services.serverDirectory)

return function(_context, identifier: string?, reason: string?)
	local target = identifier or "current"
	if string.lower(target) == "current" then
		ServerDirectory.ShutdownCurrentServer(reason)
		return "Shutting down the current server."
	end

	local ok, err = ServerDirectory.ShutdownServer(target, reason)
	if not ok then
		return "Error: " .. tostring(err)
	end
	return "Shutdown request sent to " .. target .. "."
end
