--[[
	RewardService — récompenses de fidélité (voir shared/Rewards.luau).

	  - Connexion quotidienne (calendrier de 7 jours) et cadeaux de temps de jeu : le joueur les
	    réclame dans le menu 🎁 Récompenses (remote ClaimReward "daily" | "playtime").
	  - Parrainage : un joueur qui rejoint via l'invitation d'un ami (JoinData.ReferredByPlayerId)
	    reçoit un cadeau de bienvenue, et le parrain une récompense (une fois par ami) + des paliers.
	    Si le parrain n'est pas sur ce serveur, l'invitation est notée dans un DataStore et
	    récompensée à sa prochaine connexion.
	  - Jouer entre amis : +10 % de revenus par ami présent sur le serveur (hors coéquipier, 3 max).

	Les récompenses vont à la base du joueur. Sans base, celles du parrainage attendent dans
	`pendingRewards` (sauvegardé) ; les quotidiennes restent simplement à réclamer.

	Attributs joueur répliqués : DailyStreak, DailyLastDay, PlaytimeDay, PlaytimeSeconds,
	PlaytimeClaimed, ReferralCount, PendingRewards.
]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Format = require(Shared.Format)
local Net = require(Shared.Net)
local Research = require(Shared.Research)
local Rewards = require(Shared.Rewards)

local DataService = require(script.Parent.DataService)
local RateLimiter = require(script.Parent.RateLimiter)

local RewardService = {}

local PLAYTIME_TICK = 1
local FRIEND_REFRESH = 10
local REFERRAL_POLL = 300 -- secondes entre deux vérifications des invitations notées ailleurs
local MAX_PENDING = 20

local BaseService
local PlotService
local ResearchService
local notify: (player: Player, text: string, kind: string?) -> ()

-- File d'attente des parrainages entre serveurs (remplaçable dans les tests).
type ReferralStore = {
	push: (inviterId: number, friendId: number) -> (),
	drain: (inviterId: number) -> { number },
}

local referralDataStore: any = nil
local function dataStore(): any
	if not referralDataStore then
		referralDataStore = DataStoreService:GetDataStore(Config.DataStores.referrals)
	end
	return referralDataStore
end

RewardService.store = {
	push = function(inviterId: number, friendId: number)
		dataStore():UpdateAsync("Inviter_" .. inviterId, function(old)
			local list = if type(old) == "table" then old else {}
			if not table.find(list, friendId) and #list < 50 then
				table.insert(list, friendId)
			end
			return list
		end)
	end,
	drain = function(inviterId: number): { number }
		local key = "Inviter_" .. inviterId
		local current = dataStore():GetAsync(key)
		if type(current) ~= "table" or #current == 0 then
			return {}
		end
		local taken = {}
		dataStore():UpdateAsync(key, function(old)
			taken = if type(old) == "table" then old else {}
			return {}
		end)
		local ids = {}
		for _, id in taken do
			if type(id) == "number" then
				table.insert(ids, id)
			end
		end
		return ids
	end,
} :: ReferralStore

local function now(): number
	return os.time()
end

local function packName(id: string): string
	local pack = Research.PackById[id]
	return if pack then pack.name else id
end

function RewardService.describe(reward: Rewards.Reward): string
	return Rewards.describe(reward, packName)
end

local ready: { [Player]: boolean } = {} -- joueurs dont les données de récompenses sont prêtes (setupPlayer)

local function profileOf(player: Player): any?
	if not ready[player] then
		return nil
	end
	local profile = DataService.getProfile(player)
	return if profile and profile.Data then profile else nil
end

local function activePlot(player: Player): any?
	local plot = PlotService.getPlot(player)
	return if plot and plot.base and plot.status == "active" then plot else nil
end

-- Réplication de l'état des récompenses d'un joueur.
function RewardService.publish(player: Player)
	local profile = profileOf(player)
	if not profile then
		return
	end
	local data = profile.Data
	player:SetAttribute("DailyStreak", data.daily.streak)
	player:SetAttribute("DailyLastDay", data.daily.lastDay)
	player:SetAttribute("PlaytimeDay", data.playtime.day)
	player:SetAttribute("PlaytimeSeconds", math.floor(data.playtime.seconds))
	player:SetAttribute("PlaytimeClaimed", data.playtime.claimed)
	player:SetAttribute("ReferralCount", data.referrals.count)
	player:SetAttribute("PendingRewards", #data.pendingRewards)
end

-- Donne une récompense à la base du joueur. Renvoie false (rien n'est donné) sans base.
function RewardService.grant(player: Player, reward: Rewards.Reward, reason: string): boolean
	local plot = activePlot(player)
	if not plot then
		return false
	end
	local parts = {}
	if reward.credits and reward.credits > 0 then
		plot.base.credits += reward.credits
		table.insert(parts, "+" .. Format.credits(reward.credits))
	end
	if reward.minutes then
		local amount = Rewards.creditAmount(reward, plot.incomePerSec or 0)
		plot.base.credits += amount
		table.insert(parts, "+" .. Format.credits(amount))
	end
	if reward.boost then
		BaseService.addBoost(plot, reward.boost)
		table.insert(parts, "Surcharge x2 " .. math.floor(reward.boost / 60) .. " min")
	end
	if reward.title then
		local profile = profileOf(player)
		local title = Rewards.Titles[reward.title]
		if profile and title then
			-- on garde le meilleur titre (le dernier palier atteint)
			profile.Data.referrals.title = reward.title
			table.insert(parts, "titre « " .. title.text .. " »")
		end
	end
	BaseService.refreshStats(plot)
	notify(player, "🎁 " .. reason .. " : " .. (if #parts > 0 then table.concat(parts, ", ") else "paquet offert") .. " !", "success")
	if reward.pack then
		ResearchService.grantPack(plot, player, reward.pack) -- annonce le scientifique lui-même
	end
	local kind = if reward.scientist then Research.ScientistById[reward.scientist] else nil
	if kind then
		ResearchService.recruit(plot, player, kind, 0) -- annonce le scientifique lui-même
	end
	Net.get("Effect"):FireClient(player, "reward", reason, RewardService.describe(reward))
	return true
end

-- Ajoute une récompense en attente (donnée dès que le joueur a une base).
function RewardService.addPending(player: Player, reward: Rewards.Reward, reason: string)
	local profile = profileOf(player)
	if not profile then
		return
	end
	local pending = profile.Data.pendingRewards
	if #pending < MAX_PENDING then
		table.insert(pending, { reward = reward, reason = reason })
	end
	RewardService.publish(player)
end

local function flushPending(player: Player)
	local profile = profileOf(player)
	if not profile or #profile.Data.pendingRewards == 0 or not activePlot(player) then
		return
	end
	local pending = profile.Data.pendingRewards
	profile.Data.pendingRewards = {}
	for _, entry in pending do
		if type(entry) == "table" and type(entry.reward) == "table" then
			RewardService.grant(player, entry.reward, if type(entry.reason) == "string" then entry.reason else "Récompense")
		end
	end
	RewardService.publish(player)
end
RewardService.flushPending = flushPending

-- Réclamations ------------------------------------------------------------------------------------------

function RewardService.claim(player: Player, kind: unknown)
	local profile = profileOf(player)
	if not profile or (kind ~= "daily" and kind ~= "playtime") then
		return
	end
	if not activePlot(player) then
		notify(player, "Revendique d'abord une base : les récompenses vont dans ta base.", "error")
		return
	end
	local data = profile.Data
	local time = now()
	if kind == "daily" then
		local reward, streak = Rewards.claimDaily(data.daily, time)
		if not reward then
			notify(player, "Tu as déjà récupéré ta récompense du jour. Reviens demain !", "info")
			return
		end
		RewardService.grant(player, reward, "Connexion jour " .. (((streak - 1) % #Rewards.Daily) + 1) .. " (série de " .. streak .. " j)")
	else
		local reward = Rewards.claimPlaytime(data.playtime, time)
		if not reward then
			notify(player, "Ce cadeau n'est pas encore prêt : continue de jouer !", "info")
			return
		end
		RewardService.grant(player, reward, "Cadeau de temps de jeu")
	end
	RewardService.publish(player)
end

-- Parrainage ---------------------------------------------------------------------------------------------

-- Le parrain `inviter` (présent sur ce serveur) est récompensé pour l'ami `friendId`.
function RewardService.creditInviter(inviter: Player, friendId: number, friendName: string?)
	local profile = profileOf(inviter)
	if not profile then
		return
	end
	local earned = Rewards.addReferral(profile.Data.referrals, friendId)
	if #earned == 0 then
		return
	end
	local count = profile.Data.referrals.count
	notify(inviter, "🎉 " .. (friendName or "Un ami") .. " a rejoint le jeu grâce à toi ! (" .. count .. " ami" .. (if count > 1 then "s" else "") .. " invité" .. (if count > 1 then "s" else "") .. ")", "success")
	for index, reward in earned do
		local reason = if index == 1 then "Parrainage" else "Palier de parrainage (" .. count .. " amis)"
		if not RewardService.grant(inviter, reward, reason) then
			RewardService.addPending(inviter, reward, reason)
		end
	end
	RewardService.publish(inviter)
end

-- À l'arrivée d'un joueur : a-t-il été invité ?
local function handleJoinReferral(player: Player, profile: any)
	local ok, joinData = pcall(function()
		return player:GetJoinData()
	end)
	local referrer = ok and type(joinData) == "table" and joinData.ReferredByPlayerId or 0
	if type(referrer) ~= "number" or referrer <= 0 or referrer == player.UserId then
		return
	end
	local referrals = profile.Data.referrals
	if not referrals.welcomed then
		referrals.welcomed = true
		RewardService.addPending(player, Rewards.Referral.welcome, "Bienvenue de la part de ton ami")
		notify(player, "👋 Bienvenue ! Ton ami t'a invité : un cadeau t'attend dès que tu as une base.", "success")
	end
	local inviter = Players:GetPlayerByUserId(referrer)
	if inviter and profileOf(inviter) then
		RewardService.creditInviter(inviter, player.UserId, player.DisplayName)
	else
		local pushed, err = pcall(RewardService.store.push, referrer, player.UserId)
		if not pushed then
			warn("[RewardService] parrainage non enregistré : " .. tostring(err))
		end
	end
end

-- Invitations notées pendant l'absence du parrain (ou sur un autre serveur).
local function pollReferrals(player: Player)
	local ok, ids = pcall(RewardService.store.drain, player.UserId)
	if not ok then
		warn("[RewardService] lecture des parrainages impossible : " .. tostring(ids))
		return
	end
	for _, id in ids do
		if player.Parent ~= Players then
			return
		end
		RewardService.creditInviter(player, id, nil)
	end
end

-- Jouer entre amis -----------------------------------------------------------------------------------

local friendCache: { [string]: boolean } = {}

local function areFriends(a: Player, b: Player): boolean
	local low, high = math.min(a.UserId, b.UserId), math.max(a.UserId, b.UserId)
	local key = low .. ":" .. high
	local cached = friendCache[key]
	if cached ~= nil then
		return cached
	end
	local ok, result = pcall(function()
		return a:IsFriendsWithAsync(b.UserId)
	end)
	local friends = ok and result == true
	if ok then
		friendCache[key] = friends
	end
	return friends
end

-- Nombre d'amis (hors équipe) présents sur le serveur pour une base.
function RewardService.countFriends(plot: any): number
	local count = 0
	for _, other in Players:GetPlayers() do
		if table.find(plot.members, other) then
			continue
		end
		for _, member in plot.members do
			if areFriends(member, other) then
				count += 1
				break
			end
		end
	end
	return count
end

function RewardService.refreshFriends()
	for _, plot in PlotService.getPlots() do
		local count = if plot.base and plot.status == "active" then RewardService.countFriends(plot) else 0
		if (plot.friends or 0) ~= count then
			local before = plot.friends or 0
			plot.friends = count
			if plot.base then
				BaseService.refreshStats(plot)
			end
			if count > before then
				local bonus = math.floor((Rewards.friendMultiplier(count) - 1) * 100 + 0.5)
				for _, member in plot.members do
					notify(member, "👥 Bonus entre amis : +" .. bonus .. " % de revenus (" .. count .. " ami" .. (if count > 1 then "s" else "") .. " sur le serveur) !", "success")
				end
			end
		end
	end
end

-- Cycle de vie ---------------------------------------------------------------------------------------

-- À appeler une fois la sauvegarde du joueur chargée.
function RewardService.setupPlayer(player: Player, profile: any)
	local data = profile.Data
	data.daily = Rewards.sanitizeDaily(data.daily)
	data.playtime = Rewards.sanitizePlaytime(data.playtime)
	data.referrals = Rewards.sanitizeReferral(data.referrals)
	if type(data.pendingRewards) ~= "table" then
		data.pendingRewards = {}
	end
	ready[player] = true
	Rewards.addPlaytime(data.playtime, now(), 0)
	RewardService.publish(player)
	handleJoinReferral(player, profile)
	task.spawn(pollReferrals, player)
	if (Rewards.dailyStatus(data.daily, now())) then
		notify(player, "🎁 Ta récompense de connexion du jour t'attend dans le menu Récompenses !", "success")
	end
end

-- Titre permanent de parrainage (pour TitleService).
function RewardService.titleOf(player: Player): (string?, Color3?)
	local profile = profileOf(player)
	local id = profile and profile.Data.referrals and profile.Data.referrals.title
	local title = id and Rewards.Titles[id]
	if not title then
		return nil, nil
	end
	return title.text, Color3.fromRGB(title.color[1], title.color[2], title.color[3])
end

-- Une seconde de jeu pour tout le monde (et les récompenses en attente quand une base est prête).
function RewardService.tick(dt: number)
	local time = now()
	for _, player in Players:GetPlayers() do
		local profile = profileOf(player)
		if profile then
			local playtime = profile.Data.playtime
			local before = playtime.day
			Rewards.addPlaytime(playtime, time, dt)
			player:SetAttribute("PlaytimeSeconds", math.floor(playtime.seconds))
			if playtime.day ~= before then
				RewardService.publish(player)
			end
			flushPending(player)
		end
	end
end

function RewardService.init(deps: { BaseService: any, PlotService: any, ResearchService: any, notify: any })
	BaseService = deps.BaseService
	PlotService = deps.PlotService
	ResearchService = deps.ResearchService
	notify = deps.notify

	Net.get("ClaimReward").OnServerEvent:Connect(function(player, kind)
		if RateLimiter.allow(player, "ClaimReward", 0.5) then
			RewardService.claim(player, kind)
		end
	end)
	PlotService.onPlayerPlotChanged(function()
		task.defer(RewardService.refreshFriends)
	end)
	Players.PlayerRemoving:Connect(function(player)
		ready[player] = nil
		for key in friendCache do
			local a, b = string.match(key, "^(%d+):(%d+)$")
			if tonumber(a) == player.UserId or tonumber(b) == player.UserId then
				friendCache[key] = nil
			end
		end
		task.defer(RewardService.refreshFriends)
	end)

	task.spawn(function()
		while true do
			task.wait(PLAYTIME_TICK)
			local ok, err = pcall(RewardService.tick, PLAYTIME_TICK)
			if not ok then
				warn("[RewardService] " .. tostring(err))
			end
		end
	end)
	task.spawn(function()
		local sinceReferrals = 0
		while true do
			task.wait(FRIEND_REFRESH)
			local ok, err = pcall(RewardService.refreshFriends)
			if not ok then
				warn("[RewardService] amis : " .. tostring(err))
			end
			sinceReferrals += FRIEND_REFRESH
			if sinceReferrals >= REFERRAL_POLL then
				sinceReferrals = 0
				for _, player in Players:GetPlayers() do
					if profileOf(player) then
						task.spawn(pollReferrals, player)
					end
				end
			end
		end
	end)
end

return RewardService
