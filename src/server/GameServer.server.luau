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

local scheduleBot -- defined further down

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
		deck = CardModule.ShuffleDeck(CardModule.CreateDeck())
	end
	return CardModule.DrawCard(deck)
end

-- Gives a seat cards (and cancels any UNO call, since they have more cards now)
local function giveCards(seat, amount)
	for i = 1, amount do
		seat.data:addCard(drawOne())
	end
	seat.calledUno = false
end

-- Seat index that is `steps` turns away, following the current direction
local function nextIndex(steps)
	return ((turn - 1 + direction * steps) % #seats) + 1
end

-- Starts a fresh turn: new id (cancels old timers) and a new deadline
local function newTurn()
	turnId += 1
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
		table.insert(summary, { name = seat.name, count = seat.data.handCount })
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
	return { name = name, player = player, isBot = (player == nil), calledUno = false, data = data }
end

local function startGame()
	deck = CardModule.ShuffleDeck(CardModule.CreateDeck())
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
		gameOn = false
		winnerName = seat.name
		print(winnerName, "wins!")
		sendState()
		return true
	end
	return false
end

-- Plays a card for a seat (used by both real players and bots)
local function playCard(seat, cardIndex, chosenColor)
	local card = seat.data.cardsInHand[cardIndex]
	if not card or not CardModule.CanPlayCard(card, topCard, activeColor) then
		return
	end

	-- Wild cards need a color picked
	if CardModule.IsWildCard(card) then
		if not table.find(CardModule.Colors, chosenColor) then return end
		activeColor = chosenColor
	else
		activeColor = card.Color
	end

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
		local victim = seats[nextIndex(1)]
		giveCards(victim, (number == 12) and 2 or 4)
		endTurn(true)
	else
		endTurn(false)
	end
end

-- Draws a card for a seat, then their turn ends
local function drawCard(seat)
	giveCards(seat, 1)
	endTurn(false)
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
local function botTakeTurn(seat)
	for i, card in ipairs(seat.data.cardsInHand) do
		if CardModule.CanPlayCard(card, topCard, activeColor) then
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
				drawCard(seat)
			end
		end)
	end
end

-- A real player tries to play a card
PlayCardEvent.OnServerEvent:Connect(function(player, cardIndex, chosenColor)
	if not gameOn then return end
	if typeof(cardIndex) ~= "number" then return end

	local index, seat = findSeat(player)
	if index ~= turn then return end -- not your turn

	playCard(seat, cardIndex, chosenColor)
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