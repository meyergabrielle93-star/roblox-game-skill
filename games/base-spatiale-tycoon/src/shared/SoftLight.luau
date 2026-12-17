--[[
	SoftLight — règles communes pour des lumières douces (jamais éblouissantes).

	- Toute lumière du monde est plafonnée à MAX_BRIGHTNESS par le client.
	- Une lumière portant l'attribut « NightLight » (nombre 0..1) suit le cycle jour/nuit :
	  pleine intensité la nuit, `NightLight` × intensité le jour (0 = éteinte le jour).
]]

local SoftLight = {}

SoftLight.MAX_BRIGHTNESS = 1.2
SoftLight.ATTRIBUTE = "NightLight"
SoftLight.BASE_ATTRIBUTE = "BaseBrightness"

-- Intensité plafonnée.
function SoftLight.cap(brightness: number): number
	return math.min(brightness, SoftLight.MAX_BRIGHTNESS)
end

-- Marque une lumière comme « de nuit ». dayLevel : part de l'intensité gardée en plein jour.
function SoftLight.nightOnly(light: Instance, dayLevel: number?)
	light:SetAttribute(SoftLight.ATTRIBUTE, math.clamp(dayLevel or 0, 0, 1))
end

-- Part de l'intensité à appliquer selon la nuit (0 = plein jour, 1 = pleine nuit).
function SoftLight.level(night: number, dayLevel: number): number
	local on = math.clamp((night - 0.3) / 0.5, 0, 1)
	return dayLevel + (1 - dayLevel) * on
end

return SoftLight
