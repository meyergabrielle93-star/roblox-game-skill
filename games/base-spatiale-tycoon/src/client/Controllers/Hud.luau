--[[
	Hud — interface principale : compteur de crédits, menu latéral, bulle d'aide,
	zone de notifications, et gestion des fenêtres (une seule ouverte à la fois).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Format = require(Shared.Format)

local UI = script.Parent.Parent.UI
local Theme = require(UI.Theme)
local Widgets = require(UI.Widgets)
local State = require(script.Parent.State)

local new = Widgets.new
local player = Players.LocalPlayer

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

function Hud.createModal(name: string, title: string, height: number?): (Frame, ScrollingFrame)
	local frame = new("Frame", {
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(500, height or 460),
		BackgroundColor3 = Theme.Panel,
		Visible = false,
		ZIndex = 10,
		Parent = Hud.gui,
	}, {
		Widgets.corner(16),
		Widgets.stroke(Theme.Accent, 2, 0.3),
	})
	Hud.scaled(frame)
	Widgets.label({
		Text = title,
		Font = Theme.FontBlack,
		TextColor3 = Theme.Accent,
		Size = UDim2.new(1, -70, 0, 44),
		Position = UDim2.fromOffset(18, 10),
		TextXAlignment = Enum.TextXAlignment.Left,
		MaxTextSize = 30,
		Parent = frame,
	})
	local close = Widgets.button("✕", Theme.Danger, {
		Size = UDim2.fromOffset(40, 40),
		Position = UDim2.new(1, -52, 0, 12),
		Parent = frame,
	})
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
		ScrollBarImageColor3 = Theme.Accent,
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

function Hud.setHint(text: string?)
	if text and text ~= "" then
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
		labels.team.Text = "Marche sur le cercle vert d'une base libre"
		menuButtons.Rebirth.BackgroundColor3 = Theme.PanelLight
		return
	end
	labels.credits.Text = Format.credits(State.number("Credits"))
	local parts = {
		"+" .. Format.number(State.number("IncomePerSec")) .. "/s",
		Format.multiplier(math.max(1, State.number("Multiplier"))),
	}
	local boostLeft = State.number("BoostUntil") - Workspace:GetServerTimeNow()
	if boostLeft > 0 then
		table.insert(parts, "⚡ " .. Format.duration(boostLeft))
	end
	if State.memberCount() >= Config.TeamSize then
		table.insert(parts, "Duo +" .. math.floor((Config.DuoBonus - 1) * 100 + 0.5) .. "%")
	end
	labels.income.Text = table.concat(parts, "  ·  ")
	local status = State.get("Status")
	local team = State.get("TeamName") or ""
	if status == "loading" then
		labels.team.Text = "Chargement de la base duo..."
	else
		labels.team.Text = "Base " .. tostring(State.get("PlotId")) .. " — " .. team
	end
	menuButtons.Rebirth.BackgroundColor3 = if State.get("CanRebirth") == true then Theme.Gold else Theme.PanelLight
end
Hud.refresh = refresh

-- Construction --------------------------------------------------------------------------------------

function Hud.init()
	local gui = new("ScreenGui", {
		Name = "BaseSpatialeUI",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Parent = player:WaitForChild("PlayerGui"),
	})
	Hud.gui = gui

	-- Compteur de crédits (haut, centre)
	local top = new("Frame", {
		Name = "Credits",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 8),
		Size = UDim2.fromOffset(400, 104),
		BackgroundColor3 = Theme.Background,
		BackgroundTransparency = 0.15,
		Parent = gui,
	}, {
		Widgets.corner(14),
		Widgets.stroke(Theme.Accent, 2, 0.4),
		Widgets.list(0),
		new("UIPadding", { PaddingTop = UDim.new(0, 6) }),
	})
	Hud.scaled(top)
	labels.credits = Widgets.label({
		Text = "—",
		Font = Theme.FontBlack,
		TextColor3 = Theme.Gold,
		Size = UDim2.new(1, -20, 0, 44),
		MaxTextSize = 40,
		LayoutOrder = 1,
		Parent = top,
	})
	labels.income = Widgets.label({
		Text = "",
		TextColor3 = Theme.Text,
		Size = UDim2.new(1, -20, 0, 24),
		MaxTextSize = 20,
		LayoutOrder = 2,
		Parent = top,
	})
	labels.team = Widgets.label({
		Text = "",
		TextColor3 = Theme.Accent,
		Size = UDim2.new(1, -20, 0, 22),
		MaxTextSize = 18,
		LayoutOrder = 3,
		Parent = top,
	})

	-- Menu latéral (gauche)
	local menu = new("Frame", {
		Name = "Menu",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 10, 0.5, 0),
		Size = UDim2.fromOffset(176, 4 * 56),
		BackgroundTransparency = 1,
		Parent = gui,
	}, { Widgets.list(10) })
	Hud.scaled(menu)
	local entries = {
		{ key = "Team", text = "👥  Équipe" },
		{ key = "Shop", text = "🛒  Boutique" },
		{ key = "Rebirth", text = "🚀  Hyperespace" },
		{ key = "Settings", text = "⚙️  Réglages" },
	}
	for index, entry in entries do
		local button = Widgets.button(entry.text, Theme.PanelLight, {
			Name = entry.key,
			Size = UDim2.new(1, 0, 0, 46),
			LayoutOrder = index,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = menu,
		})
		Widgets.stroke(Theme.Accent, 1.5, 0.5).Parent = button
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
		BackgroundColor3 = Theme.Background,
		BackgroundTransparency = 0.25,
		Visible = false,
		Parent = gui,
	}, { Widgets.corner(22), Widgets.stroke(Theme.Gold, 1.5, 0.4) })
	Hud.scaled(hintFrame)
	hintLabel = Widgets.label({
		Text = "",
		Size = UDim2.new(1, -24, 1, -12),
		Position = UDim2.fromOffset(12, 6),
		TextColor3 = Theme.Text,
		MaxTextSize = 20,
		Parent = hintFrame,
	})

	-- Zone des notifications (droite)
	local toastArea = new("Frame", {
		Name = "Toasts",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, 130),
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

	local camera = Workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScales)
	end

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
