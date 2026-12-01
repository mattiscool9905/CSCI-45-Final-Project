-- GameUI: draws the UNO table and sends the player's moves to the server
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local UpdateGameEvent = remotes:WaitForChild("UpdateGame")

-- Style
local FONT = Enum.Font.FredokaOne
local TABLE_COLOR = Color3.fromRGB(27, 42, 58)
local WHITE = Color3.new(1, 1, 1)
local CARD_COLORS = {
	Red = Color3.fromRGB(229, 57, 53),
	Blue = Color3.fromRGB(30, 136, 229),
	Green = Color3.fromRGB(67, 160, 71),
	Yellow = Color3.fromRGB(253, 216, 53),
	Wild = Color3.fromRGB(33, 33, 33),
}
local SYMBOLS = { [10] = "⇄", [11] = "⊘", [12] = "+2", [13] = "W", [14] = "+4" }

local state = nil -- latest game state from the server

-- Creates an instance, sets its properties, and adds children
local function new(className, props, children)
	local obj = Instance.new(className)
	local parent = props.Parent
	props.Parent = nil
	for key, value in pairs(props) do
		obj[key] = value
	end
	for _, child in ipairs(children or {}) do
		child.Parent = obj
	end
	obj.Parent = parent
	return obj
end

local function label(props)
	props.BackgroundTransparency = 1
	props.Font = FONT
	props.TextScaled = true
	props.TextColor3 = props.TextColor3 or WHITE
	return new("TextLabel", props)
end

-- Builds one card
local function makeCard(card)
	local button = new("TextButton", {
		BackgroundColor3 = CARD_COLORS[card.Color] or CARD_COLORS.Wild,
		Text = "",
		AutoButtonColor = false,
	}, {
		new("UICorner", { CornerRadius = UDim.new(0.14, 0) }),
		new("UIStroke", { Color = WHITE, Thickness = 3, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
		new("UIAspectRatioConstraint", { AspectRatio = 2 / 3, DominantAxis = Enum.DominantAxis.Height }),
	})

	-- Tilted oval in the middle of the card
	local oval = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.8, 0.62),
		Rotation = -20,
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 0.82,
		Parent = button,
	}, { new("UICorner", { CornerRadius = UDim.new(1, 0) }) })

	-- Wild cards get a four-color oval
	if card.Color == "Wild" then
		oval.BackgroundTransparency = 0
		new("UIGradient", {
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, CARD_COLORS.Red),
				ColorSequenceKeypoint.new(0.33, CARD_COLORS.Yellow),
				ColorSequenceKeypoint.new(0.66, CARD_COLORS.Green),
				ColorSequenceKeypoint.new(1, CARD_COLORS.Blue),
			}),
			Parent = oval,
		})
	end

	-- Number or symbol, with a dark outline so it reads on every color
	local text = label({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.8, 0.45),
		Text = SYMBOLS[card.Number] or tostring(card.Number),
		Parent = button,
	})
	new("UIStroke", { Color = Color3.fromRGB(20, 20, 20), Thickness = 2, Parent = text })

	return button
end

-- Screen setup
local gui = new("ScreenGui", {
	Name = "UnoUI",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	Parent = player:WaitForChild("PlayerGui"),
})

local background = new("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = TABLE_COLOR,
	BorderSizePixel = 0,
	Parent = gui,
})

-- Where the top card sits
local topCardSlot = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.42),
	Size = UDim2.fromScale(0.3, 0.3),
	BackgroundTransparency = 1,
	Parent = background,
})

-- Your hand along the bottom
local handFrame = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.fromScale(0.5, 0.97),
	Size = UDim2.fromScale(0.94, 0.27),
	BackgroundTransparency = 1,
	Parent = background,
})
local handLayout = new("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal,
	HorizontalAlignment = Enum.HorizontalAlignment.Center,
	VerticalAlignment = Enum.VerticalAlignment.Bottom,
	SortOrder = Enum.SortOrder.LayoutOrder,
	Padding = UDim.new(0, 8),
	Parent = handFrame,
})

local function render()
	if not state then
		return
	end

	-- Top card, outlined in the active color
	topCardSlot:ClearAllChildren()
	if state.topCard then
		local top = makeCard(state.topCard)
		top.AnchorPoint = Vector2.new(0.5, 0.5)
		top.Position = UDim2.fromScale(0.5, 0.5)
		top.Size = UDim2.fromScale(1, 1)
		local stroke = top:FindFirstChildWhichIsA("UIStroke")
		stroke.Color = CARD_COLORS[state.activeColor] or WHITE
		stroke.Thickness = 6
		top.Parent = topCardSlot
	end

	-- Your hand
	for _, child in ipairs(handFrame:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end

	local cardWidth = handFrame.AbsoluteSize.Y * 0.85 * 2 / 3
	for i, card in ipairs(state.hand or {}) do
		local slot = new("Frame", {
			Size = UDim2.new(0, cardWidth, 1, 0),
			BackgroundTransparency = 1,
			LayoutOrder = i,
			ZIndex = i,
			Parent = handFrame,
		})

		local button = makeCard(card)
		button.Size = UDim2.fromScale(1, 0.85)
		button.AnchorPoint = Vector2.new(0.5, 0)
		button.Position = UDim2.fromScale(0.5, 0.15)
		button.Parent = slot
	end
end

UpdateGameEvent.OnClientEvent:Connect(function(newState)
	state = newState
	render()
end)

-- Re-fit the hand when the screen size changes (rotating a phone, resizing the window)
handFrame:GetPropertyChangedSignal("AbsoluteSize"):Connect(render)