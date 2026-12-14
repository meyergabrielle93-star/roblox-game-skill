--[[
	SeasonService — passe de saison (voir shared/Season.luau).

	  - Étoiles de saison : 2 par minute de jeu, et les défis quotidiens / hebdomadaires,
	    qui avancent tout seuls avec les actions du joueur (DataService.onStat) et donnent
	    leurs étoiles dès qu'ils sont terminés.
	  - Paliers : récompenses gratuites pour tous, premium avec le passe (Robux).
	    Le joueur les récupère dans le menu 🎄 Saison (« Tout récupérer »).
	  - Calendrier des 12 jours de Noël : un cadeau par jour, à récupérer le jour même.
	  - Achats : passe premium, passe offert à un ami (même s'il quitte le serveur : il le
	    reçoit à sa prochaine connexion), +5 paliers.
	  - Objets de saison (permanents) : thème de base, skins d'armure et de jet pack, traînée,
	    titres. Le joueur choisit ce qu'il porte (remote SeasonAction "equip").

	Attributs joueur répliqués :
	  SeasonStars, SeasonPremium, SeasonClaimed ("f1,f2,p1"), SeasonQuests (JSON),
	  SeasonCalendar ("1,2"), Cosmetic_<id> (objets possédés), Equip_<emplacement>.
	Attribut de Workspace : Season ("noel2026" pendant la saison, "" sinon) pour l'ambiance de Noël.
]]

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Format = require(Shared.Format)
local Monetization = require(Shared.Monetization)
local Net = require(Shared.Net)
local Research = require(Shared.Research)
local Rewards = require(Shared.Rewards)
local Season = require(Shared.Season)

local DataService = require(script.Parent.DataService)
local RateLimiter = require(script.Parent.RateLimiter)
local SeasonDecor = require(script.Parent.SeasonDecor)

local SeasonService = {}

local TICK = 1
local PUBLISH_EVERY = 15 -- secondes entre deux publications « de routine » (temps de jeu)
local SCIENTIST_REFUND = { minutes = 10, minimum = 2000 } -- labo plein de scientifiques plus rapides

local PlotService
local BaseService
local ResearchService
local GearService
local PlayerService
local ThemeService
local TitleService
local notify: (player: Player, text: string, kind: string?) -> ()

-- Horloge (remplaçable dans les tests).
SeasonService.now = function(): number
	return os.time()
end

-- File d'attente des passes offerts à un joueur absent (remplaçable dans les tests).
type GiftStore = {
	push: (userId: number, fromName: string) -> (),
	drain: (userId: number) -> { string },
}

local giftDataStore: any = nil
local function dataStore(): any
	if not giftDataStore then
		giftDataStore = DataStoreService:GetDataStore(Config.DataStores.seasonGifts)
	end
	return giftDataStore
end

SeasonService.store = {
	push = function(userId: number, fromName: string)
		dataStore():UpdateAsync("Gift_" .. userId, function(old)
			local list = if type(old) == "table" then old else {}
			if #list < 20 then
				table.insert(list, fromName)
			end
			return list
		end)
	end,
	drain = function(userId: number): { string }
		local key = "Gift_" .. userId
		local current = dataStore():GetAsync(key)
		if type(current) ~= "table" or #current == 0 then
			return {}
		end
		local taken = {}
		dataStore():UpdateAsync(key, function(old)
			taken = if type(old) == "table" then old else {}
			return {}
		end)
		local names = {}
		for _, name in taken do
			if type(name) == "string" then
				table.insert(names, name)
			end
		end
		return names
	end,
} :: GiftStore

local ready: { [Player]: boolean } = {}
local giftTargets: { [Player]: number } = {} -- acheteur -> UserId de l'ami à qui il offre le passe
local lastPublish: { [Player]: number } = {}

local function profileOf(player: Player): any?
	if not ready[player] then
		return nil
	end
	local profile = DataService.getProfile(player)
	return if profile and profile.Data then profile else nil
end

local function seasonOf(player: Player): Season.Data?
	local profile = profileOf(player)
	return profile and profile.Data.season
end

local function activePlot(player: Player): any?
	local plot = PlotService.getPlot(player)
	return if plot and plot.base and plot.status == "active" then plot else nil
end

local function packName(id: string): string
	local pack = Research.PackById[id]
	return if pack then pack.name else id
end

local function scientistName(id: string): string
	local kind = Research.ScientistById[id]
	return if kind then kind.name else id
end

function SeasonService.describe(reward: Season.Reward): string
	return Season.describe(reward, packName, scientistName)
end

