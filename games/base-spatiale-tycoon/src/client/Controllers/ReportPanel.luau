--[[
	ReportPanel — fenêtre « 📝 Signaler » : le joueur envoie un bug ou une suggestion.

	Le formulaire est construit une seule fois (le texte tapé n'est jamais effacé par un rafraîchissement).
	Pour le créateur du jeu (attribut IsAdmin), une section « Rapports reçus » liste les derniers
	messages, avec un bouton pour supprimer ceux qui sont traités.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net)
local Reports = require(Shared.Reports)

local UI = script.Parent.Parent.UI
local Theme = require(UI.Theme)
local Widgets = require(UI.Widgets)
local Hud = require(script.Parent.Hud)

local new = Widgets.new
local player = Players.LocalPlayer

local ReportPanel = {}

local kind = "bug"
local kindButtons: { [string]: TextButton } = {}
local box: TextBox
local counter: TextLabel
local sendButton: TextButton
local cooldownLabel: TextLabel
local adminSection: Frame
local adminList: Frame
local adminTitle: TextLabel
local received: { any } = {}
local receivedTotal = 0

local function device(): string
	if UserInputService.VREnabled then
		return "vr"
	elseif UserInputService.GamepadEnabled and not UserInputService.KeyboardEnabled and not UserInputService.TouchEnabled then
		return "console"
	elseif UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		return "mobile"
	end
	return "pc"
end

local function cooldownLeft(): number
	local readyAt = player:GetAttribute("ReportReadyAt")
	return if typeof(readyAt) == "number" then readyAt - Workspace:GetServerTimeNow() else 0
end

-- Met à jour le compteur, les boutons de type et le bouton d'envoi.
local function refreshForm()
	local length = Reports.length(box.Text)
	counter.Text = length .. " / " .. Reports.maxLength
	counter.TextColor3 = if length < Reports.minLength then Theme.TextDim else Theme.Success
	for id, button in kindButtons do
		button.BackgroundColor3 = if id == kind then Theme.Accent else Theme.PanelLight
	end
	box.PlaceholderText = Reports.KindById[kind].placeholder
	local left = cooldownLeft()
	cooldownLabel.Visible = left > 0
	cooldownLabel.Text = if left > 0 then "Prochain envoi possible dans " .. math.ceil(left) .. " s" else ""
	Widgets.setEnabled(sendButton, left <= 0 and Reports.sanitize(box.Text) ~= nil)
end
ReportPanel.refreshForm = refreshForm

local function renderAdmin()
	adminSection.Visible = player:GetAttribute("IsAdmin") == true
	if not adminSection.Visible then
		return
	end
	adminTitle.Text = "📬 Rapports reçus (" .. receivedTotal .. ")"
	adminList:ClearAllChildren()
	Widgets.list(6).Parent = adminList
	if #received == 0 then
		Widgets.label({ Text = "Aucun rapport pour l'instant.", TextColor3 = Theme.TextDim, MaxTextSize = 16, Parent = adminList })
		return
	end
	for index, report in received do
		local entry = new("Frame", {
			Name = "Report",
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundColor3 = Theme.PanelLight,
			LayoutOrder = index,
			Parent = adminList,
		}, { Widgets.corner(10), Widgets.padding(8), Widgets.list(4) })
		local kindInfo = Reports.KindById[report.kind]
		Widgets.label({
			Text = string.format(
				"%s · %s · %s UTC · v%s · %s%s",
				if kindInfo then kindInfo.label else tostring(report.kind),
				tostring(report.name),
				Reports.dateText(tonumber(report.time) or 0),
				tostring(report.placeVersion),
				Reports.Devices[report.device] or tostring(report.device),
				if report.plotId then " · base " .. tostring(report.plotId) else ""
			),
			Size = UDim2.new(1, 0, 0, 18),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = if report.kind == "bug" then Theme.Danger else Theme.Gold,
			Font = Theme.FontBold,
			MaxTextSize = 15,
			LayoutOrder = 1,
			Parent = entry,
		})
		new("TextLabel", {
			Text = tostring(report.text),
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			Font = Theme.Font,
			TextSize = 15,
			TextColor3 = Theme.Text,
			LayoutOrder = 2,
			Parent = entry,
		})
		local remove = Widgets.button("✓ Traité (supprimer)", Theme.Success, {
			Name = "Delete",
			Size = UDim2.fromOffset(170, 26),
			LayoutOrder = 3,
			Parent = entry,
		})
		Widgets.onClick(remove, function()
			Widgets.setEnabled(remove, false)
			Net.get("ReportAdmin"):FireServer("delete", report.id)
		end)
	end
end

local function render()
	refreshForm()
	renderAdmin()
end

-- Reçoit la liste des rapports (administrateurs).
function ReportPanel.setReports(list: { any }, total: number)
	received = list
	receivedTotal = total
	renderAdmin()
end

function ReportPanel.init()
	local _, content = Hud.createModal("Report", "📝 Signaler un bug", 560)

	Widgets.label({
		Text = "Un bug ou une idée ? Écris-le ici : ton message est envoyé à l'équipe du jeu.",
		TextColor3 = Theme.TextDim,
		Size = UDim2.new(1, 0, 0, 36),
		TextWrapped = true,
		MaxTextSize = 16,
		LayoutOrder = 1,
		Parent = content,
	})

	local kinds = new("Frame", {
		Name = "Kinds",
		Size = UDim2.new(1, 0, 0, 40),
		BackgroundTransparency = 1,
		LayoutOrder = 2,
		Parent = content,
	}, { Widgets.list(8, Enum.FillDirection.Horizontal, Enum.HorizontalAlignment.Center) })
	for index, entry in Reports.Kinds do
		local button = Widgets.button(entry.label, Theme.PanelLight, {
			Name = "Kind_" .. entry.id,
			Size = UDim2.new(0.48, -4, 1, 0),
			LayoutOrder = index,
			Parent = kinds,
		})
		Widgets.onClick(button, function()
			kind = entry.id
			refreshForm()
		end)
		kindButtons[entry.id] = button
	end

	box = new("TextBox", {
		Name = "Message",
		Size = UDim2.new(1, 0, 0, 150),
		BackgroundColor3 = Theme.Background,
		TextColor3 = Theme.Text,
		PlaceholderColor3 = Theme.TextDim,
		Font = Theme.Font,
		TextSize = 17,
		Text = "",
		PlaceholderText = "",
		MultiLine = true,
		TextWrapped = true,
		ClearTextOnFocus = false,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		LayoutOrder = 3,
		Parent = content,
	}, { Widgets.corner(10), Widgets.padding(10), Widgets.stroke(Theme.Stroke, 1.5, 0.3) })
	box:GetPropertyChangedSignal("Text"):Connect(function()
		-- longueur bornée pendant la frappe (le serveur revérifie)
		if Reports.length(box.Text) > Reports.maxLength then
			local stop = utf8.offset(box.Text, Reports.maxLength + 1)
			if stop then
				box.Text = string.sub(box.Text, 1, stop - 1)
				return
			end
		end
		refreshForm()
	end)

	local footer = new("Frame", {
		Name = "Footer",
		Size = UDim2.new(1, 0, 0, 42),
		BackgroundTransparency = 1,
		LayoutOrder = 4,
		Parent = content,
	})
	counter = Widgets.label({
		Name = "Counter",
		Text = "",
		Size = UDim2.new(0.35, 0, 0, 22),
		Position = UDim2.fromOffset(4, 10),
		TextXAlignment = Enum.TextXAlignment.Left,
		MaxTextSize = 16,
		Parent = footer,
	})
	sendButton = Widgets.button("📨 Envoyer", Theme.Success, {
		Name = "Send",
		AnchorPoint = Vector2.new(1, 0),
		Size = UDim2.fromOffset(170, 40),
		Position = UDim2.new(1, 0, 0, 0),
		Parent = footer,
	})
	Widgets.onClick(sendButton, function()
		if not Reports.sanitize(box.Text) then
			return
		end
		Net.get("SubmitReport"):FireServer(kind, box.Text, device())
		box.Text = ""
		Widgets.setEnabled(sendButton, false)
	end)
	cooldownLabel = Widgets.label({
		Name = "Cooldown",
		Text = "",
		TextColor3 = Theme.TextDim,
		Size = UDim2.new(1, 0, 0, 20),
		MaxTextSize = 15,
		Visible = false,
		LayoutOrder = 5,
		Parent = content,
	})
	Widgets.label({
		Text = "Sont joints automatiquement : ton pseudo, ta base, l'appareil utilisé et la version du jeu. "
			.. "N'écris jamais ton mot de passe ni d'informations personnelles.",
		TextColor3 = Theme.TextDim,
		Size = UDim2.new(1, 0, 0, 36),
		TextWrapped = true,
		MaxTextSize = 14,
		LayoutOrder = 6,
		Parent = content,
	})

	-- Section réservée au créateur du jeu
	adminSection = new("Frame", {
		Name = "Admin",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Visible = false,
		LayoutOrder = 10,
		Parent = content,
	}, { Widgets.list(8) })
	local header = new("Frame", {
		Size = UDim2.new(1, 0, 0, 34),
		BackgroundTransparency = 1,
		LayoutOrder = 1,
		Parent = adminSection,
	})
	adminTitle = Widgets.label({
		Name = "AdminTitle",
		Text = "📬 Rapports reçus",
		Font = Theme.FontBlack,
		TextColor3 = Theme.Gold,
		Size = UDim2.new(0.6, 0, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Left,
		MaxTextSize = 20,
		Parent = header,
	})
	local refresh = Widgets.button("🔄 Rafraîchir", Theme.PanelLight, {
		Name = "Refresh",
		AnchorPoint = Vector2.new(1, 0),
		Size = UDim2.fromOffset(140, 32),
		Position = UDim2.new(1, 0, 0, 0),
		Parent = header,
	})
	Widgets.onClick(refresh, function()
		Net.get("ReportAdmin"):FireServer("list")
	end)
	adminList = new("Frame", {
		Name = "List",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = 2,
		Parent = adminSection,
	})

	Net.get("ReportList").OnClientEvent:Connect(function(list, total)
		if type(list) == "table" and type(total) == "number" then
			ReportPanel.setReports(list, total)
		end
	end)
	Hud.Opened:Connect(function(name)
		if name == "Report" then
			render()
			if player:GetAttribute("IsAdmin") == true then
				Net.get("ReportAdmin"):FireServer("list")
			end
		end
	end)
	player:GetAttributeChangedSignal("IsAdmin"):Connect(renderAdmin)
	-- compte à rebours entre deux envois
	task.spawn(function()
		while true do
			task.wait(1)
			if Hud.isOpen("Report") then
				refreshForm()
			end
		end
	end)
	render()
end

return ReportPanel
