--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local HttpService = game:GetService("HttpService")

local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local StateManager = {}
local ServerStates = {}
local ClientStates = {}
local ServerShadowStates = {}
local PendingActions = {}
local CharacterLookupCache: {[string]: Model} = {}
local CharacterLookupMissUntil: {[string]: number} = {}

local EstimatedServerTickFn: (() -> number)? = nil

local StateRemote: RemoteEvent
local StateRemotePeek: RemoteFunction

local function CacheCharacter(character: Model)
	local name = character.Name
	local guid = character:GetAttribute("NPC_GUID")
	CharacterLookupCache[name] = character
	CharacterLookupMissUntil[name] = nil
	if typeof(guid) == "string" then
		CharacterLookupCache[guid] = character
		CharacterLookupMissUntil[guid] = nil
	end
end

local function FindCharacterInContainer(container: Instance?, key: string): Model?
	if not container then return nil end

	local direct = container:FindFirstChild(key)
	if direct and direct:IsA("Model") then
		CacheCharacter(direct)
		return direct
	end

	for _, obj in ipairs(container:GetChildren()) do
		if obj:IsA("Model") and obj:GetAttribute("NPC_GUID") == key then
			CacheCharacter(obj)
			return obj
		end
	end

	return nil
end

function StateManager:SetEstimatedServerTickProvider(fn: () -> number)
	EstimatedServerTickFn = fn
end

local function EstServerTick()
	if EstimatedServerTickFn then
		return EstimatedServerTickFn()
	end
	return _G.CurrentClientTick or 0
end

local function GetCharacterFromAgent(agent: Instance | string)
	if typeof(agent) == "string" then
		local cached = CharacterLookupCache[agent]
		if cached and cached.Parent then
			return cached
		end
		CharacterLookupCache[agent] = nil

		local missUntil = CharacterLookupMissUntil[agent]
		if missUntil and os.clock() < missUntil then
			return nil
		end

		local alive = workspace:FindFirstChild("Alive")
		local found = FindCharacterInContainer(alive, agent)
			or FindCharacterInContainer(workspace, agent)
		if not found then
			CharacterLookupMissUntil[agent] = os.clock() + 0.75
		end
		return found
	end
	if agent:IsA("Player") then return agent.Character end
	if agent:IsA("Model") then
		CacheCharacter(agent)
		return agent
	end
	return nil
end

local function UpdateHighlight(character: Model, color: Color3, name: string)
	--[[local highlightName = "StateHighlight_" .. name
	local highlight = character:FindFirstChild(highlightName) :: Highlight?

	if not highlight then
		highlight = Instance.new("Highlight")
		highlight.Name = highlightName
		highlight.FillTransparency = 0.5
		highlight.OutlineTransparency = 0
		highlight.Parent = character
	end

	highlight.FillColor = color
	highlight.OutlineColor = color]]
end

local function RemoveHighlight(character: Model, name: string)
	--[[local highlight = character:FindFirstChild("StateHighlight_" .. name)
	if highlight then
		highlight:Destroy()
	end]]
end

local function GetGuidFromAgent(agent: Instance | string)
	if typeof(agent) == "string" then return agent end
	local character = GetCharacterFromAgent(agent)
	if not character then return nil end
	return character:GetAttribute("NPC_GUID") or character.Name
end

