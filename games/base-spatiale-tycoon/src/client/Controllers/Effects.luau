--[[
	Effects — sons, musique et effets visuels (uniquement côté client, purement décoratifs).
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Events = require(Shared.Events)
local Format = require(Shared.Format)
local Items = require(Shared.Items)
local Net = require(Shared.Net)
local Research = require(Shared.Research)

local Audio = require(script.Parent.Audio)
local PackOpening = require(script.Parent.PackOpening)
local State = require(script.Parent.State)

local player = Players.LocalPlayer

local Effects = {}

-- Joue un bruitage du catalogue (voir Audio). at : position dans le monde (son 3D).
function Effects.playSound(name: string, _volume: number?, at: Vector3?)
	Audio.play(name, if at then { at = at } else nil)
end

local function anchorAt(position: Vector3): Part
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Transparency = 1
	part.Size = Vector3.new(1, 1, 1)
	part.Position = position
	part.Parent = Workspace
	return part
end

-- Explosion d'étincelles à une position.
function Effects.burst(position: Vector3, color: Color3, amount: number?)
	local anchor = anchorAt(position)
	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = ColorSequence.new(color)
	emitter.LightEmission = 1
	emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8), NumberSequenceKeypoint.new(1, 0) })
	emitter.Lifetime = NumberRange.new(0.6, 1.2)
	emitter.Speed = NumberRange.new(12, 26)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Rate = 0
	emitter.Parent = anchor
	emitter:Emit(amount or 40)
	Debris:AddItem(anchor, 2)
end

