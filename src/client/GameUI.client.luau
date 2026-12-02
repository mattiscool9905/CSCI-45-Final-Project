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
local JumpInEvent = remotes:WaitForChild("JumpIn")
local SetRuleEvent = remotes:WaitForChild("SetRule")
local UpdateGameEvent = remotes:WaitForChild("UpdateGame")
local AnnounceEvent = remotes:WaitForChild("Announce")
local CardModule = require(ReplicatedStorage:WaitForChild("GameMechanics"):WaitForChild("CardModule"))

-- Style
local FONT = Enum.Font.LuckiestGuy
local TABLE_TOP = Color3.fromRGB(38, 58, 80)
local TABLE_BOTTOM = Color3.fromRGB(18, 28, 40)
local PANEL_COLOR = Color3.fromRGB(15, 25, 35)
local CARD_BACK_COLOR = Color3.fromRGB(45, 62, 80)
local ACCENT = Color3.fromRGB(255, 214, 10)
local WHITE = Color3.new(1, 1, 1)
local CARD_COLORS = {
	Red = Color3.fromRGB(229, 57, 53),
	Blue = Color3.fromRGB(30, 136, 229),
	Green = Color3.fromRGB(67, 160, 71),
	Yellow = Color3.fromRGB(253, 216, 53),
	Wild = Color3.fromRGB(33, 33, 33),
}
local SYMBOLS = { [10] = "⇄", [11] = "⊘", [12] = "+2", [13] = "W", [14] = "+4", [15] = "SH" }
local CENTER_Y = 0.43 -- vertical position of the top card, draw pile, and popups
local TROPHY = "🏆"

-- Built-in Roblox sounds (no uploads needed)
local SOUND_IDS = {
	play = "rbxasset://sounds/swoosh.wav",
	draw = "rbxasset://sounds/pageturn.wav",
	turn = "rbxasset://sounds/electronicpingshort.wav",
	uno = "rbxasset://sounds/snap.wav",
	oops = "rbxasset://sounds/uuhhh.mp3",
	timeUp = "rbxasset://sounds/bass.wav",
	win = "rbxasset://sounds/victory.wav",
	lose = "rbxasset://sounds/bass.wav",
	click = "rbxasset://sounds/clickfast.wav",
}

local state = nil            -- latest game state from the server
local pendingWildIndex = nil -- wild card waiting for a color choice
local pendingSwap = nil      -- seven card waiting for a swap target
local chipsByName = {}       -- opponent chips, used as animation targets
local newCards = {}          -- hand positions of cards you just drew (they glow)
local lastCounts = {}        -- each opponent's last card count (to pop the badge on change)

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

-- Pop animation: starts bigger, springs back to normal size
local function pop(guiObject, startScale)
	local old = guiObject:FindFirstChild("PopScale")
	if old then
		old:Destroy()
	end
	local scale = new("UIScale", { Name = "PopScale", Scale = startScale or 1.25, Parent = guiObject })
	TweenService:Create(scale, TweenInfo.new(0.25, Enum.EasingStyle.Back), { Scale = 1 }):Play()
end

-- Builds one card face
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

-- Builds the back of a card (draw pile and animations)
local function makeCardBack()
	local back = new("TextButton", {
		BackgroundColor3 = CARD_BACK_COLOR,
		Text = "",
		AutoButtonColor = false,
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
		Parent = back,
	})
	return back
end

-- Screen setup
local gui = new("ScreenGui", {
	Name = "UnoUI",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	Parent = player:WaitForChild("PlayerGui"),
})

-- Sounds
local sounds = {}
for name, id in pairs(SOUND_IDS) do
	sounds[name] = new("Sound", { SoundId = id, Volume = 0.6, Parent = gui })
end

local function playSound(name)
	local sound = sounds[name]
	if sound then
		sound.TimePosition = 0
		sound:Play()
	end
end

-- Table with a soft top-to-bottom gradient
local background = new("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = WHITE,
	BorderSizePixel = 0,
	Parent = gui,
}, {
	new("UIGradient", { Color = ColorSequence.new(TABLE_TOP, TABLE_BOTTOM), Rotation = 90 }),
})