function SeasonService.isReady(player: Player): boolean
	return profileOf(player) ~= nil
end

-- Réplication ------------------------------------------------------------------------------------------

local function questsJson(data: Season.Data): string
	local function list(state: Season.QuestState)
		local out = {}
		for _, id in state.ids do
			local quest = Season.QuestById[id]
			if quest then
				table.insert(out, {
					id = id,
					text = Season.questText(quest),
					progress = math.floor(state.progress[id] or 0),
					target = quest.target,
					stars = quest.stars,
					done = state.done[id] == true,
				})
			end
		end
		return out
	end
	return HttpService:JSONEncode({ daily = list(data.daily), weekly = list(data.weekly) })
end

function SeasonService.publish(player: Player)
	local profile = profileOf(player)
	if not profile then
		return
	end
	local data: Season.Data = profile.Data.season
	player:SetAttribute("SeasonStars", math.floor(data.stars))
	player:SetAttribute("SeasonPremium", data.premium)
	player:SetAttribute("SeasonIntroSeen", data.introSeen)
	local claimed = {}
	for key in data.claimedFree do
		table.insert(claimed, "f" .. key)
	end
	for key in data.claimedPremium do
		table.insert(claimed, "p" .. key)
	end
	table.sort(claimed)
	player:SetAttribute("SeasonClaimed", table.concat(claimed, ","))
	player:SetAttribute("SeasonQuests", questsJson(data))
	local days = {}
	for key in data.calendar do
		table.insert(days, key)
	end
	table.sort(days)
	player:SetAttribute("SeasonCalendar", table.concat(days, ","))
	local wardrobe: Season.Wardrobe = profile.Data.wardrobe
	for id in Season.Cosmetics do
		player:SetAttribute("Cosmetic_" .. id, wardrobe.owned[id] == true)
	end
	for _, slot in Season.Slots do
		player:SetAttribute("Equip_" .. slot, wardrobe.equipped[slot] or "")
	end
	lastPublish[player] = SeasonService.now()
end

-- Objets de saison ---------------------------------------------------------------------------------------

-- Applique les objets portés (skins, traînée, titre) au personnage.
function SeasonService.applyWardrobe(player: Player)
	if GearService then
		GearService.syncPlayer(player)
	end
	if PlayerService then
		PlayerService.applyCosmetics(player)
	end
	if TitleService then
		TitleService.refresh(player)
	end
end

-- Donne un objet de saison (et le porte tout de suite). Le thème est appliqué à la base du joueur.
function SeasonService.own(player: Player, cosmeticId: string)
	local profile = profileOf(player)
	local cosmetic = Season.Cosmetics[cosmeticId]
	if not profile or not cosmetic then
		return
	end
	local wardrobe: Season.Wardrobe = profile.Data.wardrobe
	wardrobe.owned[cosmeticId] = true
	if cosmetic.kind ~= "theme" then
		wardrobe.equipped[cosmetic.kind] = cosmeticId
	end
	SeasonService.publish(player)
	SeasonService.applyWardrobe(player)
	if cosmetic.kind == "theme" and cosmetic.theme and ThemeService and activePlot(player) then
		ThemeService.choose(player, cosmetic.theme)
	end
end

-- Porter (id) ou retirer ("") un objet dans un emplacement.
function SeasonService.equip(player: Player, slot: unknown, cosmeticId: unknown)
	local profile = profileOf(player)
	if not profile or typeof(slot) ~= "string" or typeof(cosmeticId) ~= "string" or not table.find(Season.Slots, slot) then
		return
	end
	local wardrobe: Season.Wardrobe = profile.Data.wardrobe
	if cosmeticId == "" then
		wardrobe.equipped[slot] = nil
	else
		local cosmetic = Season.Cosmetics[cosmeticId]
		if not cosmetic or cosmetic.kind ~= slot or not wardrobe.owned[cosmeticId] then
			return
		end
		wardrobe.equipped[slot] = cosmeticId
	end
	SeasonService.publish(player)
	SeasonService.applyWardrobe(player)
end

-- Titre de saison porté (fournisseur de TitleService).
function SeasonService.titleOf(player: Player): (string?, Color3?)
	local profile = profileOf(player)
	local id = profile and profile.Data.wardrobe.equipped.title
	local cosmetic = id and Season.Cosmetics[id]
	if not cosmetic or not cosmetic.text then
		return nil, nil
	end
	local color = cosmetic.color or { 255, 255, 255 }
	return cosmetic.text, Color3.fromRGB(color[1], color[2], color[3])
end

-- Étoiles et défis ---------------------------------------------------------------------------------------

