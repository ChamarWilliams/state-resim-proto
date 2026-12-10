--!strict
local Players = game:GetService("Players")

local CombatUtils = {}

function CombatUtils.MakeKeyFromTimestamp(ts: number?): string?
	if ts == nil then return nil end
	local n = tonumber(ts)
	if not n then return nil end
	return tostring(math.floor(n * 1000 + 0.5))
end

function CombatUtils.GetActionKey(d: any): string?
	local k = d.ActionId or d.ActionID or d.Tick or d.TickId
		or d.tickId or d.ActionKey or d.Key
	if k ~= nil then return tostring(k) end
	if d.Timestamp ~= nil then
		return CombatUtils.MakeKeyFromTimestamp(tonumber(d.Timestamp))
	end
	return nil
end

function CombatUtils.ResolveTarget(targetId: any): Model?
	if type(targetId) == "number" then
		local p = Players:GetPlayerByUserId(targetId)
		return p and p.Character or nil
	end

	if type(targetId) == "string" then
		local numeric = tonumber((tostring(targetId)):match("-?%d+"))
		if numeric then
			local p = Players:GetPlayerByUserId(math.abs(numeric))
			return p and p.Character or nil
		end
		return (workspace:FindFirstChild("Alive") and workspace.Alive:FindFirstChild(targetId))
			or workspace:FindFirstChild(targetId)
	end

	return nil
end

return CombatUtils