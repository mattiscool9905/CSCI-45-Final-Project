-- GameUI: draws the UNO table and sends the player's moves to the server
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local PlayCardEvent = remotes:WaitForChild("PlayCard")
local DrawCardEvent = remotes:WaitForChild("DrawCard")
local CallUnoEvent = remotes:WaitForChild("CallUno")
local UpdateGameEvent = remotes:WaitForChild("UpdateGame")
local AnnounceEvent = remotes:WaitForChild("Announce")
local CardModule = require(ReplicatedStorage:WaitForChild("GameMechanics"):WaitForChild("CardModule"))

-- Style
local FONT = Enum.Font.FredokaOne
local TABLE_COLOR = Color3.fromRGB(27, 42, 58)
local PANEL_COLOR = Color3.fromRGB(15, 25, 35)
local ACCENT = Color3.fromRGB(255, 214, 10)
local WHITE = Color3.new(1, 1, 1)
local CARD_COLORS = {
	Red = Color3.fromRGB(229, 57, 53),
	Blue = Color3.fromRGB(30, 136, 229),
	Green = Color3.fromRGB(67, 160, 71),
	Yellow = Color3.fromRGB(253, 216, 53),
	Wild = Color3.fromRGB(33, 33, 33),
}
local SYMBOLS = { [10] = "⇄", [11] = "⊘", [12] = "+2", [13] = "W", [14] = "+4" }

local state = nil            -- latest game state from the server
local pendingWildIndex = nil -- wild card waiting for a color choice
local lastTopKey = nil       -- used to animate the top card when it changes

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

-- Small pop animation (used for the top card and banners)
local function pop(guiObject)
	local oldScale = guiObject:FindFirstChildOfClass("UIScale")
	if oldScale then
		oldScale:Destroy()
	end
	local scale = new("UIScale", { Scale = 1.25, Parent = guiObject })
	TweenService:Create(scale, TweenInfo.new(0.2, Enum.EasingStyle.Back), { Scale = 1 }):Play()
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

-- Opponents along the top (kept below Roblox's top buttons)
local opponentsBar = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 64),
	Size = UDim2.fromScale(0.7, 0.08),
	BackgroundTransparency = 1,
	Parent = background,
}, {
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0.02, 0),
	}),
})

-- Where the top card sits
local topCardSlot = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.42),
	Size = UDim2.fromScale(0.3, 0.3),
	BackgroundTransparency = 1,
	Parent = background,
})

-- Draw pile next to the top card
local drawPile = new("TextButton", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.63, 0.42),
	Size = UDim2.fromScale(0.3, 0.3),
	BackgroundColor3 = Color3.fromRGB(45, 62, 80),
	Text = "",
	AutoButtonColor = true,
	Parent = background,
}, {
	new("UICorner", { CornerRadius = UDim.new(0.14, 0) }),
	new("UIStroke", { Color = WHITE, Thickness = 3, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
	new("UIAspectRatioConstraint", { AspectRatio = 2 / 3, DominantAxis = Enum.DominantAxis.Height }),
})
label({
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromScale(0.6, 0.4),
	Text = "+",
	Parent = drawPile,
})

-- "Your turn" text
local turnLabel = label({
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.64),
	Size = UDim2.fromScale(0.5, 0.06),
	Text = "",
	Parent = background,
})

-- Turn timer bar (only shows on your turn)
local timerBack = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.685),
	Size = UDim2.fromScale(0.25, 0.014),
	BackgroundColor3 = PANEL_COLOR,
	Visible = false,
	Parent = background,
}, { new("UICorner", { CornerRadius = UDim.new(1, 0) }) })

local timerFill = new("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = ACCENT,
	Parent = timerBack,
}, { new("UICorner", { CornerRadius = UDim.new(1, 0) }) })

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

