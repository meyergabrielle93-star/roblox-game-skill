--[[
	Panels — les fenêtres du menu : Équipe, Combat, Recherche, Boutique, Hyperespace, Réglages.
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Format = require(Shared.Format)
local Items = require(Shared.Items)
local Monetization = require(Shared.Monetization)
local Net = require(Shared.Net)
local Weapons = require(Shared.Weapons)
local Research = require(Shared.Research)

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

local function card(parent: Instance, order: number, title: string, description: string): (Frame, TextButton)
	local frame = row(parent, order, 84)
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
		Size = UDim2.new(0.64, 0, 0, 46),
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

	section(shopContent, "Game passes (permanents)", nextOrder())
	for _, pass in Monetization.Passes do
		if pass.id == 0 then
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

	section(shopContent, "Bonus (pour ta base actuelle)", nextOrder())
	local income = State.number("IncomePerSec")
	for _, product in Monetization.Products do
		if product.id == 0 then
			continue
		end
		anything = true
		local description = product.description
		if product.kind == "credits" then
			description ..= "  (≈ " .. Format.credits(Monetization.creditPackAmount(product, income)) .. ")"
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
	section(rebirthContent, "Progression : " .. owned .. " / " .. #Items.List .. " constructions", 2)
	local bar = new("Frame", {
		Size = UDim2.new(1, 0, 0, 18),
		BackgroundColor3 = Theme.Background,
		LayoutOrder = 3,
		Parent = rebirthContent,
	}, { Widgets.corner(9) })
	new("Frame", {
		Size = UDim2.fromScale(math.clamp(owned / #Items.List, 0, 1), 1),
		BackgroundColor3 = Theme.Gold,
		Parent = bar,
	}, { Widgets.corner(9) })

	local ready = State.get("CanRebirth") == true
	local launch = Widgets.button(if ready then "🚀  LANCER LA FUSÉE" else "Fusée pas encore construite", Theme.Gold, {
		Size = UDim2.new(1, 0, 0, 56),
		LayoutOrder = 4,
		TextColor3 = Theme.Background,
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
}

local function renderSettings()
	clear(settingsContent)
	for index, setting in SETTINGS do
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
	paragraph(
		settingsContent,
		"Astuce : les bonus de duo, les game passes d'un coéquipier et les surcharges profitent à toute l'équipe !",
		#SETTINGS + 1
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

local function oddsText(pack: Research.Pack): string
	local parts = {}
	for _, rarity in Research.Rarities do
		local chance = pack.odds[rarity.id]
		if chance and chance > 0 then
			table.insert(parts, rarity.name .. " " .. chance .. " %")
		end
	end
	return table.concat(parts, " · ")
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
	section(researchContent, "Mon labo (" .. #scientists .. "/" .. Research.maxScientists .. ")  ·  " .. Format.number(rate) .. " PR/s", nextOrder())
	if #scientists == 0 then
		paragraph(
			researchContent,
			"Aucun scientifique pour l'instant. Ouvre un paquet ci-dessous : chaque scientifique produit des points de recherche (PR) "
				.. "pour débloquer des armes, des défenses et des bonus.",
			nextOrder(),
			Theme.Text
		)
	end
	for _, scientist in scientists do
		local rarity = Research.RarityById[scientist.rarity]
		if not rarity then
			continue
		end
		local line = row(researchContent, nextOrder(), 34)
		Widgets.label({
			Text = "👩‍🔬 " .. tostring(scientist.name) .. "  —  " .. rarity.name,
			Size = UDim2.new(0.7, 0, 1, -8),
			Position = UDim2.fromOffset(10, 4),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = rarityColor(rarity.id),
			MaxTextSize = 18,
			Parent = line,
		})
		Widgets.label({
			Text = rarity.speed .. " PR/s",
			Size = UDim2.new(0.26, 0, 1, -8),
			Position = UDim2.new(0.72, 0, 0, 4),
			TextXAlignment = Enum.TextXAlignment.Right,
			TextColor3 = Theme.TextDim,
			MaxTextSize = 17,
			Parent = line,
		})
	end

	section(researchContent, "Recruter (paquets)", nextOrder())
	local credits = State.number("Credits")
	local income = State.number("IncomePerSec")
	for _, pack in Research.Packs do
		local cost = Research.packCost(pack, income)
		local _, button = card(researchContent, nextOrder(), pack.name, pack.description .. "\nChances : " .. oddsText(pack))
		button.Text = Format.cost(cost)
		Widgets.setEnabled(button, credits >= cost)
		Widgets.onClick(button, function()
			Net.get("RollScientist"):FireServer(pack.id)
		end)
	end
	paragraph(
		researchContent,
		"Labo plein ? Un nouveau scientifique prend la place du moins bon. S'il est moins bon que tous les autres, "
			.. "il repart et " .. math.floor(Research.dismissRefund * 100) .. " % du paquet sont remboursés. "
			.. "Les scientifiques restent après un saut hyperespace.",
		nextOrder()
	)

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
			line.BackgroundColor3 = Color3.fromRGB(30, 70, 95)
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

-- Initialisation -----------------------------------------------------------------------------------------

local renderers: { [string]: () -> () } = {}

function Panels.init()
	teamContent = select(2, Hud.createModal("Team", "👥 Équipe"))
	combatContent = select(2, Hud.createModal("Combat", "⚔️ Combat", 500))
	researchContent = select(2, Hud.createModal("Research", "🔬 Recherche", 540))
	shopContent = select(2, Hud.createModal("Shop", "🛒 Boutique"))
	rebirthContent = select(2, Hud.createModal("Rebirth", "🚀 Hyperespace", 420))
	settingsContent = select(2, Hud.createModal("Settings", "⚙️ Réglages", 360))
	renderers = {
		Team = renderTeam,
		Combat = renderCombat,
		Research = renderResearch,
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
		elseif Hud.isOpen("Research") and name ~= "Vault" then
			rerender() -- prix des paquets (crédits) et progression de la recherche
		end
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
