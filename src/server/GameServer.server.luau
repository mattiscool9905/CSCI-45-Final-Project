-- GameServer: runs the UNO match on the server
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameMechanics = ReplicatedStorage:WaitForChild("GameMechanics")
local CardModule = require(GameMechanics.CardModule)
local PlayerClass = require(GameMechanics.PlayerClass)
local OptionalRules = require(GameMechanics.OptionalRules)

local rules = OptionalRules.make()
local TABLE_SIZE = 4        -- seats per game; empty seats are filled with bots
local BOT_WAIT = 10         -- seconds to wait for more players before adding bots
local BOT_THINK_TIME = 1.5  -- seconds a bot "thinks" before moving
local UNO_GRACE = 3         -- seconds to call UNO after dropping to 1 card
local BOT_UNO_CHANCE = 0.85 -- how often bots remember to call UNO
local TURN_TIME = 15        -- seconds a real player has to move

-- RemoteEvents (how clients and the server talk)
local remotes = Instance.new("Folder")
remotes.Name = "Remotes"

local function makeRemote(name)
	local remote = Instance.new("RemoteEvent")
	remote.Name = name
	remote.Parent = remotes
	return remote
end

local PlayCardEvent = makeRemote("PlayCard")     -- client -> server: (cardIndex, chosenColor)
local DrawCardEvent = makeRemote("DrawCard")     -- client -> server
local CallUnoEvent = makeRemote("CallUno")       -- client -> server
local UpdateGameEvent = makeRemote("UpdateGame") -- server -> client: game state
local AnnounceEvent = makeRemote("Announce")     -- server -> all clients: short banner text
local SetRuleEvent = makeRemote("SetRule")       -- client -> server: (ruleName, value)
local JumpInEvent = makeRemote("JumpIn")         -- client -> server: (cardIndex, chosenColor)
remotes.Parent = ReplicatedStorage

-- Game state
local deck = {}
local topCard = nil
local activeColor = nil
local seats = {} -- each seat = { name, player (nil for bot), isBot, calledUno, data = PlayerClass }
local turn = 1
local direction = 1    -- 1 = forward, -1 = reversed
local turnId = 0       -- changes every turn so old timers know to stop
local turnDeadline = 0 -- server time when the current turn runs out
local gameOn = false
local winnerName = nil
local pendingPenalty = 0	-- Adds +2's / +4's for stacking/
local drawnCard = nil	-- can play this card once drawn if it canBePlayed
local drawnPlay = false		-- Limits player actions

local scheduleBot -- defined further down
local botTakeTurn -- defined further down

-- Finds which seat a real player is sitting in
local function findSeat(player)
	for i, seat in ipairs(seats) do
		if seat.player == player then
			return i, seat
		end
	end
	return nil, nil
end

-- Draws one card, making a fresh deck if it runs out
local function drawOne()
	if #deck == 0 then
		deck = CardModule.ShuffleDeck(CardModule.CreateDeck(rules.ShuffleHands))
	end
	return CardModule.DrawCard(deck)
end

-- Gives a seat cards (and cancels any UNO call, since they have more cards now)
local function giveCards(seat, amount)
	for i = 1, amount do
		drawnCard = drawOne()
		seat.data:addCard(drawnCard)
	end
	seat.calledUno = false
end