-- UNO! button (shows up when you're down to 2 cards or fewer)
local unoButton = new("TextButton", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.85, 0.42),
	Size = UDim2.fromScale(0.2, 0.2),
	BackgroundColor3 = CARD_COLORS.Red,
	Font = FONT,
	Text = "UNO!",
	TextScaled = true,
	TextColor3 = WHITE,
	Visible = false,
	ZIndex = 40,
	Parent = background,
}, {
	new("UICorner", { CornerRadius = UDim.new(1, 0) }),
	new("UIStroke", { Color = WHITE, Thickness = 4, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
	new("UIAspectRatioConstraint", { AspectRatio = 1, DominantAxis = Enum.DominantAxis.Height }),
	new("UIPadding", {
		PaddingTop = UDim.new(0.22, 0),
		PaddingBottom = UDim.new(0.22, 0),
		PaddingLeft = UDim.new(0.12, 0),
		PaddingRight = UDim.new(0.12, 0),
	}),
})

-- Gentle pulse so the UNO! button grabs attention
local unoPulse = new("UIScale", { Parent = unoButton })
TweenService:Create(
	unoPulse,
	TweenInfo.new(0.5, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
	{ Scale = 1.12 }
):Play()

-- Color picker for wild cards
local colorPicker = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.42),
	Size = UDim2.fromScale(0.5, 0.2),
	BackgroundColor3 = PANEL_COLOR,
	Visible = false,
	ZIndex = 50,
	Parent = background,
}, {
	new("UICorner", { CornerRadius = UDim.new(0.2, 0) }),
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0.04, 0),
	}),
})

