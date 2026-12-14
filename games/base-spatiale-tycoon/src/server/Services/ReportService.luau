--[[
	ReportService — rapports de bugs et suggestions des joueurs.

	Client -> serveur :
	  SubmitReport (kind, text, device) : envoie un rapport (vérifié, limité en fréquence).
	  ReportAdmin  (action, id?)       : réservé aux administrateurs : "list" ou "delete".
	Serveur -> client :
	  ReportList   (rapports, total)   : la liste demandée par un administrateur.

	Administrateurs : le créateur du jeu (ou le propriétaire du groupe), les comptes de
	Config.AdminUserIds, et tout le monde quand on teste dans Studio. Attribut joueur : IsAdmin.
	Les textes sont filtrés par Roblox avant d'être affichés en jeu ; le texte brut se lit dans Studio.
]]

local GroupService = game:GetService("GroupService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Reports = require(Shared.Reports)

local RateLimiter = require(script.Parent.RateLimiter)
local ReportStore = require(script.Parent.ReportStore)

local ReportService = {}

local notify: (Player, string, string?) -> () = function() end
local PlotService: any = nil
local sent: { [Player]: number } = {}
local admins: { [Player]: boolean } = {}

-- Remplaçable dans les tests.
ReportService.store = ReportStore

function ReportService.isAdmin(player: Player): boolean
	return admins[player] == true
end

local function checkAdmin(player: Player): boolean
	if table.find(Config.AdminUserIds, player.UserId) or RunService:IsStudio() then
		return true
	end
	if game.CreatorType == Enum.CreatorType.User then
		return player.UserId == game.CreatorId
	end
	-- jeu d'un groupe : le propriétaire du groupe
	local ok, info = pcall(function()
		return GroupService:GetGroupInfoAsync(game.CreatorId)
	end)
	return ok and type(info) == "table" and type(info.Owner) == "table" and info.Owner.Id == player.UserId
end

local function filter(text: string, player: Player): string?
	local ok, result = pcall(function()
		local filtered = TextService:FilterStringAsync(text, player.UserId, Enum.TextFilterContext.PublicChat)
		return filtered:GetNonChatStringForBroadcastAsync()
	end)
	return if ok and type(result) == "string" then result else nil
end

function ReportService.submit(player: Player, kind: unknown, text: unknown, device: unknown)
	if not Reports.validKind(kind) then
		return
	end
	local clean = Reports.sanitize(text)
	if not clean then
		notify(player, "Message trop court : décris le problème en quelques mots (" .. Reports.minLength .. " caractères minimum).", "error")
		return
	end
	if (sent[player] or 0) >= Reports.perSession then
		notify(player, "Merci ! Tu as déjà envoyé " .. Reports.perSession .. " messages pendant cette partie.", "error")
		return
	end
	local readyAt = player:GetAttribute("ReportReadyAt")
	if typeof(readyAt) == "number" and readyAt > Workspace:GetServerTimeNow() then
		notify(player, "Attends un peu avant d'envoyer un autre message.", "error")
		return
	end
	if not RateLimiter.allow(player, "Report", 2) then
		return
	end
	sent[player] = (sent[player] or 0) + 1
	player:SetAttribute("ReportReadyAt", Workspace:GetServerTimeNow() + Reports.cooldown)

	local plot = PlotService and PlotService.getPlot(player)
	local report: Reports.Report = {
		id = HttpService:GenerateGUID(false),
		kind = kind :: string,
		text = clean,
		filtered = filter(clean, player),
		userId = player.UserId,
		name = player.Name,
		time = os.time(),
		placeVersion = game.PlaceVersion,
		device = Reports.validDevice(device),
		plotId = if plot then plot.id else nil,
		rebirths = if plot and plot.base then plot.base.rebirths else nil,
		server = string.sub(game.JobId, 1, 8),
	}
	if RunService:IsStudio() then
		print("[Rapport reçu] " .. Reports.summary(report))
	end
	if ReportService.store.add(report) then
		notify(player, "Merci ! Ton message a bien été envoyé à l'équipe du jeu.", "success")
	else
		-- l'envoi a échoué : le joueur peut réessayer tout de suite
		sent[player] -= 1
		player:SetAttribute("ReportReadyAt", 0)
		notify(player, "Envoi impossible pour l'instant, réessaie dans un moment.", "error")
	end
end

local function sendList(player: Player)
	local list = ReportService.store.list()
	if not list then
		notify(player, "Impossible de lire les rapports pour l'instant.", "error")
		return
	end
	local page = {}
	for index, report in list do
		if index > Reports.adminPageSize then
			break
		end
		table.insert(page, {
			id = report.id,
			kind = report.kind,
			-- en jeu, seul le texte filtré est affiché (le texte brut se lit dans Studio)
			text = report.filtered or "(texte à lire dans Studio : ReportStore.print())",
			name = report.name,
			userId = report.userId,
			time = report.time,
			placeVersion = report.placeVersion,
			device = report.device,
			plotId = report.plotId,
		})
	end
	Net.get("ReportList"):FireClient(player, page, #list)
end

function ReportService.admin(player: Player, action: unknown, id: unknown)
	if not ReportService.isAdmin(player) or not RateLimiter.allow(player, "ReportAdmin", 1) then
		return
	end
	if action == "delete" and type(id) == "string" and #id <= 64 then
		if not ReportService.store.remove(id) then
			notify(player, "Suppression impossible pour l'instant.", "error")
		end
		sendList(player)
	elseif action == "list" then
		sendList(player)
	end
end

function ReportService.onPlayerAdded(player: Player)
	local admin = checkAdmin(player)
	admins[player] = admin or nil
	player:SetAttribute("IsAdmin", admin)
end

function ReportService.init(deps: { PlotService: any, notify: any })
	notify = deps.notify
	PlotService = deps.PlotService
	Net.get("SubmitReport").OnServerEvent:Connect(function(player, kind, text, device)
		ReportService.submit(player, kind, text, device)
	end)
	Net.get("ReportAdmin").OnServerEvent:Connect(function(player, action, id)
		ReportService.admin(player, action, id)
	end)
	Players.PlayerAdded:Connect(ReportService.onPlayerAdded)
	for _, player in Players:GetPlayers() do
		task.spawn(ReportService.onPlayerAdded, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		sent[player] = nil
		admins[player] = nil
	end)
end

return ReportService
