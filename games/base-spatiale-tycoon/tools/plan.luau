--[[
	Génère deux plans vus de dessus :
	  docs/plan-base.svg  : une base (entrée en bas, côté Arène) ;
	  docs/plan-carte.svg : la carte (Arène au centre, 5 bases en arc, station d'apparition).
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

table.insert(out, string.format('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d">', W + 2 * MARGIN, H + 2 * MARGIN + 30 + math.ceil(#Items.List / 6) * 12))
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
	elseif item.kind == "tower" then
		rect(item.x, item.z, item.footprint.x, item.footprint.z, "#ff4060", "#000", "T", 0.9)
	elseif item.kind == "barrier" then
		local zone = item.zone
		rect(zone.x, zone.z, zone.sx, zone.sz, "none", "#ff2840", nil, 1)
	elseif item.kind == "decor" then
		for _, area in item.areas or { { x = item.x, z = item.z, sx = item.footprint.x, sz = item.footprint.z } } do
			rect(area.x, area.z, area.sx, area.sz, "#c8a26e", "#000", nil, 0.55)
		end
	elseif item.kind ~= "line" and item.kind ~= "rocket" then
		rect(item.x, item.z, item.footprint.x, item.footprint.z, color, "#000", nil, 0.75)
	elseif item.kind == "rocket" then
		circle(item.x, item.z, 3, "#ff4040", nil)
	end
	if item.kind ~= "decor" then
		circle(item.padX, item.padZ, 2.5, "#3cff78", tostring(item.order))
	end
end
-- un seul bouton par chantier de décoration : numéros de la première à la dernière étape
local decorPads = {}
for _, item in Items.List do
	if item.kind == "decor" then
		local entry = decorPads[item.group]
		if entry then
			entry.last = item.order
		else
			decorPads[item.group] = { x = item.padX, z = item.padZ, first = item.order, last = item.order }
		end
	end
end
for _, pad in decorPads do
	circle(pad.x, pad.z, 2.5, "#ffb450", pad.first .. "-" .. pad.last)
end
circle(L.ClaimPad.x, L.ClaimPad.z, 5, "#3cff78", "ENTRÉE")
for _, spot in L.MeteorSpots do
	circle(spot.x, spot.z, 1.5, "#ff8c28", nil)
end
rect(0, L.Gate.z, 31, 2, "#14182a", "#00c8ff")
rect(L.Vault.x, L.Vault.z, L.Vault.size, L.Vault.size, "#ffc83c", "#000", "COFFRE", 0.95)
rect(L.Lab.x, L.Lab.z, L.Lab.sx, L.Lab.sz, "#78e6ff", "#000", "LABO", 0.9)
-- murs d'énergie (ouverture au portail)
for _, w in { { -42, -80, 56, 1 }, { 42, -80, 56, 1 }, { 0, 80, 140, 1 }, { -70, 0, 1, 160 }, { 70, 0, 1, 160 } } do
	rect(w[1], w[2], w[3], w[4], "#00c8ff", "none", nil, 0.6)
end

local legend = {}
for _, item in Items.List do
	table.insert(legend, item.order .. "=" .. item.name)
end
local y = H + 2 * MARGIN + 6
table.insert(out, string.format('<text x="%d" y="%d" font-size="10" fill="#a0afd2" font-family="sans-serif">Vert : achat (ordre). Ambre : décorations (un bouton par chantier, emprise beige). Orange : météorites. T : tours. Rouge : lasers. Entrée en bas.</text>', MARGIN, y + 6))
for row = 0, math.ceil(#legend / 6) - 1 do
	local first, last = row * 6 + 1, math.min(#legend, row * 6 + 6)
	table.insert(out, string.format('<text x="%d" y="%d" font-size="9" fill="#a0afd2" font-family="sans-serif">%s</text>', MARGIN, y + 20 + row * 12, table.concat(legend, " · ", first, last)))
end
table.insert(out, "</svg>")

fs.writeFile("docs/plan-base.svg", table.concat(out, "\n"))
print("docs/plan-base.svg écrit")

-- Carte -------------------------------------------------------------------------------------
local M = {}
local SIZE = 800
local scale = SIZE / (Config.GroundRadius * 2 + 20)
local function mx(x: number): number return SIZE / 2 + x * scale end
local function mz(z: number): number return SIZE / 2 + z * scale end
table.insert(M, string.format('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d">', SIZE, SIZE + 48))
table.insert(M, '<rect width="100%" height="100%" fill="#0b1020"/>')
table.insert(M, string.format('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="#4a4a50"/>', mx(0), mz(0), Config.GroundRadius * scale))
local colors = { "#00c8ff", "#ff50c8", "#ff9628", "#78ff50", "#a06eff" }
local function line(x1, z1, x2, z2, color)
	table.insert(M, string.format('<line x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" stroke="%s" stroke-width="%.1f"/>', mx(x1), mz(z1), mx(x2), mz(z2), color, 10 * scale))
end
local function label(x, z, text, color)
	table.insert(M, string.format('<text x="%.1f" y="%.1f" font-size="14" text-anchor="middle" fill="%s" font-family="sans-serif" font-weight="bold">%s</text>', mx(x), mz(z) + 5, color, text))
end
-- allées
local hx, hz = Config.hubCenter()
local hubDistance = math.sqrt(hx * hx + hz * hz)
line(hx / hubDistance * Config.Arena.radius, hz / hubDistance * Config.Arena.radius, hx / hubDistance * (hubDistance - Config.HubRadius), hz / hubDistance * (hubDistance - Config.HubRadius), "#969ba5")
for index = 1, Config.PlotCount do
	local x, z = Config.plotCenter(index)
	local d = math.sqrt(x * x + z * z)
	line(x / d * Config.Arena.radius, z / d * Config.Arena.radius, x / d * (d - Config.PlotSize.z / 2), z / d * (d - Config.PlotSize.z / 2), "#969ba5")
	-- base tournée vers le centre : rectangle pivoté
	local angle = math.deg(math.atan2(z, x)) + 90
	table.insert(M, string.format(
		'<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="#3e424c" stroke="%s" stroke-width="3" transform="rotate(%.1f %.1f %.1f)"/>',
		mx(x) - Config.PlotSize.x / 2 * scale, mz(z) - Config.PlotSize.z / 2 * scale, Config.PlotSize.x * scale, Config.PlotSize.z * scale,
		colors[index], angle, mx(x), mz(z)))
	label(x, z, "BASE " .. index, colors[index])
end
table.insert(M, string.format('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="#464a58" stroke="#ffc83c" stroke-width="3"/>', mx(0), mz(0), Config.Arena.radius * scale))
table.insert(M, string.format('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="none" stroke="#fff" stroke-width="2" stroke-dasharray="4 3"/>', mx(0), mz(0), Config.Arena.captureRadius * scale))
label(0, -22, "ARÈNE", "#ffc83c")
label(0, 4, "🚩", "#fff")
table.insert(M, string.format('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="#1e3a50" stroke="#00c8ff" stroke-width="3"/>', mx(hx), mz(hz), Config.HubRadius * scale))
label(hx, hz, "STATION (zone sûre)", "#00c8ff")
local sx, sz = Config.shopCenter()
table.insert(M, string.format('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="#3c3458" stroke="#ff78dc" stroke-width="3"/>', mx(sx), mz(sz), Config.Shop.radius * scale))
table.insert(M, string.format('<text x="%.1f" y="%.1f" font-size="13" fill="#ff8ce6" font-family="sans-serif" font-weight="bold">BOUTIQUE</text>', mx(sx) + Config.Shop.radius * scale + 8, mz(sz) - 2))
table.insert(M, string.format('<text x="%.1f" y="%.1f" font-size="11" fill="#ff8ce6" font-family="sans-serif">scientifiques · zone sûre</text>', mx(sx) + Config.Shop.radius * scale + 8, mz(sz) + 12))
table.insert(M, string.format('<text x="10" y="%d" font-size="12" fill="#a0afd2" font-family="sans-serif">Vue du dessus. Chaque base a son entrée tournée vers l\'Arène ; la station d\'apparition est dans l\'ouverture de l\'arc.</text>', SIZE + 20))
table.insert(M, string.format('<text x="10" y="%d" font-size="12" fill="#a0afd2" font-family="sans-serif">La boutique de scientifiques est sur l\'allée entre la station et l\'Arène, à égale distance des bases 1 et 5.</text>', SIZE + 38))
table.insert(M, "</svg>")
fs.writeFile("docs/plan-carte.svg", table.concat(M, "\n"))
print("docs/plan-carte.svg écrit")