-- Opponents along the top (kept below Roblox's top buttons)
local opponentsBar = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 64),
	Size = UDim2.fromScale(0.8, 0.11),
	BackgroundTransparency = 1,
	Parent = background,
}, {
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0.03, 0),
	}),
})

-- Where the top card sits
local topCardSlot = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, CENTER_Y),
	Size = UDim2.fromScale(0.3, 0.3),
	BackgroundTransparency = 1,
	Parent = background,
})

-- Draw pile next to the top card (shows "+4", "+6"... when a stack is waiting)
local drawPile = makeCardBack()
drawPile.AnchorPoint = Vector2.new(0.5, 0.5)
drawPile.Position = UDim2.fromScale(0.63, CENTER_Y)
drawPile.Size = UDim2.fromScale(0.3, 0.3)
drawPile.AutoButtonColor = true
drawPile.Parent = background
local drawPileLabel = drawPile:FindFirstChildOfClass("TextLabel")

-- "Your turn" text
local turnLabel = label({
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.64),
	Size = UDim2.fromScale(0.5, 0.06),
	Text = "",
	Parent = background,
})

-- Your wins this session (bottom-left, above your hand)
local myWinsLabel = label({
	AnchorPoint = Vector2.new(0, 0.5),
	Position = UDim2.fromScale(0.03, 0.64),
	Size = UDim2.fromScale(0.15, 0.06),
	Text = "",
	TextColor3 = ACCENT,
	TextXAlignment = Enum.TextXAlignment.Left,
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
	Position = UDim2.fromScale(0.85, CENTER_Y),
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
	Position = UDim2.fromScale(0.5, CENTER_Y),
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
		playSound("click")
		if pendingWildIndex then
			PlayCardEvent:FireServer(pendingWildIndex, colorName)
		end
		pendingWildIndex = nil
		colorPicker.Visible = false
	end)
end

-- Picker for who to swap hands with (Seven / Zero rule)
local swapPicker = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, CENTER_Y),
	Size = UDim2.fromOffset(260, 230),
	BackgroundColor3 = PANEL_COLOR,
	Visible = false,
	ZIndex = 55,
	Parent = background,
}, {
	new("UICorner", { CornerRadius = UDim.new(0.08, 0) }),
	new("UIStroke", { Color = WHITE, Thickness = 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
	new("UIListLayout", {
		Padding = UDim.new(0, 6),
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}),
	new("UIPadding", {
		PaddingTop = UDim.new(0, 8),
		PaddingBottom = UDim.new(0, 8),
		PaddingLeft = UDim.new(0, 8),
		PaddingRight = UDim.new(0, 8),
	}),
})

label({
	Size = UDim2.new(1, 0, 0, 34),
	Text = "Choose who to swap hands with",
	ZIndex = 56,
	LayoutOrder = 0,
	Parent = swapPicker,
})

local cancelSwapButton = new("TextButton", {
	Size = UDim2.new(1, 0, 0, 32),
	BackgroundColor3 = CARD_BACK_COLOR,
	Font = FONT,
	Text = "Cancel",
	TextScaled = true,
	TextColor3 = WHITE,
	ZIndex = 56,
	LayoutOrder = 10,
	Parent = swapPicker,
}, { new("UICorner", { CornerRadius = UDim.new(0.15, 0) }) })

local function openSwapPicker(cardIndex, isJumpIn)
	pendingSwap = {
		cardIndex = cardIndex,
		isJumpIn = isJumpIn,
		turnName = state.turnName,
	}
	for _, child in ipairs(swapPicker:GetChildren()) do
		if child:IsA("TextButton") and child ~= cancelSwapButton then
			child:Destroy()
		end
	end

	local optionOrder = 1
	for targetIndex, info in ipairs(state.players or {}) do
		if info.name ~= player.Name and not info.multiWinners then
			local selectedTargetIndex = targetIndex
			local targetButton = new("TextButton", {
				Size = UDim2.new(1, 0, 0, 34),
				BackgroundColor3 = CARD_BACK_COLOR,
				Font = FONT,
				Text = "Swap with " .. info.name,
				TextScaled = true,
				TextColor3 = WHITE,
				ZIndex = 56,
				LayoutOrder = optionOrder,
				Parent = swapPicker,
			}, { new("UICorner", { CornerRadius = UDim.new(0.15, 0) }) })
			optionOrder += 1

			targetButton.Activated:Connect(function()
				if not pendingSwap then return end
				playSound("click")
				if pendingSwap.isJumpIn then
					JumpInEvent:FireServer(pendingSwap.cardIndex, nil, selectedTargetIndex)
				else
					PlayCardEvent:FireServer(pendingSwap.cardIndex, nil, selectedTargetIndex)
				end
				pendingSwap = nil
				swapPicker.Visible = false
			end)
		end
	end

	swapPicker.Visible = true
	pop(swapPicker, 0.9)
end

cancelSwapButton.Activated:Connect(function()
	pendingSwap = nil
	swapPicker.Visible = false
end)

-- Banner for "UNO!" calls, penalties, and "Time's up!"
local banner = label({
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, CENTER_Y),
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

-- Layer for flying-card animations
local fxLayer = new("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	ZIndex = 70,
	Parent = background,
})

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
local overlaySub = label({
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.57),
	Size = UDim2.fromScale(0.3, 0.08),
	Text = "",
	TextColor3 = ACCENT,
	Parent = overlay,
})

