-- Minimal Roblox Engine shim for running Atonement Luau unit tests on Linux (Lune / Luau CLI)
local RobloxMock = {}

local serverTime = 1000.0
local guidCounter = 0

local function makeSignal()
	local listeners = {}
	return {
		Connect = function(_, fn)
			table.insert(listeners, fn)
			return {
				Disconnect = function()
					for i, v in ipairs(listeners) do
						if v == fn then
							table.remove(listeners, i)
							break
						end
					end
				end,
			}
		end,
		Fire = function(_, ...)
			for _, fn in ipairs(listeners) do
				fn(...)
			end
		end,
	}
end

local function makeInstance(className: string, name: string?)
	local attrs: { [string]: any } = {}
	local children: { any } = {}
	local inst: any = {
		ClassName = className,
		Name = name or className,
		Parent = nil,
		OnServerEvent = makeSignal(),
		OnClientEvent = makeSignal(),
	}

	function inst:IsA(target: string): boolean
		return self.ClassName == target or target == "Instance"
	end

	function inst:GetAttribute(key: string): any
		return attrs[key]
	end

	function inst:SetAttribute(key: string, value: any)
		attrs[key] = value
	end

	function inst:GetChildren()
		return children
	end

	function inst:FindFirstChild(childName: string)
		for _, c in ipairs(children) do
			if c.Name == childName then
				return c
			end
		end
		return nil
	end

	function inst:WaitForChild(childName: string)
		local found = self:FindFirstChild(childName)
		if not found then
			found = makeInstance("Folder", childName)
			found.Parent = self
			table.insert(children, found)
		end
		return found
	end

	function inst:GetFullName(): string
		return self.Name
	end

	function inst:FireServer(...) end
	function inst:FireClient(...) end
	function inst:FireAllClients(...) end
	function inst:InvokeServer(...) return nil end

	return inst
end

function RobloxMock.AdvanceTime(dt: number)
	serverTime += dt
end

function RobloxMock.GetServerTime(): number
	return serverTime
end

function RobloxMock.Install()
	local g: any = _G
	local remotes = makeInstance("Folder", "Remotes")

	local services = {
		Players = {
			LocalPlayer = nil,
			GetPlayers = function() return {} end,
			PlayerAdded = makeSignal(),
			PlayerRemoving = makeSignal(),
		},
		RunService = {
			IsClient = function() return false end,
			IsServer = function() return true end,
			Heartbeat = makeSignal(),
		},
		Workspace = {
			GetServerTimeNow = function() return serverTime end,
			Raycast = function() return nil end,
		},
		ReplicatedStorage = makeInstance("ReplicatedStorage", "ReplicatedStorage"),
		ServerScriptService = makeInstance("ServerScriptService", "ServerScriptService"),
		HttpService = {
			GenerateGUID = function()
				guidCounter += 1
				return string.format("00000000-0000-4000-8000-%012d", guidCounter)
			end,
		},
	}
	table.insert(services.ReplicatedStorage:GetChildren(), remotes)

	g.game = {
		GetService = function(_, name: string)
			if not services[name] then
				services[name] = makeInstance(name, name)
			end
			return services[name]
		end,
	}

	g.workspace = services.Workspace

	g.Instance = {
		new = function(className: string)
			return makeInstance(className)
		end,
	}

	g.typeof = function(v: any): string
		if type(v) == "table" and v.ClassName ~= nil then
			return "Instance"
		end
		return type(v)
	end

	g.task = {
		wait = function(dt: number?)
			serverTime += (dt or 0)
			return dt or 0
		end,
		spawn = function(fn, ...)
			return fn(...)
		end,
		defer = function(fn, ...)
			return fn(...)
		end,
		delay = function(_, fn, ...)
			return fn(...)
		end,
	}

	g.Vector3 = {
		new = function(x: number?, y: number?, z: number?)
			return { X = x or 0, Y = y or 0, Z = z or 0 }
		end,
		zero = { X = 0, Y = 0, Z = 0 },
	}
end

return RobloxMock
