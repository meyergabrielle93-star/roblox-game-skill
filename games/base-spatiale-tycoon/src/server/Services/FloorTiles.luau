--[[
	FloorTiles — sol des bases : dallage en deux tons sur la plaque de fond (qui fait les joints),
	et bandes de sécurité jaunes et noires le long de l'avant et de l'arrière.

	  FloorTiles.build(static, origin, size)   pose les dalles et les bandes (une fois, au départ)
	  FloorTiles.paint(model, color, material) teinte le sol selon le thème de la base
]]

local FloorTiles = {}

FloorTiles.TileSize = 20 -- studs
FloorTiles.Gap = 0.4 -- largeur des joints
FloorTiles.Thickness = 0.1
FloorTiles.HazardYellow = Color3.fromRGB(214, 172, 56)
FloorTiles.HazardDark = Color3.fromRGB(40, 40, 46)

local function flatPart(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false -- on marche sur la plaque de fond, juste en dessous
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.Parent = parent
	return p
end

-- o : repère de la base (sol à y = 0), size : taille du terrain (x, z).
function FloorTiles.build(static: Instance, o: CFrame, size: Vector2): number
	local count = 0
	local step = FloorTiles.TileSize
	local nx, nz = math.floor(size.X / step), math.floor(size.Y / step)
	local startX, startZ = -nx * step / 2 + step / 2, -nz * step / 2 + step / 2
	for i = 0, nx - 1 do
		for k = 0, nz - 1 do
			local tile = flatPart(
				static,
				"Tile",
				Vector3.new(step - FloorTiles.Gap, FloorTiles.Thickness, step - FloorTiles.Gap),
				o * CFrame.new(startX + i * step, FloorTiles.Thickness / 2, startZ + k * step),
				Color3.fromRGB(126, 130, 140),
				Enum.Material.DiamondPlate
			)
			tile:SetAttribute("Checker", (i + k) % 2)
			count += 1
		end
	end
	-- bandes de sécurité, juste à l'intérieur du bord avant et arrière
	local stripe = 4
	local length = size.X - 8
	for _, side in { -1, 1 } do
		local z = side * (size.Y / 2 - 3.4)
		flatPart(static, "Hazard", Vector3.new(length, 0.04, 1.4), o * CFrame.new(0, FloorTiles.Thickness + 0.02, z), FloorTiles.HazardDark, Enum.Material.SmoothPlastic)
		count += 1
		local n = math.floor(length / (stripe * 2))
		for j = 0, n - 1 do
			local x = -length / 2 + stripe / 2 + j * stripe * 2
			flatPart(
				static,
				"Hazard",
				Vector3.new(stripe, 0.05, 1.4),
				o * CFrame.new(x, FloorTiles.Thickness + 0.03, z),
				FloorTiles.HazardYellow,
				Enum.Material.SmoothPlastic
			)
			count += 1
		end
	end
	return count
end

local function scale(color: Color3, k: number): Color3
	return Color3.new(math.clamp(color.R * k, 0, 1), math.clamp(color.G * k, 0, 1), math.clamp(color.B * k, 0, 1))
end

-- Teinte du sol : dalles claires et foncées en damier, joints plus sombres (plaque de fond).
function FloorTiles.paint(model: Instance, color: Color3, material: Enum.Material)
	local floor = (model :: any).PrimaryPart
	if floor then
		floor.Color = scale(color, 0.55)
		floor.Material = material
	end
	local static = model:FindFirstChild("Static")
	if not static then
		return
	end
	for _, tile in static:GetChildren() do
		if tile.Name == "Tile" and tile:IsA("BasePart") then
			tile.Color = if tile:GetAttribute("Checker") == 0 then color else scale(color, 0.92)
			tile.Material = material
		end
	end
end

return FloorTiles
