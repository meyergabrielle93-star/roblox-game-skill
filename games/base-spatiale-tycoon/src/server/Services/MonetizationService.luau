--[[
	MonetizationService — game passes et produits développeur (Robux).

	Game passes : vérifiés à l'arrivée du joueur et juste après un achat.
	  Le résultat est stocké en attribut ("Pass_DoubleCredits" = true) pour que
	  le serveur et l'interface sachent ce que possède le joueur.

	Produits développeur : traités dans ProcessReceipt, avec un historique des
	PurchaseId dans la sauvegarde du joueur pour ne JAMAIS donner deux fois un achat.
	Si le joueur n'a pas de base active, l'achat est laissé "NotProcessedYet" et
	Roblox le représentera plus tard (rien n'est perdu).
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Format = require(Shared.Format)
local Monetization = require(Shared.Monetization)

local DataService = require(script.Parent.DataService)

local MonetizationService = {}

local PURCHASE_HISTORY_SIZE = 50

local PlotService
local BaseService
local PlayerService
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
	if not plot or not plot.base or plot.status ~= "active" then
		notify(player, "Achat en attente : revendique ou rejoins une base pour le recevoir.", "info")
		return Enum.ProductPurchaseDecision.NotProcessedYet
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
	if plot.baseProfile and plot.baseProfile ~= profile then
		plot.baseProfile:Save()
	end
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

function MonetizationService.init(deps: { PlotService: any, BaseService: any, PlayerService: any, notify: any })
	PlotService = deps.PlotService
	BaseService = deps.BaseService
	PlayerService = deps.PlayerService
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