-- Seat index that is `steps` turns away, following the current direction
local function nextIndex(steps)
	local index = turn
	for i = 1, steps do
		repeat
			index = ((index - 1 + direction) % #seats) + 1
		until not seats[index] or not seats[index].multiWinners
	end
	return index
end

-- Starts a fresh turn: new id (cancels old timers) and a new deadline
local function newTurn()
	turnId += 1
	drawnPlay = false
	turnDeadline = workspace:GetServerTimeNow() + TURN_TIME
end

-- Shows a short banner on everyone's screen
local function announce(text)
	AnnounceEvent:FireAllClients(text)
end

-- Sends every real player their own hand plus the shared game info
local function sendState()
	local summary = {}
	for _, seat in ipairs(seats) do
		table.insert(summary, {
			name = seat.name,
			count = seat.multiWinners and 0 or seat.data.handCount,
			multiWinners = seat.multiWinners,
		})
	end

	for _, player in ipairs(Players:GetPlayers()) do
		local index, seat = findSeat(player)
		UpdateGameEvent:FireClient(player, {
			hand = seat and seat.data.cardsInHand or {},
			calledUno = seat and seat.calledUno or false,
			topCard = topCard,
			activeColor = activeColor,
			turnName = (gameOn and seats[turn]) and seats[turn].name or "",
			yourTurn = gameOn and index == turn,
			turnDeadline = turnDeadline,
			turnTime = TURN_TIME,
			players = summary,
			gameOn = gameOn,
			winner = winnerName,
			pendingPenalty = pendingPenalty,
			rules = {
				Stacking = rules.Stacking,
				JumpIn = rules.JumpIn,
				SevenZero = rules.SevenZero,
				Progressive = rules.Progressive,
				ShuffleHands = rules.ShuffleHands,
				DrawToMatch = rules.DrawToMatch,
				MustPlay = rules.MustPlay,
				firstWin = rules.firstWin,
				StartingDeal = rules.StartingDeal,
			},
		})
	end
end

-- A seat calls UNO (allowed once they're down to 2 cards or fewer)
local function callUno(seat)
	if seat.calledUno or seat.data.handCount > 2 then return end
	seat.calledUno = true
	announce(seat.name .. ": UNO!")
	sendState()
end

-- Makes a seat and deals it a starting hand
local function makeSeat(name, player)
	local data = PlayerClass.new(#seats + 1)
	for _, card in ipairs(CardModule.DealCards(deck, rules.StartingDeal)) do
		data:addCard(card)
	end
	return { name = name, player = player, isBot = (player == nil), calledUno = false, multiWinners = false, data = data }
end

local function startGame()
	deck = CardModule.ShuffleDeck(CardModule.CreateDeck(rules.ShuffleHands))
	seats = {}

	-- Real players sit first (up to the table size)
	for _, player in ipairs(Players:GetPlayers()) do
		if #seats < TABLE_SIZE then
			table.insert(seats, makeSeat(player.Name, player))
		end
	end

	-- Fill the empty seats with bots
	local botNumber = 1
	while #seats < TABLE_SIZE do
		table.insert(seats, makeSeat("Bot " .. botNumber, nil))
		botNumber += 1
	end

	-- Starting card has to be a number card (0-9)
	topCard = drawOne()
	while topCard.Number > 9 do
		table.insert(deck, 1, topCard) -- put it back on the bottom
		topCard = drawOne()
	end

	activeColor = topCard.Color
	turn = 1
	direction = 1
	pendingPenalty = 0
	newTurn()
	winnerName = nil
	gameOn = true

	print("Game started with", #seats, "players. Top card:", topCard.Color, topCard.Number)
	sendState()
	scheduleBot()
end

-- Moves to the next player (or skips one)
local function endTurn(skipNext)
	turn = nextIndex(skipNext and 2 or 1)
	newTurn()
	sendState()
	scheduleBot()
end

local function checkWin(seat)
	if seat.data.handCount == 0 then
		if rules.firstWin then
			gameOn = false
			winnerName = seat.name
			print(winnerName, "wins!")
			sendState()
			return true
		end

		seat.multiWinners = true
		announce(seat.name .. " has won!")

		local remaining = {}
		for _, other in ipairs(seats) do
			if not other.multiWinners then
				table.insert(remaining, other)
			end
		end

		if #remaining == 1 then
			gameOn = false
			winnerName = remaining[1].name
			print(winnerName, "wins!")
			sendState()
			return true
		end

		turn = nextIndex(1)
		newTurn()
		sendState()
		scheduleBot()
		return true
	end
	return false
end

local function swapHands(seat, target)
	if not target or target == seat or target.multiWinners then
		return false
	end

	seat.data.cardsInHand, target.data.cardsInHand =
		target.data.cardsInHand, seat.data.cardsInHand
	seat.data.handCount = #seat.data.cardsInHand
	target.data.handCount = #target.data.cardsInHand
	seat.calledUno = false
	target.calledUno = false
	announce(seat.name .. " swapped hands with " .. target.name .. "!")
	return true
end

local function rotateHands()
	local activeSeats = {}
	for _, seat in ipairs(seats) do
		if not seat.multiWinners then
			table.insert(activeSeats, seat)
		end
	end
	if #activeSeats < 2 then return end

	local originalHands = {}
	for i, seat in ipairs(activeSeats) do
		originalHands[i] = seat.data.cardsInHand
	end

	for i, seat in ipairs(activeSeats) do
		local sourceIndex = ((i - 1 - direction) % #activeSeats) + 1
		seat.data.cardsInHand = originalHands[sourceIndex]
		seat.data.handCount = #seat.data.cardsInHand
		seat.calledUno = false
	end
	announce("Hands rotated!")
end

local function shuffleHands()
	local allCards = {}
	local activeSeats = {}
	for _, seat in ipairs(seats) do
		if not seat.multiWinners then
			table.insert(activeSeats, seat)
			for _, card in ipairs(seat.data.cardsInHand) do
				table.insert(allCards, card)
			end
			seat.data.cardsInHand = {}
		end
	end

	allCards = CardModule.ShuffleDeck(allCards)
	for i, card in ipairs(allCards) do
		local seat = activeSeats[((i - 1) % #activeSeats) + 1]
		table.insert(seat.data.cardsInHand, card)
	end
	for _, seat in ipairs(activeSeats) do
		seat.data.handCount = #seat.data.cardsInHand
		seat.calledUno = false
	end
	announce("Hands shuffled!")
end

-- Plays a card for a seat (used by both real players and bots)
local function playCard(seat, cardIndex, chosenColor, targetSeatIndex)
	local card = seat.data.cardsInHand[cardIndex]
	if not card or not CardModule.CanPlayCard(card, topCard, activeColor) then
		return
	end

	if pendingPenalty > 0 and card.Number ~= 12 and card.Number ~= 14 then
		return
	end

	local swapTarget
	if card.Number == 7 and rules.SevenZero then
		if targetSeatIndex == nil and seat.isBot then
			targetSeatIndex = nextIndex(1)
		end
		if typeof(targetSeatIndex) ~= "number"
			or targetSeatIndex % 1 ~= 0
			or targetSeatIndex < 1
			or targetSeatIndex > #seats
		then
			return
		end
		swapTarget = seats[targetSeatIndex]
		if not swapTarget or swapTarget == seat or swapTarget.multiWinners then
			return
		end
	end

	-- Wild cards need a color picked
	if CardModule.IsWildCard(card) then
		if not table.find(CardModule.Colors, chosenColor) then return end
		activeColor = chosenColor
	else
		activeColor = card.Color
	end

	drawnPlay = false
	table.remove(seat.data.cardsInHand, cardIndex)
	seat.data.handCount = #seat.data.cardsInHand
	topCard = card

	if checkWin(seat) then return end

	-- Down to 1 card without calling UNO? They get a few seconds, then +2
	if seat.data.handCount == 1 and not seat.calledUno then
		task.delay(UNO_GRACE, function()
			if gameOn and seat.data.handCount == 1 and not seat.calledUno then
				giveCards(seat, 2)
				announce(seat.name .. " forgot UNO! +2")
				sendState()
			end
		end)
	end

	local number = card.Number
	if number == 10 then -- reverse
		direction = -direction
		endTurn(#seats == 2) -- with 2 players, reverse works like skip
	elseif number == 11 then -- skip
		endTurn(true)
	elseif number == 12 or number == 14 then -- +2 or wild +4
		if rules.Stacking or rules.Progressive or pendingPenalty > 0 then
			pendingPenalty += (number == 12) and 2 or 4
			endTurn(false)
		else
			local victim = seats[nextIndex(1)]
			giveCards(victim, (number == 12) and 2 or 4)
			endTurn(true)
		end
	elseif number == 0 and rules.SevenZero then
		rotateHands()
		endTurn(false)
	elseif number == 7 and rules.SevenZero then
		if not swapHands(seat, swapTarget) then return end
		endTurn(false)
	elseif number == 15 and rules.ShuffleHands then
		shuffleHands()
		endTurn(false)
	else
		endTurn(false)
	end
end

-- Draws a card for a seat, then their turn ends
local function drawCard(seat)

if pendingPenalty > 0 then
		giveCards(seat, pendingPenalty)
		pendingPenalty = 0
		endTurn(false)
		return
	end

	if rules.MustPlay then
		repeat
			local loop = false
				for i, card in ipairs(seat.data.cardsInHand) do
					if CardModule.CanPlayCard(card, topCard, activeColor) then
						loop = true
						drawnPlay = true
						break
					end
					if i == #seat.data.cardsInHand then
						loop = true
						drawnPlay = false
						break
					end
				end
			until loop
	end

		if drawnPlay then
			if rules.DrawToMatch then
				for i, card in ipairs(seat.data.cardsInHand) do
					local playable = CardModule.CanPlayCard(card, topCard, activeColor)
					if pendingPenalty > 0 then
						playable = playable and (card.Number == 12 or card.Number == 14)
					end
					if playable then
						local targetSeatIndex
						if card.Number == 7 and rules.SevenZero then
							targetSeatIndex = nextIndex(1)
						end
						playCard(seat, i, pickColor(seat.data.cardsInHand), targetSeatIndex)
						return
					end
				end
			else
				return
			end
			drawnPlay = false
		end

	if rules.DrawToMatch then
		repeat
			giveCards(seat, 1)
		until drawnCard and CardModule.CanPlayCard(drawnCard, topCard, activeColor)
	end

	if not rules.DrawToMatch then
		giveCards(seat, 1)
	end

	drawnCard.canBePlayed = CardModule.CanPlayCard(drawnCard, topCard, activeColor)

	if drawnCard.canBePlayed then
		drawnPlay = true
		announce(seat.name .. " drew a card and can play it!")
		sendState()
		if seat.isBot then
			local myTurnId = turnId
			task.delay(BOT_THINK_TIME, function()
				if gameOn and turnId == myTurnId and seats[turn] == seat then
					botTakeTurn(seat)
				end
			end)
		end
	else
		endTurn(false)
	end
end

-- Bot picks the color it has the most of
local function pickColor(hand)
	local counts = {}
	for _, card in ipairs(hand) do
		counts[card.Color] = (counts[card.Color] or 0) + 1
	end

	local best = CardModule.Colors[math.random(1, #CardModule.Colors)]
	local bestCount = 0
	for _, color in ipairs(CardModule.Colors) do
		if (counts[color] or 0) > bestCount then
			best = color
			bestCount = counts[color]
		end
	end
	return best
end

-- Bot plays the first card that fits, otherwise draws
botTakeTurn = function(seat)
	for i, card in ipairs(seat.data.cardsInHand) do
		local playable = CardModule.CanPlayCard(card, topCard, activeColor)
		if pendingPenalty > 0 then
			playable = playable and (card.Number == 12 or card.Number == 14)
		end
		if playable then
			-- About to go down to 1 card: bots usually remember to call UNO
			if seat.data.handCount == 2 and math.random() < BOT_UNO_CHANCE then
				callUno(seat)
			end
			playCard(seat, i, pickColor(seat.data.cardsInHand))
			return
		end
	end
	drawCard(seat)
end

-- Bots move after a short pause; real players auto-draw if their time runs out
scheduleBot = function()
	local seat = seats[turn]
	if not (gameOn and seat) then return end

	local myTurnId = turnId
	if seat.isBot then
		task.delay(BOT_THINK_TIME, function()
			if gameOn and turnId == myTurnId then
				botTakeTurn(seat)
			end
		end)
	else
		task.delay(TURN_TIME, function()
			if gameOn and turnId == myTurnId then
				announce("Time's up!")
				if rules.MustPlay then
					for i, card in ipairs(seat.data.cardsInHand) do
						local playable = CardModule.CanPlayCard(card, topCard, activeColor)
						if pendingPenalty > 0 then
							playable = playable and (card.Number == 12 or card.Number == 14)
						end
						if playable then
							local targetSeatIndex
							if card.Number == 7 and rules.SevenZero then
								targetSeatIndex = nextIndex(1)
							end
							playCard(seat, i, pickColor(seat.data.cardsInHand), targetSeatIndex)
							return
						end
					end
				else
					drawCard(seat)
				end
			end
		end)
	end
end

-- A real player tries to play a card
PlayCardEvent.OnServerEvent:Connect(function(player, cardIndex, chosenColor, targetSeatIndex)
	if not gameOn then return end
	if typeof(cardIndex) ~= "number" then return end

	local index, seat = findSeat(player)
	if index ~= turn then return end -- not your turn

	playCard(seat, cardIndex, chosenColor, targetSeatIndex)
end)

-- A real player draws a card
DrawCardEvent.OnServerEvent:Connect(function(player)
	if not gameOn then return end

	local index, seat = findSeat(player)
	if index ~= turn then return end

	drawCard(seat)
end)

-- A real player taps the UNO! button
CallUnoEvent.OnServerEvent:Connect(function(player)
	if not gameOn then return end

	local _, seat = findSeat(player)
	if seat then
		callUno(seat)
	end
end)

-- A real player jumps in by playing an exact color-and-number match out of turn.
JumpInEvent.OnServerEvent:Connect(function(player, cardIndex, chosenColor, targetSeatIndex)
	if not gameOn or not rules.JumpIn then return end
	if typeof(cardIndex) ~= "number" then return end

	local index, seat = findSeat(player)
	if not index or seat.multiWinners or index == turn then return end

	local card = seat.data.cardsInHand[cardIndex]
	if not card or CardModule.IsWildCard(card) or not topCard then return end
	if card.Color ~= topCard.Color or card.Number ~= topCard.Number then
		if topCard.Number < 13 and card.Number == topCard.Number then
			if card.Color == activeColor then
				-- Same number and active color also qualifies for Jump-In.
			else
				return
			end
		else
			return
		end
	end

	turn = index
	playCard(seat, cardIndex, chosenColor, targetSeatIndex)
end)

SetRuleEvent.OnServerEvent:Connect(function(player, ruleName, value)
	if gameOn or typeof(ruleName) ~= "string" then return end

	if ruleName == "StartingDeal" then
		if typeof(value) == "number" and value >= 5 and value <= 10 then
			rules.StartingDeal = math.floor(value)
		end
	elseif ruleName == "firstWin" then
		if typeof(value) == "boolean" then
			rules.firstWin = value
		end
	elseif ruleName == "Stacking"
		or ruleName == "JumpIn"
		or ruleName == "SevenZero"
		or ruleName == "Progressive"
		or ruleName == "ShuffleHands"
		or ruleName == "DrawToMatch"
		or ruleName == "MustPlay"
	then
		if typeof(value) == "boolean" then
			rules[ruleName] = value
		end
	end

	sendState()
end)

-- If someone leaves mid-game, a bot takes over their hand
Players.PlayerRemoving:Connect(function(player)
	local index, seat = findSeat(player)
	if not seat then return end

	seat.player = nil
	seat.isBot = true
	seat.name = "Bot " .. index
	if not gameOn then return end

	-- Stop the game if only bots are left
	local humans = 0
	for _, s in ipairs(seats) do
		if not s.isBot then
			humans += 1
		end
	end
	if humans == 0 then
		gameOn = false
		print("No players left, game stopped")
		return
	end

	newTurn()
	sendState()
	scheduleBot()
end)

-- New players get the current state once they load in
Players.PlayerAdded:Connect(function()
	task.wait(1)
	sendState()
end)

-- Main loop: start a game whenever someone is waiting
while true do
	if not gameOn and #Players:GetPlayers() >= 1 then
		task.wait(winnerName and 6 or 3) -- short break (longer after a win)

		-- Before the first game, give other players time to join
		if winnerName == nil then
			local waited = 0
			while #Players:GetPlayers() < TABLE_SIZE and waited < BOT_WAIT do
				task.wait(1)
				waited += 1
			end
		end

		if not gameOn and #Players:GetPlayers() >= 1 then
			startGame()
		end
	end
	task.wait(1)
end