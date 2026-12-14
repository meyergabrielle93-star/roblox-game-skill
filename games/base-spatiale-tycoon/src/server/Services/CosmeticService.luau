--[[
	CosmeticService — objets décoratifs du joueur.

	Traînées, affichées derrière le joueur s'il ne les a pas désactivées dans les Réglages (Setting_trail) :
	  - Traînée de flocons (passe de saison), si elle est portée (attribut Equip_trail = "snowTrail") ;
	  - sinon la Traînée cosmique (Pack de départ), si le joueur la possède (attribut Cosmetic_Trail).
]]

local CosmeticService = {}

local STYLES = {
	cosmic = {
		color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(0, 220, 255)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(170, 90, 255)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 80, 200)),
		}),
		lifetime = 0.6,
		emission = 1,
	},
	snow = {
		color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(190, 230, 255)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(230, 80, 90)),
		}),
		lifetime = 0.8,
		emission = 0.6,
	},
}

-- Style de traînée voulu pour ce joueur (nil : aucune).
function CosmeticService.trailStyle(player: Player): string?
	if player:GetAttribute("Setting_trail") == false then
		return nil
	end
	if player:GetAttribute("Equip_trail") == "snowTrail" then
		return "snow"
	end
	if player:GetAttribute("Cosmetic_Trail") == true then
		return "cosmic"
	end
	return nil
end

local function removeTrail(root: Instance)
	local existing = root:FindFirstChild("CosmicTrail")
	if existing then
		existing:Destroy()
	end
	for _, name in { "CosmicTrailTop", "CosmicTrailBottom", "SnowFlakes" } do
		local child = root:FindFirstChild(name)
		if child then
			child:Destroy()
		end
	end
end

function CosmeticService.apply(player: Player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root then
		return
	end
	local style = CosmeticService.trailStyle(player)
	local existing = root:FindFirstChild("CosmicTrail")
	if existing and existing:GetAttribute("Style") == style then
		return
	end
	removeTrail(root)
	if not style then
		return
	end
	local settings = STYLES[style]
	local top = Instance.new("Attachment")
	top.Name = "CosmicTrailTop"
	top.Position = Vector3.new(0, 0.9, 0)
	top.Parent = root
	local bottom = Instance.new("Attachment")
	bottom.Name = "CosmicTrailBottom"
	bottom.Position = Vector3.new(0, -0.9, 0)
	bottom.Parent = root
	local trail = Instance.new("Trail")
	trail.Name = "CosmicTrail"
	trail:SetAttribute("Style", style)
	trail.Attachment0 = top
	trail.Attachment1 = bottom
	trail.Lifetime = settings.lifetime
	trail.LightEmission = settings.emission
	trail.FaceCamera = true
	trail.Color = settings.color
	trail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.2),
		NumberSequenceKeypoint.new(1, 1),
	})
	trail.Parent = root
	if style == "snow" then
		-- quelques flocons qui tombent derrière le joueur
		local flakes = Instance.new("ParticleEmitter")
		flakes.Name = "SnowFlakes"
		flakes.Rate = 8
		flakes.Lifetime = NumberRange.new(0.8, 1.4)
		flakes.Speed = NumberRange.new(1, 2)
		flakes.SpreadAngle = Vector2.new(60, 60)
		flakes.Acceleration = Vector3.new(0, -4, 0)
		flakes.Size = NumberSequence.new(0.18)
		flakes.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255))
		flakes.LightEmission = 0.4
		flakes.Parent = bottom
	end
end

return CosmeticService
