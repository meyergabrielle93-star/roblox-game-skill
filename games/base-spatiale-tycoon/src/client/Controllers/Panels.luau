--[[
	Panels — les fenêtres du menu : Équipe, Combat, Recherche, Boutique (Robux), Hyperespace, Réglages,
	et la Boutique de scientifiques (ouverte depuis ses présentoirs sur la carte ou la fenêtre Recherche).
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Format = require(Shared.Format)
local Items = require(Shared.Items)
local Economy = require(Shared.Economy)
local Monetization = require(Shared.Monetization)
local Net = require(Shared.Net)
local Weapons = require(Shared.Weapons)
local Research = require(Shared.Research)
local Gear = require(Shared.Gear)
local Events = require(Shared.Events)
local Themes = require(Shared.Themes)

local UI = script.Parent.Parent.UI
local Theme = require(UI.Theme)
local Widgets = require(UI.Widgets)
local Hud = require(script.Parent.Hud)
local State = require(script.Parent.State)

local new = Widgets.new
local player = Players.LocalPlayer

local Panels = {}

local function clear(container: Instance)
	for _, child in container:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

local function section(parent: Instance, text: string, order: number)
	Widgets.label({
		Text = text,
		Font = Theme.FontBold,
		TextColor3 = Theme.Gold,
		Size = UDim2.new(1, 0, 0, 26),
		TextXAlignment = Enum.TextXAlignment.Left,
		MaxTextSize = 22,
		LayoutOrder = order,
		Parent = parent,
	})
end

local function paragraph(parent: Instance, text: string, order: number, color: Color3?)
	local label = Widgets.label({
		Text = text,
		TextScaled = false,
		TextSize = 17,
		TextWrapped = true,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, 0, 0, 0),
		TextColor3 = color or Theme.TextDim,
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = order,
		Parent = parent,
	})
	return label
end

local function row(parent: Instance, order: number, height: number?): Frame
	return new("Frame", {
		Size = UDim2.new(1, 0, 0, height or 52),
		BackgroundColor3 = Theme.PanelLight,
		LayoutOrder = order,
		Parent = parent,
	}, { Widgets.corner(10) })
end

-- Équipe ----------------------------------------------------------------------------------------------

local teamContent: ScrollingFrame

local function playerStatus(other: Player): (string, boolean)
	-- renvoie un texte d'état et si l'on peut l'inviter
	local plotId = other:GetAttribute("PlotId")
	local model = State.getPlotModel(if typeof(plotId) == "number" then plotId else 0)
	if not model then
		return "sans base", true
	end
	local partner = model:GetAttribute("PartnerUserId")
	if typeof(partner) == "number" and partner ~= 0 then
		return "déjà en duo", false
	end
	return "seul(e) sur la base " .. tostring(plotId), true
end

local function renderTeam()
	clear(teamContent)
	local order = 0
	local function nextOrder()
		order += 1
		return order
	end

	if not State.plot then
		paragraph(
			teamContent,
			"Tu n'as pas encore de base. Marche sur le cercle vert à l'entrée d'une base libre, ou attends l'invitation d'un ami.",
			nextOrder(),
			Theme.Text
		)
	else
		section(teamContent, "Mon équipe", nextOrder())
		local hostId = State.get("HostUserId")
		local partnerId = State.get("PartnerUserId")
		for _, userId in { hostId, partnerId } do
			if typeof(userId) ~= "number" or userId == 0 then
				continue
			end
			local member = Players:GetPlayerByUserId(userId)
			local line = row(teamContent, nextOrder())
			Widgets.label({
				Text = (if member then member.DisplayName else "?") .. (if userId == hostId then "  (hôte)" else ""),
				Size = UDim2.new(0.62, 0, 1, -16),
				Position = UDim2.fromOffset(12, 8),
				TextXAlignment = Enum.TextXAlignment.Left,
				MaxTextSize = 20,
				Parent = line,
			})
			if userId == partnerId and State.isHost() then
				local kick = Widgets.button("Retirer", Theme.Danger, {
					Size = UDim2.new(0.32, 0, 1, -12),
					Position = UDim2.new(0.66, 0, 0, 6),
					Parent = line,
				})
				Widgets.onClick(kick, function()
					Net.get("TeamKick"):FireServer()
				end)
			end
		end
		if State.memberCount() < Config.TeamSize then
			paragraph(
				teamContent,
				"Invite un ami pour jouer en duo : l'argent est partagé et vous gagnez +20 % de revenus. "
					.. "Votre base duo est sauvegardée à part (vos bases solo sont conservées).",
				nextOrder()
			)
		end
		local leave = Widgets.button("Quitter la base", Theme.Danger, { LayoutOrder = nextOrder() })
		leave.Parent = teamContent
		Widgets.onClick(leave, function()
			Net.get("TeamLeave"):FireServer()
			Hud.close()
		end)
	end

	section(teamContent, "Inviter un joueur", nextOrder())
	local canInvite = State.plot ~= nil and State.memberCount() < Config.TeamSize
	local others = 0
	for _, other in Players:GetPlayers() do
		if other == player then
			continue
		end
		others += 1
		local status, invitable = playerStatus(other)
		local line = row(teamContent, nextOrder(), 56)
		Widgets.label({
			Text = other.DisplayName,
			Size = UDim2.new(0.62, 0, 0, 26),
			Position = UDim2.fromOffset(12, 4),
			TextXAlignment = Enum.TextXAlignment.Left,
			MaxTextSize = 20,
			Parent = line,
		})
		Widgets.label({
			Text = status,
			Size = UDim2.new(0.62, 0, 0, 18),
			Position = UDim2.fromOffset(12, 31),
			TextColor3 = Theme.TextDim,
			TextXAlignment = Enum.TextXAlignment.Left,
			MaxTextSize = 15,
			Parent = line,
		})
		local invite = Widgets.button("Inviter", Theme.Success, {
			Size = UDim2.new(0.32, 0, 1, -14),
			Position = UDim2.new(0.66, 0, 0, 7),
			Parent = line,
		})
		Widgets.setEnabled(invite, canInvite and invitable)
		Widgets.onClick(invite, function()
			Net.get("InviteSend"):FireServer(other.UserId)
			invite.Text = "Envoyé ✓"
			Widgets.setEnabled(invite, false)
		end)
	end
	if others == 0 then
		paragraph(teamContent, "Personne d'autre sur le serveur pour l'instant.", nextOrder())
	end
end

-- Boutique --------------------------------------------------------------------------------------------

local shopContent: ScrollingFrame
local priceCache: { [number]: number } = {}

local function priceText(id: number, infoType: Enum.InfoType): string
	if priceCache[id] then
		return "R$ " .. priceCache[id]
	end
	task.spawn(function()
		local ok, info = pcall(MarketplaceService.GetProductInfo, MarketplaceService, id, infoType)
		if ok and info and info.PriceInRobux then
			priceCache[id] = info.PriceInRobux
		end
	end)
	return "Acheter"
end

local function card(parent: Instance, order: number, title: string, description: string, height: number?): (Frame, TextButton)
	local cardHeight = height or 84
	local frame = row(parent, order, cardHeight)
	Widgets.label({
		Text = title,
		Font = Theme.FontBold,
		Size = UDim2.new(0.64, 0, 0, 26),
		Position = UDim2.fromOffset(12, 6),
		TextXAlignment = Enum.TextXAlignment.Left,
		MaxTextSize = 20,
		Parent = frame,
	})
	Widgets.label({
		Text = description,
		TextScaled = false,
		TextSize = 14,
		TextWrapped = true,
		Size = UDim2.new(0.64, 0, 0, cardHeight - 38),
		Position = UDim2.fromOffset(12, 32),
		TextColor3 = Theme.TextDim,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Parent = frame,
	})
	local button = Widgets.button("Acheter", Theme.Success, {
		Size = UDim2.new(0.3, 0, 0, 44),
		Position = UDim2.new(0.68, 0, 0.5, -22),
		Parent = frame,
	})
	return frame, button
end

local function renderShop()
	clear(shopContent)
	local order = 0
	local function nextOrder()
		order += 1
		return order
	end
	local anything = false
	local income = State.number("IncomePerSec")

	-- Offre de bienvenue (une seule fois par joueur)
	local starter = Monetization.productByKey("StarterPack")
	if starter and starter.id ~= 0 and player:GetAttribute("StarterPackBought") ~= true then
		anything = true
		section(shopContent, "⭐ Offre de bienvenue", nextOrder())
		local pack = Research.PackById[Monetization.Starter.pack]
		local odds = {}
		for _, entry in Research.oddsAtLeast(pack, Monetization.Starter.minRarity) do
			local rarity = Research.RarityById[entry.scientist.rarity]
			table.insert(odds, rarity.name .. " " .. string.gsub(string.format("%.1f", entry.chance), "%.", ",") .. " %")
		end
		local frame, button = card(shopContent, nextOrder(), "🎁 " .. starter.name, starter.description, 104)
		new("UIStroke", { Color = Theme.Gold, Thickness = 2, Parent = frame })
		paragraph(
			shopContent,
			"Scientifique du " .. pack.name .. " : " .. table.concat(odds, " · ") .. ".",
			nextOrder()
		)
		button.Text = priceText(starter.id, Enum.InfoType.Product)
		Widgets.setEnabled(button, State.plot ~= nil)
		Widgets.onClick(button, function()
			MarketplaceService:PromptProductPurchase(player, starter.id)
		end)
	end

	-- Thèmes de base
	local themePasses: { [string]: boolean } = {}
	for _, theme in Themes.List do
		if theme.passKey then
			themePasses[theme.passKey] = true
		end
	end
	local themesOnSale = false
	for passKey in themePasses do
		local pass = Monetization.passByKey(passKey)
		themesOnSale = themesOnSale or (pass ~= nil and pass.id ~= 0)
	end
	-- thèmes de saison possédés (récompenses du passe de saison)
	local seasonThemes = false
	for _, theme in Themes.List do
		seasonThemes = seasonThemes or (theme.cosmetic ~= nil and State.hasCosmetic(theme.cosmetic))
	end
	if themesOnSale or seasonThemes then
		section(shopContent, "🎨 Thèmes de base", nextOrder())
	end
	local activeTheme = State.get("Theme") or Themes.Default
	for _, theme in Themes.List do
		local pass = theme.passKey and Monetization.passByKey(theme.passKey)
		if theme.cosmetic then
			if not State.hasCosmetic(theme.cosmetic) then
				continue -- thème de saison pas obtenu
			end
		elseif not themesOnSale and not (theme.passKey == nil and seasonThemes) then
			continue -- aucun thème en vente : on ne montre rien (sauf Standard, pour revenir en arrière)
		elseif theme.passKey and (not pass or pass.id == 0) then
			continue -- thème pas encore en vente
		end
		local _, button = card(shopContent, nextOrder(), theme.name, theme.description)
		if activeTheme == theme.id and State.plot then
			button.Text = "Actif ✓"
			Widgets.setEnabled(button, false)
		elseif Themes.canUse(theme.id, State.hasPass, State.hasCosmetic) then
			button.Text = "Appliquer"
			Widgets.setEnabled(button, State.plot ~= nil)
			Widgets.onClick(button, function()
				Net.get("SetTheme"):FireServer(theme.id)
			end)
		elseif pass then
			anything = true
			button.Text = priceText(pass.id, Enum.InfoType.GamePass)
			Widgets.onClick(button, function()
				MarketplaceService:PromptGamePassPurchase(player, pass.id)
			end)
		end
	end

	section(shopContent, "Game passes (permanents)", nextOrder())
	for _, pass in Monetization.Passes do
		if pass.id == 0 or themePasses[pass.key] then
			continue
		end
		anything = true
		local _, button = card(shopContent, nextOrder(), pass.name, pass.description)
		if State.hasPass(pass.key) then
			button.Text = "Possédé ✓"
			Widgets.setEnabled(button, false)
		else
			button.Text = priceText(pass.id, Enum.InfoType.GamePass)
			Widgets.onClick(button, function()
				MarketplaceService:PromptGamePassPurchase(player, pass.id)
			end)
		end
	end

	section(shopContent, "Bonus", nextOrder())
	for _, product in Monetization.Products do
		-- pack de départ : carte à part ; vengeance : bouton qui apparaît après une élimination
		if product.id == 0 or product.kind == "starter" or product.kind == "revenge" then
			continue
		end
		anything = true
		local description = product.description
		if product.kind == "credits" then
			description ..= "  (≈ " .. Format.credits(Monetization.creditPackAmount(product, income)) .. ")"
		elseif product.kind == "airdrop" and State.plot then
			local mine = Monetization.creditPackAmount(product, income) * Monetization.AirdropGiverMultiplier
			description ..= "  (≈ " .. Format.credits(mine) .. " pour toi)"
		end
		local _, button = card(shopContent, nextOrder(), product.name, description)
		button.Text = priceText(product.id, Enum.InfoType.Product)
		Widgets.setEnabled(button, State.plot ~= nil)
		Widgets.onClick(button, function()
			MarketplaceService:PromptProductPurchase(player, product.id)
		end)
	end

	if not anything then
		paragraph(
			shopContent,
			"La boutique arrive bientôt !\n\n(Créateur : renseigne les identifiants de tes game passes et produits dans ReplicatedStorage > Shared > Monetization.)",
			nextOrder(),
			Theme.Text
		)
	end
end

-- Hyperespace -------------------------------------------------------------------------------------------

local rebirthContent: ScrollingFrame

local function renderRebirth()
	clear(rebirthContent)
	if not State.plot then
		paragraph(rebirthContent, "Revendique une base pour commencer ton aventure.", 1, Theme.Text)
		return
	end
	local rebirths = State.number("Rebirths")
	local nextMult = 1 + Config.RebirthBonus * (rebirths + 1)
	local owned = State.number("OwnedCount")
	paragraph(
		rebirthContent,
		"Construis la Fusée interstellaire puis lance-la pour faire un SAUT HYPERESPACE.\n\n"
			.. "✅ Tu gagnes : revenus permanents "
			.. Format.multiplier(nextMult)
			.. " (au lieu de "
			.. Format.multiplier(1 + Config.RebirthBonus * rebirths)
			.. ").\n"
			.. "❌ Tu perds : tes crédits et tes constructions. Les prix augmentent de "
			.. math.floor((Config.RebirthCostScale - 1) * 100 + 0.5)
			.. " %.\n\n"
			.. "Sauts déjà réalisés : "
			.. rebirths,
		1,
		Theme.Text
	)
	local total = Economy.buildingTotal()
	section(rebirthContent, "Progression : " .. owned .. " / " .. total .. " constructions (sans les décorations)", 2)
	local bar = new("Frame", {
		Size = UDim2.new(1, 0, 0, 18),
		BackgroundColor3 = Theme.Background,
		LayoutOrder = 3,
		Parent = rebirthContent,
	}, { Widgets.corner(9) })
	new("Frame", {
		Size = UDim2.fromScale(math.clamp(owned / total, 0, 1), 1),
		BackgroundColor3 = Theme.Gold,
		Parent = bar,
	}, { Widgets.corner(9) })

	local ready = State.get("CanRebirth") == true
	local launch = Widgets.button(if ready then "🚀  LANCER LA FUSÉE" else "Fusée pas encore construite", Theme.Gold, {
		Size = UDim2.new(1, 0, 0, 56),
		LayoutOrder = 4,
		Parent = rebirthContent,
	})
	Widgets.setEnabled(launch, ready)
	Widgets.onClick(launch, function()
		Net.get("RequestRebirth"):FireServer()
		Hud.close()
	end)
	if ready and State.memberCount() >= 2 then
		paragraph(rebirthContent, "En duo, le saut s'applique à votre base commune.", 5)
	end
end

-- Réglages -------------------------------------------------------------------------------------------------

local settingsContent: ScrollingFrame

local SETTINGS = {
	{ key = "music", label = "Musique" },
	{ key = "sfx", label = "Effets sonores" },
	{ key = "guide", label = "Flèche de guidage" },
	{ key = "trail", label = "Traînée cosmique", attribute = "Cosmetic_Trail" },
}

local function renderSettings()
	clear(settingsContent)
	for index, setting in SETTINGS do
		if setting.attribute and player:GetAttribute(setting.attribute) ~= true then
			continue -- réglage d'un objet que le joueur ne possède pas
		end
		local line = row(settingsContent, index)
		Widgets.label({
			Text = setting.label,
			Size = UDim2.new(0.6, 0, 1, -16),
			Position = UDim2.fromOffset(12, 8),
			TextXAlignment = Enum.TextXAlignment.Left,
			MaxTextSize = 20,
			Parent = line,
		})
		local enabled = State.setting(setting.key)
		local toggle = Widgets.button(if enabled then "Activé" else "Désactivé", if enabled then Theme.Success else Theme.Danger, {
			Size = UDim2.new(0.34, 0, 1, -12),
			Position = UDim2.new(0.64, 0, 0, 6),
			Parent = line,
		})
		Widgets.onClick(toggle, function()
			Net.get("SetSetting"):FireServer(setting.key, not State.setting(setting.key))
		end)
	end
	-- Refaire le tutoriel (station d'entraînement privée, sans nouvelle prime)
	local tutorialStep = player:GetAttribute("TutorialStep")
	local inTutorial = typeof(tutorialStep) == "string" and tutorialStep ~= ""
	local line = row(settingsContent, #SETTINGS + 1)
	line.Name = "TutorialRow"
	Widgets.label({
		Text = "Tutoriel avec NOVA",
		Size = UDim2.new(0.6, 0, 1, -16),
		Position = UDim2.fromOffset(12, 8),
		TextXAlignment = Enum.TextXAlignment.Left,
		MaxTextSize = 20,
		Parent = line,
	})
	local restart = Widgets.button(if inTutorial then "En cours" else "Refaire", Theme.Accent, {
		Name = "RestartTutorial",
		Size = UDim2.new(0.34, 0, 1, -12),
		Position = UDim2.new(0.64, 0, 0, 6),
		Parent = line,
	})
	Widgets.setEnabled(restart, not inTutorial)
	Widgets.onClick(restart, function()
		if not inTutorial then
			Net.get("Tutorial"):FireServer("restart")
			Hud.close()
		end
	end)
	paragraph(
		settingsContent,
		"Astuce : les bonus de duo, les game passes d'un coéquipier et les surcharges profitent à toute l'équipe !",
		#SETTINGS + 2
	)
end

-- Combat ------------------------------------------------------------------------------------------------

local combatContent: ScrollingFrame

local function statusRow(parent: Instance, order: number, title: string, detail: string, ok: boolean)
	local line = row(parent, order, 54)
	Widgets.label({
		Text = (if ok then "✅  " else "🔒  ") .. title,
		Size = UDim2.new(1, -20, 0, 24),
		Position = UDim2.fromOffset(10, 4),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = if ok then Theme.Text else Theme.TextDim,
		MaxTextSize = 19,
		Parent = line,
	})
	Widgets.label({
		Text = detail,
		Size = UDim2.new(1, -20, 0, 18),
		Position = UDim2.fromOffset(10, 30),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Theme.TextDim,
		MaxTextSize = 15,
		Parent = line,
	})
end

local function ownedItems(): { [string]: boolean }
	-- un bâtiment est possédé si son modèle existe dans la base
	local owned = {}
	local buildings = State.plot and State.plot:FindFirstChild("Buildings")
	if buildings then
		for _, child in buildings:GetChildren() do
			owned[child.Name] = true
		end
	end
	return owned
end

local function renderCombat()
	clear(combatContent)
	local order = 0
	local function nextOrder()
		order += 1
		return order
	end
	local owned = ownedItems()

	section(combatContent, "Règles", nextOrder())
	paragraph(
		combatContent,
		"• Tes revenus automatiques vont dans le COFFRE de ta base : va le vider (E) pour pouvoir acheter.\n"
			.. "• Les autres équipes peuvent le piller (F, maintenir) et emporter "
			.. math.floor(Config.Vault.raidPercent * 100 + 0.5)
			.. " % du coffre. Élimine le pilleur avant qu'il rentre chez lui pour tout récupérer !\n"
			.. "• Seuls les joueurs qui ont une base peuvent se battre. La station est une zone sûre.\n"
			.. "• Reste seul dans le cercle du drapeau, au centre de l'Arène, pour le capturer : +"
			.. math.floor((Config.Arena.bonus - 1) * 100 + 0.5)
			.. " % de revenus pour ton équipe.",
		nextOrder(),
		Theme.Text
	)

	section(combatContent, "🏟️ Événements de l'Arène", nextOrder())
	local arena = State.arena()
	local nextAt = arena and arena:GetAttribute("EventNextAt")
	local wait = if typeof(nextAt) == "number" then math.max(0, nextAt - Workspace:GetServerTimeNow()) else 0
	paragraph(
		combatContent,
		"Toutes les " .. math.floor(Events.interval / 60) .. " minutes, toutes les équipes sont téléportées dans l'Arène pour "
			.. math.floor(Events.duration / 60) .. " minutes de jeu. L'équipe gagnante reçoit +"
			.. math.floor((Events.championBonus - 1) * 100 + 0.5)
			.. " % de revenus et un titre au-dessus de la tête JUSQU'AU PROCHAIN ÉVÉNEMENT, plus "
			.. Events.winnerMinutes .. " min de revenus. Chaque participant gagne "
			.. Events.participationMinutes .. " min de revenus. Prochain événement dans "
			.. string.format("%d:%02d", wait // 60, math.floor(wait % 60)) .. ".",
		nextOrder(),
		Theme.Text
	)
	local championId = arena and arena:GetAttribute("ChampionEventId")
	local championNames = arena and arena:GetAttribute("ChampionNames")
	if typeof(championId) == "string" and Events.ById[championId] and typeof(championNames) == "string" and championNames ~= "" then
		paragraph(combatContent, "👑 Champions actuels : " .. championNames .. " (" .. Events.ById[championId].title .. ")", nextOrder(), Theme.Gold)
	end
	local seasonAttribute = Workspace:GetAttribute("Season")
	local currentSeason = if typeof(seasonAttribute) == "string" and seasonAttribute ~= "" then seasonAttribute else nil
	for _, event in Events.List do
		if Events.isAvailable(event, currentSeason) then
			local tag = if event.season then " (saison de Noël)" else ""
			paragraph(combatContent, event.icon .. " " .. event.name .. tag .. " — " .. event.description, nextOrder())
		end
	end
	if player:GetAttribute("IsAdmin") == true then
		local admin = Widgets.button("🛠️ Lancer un événement maintenant (créateur)", Theme.Gold, {
			Name = "StartEvent",
			Size = UDim2.new(1, 0, 0, 38),
			LayoutOrder = nextOrder(),
			Parent = combatContent,
		})
		Widgets.onClick(admin, function()
			Net.get("EventAdmin"):FireServer("start")
		end)
		if currentSeason then
			local delivery = Widgets.button("🛠️ Lancer la Livraison du Père Noël (créateur)", Theme.Gold, {
				Name = "StartDelivery",
				Size = UDim2.new(1, 0, 0, 38),
				LayoutOrder = nextOrder(),
				Parent = combatContent,
			})
			Widgets.onClick(delivery, function()
				Net.get("EventAdmin"):FireServer("start", "delivery")
			end)
		end
	end

	section(combatContent, "Armes", nextOrder())
	local techs = State.techsDone()
	for _, weapon in Weapons.List do
		local unlocked = Weapons.isUnlocked(weapon, owned, techs)
		local detail: string
		if unlocked then
			detail = weapon.description .. "  ·  dégâts " .. weapon.damage
		elseif weapon.tech then
			local tech = Research.TechById[weapon.tech]
			detail = "Recherche nécessaire : " .. (if tech then tech.name else weapon.tech)
		else
			local source = weapon.unlockedBy and Items.ById[weapon.unlockedBy]
			detail = "Débloquée par : " .. (if source then source.name else "?")
		end
		statusRow(combatContent, nextOrder(), weapon.name, detail, unlocked)
	end

	section(combatContent, "Équipement", nextOrder())
	local bestArmor = Gear.armorFor(techs)
	for _, armor in Gear.Armors do
		local unlocked = techs[armor.tech] == true
		local detail: string
		if unlocked then
			detail = armor.description .. (if bestArmor == armor then "  ·  portée" else "  ·  remplacée par mieux")
		else
			local tech = Research.TechById[armor.tech]
			detail = "Recherche nécessaire : " .. (if tech then tech.name else armor.tech)
		end
		statusRow(combatContent, nextOrder(), "🦺 " .. armor.name, detail, unlocked)
	end
	do
		local jetpack = Gear.Jetpack
		local unlocked = Gear.hasJetpack(techs)
		local detail: string
		if unlocked then
			detail = jetpack.description .. " Impossible avec un butin sur soi."
		else
			local tech = Research.TechById[jetpack.tech]
			detail = "Recherche nécessaire : " .. (if tech then tech.name else jetpack.tech)
		end
		statusRow(combatContent, nextOrder(), "🚀 " .. jetpack.name, detail, unlocked)
	end

	section(combatContent, "Défenses de la base", nextOrder())
	for _, item in Items.List do
		if item.kind ~= "tower" and item.kind ~= "barrier" then
			continue
		end
		local have = owned[item.id] == true
		local detail: string
		if have and item.kind == "tower" then
			local model = State.plot and (State.plot:FindFirstChild("Buildings") :: Instance):FindFirstChild(item.id)
			local destroyed = model and model:GetAttribute("Destroyed") == true
			detail = if destroyed then "💥 Détruite — en réparation" else "En service · portée " .. tostring(item.range)
		elseif have then
			detail = "Active · blesse les ennemis qui la traversent"
		elseif item.tech and not techs[item.tech] then
			local tech = Research.TechById[item.tech]
			detail = "Recherche nécessaire : " .. (if tech then tech.name else item.tech)
		else
			detail = item.description .. "  ·  " .. Format.cost(item.cost)
		end
		statusRow(combatContent, nextOrder(), item.name, detail, have)
	end
	if not State.plot then
		paragraph(combatContent, "Revendique une base pour débloquer des armes et des défenses.", nextOrder(), Theme.Gold)
	end
end

-- Recherche ------------------------------------------------------------------------------------------

local researchContent: ScrollingFrame

local function rarityColor(rarityId: string): Color3
	local rarity = Research.RarityById[rarityId]
	local c = if rarity then rarity.color else { 255, 255, 255 }
	return Color3.fromRGB(c[1], c[2], c[3])
end

local function duration(seconds: number): string
	if seconds < 60 then
		return math.ceil(seconds) .. " s"
	elseif seconds < 3600 then
		return math.ceil(seconds / 60) .. " min"
	end
	return string.format("%.1f h", seconds / 3600)
end

local function renderResearch()
	clear(researchContent)
	local order = 0
	local function nextOrder()
		order += 1
		return order
	end
	if not State.plot then
		paragraph(researchContent, "Revendique une base pour recruter des scientifiques.", nextOrder(), Theme.Text)
		return
	end

	local scientists = State.scientists()
	local rate = State.number("ResearchRate")
	local slots = math.max(Research.baseSlots, State.number("ResearchSlots"))
	local mult = State.number("ResearchMult")
	local working = math.min(#scientists, slots)
	section(researchContent, "Mon labo · " .. working .. "/" .. slots .. " postes  ·  " .. Research.speedText(rate) .. " PR/s", nextOrder())
	paragraph(
		researchContent,
		"Les scientifiques travaillent au sous-sol de la tour (ascenseur au fond de la base). "
			.. "Seuls les " .. slots .. " plus rapides ont un poste : achète des postes de recherche pour faire travailler les autres."
			.. (if mult > 1.001 then " Bonus des machines du sous-sol : ×" .. string.format("%.2f", mult) .. "." else "")
			.. " Les avancées et les scientifiques sont conservés après un saut hyperespace.",
		nextOrder(),
		Theme.TextDim
	)
	if #scientists == 0 then
		paragraph(
			researchContent,
			"Aucun scientifique pour l'instant. Va à la Boutique de scientifiques (entre la station et l'Arène) "
				.. "et ouvre un paquet : chaque scientifique produit des points de recherche (PR) "
				.. "pour débloquer des armes, des défenses et des bonus.",
			nextOrder(),
			Theme.Text
		)
	end
	for index, scientist in scientists do
		local kind = Research.ScientistById[scientist.kind]
		if not kind then
			continue
		end
		local rarity = Research.RarityById[kind.rarity]
		local line = row(researchContent, nextOrder(), 34)
		Widgets.label({
			Text = (if index <= slots then "👩‍🔬 " else "💤 ") .. kind.name .. "  —  " .. rarity.name .. (if index <= slots then "" else " (sans poste)"),
			Size = UDim2.new(0.7, 0, 1, -8),
			Position = UDim2.fromOffset(10, 4),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = rarityColor(rarity.id),
			MaxTextSize = 18,
			Parent = line,
		})
		Widgets.label({
			Text = if index <= slots then Research.speedText(kind.speed) .. " PR/s" else "en attente",
			Size = UDim2.new(0.26, 0, 1, -8),
			Position = UDim2.new(0.72, 0, 0, 4),
			TextXAlignment = Enum.TextXAlignment.Right,
			TextColor3 = Theme.TextDim,
			MaxTextSize = 17,
			Parent = line,
		})
	end

	local collection = Research.collectionCount(State.discovered())
	local _, shopButton = card(
		researchContent,
		nextOrder(),
		"🧪 Collection : " .. collection .. " / " .. #Research.Scientists,
		"5 paquets de 5 scientifiques à la Boutique, entre la station et l'Arène."
	)
	shopButton.Text = "Voir les paquets"
	Widgets.onClick(shopButton, function()
		Hud.open("Recruit")
	end)

	section(researchContent, "Avancées scientifiques", nextOrder())
	local done = State.techsDone()
	local current = State.get("ResearchCurrent")
	local progress = State.number("ResearchProgress")
	for _, tech in Research.Techs do
		local line = row(researchContent, nextOrder(), 62)
		local isDone = done[tech.id] == true
		local isCurrent = current == tech.id
		local available = Research.isAvailable(tech.id, done)
		local status: string
		if isDone then
			status = "✅ Terminée"
		elseif isCurrent then
			local left = math.max(0, tech.cost - progress)
			status = "⏳ " .. math.floor(progress / tech.cost * 100) .. " %" .. (if rate > 0 then " · reste " .. duration(left / rate) else "")
		elseif available then
			status = Format.number(tech.cost) .. " PR" .. (if rate > 0 then " · ≈ " .. duration(tech.cost / rate) else "")
		else
			local needs = {}
			for _, requirement in tech.requires do
				if not done[requirement] then
					table.insert(needs, Research.TechById[requirement].name)
				end
			end
			status = "🔒 Après : " .. table.concat(needs, ", ")
		end
		if isCurrent then
			line.BackgroundColor3 = Theme.tint(Theme.Info, 0.82)
		end
		Widgets.label({
			Text = (if isDone then "✅ " elseif isCurrent then "🔬 " else "") .. tech.name,
			Font = Theme.FontBold,
			Size = UDim2.new(0.66, 0, 0, 24),
			Position = UDim2.fromOffset(10, 4),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = if isDone or available or isCurrent then Theme.Text else Theme.TextDim,
			MaxTextSize = 18,
			Parent = line,
		})
		Widgets.label({
			Text = tech.description .. "  ·  " .. status,
			Size = UDim2.new(0.66, 0, 0, 28),
			Position = UDim2.fromOffset(10, 30),
			TextScaled = false,
			TextSize = 14,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextColor3 = Theme.TextDim,
			Parent = line,
		})
		if available and not isCurrent then
			local choose = Widgets.button("Rechercher", Theme.Accent, {
				Size = UDim2.new(0.3, 0, 0, 40),
				Position = UDim2.new(0.68, 0, 0.5, -20),
				Parent = line,
			})
			Widgets.onClick(choose, function()
				Net.get("SetResearch"):FireServer(tech.id)
			end)
		end
	end
	paragraph(
		researchContent,
		"⚠️ Piller une base adverse vole aussi " .. math.floor(Research.raidPercent * 100)
			.. " % de sa recherche en cours : une fois ramenés chez toi, ces points vont à TA recherche en cours "
			.. "(celle choisie au moment du braquage). Et inversement !",
		nextOrder()
	)
end

-- Boutique de scientifiques ---------------------------------------------------------------------------------

local recruitContent: ScrollingFrame

-- Le joueur est-il à la boutique (même règle que le serveur) ?
local function isAtShop(): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return false
	end
	local x, z = Config.shopCenter()
	local flat = Vector3.new(root.Position.X - x, 0, root.Position.Z - z)
	return flat.Magnitude <= Config.Shop.radius + Config.Shop.reach
end

local function renderRecruit()
	clear(recruitContent)
	local order = 0
	local function nextOrder()
		order += 1
		return order
	end
	if not State.plot then
		paragraph(recruitContent, "Revendique une base pour recruter des scientifiques.", nextOrder(), Theme.Text)
		return
	end
	local discovered = State.discovered()
	local credits = State.number("Credits")
	local rebirths = State.number("Rebirths")
	local atShop = isAtShop()
	paragraph(
		recruitContent,
		"Chaque paquet contient 5 scientifiques : tu en reçois UN au hasard. Plus il est rare, plus il travaille vite. "
			.. "Collection : " .. Research.collectionCount(discovered) .. " / " .. #Research.Scientists .. ".",
		nextOrder(),
		Theme.Text
	)
	if not atShop then
		local _, go = card(
			recruitContent,
			nextOrder(),
			"📍 Tu n'es pas à la boutique",
			"Pour acheter, va à la Boutique de scientifiques (entre la station et l'Arène) ou téléporte-toi."
		)
		go.Text = "🧪 Y aller"
		Widgets.onClick(go, function()
			Net.get("Travel"):FireServer("shop")
		end)
	end

	for _, pack in Research.Packs do
		local cost = Research.packCost(pack, rebirths)
		local color = Color3.fromRGB(pack.color[1], pack.color[2], pack.color[3])
		local frame, button = card(recruitContent, nextOrder(), "🧪 " .. pack.name, pack.description)
		frame.BackgroundColor3 = Theme.PanelLight
		new("UIStroke", { Color = color, Thickness = 2, Parent = frame })
		button.Text = if atShop then "Ouvrir · " .. Format.cost(cost) else Format.cost(cost)
		Widgets.setEnabled(button, atShop and credits >= cost)
		Widgets.onClick(button, function()
			Net.get("RollScientist"):FireServer(pack.id)
		end)
		for _, kind in pack.scientists do
			local rarity = Research.RarityById[kind.rarity]
			local known = discovered[kind.id] == true
			local line = row(recruitContent, nextOrder(), 30)
			Widgets.label({
				Text = (if known then "👩‍🔬 " .. kind.name else "❔ ???") .. "  —  " .. rarity.name,
				Size = UDim2.new(0.62, 0, 1, -6),
				Position = UDim2.fromOffset(14, 3),
				TextXAlignment = Enum.TextXAlignment.Left,
				TextColor3 = if known then rarityColor(rarity.id) else Theme.TextDim,
				MaxTextSize = 16,
				Parent = line,
			})
			Widgets.label({
				Text = rarity.chance .. " %  ·  " .. Research.speedText(kind.speed) .. " PR/s",
				Size = UDim2.new(0.34, 0, 1, -6),
				Position = UDim2.new(0.64, 0, 0, 3),
				TextXAlignment = Enum.TextXAlignment.Right,
				TextColor3 = rarityColor(rarity.id),
				MaxTextSize = 16,
				Parent = line,
			})
		end
	end
	paragraph(
		recruitContent,
		"Labo plein (" .. Research.maxScientists .. " places) ? Un nouveau scientifique prend la place du plus lent. "
			.. "S'il est plus lent que tous les autres, il repart et " .. math.floor(Research.dismissRefund * 100)
			.. " % du paquet sont remboursés. Les scientifiques restent après un saut hyperespace.",
		nextOrder()
	)
end

-- Initialisation -----------------------------------------------------------------------------------------

local renderers: { [string]: () -> () } = {}

function Panels.init()
	teamContent = select(2, Hud.createModal("Team", "👥 Équipe"))
	combatContent = select(2, Hud.createModal("Combat", "⚔️ Combat", 500))
	researchContent = select(2, Hud.createModal("Research", "🔬 Recherche", 540))
	recruitContent = select(2, Hud.createModal("Recruit", "🧪 Boutique de scientifiques", 560))
	shopContent = select(2, Hud.createModal("Shop", "🛒 Boutique"))
	rebirthContent = select(2, Hud.createModal("Rebirth", "🚀 Hyperespace", 420))
	settingsContent = select(2, Hud.createModal("Settings", "⚙️ Réglages", 360))
	renderers = {
		Team = renderTeam,
		Combat = renderCombat,
		Research = renderResearch,
		Recruit = renderRecruit,
		Shop = renderShop,
		Rebirth = renderRebirth,
		Settings = renderSettings,
	}

	Hud.Opened:Connect(function(name)
		local render = renderers[name]
		if render then
			render()
		end
	end)

	-- garde la fenêtre ouverte à jour
	local pending = false
	local function rerender()
		if pending then
			return
		end
		pending = true
		task.delay(0.3, function()
			pending = false
			for name, render in renderers do
				if Hud.isOpen(name) then
					render()
				end
			end
		end)
	end
	State.Changed:Connect(function(name)
		if name ~= "Credits" and name ~= "IncomePerSec" and name ~= "Vault" and name ~= "ResearchProgress" then
			rerender()
		elseif name == "Credits" and Hud.isOpen("Recruit") then
			rerender() -- crédits pour les paquets
		elseif Hud.isOpen("Research") and name ~= "Vault" then
			rerender() -- progression de la recherche
		end
	end)
	-- la boutique se met à jour quand on entre dans la zone d'achat ou qu'on en sort
	task.spawn(function()
		local wasAtShop = false
		while true do
			task.wait(0.5)
			local atShop = isAtShop()
			if atShop ~= wasAtShop then
				wasAtShop = atShop
				if Hud.isOpen("Recruit") then
					rerender()
				end
			end
		end
	end)
	-- les présentoirs de la boutique ouvrent la fenêtre
	task.spawn(function()
		local world = Workspace:WaitForChild("World", 30)
		local shop = world and world:WaitForChild("ScientistShop", 30)
		if not shop then
			return
		end
		local function hook(prompt: Instance)
			if prompt:IsA("ProximityPrompt") and prompt.Name == "PackPrompt" then
				prompt.Triggered:Connect(function()
					Hud.open("Recruit")
				end)
			end
		end
		for _, descendant in shop:GetDescendants() do
			hook(descendant)
		end
		shop.DescendantAdded:Connect(hook)
	end)
	Players.PlayerAdded:Connect(rerender)
	Players.PlayerRemoving:Connect(rerender)
	for _, plot in State.allPlots() do
		plot.AttributeChanged:Connect(function(name)
			if name == "PartnerUserId" or name == "HostUserId" then
				rerender()
			end
		end)
		-- le terminal du centre de recherche ouvre la fenêtre Recherche
		local static = plot:FindFirstChild("Static")
		local lab = static and static:FindFirstChild("ResearchLab")
		local screen = lab and lab:FindFirstChild("Screen")
		local prompt = screen and screen:FindFirstChild("LabPrompt")
		if prompt and prompt:IsA("ProximityPrompt") then
			prompt.Triggered:Connect(function()
				if plot == State.plot then
					Hud.open("Research")
				end
			end)
		end
	end

	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(_, _, purchased)
		if purchased then
			rerender()
		end
	end)
end

return Panels
