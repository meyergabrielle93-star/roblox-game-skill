--[[
	Preview — aperçus 3D des récompenses dans les menus (ViewportFrame).

	Les modèles sont construits par le serveur dans ReplicatedStorage.Previews (PreviewModels).
	Une récompense pas encore atteinte s'affiche en SILHOUETTE : une ombre unie, pour la deviner.
	Si les modèles ne sont pas (encore) là, un emoji prend leur place.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Research = require(Shared.Research)
local Season = require(Shared.Season)

local Theme = require(script.Parent.Theme)
local Widgets = require(script.Parent.Widgets)

local Preview = {}

Preview.SilhouetteColor = Color3.fromRGB(109, 95, 168)
local FOV = 30
local PITCH = math.rad(14)

-- Clé d'aperçu d'une récompense de saison (la partie la plus « visible » d'abord).
function Preview.keyFor(reward: Season.Reward?): string?
	if not reward then
		return nil
	end
	if reward.scientist then
		return "scientist_" .. reward.scientist
	elseif reward.cosmetic then
		return "cosmetic_" .. reward.cosmetic
	elseif reward.pack then
		return "pack_" .. reward.pack
	elseif reward.boost then
		return "boost"
	elseif reward.minutes then
		return "credits"
	elseif reward.stars then
		return "stars"
	end
	return nil
end

-- Emoji de secours (pas de modèle 3D).
function Preview.emojiFor(key: string?): string
	if not key then
		return "🎁"
	elseif key == "credits" then
		return "💰"
	elseif key == "boost" then
		return "⚡"
	elseif key == "stars" then
		return "⭐"
	elseif string.match(key, "^pack_") then
		return "🧪"
	elseif string.match(key, "^scientist_") then
		return "👩‍🔬"
	end
	local cosmetic = Season.Cosmetics[string.match(key, "^cosmetic_(.+)$") or ""]
	return if cosmetic then cosmetic.icon else "🎁"
end

-- Légende courte sous une case (« 3 min », « Labo », « Surcharge »...).
function Preview.caption(reward: Season.Reward?): string
	if not reward then
		return ""
	end
	if reward.scientist then
		local kind = Research.ScientistById[reward.scientist]
		return if kind then kind.name else "Scientifique"
	elseif reward.cosmetic then
		local cosmetic = Season.Cosmetics[reward.cosmetic]
		return if cosmetic then (cosmetic.short or cosmetic.name) else ""
	elseif reward.pack then
		local pack = Research.PackById[reward.pack]
		return if pack then (string.gsub(pack.name, "^Paquet ", "")) else "Paquet"
	elseif reward.boost then
		return "Surcharge " .. math.floor(reward.boost / 60) .. " min"
	elseif reward.minutes then
		return reward.minutes .. " min"
	elseif reward.stars then
		return reward.stars .. " ⭐"
	end
	return ""
end

local function folder(): Instance?
	return ReplicatedStorage:FindFirstChild("Previews")
end

-- Place la caméra pour que le modèle remplisse la case, vu un peu de côté et de haut.
local function bounds(model: Model): (Vector3, Vector3)
	local low, high = Vector3.new(math.huge, math.huge, math.huge), Vector3.new(-math.huge, -math.huge, -math.huge)
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part.Transparency < 1 then
			local half = part.Size / 2
			for _, corner in { Vector3.new(1, 1, 1), Vector3.new(1, 1, -1), Vector3.new(1, -1, 1), Vector3.new(1, -1, -1), Vector3.new(-1, 1, 1), Vector3.new(-1, 1, -1), Vector3.new(-1, -1, 1), Vector3.new(-1, -1, -1) } do
				local point = part.CFrame * (half * corner)
				low = Vector3.new(math.min(low.X, point.X), math.min(low.Y, point.Y), math.min(low.Z, point.Z))
				high = Vector3.new(math.max(high.X, point.X), math.max(high.Y, point.Y), math.max(high.Z, point.Z))
			end
		end
	end
	if low.X > high.X then
		return Vector3.new(0, 0, 0), Vector3.new(1, 1, 1)
	end
	return (low + high) / 2, high - low
end

local function frame(camera: Camera, model: Model)
	local center, size = bounds(model)
	local radius = math.max(size.X, size.Y, size.Z) * 0.62
	local yawAttribute = model:GetAttribute("PreviewYaw")
	local yaw = math.rad((if typeof(yawAttribute) == "number" then yawAttribute else 0) + 25)
	local distance = radius / math.tan(math.rad(FOV / 2)) * 1.05
	local offset = Vector3.new(
		math.sin(yaw) * math.cos(PITCH) * distance,
		math.sin(PITCH) * distance,
		-math.cos(yaw) * math.cos(PITCH) * distance
	)
	camera.FieldOfView = FOV
	camera.CFrame = CFrame.lookAt(center + offset, center)
end

-- Remplit (ou met à jour) une case d'aperçu. Ne reconstruit que si la clé ou le mode change.
function Preview.set(viewport: ViewportFrame, key: string?, silhouette: boolean)
	local state = (key or "") .. (if silhouette then "#sil" else "")
	if viewport:GetAttribute("PreviewState") == state then
		return
	end
	viewport:SetAttribute("PreviewState", state)
	for _, child in viewport:GetChildren() do
		if child:IsA("Model") or child:IsA("WorldModel") then
			child:Destroy()
		end
	end
	local fallback = viewport:FindFirstChild("Fallback") :: TextLabel?
	local source = if key and folder() then (folder() :: Instance):FindFirstChild(key) else nil
	if not source or not source:IsA("Model") then
		if fallback then
			fallback.Visible = true
			fallback.Text = if silhouette then "?" else Preview.emojiFor(key)
		end
		return
	end
	if fallback then
		fallback.Visible = false
	end
	local model = source:Clone()
	if silhouette then
		-- ombre unie : pièces blanches éclairées seulement par la lumière ambiante violette
		for _, descendant in model:GetDescendants() do
			if descendant:IsA("BasePart") then
				descendant.Color = Color3.new(1, 1, 1)
				descendant.Material = Enum.Material.SmoothPlastic
				descendant.Reflectance = 0
				descendant.Transparency = if descendant.Transparency >= 0.95 then 1 else 0
				if descendant:IsA("MeshPart") then
					descendant.TextureID = ""
				end
			elseif descendant:IsA("Decal") or descendant:IsA("Texture") or descendant:IsA("SurfaceAppearance") then
				descendant:Destroy()
			end
		end
		viewport.Ambient = Preview.SilhouetteColor
		viewport.LightColor = Color3.new(0, 0, 0)
	else
		viewport.Ambient = Color3.fromRGB(170, 165, 190)
		viewport.LightColor = Color3.fromRGB(255, 250, 240)
		viewport.LightDirection = Vector3.new(-0.4, -1, 0.6)
	end
	model.Parent = viewport
	local camera = viewport.CurrentCamera
	if camera then
		frame(camera, model)
	end
end

-- Crée une case d'aperçu vide (à remplir avec Preview.set).
function Preview.new(props: { [string]: any }): ViewportFrame
	local base: { [string]: any } = {
		Name = "Preview",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Ambient = Color3.fromRGB(170, 165, 190),
		LightColor = Color3.fromRGB(255, 250, 240),
	}
	for key, value in props do
		base[key] = value
	end
	local viewport = Widgets.new("ViewportFrame", base)
	local camera = Widgets.new("Camera", { FieldOfView = FOV, Parent = viewport })
	viewport.CurrentCamera = camera
	Widgets.label({
		Name = "Fallback",
		Text = "",
		Font = Theme.FontBlack,
		TextColor3 = Preview.SilhouetteColor,
		Size = UDim2.fromScale(0.8, 0.8),
		Position = UDim2.fromScale(0.1, 0.1),
		MaxTextSize = 48,
		Parent = viewport,
	})
	return viewport
end

return Preview
