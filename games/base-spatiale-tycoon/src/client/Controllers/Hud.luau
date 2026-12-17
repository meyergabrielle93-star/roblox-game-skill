--[[
	Hud — interface principale : compteur de crédits et coffre, état du drapeau de l'Arène,
	boutons de téléportation (« Ma base », « Boutique »), bouton de Vengeance (après une élimination),
	menu latéral, bulle d'aide,
	zone de notifications, et gestion des fenêtres (une seule ouverte à la fois).
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Format = require(Shared.Format)
local Monetization = require(Shared.Monetization)
local Net = require(Shared.Net)
local Research = require(Shared.Research)

local UI = script.Parent.Parent.UI
local Theme = require(UI.Theme)
local Widgets = require(UI.Widgets)
local State = require(script.Parent.State)
local Audio = require(script.Parent.Audio)

local new = Widgets.new
local player = Players.LocalPlayer

-- En haut à droite : petit encart des crédits, puis la barre du drapeau, puis les notifications.
-- En haut au milieu : boutons de téléportation, puis le bouton de Vengeance.
local MARGIN = 10
local STATS_WIDTH = 236
local TOP_HEIGHT = 112 -- hauteur de l'encart des crédits
local FLAG_HEIGHT = 24 -- barre du drapeau, sous l'encart
local TRAVEL_HEIGHT = 30 -- boutons de téléportation (compacts)
local REVENGE_HEIGHT = 42 -- bouton de Vengeance, sous les boutons de téléportation

local Hud = {}

Hud.gui = nil :: ScreenGui?
Hud.toastArea = nil :: Frame?
local scales: { UIScale } = {}
local modals: { [string]: Frame } = {}
local menuButtons: { [string]: TextButton } = {}
local openName: string? = nil
local labels: { [string]: TextLabel } = {}
local hintFrame: Frame
local hintLabel: TextLabel
local flagFrame: Frame
local flagFill: Frame
local flagLabel: TextLabel
local travelFrame: Frame
local travelButtons: { [string]: TextButton } = {}
local revengeButton: TextButton
local toastFrame: Frame
local banner: GuiObject? = nil -- bandeau des événements de l'Arène (EventBanner), sous les boutons de téléportation
local bannerHeight = 0

-- Mise à l'échelle selon la taille de l'écran (téléphone -> écran large).
local function currentScale(): number
	local camera = Workspace.CurrentCamera
	if not camera then
		return 1
	end
	local size = camera.ViewportSize
	return math.clamp(math.min(size.X / 1150, size.Y / 680), 0.55, 1.15)
end

function Hud.scaled(frame: GuiObject)
	local scale = new("UIScale", { Scale = currentScale(), Parent = frame })
	table.insert(scales, scale)
end

local function updateScales()
	local value = currentScale()
	for _, scale in scales do
		scale.Scale = value
	end
end

-- Fenêtres ---------------------------------------------------------------------------------------

-- Neige posée sur le bord haut d'un cadre (petits bourrelets blancs et stalactites).
function Hud.addSnowCap(frame: GuiObject)
	local cap = new("Frame", {
		Name = "SnowCap",
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 20, 0, -11),
		Size = UDim2.new(1, -40, 0, 22),
		ZIndex = frame.ZIndex + 2,
		Parent = frame,
	})
	-- motif fixe (pas d'aléatoire) : largeur relative de chaque bourrelet, et stalactite ou non
	local pattern = { 0.11, 0.08, 0.13, 0.07, 0.1, 0.12, 0.08, 0.11, 0.09, 0.11 }
	local x = 0
	for index, width in pattern do
		local lump = new("Frame", {
			BackgroundColor3 = Theme.Snow,
			BorderSizePixel = 0,
			Position = UDim2.new(x, 0, 0, if index % 3 == 0 then 3 else 0),
			Size = UDim2.new(width + 0.02, 0, 0, 18),
			ZIndex = cap.ZIndex,
			Parent = cap,
		}, { Widgets.corner(9) })
		new("Frame", { -- ombre bleutée sous la neige
			BackgroundColor3 = Theme.SnowShadow,
			BorderSizePixel = 0,
			Position = UDim2.new(0, 4, 1, -3),
			Size = UDim2.new(1, -8, 0, 4),
			ZIndex = cap.ZIndex - 1,
			Parent = lump,
		}, { Widgets.corner(2) })
		if index % 2 == 1 then
			new("Frame", { -- stalactite
				BackgroundColor3 = Theme.Snow,
				BorderSizePixel = 0,
				Position = UDim2.new(0.5, 0, 1, -4),
				Size = UDim2.fromOffset(6, 8 + (index * 5) % 9),
				ZIndex = cap.ZIndex,
				Parent = lump,
			}, { Widgets.corner(3) })
		end
		x += width
	end
	return cap
end

-- Cadre doux commun (fond crème, contour lilas, halo blanc).
function Hud.styleFrame(frame: GuiObject, snow: boolean?)
	Widgets.corner(Theme.Corner).Parent = frame
	new("UIStroke", {
		Name = "Outline",
		Color = Theme.Stroke,
		Thickness = 3,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Parent = frame,
	})
	if snow then
		Hud.addSnowCap(frame)
	end
end

function Hud.createModal(name: string, title: string, height: number?, width: number?): (Frame, ScrollingFrame)
	local frame = new("Frame", {
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(width or 500, height or 460),
		BackgroundColor3 = Theme.Panel,
		Visible = false,
		ZIndex = 10,
		Parent = Hud.gui,
	})
	Hud.styleFrame(frame, true)
	Hud.scaled(frame)
	Widgets.title({
		Name = "Title",
		Text = title,
		Size = UDim2.new(1, -80, 0, 40),
		Position = UDim2.fromOffset(20, 14),
		TextXAlignment = Enum.TextXAlignment.Left,
		MaxTextSize = 30,
		Parent = frame,
	})
	local close = Widgets.button("✕", Theme.Pink, {
		Name = "Close",
		Size = UDim2.fromOffset(40, 40),
		Position = UDim2.new(1, -30, 0, -10),
		ZIndex = 14,
		Parent = frame,
	})
	close.TextColor3 = Theme.TextOnColor
	close.BackgroundColor3 = Theme.tint(Theme.Pink, 0.35)
	local closeCorner = close:FindFirstChildOfClass("UICorner")
	if closeCorner then
		closeCorner.CornerRadius = UDim.new(0.5, 0)
	end
	local closeOutline = close:FindFirstChild("Outline")
	if closeOutline and closeOutline:IsA("UIStroke") then
		closeOutline.Color = Theme.Ink
	end
	Widgets.onClick(close, function()
		Hud.close()
	end)
	local content = new("ScrollingFrame", {
		Name = "Content",
		Position = UDim2.fromOffset(16, 62),
		Size = UDim2.new(1, -32, 1, -76),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		ScrollBarImageColor3 = Theme.Stroke,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		Parent = frame,
	}, {
		Widgets.list(8),
		new("UIPadding", { PaddingRight = UDim.new(0, 10), PaddingBottom = UDim.new(0, 8) }),
	})
	modals[name] = frame
	return frame, content
end

local openedEvent = Instance.new("BindableEvent")
Hud.Opened = openedEvent.Event -- (name)

function Hud.open(name: string)
	if Hud.tutorialMode and name ~= "Settings" then
		return -- pendant le tutoriel, seuls les réglages s'ouvrent
	end
	if not Hud.isOpen(name) then
		Audio.play("MenuOpen")
	end
	for modalName, frame in modals do
		frame.Visible = modalName == name
	end
	openName = name
	openedEvent:Fire(name)
end

function Hud.close()
	for _, frame in modals do
		frame.Visible = false
	end
	openName = nil
end

function Hud.toggle(name: string)
	if openName == name then
		Hud.close()
	else
		Hud.open(name)
	end
end

function Hud.isOpen(name: string): boolean
	return openName == name
end

-- Bulle d'aide en bas de l'écran -----------------------------------------------------------------

-- Mode tutoriel : on cache le menu, l'encart des crédits, le drapeau, la téléportation et la bulle d'aide
-- (le tutoriel a son propre affichage). Les notifications restent visibles.
Hud.tutorialMode = false
function Hud.setTutorialMode(on: boolean)
	Hud.tutorialMode = on
	local gui = Hud.gui
	if not gui then
		return
	end
	for _, name in { "Menu", "Credits", "Travel", "EventBanner" } do
		local frame = gui:FindFirstChild(name)
		if frame and frame:IsA("GuiObject") then
			frame.Visible = not on
		end
	end
	if on then
		flagFrame.Visible = false
		hintFrame.Visible = false
		Hud.close()
	end
end

function Hud.setHint(text: string?)
	if text and text ~= "" and not Hud.tutorialMode then
		hintLabel.Text = text
		hintFrame.Visible = true
	else
		hintFrame.Visible = false
	end
end

-- Affichage des crédits -----------------------------------------------------------------------------

local function refresh()
	if not State.plot then
		labels.credits.Text = "—"
		labels.income.Text = "Pas encore de base"
		labels.team.Text = "Prends une base libre"
		labels.vault.Text = ""
		labels.research.Text = ""
		Widgets.paint(menuButtons.Rebirth, Theme.PanelLight)
		return
	end
	local techId = State.get("ResearchCurrent")
	local tech = if typeof(techId) == "string" then Research.TechById[techId] else nil
	local rate = State.number("ResearchRate")
	if tech then
		labels.research.Text = "🔬 "
			.. tech.name
			.. " "
			.. math.floor(State.number("ResearchProgress") / tech.cost * 100)
			.. " % · "
			.. Research.speedText(rate)
			.. " PR/s"
	elseif rate <= 0 then
		labels.research.Text = "Aucun scientifique"
	else
		labels.research.Text = "Choisis une recherche"
	end
	labels.credits.Text = Format.credits(State.number("Credits"))
	local vault, capacity = State.number("Vault"), State.number("VaultCapacity")
	local full = capacity > 0 and vault >= capacity
	labels.vault.Text = "Coffre "
		.. Format.number(vault)
		.. " / "
		.. Format.number(capacity)
		.. (if full then " · plein" else "")
	labels.vault.TextColor3 = if full then Theme.Danger else Theme.Gold
	local parts = {
		"+" .. Format.number(State.number("IncomePerSec")) .. "/s",
		Format.multiplier(math.max(1, State.number("Multiplier"))),
	}
	local boostLeft = State.number("BoostUntil") - Workspace:GetServerTimeNow()
	if boostLeft > 0 then
		table.insert(parts, "⚡ " .. Format.duration(boostLeft))
	end
	-- (bonus duo et drapeau : déjà compris dans le multiplicateur ; le drapeau a sa propre barre)
	labels.income.Text = table.concat(parts, "  ·  ")
	local status = State.get("Status")
	local team = State.get("TeamName") or ""
	if status == "loading" then
		labels.team.Text = "Chargement..."
	else
		labels.team.Text = "Base " .. tostring(State.get("PlotId")) .. " · " .. team
	end
	Widgets.paint(menuButtons.Rebirth, if State.get("CanRebirth") == true then Theme.Gold else Theme.PanelLight)
end
Hud.refresh = refresh

-- État du drapeau de l'Arène (sous le compteur) -------------------------------------------------------

local function teamNameOf(plotId: number): (string, Color3?)
	local model = State.getPlotModel(plotId)
	if not model then
		return "?", nil
	end
	local name = model:GetAttribute("TeamName")
	local floor = model.PrimaryPart
	local text = if typeof(name) == "string" and name ~= "" then name else "Base " .. plotId
	local static = model:FindFirstChild("Static")
	local claim = static and static:FindFirstChild("ClaimPad")
	local color = if claim and claim:IsA("BasePart") then claim.Color elseif floor then floor.Color else nil
	return text, color
end

local function refreshFlag()
	local arena = State.arena()
	if not arena or Hud.tutorialMode then
		flagFrame.Visible = false
		return
	end
	flagFrame.Visible = true
	local ownerId = arena:GetAttribute("OwnerPlotId")
	local captureId = arena:GetAttribute("CapturePlotId")
	local progress = arena:GetAttribute("CaptureProgress")
	local contested = arena:GetAttribute("Contested") == true
	local myId = player:GetAttribute("PlotId")
	local text: string
	local prize = if arena:GetAttribute("Prize") == "tree" then "Sapin" else "Drapeau"
	if typeof(ownerId) == "number" and ownerId ~= 0 then
		local name = teamNameOf(ownerId)
		text = prize .. " : " .. (if ownerId == myId then "ton équipe" else name)
	else
		text = prize .. " libre"
	end
	if contested then
		text ..= "  ·  ⚔️ contesté"
	elseif typeof(captureId) == "number" and captureId ~= 0 then
		local name, color = teamNameOf(captureId)
		text ..= "  ·  capture : " .. (if captureId == myId then "toi" else name)
		flagFill.BackgroundColor3 = color or Theme.Accent
	end
	flagLabel.Text = text
	flagFill.Size = UDim2.fromScale(if typeof(progress) == "number" then math.clamp(progress, 0, 1) else 0, 1)
end

-- Boutons de téléportation ---------------------------------------------------------------------------

local TRAVEL_TEXT = { base = "Ma base", shop = "Boutique" }

local function refreshTravel()
	local readyAt = player:GetAttribute("TravelReadyAt")
	local left = if typeof(readyAt) == "number" then readyAt - Workspace:GetServerTimeNow() else 0
	for destination, button in travelButtons do
		local enabled = left <= 0 and (destination ~= "base" or State.plot ~= nil)
		Widgets.setEnabled(button, enabled)
		button.Text = if left > 0 then TRAVEL_TEXT[destination] .. " · " .. math.ceil(left) .. " s" else TRAVEL_TEXT[destination]
	end
end
Hud.refreshTravel = refreshTravel

-- Bouton de Vengeance : visible pendant quelques minutes après avoir été éliminé par un joueur,
-- caché pendant un mini-jeu de l'Arène (le délai est en pause, attribut RevengePaused).
local function refreshRevenge()
	local product = Monetization.productByKey("Revenge")
	local target = player:GetAttribute("RevengeTarget")
	local untilTime = player:GetAttribute("RevengeUntil")
	local left = if typeof(untilTime) == "number" then untilTime - Workspace:GetServerTimeNow() else 0
	local paused = player:GetAttribute("RevengePaused") == true
	local visible = product ~= nil and product.id ~= 0 and typeof(target) == "string" and left > 0 and not paused
	revengeButton.Visible = visible
	if visible then
		local seconds = math.ceil(left)
		revengeButton.Text = string.format("Vengeance : %s · %d:%02d", tostring(target), seconds // 60, seconds % 60)
	end
end
Hud.refreshRevenge = refreshRevenge

-- Empile les éléments du haut selon l'échelle de l'écran :
-- à droite l'encart, le drapeau puis les notifications ; au milieu les boutons puis la Vengeance.
local function layoutTop()
	if not toastFrame then
		return -- pas encore construit
	end
	local scale = currentScale()
	flagFrame.Position = UDim2.new(1, -MARGIN, 0, MARGIN + (TOP_HEIGHT + 6) * scale)
	toastFrame.Position = UDim2.new(1, -MARGIN, 0, MARGIN + (TOP_HEIGHT + 6 + FLAG_HEIGHT + 10) * scale)
	travelFrame.Position = UDim2.new(0.5, 0, 0, MARGIN)
	local below = MARGIN + (TRAVEL_HEIGHT + 6) * scale
	if banner then
		banner.Position = UDim2.new(0.5, 0, 0, below)
		if banner.Visible and bannerHeight > 0 then
			below += (bannerHeight + 6) * scale
		end
	end
	revengeButton.Position = UDim2.new(0.5, 0, 0, below + 2 * scale)
end

-- Bandeau des événements : placé sous les boutons de téléportation, le bouton de Vengeance en dessous.
function Hud.attachBanner(frame: GuiObject)
	banner = frame
	Hud.scaled(frame)
	layoutTop()
end

function Hud.setBannerHeight(height: number)
	if height ~= bannerHeight then
		bannerHeight = height
		layoutTop()
	end
end

-- Construction --------------------------------------------------------------------------------------

function Hud.init()
	local gui = new("ScreenGui", {
		Name = "BaseSpatialeUI",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Parent = player:WaitForChild("PlayerGui"),
	})
	Hud.gui = gui
	-- la liste des joueurs de Roblox s'affiche aussi en haut à droite : masquée pour laisser la place à l'encart
	if not Config.ShowPlayerList then
		pcall(function()
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
		end)
	end

	-- Encart des crédits (coin en haut à droite, compact)
	local top = new("Frame", {
		Name = "Credits",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -MARGIN, 0, MARGIN),
		Size = UDim2.fromOffset(STATS_WIDTH, TOP_HEIGHT),
		BackgroundColor3 = Theme.Panel,
		BackgroundTransparency = 0.06,
		Parent = gui,
	}, {
		Widgets.corner(16),
		Widgets.stroke(Theme.Stroke, 2.5, 0),
		Widgets.list(0),
		new("UIPadding", { PaddingTop = UDim.new(0, 4) }),
	})
	Hud.scaled(top)
	labels.credits = Widgets.label({
		Text = "—",
		Font = Theme.FontBlack,
		TextColor3 = Theme.Gold,
		Size = UDim2.new(1, -16, 0, 30),
		MaxTextSize = 28,
		LayoutOrder = 1,
		Parent = top,
	})
	labels.income = Widgets.label({
		Text = "",
		TextColor3 = Theme.Text,
		Size = UDim2.new(1, -16, 0, 19),
		MaxTextSize = 16,
		LayoutOrder = 2,
		Parent = top,
	})
	labels.vault = Widgets.label({
		Name = "Vault",
		Text = "",
		TextColor3 = Theme.Gold,
		Size = UDim2.new(1, -16, 0, 19),
		MaxTextSize = 15,
		LayoutOrder = 3,
		Parent = top,
	})
	labels.research = Widgets.label({
		Name = "Research",
		Text = "",
		TextColor3 = Theme.Info,
		Size = UDim2.new(1, -16, 0, 19),
		MaxTextSize = 15,
		LayoutOrder = 4,
		Parent = top,
	})
	labels.team = Widgets.label({
		Text = "",
		TextColor3 = Theme.Accent,
		Size = UDim2.new(1, -16, 0, 18),
		MaxTextSize = 14,
		LayoutOrder = 5,
		Parent = top,
	})

	-- Drapeau de l'Arène (sous l'encart des crédits)
	flagFrame = new("Frame", {
		Name = "Flag",
		AnchorPoint = Vector2.new(1, 0),
		Size = UDim2.fromOffset(STATS_WIDTH, FLAG_HEIGHT),
		BackgroundColor3 = Theme.Panel,
		BackgroundTransparency = 0.06,
		ClipsDescendants = true,
		Parent = gui,
	}, { Widgets.corner(12), Widgets.stroke(Theme.Stroke, 2, 0) })
	Hud.scaled(flagFrame)
	flagFill = new("Frame", {
		Name = "Progress",
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = Theme.Accent,
		BackgroundTransparency = 0.55,
		BorderSizePixel = 0,
		Parent = flagFrame,
	}, { Widgets.corner(10) })
	flagLabel = Widgets.label({
		Name = "FlagLabel",
		Text = "",
		Size = UDim2.new(1, -12, 1, -6),
		Position = UDim2.fromOffset(6, 3),
		TextColor3 = Theme.Text,
		MaxTextSize = 14,
		ZIndex = 2,
		Parent = flagFrame,
	})

	-- Boutons de téléportation (en haut au milieu)
	travelFrame = new("Frame", {
		Name = "Travel",
		AnchorPoint = Vector2.new(0.5, 0),
		Size = UDim2.fromOffset(260, TRAVEL_HEIGHT),
		BackgroundTransparency = 1,
		Parent = gui,
	}, {
		new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			Padding = UDim.new(0, 8),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	Hud.scaled(travelFrame)
	for index, entry in { { key = "base", color = Theme.Accent }, { key = "shop", color = Theme.Pink } } do
		local button = Widgets.button(TRAVEL_TEXT[entry.key], entry.color, {
			Name = "Travel_" .. entry.key,
			Size = UDim2.new(0, 124, 1, 0),
			LayoutOrder = index,
			Parent = travelFrame,
		})
		-- texte plus petit et marges fines : boutons compacts
		local constraint = button:FindFirstChildOfClass("UITextSizeConstraint")
		if constraint then
			constraint.MaxTextSize = 15
		end
		local padding = button:FindFirstChildOfClass("UIPadding")
		if padding then
			padding.PaddingTop = UDim.new(0, 5)
			padding.PaddingBottom = UDim.new(0, 5)
			padding.PaddingLeft = UDim.new(0, 6)
			padding.PaddingRight = UDim.new(0, 6)
		end
		Widgets.onClick(button, function()
			Net.get("Travel"):FireServer(entry.key)
		end)
		travelButtons[entry.key] = button
	end

	-- Vengeance (sous les boutons de téléportation) : produit Robux, foudroie son dernier tueur
	revengeButton = Widgets.button("Vengeance", Theme.Accent, {
		Name = "Revenge",
		AnchorPoint = Vector2.new(0.5, 0),
		Size = UDim2.fromOffset(330, REVENGE_HEIGHT),
		Visible = false,
		Parent = gui,
	})
	Hud.scaled(revengeButton)
	Widgets.onClick(revengeButton, function()
		local product = Monetization.productByKey("Revenge")
		if product and product.id ~= 0 then
			MarketplaceService:PromptProductPurchase(player, product.id)
		end
	end)
	player:GetAttributeChangedSignal("RevengeTarget"):Connect(refreshRevenge)
	player:GetAttributeChangedSignal("RevengeUntil"):Connect(refreshRevenge)
	player:GetAttributeChangedSignal("RevengePaused"):Connect(refreshRevenge)
	refreshRevenge()

	layoutTop()
	player:GetAttributeChangedSignal("TravelReadyAt"):Connect(refreshTravel)
	State.Changed:Connect(function(name)
		if name == "Plot" then
			refreshTravel()
		end
	end)
	task.spawn(function()
		while true do
			task.wait(0.5)
			refreshTravel()
			refreshRevenge()
		end
	end)
	refreshTravel()

	-- Menu latéral (gauche)
	local menu = new("Frame", {
		Name = "Menu",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 10, 0.5, 0),
		Size = UDim2.fromOffset(176, 9 * 56),
		BackgroundTransparency = 1,
		Parent = gui,
	}, { Widgets.list(10) })
	Hud.scaled(menu)
	local entries = {
		{ key = "Season", text = "🎄  Saison" },
		{ key = "Rewards", text = "🎁  Récompenses" },
		{ key = "Team", text = "👥  Équipe" },
		{ key = "Combat", text = "⚔️  Combat" },
		{ key = "Research", text = "🔬  Recherche" },
		{ key = "Shop", text = "🛒  Boutique" },
		{ key = "Rebirth", text = "🚀  Hyperespace" },
		{ key = "Settings", text = "⚙️  Réglages" },
		{ key = "Report", text = "📝  Signaler" },
	}
	for index, entry in entries do
		local button = Widgets.button(entry.text, Theme.PanelLight, {
			Name = entry.key,
			Size = UDim2.new(1, 0, 0, 46),
			LayoutOrder = index,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = menu,
		})
		Widgets.onClick(button, function()
			Hud.toggle(entry.key)
		end)
		menuButtons[entry.key] = button
	end
	Hud.menuButtons = menuButtons

	-- Bulle d'aide (bas, centre)
	hintFrame = new("Frame", {
		Name = "Hint",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -16),
		Size = UDim2.fromOffset(560, 44),
		BackgroundColor3 = Theme.Panel,
		BackgroundTransparency = 0.06,
		Visible = false,
		Parent = gui,
	}, { Widgets.corner(22), Widgets.stroke(Theme.Stroke, 2.5, 0) })
	Hud.scaled(hintFrame)
	hintLabel = Widgets.label({
		Text = "",
		Size = UDim2.new(1, -24, 1, -12),
		Position = UDim2.fromOffset(12, 6),
		TextColor3 = Theme.Text,
		MaxTextSize = 20,
		Parent = hintFrame,
	})

	-- Zone des notifications (droite, sous l'encart et le drapeau)
	local toastArea = new("Frame", {
		Name = "Toasts",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -MARGIN, 0, 170),
		Size = UDim2.fromOffset(340, 400),
		BackgroundTransparency = 1,
		Parent = gui,
	}, {
		new("UIListLayout", {
			Padding = UDim.new(0, 6),
			HorizontalAlignment = Enum.HorizontalAlignment.Right,
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	Hud.scaled(toastArea)
	Hud.toastArea = toastArea
	toastFrame = toastArea
	layoutTop()

	local camera = Workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			updateScales()
			layoutTop()
		end)
	end

	task.spawn(function()
		local world = Workspace:WaitForChild("World", 30)
		local arena = world and world:WaitForChild("Arena", 30)
		if arena then
			arena.AttributeChanged:Connect(refreshFlag)
		end
		refreshFlag()
	end)
	State.Changed:Connect(function(name)
		if name == "Plot" or name == "TeamName" then
			refreshFlag()
		end
	end)
	refreshFlag()

	State.Changed:Connect(refresh)
	refresh()

	-- le minuteur de surcharge s'actualise chaque seconde
	task.spawn(function()
		while true do
			task.wait(1)
			if State.number("BoostUntil") > 0 then
				refresh()
			end
		end
	end)

	-- petit "pop" du compteur quand les crédits augmentent beaucoup d'un coup
	local lastCredits = 0
	State.Changed:Connect(function(name)
		if name ~= "Credits" then
			return
		end
		local credits = State.number("Credits")
		if credits > lastCredits * 1.2 + 50 then
			local scale = labels.credits:FindFirstChildOfClass("UIScale") or new("UIScale", { Parent = labels.credits })
			scale.Scale = 1.15
			TweenService:Create(scale, TweenInfo.new(0.25), { Scale = 1 }):Play()
		end
		lastCredits = credits
	end)
end

return Hud
