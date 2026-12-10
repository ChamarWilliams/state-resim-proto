--!strict

--| Services |--
local ReplicatedStorage = game:GetService("ReplicatedStorage")

--| Tables |--
local SystemNotification = {}

--| Variables |--
local remote: RemoteEvent? = nil

--| Local Functions |--
local function getRemote(): RemoteEvent
	if remote and remote.Parent then
		return remote
	end

	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	if not remotes then
		remotes = Instance.new("Folder")
		remotes.Name = "Remotes"
		remotes.Parent = ReplicatedStorage
	end

	local existing = remotes:FindFirstChild("SystemNotification")
	if existing and existing:IsA("RemoteEvent") then
		remote = existing
		return existing
	end

	local created = Instance.new("RemoteEvent")
	created.Name = "SystemNotification"
	created.Parent = remotes
	remote = created
	return created
end

--| Module Functions |--
function SystemNotification.Init()
	getRemote()
end

function SystemNotification.ShowSystemNotification(message: string, duration: number?)
	getRemote():FireAllClients(message, duration)
end

function SystemNotification.HideSystemNotification()
	getRemote():FireAllClients("", 0)
end

function SystemNotification.ShowServerRestartNotification(timeText: string)
	SystemNotification.ShowSystemNotification(("Server Restart | %s"):format(timeText), 10)
end

function SystemNotification.ShowServerShutdownNotification()
	SystemNotification.ShowSystemNotification("Server is shutting down", nil)
end

function SystemNotification.GetRemote(): RemoteEvent
	return getRemote()
end

return SystemNotification
