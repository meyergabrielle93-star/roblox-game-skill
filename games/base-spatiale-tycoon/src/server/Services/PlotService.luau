--[[
	PlotService — les 5 bases du serveur, les équipes (solo / duo) et les invitations.

	Cycle de vie d'une base :
	  "free"     personne ne l'occupe ; le cercle vert à l'entrée permet de la revendiquer
	  "loading"  une sauvegarde duo est en cours de chargement
	  "active"   la base tourne (achats, production, météorites)

	Règles d'équipe :
	  - Un joueur seul revendique une base : sa base SOLO est chargée.
	  - Il invite un ami : la base DUO de ce binôme est chargée (nouvelle si c'est la 1re fois),
	    l'argent est partagé. La base solo de chacun reste sauvegardée de côté.
	  - Si un membre part (ou est retiré), la base duo est sauvegardée et celui qui reste
	    retrouve sa base solo sur le même terrain.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)

local DataService = require(script.Parent.DataService)
local RateLimiter = require(script.Parent.RateLimiter)
local WorldBuilder = require(script.Parent.WorldBuilder)

export type Plot = {
	id: number,
	slot: WorldBuilder.PlotSlot,
	members: { Player },
	status: string,
	saveKind: string?, -- "solo" | "duo"
	base: any?, -- table BaseData (vit dans un profil ProfileStore)
	baseProfile: any?, -- profil qui contient `base`
	duoProfile: any?,
	token: number, -- change à chaque (dé)chargement : sert à ignorer les chargements périmés
	-- champs gérés par BaseService / ProductionService / MeteorService :
	multiplier: number,
	incomePerSec: number,
	busy: boolean,
	production: any?,
	meteorState: any?,
	defense: any?,
	hasFlag: boolean?, -- géré par ArenaService
	champion: boolean?, -- géré par EventService (gagnants du dernier événement)
	friends: number?, -- géré par RewardService (amis présents sur le serveur)
	vaultLockedUntil: number?, -- géré par RaidService (os.time)
}

local PlotService = {}

local plots: { Plot } = {}
local playerPlot: { [Player]: Plot } = {}
local invites: { [Player]: { from: Player, expires: number } } = {} -- clé = joueur invité

local BaseService -- injecté par init()
local plotChangedCallbacks: { (player: Player) -> () } = {}
local notify: (player: Player, text: string, kind: string?) -> ()

-- Utilitaires --------------------------------------------------------------------------------

local function teamName(plot: Plot): string
	local names = {}
	for _, member in plot.members do
		table.insert(names, member.DisplayName)
	end
	return table.concat(names, " & ")
end

local function hubCFrame(): CFrame
	local hx, hz = Config.hubCenter()
	local angle = math.random() * math.pi * 2
	return CFrame.new(hx + math.cos(angle) * 8, 5, hz + math.sin(angle) * 8)
end

function PlotService.teleportToPlot(player: Player, plot: Plot)
	local character = player.Character
	if character then
		character:PivotTo(plot.slot.spawnCFrame + Vector3.new(math.random(-3, 3), 0, math.random(-2, 2)))
	end
end

function PlotService.teleportToHub(player: Player)
	local character = player.Character
	if character then
		character:PivotTo(hubCFrame())
	end
end

local function refreshVisuals(plot: Plot)
	local slot = plot.slot
	local model = slot.model
	local host = plot.members[1]
	local partner = plot.members[2]

	model:SetAttribute("HostUserId", if host then host.UserId else 0)
	model:SetAttribute("PartnerUserId", if partner then partner.UserId else 0)
	model:SetAttribute("Status", plot.status)

	if #plot.members == 0 then
		model:SetAttribute("TeamName", "")
		for _, label in slot.signLabels do
			label.Text = "BASE " .. plot.id .. " — LIBRE"
		end
		slot.claimPad.Color = WorldBuilder.FreeColor
		slot.claimLabel.Text = "LIBRE\nMarche ici pour revendiquer !"
		slot.claimLabel.TextColor3 = WorldBuilder.FreeColor
	else
		local name = teamName(plot)
		model:SetAttribute("TeamName", name)
		local title = if partner then "BASE DUO : " else "BASE DE "
		for _, label in slot.signLabels do
			label.Text = string.upper(title .. name)
		end
		slot.claimPad.Color = slot.color
		slot.claimLabel.Text = if plot.status == "loading" then "Chargement de la base duo..." else name
		slot.claimLabel.TextColor3 = slot.color
	end
end
PlotService.refreshVisuals = refreshVisuals

-- Appelé chaque fois qu'un joueur change d'équipe (rejoint, quitte, base libérée).
function PlotService.onPlayerPlotChanged(callback: (player: Player) -> ())
	table.insert(plotChangedCallbacks, callback)
end

local function setPlayerPlot(player: Player, plot: Plot?)
	local previous = playerPlot[player];
	(playerPlot :: any)[player] = plot
	if previous ~= plot then
		for _, callback in plotChangedCallbacks do
			task.spawn(callback, player)
		end
	end
	if player.Parent then
		player:SetAttribute("PlotId", if plot then plot.id else 0)
	end
	if not plot then
		BaseService.clearLeaderstats(player)
	end
end

-- Chargement / déchargement d'une base ----------------------------------------------------------

local function unmountCurrent(plot: Plot)
	plot.token += 1
	if plot.base then
		BaseService.unmount(plot)
	end
	plot.base = nil
	plot.baseProfile = nil
	plot.saveKind = nil
	local duoProfile = plot.duoProfile
	plot.duoProfile = nil
	if duoProfile then
		duoProfile:EndSession() -- sauvegarde finale de la base duo
	end
end

local function mountSolo(plot: Plot)
	local host = plot.members[1]
	local profile = host and DataService.getProfile(host)
	if not profile then
		PlotService.release(plot)
		return
	end
	plot.saveKind = "solo"
	plot.base = profile.Data.soloBase
	plot.baseProfile = profile
	plot.status = "active"
	BaseService.mount(plot)
	refreshVisuals(plot)
end

local function mountDuo(plot: Plot)
	local token = plot.token
	local a, b = plot.members[1], plot.members[2]
	plot.status = "loading"
	refreshVisuals(plot)

	local profile = DataService.openDuo(a.UserId, b.UserId, function()
		return plot.token ~= token
	end)

	if plot.token ~= token then
		-- l'équipe a changé pendant le chargement
		if profile then
			profile:EndSession()
		end
		return
	end

	if not profile then
		for _, member in plot.members do
			notify(member, "Impossible de charger la base duo. Réessayez plus tard.", "error")
		end
		local partner = plot.members[2]
		if partner then
			PlotService.removeMember(plot, partner)
		end
		return
	end

	plot.duoProfile = profile
	plot.saveKind = "duo"
	plot.base = profile.Data.base
	plot.baseProfile = profile
	plot.status = "active"

	profile.OnSessionEnd:Connect(function()
		-- session duo reprise par un autre serveur (très rare) : on revient en solo
		if plot.duoProfile == profile then
			plot.duoProfile = nil
			local partner = plot.members[2]
			if partner then
				notify(partner, "La base duo a été ouverte ailleurs.", "error")
				PlotService.removeMember(plot, partner)
			end
		end
	end)

	BaseService.mount(plot)
	refreshVisuals(plot)
	local isNew = profile.Data.base.totalEarned == 0
	for _, member in plot.members do
		notify(
			member,
			if isNew then "Nouvelle base duo ! L'argent est partagé (+20 % de revenus)." else "Base duo chargée. Bon retour !",
			"success"
		)
	end
end

-- API publique ----------------------------------------------------------------------------------

function PlotService.init(slots: { WorldBuilder.PlotSlot }, deps: { BaseService: any, notify: any })
	BaseService = deps.BaseService
	notify = deps.notify

	for _, slot in slots do
		local plot: Plot = {
			id = slot.id,
			slot = slot,
			members = {},
			status = "free",
			token = 0,
			multiplier = 1,
			incomePerSec = 0,
			busy = false,
		}
		table.insert(plots, plot)
		slot.model:SetAttribute("PlotColor", slot.color) -- couleur d'équipe (classement des événements)
		refreshVisuals(plot)

		slot.claimPad.Touched:Connect(function(hit)
			local character = hit:FindFirstAncestorOfClass("Model")
			local player = character and Players:GetPlayerFromCharacter(character)
			if player then
				PlotService.claim(player, plot)
			end
		end)
	end

	Net.get("InviteSend").OnServerEvent:Connect(PlotService.onInviteSend)
	Net.get("InviteRespond").OnServerEvent:Connect(PlotService.onInviteRespond)
	Net.get("TeamLeave").OnServerEvent:Connect(function(player)
		if RateLimiter.allow(player, "TeamLeave", 2) then
			PlotService.leave(player)
		end
	end)
	Net.get("TeamKick").OnServerEvent:Connect(function(player)
		if RateLimiter.allow(player, "TeamKick", 2) then
			PlotService.kickPartner(player)
		end
	end)

	-- expiration des invitations
	task.spawn(function()
		while true do
			task.wait(1)
			local now = os.clock()
			for target, invite in invites do
				if now > invite.expires then
					invites[target] = nil
				end
			end
		end
	end)
end

function PlotService.getPlots(): { Plot }
	return plots
end

function PlotService.getPlot(player: Player): Plot?
	return playerPlot[player]
end

function PlotService.isMember(plot: Plot, player: Player): boolean
	return table.find(plot.members, player) ~= nil
end

function PlotService.claim(player: Player, plot: Plot)
	if plot.status ~= "free" or #plot.members > 0 then
		return
	end
	if playerPlot[player] or not DataService.isLoaded(player) then
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return
	end
	plot.members = { player }
	setPlayerPlot(player, plot)
	mountSolo(plot)
	notify(player, "Base " .. plot.id .. " revendiquée ! Marche sur les boutons verts pour construire.", "success")
end

-- Libère complètement une base (plus aucun membre).
function PlotService.release(plot: Plot)
	unmountCurrent(plot)
	for _, member in plot.members do
		setPlayerPlot(member, nil)
	end
	plot.members = {}
	plot.status = "free"
	refreshVisuals(plot)
end

-- Retire un membre. S'il en reste un, il récupère sa base solo sur ce terrain.
function PlotService.removeMember(plot: Plot, player: Player)
	if not PlotService.isMember(plot, player) then
		return
	end
	if #plot.members <= 1 then
		PlotService.release(plot)
		return
	end
	unmountCurrent(plot)
	table.remove(plot.members, table.find(plot.members, player) :: number)
	setPlayerPlot(player, nil)
	mountSolo(plot)
	local remaining = plot.members[1]
	if remaining then
		notify(remaining, player.DisplayName .. " a quitté l'équipe. Ta base solo est rechargée.", "info")
	end
end

function PlotService.addPartner(plot: Plot, partner: Player)
	if #plot.members ~= 1 or plot.status ~= "active" then
		return false
	end
	local previous = playerPlot[partner]
	if previous then
		if #previous.members > 1 then
			return false
		end
		PlotService.release(previous) -- sa base solo reste sauvegardée
	end
	unmountCurrent(plot)
	table.insert(plot.members, partner)
	setPlayerPlot(partner, plot)
	PlotService.teleportToPlot(partner, plot)
	task.spawn(mountDuo, plot)
	return true
end

function PlotService.leave(player: Player)
	local plot = playerPlot[player]
	if not plot then
		return
	end
	PlotService.removeMember(plot, player)
	PlotService.teleportToHub(player)
	notify(player, "Tu as quitté la base. Revendique une base libre ou rejoins un ami.", "info")
end

function PlotService.kickPartner(player: Player)
	local plot = playerPlot[player]
	if not plot or plot.members[1] ~= player then
		return
	end
	local partner = plot.members[2]
	if not partner then
		return
	end
	PlotService.removeMember(plot, partner)
	PlotService.teleportToHub(partner)
	notify(partner, player.DisplayName .. " t'a retiré de son équipe.", "info")
end

-- Invitations --------------------------------------------------------------------------------------

function PlotService.onInviteSend(player: Player, targetUserId: unknown)
	if not RateLimiter.allow(player, "InviteSend", 2) then
		return
	end
	if typeof(targetUserId) ~= "number" then
		return
	end
	local target = Players:GetPlayerByUserId(targetUserId)
	if not target or target == player then
		return
	end
	local tutorialStep = target:GetAttribute("TutorialStep")
	if typeof(tutorialStep) == "string" and tutorialStep ~= "" then
		notify(player, target.DisplayName .. " termine son tutoriel : invite-le dans quelques minutes !", "info")
		return
	end
	local plot = playerPlot[player]
	if not plot or plot.status ~= "active" then
		notify(player, "Revendique d'abord une base pour inviter un ami.", "error")
		return
	end
	if #plot.members >= Config.TeamSize then
		notify(player, "Ton équipe est déjà complète.", "error")
		return
	end
	local targetPlot = playerPlot[target]
	if targetPlot and #targetPlot.members >= Config.TeamSize then
		notify(player, target.DisplayName .. " est déjà en duo.", "error")
		return
	end
	if not DataService.isLoaded(target) then
		return
	end
	invites[target] = { from = player, expires = os.clock() + Config.InviteTimeout }
	Net.get("InviteReceived"):FireClient(target, player.UserId, player.DisplayName)
	notify(player, "Invitation envoyée à " .. target.DisplayName .. ".", "info")
end

function PlotService.onInviteRespond(player: Player, fromUserId: unknown, accepted: unknown)
	if not RateLimiter.allow(player, "InviteRespond", 1) then
		return
	end
	if typeof(fromUserId) ~= "number" or typeof(accepted) ~= "boolean" then
		return
	end
	local invite = invites[player]
	if not invite or invite.from.UserId ~= fromUserId or os.clock() > invite.expires then
		notify(player, "Cette invitation a expiré.", "error")
		return
	end
	invites[player] = nil
	local inviter = invite.from
	if inviter.Parent ~= Players then
		return
	end
	if not accepted then
		notify(inviter, player.DisplayName .. " a refusé ton invitation.", "info")
		return
	end
	local plot = playerPlot[inviter]
	if not plot or #plot.members ~= 1 or plot.members[1] ~= inviter then
		notify(player, "Cette équipe n'est plus disponible.", "error")
		return
	end
	if not PlotService.addPartner(plot, player) then
		notify(player, "Impossible de rejoindre cette équipe.", "error")
	end
end

-- Départ d'un joueur ----------------------------------------------------------------------------------

function PlotService.onPlayerRemoving(player: Player)
	invites[player] = nil
	for target, invite in invites do
		if invite.from == player then
			invites[target] = nil
		end
	end
	local plot = playerPlot[player]
	if plot then
		PlotService.removeMember(plot, player)
	end
	playerPlot[player] = nil
end

return PlotService
