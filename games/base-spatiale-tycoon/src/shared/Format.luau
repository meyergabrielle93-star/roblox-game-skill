--[[
	Format — affichage des nombres et des durées (partagé, testable).
]]

local Format = {}

local SUFFIXES = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }

-- retire les zéros inutiles après la virgule : "1.50" -> "1.5", "2.00" -> "2", "100" -> "100"
local function trimZeros(text: string): string
	if not string.find(text, ".", 1, true) then
		return text
	end
	text = string.gsub(text, "0+$", "")
	text = string.gsub(text, "%.$", "")
	return text
end

-- 999 -> "999" ; 1250 -> "1.25K" ; 3400000 -> "3.4M"
function Format.number(value: number): string
	if value ~= value then
		return "0" -- NaN
	end
	local negative = value < 0
	value = math.abs(value)
	if value < 1000 then
		local text = tostring(math.floor(value))
		return if negative then "-" .. text else text
	end
	local index = 1
	while value >= 1000 and index < #SUFFIXES do
		value /= 1000
		index += 1
	end
	local text
	if value >= 100 then
		text = string.format("%d", math.floor(value))
	elseif value >= 10 then
		text = string.format("%.1f", math.floor(value * 10) / 10)
	else
		text = string.format("%.2f", math.floor(value * 100) / 100)
	end
	text = trimZeros(text) .. SUFFIXES[index]
	return if negative then "-" .. text else text
end

function Format.credits(value: number): string
	return Format.number(value) .. " CR"
end

function Format.cost(value: number): string
	if value <= 0 then
		return "Gratuit"
	end
	return Format.credits(value)
end

function Format.multiplier(value: number): string
	return "x" .. trimZeros(string.format("%.2f", value))
end

-- 75 -> "1:15" ; 3725 -> "1:02:05"
function Format.duration(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	local h = seconds // 3600
	local m = (seconds % 3600) // 60
	local s = seconds % 60
	if h > 0 then
		return string.format("%d:%02d:%02d", h, m, s)
	end
	return string.format("%d:%02d", m, s)
end

return Format
