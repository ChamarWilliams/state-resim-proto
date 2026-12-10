--!strict

local WeightTable = {}
WeightTable.__index = WeightTable

export type Weights = typeof(setmetatable({} :: {
	Values: {[string]: number},
	Minimum: number,
	Maximum: number,
}, WeightTable))

function WeightTable.new(initialValues: {[string]: number}, minimum: number?, maximum: number?): Weights
	return setmetatable({
		Values = table.clone(initialValues),
		Minimum = minimum or 0.1,
		Maximum = maximum or 8,
	}, WeightTable)
end

function WeightTable:Adjust(action: string, amount: number)
	local current = self.Values[action] or 1
	self.Values[action] = math.clamp(current + amount, self.Minimum, self.Maximum)
end

function WeightTable:Choose(candidates: {string}, utility: {[string]: number}?): string?
	local total = 0
	local weighted = table.create(#candidates)

	for index, action in ipairs(candidates) do
		local value = math.max(0, (self.Values[action] or 1) * ((utility and utility[action]) or 1))
		weighted[index] = value
		total += value
	end

	if total <= 0 then
		return candidates[1]
	end

	local sample = math.random() * total
	for index, action in ipairs(candidates) do
		sample -= weighted[index]
		if sample <= 0 then
			return action
		end
	end

	return candidates[#candidates]
end

return WeightTable
