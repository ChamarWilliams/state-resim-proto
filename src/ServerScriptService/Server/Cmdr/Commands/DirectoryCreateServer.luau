local ServerDirectory = require(script.Parent.Parent.Parent.services.serverDirectory)

return function(context, players)
	local targets = players or { context.Executor }
	local ok, result = ServerDirectory.CreateServer(targets)
	if not ok then
		return "Error: " .. result
	end
	return ("Starting server '%s'."):format(result)
end
