--!strict

local Signal = {}
Signal.__index = Signal

function Signal.new()
    local self = setmetatable({}, Signal)
    self._bindable = Instance.new("BindableEvent")
    return self
end

function Signal:Fire(...)
    self._bindable:Fire(...)
end

function Signal:Connect(callback)
    return self._bindable.Event:Connect(callback)
end

function Signal:Wait()
    return self._bindable.Event:Wait()
end

function Signal:Destroy()
    self._bindable:Destroy()
end

return Signal
