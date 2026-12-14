--[[
	RewardsPanel — fenêtre « 🎁 Récompenses » :
	  - calendrier de connexion sur 7 jours (bouton Récupérer) ;
	  - cadeaux de temps de jeu de la journée ;
	  - invitation d'amis (récompenses de parrainage et paliers) ;
	  - bonus « jouer entre amis ».
	Une pastille rouge sur le bouton du menu signale une récompense à récupérer, et la fenêtre
	s'ouvre toute seule la première fois qu'une récompense du jour est disponible.
	L'état vient des attributs du joueur (voir RewardService) ; le serveur décide de tout.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SocialService = game:GetService("SocialService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net)
local Research = require(Shared.Research)
local Rewards = require(Shared.Rewards)

local UI = script.Parent.Parent.UI
local Theme = require(UI.Theme)
local Widgets = require(UI.Widgets)
local Hud = require(script.Parent.Hud)
local State = require(script.Parent.State)

local new = Widgets.new
local player = Players.LocalPlayer

local RewardsPanel = {}

local dayCards: { Frame } = {}
local dailyTitle: TextLabel
local dailyButton: TextButton
local playtimeTitle: TextLabel
local giftRows: { Frame } = {}
local referralText: TextLabel
local friendsText: TextLabel
local pendingText: TextLabel
local badge: Frame? = nil
local autoOpened = false

local function packName(id: string): string
	local pack = Research.PackById[id]
	return if pack then pack.name else id
end

local function shortPack(id: string): string
	return (string.gsub(packName(id), "^Paquet ", ""))
end

-- Texte court d'une récompense pour les cartes du calendrier.
function RewardsPanel.shortText(reward: Rewards.Reward): string
	local parts = {}
	if reward.minutes then
		table.insert(parts, "💰 " .. reward.minutes .. " min")
	end
	if reward.pack then
		table.insert(parts, "🧪 " .. shortPack(reward.pack))
	end
	if reward.boost then
		table.insert(parts, "⚡ x2 " .. math.floor(reward.boost / 60) .. " min")
	end
	return table.concat(parts, "\n")
end

local function number(name: string, default: number): number
	local value = player:GetAttribute(name)
	return if typeof(value) == "number" then value else default
end

local function now(): number
	return Workspace:GetServerTimeNow()
end

local function dailyData(): Rewards.DailyData
	return { streak = number("DailyStreak", 0), lastDay = number("DailyLastDay", -1) }
end

local function playtimeData(): Rewards.PlaytimeData
	return {
		day = number("PlaytimeDay", -1),
		seconds = number("PlaytimeSeconds", 0),
		claimed = number("PlaytimeClaimed", 0),
	}
end

local function clockText(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	if seconds >= 3600 then
		return string.format("%d h %02d", seconds // 3600, (seconds % 3600) // 60)
	end
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

-- Y a-t-il quelque chose à récupérer ? (pastille du menu)
function RewardsPanel.hasClaimable(): boolean
	local time = now()
	if (Rewards.dailyStatus(dailyData(), time)) then
		return true
	end
	local index, wait = Rewards.nextPlaytime(playtimeData(), time)
	return index ~= nil and wait <= 0
end

local function refresh()
	local time = now()
	local hasBase = State.plot ~= nil
	-- calendrier
	local daily = dailyData()
	local canClaim, index, streak = Rewards.dailyStatus(daily, time)
	local shownStreak = if canClaim then math.max(0, streak - 1) else streak
	dailyTitle.Text = "📅 Connexion quotidienne · série de " .. shownStreak .. " jour" .. (if shownStreak > 1 then "s" else "")
	for day, card in dayCards do
		local done = day < index or (day == index and not canClaim)
		local today = day == index
		local stroke = card:FindFirstChildOfClass("UIStroke")
		card.BackgroundColor3 = if today and canClaim then Theme.PanelLight else Theme.Background
		card.BackgroundTransparency = if done then 0.5 else 0
		if stroke then
			stroke.Color = if today then Theme.Gold else Theme.Stroke
			stroke.Transparency = if today then 0 else 0.6
		end
		local check = card:FindFirstChild("Check") :: TextLabel
		check.Visible = done
	end
	if canClaim then
		dailyButton.Text = "🎁 Récupérer le jour " .. index
		Widgets.setEnabled(dailyButton, hasBase)
		if not hasBase then
			dailyButton.Text = "Revendique une base pour récupérer"
		end
	else
		dailyButton.Text = "Prochaine récompense dans " .. clockText(Rewards.dailyWait(daily, time))
		Widgets.setEnabled(dailyButton, false)
	end
	-- temps de jeu
	local playtime = playtimeData()
	local todaySeconds = if playtime.day == Rewards.dayIndex(time) then playtime.seconds else 0
	local claimed = if playtime.day == Rewards.dayIndex(time) then playtime.claimed else 0
	playtimeTitle.Text = "⏱️ Cadeaux de temps de jeu · aujourd'hui " .. math.floor(todaySeconds / 60) .. " min"
	for giftIndex, row in giftRows do
		local entry = Rewards.Playtime[giftIndex]
		local button = row:FindFirstChild("Claim") :: TextButton
		local wait = entry.at * 60 - todaySeconds
		if giftIndex <= claimed then
			button.Text = "✓ Reçu"
			Widgets.setEnabled(button, false)
		elseif giftIndex == claimed + 1 and wait <= 0 then
			button.Text = if hasBase then "Récupérer" else "Base requise"
			Widgets.setEnabled(button, hasBase)
		else
			button.Text = "dans " .. clockText(wait)
			Widgets.setEnabled(button, false)
		end
	end
	-- parrainage
	local count = number("ReferralCount", 0)
	local milestone = Rewards.nextMilestone(count)
	referralText.Text = "Amis venus grâce à toi : " .. count
		.. (if milestone then "  ·  prochain palier à " .. milestone.friends .. " amis : " .. Rewards.describe(milestone.reward, packName) else "  ·  tous les paliers atteints !")
	local friends = State.number("Friends")
	local bonus = math.floor((Rewards.friendMultiplier(friends) - 1) * 100 + 0.5)
	friendsText.Text = "🤝 Jouer entre amis : +" .. math.floor(Rewards.FriendBonus.perFriend * 100) .. " % de revenus par ami présent sur le serveur (max +"
		.. math.floor(Rewards.FriendBonus.perFriend * Rewards.FriendBonus.max * 100) .. " %). Actuellement : +" .. bonus .. " %."
	local pending = number("PendingRewards", 0)
	pendingText.Visible = pending > 0
	pendingText.Text = "🎁 " .. pending .. " récompense" .. (if pending > 1 then "s" else "") .. " de parrainage en attente : revendique une base pour les recevoir !"
end
RewardsPanel.refresh = refresh

local function refreshBadge()
	local claimable = RewardsPanel.hasClaimable()
	if badge then
		badge.Visible = claimable
	end
	-- ouverture automatique : une fois, dès qu'une récompense du jour est disponible et qu'on a une base
	if not autoOpened and State.plot ~= nil and (Rewards.dailyStatus(dailyData(), now())) and player:GetAttribute("Loaded") == true then
		autoOpened = true
		Hud.open("Rewards")
	end
end
RewardsPanel.refreshBadge = refreshBadge

local function inviteFriend()
	local ok, canInvite = pcall(function()
		return SocialService:CanSendGameInviteAsync(player)
	end)
	if ok and canInvite then
		pcall(function()
			local options = Instance.new("ExperienceInviteOptions")
			options.PromptMessage = "Viens construire une base spatiale avec moi !"
			SocialService:PromptGameInvite(player, options)
		end)
	end
end

function RewardsPanel.init()
	local _, content = Hud.createModal("Rewards", "🎁 Récompenses", 580)
	local order = 0
	local function nextOrder(): number
		order += 1
		return order
	end
	local function sectionLabel(text: string): TextLabel
		return Widgets.label({
			Text = text,
			Font = Theme.FontBold,
			TextColor3 = Theme.Gold,
			Size = UDim2.new(1, 0, 0, 26),
			TextXAlignment = Enum.TextXAlignment.Left,
			MaxTextSize = 20,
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

	pendingText = note("", Theme.Gold)
	pendingText.Visible = false

	-- Calendrier de connexion
	dailyTitle = sectionLabel("📅 Connexion quotidienne")
	note("Reviens chaque jour : la série monte jusqu'au jour 7. Si tu rates un jour, elle repart au jour 1.")
	local calendar = new("Frame", {
		Name = "Calendar",
		Size = UDim2.new(1, 0, 0, 92),
		BackgroundTransparency = 1,
		LayoutOrder = nextOrder(),
		Parent = content,
	}, { Widgets.list(4, Enum.FillDirection.Horizontal, Enum.HorizontalAlignment.Center) })
	for day, reward in Rewards.Daily do
		local card = new("Frame", {
			Name = "Day" .. day,
			Size = UDim2.new(1 / #Rewards.Daily, -4, 1, 0),
			BackgroundColor3 = Theme.Background,
			LayoutOrder = day,
			Parent = calendar,
		}, { Widgets.corner(8), Widgets.stroke(Theme.Stroke, 1.5, 0.6) })
		Widgets.label({
			Text = "Jour " .. day,
			Font = Theme.FontBold,
			TextColor3 = if day == #Rewards.Daily then Theme.Gold else Theme.Text,
			Size = UDim2.new(1, -6, 0, 20),
			Position = UDim2.fromOffset(3, 4),
			MaxTextSize = 14,
			Parent = card,
		})
		Widgets.label({
			Text = RewardsPanel.shortText(reward),
			TextColor3 = Theme.TextDim,
			Size = UDim2.new(1, -6, 1, -48),
			Position = UDim2.fromOffset(3, 24),
			TextWrapped = true,
			MaxTextSize = 13,
			Parent = card,
		})
		Widgets.label({
			Name = "Check",
			Text = "✓",
			Font = Theme.FontBlack,
			TextColor3 = Theme.Success,
			AnchorPoint = Vector2.new(0.5, 1),
			Size = UDim2.fromOffset(22, 20),
			Position = UDim2.new(0.5, 0, 1, -2),
			MaxTextSize = 18,
			Visible = false,
			Parent = card,
		})
		table.insert(dayCards, card)
	end
	dailyButton = Widgets.button("🎁 Récupérer", Theme.Success, {
		Name = "ClaimDaily",
		Size = UDim2.new(1, 0, 0, 40),
		LayoutOrder = nextOrder(),
		Parent = content,
	})
	Widgets.onClick(dailyButton, function()
		Net.get("ClaimReward"):FireServer("daily")
	end)

	-- Temps de jeu
	playtimeTitle = sectionLabel("⏱️ Cadeaux de temps de jeu")
	note("Plus tu joues dans la journée, plus tu débloques de cadeaux (le compteur repart à zéro chaque jour à minuit, heure universelle).")
	for giftIndex, entry in Rewards.Playtime do
		local row = new("Frame", {
			Name = "Gift" .. giftIndex,
			Size = UDim2.new(1, 0, 0, 38),
			BackgroundColor3 = Theme.Background,
			LayoutOrder = nextOrder(),
			Parent = content,
		}, { Widgets.corner(8) })
		Widgets.label({
			Text = "🎁 " .. entry.at .. " min  —  " .. Rewards.describe(entry.reward, packName),
			Size = UDim2.new(1, -150, 1, -8),
			Position = UDim2.fromOffset(10, 4),
			TextXAlignment = Enum.TextXAlignment.Left,
			MaxTextSize = 15,
			Parent = row,
		})
		local button = Widgets.button("", Theme.Success, {
			Name = "Claim",
			Size = UDim2.fromOffset(130, 30),
			Position = UDim2.new(1, -136, 0, 4),
			Parent = row,
		})
		Widgets.onClick(button, function()
			Net.get("ClaimReward"):FireServer("playtime")
		end)
		table.insert(giftRows, row)
	end

	-- Parrainage
	sectionLabel("👥 Inviter des amis")
	note("Pour chaque ami qui rejoint le jeu grâce à ton invitation : " .. Rewards.describe(Rewards.Referral.perFriend, packName)
		.. ". Ton ami reçoit aussi un cadeau de bienvenue : " .. Rewards.describe(Rewards.Referral.welcome, packName) .. ".")
	referralText = note("", Theme.Text)
	local inviteButton = Widgets.button("👥 Inviter un ami", Theme.Accent, {
		Name = "Invite",
		Size = UDim2.new(1, 0, 0, 40),
		LayoutOrder = nextOrder(),
		Parent = content,
	})
	Widgets.onClick(inviteButton, inviteFriend)
	friendsText = note("", Theme.TextDim)

	-- pastille sur le bouton du menu
	local menuButton = Hud.menuButtons and Hud.menuButtons.Rewards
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
		if name == "Rewards" then
			refresh()
		end
	end)
	refresh()
	refreshBadge()
	task.spawn(function()
		while true do
			task.wait(1)
			local ok, err = pcall(function()
				refreshBadge()
				if Hud.isOpen("Rewards") then
					refresh()
				end
			end)
			if not ok then
				warn("[RewardsPanel] " .. tostring(err))
			end
		end
	end)
end

return RewardsPanel