-- Optional rules: lives on the Waiting / win screen, since rules can only change between games
local rulesButton = new("TextButton", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.7),
	Size = UDim2.fromScale(0.18, 0.08),
	BackgroundColor3 = PANEL_COLOR,
	Font = FONT,
	Text = "RULES",
	TextScaled = true,
	TextColor3 = WHITE,
	Parent = overlay,
}, {
	new("UICorner", { CornerRadius = UDim.new(0.25, 0) }),
	new("UIStroke", { Color = WHITE, Thickness = 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
	new("UIPadding", { PaddingTop = UDim.new(0.18, 0), PaddingBottom = UDim.new(0.18, 0) }),
})

local rulesPanel = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromScale(0.4, 0.86),
	BackgroundColor3 = PANEL_COLOR,
	Visible = false,
	ZIndex = 5,
	Parent = overlay,
}, {
	new("UICorner", { CornerRadius = UDim.new(0.05, 0) }),
	new("UIStroke", { Color = WHITE, Thickness = 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
	new("UIListLayout", {
		Padding = UDim.new(0.012, 0),
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}),
	new("UIPadding", {
		PaddingTop = UDim.new(0.03, 0),
		PaddingBottom = UDim.new(0.03, 0),
		PaddingLeft = UDim.new(0.05, 0),
		PaddingRight = UDim.new(0.05, 0),
	}),
})

-- Small helper for buttons inside the rules panel
local function makePanelButton(text, size, order, parent)
	return new("TextButton", {
		Size = size,
		BackgroundColor3 = CARD_BACK_COLOR,
		Font = FONT,
		TextScaled = true,
		TextColor3 = WHITE,
		Text = text,
		LayoutOrder = order,
		Parent = parent,
	}, {
		new("UICorner", { CornerRadius = UDim.new(0.2, 0) }),
		new("UIPadding", { PaddingTop = UDim.new(0.15, 0), PaddingBottom = UDim.new(0.15, 0) }),
	})
end

local ruleButtons = {}
local ruleLabels = {
	Stacking = "Stacking",
	JumpIn = "Jump-In",
	SevenZero = "Seven / Zero",
	Progressive = "Progressive",
	ShuffleHands = "Shuffle Hands",
	MustPlay = "Must Play",
	DrawToMatch = "Draw to Match",
	firstWin = "First Win",
}
local RULE_ORDER = { "Stacking", "JumpIn", "SevenZero", "Progressive", "ShuffleHands", "MustPlay", "DrawToMatch", "firstWin" }

for order, ruleName in ipairs(RULE_ORDER) do
	local button = makePanelButton(ruleLabels[ruleName] .. ": OFF", UDim2.fromScale(1, 0.09), order, rulesPanel)
	ruleButtons[ruleName] = button
	button.Activated:Connect(function()
		if state and state.gameOn then return end
		playSound("click")
		local current = state and state.rules and state.rules[ruleName]
		SetRuleEvent:FireServer(ruleName, not current)
	end)
end

-- Starting hand size: [-]  Starting Deal: 7  [+]
local dealRow = new("Frame", {
	Size = UDim2.fromScale(1, 0.09),
	BackgroundTransparency = 1,
	LayoutOrder = 8,
	Parent = rulesPanel,
}, {
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0.02, 0),
	}),
})
local dealMinus = makePanelButton("-", UDim2.fromScale(0.18, 1), 1, dealRow)
local dealLabel = label({
	Size = UDim2.fromScale(0.56, 1),
	Text = "Starting Deal: 7",
	LayoutOrder = 2,
	Parent = dealRow,
})
local dealPlus = makePanelButton("+", UDim2.fromScale(0.18, 1), 3, dealRow)

