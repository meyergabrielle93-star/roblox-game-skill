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
	function Widgets.onClick(button: TextButton, callback: () -> ())
	button.Activated:Connect(function()
		if button:GetAttribute("Enabled") ~= false then
			callback()
		end
	end)
end

return Widgets.new("UICorner", { CornerRadius = UDim.new(0, radius or 10) })
end

function Widgets.stroke(color: Color3?, thickness: number?, transparency: number?): UIStroke
	function Widgets.onClick(button: TextButton, callback: () -> ())
	button.Activated:Connect(function()
		if button:GetAttribute("Enabled") ~= false then
			callback()
		end
	end)
end

return Widgets.new("UIStroke", {
		Color = color or Theme.Stroke,
		Thickness = thickness or 2,
		Transparency = transparency or 0.2,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
end

function Widgets.padding(px: number): UIPadding
	function Widgets.onClick(button: TextButton, callback: () -> ())
	button.Activated:Connect(function()
		if button:GetAttribute("Enabled") ~= false then
			callback()
		end
	end)
end

return Widgets.new("UIPadding", {
		PaddingTop = UDim.new(0, px),
		PaddingBottom = UDim.new(0, px),
		PaddingLeft = UDim.new(0, px),
		PaddingRight = UDim.new(0, px),
	})
end

function Widgets.list(padding: number?, direction: Enum.FillDirection?, align: Enum.HorizontalAlignment?): UIListLayout
	function Widgets.onClick(button: TextButton, callback: () -> ())
	button.Activated:Connect(function()
		if button:GetAttribute("Enabled") ~= false then
			callback()
		end
	end)
end

return Widgets.new("UIListLayout", {
		Padding = UDim.new(0, padding or 6),
		FillDirection = direction or Enum.FillDirection.Vertical,
		HorizontalAlignment = align or Enum.HorizontalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
	})
end

function Widgets.label(props: { [string]: any }): TextLabel
	local defaults: { [string]: any } = {
		BackgroundTransparency = 1,
		Font = Theme.Font,
		TextColor3 = Theme.Text,
		TextScaled = true,
		Size = UDim2.new(1, 0, 0, 24),
	}
	for key, value in props do
		if key ~= "MaxTextSize" then
			defaults[key] = value
		end
	end
	local label = Widgets.new("TextLabel", defaults)
	if label.TextScaled then
		Widgets.new("UITextSizeConstraint", { MaxTextSize = props.MaxTextSize or 28, Parent = label })
	end
	return label
end

function Widgets.button(text: string, color: Color3?, props: { [string]: any }?): TextButton
	local base: { [string]: any } = {
		Text = text,
		Font = Theme.FontBold,
		TextColor3 = Theme.Text,
		TextScaled = true,
		AutoButtonColor = true,
		BackgroundColor3 = color or Theme.Accent,
		Size = UDim2.new(1, 0, 0, 40),
	}
	local source: { [string]: any } = props or {}
	for key, value in source do
		base[key] = value
	end
	local button = Widgets.new("TextButton", base, {
		Widgets.corner(8),
		Widgets.new("UITextSizeConstraint", { MaxTextSize = 22 }),
		Widgets.new("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }),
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

-- Un bouton désactivé reste visible (grisé) ; utiliser Widgets.onClick pour respecter cet état.
function Widgets.setEnabled(button: TextButton, enabled: boolean)
	button:SetAttribute("Enabled", enabled)
	button.Active = enabled
	button.AutoButtonColor = enabled
	button.BackgroundTransparency = if enabled then 0 else 0.6
	button.TextTransparency = if enabled then 0 else 0.4
end

function Widgets.onClick(button: TextButton, callback: () -> ())
	button.Activated:Connect(function()
		if button:GetAttribute("Enabled") ~= false then
			callback()
		end
	end)
end

return Widgets