-- Texte flottant "+120 CR" qui monte et disparaît.
function Effects.floatingText(position: Vector3, text: string, color: Color3)
	local anchor = anchorAt(position)
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(200, 50)
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.Parent = anchor
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.LuckiestGuy
	label.TextScaled = true
	label.Text = text
	label.TextColor3 = color
	label.TextStrokeTransparency = 0.2
	label.Parent = gui
	local info = TweenInfo.new(1.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(anchor, info, { Position = position + Vector3.new(0, 8, 0) }):Play()
	TweenService:Create(label, info, { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	Debris:AddItem(anchor, 1.5)
end

-- Fait "apparaître" un bâtiment fraîchement acheté (fondu).
local function popBuilding(itemId: string)
	local plot = State.plot
	local buildings = plot and plot:FindFirstChild("Buildings")
	local model = buildings and buildings:WaitForChild(itemId, 3)
	if not model then
		return
	end
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			local target = descendant.Transparency
			descendant.Transparency = 1
			TweenService:Create(descendant, TweenInfo.new(0.5), { Transparency = target }):Play()
		end
	end
end

local INK = Color3.fromRGB(75, 61, 120)

-- Contour encre autour des textes colorés des bannières (style doux de l'interface).
local function outlineText(label: TextLabel, color: Color3)
	if color == INK then
		return
	end
	local outline = Instance.new("UIStroke")
	outline.Color = INK
	outline.Thickness = 2
	outline.LineJoinMode = Enum.LineJoinMode.Round
	outline.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	outline.Parent = label
end

local function flash(color: Color3)
	local gui = player:FindFirstChild("PlayerGui")
	if not gui then
		return
	end
	local screen = Instance.new("ScreenGui")
	screen.IgnoreGuiInset = true
	screen.DisplayOrder = 50
	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = color
	frame.BackgroundTransparency = 0
	frame.Parent = screen
	screen.Parent = gui
	TweenService:Create(frame, TweenInfo.new(1.2), { BackgroundTransparency = 1 }):Play()
	Debris:AddItem(screen, 1.3)
end

-- Carte du scientifique tiré, au centre de l'écran, de la couleur de sa rareté.
function Effects.revealScientist(kindId: string, recruiter: string, isNew: boolean)
	local kind = Research.ScientistById[kindId]
	local gui = player:FindFirstChild("PlayerGui")
	if not kind or not gui then
		return
	end
	local rarityId = kind.rarity
	local rarity = Research.RarityById[rarityId]
	local pack = Research.PackById[kind.pack]
	local color = Color3.fromRGB(rarity.color[1], rarity.color[2], rarity.color[3])
	local rank = Research.RarityRank[rarityId] or 1
	Effects.playSound(if rank >= 4 then "RareScientist" else "Purchase", 0.7)
	if rank >= 4 then
		flash(color)
	end
	local screen = Instance.new("ScreenGui")
	screen.Name = "ScientistReveal"
	screen.DisplayOrder = 40
	screen.IgnoreGuiInset = true
	local frame = Instance.new("Frame")
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.42)
	frame.Size = UDim2.fromOffset(360, 200)
	frame.BackgroundColor3 = Color3.fromRGB(255, 248, 240)
	frame.BackgroundTransparency = 0.05
	frame.Parent = screen
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 16)
	corner.Parent = frame
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = 3
	stroke.Parent = frame
	local scale = Instance.new("UIScale")
	scale.Scale = 0.4
	scale.Parent = frame
	local lines = {
		{ text = if isNew then "Nouveau" else pack.name, size = 0.13, y = 0.05, color = INK },
		{ text = "👩‍🔬 " .. kind.name, size = 0.22, y = 0.2, color = color },
		{ text = kind.title, size = 0.12, y = 0.43, color = Color3.fromRGB(110, 98, 160) },
		{ text = rarity.name .. " (" .. rarity.chance .. " %)  ·  " .. Research.speedText(kind.speed) .. " PR/s", size = 0.16, y = 0.58, color = color },
		{ text = if recruiter ~= "" then "recruté par " .. recruiter else "", size = 0.11, y = 0.82, color = Color3.fromRGB(138, 127, 179) },
	}
	for _, line in lines do
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Position = UDim2.fromScale(0.05, line.y)
		label.Size = UDim2.fromScale(0.9, line.size)
		label.Font = Enum.Font.LuckiestGuy
		label.TextScaled = true
		label.TextColor3 = line.color
		label.Text = line.text
		label.Parent = frame
		outlineText(label, line.color)
	end
	screen.Parent = gui
	TweenService:Create(scale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	task.delay(2.4, function()
		TweenService:Create(scale, TweenInfo.new(0.25), { Scale = 0 }):Play()
	end)
	Debris:AddItem(screen, 2.8)
end

-- Largage offert à tout le serveur : une caisse tombe sur le coffre de ma base + une bannière.
function Effects.airdrop(giver: string, amount: number, position: Vector3?)
	Effects.playSound("Airdrop", 0.8)
	local gui = player:FindFirstChild("PlayerGui")
	if gui then
		local screen = Instance.new("ScreenGui")
		screen.Name = "AirdropBanner"
		screen.DisplayOrder = 40
		local frame = Instance.new("Frame")
		frame.AnchorPoint = Vector2.new(0.5, 0.5)
		frame.Position = UDim2.fromScale(0.5, 0.3)
		frame.Size = UDim2.fromOffset(420, 90)
		frame.BackgroundColor3 = Color3.fromRGB(255, 248, 240)
		frame.Parent = screen
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 16)
		corner.Parent = frame
		local stroke = Instance.new("UIStroke")
		stroke.Color = Color3.fromRGB(255, 200, 60)
		stroke.Thickness = 3
		stroke.Parent = frame
		local scale = Instance.new("UIScale")
		scale.Scale = 0.4
		scale.Parent = frame
		for _, line in {
			{ text = "Largage de " .. giver, y = 0.08, h = 0.46, color = Color3.fromRGB(255, 210, 70) },
			{ text = "+" .. Format.credits(amount), y = 0.56, h = 0.36, color = INK },
		} do
			local label = Instance.new("TextLabel")
			label.BackgroundTransparency = 1
			label.Position = UDim2.fromScale(0.05, line.y)
			label.Size = UDim2.fromScale(0.9, line.h)
			label.Font = Enum.Font.LuckiestGuy
			label.TextScaled = true
			label.TextColor3 = line.color
			label.Text = line.text
			label.Parent = frame
			outlineText(label, line.color)
		end
		screen.Parent = gui
		TweenService:Create(scale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		task.delay(3.5, function()
			TweenService:Create(scale, TweenInfo.new(0.25), { Scale = 0 }):Play()
		end)
		Debris:AddItem(screen, 4)
	end
	if not position then
		return
	end
	-- la caisse descend du ciel en parachute (visible seulement par ce joueur)
	local landing = position + Vector3.new(0, 8, 0)
	local crate = Instance.new("Part")
	crate.Name = "AirdropCrate"
	crate.Anchored = true
	crate.CanCollide = false
	crate.CanQuery = false
	crate.Size = Vector3.new(4, 4, 4)
	crate.Color = Color3.fromRGB(255, 200, 60)
	crate.Material = Enum.Material.Metal
	crate.CFrame = CFrame.new(landing + Vector3.new(0, 90, 0))
	local chute = Instance.new("Part")
	chute.Name = "Parachute"
	chute.Anchored = true
	chute.CanCollide = false
	chute.CanQuery = false
	chute.Shape = Enum.PartType.Ball
	chute.Size = Vector3.new(12, 5, 12)
	chute.Color = Color3.fromRGB(255, 80, 200)
	chute.Material = Enum.Material.SmoothPlastic
	chute.CFrame = crate.CFrame * CFrame.new(0, 8, 0)
	chute.Parent = crate
	local light = Instance.new("PointLight")
	light.Color = crate.Color
	light.Range = 16
	light.Parent = crate
	crate.Parent = Workspace
	local fall = TweenInfo.new(2.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(crate, fall, { CFrame = CFrame.new(landing) }):Play()
	TweenService:Create(chute, fall, { CFrame = CFrame.new(landing + Vector3.new(0, 8, 0)) }):Play()
	task.delay(2.7, function()
		Effects.burst(landing, Color3.fromRGB(255, 210, 70), 60)
		Effects.floatingText(landing + Vector3.new(0, 4, 0), "+" .. Format.credits(amount), Color3.fromRGB(255, 210, 70))
		crate:Destroy()
	end)
end

-- Grande bannière au centre de l'écran (événements, récompenses).
function Effects.banner(title: string, subtitle: string, color: Color3, duration: number?)
	local gui = player:FindFirstChild("PlayerGui")
	if not gui then
		return
	end
	local old = gui:FindFirstChild("EventBannerBig")
	if old then
		old:Destroy()
	end
	local screen = Instance.new("ScreenGui")
	screen.Name = "EventBannerBig"
	screen.DisplayOrder = 41
	local frame = Instance.new("Frame")
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.32)
	frame.Size = UDim2.fromOffset(520, 104)
	frame.BackgroundColor3 = Color3.fromRGB(255, 248, 240)
	frame.BackgroundTransparency = 0.1
	frame.Parent = screen
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 16)
	corner.Parent = frame
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = 3
	stroke.Parent = frame
	local scale = Instance.new("UIScale")
	scale.Scale = 0.4
	scale.Parent = frame
	for _, line in {
		{ text = title, y = 0.08, h = 0.5, color = color },
		{ text = subtitle, y = 0.6, h = 0.3, color = INK },
	} do
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Position = UDim2.fromScale(0.04, line.y)
		label.Size = UDim2.fromScale(0.92, line.h)
		label.Font = Enum.Font.LuckiestGuy
		label.TextScaled = true
		label.TextColor3 = line.color
		label.Text = line.text
		label.Parent = frame
		outlineText(label, line.color)
	end
	screen.Parent = gui
	local life = duration or 4
	TweenService:Create(scale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	task.delay(life - 0.4, function()
		TweenService:Create(scale, TweenInfo.new(0.25), { Scale = 0 }):Play()
	end)
	Debris:AddItem(screen, life)
end

-- Un cristal tombe du ciel dans l'Arène (traînée lumineuse).
function Effects.crystalFall(position: Vector3, color: Color3)
	local streak = Instance.new("Part")
	streak.Name = "CrystalStreak"
	streak.Anchored = true
	streak.CanCollide = false
	streak.CanQuery = false
	streak.CanTouch = false
	streak.Material = Enum.Material.Neon
	streak.Color = color
	streak.Size = Vector3.new(0.5, 10, 0.5)
	streak.CFrame = CFrame.new(position + Vector3.new(0, 70, 0))
	streak.Parent = Workspace
	TweenService:Create(streak, TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		CFrame = CFrame.new(position + Vector3.new(0, 4, 0)),
	}):Play()
	task.delay(0.56, function()
		Effects.burst(position, color, 18)
		streak:Destroy()
	end)
end

-- Pluie de météores : une boule de feu tombe en biais sur la zone rouge et frappe à l'heure dite.
function Effects.arenaMeteor(position: Vector3, fallTime: number)
	local rock = Instance.new("Part")
	rock.Name = "ArenaMeteor"
	rock.Shape = Enum.PartType.Ball
	rock.Anchored = true
	rock.CanCollide = false
	rock.CanQuery = false
	rock.CanTouch = false
	rock.CastShadow = false
	rock.Material = Enum.Material.Basalt
	rock.Color = Color3.fromRGB(70, 44, 36)
	rock.Size = Vector3.new(3.4, 3.4, 3.4)
	local start = position + Vector3.new(-45, 110, 30)
	rock.CFrame = CFrame.new(start)
	local glow = Instance.new("PointLight")
	glow.Color = Color3.fromRGB(255, 140, 60)
	glow.Range = 14
	glow.Brightness = 1.2
	glow.Parent = rock
	local fire = Instance.new("ParticleEmitter")
	fire.Texture = "rbxasset://textures/particles/fire_main.dds"
	fire.Color = ColorSequence.new(Color3.fromRGB(255, 190, 90), Color3.fromRGB(255, 80, 30))
	fire.Size = NumberSequence.new(3, 0.5)
	fire.Lifetime = NumberRange.new(0.3, 0.5)
	fire.Rate = 60
	fire.Speed = NumberRange.new(2)
	fire.LightEmission = 0.6
	fire.Parent = rock
	rock.Parent = Workspace
	local travel = math.max(0.4, fallTime - 0.05)
	-- la boule n'apparaît qu'à mi-chemin du délai : la zone rouge laisse le temps de s'écarter
	local wait = math.max(0, fallTime - math.min(travel, 0.9))
	rock.Transparency = 1
	fire.Enabled = false
	task.delay(wait, function()
		rock.Transparency = 0
		fire.Enabled = true
		TweenService:Create(rock, TweenInfo.new(fallTime - wait, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			CFrame = CFrame.new(position + Vector3.new(0, 1.5, 0)),
		}):Play()
	end)
	task.delay(fallTime, function()
		Effects.playSound("MeteorImpact", nil, position)
		Effects.burst(position + Vector3.new(0, 1, 0), Color3.fromRGB(255, 120, 40), 40)
		rock:Destroy()
	end)
end

-- Points affichés au-dessus d'un ramassage : « +1 pt », « +1,5 pts », « +6 pts ».
function Effects.pointsText(value: number): string
	local text = if value % 1 == 0 then tostring(value) else string.gsub(string.format("%.1f", value), "%.", ",")
	return "+" .. text .. " pt" .. (if value > 1 then "s" else "")
end

-- Vengeance : un éclair tombe du ciel sur la cible (visible par tout le serveur).
function Effects.revenge(position: Vector3, buyer: string, target: string)
	Effects.playSound("Revenge", 0.9)
	local top = position + Vector3.new(0, 120, 0)
	local bolt = Instance.new("Model")
	bolt.Name = "RevengeBolt"
	local previous = top
	local steps = 8
	for i = 1, steps do
		local point = top:Lerp(position, i / steps)
		if i < steps then
			point += Vector3.new(math.random(-6, 6), 0, math.random(-6, 6))
		end
		local length = (point - previous).Magnitude
		local segment = Instance.new("Part")
		segment.Anchored = true
		segment.CanCollide = false
		segment.CanQuery = false
		segment.CastShadow = false
		segment.Material = Enum.Material.Neon
		segment.Color = Color3.fromRGB(200, 150, 255)
		segment.Size = Vector3.new(1.2, 1.2, length)
		segment.CFrame = CFrame.lookAt((previous + point) / 2, point)
		segment.Parent = bolt
		previous = point
	end
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(200, 150, 255)
	light.Brightness = 6
	light.Range = 40
	light.Parent = bolt:FindFirstChildWhichIsA("BasePart")
	bolt.Parent = Workspace
	Effects.burst(position, Color3.fromRGB(200, 150, 255), 60)
	Effects.floatingText(position + Vector3.new(0, 6, 0), "Vengeance de " .. buyer, Color3.fromRGB(230, 200, 255))
	if target == player.DisplayName or buyer == player.DisplayName then
		flash(Color3.fromRGB(190, 140, 255))
	end
	for _, part in bolt:GetChildren() do
		if part:IsA("BasePart") then
			TweenService:Create(part, TweenInfo.new(0.6), { Transparency = 1 }):Play()
		end
	end
	Debris:AddItem(bolt, 0.7)
end

function Effects.init()
	-- sifflement des météorites qui tombent sur les bases
	task.spawn(function()
		local plots = Workspace:WaitForChild("Plots", 30)
		if not plots then
			return
		end
		plots.DescendantAdded:Connect(function(part)
			if part.Name == "Meteor" and part:IsA("BasePart") then
				Audio.play("Meteor", { at = part.CFrame.Position - Vector3.new(0, 100, 0) })
			end
		end)
	end)

	Net.get("Effect").OnClientEvent:Connect(function(kind, a, b, c, d)
		if kind == "purchase" and typeof(a) == "string" and typeof(b) == "Vector3" then
			local item = Items.ById[a]
			Effects.playSound("Purchase")
			Effects.playSound("Build", nil, b)
			Effects.burst(b + Vector3.new(0, 4, 0), Color3.fromRGB(90, 255, 140), 50)
			if item then
				Effects.floatingText(b + Vector3.new(0, 8, 0), item.name, Color3.fromRGB(255, 255, 255))
			end
			task.spawn(popBuilding, a)
		elseif kind == "meteor" and typeof(a) == "Vector3" and typeof(b) == "number" then
			Effects.playSound("Collect", nil, a)
			Effects.burst(a, Color3.fromRGB(255, 140, 40), 35)
			local who = if typeof(c) == "string" then " (" .. c .. ")" else ""
			Effects.floatingText(a + Vector3.new(0, 3, 0), "+" .. Format.credits(b) .. who, Color3.fromRGB(255, 200, 60))
		elseif kind == "meteorLanded" and typeof(a) == "Vector3" then
			Effects.playSound("MeteorImpact", nil, a)
			Effects.burst(a, Color3.fromRGB(255, 110, 30), 25)
		elseif kind == "launch" then
			Effects.playSound("Rebirth", 0.8)
		elseif kind == "rebirth" then
			flash(Color3.fromRGB(255, 255, 255))
		elseif kind == "vaultCollect" and typeof(a) == "number" and typeof(b) == "Vector3" then
			Effects.playSound("Collect", 0.6)
			Effects.burst(b + Vector3.new(0, 5, 0), Color3.fromRGB(255, 210, 70), 40)
			Effects.floatingText(b + Vector3.new(0, 9, 0), "+" .. Format.credits(a), Color3.fromRGB(255, 210, 70))
		elseif kind == "raidAlert" then
			Effects.playSound("Error", 0.7)
			flash(Color3.fromRGB(255, 40, 40))
		elseif kind == "raided" then
			flash(Color3.fromRGB(255, 40, 40)) -- l'alarme sonne ensuite en boucle (Audio)
		elseif kind == "vaultBlast" and typeof(a) == "Vector3" then
			Effects.playSound("VaultBlast", nil, a)
			Effects.burst(a + Vector3.new(0, 3, 0), Color3.fromRGB(255, 150, 50), 45)
		elseif kind == "raidSuccess" then
			Effects.playSound("RaidSuccess")
			flash(Color3.fromRGB(255, 210, 70))
		elseif kind == "zap" and typeof(a) == "Vector3" then
			Effects.playSound("Zap", 0.5)
			Effects.burst(a, Color3.fromRGB(255, 40, 60), 15)
		elseif kind == "flag" then
			Effects.playSound("Flag", 0.7)
		elseif kind == "scientist" and typeof(a) == "string" then
			if d == player.UserId then
				-- j'ai ouvert le paquet : grande animation selon la rareté
				PackOpening.play(a, c == true, Effects.playSound)
			else
				Effects.revealScientist(a, if typeof(b) == "string" then b else "", c == true)
			end
		elseif kind == "airdrop" and typeof(a) == "string" and typeof(b) == "number" then
			Effects.airdrop(a, b, if typeof(c) == "Vector3" then c else nil)
		elseif kind == "teleport" then
			Effects.playSound("Teleport", 0.6)
			flash(Color3.fromRGB(150, 220, 255))
			if typeof(a) == "Vector3" then
				Effects.burst(a, Color3.fromRGB(150, 220, 255), 30)
			end
		elseif kind == "revenge" and typeof(a) == "Vector3" and typeof(b) == "string" and typeof(c) == "string" then
			Effects.revenge(a, b, c)
		elseif kind == "research" then
			Effects.playSound("Research", 0.7)
			flash(Color3.fromRGB(120, 230, 255))
		elseif kind == "eventAnnounce" and typeof(a) == "string" and Events.ById[a] then
			local event = Events.ById[a]
			Effects.playSound("EventAnnounce")
			local solo = typeof(c) == "number" and c > 0
			Effects.banner(
				event.icon .. " " .. event.name,
				if solo then "Défi solo dans 1 min, à l'Arène" else "Dans 1 min, à l'Arène",
				Color3.fromRGB(255, 200, 60),
				5
			)
		elseif kind == "eventStart" and typeof(a) == "string" and Events.ById[a] then
			local event = Events.ById[a]
			Effects.playSound("EventStart")
			if a == "delivery" then
				Effects.playSound("SantaLaugh")
			end
			flash(Color3.fromRGB(255, 200, 60))
			local solo = typeof(c) == "number" and c > 0
			Effects.banner(
				if solo then "DÉFI SOLO · " .. string.upper(event.name) else event.icon .. " " .. string.upper(event.name),
				if solo then "Objectif : " .. c .. " " .. event.scoreUnit .. ". " .. event.description else event.description,
				Color3.fromRGB(255, 90, 90),
				6
			)
		elseif kind == "eventRush" and typeof(a) == "string" and Events.ById[a] then
			Effects.playSound("EventAnnounce")
			Effects.banner("POINTS ×2", "Dernières " .. Events.rushTime .. " secondes", Color3.fromRGB(255, 120, 60), 3)
		elseif kind == "eventEnd" and typeof(a) == "string" and Events.ById[a] then
			local event = Events.ById[a]
			Effects.playSound("EventEnd")
			local details = if typeof(d) == "table" then d else {}
			local mvp = if typeof(details.mvp) == "string" and details.mvp ~= "" then details.mvp else nil
			if typeof(details.solo) == "number" then
				Effects.banner(
					if details.success then "Défi réussi" else "Défi raté",
					"Score : " .. tostring(details.score) .. " / " .. details.solo .. " " .. event.scoreUnit,
					if details.success then Color3.fromRGB(90, 230, 140) else Color3.fromRGB(255, 200, 60),
					6
				)
			else
				local winners = if typeof(b) == "string" and b ~= "" then b else nil
				local subtitle = if winners
					then "+" .. math.floor((Events.championBonus - 1) * 100 + 0.5) .. " % jusqu'au prochain"
					else "Personne n'a marqué."
				if winners and mvp then
					subtitle ..= " · Meilleur joueur : " .. mvp
				end
				Effects.banner(if winners then winners else event.name .. " terminé", subtitle, Color3.fromRGB(255, 200, 60), 6)
			end
		elseif kind == "arenaMeteor" and typeof(a) == "Vector3" and typeof(b) == "number" then
			Effects.arenaMeteor(a, b)
		elseif kind == "crystalFall" and typeof(a) == "Vector3" and typeof(b) == "Color3" then
			Effects.crystalFall(a, b)
		elseif kind == "crystalPicked" and typeof(a) == "Vector3" and typeof(b) == "number" then
			Effects.playSound("CrystalPick", nil, a)
			Effects.burst(a, Color3.fromRGB(110, 230, 255), 25)
			Effects.floatingText(a + Vector3.new(0, 3, 0), Effects.pointsText(b), Color3.fromRGB(255, 220, 90))
		elseif kind == "reward" and typeof(a) == "string" and typeof(b) == "string" then
			Effects.playSound("Reward")
			Effects.banner("🎁 " .. a, b, Color3.fromRGB(90, 230, 140), 3.5)
		elseif kind == "seasonTier" and typeof(a) == "number" then
			Effects.playSound("SeasonTier")
			Effects.banner("Palier " .. a, "Récompense dans le menu Saison", Color3.fromRGB(230, 80, 90), 3.5)
		elseif kind == "seasonPremium" and typeof(a) == "string" then
			Effects.playSound("Premium")
			Effects.banner(
				"Passe premium",
				if a ~= "" then "Offert par " .. a else "Récompenses premium débloquées",
				Color3.fromRGB(255, 205, 80),
				4.5
			)
		end
	end)

end

return Effects
