--[[
	FilmLook — finitions « film » sur l'appareil du joueur :
	  - mise au point qui suit le joueur : son personnage et ce qui l'entoure restent nets,
	    les lointains (montagnes, autres bases) s'adoucissent un peu, comme avec un objectif
	    de cinéma (flou réglé par le cycle jour/nuit : shared/DayNight, champ `far`) ;
	  - vignette discrète : les bords de l'image légèrement assombris, sous l'interface.
	Les cinématiques coupent ce flou le temps de leur propre mise au point (UI/CinemaFx).
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local CinemaFx = require(script.Parent.Parent.UI.CinemaFx)

local FilmLook = {}

FilmLook.VignetteStrength = 0.3 -- 0 = aucune, 1 = bords noirs
FilmLook.MinFocusRadius = 60 -- studs nets autour du point de mise au point, au minimum

-- Distance de mise au point et rayon net pour une caméra à `distance` studs du joueur.
function FilmLook.focusFor(distance: number): (number, number)
	local d = math.clamp(distance, 6, 200)
	return d, math.max(FilmLook.MinFocusRadius, d * 1.6)
end

-- Vignette posée sous toute l'interface (elle ne capte pas les clics).
function FilmLook.buildVignette(playerGui: Instance): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = "FilmLook"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = -20
	local frame = CinemaFx.vignette(gui, 1, FilmLook.VignetteStrength)
	frame.Active = false
	for _, edge in frame:GetChildren() do
		if edge:IsA("GuiObject") then
			edge.Active = false
		end
	end
	gui.Parent = playerGui
	return gui
end

-- Règle la mise au point sur le personnage du joueur.
function FilmLook.update(camera: Camera?, focus: DepthOfFieldEffect)
	local character = Players.LocalPlayer and Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not camera or not root or not root:IsA("BasePart") then
		return
	end
	local distance = (camera.CFrame.Position - root.CFrame.Position).Magnitude
	focus.FocusDistance, focus.InFocusRadius = FilmLook.focusFor(distance)
end

function FilmLook.init()
	local player = Players.LocalPlayer
	if player then
		FilmLook.buildVignette(player:WaitForChild("PlayerGui"))
	end
	local elapsed = 0
	RunService.Heartbeat:Connect(function(dt)
		elapsed += dt
		if elapsed < 0.2 then
			return
		end
		elapsed = 0
		local focus = Lighting:FindFirstChild("MapFocus")
		if focus and focus:IsA("DepthOfFieldEffect") then
			FilmLook.update(Workspace.CurrentCamera, focus)
		end
	end)
end

return FilmLook
