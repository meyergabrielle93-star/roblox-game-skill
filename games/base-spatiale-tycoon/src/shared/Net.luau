--[[
	Net — création (serveur) et récupération (client) des RemoteEvents.

	Sens des échanges :
	  Serveur -> client : Notify, Effect, InviteReceived, ReportList, Shot (non fiable : effets de tir)
	  Client -> serveur : InviteSend, InviteRespond, TeamLeave, TeamKick, RequestRebirth, SetSetting,
	                      WeaponFire, RollScientist, SetResearch, Travel, SetTheme, SubmitReport, ReportAdmin,
	                      JetpackThrust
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
	"WeaponFire",
	"RollScientist",
	"SetResearch",
	"Travel",
	"SetTheme",
	"SubmitReport",
	"ReportAdmin",
	"ReportList",
	"JetpackThrust",
	"ClaimReward", -- client -> serveur : "daily" | "playtime"
	"EventAdmin", -- client -> serveur (créateur) : lancer un événement de l'Arène
	"SeasonAction", -- client -> serveur : passe de saison ("claimAll" | "calendar" | "equip" | "giftTarget" | "introSeen")
	"Tutorial", -- client -> serveur : tutoriel ("continue" | "skip" | "graduate" | "restart")
	"Activity", -- client -> serveur : le joueur touche au jeu (absents exclus des mini-jeux)
}

-- Événements "non fiables" : rapides, mais un message peut se perdre (parfait pour les effets visuels).
Net.UnreliableNames = {
	"Shot",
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
	for _, name in Net.UnreliableNames do
		if not folder:FindFirstChild(name) then
			local remote = Instance.new("UnreliableRemoteEvent")
			remote.Name = name
			remote.Parent = folder
		end
	end
end

function Net.getUnreliable(name: string): UnreliableRemoteEvent
	assert(table.find(Net.UnreliableNames, name), "UnreliableRemoteEvent inconnu : " .. name)
	local folder = ReplicatedStorage:WaitForChild(FOLDER_NAME, 30)
	assert(folder, "Le dossier Remotes n'a pas été créé par le serveur")
	return folder:WaitForChild(name) :: UnreliableRemoteEvent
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