if RunService:IsServer() then
	local RemoteUtil = require(ServerScriptService.Server.services.NetworkService.network.remotes)
	StateRemote = RemoteUtil:GetEvent("StateRemote")
	StateRemotePeek = RemoteUtil:GetFunction("StateRemotePeek")

	local StateCallbacks: {[string]: {(guid: string, value: any, isAdded: boolean) -> ()}} = {}

	local function FireStateCallbacks(stateName: string, guid: string, value: any, isAdded: boolean)
		if StateCallbacks[stateName] then
			for _, cb in ipairs(StateCallbacks[stateName]) do
				cb(guid, value, isAdded)
			end
		end
		-- Wildcard listeners
		if StateCallbacks["*"] then
			for _, cb in ipairs(StateCallbacks["*"]) do
				cb(guid, value, isAdded)
			end
		end
	end

	function StateManager:OnState(stateName: string, callback: (guid: string, value: any, isAdded: boolean) -> ())
		StateCallbacks[stateName] = StateCallbacks[stateName] or {}
		table.insert(StateCallbacks[stateName], callback)
	end

	function StateManager:AddState(agent: Instance | string, stateName: string, value: any, extraData: table?)
		local ServerNetworkService = require(ServerScriptService.Server.services.NetworkService.server)
		extraData = extraData or {}

		local guid = GetGuidFromAgent(agent)
		if not guid then return end

		local character = GetCharacterFromAgent(agent)
		ServerStates[guid] = ServerStates[guid] or {}

		if character then
			RemoveHighlight(character, "Server")
		end

		if value == nil or value == false then
			local prev = ServerStates[guid][stateName]
			if prev then
				local wasPublic = prev.Public
				ServerStates[guid][stateName] = nil
				FireStateCallbacks(stateName, guid, nil, false)
				self:_Replicate(guid, character, stateName, nil, true, wasPublic)
			end
			return
		end

		local duration = extraData.Duration or 0
		local startTick = ServerNetworkService.CurrentTick
		local endTick = (duration > 0) and (startTick + math.floor(duration * ServerNetworkService.TICK_RATE)) or nil

		local stateObj: any = {
			Value = value,
			StartTick = startTick,
			EndTick = endTick,
			StartTime = os.clock(),
			Type = extraData.Type or "Boolean",
			Public = extraData.Public or false,
			["Is" .. stateName] = value,
		}

		for k, v in pairs(extraData) do
			if stateObj[k] == nil then stateObj[k] = v end
		end

		ServerStates[guid][stateName] = stateObj
		FireStateCallbacks(stateName, guid, value, true)

		if stateObj.Public and character then
			UpdateHighlight(character, Color3.fromRGB(255, 0, 0), "Server")

			if duration > 0 then
				task.delay(duration, function()
					if ServerStates[guid] and ServerStates[guid][stateName] == stateObj then
						local charCheck = GetCharacterFromAgent(guid)
						if charCheck then
							RemoveHighlight(charCheck, "Server")
						end
						ServerStates[guid][stateName] = nil
						FireStateCallbacks(stateName, guid, nil, false)
						self:_Replicate(guid, charCheck, stateName, nil, true, true)
					end
				end)
			end
		end

		self:_Replicate(guid, character, stateName, stateObj, false, stateObj.Public)
	end

	function StateManager:AddCombatTag(agent, sourceKey, priority, duration, displayMessage, sourceName)
		local guid = GetGuidFromAgent(agent)
		if not guid then return end

		local now = os.clock()
		local endTime = now + duration

		local current = self:GetServerState(guid, "CombatTag")

		local sources = {}
		if current and current.Sources then
			for k, v in pairs(current.Sources) do
				if now < v.EndTime then
					sources[k] = v
				end
			end
		end

		sources[sourceKey] = {
			Priority = priority,
			EndTime = endTime,
			Name = sourceName
		}

		local highestPriority = -1
		local latestEnd = 0

		for _, v in pairs(sources) do
			highestPriority = math.max(highestPriority, v.Priority)
			latestEnd = math.max(latestEnd, v.EndTime)
		end

		if next(sources) == nil then
			self:AddState(agent, "CombatTag", nil)
			return
		end

		self:AddState(agent, "CombatTag", true, {
			Public = true,
			Sources = sources,
			ActivePriority = highestPriority,
			Deadline = latestEnd
		})
	end

	function StateManager:RemoveCombatTag(agent: Instance | string, sourceKey: string?)
		local guid = GetGuidFromAgent(agent)
		if not guid then return end

		if not sourceKey then
			self:AddState(agent, "CombatTag", nil)
			return
		end

		local currentState = self:GetServerState(guid, "CombatTag")
		if not currentState or not currentState.Sources then return end

		local sources = currentState.Sources
		if sources[sourceKey] then
			sources[sourceKey] = nil
		end

		local activeSourcesExist = false
		local highestPriority = -1

		for _, data in pairs(sources) do
			activeSourcesExist = true
			if data.Priority > highestPriority then
				highestPriority = data.Priority
			end
		end

		if not activeSourcesExist then
			self:AddState(agent, "CombatTag", nil)
		else
			self:AddState(agent, "CombatTag", true, {
				Public = true,
				Sources = sources,
				ActivePriority = highestPriority
			})
		end
	end

	function StateManager:Reconcile(agent: Instance | string, reconcileType: string, data: table?)
		local guid = GetGuidFromAgent(agent)
		local payload = {
			Sender = guid,
			Name = "__Reconcile",
			Data = {
				ReconcileType = reconcileType,
				Payload = data or {},
			},
			IsAction = false,
			ForceReconcile = true,
		}
		local playerTarget = agent and Players:GetPlayerFromCharacter(agent)
		if playerTarget then
			StateRemote:FireClient(playerTarget, payload)
		end
	end

	function StateManager:_Replicate(guid: string, character: Model?, stateName: string, stateData: any, isRemoved: boolean, isPublic: boolean)
		local payload = {
			Sender = guid,
			Name = stateName,
			Data = stateData,
			Removed = isRemoved,
			IsAction = false,
		}

		if isPublic then
			StateRemote:FireAllClients(payload)
		else
			local targetPlayer = nil

			if character then
				targetPlayer = Players:GetPlayerFromCharacter(character)
			end

			if not targetPlayer then
				for _, p in ipairs(Players:GetPlayers()) do
					if p.Name == guid or p:GetAttribute("NPC_GUID") == guid then
						targetPlayer = p
						break
					end
				end
			end

			if targetPlayer then
				StateRemote:FireClient(targetPlayer, payload)
			end
		end
	end

	function StateManager:GetServerState(guid, stateName)
		return ServerStates[guid] and ServerStates[guid][stateName]
	end

	function StateManager.GetAllStates()
		return ServerStates
	end

	function StateManager:ClearAllStates(agent: Instance | string)
		local guid = GetGuidFromAgent(agent)
		if not guid then return end

		local character = GetCharacterFromAgent(agent)
		local states = ServerStates[guid]
		if not states then return end

		for stateName, stateObj in pairs(states) do
			local wasPublic = stateObj and stateObj.Public == true
			FireStateCallbacks(stateName, guid, nil, false)
			self:_Replicate(guid, character, stateName, nil, true, wasPublic)
		end

		ServerStates[guid] = nil

		if character then
			RemoveHighlight(character, "Server")
		end
	end

	StateRemotePeek.OnServerInvoke = function(player, stateName)
		local guid = GetGuidFromAgent(player)
		if not guid then return nil end
		local state = ServerStates[guid] and ServerStates[guid][stateName]
		return state and state.Value or nil
	end