local function effect(player: Player, kind: string, ...)
	Net.get("Effect"):FireClient(player, kind, ...)
end

-- Ajoute des étoiles et annonce les paliers atteints.
function SeasonService.addStars(player: Player, amount: number, silent: boolean?)
	local data = seasonOf(player)
	if not data or amount <= 0 then
		return
	end
	local reached = Season.addStars(data, amount)
	for _, tier in reached do
		local free = Season.rewardAt("free", tier)
		local text = "🎄 Palier " .. tier .. " atteint !"
		if free then
			text ..= " Récompense : " .. SeasonService.describe(free) .. " (menu 🎄 Saison)."
		end
		notify(player, text, "success")
	end
	if #reached > 0 then
		effect(player, "seasonTier", reached[#reached])
	end
	if not silent or #reached > 0 then
		SeasonService.publish(player)
	end
end

-- Une action du joueur fait avancer ses défis (achats, pillages, éliminations, minutes de jeu...).
function SeasonService.progress(player: Player, stat: string, amount: number?)
	local data = seasonOf(player)
	local time = SeasonService.now()
	if not data or not Season.isActive(time) then
		return
	end
	Season.refreshQuests(data, time, player.UserId)
	local completed = Season.progress(data, stat, amount or 1)
	local stars = 0
	for _, quest in completed do
		stars += quest.stars
		notify(player, "✅ Défi réussi : « " .. Season.questText(quest) .. " » · +" .. quest.stars .. " ⭐", "success")
	end
	if stars > 0 then
		SeasonService.addStars(player, stars)
	elseif stat ~= "minutes" then
		SeasonService.publish(player) -- progression visible tout de suite
	end
end

-- Récompenses --------------------------------------------------------------------------------------------

-- Donne une récompense de saison. Renvoie false (rien n'est donné) si elle a besoin d'une base absente.
function SeasonService.grant(player: Player, reward: Season.Reward, reason: string): boolean
	local plot = activePlot(player)
	if Season.needsBase(reward) and not plot then
		return false
	end
	local parts = {}
	if reward.minutes and plot then
		local amount = Rewards.creditAmount(reward :: any, plot.incomePerSec or 0)
		plot.base.credits += amount
		table.insert(parts, "+" .. Format.credits(amount))
	end
	if reward.boost and plot then
		BaseService.addBoost(plot, reward.boost)
		table.insert(parts, "Surcharge x2 " .. math.floor(reward.boost / 60) .. " min")
	end
	if reward.cosmetic and Season.Cosmetics[reward.cosmetic] then
		SeasonService.own(player, reward.cosmetic)
		table.insert(parts, Season.Cosmetics[reward.cosmetic].name)
	end
	if plot then
		BaseService.refreshStats(plot)
	end
	if #parts > 0 then
		notify(player, "🎄 " .. reason .. " : " .. table.concat(parts, ", ") .. " !", "success")
	end
	if reward.pack and plot then
		ResearchService.grantPack(plot, player, reward.pack) -- annonce le scientifique lui-même
	end
	if reward.scientist and plot then
		local kind = Research.ScientistById[reward.scientist]
		if kind then
			ResearchService.recruit(plot, player, kind, Rewards.creditAmount(SCIENTIST_REFUND, plot.incomePerSec or 0))
		end
	end
	if reward.stars then
		SeasonService.addStars(player, reward.stars)
	end
	effect(player, "reward", reason, SeasonService.describe(reward))
	return true
end

-- Récupère toutes les récompenses de paliers disponibles (dans l'ordre).
function SeasonService.claimAll(player: Player)
	local data = seasonOf(player)
	if not data then
		return
	end
	if not Season.canClaim(SeasonService.now()) then
		notify(player, "La saison est terminée : ses récompenses ne sont plus disponibles.", "error")
		return
	end
	local list = Season.claimable(data)
	if #list == 0 then
		notify(player, "Rien à récupérer pour l'instant : gagne des ⭐ avec les défis !", "info")
		return
	end
	local blocked = false
	for _, entry in list do
		local reward = Season.rewardAt(entry.track, entry.tier)
		if reward then
			local label = "Palier " .. entry.tier .. (if entry.track == "premium" then " premium" else "")
			if SeasonService.grant(player, reward, label) then
				Season.markClaimed(data, entry.track, entry.tier)
			else
				blocked = true
			end
		end
	end
	if blocked then
		notify(player, "Certaines récompenses vont à ta base : revendique-en une pour les récupérer.", "info")
	end
	SeasonService.publish(player)
end

-- Cadeau du jour du calendrier des 12 jours de Noël.
function SeasonService.claimCalendar(player: Player)
	local data = seasonOf(player)
	if not data then
		return
	end
	local day = Season.calendarDay(SeasonService.now())
	if not day then
		notify(player, "Le calendrier des 12 jours de Noël va du 24 décembre au 4 janvier.", "info")
		return
	end
	if data.calendar[tostring(day)] then
		notify(player, "Tu as déjà ouvert le cadeau d'aujourd'hui : reviens demain !", "info")
		return
	end
	local reward = Season.Calendar.rewards[day]
	if not SeasonService.grant(player, reward, "Jour " .. day .. " des 12 jours de Noël") then
		notify(player, "Revendique d'abord une base pour ouvrir le cadeau du jour.", "error")
		return
	end
	data.calendar[tostring(day)] = true
	SeasonService.publish(player)
end

-- Passe premium --------------------------------------------------------------------------------------------

local function tierSkipStars(): number
	return Season.Current.tierSkip * Season.Current.starsPerTier
end

-- Donne le passe premium. Déjà premium : +5 paliers à la place. `from` : nom de celui qui l'offre.
function SeasonService.givePremium(player: Player, from: string?)
	local data = seasonOf(player)
	if not data then
		return false
	end
	if data.premium then
		SeasonService.addStars(player, tierSkipStars())
		notify(player, "🎁 " .. (if from then from .. " t'a offert" else "Tu as reçu") .. " un passe de saison, mais tu l'avais déjà : +" .. Season.Current.tierSkip .. " paliers à la place !", "success")
		return true
	end
	data.premium = true
	SeasonService.publish(player)
	effect(player, "seasonPremium", from or "")
	notify(player, if from
		then "🎁 " .. from .. " t'a offert le passe de saison premium ! Récupère tes récompenses dans le menu 🎄 Saison."
		else "⭐ Passe de saison premium activé ! Récupère tes récompenses dans le menu 🎄 Saison.", "success")
	return true
end

-- Le joueur choisit l'ami à qui il va offrir le passe (avant l'achat).
function SeasonService.setGiftTarget(player: Player, userId: unknown): boolean
	if typeof(userId) ~= "number" or userId == player.UserId then
		player:SetAttribute("SeasonGiftTarget", 0)
		return false
	end
	local target = Players:GetPlayerByUserId(userId)
	local data = target and seasonOf(target)
	if not target or not data then
		notify(player, "Ce joueur n'est plus sur le serveur.", "error")
		player:SetAttribute("SeasonGiftTarget", 0)
		return false
	end
	if data.premium then
		notify(player, target.DisplayName .. " a déjà le passe de saison premium.", "info")
		player:SetAttribute("SeasonGiftTarget", 0)
		return false
	end
	giftTargets[player] = userId
	player:SetAttribute("SeasonGiftTarget", userId) -- l'interface attend cette confirmation avant l'achat
	return true
end

-- Produits développeur du passe de saison (appelé par MonetizationService.ProcessReceipt).
function SeasonService.grantProduct(product: Monetization.Product, player: Player, plot: any): boolean
	if not seasonOf(player) then
		return false -- données pas encore prêtes : Roblox représentera l'achat
	end
	if product.kind == "seasonPass" then
		return SeasonService.givePremium(player)
	elseif product.kind == "seasonGift" then
		local userId = giftTargets[player]
		giftTargets[player] = nil
		player:SetAttribute("SeasonGiftTarget", 0)
		local target = userId and Players:GetPlayerByUserId(userId)
		if target and seasonOf(target) then
			SeasonService.givePremium(target, player.DisplayName)
			notify(player, "🎁 Tu as offert le passe de saison à " .. target.DisplayName .. ". Joyeux Noël !", "success")
			return true
		elseif userId then
			-- l'ami a quitté le serveur : il le recevra à sa prochaine connexion
			local ok, err = pcall(SeasonService.store.push, userId, player.DisplayName)
			if not ok then
				warn("[SeasonService] Cadeau non enregistré : " .. tostring(err))
				return false
			end
			notify(player, "🎁 Ton ami a quitté le serveur : il recevra le passe de saison à sa prochaine connexion.", "success")
			return true
		end
		-- aucun ami choisi : le passe est pour l'acheteur lui-même
		return SeasonService.givePremium(player)
	elseif product.kind == "seasonTiers" then
		local data = seasonOf(player) :: Season.Data
		if data.stars >= Season.maxStars() then
			if not plot then
				return false
			end
			local amount = Monetization.creditPackAmount(product, plot.incomePerSec or 0)
			plot.base.credits += amount
			BaseService.refreshStats(plot)
			notify(player, "Ton passe est déjà terminé : +" .. Format.credits(amount) .. " pour ta base à la place.", "success")
			return true
		end
		SeasonService.addStars(player, tierSkipStars())
		notify(player, "⏩ +" .. Season.Current.tierSkip .. " paliers de saison !", "success")
		return true
	end
	return false
end

-- Arrivée d'un joueur ----------------------------------------------------------------------------------------

local function deliverGifts(player: Player)
	local ok, names = pcall(SeasonService.store.drain, player.UserId)
	if not ok then
		warn("[SeasonService] Lecture des cadeaux impossible : " .. tostring(names))
		return
	end
	for _, name in names do
		if player.Parent == Players then
			SeasonService.givePremium(player, name)
		end
	end
end

function SeasonService.setupPlayer(player: Player, profile: any)
	local data = profile.Data
	data.season = Season.sanitize(data.season)
	data.wardrobe = Season.sanitizeWardrobe(data.wardrobe)
	ready[player] = true
	if Season.isActive(SeasonService.now()) then
		Season.refreshQuests(data.season, SeasonService.now(), player.UserId)
	end
	SeasonService.publish(player)
	SeasonService.applyWardrobe(player)
	task.spawn(deliverGifts, player)
end

-- La cinématique d'annonce de la saison n'est montrée qu'une fois par saison.
function SeasonService.markIntroSeen(player: Player)
	local profile = profileOf(player)
	if not profile then
		return
	end
	profile.Data.season.introSeen = true
	player:SetAttribute("SeasonIntroSeen", true)
end

function SeasonService.clear(player: Player)
	ready[player] = nil
	giftTargets[player] = nil
	lastPublish[player] = nil
end

-- Ambiance de Noël : attribut Season (lu par les clients) et décor sur la carte, selon la date.
local decorated: boolean? = nil
function SeasonService.updateAmbiance(active: boolean)
	Workspace:SetAttribute("Season", if active then Season.Current.id else "")
	if decorated == active then
		return
	end
	decorated = active
	local world = Workspace:FindFirstChild("World")
	if world then
		if active then
			SeasonDecor.build(world)
		else
			SeasonDecor.remove(world)
		end
	end
end

-- Une seconde de jeu : étoiles de temps de jeu et défis « joue N minutes ».
function SeasonService.tick(dt: number)
	local time = SeasonService.now()
	local active = Season.isActive(time)
	SeasonService.updateAmbiance(active)
	if not active then
		return
	end
	for _, player in Players:GetPlayers() do
		local data = seasonOf(player)
		if not data then
			continue
		end
		Season.refreshQuests(data, time, player.UserId)
		data.playSeconds += dt
		while data.playSeconds >= 60 do
			data.playSeconds -= 60
			SeasonService.addStars(player, Season.Current.starsPerMinute, true)
			SeasonService.progress(player, "minutes", 1)
		end
		if time - (lastPublish[player] or 0) >= PUBLISH_EVERY then
			SeasonService.publish(player)
		end
	end
end

function SeasonService.init(deps: {
	PlotService: any,
	BaseService: any,
	ResearchService: any,
	GearService: any?,
	PlayerService: any?,
	ThemeService: any?,
	TitleService: any?,
	notify: any,
})
	PlotService = deps.PlotService
	BaseService = deps.BaseService
	ResearchService = deps.ResearchService
	GearService = deps.GearService
	PlayerService = deps.PlayerService
	ThemeService = deps.ThemeService
	TitleService = deps.TitleService
	notify = deps.notify

	DataService.onStat(function(player, stat, amount)
		SeasonService.progress(player, stat, amount)
	end)

	Net.get("SeasonAction").OnServerEvent:Connect(function(player, action, a, b)
		if not RateLimiter.allow(player, "SeasonAction", 0.3) then
			return
		end
		if action == "claimAll" then
			SeasonService.claimAll(player)
		elseif action == "calendar" then
			SeasonService.claimCalendar(player)
		elseif action == "equip" then
			SeasonService.equip(player, a, b)
		elseif action == "giftTarget" then
			SeasonService.setGiftTarget(player, a)
		elseif action == "introSeen" then
			SeasonService.markIntroSeen(player)
		end
	end)
	Players.PlayerRemoving:Connect(SeasonService.clear)

	SeasonService.updateAmbiance(Season.isActive(SeasonService.now()))
	task.spawn(function()
		while true do
			task.wait(TICK)
			local ok, err = pcall(SeasonService.tick, TICK)
			if not ok then
				warn("[SeasonService] " .. tostring(err))
			end
		end
	end)
end

return SeasonService
