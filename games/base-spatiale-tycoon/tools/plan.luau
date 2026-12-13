--[[
	Génère trois plans vus de dessus :
	  docs/plan-base.svg  : une base au rez-de-chaussée (entrée en bas, côté Arène, tour du QG en haut) ;
	  docs/plan-tour.svg  : les 5 niveaux de la tour (sous-sol, rez-de-chaussée, 2 étages, toit terrasse) ;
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
local T = L.Tower
local Z_TOP = T.z2 + 2
local W, H = Config.PlotSize.x * S, (Z_TOP + Config.PlotSize.z / 2) * S
local MARGIN = 20
local out = {}
local function px(x: number): number return (x + Config.PlotSize.x / 2) * S + MARGIN end
local function pz(z: number): number return (Z_TOP - z) * S + MARGIN end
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
rect((T.x1 + T.x2) / 2, (T.z1 + T.z2) / 2, T.x2 - T.x1, T.z2 - T.z1, "#2c3038", "#c8d2e6", nil)
table.insert(out, string.format('<text x="%.1f" y="%.1f" font-size="12" fill="#c8d2e6" font-family="sans-serif">TOUR DU QG (voir plan-tour)</text>', px(T.x1) + 6, pz(T.z2) + 14))

local tierColors = { "#d2d7e1", "#00beff", "#af5fff", "#ffc328" }
for index, line in L.Lines do
	local b = L.Belt
	rect((b.xMin + b.xMax) / 2, line.z, b.xMax - b.xMin, b.width, "#1e2026", "#00c8ff", "tapis " .. index .. (if index == 2 then " (à acheter)" else ""))
	rect(L.Refinery.x, line.z, L.Refinery.sizeX, L.Refinery.sizeZ, "#cdd2dc", "#00c8ff", "", 0.9)
	table.insert(out, string.format('<text x="%.1f" y="%.1f" font-size="10" text-anchor="middle" fill="#0b1020" font-family="sans-serif">raffinerie</text>', px(L.Refinery.x), pz(line.z) + 4))
end
local function inTower(item): boolean
	return item.level ~= 0 or item.z > T.z1
end
for _, item in Items.List do
	if inTower(item) and (item.padLevel ~= 0) then
		continue
	end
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
	elseif inTower(item) then
		-- pièce de la tour : seul son bouton est dessiné ici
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
-- murs d'énergie (ouvertures au portail et devant la porte de la tour)
for _, w in { { -42, -80, 56, 1 }, { 42, -80, 56, 1 }, { -17, 80, 106, 1 }, { 59, 80, 22, 1 }, { -70, 0, 1, 160 }, { 70, 0, 1, 160 } } do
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

-- Plan de la tour : un panneau par niveau, du toit (en haut) au sous-sol (en bas) -----------------------
do
	local TS = 6
	local TW, TH = (T.x2 - T.x1) * TS, (T.z2 - T.z1) * TS
	local GAP = 34
	local tout = {}
	local names = { [-1] = "Sous-sol : labo des scientifiques", [0] = "Rez-de-chaussée", [1] = "1er étage", [2] = "2e étage", [3] = "Toit terrasse" }
	local levels = { 3, 2, 1, 0, -1 }
	table.insert(tout, string.format('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d">', TW + 2 * MARGIN, #levels * (TH + GAP) + MARGIN))
	table.insert(tout, '<rect width="100%" height="100%" fill="#0b1020"/>')
	for index, level in levels do
		local top = MARGIN + (index - 1) * (TH + GAP) + 18
		local function tx(x: number): number return (x - T.x1) * TS + MARGIN end
		local function tz(z: number): number return (T.z2 - z) * TS + top end
		local function trect(cx, cz, sx, sz, fill, label, opacity)
			table.insert(tout, string.format('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="%s" stroke="#000" stroke-width="1" fill-opacity="%s" rx="2"/>',
				tx(cx - sx / 2), tz(cz + sz / 2), sx * TS, sz * TS, fill, tostring(opacity or 1)))
			if label then
				table.insert(tout, string.format('<text x="%.1f" y="%.1f" font-size="11" text-anchor="middle" fill="#fff" font-family="sans-serif">%s</text>', tx(cx), tz(cz) + 4, label))
			end
		end
		local function tcircle(cx, cz, r, fill, label)
			table.insert(tout, string.format('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="%s"/>', tx(cx), tz(cz), r * TS, fill))
			if label then
				table.insert(tout, string.format('<text x="%.1f" y="%.1f" font-size="9" text-anchor="middle" fill="#0b1020" font-family="sans-serif">%s</text>', tx(cx), tz(cz) + 3, label))
			end
		end
		table.insert(tout, string.format('<text x="%d" y="%.1f" font-size="13" fill="#c8d2e6" font-family="sans-serif">%s</text>', MARGIN, top - 6, names[level]))
		trect((T.x1 + T.x2) / 2, (T.z1 + T.z2) / 2, T.x2 - T.x1, T.z2 - T.z1, if level < 0 then "#30333a" else "#3e424c")
		trect(T.elevator.x, T.elevator.z, T.elevator.sx, T.elevator.sz, "#8a909c", "ASC.")
		trect(T.landing.x, T.landing.z, T.landing.sx, T.landing.sz, "#565c68", nil, 0.8)
		if level == 0 then
			trect(T.door.x, T.z1, T.door.width, 1.2, "#00c8ff", nil)
		end
		if level == -1 then
			for n, slot in L.Lab.slots do
				trect(slot.x, slot.z, 3.2, 3.6, if n <= 3 then "#78e6ff" else "#3c6a78", tostring(n), 0.9)
			end
			for _, spot in L.Lab.waiting do
				tcircle(spot.x, spot.z, 0.8, "#a0afd2", nil)
			end
			trect(L.Lab.terminal.x, L.Lab.terminal.z, 2, 4, "#ffc83c", "T")
		end
		for _, item in Items.List do
			if item.level == level and inTower(item) and item.kind ~= "labslot" and item.kind ~= "floor" then
				trect(item.x, item.z, item.footprint.x, item.footprint.z, tierColors[item.tier] or "#c8d2e6", tostring(item.order), 0.75)
			end
		end
		for _, item in Items.List do
			if item.padLevel == level and inTower(item) then
				tcircle(item.padX, item.padZ, 1.6, "#3cff78", tostring(item.order))
			end
		end
	end
	table.insert(tout, "</svg>")
	fs.writeFile("docs/plan-tour.svg", table.concat(tout, "\n"))
	print("docs/plan-tour.svg écrit")
end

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
