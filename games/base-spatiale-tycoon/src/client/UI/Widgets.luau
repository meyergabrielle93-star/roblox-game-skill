--[[
	Widgets — petites fonctions pour construire l'interface par code.
]]

local TweenService = game:GetService("TweenService")

local Theme = require(script.Parent.Theme)

local Widgets = {}

-- Crée une instance avec ses propriétés et ses enfants.
function Widgets.new(className: string, props: { [string]: any }?, children: { Instance }?): any
	local instance = Instance.new(className)
	local parent = nil
	local source: { [string]: any } = props or {}
	for key, value in source do
		if key == "Parent" then
			parent = value
		else
			(instance :: any)[key] = value
		end
	end
	local kids: { Instance } = children or {}
	for _, child in kids do
		child.Parent = instance
	end
	if parent then
		instance.Parent = parent
	end
	return instance
end

function Widgets.corner(radius: number?): UICorner
	return Widgets.new("UICorner", { CornerRadius = UDim.new(0, radius or 10) })
end

function Widgets.stroke(color: Color3?, thickness: number?, transparency: number?): UIStroke
	return Widgets.new("UIStroke", {
		Color = color or Theme.Stroke,
		Thickness = thickness or 2,
		Transparency = transparency or 0.2,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
end

function Widgets.padding(px: number): UIPadding
	return Widgets.new("UIPadding", {
		PaddingTop = UDim.new(0, px),
		PaddingBottom = UDim.new(0, px),
		PaddingLeft = UDim.new(0, px),
		PaddingRight = UDim.new(0, px),
	})
end

function Widgets.list(padding: number?, direction: Enum.FillDirection?, align: Enum.HorizontalAlignment?): UIListLayout
	return Widgets.new("UIListLayout", {
		Padding = UDim.new(0, padding or 6),
		FillDirection = direction or Enum.FillDirection.Vertical,
		HorizontalAlignment = align or Enum.HorizontalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
	})
end

function Widgets.label(props: { [string]: any }): TextLabel
	local defaults: { [string]: any } = {
		RichText = false,
		BackgroundTransparency = 1,
		Font = Theme.Font,
		TextColor3 = Theme.Text,
		TextScaled = true,
		Size = UDim2.new(1, 0, 0, 24),
	}
	for key, value in props do
		if key ~= "MaxTextSize" and key ~= "StrokeThickness" then
			defaults[key] = value
		end
	end
	local label = Widgets.new("TextLabel", defaults)
	if label.TextScaled then
		Widgets.new("UITextSizeConstraint", { MaxTextSize = props.MaxTextSize or 28, Parent = label })
	end
	return label
end

-- Couleurs d'un bouton à partir de sa teinte : fond pastel, contour et texte de la même teinte.
local function buttonColors(color: Color3): (Color3, Color3, Color3)
	if Theme.isLight(color) then
		return color, Theme.Stroke, Theme.Ink
	end
	return Theme.tint(color, 0.55), Theme.tint(color, 0.08), Theme.tint(color, -0.5)
end

-- Repeint un bouton (fond, contour, texte) avec une autre teinte.
function Widgets.paint(button: GuiObject, color: Color3)
	local background, line, text = buttonColors(color)
	button.BackgroundColor3 = background
	local stroke = button:FindFirstChild("Outline")
	if stroke and stroke:IsA("UIStroke") then
		stroke.Color = line
	end
	if button:IsA("TextButton") or button:IsA("TextLabel") then
		(button :: any).TextColor3 = text
	end
end

function Widgets.button(text: string, color: Color3?, props: { [string]: any }?): TextButton
	local background, line, textColor = buttonColors(color or Theme.Accent)
	local base: { [string]: any } = {
		Text = text,
		Font = Theme.FontBold,
		TextColor3 = textColor,
		TextScaled = true,
		AutoButtonColor = true,
		BackgroundColor3 = background,
		Size = UDim2.new(1, 0, 0, 40),
	}
	local source: { [string]: any } = props or {}
	for key, value in source do
		base[key] = value
	end
	local button = Widgets.new("TextButton", base, {
		Widgets.corner(12),
		Widgets.new("UIStroke", {
			Name = "Outline",
			Color = line,
			Thickness = 2.5,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		}),
		-- petit rebord plus foncé en bas, comme un vrai bouton
		Widgets.new("UIGradient", {
			Name = "Lip",
			Rotation = 90,
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.new(1, 1, 1)),
				ColorSequenceKeypoint.new(0.84, Color3.new(1, 1, 1)),
				ColorSequenceKeypoint.new(0.86, Color3.fromRGB(222, 214, 236)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(222, 214, 236)),
			}),
		}),
		Widgets.new("UITextSizeConstraint", { MaxTextSize = 22 }),
		Widgets.new("UIPadding", {
			PaddingLeft = UDim.new(0, 8),
			PaddingRight = UDim.new(0, 8),
			PaddingBottom = UDim.new(0.08, 0),
		}),
	})
	-- petit effet de pression
	local scale = Widgets.new("UIScale", { Parent = button })
	button.MouseButton1Down:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.08), { Scale = 0.94 }):Play()
	end)
	button.MouseButton1Up:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.12), { Scale = 1 }):Play()
	end)
	button.MouseLeave:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.12), { Scale = 1 }):Play()
	end)
	return button
end

-- Grand titre arrondi (police épaisse, remplissage clair et contour encre).
function Widgets.title(props: { [string]: any }): TextLabel
	local defaults: { [string]: any } = {
		Font = Theme.FontBlack,
		TextColor3 = props.TextColor3 or Theme.TitleFill,
	}
	for key, value in props do
		defaults[key] = value
	end
	local label = Widgets.label(defaults)
	Widgets.new("UIStroke", {
		Name = "TextOutline",
		Color = Theme.Ink,
		Thickness = props.StrokeThickness or 2.5,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
		LineJoinMode = Enum.LineJoinMode.Round,
		Parent = label,
	})
	return label
end

-- Un bouton désactivé reste visible (grisé) ; utiliser Widgets.onClick pour respecter cet état.
function Widgets.setEnabled(button: TextButton, enabled: boolean)
	button:SetAttribute("Enabled", enabled)
	button.Active = enabled
	button.AutoButtonColor = enabled
	button.BackgroundTransparency = if enabled then 0 else 0.45
	button.TextTransparency = if enabled then 0 else 0.45
	local outline = button:FindFirstChild("Outline")
	if outline and outline:IsA("UIStroke") then
		outline.Transparency = if enabled then 0 else 0.55
	end
end

-- Appelé à chaque clic sur un bouton actif (le contrôleur Audio y branche le son de clic).
Widgets.clickHook = nil :: (() -> ())?

function Widgets.onClick(button: TextButton, callback: () -> ())
	button.Activated:Connect(function()
		if button:GetAttribute("Enabled") ~= false then
			local hook = Widgets.clickHook
			if hook then
				hook()
			end
			callback()
		end
	end)
end

return Widgets
