--[[
	Génère docs/plan-base.svg : plan vu de dessus d'une base (entrée en bas).
	    lune run tools/plan.luau
]]

local fs = require("@lune/fs")
local luau = require("@lune/luau")

local cache = {}
local function loadShared(name: string): any
	if cache[name] then
		return cache[name]
	end
	local parentProxy = setmetatable({}, { __index = function(_, key) return { __module = key } end })
	local chunk = luau.load(fs.readFile("src/shared/" .. name .. ".luau"), {
		debugName = name,
		environment = {
			script = { Parent = parentProxy },
			require = function(target) return loadShared(target.__module) end,
		},
	})
	cache[name] = chunk()
	return cache[name]
end

local Items = loadShared("Items")
local Config = loadShared("Config")
local L = Items.Layout

local S = 5
local W, H = Config.PlotSize.x * S, Config.PlotSize.z * S
local MARGIN = 20
local out = {}
local function px(x: number): number return (x + Config.PlotSize.x / 2) * S + MARGIN end
local function pz(z: number): number return (Config.PlotSize.z / 2 - z) * S + MARGIN end
local function rect(cx, cz, sx, sz, fill, stroke, label, opacity)
	table.insert(out, string.format(
		'<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="%s" stroke="%s" stroke-width="1.5" fill-opacity="%s" rx="3"/>',
		px(cx - sx / 2), pz(cz + sz / 2), sx * S, sz * S, fill, stroke or "none", tostring(opacity or 1)))
	if label then
		table.insert(out, string.format(
			'<text x="%.1f" y="%.1f" font-size="11" text-anchor="middle" fill="#fff" font-family="sans-serif">%s</text>',
			px(cx), pz(cz) + 4, label))
	end
end
local function circle(cx, cz, r, fill, label)
	table.insert(out, string.format('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="%s"/>', px(cx), pz(cz), r * S, fill))
	if label then
		table.insert(out, string.format(
			'<text x="%.1f" y="%.1f" font-size="9" text-anchor="middle" fill="#0b1020" font-family="sans-serif">%s</text>',
			px(cx), pz(cz) + 3, label))
	end
end

table.insert(out, string.format('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d">', W + 2 * MARGIN, H + 2 * MARGIN + 56))
table.insert(out, '<rect width="100%" height="100%" fill="#0b1020"/>')
rect(0, 0, Config.PlotSize.x, Config.PlotSize.z, "#3e424c", "#00c8ff")

local tierColors = { "#d2d7e1", "#00beff", "#af5fff", "#ffc328" }
for index, line in L.Lines do
	local b = L.Belt
	rect((b.xMin + b.xMax) / 2, line.z, b.xMax - b.xMin, b.width, "#1e2026", "#00c8ff", "tapis " .. index .. (if index == 2 then " (à acheter)" else ""))
	rect(L.Refinery.x, line.z, L.Refinery.sizeX, L.Refinery.sizeZ, "#cdd2dc", "#00c8ff", "", 0.9)
	table.insert(out, string.format('<text x="%.1f" y="%.1f" font-size="10" text-anchor="middle" fill="#0b1020" font-family="sans-serif">raffinerie</text>', px(L.Refinery.x), pz(line.z) + 4))
end
for _, item in Items.List do
	local color = tierColors[item.tier]
	if item.kind == "dropper" then
		local lz = L.Lines[item.line].z
		rect(item.x, (item.z + lz) / 2, 3, math.abs(lz - item.z) + 2, "#6e7480")
		rect(item.x, item.z, 6, 6, color, "#000", nil)
	elseif item.kind == "upgrader" then
		rect(item.x, item.z, 3, 11, color, "#000", nil, 0.85)
	elseif item.kind ~= "line" and item.kind ~= "rocket" then
		rect(item.x, item.z, item.footprint.x, item.footprint.z, color, "#000", nil, 0.75)
	elseif item.kind == "rocket" then
		circle(item.x, item.z, 3, "#ff4040", nil)
	end
	circle(item.padX, item.padZ, 2.5, "#3cff78", tostring(item.order))
end
circle(L.ClaimPad.x, L.ClaimPad.z, 5, "#3cff78", "ENTRÉE")
for _, spot in L.MeteorSpots do
	circle(spot.x, spot.z, 1.5, "#ff8c28", nil)
end
rect(0, L.Gate.z, 31, 2, "#14182a", "#00c8ff")

local legend = {}
for _, item in Items.List do
	table.insert(legend, item.order .. "=" .. item.name)
end
local y = H + 2 * MARGIN + 6
table.insert(out, string.format('<text x="%d" y="%d" font-size="10" fill="#a0afd2" font-family="sans-serif">Cercles verts : boutons d\'achat (ordre). Orange : météorites. Entrée (côté hub) en bas.</text>', MARGIN, y + 6))
for row = 0, 2 do
	local first, last = row * 8 + 1, math.min(#legend, row * 8 + 8)
	table.insert(out, string.format('<text x="%d" y="%d" font-size="9" fill="#a0afd2" font-family="sans-serif">%s</text>', MARGIN, y + 20 + row * 12, table.concat(legend, " · ", first, last)))
end
table.insert(out, "</svg>")

fs.writeFile("docs/plan-base.svg", table.concat(out, "\n"))
print("docs/plan-base.svg écrit")
