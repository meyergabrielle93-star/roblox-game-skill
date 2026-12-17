--[[
	DayNightController — applique le cycle jour/nuit (shared/DayNight) sur l'appareil du joueur.

	L'heure suit l'horloge du serveur : tout le monde voit le même ciel. À chaque instant :
	  - heure du soleil (Lighting.ClockTime), lumières ambiantes, atmosphère, nuages, étalonnage,
	    rayons du soleil et flou des lointains ;
	  - toutes les lumières du monde sont plafonnées (shared/SoftLight) pour ne pas éblouir ;
	    celles qui portent l'attribut « NightLight » (lampadaires, cristaux, décor) s'allument
	    en douceur la nuit et baissent ou s'éteignent le jour ;
	  - l'attribut Night (0..1) de Lighting indique aux autres effets s'il fait nuit
	    (étoiles filantes, poussière...).
]]

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DayNight = require(Shared.DayNight)
local SoftLight = require(Shared.SoftLight)

local DayNightController = {}

DayNightController.MAX_LIGHT_BRIGHTNESS = SoftLight.MAX_BRIGHTNESS -- plafond : jamais éblouissant

local nightLights: { [Light]: { base: number, day: number } } = {}
local hourOverride: number? = nil

local function serverTime(): number
	local ok, now = pcall(function()
		return Workspace:GetServerTimeNow()
	end)
	return if ok and type(now) == "number" then now else os.clock()
end

-- Plafonne une lumière ; si elle porte l'attribut NightLight, la suit au fil du cycle.
function DayNightController.track(instance: Instance)
	if not instance:IsA("Light") then
		return
	end
	local light = instance :: Light
	local base = light:GetAttribute(SoftLight.BASE_ATTRIBUTE)
	if type(base) ~= "number" then
		base = light.Brightness
		light:SetAttribute(SoftLight.BASE_ATTRIBUTE, base)
	end
	local capped = SoftLight.cap(base :: number)
	local day = light:GetAttribute(SoftLight.ATTRIBUTE)
	if type(day) == "number" then
		nightLights[light] = { base = capped, day = day }
	elseif light.Brightness > capped then
		light.Brightness = capped
	end
end

-- Parcourt une partie du monde (au démarrage, ou pour les tests).
function DayNightController.scan(root: Instance)
	for _, descendant in root:GetDescendants() do
		DayNightController.track(descendant)
	end
end

function DayNightController.trackedCount(): number
	local n = 0
	for _ in nightLights do
		n += 1
	end
	return n
end

-- Force une heure (cinématiques, tests) ; nil = revenir au cycle.
function DayNightController.setOverride(hour: number?)
	hourOverride = hour
end

function DayNightController.currentHour(): number
	return hourOverride or DayNight.clockAt(serverTime())
end

-- Applique l'éclairage d'une heure donnée.
function DayNightController.apply(hour: number)
	local p = DayNight.presetAt(hour)
	Lighting.ClockTime = hour
	Lighting.Ambient = p.ambient
	Lighting.OutdoorAmbient = p.outdoorAmbient
	Lighting.Brightness = p.brightness
	Lighting.ExposureCompensation = p.exposure
	Lighting:SetAttribute("Night", p.night)

	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	if atmosphere then
		atmosphere.Color = p.atmosphereColor
		atmosphere.Decay = p.atmosphereDecay
		atmosphere.Density = p.density
		atmosphere.Haze = p.haze
		atmosphere.Glare = p.glare
	end
	local grade = Lighting:FindFirstChild("MapGrade")
	if grade and grade:IsA("ColorCorrectionEffect") then
		grade.TintColor = p.tint
		grade.Saturation = p.saturation
		grade.Contrast = p.contrast
	end
	local rays = Lighting:FindFirstChild("MapRays")
	if rays and rays:IsA("SunRaysEffect") then
		rays.Intensity = p.rays
	end
	local focus = Lighting:FindFirstChild("MapFocus")
	if focus and focus:IsA("DepthOfFieldEffect") then
		focus.FarIntensity = p.far
	end
	local terrain = Workspace:FindFirstChildOfClass("Terrain")
	local clouds = terrain and terrain:FindFirstChildOfClass("Clouds")
	if clouds then
		clouds.Color = p.cloudColor
		clouds.Cover = p.cloudCover
	end

	-- lampes de nuit : allumage progressif entre le crépuscule et la nuit
	for light, info in nightLights do
		if light.Parent == nil then
			nightLights[light] = nil
		else
			local level = SoftLight.level(p.night, info.day)
			light.Enabled = level > 0.02
			light.Brightness = info.base * level
		end
	end
end

function DayNightController.init()
	if not DayNight.Enabled then
		return
	end
	DayNightController.scan(Workspace)
	Workspace.DescendantAdded:Connect(DayNightController.track)

	local elapsed = 1
	RunService.Heartbeat:Connect(function(dt)
		local hour = DayNightController.currentHour()
		Lighting.ClockTime = hour -- le soleil avance en continu
		elapsed += dt
		if elapsed >= 0.25 then
			elapsed = 0
			DayNightController.apply(hour)
		end
	end)
	DayNightController.apply(DayNightController.currentHour())
end

return DayNightController
