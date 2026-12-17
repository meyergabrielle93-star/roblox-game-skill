--[[
	Pads — couleur des boutons d'achat vue par ce joueur :
	  vert  = je peux l'acheter     rouge = pas assez de crédits     gris = base d'une autre équipe
	Masque aussi les météorites des autres bases (le serveur refuse de toute façon), et choisit
	le bouton du coffre-fort : "Récupérer" sur mon coffre, "Piller" sur celui des autres équipes.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared").Config)

local State = require(script.Parent.State)

local Pads = {}

local AFFORDABLE = Color3.fromRGB(92, 172, 112) -- vert sobre (style réaliste)
local TOO_EXPENSIVE = Color3.fromRGB(160, 80, 72)
local OTHER_TEAM = Color3.fromRGB(85, 92, 110)

local function paintPlot(plot: Model)
	local pads = plot:FindFirstChild("Pads")
	if not pads then
		return
	end
	local mine = plot == State.plot
	local credits = State.number("Credits")
	for _, pad in pads:GetChildren() do
		if pad:IsA("BasePart") and pad:GetAttribute("State") == "available" then
			-- seuls les boutons que je peux acheter brillent ; les autres restent mats
			local affordable = false
			if mine then
				local cost = pad:GetAttribute("Cost")
				affordable = typeof(cost) == "number" and credits >= cost
			end
			pad.Color = if not mine then OTHER_TEAM elseif affordable then AFFORDABLE else TOO_EXPENSIVE
			pad.Material = if affordable then Enum.Material.Neon else Enum.Material.SmoothPlastic
		end
	end
end

local function paintAll()
	for _, plot in State.allPlots() do
		paintPlot(plot)
	end
end

local function watchMeteors(plot: Model)
	local meteors = plot:WaitForChild("Meteors", 10)
	if not meteors then
		return
	end
	local function apply(descendant: Instance)
		if descendant:IsA("ProximityPrompt") then
			descendant.Enabled = plot == State.plot
		end
	end
	meteors.DescendantAdded:Connect(apply)
	for _, descendant in meteors:GetDescendants() do
		apply(descendant)
	end
end

local function updateVaultPrompts()
	for _, plot in State.allPlots() do
		local static = plot:FindFirstChild("Static")
		local mine = plot == State.plot
		local active = plot:GetAttribute("Status") == "active"
		-- terminal du centre de recherche : seulement pour mon équipe
		local lab = static and static:FindFirstChild("ResearchLab")
		local screen = lab and lab:FindFirstChild("Screen")
		local labPrompt = screen and screen:FindFirstChild("LabPrompt")
		if labPrompt and labPrompt:IsA("ProximityPrompt") then
			labPrompt.Enabled = mine and active
		end
		local vault = static and static:FindFirstChild("Vault")
		local door = vault and vault:FindFirstChild("Door")
		if not door then
			continue
		end
		local owned = plot:GetAttribute("OwnedCount")
		local raidable = typeof(owned) == "number" and owned >= Config.Vault.protectedUntilOwned
		local collect = door:FindFirstChild("CollectPrompt")
		local raid = door:FindFirstChild("RaidPrompt")
		if collect and collect:IsA("ProximityPrompt") then
			collect.Enabled = mine and active
		end
		if raid and raid:IsA("ProximityPrompt") then
			raid.Enabled = not mine and active and State.plot ~= nil and raidable
		end
	end
end

function Pads.init()
	local scheduled = false
	local function schedule()
		if scheduled then
			return
		end
		scheduled = true
		task.delay(0.15, function()
			scheduled = false
			paintAll()
		end)
	end

	for _, plot in State.allPlots() do
		local pads = plot:WaitForChild("Pads", 10)
		if pads then
			for _, pad in pads:GetChildren() do
				pad.AttributeChanged:Connect(schedule)
			end
		end
		task.spawn(watchMeteors, plot)
		plot.AttributeChanged:Connect(function(name)
			if name == "Status" or name == "OwnedCount" then
				updateVaultPrompts()
			end
		end)
	end

	State.Changed:Connect(function(name)
		if name == "Credits" or name == "Plot" then
			schedule()
		end
		if name == "Plot" or name == "Status" then
			updateVaultPrompts()
		end
	end)
	paintAll()
	updateVaultPrompts()
end

return Pads
