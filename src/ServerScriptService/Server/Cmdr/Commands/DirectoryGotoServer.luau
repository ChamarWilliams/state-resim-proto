local ServerDirectory = require(script.Parent.Parent.Parent.services.serverDirectory)

return function(context, identifier: string)
	local ok, err = ServerDirectory.GotoServer(context.Executor, identifier, true)
	if not ok then
		return "Error: " .. tostring(err)
	end
	return "Teleporting to " .. identifier .. "."
end
