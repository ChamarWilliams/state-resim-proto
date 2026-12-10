local RunService = game:GetService("RunService")

local GroupId = 16099814

local RolePermissions = {
	["Chairman"]           = { CanUse = true, CanTargetOthers = true },
	["Developer"]          = { CanUse = true, CanTargetOthers = true },
	["Senior Developer"]   = { CanUse = true, CanTargetOthers = true },
	["Trial Developer"]    = { CanUse = true, CanTargetOthers = true },
	["Internal Manager"]   = { CanUse = true, CanTargetOthers = true },
	["Community Manager"]  = { CanUse = true, CanTargetOthers = true },
	["Moderator"]          = { CanUse = true, CanTargetOthers = true },
	["Junior Moderator"]   = { CanUse = true, CanTargetOthers = true },
	["Tester"]             = { CanUse = true, CanTargetOthers = false },
	["Studio"]             = { CanUse = true, CanTargetOthers = true },
}

local function IsStudio(player: Player): boolean
	return RunService:IsStudio()
end

return function(registry)
	registry:RegisterHook("BeforeRun", function(context)
		local executor = context.Executor

		local role = executor:GetRoleInGroup(GroupId)
		local perms = RolePermissions[role]

		if IsStudio(executor) and RolePermissions["Studio"] then
			perms = RolePermissions["Studio"]
		end

		if not perms or perms.CanUse == false then
			return "You do not have permission to use the command console."
		end

		if perms.CanTargetOthers == false then
			for _, arg in ipairs(context.Arguments) do
				local value = arg:GetValue()

				if typeof(value) == "Instance" and value:IsA("Player") then
					if value ~= executor then
						return "Your current rank only allows you to target yourself."
					end
				elseif typeof(value) == "table" then
					for _, target in ipairs(value) do
						if typeof(target) == "Instance" and target:IsA("Player") and target ~= executor then
							return "You do not have permission to target other players."
						end
					end
				end
			end
		end
	end)
end