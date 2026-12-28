--!strict
-- HUD 와 모드 선택 화면이 함께 쓰는 색·기본 부품
local Ui = {}

Ui.INK = Color3.fromRGB(232, 228, 218)
Ui.MUTED = Color3.fromRGB(160, 154, 144)
Ui.PANEL = Color3.fromRGB(16, 14, 14)
Ui.RAISED = Color3.fromRGB(34, 28, 27)
Ui.LINE = Color3.fromRGB(60, 44, 42)
Ui.CHOSEN = Color3.fromRGB(110, 38, 30)
Ui.ACCENT = Color3.fromRGB(226, 131, 111)

function Ui.corner(parent: Instance, radius: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = parent
end

function Ui.stroke(parent: Instance, color: Color3, thickness: number?): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = thickness or 1
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = parent
	return stroke
end

function Ui.frame(parent: Instance, position: UDim2, size: UDim2, color: Color3?): Frame
	local frame = Instance.new("Frame")
	frame.Position = position
	frame.Size = size
	frame.BorderSizePixel = 0
	if color then
		frame.BackgroundColor3 = color
	else
		frame.BackgroundTransparency = 1
	end
	frame.Parent = parent
	return frame
end

function Ui.label(parent: Instance, text: string, size: number, color: Color3?): TextLabel
	local item = Instance.new("TextLabel")
	item.BackgroundTransparency = 1
	item.Font = Enum.Font.GothamMedium
	item.TextSize = size
	item.TextColor3 = color or Ui.INK
	item.Text = text
	item.TextWrapped = true
	item.Parent = parent
	return item
end

function Ui.button(parent: Instance, text: string, size: UDim2): TextButton
	local item = Instance.new("TextButton")
	item.Size = size
	item.BackgroundColor3 = Ui.RAISED
	item.BorderSizePixel = 0
	item.AutoButtonColor = true
	item.Font = Enum.Font.GothamBold
	item.TextSize = 15
	item.TextColor3 = Ui.INK
	item.TextWrapped = true
	item.Text = text
	Ui.corner(item, 6)
	item.Parent = parent
	return item
end

function Ui.panel(parent: Instance, size: UDim2, position: UDim2, anchor: Vector2): Frame
	local frame = Ui.frame(parent, position, size, Ui.PANEL)
	frame.AnchorPoint = anchor
	frame.BackgroundTransparency = 0.15
	Ui.corner(frame, 8)
	Ui.stroke(frame, Ui.LINE)
	return frame
end

return Ui
