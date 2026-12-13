--[[
	Net — création (serveur) et récupération (client) des RemoteEvents.

	Sens des échanges :
	  Serveur -> client : Notify, Effect, InviteReceived
	  Client -> serveur : InviteSend, InviteRespond, TeamLeave, TeamKick, RequestRebirth, SetSetting
	Toute donnée venant du client est vérifiée côté serveur (type, valeur, droits, fréquence).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = {}

Net.Names = {
	"Notify",
	"Effect",
	"InviteReceived",
	"InviteSend",
	"InviteRespond",
	"TeamLeave",
	"TeamKick",
	"RequestRebirth",
	"SetSetting",
}

local FOLDER_NAME = "Remotes"

function Net.setup()
	assert(RunService:IsServer(), "Net.setup() est réservé au serveur")
	local folder = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
		folder.Parent = ReplicatedStorage
	end
	for _, name in Net.Names do
		if not folder:FindFirstChild(name) then
			local remote = Instance.new("RemoteEvent")
			remote.Name = name
			remote.Parent = folder
		end
	end
end

function Net.get(name: string): RemoteEvent
	assert(table.find(Net.Names, name), "RemoteEvent inconnu : " .. name)
	if RunService:IsServer() then
		return ReplicatedStorage:WaitForChild(FOLDER_NAME):WaitForChild(name) :: RemoteEvent
	end
	local folder = ReplicatedStorage:WaitForChild(FOLDER_NAME, 30)
	assert(folder, "Le dossier Remotes n'a pas été créé par le serveur")
	return folder:WaitForChild(name) :: RemoteEvent
end

return Net