end

if RunService:IsClient() then
	StateRemote = Remotes:WaitForChild("StateRemote")
	StateRemotePeek = Remotes:WaitForChild("StateRemotePeek")

	local BindableSignal = Instance.new("BindableEvent")
	StateManager.ReconciliationSignal = BindableSignal.Event
	local LocalGuid: string? = nil
	local LocalCharacter: Model? = nil

	local function GetLocalGuid()
		local char = Players.LocalPlayer.Character
		if char ~= LocalCharacter then
			LocalCharacter = char
			LocalGuid = nil
			if char then
				CacheCharacter(char)
			end
		end
		if not char then
			return nil
		end
		if not LocalGuid then
			LocalGuid = char:GetAttribute("NPC_GUID") or char.Name
		end
		return LocalGuid
	end

	Players.LocalPlayer.CharacterAdded:Connect(function(character)
		LocalCharacter = character
		LocalGuid = character:GetAttribute("NPC_GUID") or character.Name
		CacheCharacter(character)
		character:GetAttributeChangedSignal("NPC_GUID"):Connect(function()
			if LocalCharacter == character then
				LocalGuid = character:GetAttribute("NPC_GUID") or character.Name
				CacheCharacter(character)
			end
		end)
	end)

	Players.LocalPlayer.CharacterRemoving:Connect(function(character)
		if LocalCharacter == character then
			LocalCharacter = nil
			LocalGuid = nil
		end
	end)

	local function IsStateValid(stateObj: any): boolean
		if not stateObj then return false end
		if stateObj.Value == false then return false end

		local s = stateObj.StartTick
		local e = stateObj.EndTick

		if typeof(s) == "number" and typeof(e) == "number" then
			local t = EstServerTick()
			return t >= s and t <= e
		end

		if typeof(e) == "number" then
			return EstServerTick() <= e
		end

		if typeof(stateObj.Deadline) == "number" then
			return os.clock() <= stateObj.Deadline
		end

		return true
	end

	function StateManager:OnState(callback: (stateName: string, value: any, isAdded: boolean) -> ())
		return self.ReconciliationSignal:Connect(function(stateName, data, isMine, isAction)
			if isAction or not isMine then return end
			local isAdded = (data ~= nil)
			local value = (typeof(data) == "table" and data.Value) or data
			callback(stateName, value, isAdded)
		end)
	end

	function StateManager:OnAnyState(callback: (guid: string, stateName: string, value: any, isAdded: boolean) -> ())
		return self.ReconciliationSignal:Connect(function(stateName, data, isMine, isAction)
			if isAction then return end
			local isAdded = (data ~= nil)
			local value = (typeof(data) == "table" and data.Value) or data
			local guid = (typeof(data) == "table" and data.Sender) or nil
			callback(guid, stateName, value, isAdded)
		end)
	end

	StateRemote.OnClientEvent:Connect(function(data)
		local localGuid = GetLocalGuid()
		local key = data.Sender
		local isMine = (key == localGuid)
		local character = GetCharacterFromAgent(key)

		if data.Name == "__Reconcile" then
			local rt = data.Data and data.Data.ReconcileType
			local payload = data.Data and data.Data.Payload
			BindableSignal:Fire(rt, payload, isMine, true)
			return
		end

		if data.Removed then
			if character then RemoveHighlight(character, "Server") end
		elseif data.Data and data.Data.Public then
			if character then UpdateHighlight(character, Color3.fromRGB(255, 0, 0), "Server") end
		end

		if data.IsAction then
			local seqID = data.Data and data.Data.SequenceID
			if isMine and seqID and PendingActions[seqID] then
				PendingActions[seqID] = nil
				return
			end
			BindableSignal:Fire(data.Name, data.Data, isMine, true)
		else
			ServerShadowStates[key] = ServerShadowStates[key] or {}
			ServerShadowStates[key][data.Name] = data.Removed and nil or data.Data
			BindableSignal:Fire(data.Name, data.Data, isMine, false)
		end

		if _G.ModeSignal then
			_G.ModeSignal:Fire({
				ChosenState = data.Name,
				ChosenStateData = data.Data,
				IsRemoved = data.Removed,
			})
		end
	end)

	RunService.Heartbeat:Connect(function()
		local t = EstServerTick()
		local localGuid = GetLocalGuid()

		for seqID, action in pairs(PendingActions) do
			local startedAt = action and action.Time
			if typeof(startedAt) == "number" and os.clock() - startedAt > 8 then
				PendingActions[seqID] = nil
			end
		end

		for guid, states in pairs(ServerShadowStates) do
			if guid ~= localGuid and not GetCharacterFromAgent(guid) then
				ServerShadowStates[guid] = nil
				continue
			end

			for stateName, stateObj in pairs(states) do
				local e = stateObj and stateObj.EndTick
				if typeof(e) == "number" and t > e then
					local character = GetCharacterFromAgent(guid)
					if character then
						RemoveHighlight(character, "Server")
					end
					states[stateName] = nil
					BindableSignal:Fire(stateName, nil, (guid == localGuid), false)
				end
			end
			if next(states) == nil then
				ServerShadowStates[guid] = nil
			end
		end

		for guid, states in pairs(ClientStates) do
			if guid ~= localGuid and not GetCharacterFromAgent(guid) then
				ClientStates[guid] = nil
				continue
			end

			for stateName, stateObj in pairs(states) do
				local e = stateObj and stateObj.EndTick
				if typeof(e) == "number" and t > e then
					local character = GetCharacterFromAgent(guid)
					if character then
						RemoveHighlight(character, "Client")
					end
					states[stateName] = nil
					BindableSignal:Fire(stateName, nil, (guid == localGuid), false)
				end
			end
			if next(states) == nil then
				ClientStates[guid] = nil
			end
		end
	end)

	function StateManager:PredictAction(actionName: string, actionData: table)
		local seqID = HttpService:GenerateGUID(false)
		actionData.SequenceID = seqID
		PendingActions[seqID] = { Time = os.clock(), Name = actionName }
		return seqID
	end

	function StateManager:SetClientState(stateName: string, value: any)
		local guid = GetLocalGuid()
		local character = LocalCharacter or Players.LocalPlayer.Character
		if not guid then return end

		if self.Peek(guid, "BlockBroken") and stateName ~= "BlockBroken" then
			return
		end

		ClientStates[guid] = ClientStates[guid] or {}

		if value == nil or value == false then
			ClientStates[guid][stateName] = nil
			if character then RemoveHighlight(character, "Client") end
			return
		end

		local actualValue = value
		local duration = 0

		if type(value) == "table" then
			actualValue = value.Value ~= nil and value.Value or true
			duration = value.Duration or 0
		end

		local currentTick = _G.CurrentClientTick or 0
		local endTick = (duration > 0) and (currentTick + math.floor(duration * 60)) or nil

		local stateObj: any = {
			Value = actualValue,
			StartTime = os.clock(),
			PredictTime = os.clock(),
			Deadline = os.clock() + (duration > 0 and duration or 0.5),
			EndTick = endTick,
			IsPredicted = true,
			ConfirmedByServer = false,
		}

		if type(value) == "table" then
			for k, v in pairs(value) do
				if stateObj[k] == nil then stateObj[k] = v end
			end
		end

		ClientStates[guid][stateName] = stateObj
		if character then
			UpdateHighlight(character, Color3.fromRGB(0, 255, 0), "Client")
		end
	end
	function StateManager:GetStateObject(agent: Instance | string, stateName: string)
		local guid = GetGuidFromAgent(agent)
		if not guid then return nil end

		local localGuid = GetLocalGuid()
		if guid == localGuid then
			return ClientStates[guid] and ClientStates[guid][stateName] or nil
		end

		return ServerShadowStates[guid] and ServerShadowStates[guid][stateName] or nil
	end
	
	function StateManager:IsInWindow(agent: Instance | string, stateName: string)
		local obj = self:GetStateObject(agent, stateName)
		return IsStateValid(obj)
	end

	function StateManager:GetClientState(stateName: string)
		local guid = GetLocalGuid()
		if not guid then return nil end
		return ClientStates[guid] and ClientStates[guid][stateName]
	end

	function StateManager.Peek(agent: Instance | string, stateName: string)
		local guid = GetGuidFromAgent(agent)
		local obj = ServerShadowStates[guid] and ServerShadowStates[guid][stateName] or nil
		
		if IsStateValid(obj) then
			return obj
		end
		return nil
	end

	function StateManager:SyncFromServer(serverTags: { string })
		local guid = GetLocalGuid()
		if not guid then return end
		local states = ClientStates[guid] or {}

		for _, tag in ipairs(serverTags) do
			local st = states[tag]
			if st then
				st.ConfirmedByServer = true
				st.Deadline = nil
			else
				self:SetClientState(tag, true)
				local st2 = states[tag]
				if st2 then
					st2.ConfirmedByServer = true
				end
			end
		end
	end

	function StateManager:GetLocalActiveTags()
		local guid = GetLocalGuid()
		if not guid or not ClientStates[guid] then return {} end

		local active = {}
		for name, stateObj in pairs(ClientStates[guid]) do
			if IsStateValid(stateObj) then
				table.insert(active, name)
			end
		end
		return active
	end

	function StateManager:ClearAllStates(agent: Instance | string)
		local guid = GetGuidFromAgent(agent)
		if not guid then return end

		local character = GetCharacterFromAgent(agent)

		if ClientStates[guid] then
			for stateName, _ in pairs(ClientStates[guid]) do
				ClientStates[guid][stateName] = nil
			end
			ClientStates[guid] = nil
		end

		if ServerShadowStates[guid] then
			for stateName, _ in pairs(ServerShadowStates[guid]) do
				ServerShadowStates[guid][stateName] = nil
			end
			ServerShadowStates[guid] = nil
		end

		if character then
			RemoveHighlight(character, "Client")
			RemoveHighlight(character, "Server")
		end
	end

	task.spawn(function()
		while task.wait(5) do
			local now = os.clock()
			for id, d in pairs(PendingActions) do
				if now - d.Time > 5 then
					PendingActions[id] = nil
				end
			end
		end
	end)
end

return StateManager
