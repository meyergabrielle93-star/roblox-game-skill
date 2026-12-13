--[[
	Notifications — messages temporaires (à droite) et fenêtre d'invitation au duo.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)

local UI = script.Parent.Parent.UI
local Theme = require(UI.Theme)
local Widgets = require(UI.Widgets)
local Hud = require(script.Parent.Hud)
local Effects = require(script.Parent.Effects)

local new = Widgets.new

local Notifications = {}

local COLORS = {
	info = Theme.Info,
	success = Theme.Success,
	error = Theme.Danger,
	invite = Theme.Gold,
}
local MAX_TOASTS = 4
local order = 0

function Notifications.show(text: string, kind: string?)
	local area = Hud.toastArea
	if not area then
		return
	end
	local color = COLORS[kind or "info"] or Theme.Info
	order += 1
	local toast = new("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = Theme.Background,
		BackgroundTransparency = 0.1,
		LayoutOrder = order,
		Parent = area,
	}, {
		Widgets.corner(10),
		Widgets.stroke(color, 2, 0.1),
		Widgets.padding(10),
	})
	local label = Widgets.label({
		Text = text,
		TextScaled = false,
		TextSize = 17,
		TextWrapped = true,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, 0, 0, 0),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Theme.Text,
		Parent = toast,
	})

	-- au-delà de MAX_TOASTS, on retire les plus anciens
	local toasts = {}
	for _, child in area:GetChildren() do
		if child:IsA("Frame") then
			table.insert(toasts, child)
		end
	end
	table.sort(toasts, function(a, b)
		return a.LayoutOrder < b.LayoutOrder
	end)
	while #toasts > MAX_TOASTS do
		local oldest = table.remove(toasts, 1)
		if oldest then
			oldest:Destroy()
		end
	end

	if kind == "error" then
		Effects.playSound("Error")
	else
		Effects.playSound("Notify")
	end

	task.delay(4.5, function()
		if not toast.Parent then
			return
		end
		local info = TweenInfo.new(0.4)
		TweenService:Create(toast, info, { BackgroundTransparency = 1 }):Play()
		TweenService:Create(label, info, { TextTransparency = 1 }):Play()
		local stroke = toast:FindFirstChildOfClass("UIStroke")
		if stroke then
			TweenService:Create(stroke, info, { Transparency = 1 }):Play()
		end
		task.wait(0.45)
		toast:Destroy()
	end)
end

-- Fenêtre d'invitation ---------------------------------------------------------------------------------

local inviteFrame: Frame
local inviteLabel: TextLabel
local currentInvite: { fromUserId: number, expires: number }? = nil

local function respond(accepted: boolean)
	local invite = currentInvite
	currentInvite = nil
	inviteFrame.Visible = false
	if invite then
		Net.get("InviteRespond"):FireServer(invite.fromUserId, accepted)
	end
end

local function buildInvite()
	inviteFrame = new("Frame", {
		Name = "Invite",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 126),
		Size = UDim2.fromOffset(440, 170),
		BackgroundColor3 = Theme.Panel,
		Visible = false,
		ZIndex = 20,
		Parent = Hud.gui,
	}, {
		Widgets.corner(14),
		Widgets.stroke(Theme.Gold, 2.5, 0),
	})
	Hud.scaled(inviteFrame)
	inviteLabel = Widgets.label({
		Text = "",
		Size = UDim2.new(1, -24, 0, 86),
		Position = UDim2.fromOffset(12, 10),
		TextWrapped = true,
		MaxTextSize = 22,
		Parent = inviteFrame,
	})
	local accept = Widgets.button("Accepter", Theme.Success, {
		Size = UDim2.new(0.45, 0, 0, 50),
		Position = UDim2.new(0.03, 0, 1, -62),
		Parent = inviteFrame,
	})
	local decline = Widgets.button("Refuser", Theme.Danger, {
		Size = UDim2.new(0.45, 0, 0, 50),
		Position = UDim2.new(0.52, 0, 1, -62),
		Parent = inviteFrame,
	})
	Widgets.onClick(accept, function()
		respond(true)
	end)
	Widgets.onClick(decline, function()
		respond(false)
	end)
end

local function showInvite(fromUserId: number, fromName: string)
	currentInvite = { fromUserId = fromUserId, expires = os.clock() + Config.InviteTimeout }
	inviteFrame.Visible = true
	Effects.playSound("Invite")
	local invite = currentInvite
	task.spawn(function()
		while currentInvite == invite and invite do
			local left = math.ceil(invite.expires - os.clock())
			if left <= 0 then
				currentInvite = nil
				inviteFrame.Visible = false
				break
			end
			inviteLabel.Text = fromName
				.. " t'invite à construire sa base en DUO !\nArgent partagé, +20 % de revenus. ("
				.. left
				.. " s)"
			task.wait(0.5)
		end
	end)
end

function Notifications.init()
	buildInvite()
	Net.get("Notify").OnClientEvent:Connect(function(text, kind)
		if typeof(text) == "string" then
			Notifications.show(text, if typeof(kind) == "string" then kind else "info")
		end
	end)
	Net.get("InviteReceived").OnClientEvent:Connect(function(fromUserId, fromName)
		if typeof(fromUserId) == "number" and typeof(fromName) == "string" then
			showInvite(fromUserId, fromName)
		end
	end)
end

return Notifications
