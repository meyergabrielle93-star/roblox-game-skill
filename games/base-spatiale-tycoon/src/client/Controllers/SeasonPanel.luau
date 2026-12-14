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
local Theme = require(UI.Theme)
local Widgets = require(UI.Widgets)
local Hud = require(script.Parent.Hud)
local State = require(script.Parent.State)

local new = Widgets.new
local player = Players.LocalPlayer

local SeasonPanel = {}

local PREMIUM_COLOR = Color3.fromRGB(255, 200, 70)
local XMAS_RED = Color3.fromRGB(215, 70, 80)

local headerText: TextLabel
local progressText: TextLabel
local progressFill: Frame
local premiumText: TextLabel
local buyButton: TextButton
local giftButton: TextButton
local tiersButton: TextButton
local giftList: Frame
local claimButton: TextButton
local calendarTitle: TextLabel
local calendarButton: TextButton
local calendarCards: { Frame } = {}
local questRows: { daily: { Frame }, weekly: { Frame } } = { daily = {}, weekly = {} }
local tierRows: { Frame } = {}
local wardrobeRows: { [string]: Frame } = {}
local wardrobeEmpty: TextLabel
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
			local button = Widgets.button("🎁 " .. other.DisplayName, XMAS_RED, {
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

local function refresh()
	local time = now()
	local data = SeasonPanel.data()
	local tier, into = Season.tierOf(data.stars)
	local active = Season.isActive(time)
	-- en-tête
	if active then
		headerText.Text = Season.Current.icon .. " " .. Season.Current.name .. " · se termine dans " .. durationText(Season.secondsLeft(time))
	elseif time < Season.Current.startsAt then
		headerText.Text = Season.Current.icon .. " " .. Season.Current.name .. " · commence dans " .. durationText(Season.Current.startsAt - time)
	else
		headerText.Text = Season.Current.icon .. " " .. Season.Current.name .. " · saison terminée"
	end
	-- progression
	if tier >= Season.Current.tiers then
		progressText.Text = "Palier " .. tier .. " / " .. Season.Current.tiers .. " · passe terminé, bravo !"
		progressFill.Size = UDim2.fromScale(1, 1)
	else
		progressText.Text = "Palier " .. tier .. " / " .. Season.Current.tiers .. " · " .. math.floor(into) .. " / " .. Season.Current.starsPerTier .. " ⭐ pour le palier " .. (tier + 1)
		progressFill.Size = UDim2.fromScale(math.clamp(into / Season.Current.starsPerTier, 0, 1), 1)
	end
	-- passe premium
	local passProduct = product("SeasonPass")
	local giftProduct = product("SeasonGift")
	local tiersProduct = product("SeasonTiers")
	if data.premium then
		premiumText.Text = "⭐ Passe premium actif : toutes les récompenses premium sont à toi !"
		premiumText.TextColor3 = PREMIUM_COLOR
	elseif passProduct then
		premiumText.Text = "⭐ Le passe premium débloque la deuxième récompense de chaque palier, même celles déjà atteintes."
		premiumText.TextColor3 = Theme.TextDim
	else
		premiumText.Text = "⭐ Passe premium bientôt disponible."
		premiumText.TextColor3 = Theme.TextDim
	end
	buyButton.Visible = not data.premium and passProduct ~= nil and active
	buyButton.Text = "⭐ Passe premium · " .. priceText(passProduct, "")
	giftButton.Visible = giftProduct ~= nil and active
	giftButton.Text = "🎁 Offrir · " .. priceText(giftProduct, "")
	tiersButton.Visible = tiersProduct ~= nil and active and tier < Season.Current.tiers
	tiersButton.Text = "⏩ +" .. Season.Current.tierSkip .. " paliers · " .. priceText(tiersProduct, "")
	-- tout récupérer
	local claimable = Season.claimable(data)
	local canClaim = Season.canClaim(time)
	claimButton.Text = if #claimable > 0 then "🎁 Tout récupérer (" .. #claimable .. ")" else "Rien à récupérer pour l'instant"
	Widgets.setEnabled(claimButton, #claimable > 0 and canClaim)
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
		card.BackgroundColor3 = if isToday and not opened then Theme.PanelLight else Theme.Background
		card.BackgroundTransparency = if opened or (today ~= nil and day < today) then 0.5 else 0
		local check = card:FindFirstChild("Check") :: TextLabel
		check.Visible = opened
		local stroke = card:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Color = if isToday then PREMIUM_COLOR else Theme.Stroke
			stroke.Transparency = if isToday then 0 else 0.6
		end
	end
	local canOpen = today ~= nil and not data.calendar[tostring(today)]
	calendarButton.Visible = today ~= nil
	calendarButton.Text = if canOpen then "🎁 Ouvrir le cadeau du jour " .. today else "Cadeau du jour ouvert : reviens demain !"
	Widgets.setEnabled(calendarButton, canOpen and State.plot ~= nil)
	-- défis
	local list = quests()
	for _, period in { "daily", "weekly" } do
		local views = (list :: any)[period] :: { QuestView }
		for index, row in (questRows :: any)[period] :: { Frame } do
			local view = views[index]
			row.Visible = view ~= nil
			if view then
				local text = row:FindFirstChild("Text") :: TextLabel
				local status = row:FindFirstChild("Status") :: TextLabel
				local fill = (row:FindFirstChild("Bar") :: Frame):FindFirstChild("Fill") :: Frame
				text.Text = (if view.done then "✅ " else "") .. view.text
				status.Text = if view.done then "+" .. view.stars .. " ⭐ ✓" else view.progress .. " / " .. view.target .. " · " .. view.stars .. " ⭐"
				status.TextColor3 = if view.done then Theme.Success else PREMIUM_COLOR
				fill.Size = UDim2.fromScale(math.clamp(view.progress / math.max(1, view.target), 0, 1), 1)
			end
		end
	end
	-- paliers
	for index, row in tierRows do
		local reached = index <= tier
		row.BackgroundTransparency = if reached then 0 else 0.45
		for _, track in { "free", "premium" } do
			local cell = row:FindFirstChild(if track == "free" then "Free" else "Premium") :: TextLabel
			local claimed = Season.isClaimed(data, track, index)
			local locked = track == "premium" and not data.premium
			local prefix = if claimed then "✓ " elseif reached and not locked then "🎁 " elseif locked then "🔒 " else ""
			cell.Text = prefix .. SeasonPanel.describe(Season.rewardAt(track, index))
			cell.TextTransparency = if claimed then 0.45 else 0
		end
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

function SeasonPanel.init()
	local _, content = Hud.createModal("Season", "🎄 Saison", 600)
	local order = 0
	local function nextOrder(): number
		order += 1
		return order
	end
	local function sectionLabel(text: string, color: Color3?): TextLabel
		return Widgets.label({
			Text = text,
			Font = Theme.FontBold,
			TextColor3 = color or Theme.Gold,
			Size = UDim2.new(1, 0, 0, 26),
			TextXAlignment = Enum.TextXAlignment.Left,
			MaxTextSize = 19,
			LayoutOrder = nextOrder(),
			Parent = content,
		})
	end
	local function note(text: string, color: Color3?): TextLabel
		return Widgets.label({
			Text = text,
			TextScaled = false,
			TextSize = 15,
			TextWrapped = true,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.new(1, 0, 0, 0),
			TextColor3 = color or Theme.TextDim,
			TextXAlignment = Enum.TextXAlignment.Left,
			LayoutOrder = nextOrder(),
			Parent = content,
		})
	end
	local function bar(parent: Instance, height: number, color: Color3): (Frame, Frame)
		local back = new("Frame", {
			Name = "Bar",
			Size = UDim2.new(1, 0, 0, height),
			BackgroundColor3 = Theme.Background,
			Parent = parent,
		}, { Widgets.corner(height // 2) })
		local fill = new("Frame", {
			Name = "Fill",
			Size = UDim2.fromScale(0, 1),
			BackgroundColor3 = color,
			Parent = back,
		}, { Widgets.corner(height // 2) })
		return back, fill
	end

	-- En-tête et progression
	headerText = sectionLabel("", XMAS_RED)
	note(Season.Current.story .. " Gagne des ⭐ " .. Season.Current.starName .. " en jouant (" .. Season.Current.starsPerMinute
		.. " par minute) et avec les défis : chaque palier coûte " .. Season.Current.starsPerTier .. " ⭐.")
	progressText = note("", Theme.Text)
	local progressBar
	progressBar, progressFill = bar(content, 14, XMAS_RED)
	progressBar.LayoutOrder = nextOrder()

	-- Passe premium
	premiumText = note("")
	local buttons = new("Frame", {
		Name = "PremiumButtons",
		Size = UDim2.new(1, 0, 0, 38),
		BackgroundTransparency = 1,
		LayoutOrder = nextOrder(),
		Parent = content,
	}, { Widgets.list(6, Enum.FillDirection.Horizontal, Enum.HorizontalAlignment.Center) })
	buyButton = Widgets.button("⭐ Passe premium", PREMIUM_COLOR, {
		Name = "BuyPass",
		Size = UDim2.new(0.4, -4, 1, 0),
		LayoutOrder = 1,
		Parent = buttons,
	})
	Widgets.onClick(buyButton, function()
		local pass = product("SeasonPass")
		if pass then
			MarketplaceService:PromptProductPurchase(player, pass.id)
		end
	end)
	giftButton = Widgets.button("🎁 Offrir", XMAS_RED, {
		Name = "GiftPass",
		Size = UDim2.new(0.3, -4, 1, 0),
		LayoutOrder = 2,
		Parent = buttons,
	})
	Widgets.onClick(giftButton, function()
		giftList.Visible = not giftList.Visible
		if giftList.Visible then
			refreshGiftList()
		end
	end)
	tiersButton = Widgets.button("⏩ +5 paliers", Theme.Accent, {
		Name = "BuyTiers",
		Size = UDim2.new(0.3, -4, 1, 0),
		LayoutOrder = 3,
		Parent = buttons,
	})
	Widgets.onClick(tiersButton, function()
		local tiers = product("SeasonTiers")
		if tiers then
			MarketplaceService:PromptProductPurchase(player, tiers.id)
		end
	end)
	giftList = new("Frame", {
		Name = "GiftList",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Visible = false,
		LayoutOrder = nextOrder(),
		Parent = content,
	}, { Widgets.list(4) })
	Widgets.label({
		Name = "Empty",
		Text = "Personne à qui offrir le passe sur ce serveur pour l'instant.",
		TextColor3 = Theme.TextDim,
		Size = UDim2.new(1, 0, 0, 24),
		MaxTextSize = 15,
		LayoutOrder = 0,
		Parent = giftList,
	})

	claimButton = Widgets.button("🎁 Tout récupérer", Theme.Success, {
		Name = "ClaimAll",
		Size = UDim2.new(1, 0, 0, 40),
		LayoutOrder = nextOrder(),
		Parent = content,
	})
	Widgets.onClick(claimButton, function()
		Net.get("SeasonAction"):FireServer("claimAll")
	end)

	-- Calendrier des 12 jours de Noël
	calendarTitle = sectionLabel("📅 Les 12 jours de Noël")
	note("Du 24 décembre au 4 janvier : un cadeau par jour, à ouvrir le jour même.")
	local calendar = new("Frame", {
		Name = "Calendar",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = nextOrder(),
		Parent = content,
	}, {
		new("UIGridLayout", {
			CellSize = UDim2.new(1 / 6, -5, 0, 44),
			CellPadding = UDim2.fromOffset(5, 5),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	for day = 1, #Season.Calendar.rewards do
		local card = new("Frame", {
			Name = "Day" .. day,
			BackgroundColor3 = Theme.Background,
			LayoutOrder = day,
			Parent = calendar,
		}, { Widgets.corner(8), Widgets.stroke(Theme.Stroke, 1.5, 0.6) })
		Widgets.label({
			Text = "🎁 " .. day,
			Font = Theme.FontBold,
			Size = UDim2.new(1, -4, 1, -4),
			Position = UDim2.fromOffset(2, 2),
			MaxTextSize = 16,
			Parent = card,
		})
		Widgets.label({
			Name = "Check",
			Text = "✓",
			Font = Theme.FontBlack,
			TextColor3 = Theme.Success,
			AnchorPoint = Vector2.new(1, 0),
			Size = UDim2.fromOffset(16, 16),
			Position = UDim2.new(1, -2, 0, 2),
			MaxTextSize = 14,
			Visible = false,
			Parent = card,
		})
		table.insert(calendarCards, card)
	end
	calendarButton = Widgets.button("🎁 Ouvrir le cadeau du jour", XMAS_RED, {
		Name = "OpenCalendar",
		Size = UDim2.new(1, 0, 0, 36),
		LayoutOrder = nextOrder(),
		Parent = content,
	})
	Widgets.onClick(calendarButton, function()
		Net.get("SeasonAction"):FireServer("calendar")
	end)

	-- Défis
	local function questSection(title: string, period: string, count: number)
		sectionLabel(title)
		for index = 1, count do
			local row = new("Frame", {
				Name = period .. index,
				Size = UDim2.new(1, 0, 0, 44),
				BackgroundColor3 = Theme.Background,
				LayoutOrder = nextOrder(),
				Parent = content,
			}, { Widgets.corner(8) })
			Widgets.label({
				Name = "Text",
				Text = "",
				Size = UDim2.new(1, -150, 0, 22),
				Position = UDim2.fromOffset(10, 3),
				TextXAlignment = Enum.TextXAlignment.Left,
				MaxTextSize = 15,
				Parent = row,
			})
			Widgets.label({
				Name = "Status",
				Text = "",
				Font = Theme.FontBold,
				Size = UDim2.fromOffset(136, 22),
				Position = UDim2.new(1, -142, 0, 3),
				TextXAlignment = Enum.TextXAlignment.Right,
				MaxTextSize = 15,
				Parent = row,
			})
			local back = bar(row, 8, PREMIUM_COLOR)
			back.Size = UDim2.new(1, -20, 0, 8)
			back.Position = UDim2.fromOffset(10, 30)
			table.insert((questRows :: any)[period], row)
		end
	end
	questSection("✅ Défis du jour (nouveaux à minuit)", "daily", Season.QuestsPerDay)
	questSection("🏆 Défis de la semaine (nouveaux le lundi)", "weekly", Season.QuestsPerWeek)

	-- Paliers
	sectionLabel("🎄 Paliers · gratuit  |  ⭐ premium")
	for index = 1, Season.Current.tiers do
		local row = new("Frame", {
			Name = "Tier" .. index,
			Size = UDim2.new(1, 0, 0, 40),
			BackgroundColor3 = Theme.Background,
			LayoutOrder = nextOrder(),
			Parent = content,
		}, { Widgets.corner(8) })
		Widgets.label({
			Name = "Number",
			Text = tostring(index),
			Font = Theme.FontBlack,
			TextColor3 = XMAS_RED,
			Size = UDim2.fromOffset(34, 32),
			Position = UDim2.fromOffset(4, 4),
			MaxTextSize = 18,
			Parent = row,
		})
		Widgets.label({
			Name = "Free",
			Text = "",
			Size = UDim2.new(0.5, -26, 1, -6),
			Position = UDim2.fromOffset(40, 3),
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			MaxTextSize = 13,
			Parent = row,
		})
		Widgets.label({
			Name = "Premium",
			Text = "",
			TextColor3 = PREMIUM_COLOR,
			Size = UDim2.new(0.5, -26, 1, -6),
			Position = UDim2.new(0.5, 18, 0, 3),
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			MaxTextSize = 13,
			Parent = row,
		})
		table.insert(tierRows, row)
	end

	-- Objets de saison
	sectionLabel("🎅 Mes objets de saison")
	wardrobeEmpty = note("Tu n'as pas encore d'objet de saison : ils arrivent avec les paliers.")
	local ids = {}
	for id in Season.Cosmetics do
		table.insert(ids, id)
	end
	table.sort(ids)
	for _, id in ids do
		local cosmetic = Season.Cosmetics[id]
		local row = new("Frame", {
			Name = "Wardrobe_" .. id,
			Size = UDim2.new(1, 0, 0, 38),
			BackgroundColor3 = Theme.Background,
			Visible = false,
			LayoutOrder = nextOrder(),
			Parent = content,
		}, { Widgets.corner(8) })
		Widgets.label({
			Text = cosmetic.icon .. " " .. cosmetic.name,
			Size = UDim2.new(1, -140, 1, -8),
			Position = UDim2.fromOffset(10, 4),
			TextXAlignment = Enum.TextXAlignment.Left,
			MaxTextSize = 15,
			Parent = row,
		})
		if cosmetic.kind == "theme" then
			Widgets.label({
				Text = "Boutique 🛒 > Thèmes",
				TextColor3 = Theme.TextDim,
				Size = UDim2.fromOffset(126, 28),
				Position = UDim2.new(1, -132, 0, 5),
				MaxTextSize = 13,
				Parent = row,
			})
		else
			local button = Widgets.button("Porter", Theme.Accent, {
				Name = "Toggle",
				Size = UDim2.fromOffset(120, 28),
				Position = UDim2.new(1, -126, 0, 5),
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
		note("Les skins d'armure et de jet pack s'affichent quand ta base a débloqué l'armure ou le jet pack par la recherche.")
	end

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
