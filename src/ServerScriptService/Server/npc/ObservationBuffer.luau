--!strict

local ObservationBuffer = {}
ObservationBuffer.__index = ObservationBuffer

export type Observation = {
	Time: number,
	Kind: string,
	Value: any?,
}

export type Buffer = typeof(setmetatable({} :: {
	Capacity: number,
	Items: {Observation},
}, ObservationBuffer))

function ObservationBuffer.new(capacity: number?): Buffer
	return setmetatable({
		Capacity = math.max(8, math.floor(capacity or 96)),
		Items = {},
	}, ObservationBuffer)
end

function ObservationBuffer:Push(kind: string, value: any?)
	table.insert(self.Items, {
		Time = workspace:GetServerTimeNow(),
		Kind = kind,
		Value = value,
	})

	while #self.Items > self.Capacity do
		table.remove(self.Items, 1)
	end
end

function ObservationBuffer:CountRecent(kind: string, seconds: number): number
	local cutoff = workspace:GetServerTimeNow() - seconds
	local count = 0

	for index = #self.Items, 1, -1 do
		local observation = self.Items[index]
		if observation.Time < cutoff then
			break
		end
		if observation.Kind == kind then
			count += 1
		end
	end

	return count
end

function ObservationBuffer:Clear()
	table.clear(self.Items)
end

return ObservationBuffer