dealMinus.Activated:Connect(function()
	if state and state.gameOn then return end
	playSound("click")
	local value = state and state.rules and state.rules.StartingDeal or 7
	SetRuleEvent:FireServer("StartingDeal", math.max(5, value - 1))
end)
dealPlus.Activated:Connect(function()
	if state and state.gameOn then return end
	playSound("click")
	local value = state and state.rules and state.rules.StartingDeal or 7
	SetRuleEvent:FireServer("StartingDeal", math.min(10, value + 1))
end)

-- Done button closes the panel
local rulesDone = makePanelButton("DONE", UDim2.fromScale(0.5, 0.09), 9, rulesPanel)
rulesDone.BackgroundColor3 = ACCENT
rulesDone.TextColor3 = PANEL_COLOR

rulesButton.Activated:Connect(function()
	playSound("click")
	rulesPanel.Visible = not rulesPanel.Visible
	if rulesPanel.Visible then
		pop(rulesPanel, 0.9)
	end
end)
rulesDone.Activated:Connect(function()
	playSound("click")
	rulesPanel.Visible = false
end)

-- Center of a GUI object, measured from the top-left of the table
local function centerOf(guiObject)
	return guiObject.AbsolutePosition + guiObject.AbsoluteSize / 2 - background.AbsolutePosition
end

local function chipCenter(name)
	local chip = chipsByName[name]
	return chip and centerOf(chip) or centerOf(opponentsBar)
end

-- Flies a card (face up, or a card back if cardData is nil) between two points
local function fly(cardData, fromPos, toPos, fromHeight, toHeight, delayTime, onDone)
	task.delay(delayTime or 0, function()
		local ghost = cardData and makeCard(cardData) or makeCardBack()
		ghost.AnchorPoint = Vector2.new(0.5, 0.5)
		ghost.Position = UDim2.fromOffset(fromPos.X, fromPos.Y)
		ghost.Size = UDim2.fromOffset(fromHeight * 2 / 3, fromHeight)
		ghost.Interactable = false
		ghost.Parent = fxLayer

		local tween = TweenService:Create(
			ghost,
			TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{
				Position = UDim2.fromOffset(toPos.X, toPos.Y),
				Size = UDim2.fromOffset(toHeight * 2 / 3, toHeight),
			}
		)
		tween.Completed:Connect(function()
			ghost:Destroy()
			if onDone then
				onDone()
			end
		end)
		tween:Play()
	end)
end

