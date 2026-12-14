--[[
	SeasonPanel — fenêtre « 🎄 Saison » (passe de saison, voir shared/Season.luau) :
	  - progression : palier, étoiles, temps restant ;
	  - passe premium : acheter, l'offrir à un joueur du serveur, +5 paliers ;
	  - bouton « Tout récupérer » ;
	  - calendrier des 12 jours de Noël ;
	  - défis du jour et de la semaine ;
	  - les 30 paliers (gratuit / premium) ;
	  - mes objets de saison (porter / retirer).
	Une pastille rouge sur le bouton du menu signale une récompense à récupérer.
	L'état vient des attributs du joueur (voir SeasonService) ; le serveur décide de tout.
]]

local HttpService = game:GetService("HttpService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Monetization = require(Shared.Monetization)
local Net = require(Shared.Net)
local Research = require(Shared.Research)
local Season = require(Shared.Season)

local UI = script.Parent.Parent.UI
local Preview = require(UI.Preview)
local Theme = require(UI.Theme)
local Widgets = require(UI.Widgets)
local Hud = require(script.Parent.Hud)
local State = require(script.Parent.State)

local new = Widgets.new
local player = Players.LocalPlayer

local SeasonPanel = {}

-- Couleurs de l'écran du passe (style doux)
local PREMIUM_TINT = Color3.fromRGB(255, 241, 236) -- cases premium (pêche très clair)
local PREMIUM_LINE = Color3.fromRGB(242, 183, 163)
local FREE_LINE = Color3.fromRGB(185, 172, 236)
local ZONE = Color3.fromRGB(244, 239, 255)
local ZONE_LINE = Color3.fromRGB(226, 218, 249)
local SILHOUETTE_BG = Color3.fromRGB(236, 230, 255)
local BADGE = {
	claimed = Color3.fromRGB(127, 214, 173),
	claimable = Color3.fromRGB(255, 143, 171),
	locked = Color3.fromRGB(255, 212, 121),
}

local WIDTH, HEIGHT = 880, 540
local CARD_W, CARD_H, GAP = 84, 104, 12

local timerText: TextLabel
local levelText: TextLabel
local progressText: TextLabel
local progressFill: Frame
local buyButton: TextButton
local giftButton: TextButton
local tiersButton: TextButton
local giftList: Frame
local claimButton: TextButton
local trackScroll: ScrollingFrame
local grandFree: ViewportFrame
local grandPremium: ViewportFrame
local grandCaption: TextLabel
local calendarTitle: TextLabel
local calendarButton: TextButton
local calendarCards: { Frame } = {}
local questRows: { daily: { Frame }, weekly: { Frame } } = { daily = {}, weekly = {} }
local tierRows: { Frame } = {}
local wardrobeRows: { [string]: Frame } = {}
local wardrobeEmpty: TextLabel
local pages: { [string]: GuiObject } = {}
local tabs: { [string]: TextButton } = {}
local currentPage = "Pass"
local lastTier = -1
local badge: Frame? = nil
local priceCache: { [number]: number } = {}

local function now(): number
	return Workspace:GetServerTimeNow()
end

local function packName(id: string): string
	local pack = Research.PackById[id]
	return if pack then pack.name else id
end

local function scientistName(id: string): string
	local kind = Research.ScientistById[id]
	return if kind then kind.name else id
end

function SeasonPanel.describe(reward: Season.Reward?): string
	if not reward then
		return "—"
	end
	return Season.describe(reward, packName, scientistName)
end

-- État du passe lu dans les attributs du joueur.
function SeasonPanel.data(): Season.Data
	local data = Season.newData()
	local stars = player:GetAttribute("SeasonStars")
	data.stars = if typeof(stars) == "number" then stars else 0
	data.premium = player:GetAttribute("SeasonPremium") == true
	local claimed = player:GetAttribute("SeasonClaimed")
	if typeof(claimed) == "string" then
		for track, tier in string.gmatch(claimed, "([fp])(%d+)") do
			Season.markClaimed(data, if track == "p" then "premium" else "free", tonumber(tier) :: number)
		end
	end
	local calendar = player:GetAttribute("SeasonCalendar")
	if typeof(calendar) == "string" then
		for day in string.gmatch(calendar, "%d+") do
			data.calendar[day] = true
		end
	end
	return data
end

type QuestView = { id: string, text: string, progress: number, target: number, stars: number, done: boolean }

local function quests(): { daily: { QuestView }, weekly: { QuestView } }
	local raw = player:GetAttribute("SeasonQuests")
	if typeof(raw) == "string" and raw ~= "" then
		local ok, decoded = pcall(HttpService.JSONDecode, HttpService, raw)
		if ok and type(decoded) == "table" then
			return { daily = decoded.daily or {}, weekly = decoded.weekly or {} }
		end
	end
	return { daily = {}, weekly = {} }
end

local function durationText(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	local days = seconds // 86400
	local hours = (seconds % 86400) // 3600
	if days > 0 then
		return days .. " j " .. hours .. " h"
	end
	return hours .. " h " .. (seconds % 3600) // 60 .. " min"
end

local function priceText(product: Monetization.Product?, fallback: string): string
	if not product or product.id == 0 then
		return fallback
	end
	if priceCache[product.id] then
		return "R$ " .. priceCache[product.id]
	end
	task.spawn(function()
		local ok, info = pcall(MarketplaceService.GetProductInfo, MarketplaceService, product.id, Enum.InfoType.Product)
		if ok and info and info.PriceInRobux then
			priceCache[product.id] = info.PriceInRobux
		end
	end)
	return "R$ " .. product.suggestedPrice
end

local function product(key: string): Monetization.Product?
	local found = Monetization.productByKey(key)
	return if found and found.id ~= 0 then found else nil
end

-- Y a-t-il quelque chose à récupérer ? (pastille du menu)
function SeasonPanel.hasClaimable(): boolean
	local time = now()
	if not Season.canClaim(time) then
		return false
	end
	local data = SeasonPanel.data()
	if #Season.claimable(data) > 0 then
		return true
	end
	local day = Season.calendarDay(time)
	return day ~= nil and not data.calendar[tostring(day)]
end

-- Offrir le passe : l'ami choisi est d'abord validé par le serveur, puis l'achat est proposé.
local function giftTo(target: Player)
	local gift = product("SeasonGift")
	if not gift then
		return
	end
	player:SetAttribute("SeasonGiftTarget", nil)
	Net.get("SeasonAction"):FireServer("giftTarget", target.UserId)
	task.spawn(function()
		local waited = 0
		while waited < 3 do
			local confirmed = player:GetAttribute("SeasonGiftTarget")
			if confirmed == target.UserId then
				MarketplaceService:PromptProductPurchase(player, gift.id)
				return
			elseif confirmed == 0 then
				return -- refusé (le serveur explique pourquoi)
			end
			waited += task.wait(0.1)
		end
	end)
	giftList.Visible = false
end

local function refreshGiftList()
	for _, child in giftList:GetChildren() do
		if child:IsA("TextButton") then
			child:Destroy()
		end
	end
	local count = 0
	for _, other in Players:GetPlayers() do
		if other ~= player and other:GetAttribute("SeasonPremium") ~= true then
			count += 1
			local button = Widgets.button("🎁 " .. other.DisplayName, Theme.Peach, {
				Name = "Gift_" .. other.UserId,
				Size = UDim2.new(1, 0, 0, 32),
				LayoutOrder = count,
				Parent = giftList,
			})
			Widgets.onClick(button, function()
				giftTo(other)
			end)
		end
	end
	local empty = giftList:FindFirstChild("Empty") :: TextLabel?
	if empty then
		empty.Visible = count == 0
	end
end

-- État d'une case de la piste : claimed (✓), claimable (!), locked (🔒 premium sans passe),
-- reached (atteint, rien à faire) ou future (pas encore atteint : silhouette).
local function cardState(data: Season.Data, track: string, index: number, tier: number): string
	if Season.isClaimed(data, track, index) then
		return "claimed"
	elseif index > tier then
		return "future"
	elseif track == "premium" and not data.premium then
		return "locked"
	end
	return "claimable"
end

local function paintCard(card: Frame, track: string, state: string, reward: Season.Reward?)
	card:SetAttribute("State", state)
	local preview = card:FindFirstChild("Preview") :: ViewportFrame
	local caption = card:FindFirstChild("Caption") :: TextLabel
	local badgeFrame = card:FindFirstChild("Badge") :: TextLabel
	local outline = card:FindFirstChild("Outline") :: UIStroke
	local future = state == "future"
	Preview.set(preview, Preview.keyFor(reward), future)
	caption.Text = if future then "?" else Preview.caption(reward)
	caption.TextColor3 = if future then Theme.TextDim else Theme.Ink
	card.BackgroundColor3 = if future then SILHOUETTE_BG elseif track == "premium" then PREMIUM_TINT else Theme.PanelLight
	outline.Color = if state == "claimable" then BADGE.claimable elseif future then FREE_LINE elseif track == "premium" then PREMIUM_LINE else FREE_LINE
	outline.Thickness = if state == "claimable" then 3.5 else 2.5
	outline.Transparency = if future then 0.3 else 0
	preview.ImageTransparency = if state == "claimed" then 0.45 else 0
	badgeFrame.Visible = state ~= "future" and state ~= "reached"
	badgeFrame.Text = if state == "claimed" then "✓" elseif state == "claimable" then "!" else "🔒"
	badgeFrame.BackgroundColor3 = BADGE[state] or BADGE.locked
end

local function showPage(name: string)
	currentPage = name
	for pageName, page in pages do
		page.Visible = pageName == name
	end
	for tabName, tab in tabs do
		Widgets.paint(tab, if tabName == name then Theme.Accent else Theme.PanelLight)
	end
end
SeasonPanel.showPage = showPage

function SeasonPanel.currentPage(): string
	return currentPage
end

local function refresh()
	local time = now()
	local data = SeasonPanel.data()
	local tier, into = Season.tierOf(data.stars)
	local active = Season.isActive(time)
	local tiers = Season.Current.tiers
	-- en-tête
	if active then
		timerText.Text = "❄ encore " .. durationText(Season.secondsLeft(time))
	elseif time < Season.Current.startsAt then
		timerText.Text = "❄ dans " .. durationText(Season.Current.startsAt - time)
	else
		timerText.Text = "❄ saison terminée"
	end
	-- progression
	levelText.Text = tostring(tier)
	if tier >= tiers then
		progressText.Text = "Terminé ! ⭐"
		progressFill.Size = UDim2.fromScale(1, 1)
	else
		progressText.Text = math.floor(into) .. " / " .. Season.Current.starsPerTier .. " ⭐"
		progressFill.Size = UDim2.fromScale(math.clamp(into / Season.Current.starsPerTier, 0, 1), 1)
	end
	-- boutons d'achat
	local passProduct = product("SeasonPass")
	local giftProduct = product("SeasonGift")
	local tiersProduct = product("SeasonTiers")
	buyButton.Visible = not data.premium and passProduct ~= nil and active
	buyButton.Text = "Débloquer · " .. priceText(passProduct, "")
	giftButton.Visible = giftProduct ~= nil and active
	giftButton.Text = "🎁 Offrir"
	tiersButton.Visible = tiersProduct ~= nil and active and tier < tiers
	tiersButton.Text = "⏩ +" .. Season.Current.tierSkip .. " · " .. priceText(tiersProduct, "")
	local claimable = Season.claimable(data)
	local canClaim = Season.canClaim(time)
	claimButton.Text = if #claimable > 0 then "Récupérer (" .. #claimable .. ")" else "Rien à récupérer"
	Widgets.setEnabled(claimButton, #claimable > 0 and canClaim)
	-- piste des paliers
	for index, column in tierRows do
		local node = column:FindFirstChild("Node") :: TextLabel
		local nodeOutline = node:FindFirstChildOfClass("UIStroke") :: UIStroke
		node.BackgroundColor3 = if index == tier then Color3.fromRGB(255, 179, 199) elseif index < tier then Color3.fromRGB(201, 189, 251) else Theme.PanelLight
		node.TextColor3 = if index <= tier then Theme.TextOnColor else Theme.Ink
		nodeOutline.Color = if index == tier then Theme.Ink else Theme.Stroke
		for _, track in { "free", "premium" } do
			local card = column:FindFirstChild(if track == "free" then "Free" else "Premium") :: Frame
			paintCard(card, track, cardState(data, track, index, tier), Season.rewardAt(track, index))
		end
	end
	if tier ~= lastTier then
		lastTier = tier
		trackScroll.CanvasPosition = Vector2.new(math.max(0, (tier - 2) * (CARD_W + GAP)), 0)
	end
	-- grand prix (dernier palier) : en ombre tant qu'il n'est pas atteint
	local finalReached = tier >= tiers
	Preview.set(grandFree, Preview.keyFor(Season.rewardAt("free", tiers)), not finalReached)
	Preview.set(grandPremium, Preview.keyFor(Season.rewardAt("premium", tiers)), not finalReached)
	grandCaption.Text = if finalReached then "Ils sont à toi ! 🎉" else "Devine ce qui t'attend…"
	-- calendrier des 12 jours
	local today = Season.calendarDay(time)
	local startsIn = Season.Calendar.startDay * Season.DAY - time
	if today then
		calendarTitle.Text = "📅 Les 12 jours de Noël · jour " .. today
	elseif startsIn > 0 then
		calendarTitle.Text = "📅 Les 12 jours de Noël · à partir du 24 décembre (dans " .. durationText(startsIn) .. ")"
	else
		calendarTitle.Text = "📅 Les 12 jours de Noël · terminé"
	end
	for day, card in calendarCards do
		local opened = data.calendar[tostring(day)] == true
		local isToday = day == today
		card.BackgroundColor3 = if isToday and not opened then Color3.fromRGB(255, 228, 236) else Theme.PanelLight
		card.BackgroundTransparency = if opened or (today ~= nil and day < today) then 0.45 else 0
		local check = card:FindFirstChild("Check") :: TextLabel
		check.Visible = opened
		local stroke = card:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Color = if isToday then BADGE.claimable else FREE_LINE
			stroke.Thickness = if isToday then 3.5 else 2.5
		end
	end
	local canOpen = today ~= nil and not data.calendar[tostring(today)]
	calendarButton.Visible = today ~= nil
	calendarButton.Text = if canOpen then "🎁 Ouvrir le cadeau du jour " .. today else "Cadeau du jour ouvert : reviens demain !"
	Widgets.setEnabled(calendarButton, canOpen and State.plot ~= nil)
	local calendarDot = tabs.Calendar and tabs.Calendar:FindFirstChild("Dot")
	if calendarDot and calendarDot:IsA("GuiObject") then
		calendarDot.Visible = canOpen and canClaim
	end
	-- défis
	local list = quests()
	local dailyDone = 0
	for _, period in { "daily", "weekly" } do
		local views = (list :: any)[period] :: { QuestView }
		for index, row in (questRows :: any)[period] :: { Frame } do
			local view = views[index]
			row.Visible = view ~= nil
			if view then
				if period == "daily" and view.done then
					dailyDone += 1
				end
				local text = row:FindFirstChild("Text") :: TextLabel
				local status = row:FindFirstChild("Status") :: TextLabel
				local fill = (row:FindFirstChild("Bar") :: Frame):FindFirstChild("Fill") :: Frame
				text.Text = (if view.done then "✅ " else "") .. view.text
				status.Text = if view.done then "+" .. view.stars .. " ⭐ ✓" else view.progress .. " / " .. view.target .. " · " .. view.stars .. " ⭐"
				status.TextColor3 = if view.done then Theme.Success else Theme.Gold
				fill.Size = UDim2.fromScale(math.clamp(view.progress / math.max(1, view.target), 0, 1), 1)
			end
		end
	end
	if tabs.Quests then
		tabs.Quests.Text = "☀ Défis " .. dailyDone .. "/" .. #list.daily
	end
	-- objets de saison
	local anyOwned = false
	for id, row in wardrobeRows do
		local cosmetic = Season.Cosmetics[id]
		local owned = State.hasCosmetic(id)
		row.Visible = owned
		anyOwned = anyOwned or owned
		local button = row:FindFirstChild("Toggle") :: TextButton?
		if button and cosmetic.kind ~= "theme" then
			local worn = player:GetAttribute("Equip_" .. cosmetic.kind) == id
			button.Text = if worn then "Retirer" else "Porter"
			Widgets.paint(button, if worn then Theme.PanelLight else Theme.Accent)
		end
		if owned then
			Preview.set(row:FindFirstChild("Preview") :: ViewportFrame, "cosmetic_" .. id, false)
		end
	end
	wardrobeEmpty.Visible = not anyOwned
end
SeasonPanel.refresh = refresh

local function refreshBadge()
	local claimable = SeasonPanel.hasClaimable()
	if badge then
		badge.Visible = claimable
	end
	local button = Hud.menuButtons and Hud.menuButtons.Season
	if button then
		-- le bouton du menu n'apparaît que pendant la saison (et la semaine qui suit)
		button.Visible = Season.canClaim(now())
	end
end
SeasonPanel.refreshBadge = refreshBadge

-- Petit texte rond (pastille) en coin.
local function pill(parent: Instance, props: { [string]: any }): TextLabel
	local base: { [string]: any } = {
		Name = "Badge",
		Font = Theme.FontBold,
		TextColor3 = Theme.TextOnColor,
		BackgroundTransparency = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(28, 28),
		Position = UDim2.new(1, -4, 0, 4),
		MaxTextSize = 16,
		ZIndex = 14,
		Parent = parent,
	}
	for key, value in props do
		base[key] = value
	end
	local label = Widgets.label(base)
	Widgets.corner(14).Parent = label
	Widgets.stroke(Theme.Ink, 2.5, 0).Parent = label
	return label
end

-- Case d'une récompense (aperçu 3D + légende + pastille d'état).
local function rewardCard(parent: Instance, name: string, position: UDim2): Frame
	local card = new("Frame", {
		Name = name,
		Size = UDim2.fromOffset(CARD_W, CARD_H),
		Position = position,
		BackgroundColor3 = Theme.PanelLight,
		ZIndex = 12,
		Parent = parent,
	}, { Widgets.corner(20) })
	new("UIStroke", { Name = "Outline", Color = FREE_LINE, Thickness = 2.5, Parent = card })
	Preview.new({
		Size = UDim2.new(1, -8, 0, CARD_H - 30),
		Position = UDim2.fromOffset(4, 4),
		ZIndex = 12,
		Parent = card,
	})
	Widgets.label({
		Name = "Caption",
		Text = "",
		Font = Theme.FontBold,
		Size = UDim2.new(1, -8, 0, 20),
		Position = UDim2.new(0, 4, 1, -24),
		MaxTextSize = 13,
		ZIndex = 13,
		Parent = card,
	})
	pill(card, { Visible = false })
	return card
end

function SeasonPanel.init()
	local modal, defaultContent = Hud.createModal("Season", "SAISON " .. tostring(Season.Current.number or 1), HEIGHT, WIDTH)
	defaultContent.Visible = false
	-- un peu décalée vers la droite et le bas : le menu de gauche et l'encart des crédits restent visibles
	modal.Position = UDim2.new(0.5, 40, 0.5, 22)
	local title = modal:FindFirstChild("Title") :: TextLabel
	title.Size = UDim2.fromOffset(200, 50)
	title.Position = UDim2.fromOffset(22, 12)
	title.Rotation = -2.5
	local titleSize = title:FindFirstChildOfClass("UITextSizeConstraint")
	if titleSize then
		titleSize.MaxTextSize = 46
	end
	local root = new("Frame", {
		Name = "Content",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 11,
		Parent = modal,
	})
	defaultContent.Name = "UnusedContent"

	-- En-tête : nom de la saison, histoire, temps restant
	Widgets.label({
		Name = "Header",
		Text = Season.Current.name,
		Font = Theme.FontBold,
		Size = UDim2.fromOffset(420, 30),
		Position = UDim2.fromOffset(236, 14),
		TextXAlignment = Enum.TextXAlignment.Left,
		MaxTextSize = 28,
		ZIndex = 12,
		Parent = root,
	})
	Widgets.label({
		Name = "Story",
		Text = "Gagne des ⭐ " .. Season.Current.starName .. " en jouant et avec les défis pour ouvrir les cadeaux",
		TextColor3 = Theme.TextDim,
		Size = UDim2.fromOffset(440, 20),
		Position = UDim2.fromOffset(236, 44),
		TextXAlignment = Enum.TextXAlignment.Left,
		MaxTextSize = 15,
		ZIndex = 12,
		Parent = root,
	})
	timerText = Widgets.label({
		Name = "Timer",
		Text = "",
		Font = Theme.FontBold,
		BackgroundTransparency = 0,
		BackgroundColor3 = Color3.fromRGB(233, 226, 255),
		AnchorPoint = Vector2.new(1, 0),
		Size = UDim2.fromOffset(190, 34),
		Position = UDim2.new(1, -46, 0, 20),
		MaxTextSize = 16,
		ZIndex = 12,
		Parent = root,
	})
	Widgets.corner(17).Parent = timerText
	Widgets.stroke(Theme.Stroke, 2.5, 0).Parent = timerText

	-- Progression : palier, barre, étoiles, +5 paliers
	levelText = Widgets.title({
		Name = "Level",
		Text = "0",
		TextColor3 = Theme.TextOnColor,
		BackgroundTransparency = 0,
		BackgroundColor3 = Color3.fromRGB(255, 179, 199),
		Size = UDim2.fromOffset(58, 58),
		Position = UDim2.fromOffset(22, 74),
		MaxTextSize = 30,
		StrokeThickness = 2,
		ZIndex = 12,
		Parent = root,
	})
	Widgets.corner(29).Parent = levelText
	new("UIStroke", { Color = Theme.Ink, Thickness = 3, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = levelText })
	local bar = new("Frame", {
		Name = "ProgressBar",
		BackgroundColor3 = Color3.fromRGB(239, 233, 255),
		Size = UDim2.new(1, -360, 0, 22),
		Position = UDim2.fromOffset(96, 92),
		ClipsDescendants = true,
		ZIndex = 12,
		Parent = root,
	}, { Widgets.corner(11), Widgets.stroke(Theme.Stroke, 2.5, 0) })
	progressFill = new("Frame", {
		Name = "Fill",
		BackgroundColor3 = Color3.fromRGB(255, 159, 184),
		Size = UDim2.fromScale(0, 1),
		ZIndex = 12,
		Parent = bar,
	}, { Widgets.corner(11) })
	new("Frame", { -- reflet
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0.45,
		Size = UDim2.new(1, -12, 0, 5),
		Position = UDim2.fromOffset(6, 3),
		ZIndex = 13,
		Parent = progressFill,
	}, { Widgets.corner(3) })
	progressText = Widgets.label({
		Name = "Progress",
		Text = "",
		Font = Theme.FontBold,
		AnchorPoint = Vector2.new(1, 0),
		Size = UDim2.fromOffset(130, 28),
		Position = UDim2.new(1, -144, 0, 89),
		TextXAlignment = Enum.TextXAlignment.Left,
		MaxTextSize = 19,
		ZIndex = 12,
		Parent = root,
	})
	tiersButton = Widgets.button("⏩ +5", Theme.Accent, {
		Name = "BuyTiers",
		AnchorPoint = Vector2.new(1, 0),
		Size = UDim2.fromOffset(124, 36),
		Position = UDim2.new(1, -20, 0, 85),
		ZIndex = 12,
		Parent = root,
	})
	Widgets.onClick(tiersButton, function()
		local tiers = product("SeasonTiers")
		if tiers then
			MarketplaceService:PromptProductPurchase(player, tiers.id)
		end
	end)

	-- Pages (au milieu)
	local pageArea = new("Frame", {
		Name = "Pages",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -40, 0, 318),
		Position = UDim2.fromOffset(20, 140),
		ZIndex = 12,
		Parent = root,
	})
	local function page(name: string): Frame
		local frame = new("Frame", {
			Name = name,
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 1),
			Visible = false,
			ZIndex = 12,
			Parent = pageArea,
		})
		pages[name] = frame
		return frame
	end
	local function zone(parent: Instance, size: UDim2, position: UDim2, color: Color3?, line: Color3?): Frame
		return new("Frame", {
			Size = size,
			Position = position,
			BackgroundColor3 = color or ZONE,
			ZIndex = 12,
			Parent = parent,
		}, { Widgets.corner(24), Widgets.stroke(line or ZONE_LINE, 2.5, 0) })
	end

	-- Page « Passe » : piste horizontale des 30 paliers + grand prix
	local passPage = page("Pass")
	local track = zone(passPage, UDim2.new(1, -242, 1, 0), UDim2.fromOffset(0, 0))
	track.Name = "Track"
	track.ClipsDescendants = true
	for _, info in { { text = "PASSE", sub = "premium", y = 44, color = Color3.fromRGB(255, 143, 171) }, { text = "GRATUIT", sub = "pour tous", y = 200, color = Color3.fromRGB(127, 214, 173) } } do
		Widgets.title({
			Text = info.text,
			TextColor3 = info.color,
			Size = UDim2.fromOffset(84, 26),
			Position = UDim2.fromOffset(12, info.y),
			TextXAlignment = Enum.TextXAlignment.Left,
			MaxTextSize = 22,
			StrokeThickness = 1.5,
			ZIndex = 13,
			Parent = track,
		})
		Widgets.label({
			Text = info.sub,
			Font = Theme.FontBold,
			TextColor3 = Theme.TextDim,
			Size = UDim2.fromOffset(84, 18),
			Position = UDim2.fromOffset(12, info.y + 26),
			TextXAlignment = Enum.TextXAlignment.Left,
			MaxTextSize = 14,
			ZIndex = 13,
			Parent = track,
		})
	end
	trackScroll = new("ScrollingFrame", {
		Name = "Tiers",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.new(1, -108, 1, -8),
		Position = UDim2.fromOffset(102, 4),
		CanvasSize = UDim2.fromOffset(Season.Current.tiers * (CARD_W + GAP) + 20, 0),
		ScrollingDirection = Enum.ScrollingDirection.X,
		ScrollBarThickness = 6,
		ScrollBarImageColor3 = Theme.Stroke,
		ZIndex = 12,
		Parent = track,
	})
	new("Frame", { -- chemin qui relie les paliers
		Name = "Path",
		BackgroundColor3 = Color3.fromRGB(201, 189, 251),
		BorderSizePixel = 0,
		Size = UDim2.new(0, Season.Current.tiers * (CARD_W + GAP), 0, 5),
		Position = UDim2.fromOffset(CARD_W // 2, 153),
		ZIndex = 12,
		Parent = trackScroll,
	}, { Widgets.corner(3) })
	for index = 1, Season.Current.tiers do
		local column = new("Frame", {
			Name = "Tier" .. index,
			BackgroundTransparency = 1,
			Size = UDim2.fromOffset(CARD_W, 320),
			Position = UDim2.fromOffset((index - 1) * (CARD_W + GAP) + 6, 0),
			ZIndex = 12,
			Parent = trackScroll,
		})
		rewardCard(column, "Premium", UDim2.fromOffset(0, 12))
		local node = Widgets.label({
			Name = "Node",
			Text = tostring(index),
			Font = Theme.FontBold,
			BackgroundTransparency = 0,
			BackgroundColor3 = Theme.PanelLight,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Size = UDim2.fromOffset(38, 38),
			Position = UDim2.fromOffset(CARD_W // 2, 155),
			MaxTextSize = 17,
			ZIndex = 13,
			Parent = column,
		})
		Widgets.corner(19).Parent = node
		Widgets.stroke(Theme.Stroke, 2.5, 0).Parent = node
		rewardCard(column, "Free", UDim2.fromOffset(0, 196))
		table.insert(tierRows, column)
	end

	local grand = zone(passPage, UDim2.fromOffset(230, 318), UDim2.new(1, -230, 0, 0), Color3.fromRGB(255, 242, 246), Color3.fromRGB(242, 183, 198))
	grand.Name = "GrandPrize"
	Widgets.title({
		Text = "PALIER " .. Season.Current.tiers,
		TextColor3 = Color3.fromRGB(255, 212, 121),
		Size = UDim2.new(1, -20, 0, 32),
		Position = UDim2.fromOffset(10, 14),
		MaxTextSize = 26,
		ZIndex = 13,
		Parent = grand,
	})
	Widgets.label({
		Text = "Les grands cadeaux de la saison",
		Font = Theme.FontBold,
		TextColor3 = Theme.TextDim,
		Size = UDim2.new(1, -20, 0, 18),
		Position = UDim2.fromOffset(10, 48),
		MaxTextSize = 14,
		ZIndex = 13,
		Parent = grand,
	})
	local function grandBox(x: number, label: string): ViewportFrame
		local box = new("Frame", {
			BackgroundColor3 = Theme.PanelLight,
			Size = UDim2.fromOffset(100, 180),
			Position = UDim2.fromOffset(x, 74),
			ZIndex = 13,
			Parent = grand,
		}, { Widgets.corner(18), Widgets.stroke(FREE_LINE, 2.5, 0) })
		local viewport = Preview.new({ Size = UDim2.new(1, -8, 1, -32), Position = UDim2.fromOffset(4, 4), ZIndex = 13, Parent = box })
		Widgets.label({
			Text = label,
			Font = Theme.FontBold,
			Size = UDim2.new(1, -8, 0, 20),
			Position = UDim2.new(0, 4, 1, -26),
			MaxTextSize = 14,
			ZIndex = 14,
			Parent = box,
		})
		pill(box, {
			Text = "?",
			Font = Theme.FontBlack,
			TextColor3 = Theme.TextOnColor,
			BackgroundColor3 = BADGE.locked,
			Size = UDim2.fromOffset(32, 32),
			Position = UDim2.new(1, -6, 0, 6),
		})
		return viewport
	end
	grandFree = grandBox(10, "Gratuit")
	grandPremium = grandBox(120, "Premium")
	grandCaption = Widgets.label({
		Name = "Guess",
		Text = "",
		Font = Theme.FontBold,
		TextColor3 = Theme.TextDim,
		Size = UDim2.new(1, -20, 0, 22),
		Position = UDim2.fromOffset(10, 266),
		MaxTextSize = 16,
		ZIndex = 13,
		Parent = grand,
	})

	-- Page « Défis »
	local questPage = page("Quests")
	local questScroll = new("ScrollingFrame", {
		Name = "QuestList",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollBarThickness = 6,
		ScrollBarImageColor3 = Theme.Stroke,
		ZIndex = 12,
		Parent = questPage,
	}, { Widgets.list(8), new("UIPadding", { PaddingRight = UDim.new(0, 10), PaddingTop = UDim.new(0, 4) }) })
	local questOrder = 0
	local function questSection(text: string, period: string, count: number)
		questOrder += 1
		Widgets.label({
			Text = text,
			Font = Theme.FontBold,
			TextColor3 = Theme.Gold,
			Size = UDim2.new(1, 0, 0, 26),
			TextXAlignment = Enum.TextXAlignment.Left,
			MaxTextSize = 19,
			LayoutOrder = questOrder,
			ZIndex = 12,
			Parent = questScroll,
		})
		for index = 1, count do
			questOrder += 1
			local row = new("Frame", {
				Name = period .. index,
				Size = UDim2.new(1, -6, 0, 50),
				BackgroundColor3 = Theme.PanelLight,
				LayoutOrder = questOrder,
				ZIndex = 12,
				Parent = questScroll,
			}, { Widgets.corner(16), Widgets.stroke(FREE_LINE, 2, 0) })
			Widgets.label({
				Name = "Text",
				Text = "",
				Size = UDim2.new(1, -190, 0, 22),
				Position = UDim2.fromOffset(14, 5),
				TextXAlignment = Enum.TextXAlignment.Left,
				MaxTextSize = 16,
				ZIndex = 13,
				Parent = row,
			})
			Widgets.label({
				Name = "Status",
				Text = "",
				Font = Theme.FontBold,
				Size = UDim2.fromOffset(160, 22),
				Position = UDim2.new(1, -174, 0, 5),
				TextXAlignment = Enum.TextXAlignment.Right,
				MaxTextSize = 16,
				ZIndex = 13,
				Parent = row,
			})
			local back = new("Frame", {
				Name = "Bar",
				BackgroundColor3 = Color3.fromRGB(239, 233, 255),
				Size = UDim2.new(1, -28, 0, 10),
				Position = UDim2.fromOffset(14, 32),
				ZIndex = 13,
				Parent = row,
			}, { Widgets.corner(5) })
			new("Frame", {
				Name = "Fill",
				BackgroundColor3 = Color3.fromRGB(255, 212, 121),
				Size = UDim2.fromScale(0, 1),
				ZIndex = 13,
				Parent = back,
			}, { Widgets.corner(5) })
			table.insert((questRows :: any)[period], row)
		end
	end
	questSection("☀ Défis du jour (nouveaux à minuit)", "daily", Season.QuestsPerDay)
	questSection("🏆 Défis de la semaine (nouveaux le lundi)", "weekly", Season.QuestsPerWeek)

	-- Page « Calendrier » (12 jours de Noël)
	local calendarPage = page("Calendar")
	calendarTitle = Widgets.label({
		Name = "CalendarTitle",
		Text = "",
		Font = Theme.FontBold,
		TextColor3 = Theme.Gold,
		Size = UDim2.new(1, 0, 0, 26),
		TextXAlignment = Enum.TextXAlignment.Left,
		MaxTextSize = 19,
		ZIndex = 12,
		Parent = calendarPage,
	})
	Widgets.label({
		Text = "Du 24 décembre au 4 janvier : un cadeau par jour, à ouvrir le jour même.",
		TextColor3 = Theme.TextDim,
		Size = UDim2.new(1, 0, 0, 20),
		Position = UDim2.fromOffset(0, 28),
		TextXAlignment = Enum.TextXAlignment.Left,
		MaxTextSize = 15,
		ZIndex = 12,
		Parent = calendarPage,
	})
	local calendar = new("Frame", {
		Name = "CalendarGrid",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 196),
		Position = UDim2.fromOffset(0, 58),
		ZIndex = 12,
		Parent = calendarPage,
	}, {
		new("UIGridLayout", {
			CellSize = UDim2.new(1 / 6, -10, 0, 90),
			CellPadding = UDim2.fromOffset(10, 12),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	for day = 1, #Season.Calendar.rewards do
		local card = new("Frame", {
			Name = "Day" .. day,
			BackgroundColor3 = Theme.PanelLight,
			LayoutOrder = day,
			ZIndex = 12,
			Parent = calendar,
		}, { Widgets.corner(18), Widgets.stroke(FREE_LINE, 2.5, 0) })
		Widgets.label({
			Text = "🎁",
			Size = UDim2.new(1, 0, 0, 44),
			Position = UDim2.fromOffset(0, 8),
			MaxTextSize = 36,
			ZIndex = 13,
			Parent = card,
		})
		Widgets.label({
			Text = "Jour " .. day,
			Font = Theme.FontBold,
			Size = UDim2.new(1, -8, 0, 22),
			Position = UDim2.new(0, 4, 1, -30),
			MaxTextSize = 16,
			ZIndex = 13,
			Parent = card,
		})
		pill(card, {
			Name = "Check",
			Text = "✓",
			BackgroundColor3 = BADGE.claimed,
			Visible = false,
		})
		table.insert(calendarCards, card)
	end
	calendarButton = Widgets.button("🎁 Ouvrir le cadeau du jour", Theme.Pink, {
		Name = "OpenCalendar",
		Size = UDim2.new(0.6, 0, 0, 46),
		Position = UDim2.new(0.2, 0, 0, 266),
		ZIndex = 12,
		Parent = calendarPage,
	})
	Widgets.onClick(calendarButton, function()
		Net.get("SeasonAction"):FireServer("calendar")
	end)

	-- Page « Objets » (mes objets de saison)
	local wardrobePage = page("Wardrobe")
	local wardrobeScroll = new("ScrollingFrame", {
		Name = "WardrobeList",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollBarThickness = 6,
		ScrollBarImageColor3 = Theme.Stroke,
		ZIndex = 12,
		Parent = wardrobePage,
	}, { Widgets.list(8), new("UIPadding", { PaddingRight = UDim.new(0, 10), PaddingTop = UDim.new(0, 4) }) })
	wardrobeEmpty = Widgets.label({
		Name = "Empty",
		Text = "Tu n'as pas encore d'objet de saison : ils arrivent avec les paliers.",
		TextColor3 = Theme.TextDim,
		Size = UDim2.new(1, 0, 0, 30),
		MaxTextSize = 17,
		LayoutOrder = 0,
		ZIndex = 12,
		Parent = wardrobeScroll,
	})
	local ids = {}
	for id in Season.Cosmetics do
		table.insert(ids, id)
	end
	table.sort(ids)
	for index, id in ids do
		local cosmetic = Season.Cosmetics[id]
		local row = new("Frame", {
			Name = "Wardrobe_" .. id,
			Size = UDim2.new(1, -6, 0, 64),
			BackgroundColor3 = Theme.PanelLight,
			Visible = false,
			LayoutOrder = index,
			ZIndex = 12,
			Parent = wardrobeScroll,
		}, { Widgets.corner(16), Widgets.stroke(FREE_LINE, 2, 0) })
		Preview.new({ Size = UDim2.fromOffset(56, 56), Position = UDim2.fromOffset(6, 4), ZIndex = 13, Parent = row })
		Widgets.label({
			Text = cosmetic.name,
			Font = Theme.FontBold,
			Size = UDim2.new(1, -220, 0, 30),
			Position = UDim2.fromOffset(72, 17),
			TextXAlignment = Enum.TextXAlignment.Left,
			MaxTextSize = 17,
			ZIndex = 13,
			Parent = row,
		})
		if cosmetic.kind == "theme" then
			Widgets.label({
				Text = "Boutique 🛒 > Thèmes",
				TextColor3 = Theme.TextDim,
				Size = UDim2.fromOffset(132, 30),
				Position = UDim2.new(1, -142, 0, 17),
				MaxTextSize = 14,
				ZIndex = 13,
				Parent = row,
			})
		else
			local button = Widgets.button("Porter", Theme.Accent, {
				Name = "Toggle",
				Size = UDim2.fromOffset(120, 38),
				Position = UDim2.new(1, -132, 0, 13),
				ZIndex = 13,
				Parent = row,
			})
			Widgets.onClick(button, function()
				local worn = player:GetAttribute("Equip_" .. cosmetic.kind) == id
				Net.get("SeasonAction"):FireServer("equip", cosmetic.kind, if worn then "" else id)
			end)
		end
		wardrobeRows[id] = row
	end
	if Season.Cosmetics.santaArmor then
		Widgets.label({
			Text = "Les skins d'armure et de jet pack s'affichent quand ta base a débloqué l'armure ou le jet pack par la recherche.",
			TextColor3 = Theme.TextDim,
			TextScaled = false,
			TextSize = 14,
			TextWrapped = true,
			Size = UDim2.new(1, 0, 0, 40),
			LayoutOrder = #ids + 1,
			ZIndex = 12,
			Parent = wardrobeScroll,
		})
	end

	-- Barre du bas : onglets (gauche) et boutons d'achat (droite)
	local tabBar = new("Frame", {
		Name = "Tabs",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(410, 52),
		Position = UDim2.new(0, 20, 1, -68),
		ZIndex = 12,
		Parent = root,
	}, { Widgets.list(8, Enum.FillDirection.Horizontal, Enum.HorizontalAlignment.Left) })
	for index, entry in {
		{ key = "Pass", text = "🎁 Passe" },
		{ key = "Quests", text = "☀ Défis" },
		{ key = "Calendar", text = "📅 Calendrier" },
		{ key = "Wardrobe", text = "🎅 Objets" },
	} do
		local tab = Widgets.button(entry.text, Theme.PanelLight, {
			Name = "Tab_" .. entry.key,
			Size = UDim2.fromOffset(96, 52),
			LayoutOrder = index,
			ZIndex = 12,
			Parent = tabBar,
		})
		local constraint = tab:FindFirstChildOfClass("UITextSizeConstraint")
		if constraint then
			constraint.MaxTextSize = 16
		end
		if entry.key == "Calendar" then
			pill(tab, {
				Name = "Dot",
				Text = "1",
				BackgroundColor3 = BADGE.claimable,
				Size = UDim2.fromOffset(22, 22),
				Visible = false,
			})
		end
		Widgets.onClick(tab, function()
			showPage(entry.key)
		end)
		tabs[entry.key] = tab
	end

	local actions = new("Frame", {
		Name = "Actions",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Size = UDim2.fromOffset(412, 52),
		Position = UDim2.new(1, -20, 1, -68),
		ZIndex = 12,
		Parent = root,
	}, { Widgets.list(8, Enum.FillDirection.Horizontal, Enum.HorizontalAlignment.Right) })
	buyButton = Widgets.button("Débloquer le passe", Theme.Accent, {
		Name = "BuyPass",
		Size = UDim2.fromOffset(176, 52),
		LayoutOrder = 1,
		ZIndex = 12,
		Parent = actions,
	})
	Widgets.onClick(buyButton, function()
		local pass = product("SeasonPass")
		if pass then
			MarketplaceService:PromptProductPurchase(player, pass.id)
		end
	end)
	giftButton = Widgets.button("🎁 Offrir", Theme.Peach, {
		Name = "GiftPass",
		Size = UDim2.fromOffset(92, 52),
		LayoutOrder = 2,
		ZIndex = 12,
		Parent = actions,
	})
	Widgets.onClick(giftButton, function()
		giftList.Visible = not giftList.Visible
		if giftList.Visible then
			refreshGiftList()
		end
	end)
	claimButton = Widgets.button("Récupérer", Theme.Mint, {
		Name = "ClaimAll",
		Size = UDim2.fromOffset(128, 52),
		LayoutOrder = 3,
		ZIndex = 12,
		Parent = actions,
	})
	Widgets.onClick(claimButton, function()
		Net.get("SeasonAction"):FireServer("claimAll")
	end)
	for _, button in { buyButton, giftButton, claimButton } do
		local constraint = button:FindFirstChildOfClass("UITextSizeConstraint")
		if constraint then
			constraint.MaxTextSize = 18
		end
	end

	-- Liste « offrir à qui ? » (au-dessus du bouton Offrir)
	giftList = new("Frame", {
		Name = "GiftList",
		BackgroundColor3 = Theme.Panel,
		AnchorPoint = Vector2.new(1, 1),
		Size = UDim2.fromOffset(250, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Position = UDim2.new(1, -160, 1, -80),
		Visible = false,
		ZIndex = 20,
		Parent = root,
	}, { Widgets.list(6), Widgets.padding(10), Widgets.corner(18), Widgets.stroke(Theme.Stroke, 2.5, 0) })
	Widgets.label({
		Name = "Empty",
		Text = "Personne à qui offrir le passe sur ce serveur pour l'instant.",
		TextColor3 = Theme.TextDim,
		TextScaled = false,
		TextSize = 14,
		TextWrapped = true,
		Size = UDim2.new(1, 0, 0, 36),
		LayoutOrder = 0,
		ZIndex = 21,
		Parent = giftList,
	})

	showPage("Pass")

	-- pastille sur le bouton du menu
	local menuButton = Hud.menuButtons and Hud.menuButtons.Season
	if menuButton then
		badge = new("Frame", {
			Name = "Badge",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(1, -6, 0, 6),
			Size = UDim2.fromOffset(16, 16),
			BackgroundColor3 = Theme.Danger,
			Visible = false,
			ZIndex = 3,
			Parent = menuButton,
		}, { Widgets.corner(8), Widgets.stroke(Theme.Text, 1.5, 0) })
	end

	Hud.Opened:Connect(function(name)
		if name == "Season" then
			giftList.Visible = false
			refresh()
		end
	end)
	local watched = { "SeasonStars", "SeasonPremium", "SeasonClaimed", "SeasonQuests", "SeasonCalendar" }
	for id in Season.Cosmetics do
		table.insert(watched, "Cosmetic_" .. id)
	end
	for _, slot in Season.Slots do
		table.insert(watched, "Equip_" .. slot)
	end
	for _, attribute in watched do
		player:GetAttributeChangedSignal(attribute):Connect(function()
			refreshBadge()
			if Hud.isOpen("Season") then
				refresh()
			end
		end)
	end
	-- les aperçus 3D arrivent du serveur (ReplicatedStorage.Previews) : on rafraîchit quand ils sont là
	task.spawn(function()
		local previews = ReplicatedStorage:WaitForChild("Previews", 60)
		if previews then
			for _, viewport in modal:GetDescendants() do
				if viewport:IsA("ViewportFrame") then
					viewport:SetAttribute("PreviewState", nil)
				end
			end
			lastTier = -1
			refresh()
		end
	end)
	refresh()
	refreshBadge()
	task.spawn(function()
		while true do
			task.wait(5)
			local ok, err = pcall(function()
				refreshBadge()
				if Hud.isOpen("Season") then
					refresh()
				end
			end)
			if not ok then
				warn("[SeasonPanel] " .. tostring(err))
			end
		end
	end)
end

return SeasonPanel
