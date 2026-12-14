--[[
	Theme — couleurs et polices de l'interface (style « doux » : crème, lilas, pastels).

	Les couleurs « sémantiques » (Accent, Gold, Success, Danger, Info) sont des teintes moyennes :
	lisibles comme couleur de texte sur fond crème. Les boutons les éclaircissent eux-mêmes
	(voir Widgets.button) pour garder des fonds pastel avec un contour de la même teinte.
]]

local Theme = {
	-- fonds
	Panel = Color3.fromRGB(255, 248, 240), -- fenêtres (crème)
	Background = Color3.fromRGB(244, 239, 255), -- cartes et encarts dans les fenêtres (lilas très clair)
	PanelLight = Color3.fromRGB(255, 255, 255), -- cartes mises en avant, boutons neutres
	Stroke = Color3.fromRGB(154, 140, 207), -- contours lilas
	Snow = Color3.fromRGB(255, 255, 255),
	SnowShadow = Color3.fromRGB(223, 230, 247),

	-- teintes
	Accent = Color3.fromRGB(128, 108, 216), -- lilas
	Pink = Color3.fromRGB(236, 110, 150),
	Peach = Color3.fromRGB(230, 130, 96),
	Mint = Color3.fromRGB(60, 170, 120),
	Gold = Color3.fromRGB(214, 142, 24),
	Success = Color3.fromRGB(52, 160, 108),
	Danger = Color3.fromRGB(222, 84, 104),
	Info = Color3.fromRGB(84, 140, 220),

	-- textes
	Ink = Color3.fromRGB(75, 61, 120), -- encre (contours épais, titres)
	Text = Color3.fromRGB(75, 61, 120),
	TextDim = Color3.fromRGB(138, 127, 179),
	TextOnColor = Color3.fromRGB(255, 255, 255),
	TitleFill = Color3.fromRGB(255, 209, 220), -- remplissage rose des grands titres

	-- polices
	Font = Enum.Font.FredokaOne,
	FontBold = Enum.Font.FredokaOne,
	FontBlack = Enum.Font.LuckiestGuy,

	Corner = 18,
}

-- Mélange vers le blanc (amount > 0) ou vers l'encre (amount < 0).
function Theme.tint(color: Color3, amount: number): Color3
	if amount >= 0 then
		return color:Lerp(Color3.new(1, 1, 1), amount)
	end
	return color:Lerp(Color3.fromRGB(40, 30, 70), -amount)
end

-- Vrai si la couleur est claire (texte foncé lisible dessus).
function Theme.isLight(color: Color3): boolean
	return 0.299 * color.R + 0.587 * color.G + 0.114 * color.B > 0.72
end

return Theme
