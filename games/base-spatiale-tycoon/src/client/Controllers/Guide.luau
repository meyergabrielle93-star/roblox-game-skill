--[[
	Guide — une flèche lumineuse et une bulle d'aide indiquent quoi faire ensuite :
	  - sans base : le cercle vert de la base libre la plus proche ;
	  - avec base : le prochain bouton d'achat (le moins cher disponible) ;
	    si le coffre contient de quoi le payer, la flèche mène d'abord au coffre ;
	  - avec un butin : le chemin du retour vers sa base ;
	  - sans scientifique : la boutique de scientifiques.
	Désactivable dans les Réglages.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Format = require(Shared.Format)
local Items = require(Shared.Items)
local Research = require(Shared.Research)

local Hud = require(script.Parent.Hud)
local State = require(script.Parent.State)

local player = Players.LocalPlayer

local Guide = {}

local beam: Beam
local target: Attachment
local source: Attachment? = nil

local function rootPart(): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function nearestFreeClaimPad(from: Vector3): BasePart?
	local best, bestDistance = nil, math.huge
	for _, plot in State.allPlots() do
		if plot:GetAttribute("Status") == "free" then
			local static = plot:FindFirstChild("Static")
			local pad = static and static:FindFirstChild("ClaimPad")
			if pad and pad:IsA("BasePart") then
				local distance = (pad.Position - from).Magnitude
				if distance < bestDistance then
					best, bestDistance = pad, distance
				end
			end
		end
	end
	return best
end

local function nextPad(): (BasePart?, number)
	local plot = State.plot
	local pads = plot and plot:FindFirstChild("Pads")
	if not pads then
		return nil, 0
	end
	local best, bestCost = nil, math.huge
	for _, pad in pads:GetChildren() do
		if pad:IsA("BasePart") and pad:GetAttribute("State") == "available" then
			local cost = pad:GetAttribute("Cost")
			if typeof(cost) == "number" and cost < bestCost then
				best, bestCost = pad, cost
			end
		end
	end
	return best, bestCost
end

local function vaultDoor(): BasePart?
	local plot = State.plot
	local static = plot and plot:FindFirstChild("Static")
	local vault = static and static:FindFirstChild("Vault")
	local door = vault and vault:FindFirstChild("Door")
	return if door and door:IsA("BasePart") then door else nil
end

-- Présentoir central de la boutique de scientifiques.
local function shopStand(): BasePart?
	local world = Workspace:FindFirstChild("World")
	local shop = world and world:FindFirstChild("ScientistShop")
	local stand = shop and shop:FindFirstChild("Pack_" .. Research.Packs[#Research.Packs].id)
	local pedestal = stand and stand:FindFirstChild("Pedestal")
	return if pedestal and pedestal:IsA("BasePart") then pedestal else nil
end

local function cheapestPack(): number
	return Research.packCost(Research.Packs[1], State.number("Rebirths"))
end

-- Niveau de la tour (-1 sous-sol, 0 rez-de-chaussée, 1-2 étages, 3 toit) d'une hauteur du monde.
local function levelAt(plot: Model, y: number): number
	local floor = plot.PrimaryPart
	if not floor then
		return 0
	end
	local relative = y - (floor.Position.Y + floor.Size.Y / 2)
	if relative < -4 then
		return -1
	end
	return math.clamp(math.floor((relative + 2) / Items.Layout.Tower.levelHeight), 0, Items.Layout.Tower.roofLevel)
end

-- Cible sur un autre niveau : la flèche montre d'abord le panneau de l'ascenseur de mon niveau.
local function viaElevator(plot: Model?, root: BasePart?, targetPart: BasePart?): (BasePart?, boolean)
	if not plot or not root or not targetPart or not targetPart:IsDescendantOf(plot) then
		return targetPart, false
	end
	local here = levelAt(plot, root.Position.Y)
	local there = levelAt(plot, targetPart.Position.Y)
	if here == there then
		return targetPart, false
	end
	local wanted = if there > here then "ElevatorUp" else "ElevatorDown"
	for _, descendant in plot:GetDescendants() do
		if descendant.Name == wanted and descendant:IsA("ProximityPrompt") and descendant:GetAttribute("Level") == here then
			local panel = descendant.Parent
			if panel and panel:IsA("BasePart") then
				return panel, true
			end
		end
	end
	return targetPart, false
end

-- La flèche se cache pendant le tutoriel (c'est NOVA qui guide) et pendant les mini-jeux
-- de l'Arène (on ne peut rien acheter, tout le monde est sous le dôme).
function Guide.hidden(tutorialStep: any, eventPhase: any): boolean
	if typeof(tutorialStep) == "string" and tutorialStep ~= "" then
		return true
	end
	return eventPhase == "running" or eventPhase == "results"
end

local function update()
	local arena = State.arena()
	if Guide.hidden(Players.LocalPlayer:GetAttribute("TutorialStep"), arena and arena:GetAttribute("EventPhase")) then
		beam.Enabled = false
		if Players.LocalPlayer:GetAttribute("TutorialStep") == nil or Players.LocalPlayer:GetAttribute("TutorialStep") == "" then
			Hud.setHint(nil)
		end
		return
	end
	local root = rootPart()
	local targetPart: BasePart? = nil
	local hint: string? = nil

	if State.plot and (State.loot() > 0 or State.lootResearch() > 0) then
		local static = State.plot:FindFirstChild("Static")
		local claim = static and static:FindFirstChild("ClaimPad")
		targetPart = if claim and claim:IsA("BasePart") then claim else nil
		local science = if State.lootResearch() > 0 then " + " .. State.lootResearch() .. " PR" else ""
		hint = "Butin : " .. Format.credits(State.loot()) .. science .. ". Rentre chez toi."
	elseif
		State.plot
		and State.get("Status") == "active"
		and #State.scientists() == 0
		and State.number("OwnedCount") >= 2
		and State.number("Credits") >= cheapestPack()
	then
		targetPart = shopStand()
		hint = "Va ouvrir ton premier paquet à la boutique."
	elseif not State.plot then
		if root then
			targetPart = nearestFreeClaimPad(root.Position)
		end
		hint = if targetPart
			then "Suis la flèche jusqu'à une base libre."
			else "Tout est pris. Demande à un joueur seul de t'inviter."
	elseif State.get("Status") == "loading" then
		hint = "Chargement..."
	else
		local pad, cost = nextPad()
		local vault = State.number("Vault")
		local capacity = State.number("VaultCapacity")
		if pad then
			targetPart = pad
			local item = Items.ById[pad.Name]
			local name = if item then item.name else pad.Name
			local missing = cost - State.number("Credits")
			if missing > 0 and vault >= 1 and (vault >= missing or (capacity > 0 and vault >= capacity)) then
				targetPart = vaultDoor() or pad
				hint = "Vide ton coffre (" .. Format.credits(vault) .. ") pour : " .. name
			else
				hint = if missing > 0
					then "Prochain : " .. name .. ", il manque " .. Format.credits(missing)
					else "Prochain : " .. name .. " (" .. Format.cost(cost) .. ")"
			end
		elseif capacity > 0 and vault >= capacity then
			targetPart = vaultDoor()
			hint = "Ton coffre est plein."
		elseif State.get("CanRebirth") == true then
			hint = "La fusée est prête. Menu Hyperespace."
		end
	end

	local viaLift
	targetPart, viaLift = viaElevator(State.plot, root, targetPart)
	if viaLift and hint then
		hint ..= " (ascenseur au fond)"
	end

	local guideOn = State.setting("guide")
	Hud.setHint(if guideOn or not State.plot then hint else nil)

	if root and targetPart and guideOn then
		if not source or source.Parent ~= root then
			if source then
				source:Destroy()
			end
			local attachment = Instance.new("Attachment")
			attachment.Name = "GuideSource"
			attachment.Parent = root
			source = attachment
		end
		target.WorldPosition = targetPart.Position + Vector3.new(0, 1.5, 0)
		beam.Attachment0 = source
		local distance = (targetPart.Position - root.Position).Magnitude
		beam.Enabled = distance > 10
	else
		beam.Enabled = false
	end
end

function Guide.init()
	target = Instance.new("Attachment")
	target.Name = "GuideTarget"
	target.Parent = Workspace.Terrain

	beam = Instance.new("Beam")
	beam.Name = "GuideBeam"
	beam.Attachment1 = target
	beam.Color = ColorSequence.new(Color3.fromRGB(0, 220, 255), Color3.fromRGB(90, 255, 140))
	beam.Transparency = NumberSequence.new(0.35)
	beam.LightEmission = 1
	beam.FaceCamera = true
	beam.Width0 = 0.5
	beam.Width1 = 0.5
	beam.Segments = 1
	beam.Enabled = false
	beam.Parent = Workspace.Terrain

	task.spawn(function()
		while true do
			local ok, err = pcall(update)
			if not ok then
				warn("[Guide] " .. tostring(err))
			end
			task.wait(0.3)
		end
	end)
end

return Guide
