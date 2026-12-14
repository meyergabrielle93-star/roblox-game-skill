--[[
	MonetizationService — game passes et produits développeur (Robux).

	Game passes : vérifiés à l'arrivée du joueur et juste après un achat.
	  Le résultat est stocké en attribut ("Pass_DoubleCredits" = true) pour que
	  le serveur et l'interface sachent ce que possède le joueur.

	Produits développeur : traités dans ProcessReceipt, avec un historique des
	PurchaseId dans la sauvegarde du joueur pour ne JAMAIS donner deux fois un achat.
	Si le joueur n'a pas de base active, l'achat est laissé "NotProcessedYet" et
	Roblox le représentera plus tard (rien n'est perdu).

	Produits :
	  - crédits, Surcharge : pour la base de l'acheteur ;
	  - Pack de départ (une fois par joueur, bouton masqué ensuite) : scientifique Rare ou mieux,
	    15 min de Surcharge et la Traînée cosmique (cosmétique permanent) ;
	  - Largage : toutes les bases actives du serveur reçoivent des crédits, celle de l'acheteur le double ;
	  - Vengeance : foudroie le joueur qui vient d'éliminer l'acheteur (voir CombatService).
	    Si la cible a quitté le serveur ou ne revient pas en jeu, l'acheteur reçoit des crédits
	    à la place : un achat n'est jamais perdu.
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Format = require(Shared.Format)
local Monetization = require(Shared.Monetization)
local Net = require(Shared.Net)
local Research = require(Shared.Research)

local CombatService = require(script.Parent.CombatService)
local DataService = require(script.Parent.DataService)

local MonetizationService = {}

local PURCHASE_HISTORY_SIZE = 50

local PlotService
local BaseService
local PlayerService
local ResearchService
local SeasonService
local notify: (player: Player, text: string, kind: string?) -> ()

local function applyPass(player: Player, pass: Monetization.Pass)
	player:SetAttribute("Pass_" .. pass.key, true)
	if pass.key == "MoonBoots" then
		PlayerService.applyMovement(player)
	end
	local plot = PlotService.getPlot(player)
	if plot and plot.base then
		BaseService.refreshStats(plot)
	end
end

function MonetizationService.loadPasses(player: Player)
	for _, pass in Monetization.Passes do
		if pass.id ~= 0 then
			local ok, owns = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, player.UserId, pass.id)
			if ok and owns then
				applyPass(player, pass)
			elseif not ok then
				warn("[Monetization] Vérification du pass " .. pass.key .. " impossible : " .. tostring(owns))
			end
		end
	end
end

local function grantProduct(product: Monetization.Product, player: Player, plot: any): boolean
	if product.kind == "credits" then
		local amount = Monetization.creditPackAmount(product, plot.incomePerSec)
		plot.base.credits += amount
		BaseService.refreshStats(plot)
		for _, member in plot.members do
			notify(member, player.DisplayName .. " a ajouté " .. Format.credits(amount) .. " à la base !", "success")
		end
		return true
	elseif product.kind == "starter" then
		local pack = Research.PackById[Monetization.Starter.pack]
		local kind = ResearchService.rollAtLeast(pack, Monetization.Starter.minRarity)
		-- si le labo est déjà plein de scientifiques plus rapides : le prix du paquet est rendu en crédits
		ResearchService.recruit(plot, player, kind, Research.packCost(pack, plot.base.rebirths))
		BaseService.addBoost(plot, Config.BoostDuration)
		local profile = DataService.getProfile(player)
		if profile then
			profile.Data.cosmetics.trail = true
			profile.Data.starterPackBought = true
		end
		player:SetAttribute("Cosmetic_Trail", true)
		player:SetAttribute("StarterPackBought", true)
		PlayerService.applyCosmetics(player)
		for _, member in plot.members do
			notify(member, "🎁 " .. player.DisplayName .. " a ouvert le Pack de départ : " .. kind.name .. ", Surcharge x2 et Traînée cosmique !", "success")
		end
		return true
	elseif product.kind == "airdrop" then
		local effectRemote = Net.get("Effect")
		local received: { [Player]: boolean } = {}
		for _, other in PlotService.getPlots() do
			if not other.base or other.status ~= "active" then
				continue
			end
			local amount = Monetization.creditPackAmount(product, other.incomePerSec)
			if other == plot then
				amount *= Monetization.AirdropGiverMultiplier
			end
			other.base.credits += amount
			BaseService.refreshStats(other)
			local position = other.slot.vault.model:GetPivot().Position
			for _, member in other.members do
				received[member] = true
				effectRemote:FireClient(member, "airdrop", player.DisplayName, amount, position)
			end
		end
		for _, other in Players:GetPlayers() do
			local text = "🎁 " .. player.DisplayName .. " a offert un LARGAGE à tout le serveur !"
			if not received[other] then
				text ..= " Revendique une base pour profiter du prochain."
			end
			notify(other, text, "success")
		end
		local profile = DataService.getProfile(player)
		if profile then
			profile.Data.stats.airdrops = (profile.Data.stats.airdrops or 0) + 1
		end
		return true
	elseif product.kind == "revenge" then
		local function compensate(reason: string, targetName: string?)
			local current = PlotService.getPlot(player)
			if player.Parent ~= Players or not current or not current.base then
				return
			end
			local amount = Monetization.creditPackAmount(product, current.incomePerSec)
			current.base.credits += amount
			BaseService.refreshStats(current)
			local why = if reason == "left"
				then tostring(targetName) .. " a quitté le serveur avant la foudre."
				elseif reason == "timeout" then tostring(targetName) .. " n'est pas revenu en jeu à temps."
				else "Plus personne à venger."
			notify(player, "⚡ " .. why .. " Tu reçois " .. Format.credits(amount) .. " à la place.", "info")
		end
		local result = CombatService.revenge(player, compensate)
		if result == "none" then
			compensate("none")
		else
			local profile = DataService.getProfile(player)
			if profile then
				profile.Data.stats.revenges = (profile.Data.stats.revenges or 0) + 1
			end
		end
		return true
	elseif product.kind == "seasonPass" or product.kind == "seasonGift" or product.kind == "seasonTiers" then
		return SeasonService.grantProduct(product, player, plot)
	elseif product.kind == "boost" then
		BaseService.addBoost(plot, Config.BoostDuration)
		for _, member in plot.members do
			notify(member, "⚡ Surcharge activée par " .. player.DisplayName .. " : revenus x2 pendant 15 min !", "success")
		end
		return true
	end
	return false
end

local function processReceipt(receipt): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(receipt.PlayerId)
	if not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local profile = DataService.getProfile(player)
	if not profile or not profile:IsActive() then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local history = profile.Data.purchaseIds
	if table.find(history, receipt.PurchaseId) then
		return Enum.ProductPurchaseDecision.PurchaseGranted -- déjà donné
	end

	local product = Monetization.productById(receipt.ProductId)
	if not product then
		warn("[Monetization] Produit inconnu : " .. tostring(receipt.ProductId))
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local plot = PlotService.getPlot(player)
	local seasonProduct = product.kind == "seasonPass" or product.kind == "seasonGift" or product.kind == "seasonTiers"
	if not plot or not plot.base or plot.status ~= "active" then
		if seasonProduct then
			plot = nil -- le passe de saison n'a pas besoin de base
		else
			notify(player, "Achat en attente : revendique ou rejoins une base pour le recevoir.", "info")
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
	end

	local ok, granted = pcall(grantProduct, product, player, plot)
	if not ok or not granted then
		warn("[Monetization] Échec de l'achat : " .. tostring(granted))
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	table.insert(history, receipt.PurchaseId)
	while #history > PURCHASE_HISTORY_SIZE do
		table.remove(history, 1)
	end
	-- Sauvegarde immédiate pour protéger l'achat contre un crash du serveur.
	profile:Save()
	if plot and plot.baseProfile and plot.baseProfile ~= profile then
		plot.baseProfile:Save()
	end
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

-- Donne un produit (utilisé par ProcessReceipt ; exposé pour les tests).
MonetizationService.grantProduct = grantProduct

function MonetizationService.init(deps: { PlotService: any, BaseService: any, PlayerService: any, ResearchService: any, SeasonService: any, notify: any })
	PlotService = deps.PlotService
	BaseService = deps.BaseService
	PlayerService = deps.PlayerService
	ResearchService = deps.ResearchService
	SeasonService = deps.SeasonService
	notify = deps.notify

	MarketplaceService.ProcessReceipt = processReceipt

	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
		if not purchased then
			return
		end
		local pass = Monetization.passById(passId)
		if pass then
			applyPass(player, pass)
			notify(player, "Merci ! " .. pass.name .. " est activé.", "success")
		end
	end)
end

return MonetizationService
