--[[
	Pads — couleur des boutons d'achat vue par ce joueur :
	  vert  = je peux l'acheter     rouge = pas assez de crédits     gris = base d'une autre équipe
	Masque aussi les météorites des autres bases (le serveur refuse de toute façon).
]]

local State = require(script.Parent.State)

local Pads = {}

local AFFORDABLE = Color3.fromRGB(60, 255, 120)
local TOO_EXPENSIVE = Color3.fromRGB(255, 80, 80)
local OTHER_TEAM = Color3.fromRGB(110, 120, 150)

local function paintPlot(plot: Model)
	local pads = plot:FindFirstChild("Pads")
	if not pads then
		return
	end
	local mine = plot == State.plot
	local credits = State.number("Credits")
	for _, pad in pads:GetChildren() do
		if pad:IsA("BasePart") and pad:GetAttribute("State") == "available" then
			if not mine then
				pad.Color = OTHER_TEAM
			else
				local cost = pad:GetAttribute("Cost")
				pad.Color = if typeof(cost) == "number" and credits >= cost then AFFORDABLE else TOO_EXPENSIVE
			end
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
	end

	State.Changed:Connect(function(name)
		if name == "Credits" or name == "Plot" then
			schedule()
		end
	end)
	paintAll()
end

return Pads