-- Builds one opponent's chip: fanned card backs, name, card-count badge, and wins
local function makeOpponentChip(info, isTurn)
	local chip = new("Frame", {
		Size = UDim2.fromScale(0.3, 1),
		BackgroundColor3 = PANEL_COLOR,
		Parent = opponentsBar,
	}, {
		new("UICorner", { CornerRadius = UDim.new(0.25, 0) }),
		new("UIStroke", {
			Color = ACCENT,
			Thickness = 3,
			Transparency = isTurn and 0 or 1,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		}),
	})

	-- Fan of card backs that grows with their hand (shows up to 7)
	local fan = new("Frame", {
		Position = UDim2.fromScale(0.04, 0.12),
		Size = UDim2.fromScale(0.42, 0.76),
		BackgroundTransparency = 1,
		Parent = chip,
	})
	local shown = math.min(info.count, 7)
	for k = 1, shown do
		local spread = (shown > 1) and (k - 1) / (shown - 1) or 0.5
		new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.2 + spread * 0.6, 0.5),
			Size = UDim2.fromScale(1, 1),
			Rotation = (spread - 0.5) * 30,
			BackgroundColor3 = CARD_BACK_COLOR,
			ZIndex = k,
			Parent = fan,
		}, {
			new("UICorner", { CornerRadius = UDim.new(0.15, 0) }),
			new("UIStroke", { Color = WHITE, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
			new("UIAspectRatioConstraint", { AspectRatio = 2 / 3, DominantAxis = Enum.DominantAxis.Height }),
		})
	end

	-- Name
	label({
		Position = UDim2.fromScale(0.5, 0.08),
		Size = UDim2.fromScale(0.46, 0.38),
		Text = info.name,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = chip,
	})

	-- Card-count badge (turns red at 1 card)
	local danger = (info.count == 1)
	local badge = new("Frame", {
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.3, 0.4),
		BackgroundColor3 = danger and CARD_COLORS.Red or WHITE,
		Parent = chip,
	}, { new("UICorner", { CornerRadius = UDim.new(1, 0) }) })
	label({
		Size = UDim2.fromScale(1, 1),
		Text = tostring(info.count),
		TextColor3 = danger and WHITE or PANEL_COLOR,
		Parent = badge,
	})

	-- Wins this session (only shows once they've won at least once)
	if (info.wins or 0) > 0 then
		label({
			Position = UDim2.fromScale(0.82, 0.5),
			Size = UDim2.fromScale(0.16, 0.4),
			Text = TROPHY .. info.wins,
			TextColor3 = ACCENT,
			Parent = chip,
		})
	end

	-- Pop the badge when their count changes
	if lastCounts[info.name] and lastCounts[info.name] ~= info.count then
		pop(badge, 1.4)
	end
	lastCounts[info.name] = info.count

	return chip
end

-- Looks up how many wins a player has from the state summary
local function winsFor(name)
	for _, info in ipairs(state.players or {}) do
		if info.name == name then
			return info.wins or 0
		end
	end
	return 0
end

-- Can this card be played out of turn with the Jump-In rule?
local function isJumpCard(card)
	if not state or not state.rules or not state.rules.JumpIn then
		return false
	end
	if (state.pendingPenalty or 0) > 0 then
		return false -- no jumping in while a +2/+4 stack is waiting
	end
	if not card or CardModule.IsWildCard(card) or not state.topCard then
		return false
	end

	if card.Color == state.topCard.Color and card.Number == state.topCard.Number then
		return true
	end
	if state.topCard.Number < 13 and card.Number == state.topCard.Number then
		return card.Color == state.activeColor
	end
	return false
end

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
		top.Interactable = false
		local stroke = top:FindFirstChildWhichIsA("UIStroke")
		stroke.Color = CARD_COLORS[state.activeColor] or WHITE
		stroke.Thickness = 6
		top.Parent = topCardSlot
	end

	-- Draw pile only looks active on your turn, and shows a waiting stack
	drawPile.BackgroundTransparency = state.yourTurn and 0 or 0.5
	local penalty = state.pendingPenalty or 0
	drawPileLabel.Text = (penalty > 0) and ("+" .. penalty) or "+"
	drawPileLabel.TextColor3 = (penalty > 0) and ACCENT or WHITE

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

	-- Your wins
	local myWins = state.yourWins or 0
	myWinsLabel.Text = (myWins > 0) and (TROPHY .. " " .. myWins) or ""

	-- UNO! button shows when you're close to winning and haven't called it yet
	local handCount = #(state.hand or {})
	unoButton.Visible = state.gameOn and handCount > 0 and handCount <= 2 and not state.calledUno

	-- Rules panel: show current settings (and close it once a game starts)
	for ruleName, button in pairs(ruleButtons) do
		local value = state.rules and state.rules[ruleName]
		button.Text = ruleLabels[ruleName] .. ": " .. ((value == true) and "ON" or "OFF")
		button.BackgroundColor3 = (value == true) and CARD_COLORS.Green or CARD_BACK_COLOR
	end
	local startingDeal = state.rules and state.rules.StartingDeal or 7
	dealLabel.Text = "Starting Deal: " .. tostring(startingDeal)
	if state.gameOn then
		rulesPanel.Visible = false
	end

	-- Opponents, current turn highlighted
	for _, child in ipairs(opponentsBar:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	chipsByName = {}
	for _, info in ipairs(state.players or {}) do
		if info.name ~= player.Name then
			chipsByName[info.name] = makeOpponentChip(info, info.name == state.turnName)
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
		local playable = false
		if state.yourTurn then
			playable = CardModule.CanPlayCard(card, state.topCard, state.activeColor)
			if penalty > 0 then
				-- Only a +2 or +4 that actually matches can be stacked
				playable = playable and (card.Number == 12 or card.Number == 14)
			end
		elseif isJumpCard(card) then
			playable = true
		end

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

		-- Glow on cards you just drew
		if newCards[i] then
			local stroke = button:FindFirstChildWhichIsA("UIStroke")
			stroke.Color = ACCENT
			stroke.Thickness = 5
			TweenService:Create(stroke, TweenInfo.new(1.5), { Color = WHITE, Thickness = 3 }):Play()
		end

		-- Dim cards you can't play (on your turn, or anytime when Jump-In is on)
		if (state.yourTurn or (state.rules and state.rules.JumpIn)) and not playable then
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
			swapPicker.Visible = false
			pendingSwap = nil
			if not playable then
				return
			end
			playSound("click")

			-- Out of turn: Jump-In
			if not state.yourTurn then
				if card.Number == 7 and state.rules and state.rules.SevenZero then
					openSwapPicker(i, true)
				else
					JumpInEvent:FireServer(i)
				end
				return
			end

			-- Your turn
			if card.Number == 7 and state.rules and state.rules.SevenZero then
				openSwapPicker(i, false)
			elseif CardModule.IsWildCard(card) then
				pendingWildIndex = i
				colorPicker.Visible = true
				pop(colorPicker, 0.8)
			else
				PlayCardEvent:FireServer(i)
			end
		end)
	end

	-- Waiting / winner screen
	if state.winner then
		overlay.Visible = true
		overlayText.Text = (state.winner == player.Name) and "You win!" or (state.winner .. " wins!")
		overlaySub.Text = TROPHY .. " " .. winsFor(state.winner)
	elseif not state.gameOn then
		overlay.Visible = true
		overlayText.Text = "Waiting..."
		overlaySub.Text = ""
	else
		overlay.Visible = false
	end
end

-- Compares the old and new state and plays animations for what changed
local function topKey(s)
	if not s.topCard then
		return ""
	end
	return s.topCard.Color .. s.topCard.Number .. tostring(s.activeColor)
end

local function animateChanges(prev, cur)
	local pileCenter = centerOf(drawPile)
	local topCenter = centerOf(topCardSlot)
	local bigHeight = topCardSlot.AbsoluteSize.Y
	local handCenter = centerOf(handFrame)
	local handHeight = handFrame.AbsoluteSize.Y * 0.85
	local chipHeight = opponentsBar.AbsoluteSize.Y

	-- New game: deal cards out from the pile
	if not prev or not prev.gameOn then
		if cur.gameOn then
			handFrame.Visible = false
			for k = 1, 7 do
				fly(nil, pileCenter, handCenter, bigHeight, handHeight, (k - 1) * 0.06)
			end
			for name in pairs(chipsByName) do
				fly(nil, pileCenter, chipCenter(name), bigHeight, chipHeight, 0.1)
			end
			playSound("draw")
			task.delay(0.75, function()
				handFrame.Visible = true
			end)
		end
		return
	end

	if not cur.gameOn then
		return
	end

	-- A card was played: fly it from whoever played it to the pile
	if cur.topCard and topKey(prev) ~= topKey(cur) then
		local fromPos = prev.yourTurn and handCenter or chipCenter(prev.turnName)
		local fromHeight = prev.yourTurn and handHeight or chipHeight
		topCardSlot.Visible = false
		fly(cur.topCard, fromPos, topCenter, fromHeight, bigHeight, 0, function()
			topCardSlot.Visible = true
			local top = topCardSlot:FindFirstChildWhichIsA("GuiObject")
			if top then
				pop(top, 1.15)
			end
		end)
		playSound("play")
	end

	-- Someone drew cards: fly card backs from the pile to them
	local before = {}
	for _, info in ipairs(prev.players or {}) do
		before[info.name] = info.count
	end

	local anyDrawn = false
	for _, info in ipairs(cur.players or {}) do
		local gained = info.count - (before[info.name] or info.count)
		if gained > 0 then
			anyDrawn = true
			local isMe = (info.name == player.Name)
			local target = isMe and handCenter or chipCenter(info.name)
			local height = isMe and handHeight or chipHeight
			for k = 1, math.min(gained, 4) do
				fly(nil, pileCenter, target, bigHeight, height, 0.15 + (k - 1) * 0.08)
			end
		end
	end
	if anyDrawn then
		playSound("draw")
	end
end

-- Buttons
drawPile.Activated:Connect(function()
	if state and state.yourTurn then
		playSound("click")
		colorPicker.Visible = false
		pendingWildIndex = nil
		DrawCardEvent:FireServer()
	end
end)

unoButton.Activated:Connect(function()
	playSound("click")
	CallUnoEvent:FireServer()
	unoButton.Visible = false
end)

-- Server events
UpdateGameEvent.OnClientEvent:Connect(function(newState)
	local prev = state
	state = newState

	-- Close the swap picker if the situation changed before you picked
	if pendingSwap and prev and (
		pendingSwap.turnName ~= state.turnName
		or not prev.topCard
		or not state.topCard
		or prev.topCard.Color ~= state.topCard.Color
		or prev.topCard.Number ~= state.topCard.Number
		or prev.activeColor ~= state.activeColor
	) then
		pendingSwap = nil
		swapPicker.Visible = false
	end

	if not state.yourTurn then
		pendingWildIndex = nil
		colorPicker.Visible = false
	end

	-- Figure out which cards in your hand are new since the last update
	newCards = {}
	if prev and prev.gameOn and state.gameOn then
		local oldCounts = {}
		for _, card in ipairs(prev.hand or {}) do
			local key = card.Color .. card.Number
			oldCounts[key] = (oldCounts[key] or 0) + 1
		end
		for i, card in ipairs(state.hand or {}) do
			local key = card.Color .. card.Number
			if (oldCounts[key] or 0) > 0 then
				oldCounts[key] -= 1
			else
				newCards[i] = true
			end
		end
	end

	render()
	animateChanges(prev, state)

	-- Your turn just started
	if state.yourTurn and not (prev and prev.yourTurn) then
		playSound("turn")
		pop(turnLabel, 1.3)
	end

	-- Someone just won
	if state.winner and not (prev and prev.winner) then
		playSound((state.winner == player.Name) and "win" or "lose")
		pop(overlayText, 1.4)
		pop(overlaySub, 1.6)
		if state.winner == player.Name then
			pop(myWinsLabel, 1.6)
		end
	end
end)

AnnounceEvent.OnClientEvent:Connect(function(text)
	bannerToken += 1
	local myToken = bannerToken

	if string.find(text, "forgot") then
		playSound("oops")
	elseif string.find(text, "Time") then
		playSound("timeUp")
	elseif string.find(text, "UNO") then
		playSound("uno")
	end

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