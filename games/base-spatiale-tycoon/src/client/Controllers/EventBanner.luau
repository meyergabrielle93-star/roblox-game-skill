--[[
	EventBanner — bandeau des événements de l'Arène, en haut au milieu (sous les boutons de téléportation).

	  - Entre deux événements : « 🏟️ Prochain événement dans 12:34 » (et 👑 si ton équipe est championne).
	  - Annonce : nom de l'événement et compte à rebours.
	  - Pendant l'événement : temps restant, info du moment (porteur du drapeau...), objectif du défi
	    solo, « Points ×2 » à la fin, et classement des équipes.
	  - Résultats : podium (🥇🥈🥉) et meilleur joueur.
	Tout est lu sur les attributs de Workspace.World.Arena (voir EventService).
	Le bandeau prévient aussi le serveur quand le joueur touche au jeu (Activity) : un joueur absent
	depuis 2 minutes n'est pas emmené dans l'Arène.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Events = require(Shared.Events)
local Net = require(Shared.Net)

local UI = script.Parent.Parent.UI
local Theme = require(UI.Theme)
local Widgets = require(UI.Widgets)
local Hud = require(script.Parent.Hud)
local State = require(script.Parent.State)

local new = Widgets.new
local player = Players.LocalPlayer

local EventBanner = {}

local WIDTH = 300
local HEADER = 26
local ROW = 20
local MAX_ROWS = 5
local MEDALS = { "🥇", "🥈", "🥉" }
local ACTIVITY_EVERY = 15 -- secondes entre deux signes de vie envoyés au serveur

local frame: Frame
local stroke: UIStroke
local header: TextLabel
local info: TextLabel
local rows: { Frame } = {}

local function clockText(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	if seconds >= 3600 then
		return string.format("%d:%02d:%02d", seconds // 3600, (seconds % 3600) // 60, seconds % 60)
	end
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end
EventBanner.clockText = clockText

local function attr(arena: Model?, name: string): any
	return arena and arena:GetAttribute(name)
end

local function plotName(id: number): (string, Color3)
	local model = State.getPlotModel(id)
	local name = model and model:GetAttribute("TeamName")
	local color = model and model:GetAttribute("PlotColor")
	return if typeof(name) == "string" and name ~= "" then name else "Base " .. id,
		if typeof(color) == "Color3" then color else Theme.Text
end

local function sortedScores(arena: Model?): { { id: number, score: number } }
	local list = {}
	for id, score in Events.decodeScores(attr(arena, "EventScores")) do
		table.insert(list, { id = id, score = score })
	end
	table.sort(list, function(a, b)
		if a.score ~= b.score then
			return a.score > b.score
		end
		return a.id < b.id
	end)
	return list
end

-- Texte et contenu du bandeau selon la phase (fonction pure du point de vue de l'affichage).
-- `medals` : classement final (podium) plutôt que numéroté.
function EventBanner.describe(arena: Model?, now: number): { header: string, info: string?, scores: { { id: number, score: number } }, accent: Color3, medals: boolean }
	local phase = attr(arena, "EventPhase") or "idle"
	local event = Events.ById[attr(arena, "EventId") or ""]
	local result = { header = "", info = nil, scores = {}, accent = Theme.Stroke, medals = false }
	local solo = attr(arena, "EventSolo")
	solo = if typeof(solo) == "number" and solo > 0 then solo else nil
	if phase == "announce" and event then
		result.header = event.icon .. " " .. event.name .. " dans " .. clockText((attr(arena, "EventStartsAt") or now) - now)
		result.info = if solo then "Défi solo : " .. solo .. " " .. event.scoreUnit .. " à atteindre" else "Tout le monde ira à l'Arène"
		result.accent = Theme.Gold
	elseif phase == "running" and event then
		result.header = event.icon .. " " .. event.name .. " · " .. clockText((attr(arena, "EventEndsAt") or now) - now)
		local parts = {}
		if attr(arena, "EventRush") == true then
			table.insert(parts, "Points ×2")
		end
		if solo then
			table.insert(parts, "Objectif " .. solo .. " " .. event.scoreUnit)
		end
		local text = attr(arena, "EventInfo")
		if typeof(text) == "string" and text ~= "" then
			table.insert(parts, text)
		end
		result.info = if #parts > 0 then table.concat(parts, " · ") else nil
		result.scores = sortedScores(arena)
		result.accent = Theme.Danger
	elseif phase == "results" and event then
		local text = attr(arena, "EventResult")
		if typeof(text) == "string" and text ~= "" then
			result.header = text
		else
			local names = attr(arena, "ChampionNames")
			result.header = if typeof(names) == "string" and names ~= "" then names .. " gagne" .. (if string.find(names, " & ", 1, true) then "nt" else "") else "Aucun gagnant"
		end
		local mvp = attr(arena, "EventMVP")
		local mvpScore = attr(arena, "EventMVPScore")
		if typeof(mvp) == "string" and mvp ~= "" then
			result.info = "Meilleur joueur : " .. mvp .. (if typeof(mvpScore) == "number" then " (" .. mvpScore .. " " .. event.scoreUnit .. ")" else "")
		end
		result.scores = sortedScores(arena)
		result.medals = solo == nil
		result.accent = Theme.Gold
	else
		local nextAt = attr(arena, "EventNextAt")
		result.header = if typeof(nextAt) == "number" and nextAt > now
			then "Événement dans " .. clockText(nextAt - now)
			else "Événement bientôt"
		if State.get("Champion") == true then
			local champion = Events.ById[attr(arena, "ChampionEventId") or ""]
			result.header = "+" .. math.floor((Events.championBonus - 1) * 100 + 0.5) .. " % · " .. result.header
			result.info = if champion then "Champions : " .. champion.title else nil
			result.accent = Theme.Gold
		end
	end
	return result
end

local function refresh()
	local arena = State.arena()
	local view = EventBanner.describe(arena, Workspace:GetServerTimeNow())
	header.Text = view.header
	stroke.Color = view.accent
	info.Visible = view.info ~= nil
	info.Text = view.info or ""
	local myId = player:GetAttribute("PlotId")
	local shown = 0
	for index, row in rows do
		local entry = view.scores[index]
		row.Visible = entry ~= nil
		if entry then
			shown += 1
			local name, color = plotName(entry.id)
			local nameLabel = row:FindFirstChild("Name") :: TextLabel
			local scoreLabel = row:FindFirstChild("Score") :: TextLabel
			local rank = if view.medals and MEDALS[index] then MEDALS[index] .. " " else index .. ". "
			nameLabel.Text = rank .. name .. (if entry.id == myId then "  (toi)" else "")
			nameLabel.TextColor3 = color
			scoreLabel.Text = tostring(entry.score)
			row.BackgroundTransparency = if entry.id == myId then 0.75 else 1
		end
	end
	local height = HEADER + (if info.Visible then 18 else 0) + shown * ROW + (if shown > 0 then 6 else 0)
	frame.Size = UDim2.fromOffset(WIDTH, height)
	Hud.setBannerHeight(height)
end
EventBanner.refresh = refresh

function EventBanner.init()
	frame = new("Frame", {
		Name = "EventBanner",
		AnchorPoint = Vector2.new(0.5, 0),
		Size = UDim2.fromOffset(WIDTH, HEADER),
		BackgroundColor3 = Theme.Background,
		BackgroundTransparency = 0.25,
		ZIndex = 2, -- sous les fenêtres (ZIndex 10)
		Parent = Hud.gui,
	}, {
		Widgets.corner(10),
		Widgets.list(0),
	})
	stroke = Widgets.stroke(Theme.Stroke, 1.5, 0.35)
	stroke.Parent = frame
	header = Widgets.label({
		Name = "Header",
		Text = "",
		Font = Theme.FontBold,
		Size = UDim2.new(1, -12, 0, HEADER),
		MaxTextSize = 16,
		LayoutOrder = 1,
		Parent = frame,
	})
	info = Widgets.label({
		Name = "Info",
		Text = "",
		Size = UDim2.new(1, -12, 0, 18),
		TextColor3 = Theme.TextDim,
		MaxTextSize = 13,
		LayoutOrder = 2,
		Visible = false,
		Parent = frame,
	})
	for index = 1, MAX_ROWS do
		local row = new("Frame", {
			Name = "Row" .. index,
			Size = UDim2.new(1, 0, 0, ROW),
			BackgroundColor3 = Theme.Accent,
			BackgroundTransparency = 1,
			LayoutOrder = 2 + index,
			Visible = false,
			Parent = frame,
		})
		Widgets.label({
			Name = "Name",
			Text = "",
			Size = UDim2.new(0.75, -10, 1, 0),
			Position = UDim2.fromOffset(10, 0),
			TextXAlignment = Enum.TextXAlignment.Left,
			MaxTextSize = 14,
			Parent = row,
		})
		Widgets.label({
			Name = "Score",
			Text = "",
			Font = Theme.FontBold,
			Size = UDim2.new(0.25, -10, 1, 0),
			Position = UDim2.fromScale(0.75, 0),
			TextXAlignment = Enum.TextXAlignment.Right,
			MaxTextSize = 14,
			Parent = row,
		})
		table.insert(rows, row)
	end
	Hud.attachBanner(frame)
	refresh()
	-- signes de vie : touches, clics, mouvements de souris, écran tactile, manette
	local lastInput = os.clock()
	local function touched()
		lastInput = os.clock()
	end
	pcall(function()
		UserInputService.InputBegan:Connect(touched)
		UserInputService.InputChanged:Connect(touched)
	end)
	task.spawn(function()
		while true do
			task.wait(ACTIVITY_EVERY)
			if os.clock() - lastInput <= ACTIVITY_EVERY + 1 then
				Net.get("Activity"):FireServer()
			end
		end
	end)
	task.spawn(function()
		while true do
			task.wait(0.25)
			local ok, err = pcall(refresh)
			if not ok then
				warn("[EventBanner] " .. tostring(err))
			end
		end
	end)
end

return EventBanner
