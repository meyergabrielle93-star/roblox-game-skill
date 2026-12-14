--[[
	ResearchService — scientifiques et avancées scientifiques (règles dans shared/Research.luau).

	  - RollScientist(packId) : à la boutique (entre la station et l'Arène), l'équipe paie le paquet
	    avec son portefeuille, un des 5 scientifiques du paquet est tiré au sort côté serveur
	    et rejoint le labo (on garde les 6 plus rapides). La collection retient les types obtenus.
	  - SetResearch(techId) : choisit l'avancée en cours (sinon le labo prend la moins chère disponible).
	  - Chaque seconde, les scientifiques font avancer la recherche en cours.
	  - Une avancée terminée débloque armes / défenses / bonus de revenus pour toute l'équipe.
	  - Les pillages volent une partie de la recherche en cours (voir RaidService).

	Attributs répliqués sur le modèle de la base :
	  ResearchCurrent, ResearchProgress, ResearchRate, ResearchDone ("id1,id2"), Scientists (JSON),
	  Discovered ("leo,zoe,...")
]]

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Economy = require(Shared.Economy)
local Format = require(Shared.Format)
local Items = require(Shared.Items)
local Net = require(Shared.Net)
local Research = require(Shared.Research)
local Gear = require(Shared.Gear)
local Weapons = require(Shared.Weapons)

local CombatService = require(script.Parent.CombatService)
local DataService = require(script.Parent.DataService)
local ModelLibrary = require(script.Parent.ModelLibrary)
local RateLimiter = require(script.Parent.RateLimiter)

local ResearchService = {}

local BaseService
local WeaponService
local PlotService
local notify: (player: Player, text: string, kind: string?) -> ()
local plots: { any } = {}
local rng = Random.new()

local function rarityColor(rarityId: string): Color3
	local rarity = Research.RarityById[rarityId]
	local c = if rarity then rarity.color else { 255, 255, 255 }
	return Color3.fromRGB(c[1], c[2], c[3])
end

local function doneString(state: Research.State): string
	local list = {}
	for _, tech in Research.Techs do
		if state.done[tech.id] then
			table.insert(list, tech.id)
		end
	end
	return table.concat(list, ",")
end

-- Met à jour les attributs répliqués (progression seulement, ou tout).
local function publishProgress(plot: any)
	local model = plot.slot.model
	local base = plot.base
	if not base then
		model:SetAttribute("ResearchCurrent", "")
		model:SetAttribute("ResearchProgress", 0)
		model:SetAttribute("ResearchRate", 0)
		return
	end
	local state = base.research
	model:SetAttribute("ResearchCurrent", state.current or "")
	model:SetAttribute("ResearchProgress", math.floor(if state.current then state.progress[state.current] or 0 else 0))
	model:SetAttribute("ResearchRate", Economy.researchRate(base.owned, state.scientists))
	model:SetAttribute("ResearchSlots", Economy.labSlots(base.owned))
	model:SetAttribute("ResearchMult", Economy.researchMultiplier(base.owned))

	local screen = plot.slot.lab.screen
	local tech = state.current and Research.TechById[state.current]
	if tech then
		local progress = state.progress[tech.id] or 0
		screen.Text = "🔬 " .. tech.name .. "\n" .. math.floor(progress / tech.cost * 100) .. " %"
	elseif #state.scientists == 0 then
		screen.Text = "CENTRE DE RECHERCHE\nRecrute des scientifiques\nà la Boutique !"
	elseif Research.nextAvailable(state.done) == nil then
		screen.Text = "🔬 Toutes les avancées\nsont terminées !"
	else
		screen.Text = "CENTRE DE RECHERCHE\nChoisis une recherche (R)"
	end
end

-- Affiche les scientifiques à leurs postes.
local function rebuildScientists(plot: any)
	local lab = plot.slot.lab
	lab.scientists:ClearAllChildren()
	local base = plot.base
	if not base then
		return
	end
	-- les plus rapides travaillent à leur poste ; ceux sans poste attendent près du terminal
	local slots = Economy.labSlots(base.owned)
	for index, scientist in base.research.scientists do
		local slot = if index <= slots then lab.slots[index] else lab.waiting[index - slots]
		local kind = Research.ScientistById[scientist.kind]
		if not slot then
			break
		end
		if kind then
			local rarity = Research.RarityById[kind.rarity]
			local pack = Research.PackById[kind.pack]
			ModelLibrary.buildScientist(
				lab.scientists,
				slot,
				rarityColor(kind.rarity),
				kind.name,
				rarity.name .. " · " .. Research.speedText(kind.speed) .. " PR/s",
				Color3.fromRGB(pack.color[1], pack.color[2], pack.color[3]),
				kind.rarity == "mythic" or kind.rarity == "legendary"
			)
		end
	end
end

function ResearchService.publish(plot: any)
	local model = plot.slot.model
	local base = plot.base
	if base then
		model:SetAttribute("ResearchDone", doneString(base.research))
		model:SetAttribute("Scientists", HttpService:JSONEncode(base.research.scientists))
		local discovered = {}
		for _, kind in Research.Scientists do
			if base.research.discovered[kind.id] then
				table.insert(discovered, kind.id)
			end
		end
		model:SetAttribute("Discovered", table.concat(discovered, ","))
	else
		model:SetAttribute("ResearchDone", "")
		model:SetAttribute("Scientists", "[]")
		model:SetAttribute("Discovered", "")
	end
	publishProgress(plot)
	rebuildScientists(plot)
end

-- Ce qu'une avancée débloque, en clair (pour les notifications).
local function unlockText(techId: string): string
	local parts = {}
	for _, weapon in Weapons.List do
		if weapon.tech == techId then
			table.insert(parts, "🔫 " .. weapon.name)
		end
	end
	for _, item in Items.List do
		if item.tech == techId then
			table.insert(parts, "🛡️ " .. item.name)
		end
	end
	for _, armor in Gear.Armors do
		if armor.tech == techId then
			table.insert(parts, "🦺 " .. armor.name)
		end
	end
	if Gear.Jetpack.tech == techId then
		table.insert(parts, "🚀 " .. Gear.Jetpack.name)
	end
	local tech = Research.TechById[techId]
	if tech and tech.incomeBonus then
		table.insert(parts, "💰 +" .. math.floor((tech.incomeBonus - 1) * 100 + 0.5) .. " % de revenus")
	end
	return table.concat(parts, ", ")
end

local function onCompleted(plot: any, techId: string)
	local tech = Research.TechById[techId]
	BaseService.refreshPads(plot)
	BaseService.refreshStats(plot)
	WeaponService.syncPlot(plot)
	BaseService.effect(plot, "research", techId)
	for _, member in plot.members do
		notify(member, "🔬 Avancée terminée : " .. tech.name .. " ! Débloque : " .. unlockText(techId), "success")
	end
	ResearchService.publish(plot)
end

-- Ajoute des points à une avancée d'une base (recherche, butin...). Renvoie true si terminée.
function ResearchService.addProgress(plot: any, techId: string, amount: number): boolean
	local base = plot.base
	if not base or plot.status ~= "active" then
		return false
	end
	local state = base.research
	if state.done[techId] then
		-- déjà terminée entre-temps : les points vont à la recherche en cours
		local current = state.current
		if not current then
			return false
		end
		techId = current
	end
	local finished = Research.addProgress(state, techId, amount)
	if finished then
		onCompleted(plot, techId)
	else
		publishProgress(plot)
	end
	return finished
end

-- Retire des points de la recherche en cours d'une base (pillage). Renvoie (montant, avancée).
function ResearchService.steal(plot: any): (number, string?)
	local base = plot.base
	if not base or plot.status ~= "active" then
		return 0, nil
	end
	local state = base.research
	local amount = Research.stealAmount(state)
	local techId = state.current
	if amount <= 0 or not techId then
		return 0, nil
	end
	state.progress[techId] = (state.progress[techId] or 0) - amount
	publishProgress(plot)
	return amount, techId
end

-- Avancée que mène une base en ce moment (pour savoir où ira la science volée).
function ResearchService.currentTech(plot: any): string?
	local base = plot.base
	return base and base.research.current or nil
end

-- Actions des joueurs ------------------------------------------------------------------------

local function memberPlot(player: Player): any?
	local plot = PlotService.getPlot(player)
	if plot and plot.status == "active" and plot.base and not plot.busy then
		return plot
	end
	return nil
end

-- Le joueur est-il assez près de la boutique pour acheter un paquet ?
function ResearchService.isAtShop(position: Vector3?): boolean
	if not position then
		return false
	end
	local x, z = Config.shopCenter()
	local flat = Vector3.new(position.X - x, 0, position.Z - z)
	return flat.Magnitude <= Config.Shop.radius + Config.Shop.reach
end

function ResearchService.roll(player: Player, packId: unknown)
	if typeof(packId) ~= "string" then
		return
	end
	local pack = Research.PackById[packId]
	local plot = memberPlot(player)
	-- seuls les paquets de la Boutique s'achètent (pas ceux des scientifiques exclusifs de saison)
	if not pack or not table.find(Research.Packs, pack) or not plot then
		return
	end
	local root = CombatService.rootOf(player)
	if not ResearchService.isAtShop(root and root.Position) then
		notify(player, "Les paquets s'achètent à la Boutique de scientifiques, entre la station et l'Arène.", "error")
		return
	end
	local base = plot.base
	local cost = Research.packCost(pack, base.rebirths or 0)
	if base.credits < cost then
		notify(player, "Il te manque " .. Format.credits(cost - base.credits) .. " pour le " .. pack.name .. ".", "error")
		return
	end
	base.credits -= cost
	plot.slot.model:SetAttribute("Credits", base.credits)
	BaseService.updateLeaderstats(plot)
	ResearchService.recruit(plot, player, Research.rollScientist(pack, rng:NextNumber()), math.floor(cost * Research.dismissRefund))
	DataService.bumpStat(player, "packs")
end

-- Ajoute un scientifique au labo d'une base (paquet, pack de départ...).
-- `refundIfDismissed` : crédits rendus si le labo est déjà plein de scientifiques plus rapides.
-- Renvoie true si le scientifique a gardé sa place.
function ResearchService.recruit(plot: any, player: Player, kind: Research.ScientistType, refundIfDismissed: number): boolean
	local base = plot.base
	local state = base.research
	local scientist: Research.Scientist = { id = state.nextId, kind = kind.id }
	state.nextId += 1
	local isNew = not state.discovered[kind.id]
	state.discovered[kind.id] = true
	local kept = Research.addScientist(state.scientists, scientist)
	ResearchService.countRecruit(player)
	local refund = 0
	if not kept then
		refund = refundIfDismissed
		base.credits += refund
		plot.slot.model:SetAttribute("Credits", base.credits)
	end
	if not state.current then
		local nextTech = Research.nextAvailable(state.done)
		state.current = if nextTech then nextTech.id else nil
	end

	local rarity = Research.RarityById[kind.rarity]
	BaseService.effect(plot, "scientist", kind.id, player.DisplayName, isNew, player.UserId)
	local speedText = Research.speedText(kind.speed) .. " PR/s"
	for _, member in plot.members do
		if kept then
			local rare = Research.RarityRank[kind.rarity] >= 3
			notify(member, player.DisplayName .. " a recruté " .. kind.name .. " (" .. rarity.name .. ", " .. speedText .. ") !", if rare then "success" else "info")
		else
			notify(member, kind.name .. " (" .. speedText .. ") n'a pas de place : le labo est plein de scientifiques plus rapides. Remboursé " .. Format.credits(refund) .. ".", "info")
		end
	end
	ResearchService.publish(plot)
	return kept
end

-- Paquet offert (récompenses quotidiennes, parrainage...) : même tirage qu'à la boutique, gratuit.
-- Renvoie le scientifique tiré (nil si le paquet n'existe pas ou sans base).
function ResearchService.grantPack(plot: any, player: Player, packId: string): Research.ScientistType?
	local pack = Research.PackById[packId]
	if not pack or not plot.base or plot.status ~= "active" then
		return nil
	end
	local kind = Research.rollScientist(pack, rng:NextNumber())
	local refund = math.floor(Research.packCost(pack, plot.base.rebirths or 0) * Research.dismissRefund)
	ResearchService.recruit(plot, player, kind, refund)
	return kind
end

-- Tirage d'un scientifique de rareté minimale (pack de départ).
function ResearchService.rollAtLeast(pack: Research.Pack, minRarity: string): Research.ScientistType
	return Research.rollAtLeast(pack, minRarity, rng:NextNumber())
end

function ResearchService.choose(player: Player, techId: unknown)
	if typeof(techId) ~= "string" then
		return
	end
	local plot = memberPlot(player)
	if not plot then
		return
	end
	local state = plot.base.research
	if not Research.isAvailable(techId, state.done) then
		return
	end
	state.current = techId
	for _, member in plot.members do
		if member ~= player then
			notify(member, player.DisplayName .. " a lancé la recherche : " .. Research.TechById[techId].name, "info")
		end
	end
	publishProgress(plot)
end

local function step(dt: number)
	for _, plot in plots do
		local base = plot.base
		if not base or plot.status ~= "active" then
			continue
		end
		local state = base.research
		local rate = Economy.researchRate(base.owned, state.scientists)
		if rate <= 0 then
			continue
		end
		if not state.current then
			local nextTech = Research.nextAvailable(state.done)
			if not nextTech then
				continue
			end
			state.current = nextTech.id
		end
		ResearchService.addProgress(plot, state.current :: string, rate * dt)
	end
end

function ResearchService.init(allPlots: { any }, deps: { BaseService: any, WeaponService: any, PlotService: any, notify: any })
	plots = allPlots
	BaseService = deps.BaseService
	WeaponService = deps.WeaponService
	PlotService = deps.PlotService
	notify = deps.notify

	Net.get("RollScientist").OnServerEvent:Connect(function(player, packId)
		if RateLimiter.allow(player, "RollScientist", 0.6) then
			ResearchService.roll(player, packId)
		end
	end)
	Net.get("SetResearch").OnServerEvent:Connect(function(player, techId)
		if RateLimiter.allow(player, "SetResearch", 0.3) then
			ResearchService.choose(player, techId)
		end
	end)

	task.spawn(function()
		while true do
			task.wait(1)
			local ok, err = pcall(step, 1)
			if not ok then
				warn("[ResearchService] " .. tostring(err))
			end
		end
	end)
end

-- Statistique : nombre de scientifiques recrutés au total par un joueur.
function ResearchService.countRecruit(player: Player)
	local profile = DataService.getProfile(player)
	if profile then
		profile.Data.stats.scientists = (profile.Data.stats.scientists or 0) + 1
	end
end

return ResearchService
