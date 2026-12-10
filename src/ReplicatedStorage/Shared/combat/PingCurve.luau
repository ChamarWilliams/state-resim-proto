--!strict

local PingCurve = {}

export type Point = {
	Ping: number?,
	PingSeconds: number?,
	PingMs: number?,
	Value: number,
}

export type Curve = {
	Mode: string?,
	Points: {Point},
	Min: number?,
	Max: number?,
}

local function readPing(point: Point): number
	if typeof(point.PingSeconds) == "number" then
		return point.PingSeconds
	end

	if typeof(point.PingMs) == "number" then
		return point.PingMs / 1000
	end

	if typeof(point.Ping) == "number" then
		return point.Ping
	end

	return 0
end

local function alphaForMode(alpha: number, mode: string?): number
	local resolvedMode = string.lower(tostring(mode or "linear"))
	if resolvedMode == "step" or resolvedMode == "hold" then
		return 0
	elseif resolvedMode == "smoothstep" or resolvedMode == "smooth" then
		return alpha * alpha * (3 - (2 * alpha))
	elseif resolvedMode == "easein" then
		return alpha * alpha
	elseif resolvedMode == "easeout" then
		return 1 - ((1 - alpha) * (1 - alpha))
	end

	return alpha
end

function PingCurve.Evaluate(curve: Curve?, pingSeconds: number, fallbackValue: number?): number
	if typeof(curve) ~= "table" or typeof(curve.Points) ~= "table" or #curve.Points == 0 then
		return fallbackValue or 0
	end

	local points = table.clone(curve.Points)
	table.sort(points, function(a, b)
		return readPing(a) < readPing(b)
	end)

	local first = points[1]
	local firstPing = readPing(first)
	if pingSeconds <= firstPing then
		return math.clamp(first.Value, curve.Min or -math.huge, curve.Max or math.huge)
	end

	for index = 1, #points - 1 do
		local a = points[index]
		local b = points[index + 1]
		local pingA = readPing(a)
		local pingB = readPing(b)
		if pingSeconds <= pingB then
			local span = math.max(1e-6, pingB - pingA)
			local alpha = alphaForMode(math.clamp((pingSeconds - pingA) / span, 0, 1), curve.Mode)
			local value = a.Value + ((b.Value - a.Value) * alpha)
			return math.clamp(value, curve.Min or -math.huge, curve.Max or math.huge)
		end
	end

	local last = points[#points]
	return math.clamp(last.Value, curve.Min or -math.huge, curve.Max or math.huge)
end

return PingCurve