for _, colorName in ipairs(CardModule.Colors) do
	local swatch = new("TextButton", {
		Size = UDim2.fromScale(0.18, 0.75),
		BackgroundColor3 = CARD_COLORS[colorName],
		Text = "",
		Parent = colorPicker,
	}, {
		new("UICorner", { CornerRadius = UDim.new(1, 0) }),
		new("UIStroke", { Color = WHITE, Thickness = 3, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
		new("UIAspectRatioConstraint", { AspectRatio = 1, DominantAxis = Enum.DominantAxis.Height }),
	})

	swatch.Activated:Connect(function()
		if pendingWildIndex then
			PlayCardEvent:FireServer(pendingWildIndex, colorName)
		end
		pendingWildIndex = nil
		colorPicker.Visible = false
	end)
end

-- Banner for "UNO!" calls, penalties, and "Time's up!"
local banner = label({
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.42),
	Size = UDim2.fromScale(0.7, 0.12),
	Text = "",
	TextColor3 = ACCENT,
	TextTransparency = 1,
	ZIndex = 60,
	Parent = background,
})
local bannerStroke = new("UIStroke", {
	Color = Color3.fromRGB(20, 20, 20),
	Thickness = 3,
	Transparency = 1,
	Parent = banner,
})
local bannerToken = 0

-- Full-screen message (waiting / winner)
local overlay = new("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.new(0, 0, 0),
	BackgroundTransparency = 0.35,
	ZIndex = 100,
	Parent = background,
})
local overlayText = label({
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.45),
	Size = UDim2.fromScale(0.6, 0.12),
	Text = "Waiting...",
	Parent = overlay,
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

		local key = state.topCard.Color .. state.topCard.Number .. tostring(state.activeColor)
		if key ~= lastTopKey then
			pop(top)
			lastTopKey = key
		end
	end

	-- Draw pile only looks active on your turn
	drawPile.BackgroundTransparency = state.yourTurn and 0 or 0.5

	-- Turn text
	if state.yourTurn then
		turnLabel.Text = "Your turn"
		turnLabel.TextColor3 = ACCENT
	elseif state.turnName ~= "" then
		turnLabel.Text = state.turnName .. "'s turn"
		turnLabel.TextColor3 = WHITE
	else
		turnLabel.Text = ""
	end

	-- UNO! button shows when you're close to winning and haven't called it yet
	local handCount = #(state.hand or {})
	unoButton.Visible = state.gameOn and handCount > 0 and handCount <= 2 and not state.calledUno

	-- Opponents (name + cards left), current turn highlighted
	for _, child in ipairs(opponentsBar:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	for _, info in ipairs(state.players or {}) do
		if info.name ~= player.Name then
			local chip = new("Frame", {
				Size = UDim2.fromScale(0.25, 1),
				BackgroundColor3 = PANEL_COLOR,
				Parent = opponentsBar,
			}, {
				new("UICorner", { CornerRadius = UDim.new(0.3, 0) }),
				new("UIStroke", {
					Color = ACCENT,
					Thickness = 3,
					Transparency = (info.name == state.turnName) and 0 or 1,
					ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
				}),
			})
			label({
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(0.85, 0.65),
				Text = info.name .. "  " .. info.count,
				Parent = chip,
			})
		end
	end

	-- Your hand
	for _, child in ipairs(handFrame:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end

	local hand = state.hand or {}
	local count = #hand
	local handSize = handFrame.AbsoluteSize
	local cardWidth = handSize.Y * 0.85 * 2 / 3

	-- Cards overlap when the hand is too wide to fit
	local spacing = 8
	if count > 1 then
		spacing = math.min(8, (handSize.X - count * cardWidth) / (count - 1))
	end
	handLayout.Padding = UDim.new(0, spacing)

	for i, card in ipairs(hand) do
		local playable = state.yourTurn and CardModule.CanPlayCard(card, state.topCard, state.activeColor)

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
		button.Position = UDim2.fromScale(0.5, playable and 0 or 0.15) -- playable cards are lifted
		button.Parent = slot

		-- Dim cards you can't play on your turn
		if state.yourTurn and not playable then
			new("Frame", {
				Size = UDim2.fromScale(1, 1),
				BackgroundColor3 = Color3.new(0, 0, 0),
				BackgroundTransparency = 0.5,
				ZIndex = 5,
				Parent = button,
			}, { new("UICorner", { CornerRadius = UDim.new(0.14, 0) }) })
		end

		button.Activated:Connect(function()
			colorPicker.Visible = false
			pendingWildIndex = nil
			if not playable then
				return
			end
			if CardModule.IsWildCard(card) then
				pendingWildIndex = i
				colorPicker.Visible = true
			else
				PlayCardEvent:FireServer(i)
			end
		end)
	end

	-- Waiting / winner screen
	if state.winner then
		overlay.Visible = true
		overlayText.Text = (state.winner == player.Name) and "You win!" or (state.winner .. " wins!")
	elseif not state.gameOn then
		overlay.Visible = true
		overlayText.Text = "Waiting..."
	else
		overlay.Visible = false
	end
end

-- Buttons
drawPile.Activated:Connect(function()
	if state and state.yourTurn then
		colorPicker.Visible = false
		pendingWildIndex = nil
		DrawCardEvent:FireServer()
	end
end)

unoButton.Activated:Connect(function()
	CallUnoEvent:FireServer()
	unoButton.Visible = false
end)

-- Server events
UpdateGameEvent.OnClientEvent:Connect(function(newState)
	state = newState
	if not state.yourTurn then
		pendingWildIndex = nil
		colorPicker.Visible = false
	end
	render()
end)

AnnounceEvent.OnClientEvent:Connect(function(text)
	bannerToken += 1
	local myToken = bannerToken

	banner.Text = text
	banner.TextTransparency = 0
	bannerStroke.Transparency = 0
	pop(banner)

	-- Fade out after a moment (unless a newer banner replaced it)
	task.delay(1.6, function()
		if bannerToken == myToken then
			TweenService:Create(banner, TweenInfo.new(0.4), { TextTransparency = 1 }):Play()
			TweenService:Create(bannerStroke, TweenInfo.new(0.4), { Transparency = 1 }):Play()
		end
	end)
end)

-- Turn timer: shrinks every frame, turning red when time is almost up
RunService.RenderStepped:Connect(function()
	if state and state.gameOn and state.yourTurn and state.turnDeadline then
		local left = math.clamp((state.turnDeadline - workspace:GetServerTimeNow()) / state.turnTime, 0, 1)
		timerBack.Visible = true
		timerFill.Size = UDim2.fromScale(left, 1)
		timerFill.BackgroundColor3 = (left < 0.3) and CARD_COLORS.Red or ACCENT
	else
		timerBack.Visible = false
	end
end)

-- Re-fit the hand when the screen size changes (rotating a phone, resizing the window)
handFrame:GetPropertyChangedSignal("AbsoluteSize"):Connect(render)