--[[
	TitleService — titre affiché au-dessus de la tête des joueurs (et devant leur nom dans le chat).

	Plusieurs sources peuvent donner un titre (`TitleService.addProvider`), par ordre de priorité :
	  1. champions du dernier événement de l'Arène (EventService) ;
	  2. titres permanents de parrainage (RewardService).
	Le premier titre trouvé est affiché. Attributs joueur répliqués : Title (texte), TitleColor (Color3).
]]

local Players = game:GetService("Players")

local TitleService = {}

export type Provider = (player: Player) -> (string?, Color3?)

local providers: { Provider } = {}

function TitleService.addProvider(provider: Provider)
	table.insert(providers, provider)
end

-- Titre actuel d'un joueur selon les sources (nil : aucun).
function TitleService.compute(player: Player): (string?, Color3?)
	for _, provider in providers do
		local text, color = provider(player)
		if text and text ~= "" then
			return text, color
		end
	end
	return nil, nil
end

local function head(character: Model?): BasePart?
	if not character or typeof(character) ~= "Instance" then
		return nil
	end
	local part = character:FindFirstChild("Head") or character:FindFirstChild("HumanoidRootPart")
	return if part and part:IsA("BasePart") then part else nil
end

-- Panneau au-dessus de la tête (recréé à chaque réapparition).
function TitleService.buildTag(character: Model, text: string, color: Color3): BillboardGui?
	local anchor = head(character)
	if not anchor then
		return nil
	end
	local old = anchor:FindFirstChild("TitleTag")
	if old then
		old:Destroy()
	end
	local gui = Instance.new("BillboardGui")
	gui.Name = "TitleTag"
	gui.Size = UDim2.fromOffset(240, 30)
	gui.StudsOffset = Vector3.new(0, if anchor.Name == "Head" then 2.6 else 4.2, 0)
	gui.MaxDistance = 140
	gui.LightInfluence = 0
	gui.AlwaysOnTop = false
	gui.Adornee = anchor
	local label = Instance.new("TextLabel")
	label.Name = "Title"
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.TextColor3 = color
	label.Text = text
	label.Parent = gui
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(10, 12, 24)
	stroke.Thickness = 2
	stroke.Parent = label
	gui.Parent = anchor
	return gui
end

local function removeTag(character: Model?)
	local anchor = head(character)
	local old = anchor and anchor:FindFirstChild("TitleTag")
	if old then
		old:Destroy()
	end
end

-- Met à jour le titre d'un joueur (attributs + panneau) si sa situation a changé.
function TitleService.refresh(player: Player, force: boolean?)
	local text, color = TitleService.compute(player)
	local current = player:GetAttribute("Title")
	local currentText = if typeof(current) == "string" and current ~= "" then current else nil
	if currentText == text and not force then
		return
	end
	player:SetAttribute("Title", text or "")
	player:SetAttribute("TitleColor", color or Color3.fromRGB(255, 200, 60))
	local character = player.Character
	if text then
		if character then
			TitleService.buildTag(character, text, color or Color3.fromRGB(255, 200, 60))
		end
	else
		removeTag(character)
	end
end

function TitleService.refreshAll()
	for _, player in Players:GetPlayers() do
		TitleService.refresh(player)
	end
end

function TitleService.hookCharacter(player: Player)
	player.CharacterAdded:Connect(function(character)
		character:WaitForChild("Head", 10)
		TitleService.refresh(player, true)
	end)
end

function TitleService.init()
	task.spawn(function()
		while true do
			task.wait(1)
			local ok, err = pcall(TitleService.refreshAll)
			if not ok then
				warn("[TitleService] " .. tostring(err))
			end
		end
	end)
end

return TitleService
