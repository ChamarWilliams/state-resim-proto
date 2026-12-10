--!strict

--| Services |--
local ReplicatedStorage = game:GetService("ReplicatedStorage")

--| Modules |--
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

--| Module |--
local ParryTuning = {}

local runtimeCurve = nil :: any?

local function cloneTable(value: any): any
	if typeof(value) ~= "table" then
		return value
	end

	local cloned = {}
	for key, child in pairs(value) do
		cloned[key] = cloneTable(child)
	end
	return cloned
end

local function getDefaultCurve(): any
	return cloneTable(GameConfig.Framework.CombatNet.DefenderParryShiftCurve)
end

local function normalizeCurve(curve: any): any
	local resolved = cloneTable(curve or runtimeCurve or getDefaultCurve())
	if typeof(resolved) ~= "table" then
		resolved = {}
	end
	if typeof(resolved.Points) ~= "table" then
		resolved.Points = {}
	end
	resolved.Mode = resolved.Mode or "Linear"
	resolved.Min = tonumber(resolved.Min) or 0
	resolved.Max = tonumber(resolved.Max) or 0.08
	table.sort(resolved.Points, function(a, b)
		return (tonumber(a.PingMs) or 0) < (tonumber(b.PingMs) or 0)
	end)
	return resolved
end

function ParryTuning.GetCurve(): any
	runtimeCurve = normalizeCurve(runtimeCurve)
	return runtimeCurve
end

function ParryTuning.Apply(networkService: any)
	if typeof(networkService) ~= "table" or typeof(networkService.CombatConfig) ~= "table" then
		return
	end

	local curve = ParryTuning.GetCurve()
	networkService.CombatConfig.DefenderParryShiftCurve = cloneTable(curve)
	networkService.CombatConfig.MaxDefenderCompensationSeconds = tonumber(curve.Max)
		or networkService.CombatConfig.MaxDefenderCompensationSeconds

	if typeof(networkService.SendCombatConfig) == "function" then
		networkService:SendCombatConfig(nil)
	end
end

function ParryTuning.SetPoint(networkService: any, pingMs: number, shiftMs: number): string
	local curve = ParryTuning.GetCurve()
	local normalizedPing = math.max(0, math.floor((pingMs or 0) + 0.5))
	local normalizedValue = math.max(0, (shiftMs or 0) / 1000)
	local replaced = false

	for _, point in ipairs(curve.Points) do
		if math.floor((tonumber(point.PingMs) or 0) + 0.5) == normalizedPing then
			point.Value = normalizedValue
			point.PingMs = normalizedPing
			replaced = true
			break
		end
	end

	if not replaced then
		table.insert(curve.Points, {
			PingMs = normalizedPing,
			Value = normalizedValue,
		})
	end

	curve.Max = math.max(tonumber(curve.Max) or 0, normalizedValue)
	runtimeCurve = normalizeCurve(curve)
	ParryTuning.Apply(networkService)

	return ("Set parry shift point: %dms ping -> %.1fms shift"):format(normalizedPing, normalizedValue * 1000)
end

function ParryTuning.Describe(networkService: any?): string
	local curve = normalizeCurve(
		runtimeCurve
			or (typeof(networkService) == "table" and networkService.CombatConfig and networkService.CombatConfig.DefenderParryShiftCurve)
			or nil
	)

	local lines = {
		("Parry shift curve | Mode=%s | Min=%.1fms | Max=%.1fms"):format(
			tostring(curve.Mode or "Linear"),
			(tonumber(curve.Min) or 0) * 1000,
			(tonumber(curve.Max) or 0) * 1000
		),
	}

	for _, point in ipairs(curve.Points) do
		table.insert(lines, ("  %dms ping -> %.1fms shift"):format(
			math.floor((tonumber(point.PingMs) or 0) + 0.5),
			(tonumber(point.Value) or 0) * 1000
		))
	end

	local output = table.concat(lines, "\n")
	print(output)
	return output
end

return ParryTuning
