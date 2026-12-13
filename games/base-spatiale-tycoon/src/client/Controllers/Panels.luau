--[[
	Panels — les fenêtres du menu : Équipe, Boutique, Hyperespace, Réglages.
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

-- Initialisation -----------------------------------------------------------------------------------------

local renderers: { [string]: () -> () } = {}

function Panels.init()
	teamContent = select(2, Hud.createModal("Team", "👥 Équipe"))
	shopContent = select(2, Hud.createModal("Shop", "🛒 Boutique"))
	rebirthContent = select(2, Hud.createModal("Rebirth", "🚀 Hyperespace", 420))
	settingsContent = select(2, Hud.createModal("Settings", "⚙️ Réglages", 360))
	renderers = {
		Team = renderTeam,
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
		if name ~= "Credits" and name ~= "IncomePerSec" then
			rerender()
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
	end

	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(_, _, purchased)
		if purchased then
			rerender()
		end
	end)
end

return Panels
