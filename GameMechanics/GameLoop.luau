local connectedPlayers = game:GetService("Players"):GetPlayers()
local PlayerClass = require(script.Parent.PlayerClass)
local CardModule = require(script.Parent.CardModule)
local OptionalRules = require(script.Parent.OptionalRules)
local gamePlayers = {}

-- Load rule settings
local rules = OptionalRules.make()
local StartingDeal = rules.StartingDeal
local firstWin = rules.firstWin

-- Create deck
local deck = CardModule.CreateDeck()

-- loops through all players and adds a PlayerClass
for i = 1, #connectedPlayers do
    local player = PlayerClass.new(i)
    local hand = CardModule.DealCards(deck, StartingDeal)
    for j = 1, StartingDeal do
        local card = hand[j]
        player:addCard(card)
    end
    table.insert(gamePlayers, player)
end

-- Start of game

-- Picks Starting Card
local cardPlayed = CardModule.CreateCard()
while cardPlayed.Number > 9 do
    cardPlayed = CardModule.CreateCard()
end

local gameOn = true
local turnPlayerNumber = 1
local nextTurn = false
local reverse = false
local cardEffect = false
local currentPlayer = 1

-- Moves over into the next players turn
local function NextPlayerTurn()
    nextTurn = false
    if reverse == false then
        if turnPlayerNumber == #gamePlayers then
            turnPlayerNumber = 1
        else
            turnPlayerNumber += 1
        end
    else
        if turnPlayerNumber == 1 then
            turnPlayerNumber = #gamePlayers
        else
            turnPlayerNumber -= 1
        end
    end
end

while gameOn == true do

    currentPlayer = gamePlayers[turnPlayerNumber]

-- Need to add a way to input Player selecting a card, GUI stuff
-- Need some wait comand until a card becomes selected, so loop doesn't run continuously
-- (Player needs to set currentCard.selected = true)



-- Sets canBePlayed for all cards in hand
    for i = 1, currentPlayer.handCount do
        local currentCard = currentPlayer.cardsInHand[i]
        currentCard.canBePlayed = CardModule.CanPlayCard(currentCard, cardPlayed, activeColor)
    end

-- Checks through all of cards to see if one is both selected and canBePlayed
    for i = 1, currentPlayer.handCount do
        local currentCard = currentPlayer.cardsInHand[i]
        if currentCard.selected == true and currentCard.canBePlayed == true then
            table.remove(currentPlayer.cardsInHand, i)
            currentPlayer.handCount = #currentPlayer.cardsInHand
            cardPlayed = currentCard
            nextTurn = true
            if cardPlayed.Number > 9 then
                cardEffect = true
            end
            break
        end
    end

-- Checks if a player won (not just current player since optional rule "jump-in")
-- Option to end game on first to win or last to win
    for i = 1, #gamePlayers do
        local player = gamePlayers[i]
        if player.handCount == 0 and firstWin == true then
            gameOn = false 
            nextTurn = false
            cardEffect = false
            break
        elseif player.handCount == 0 and firstWin == false then
            table.remove(gamePlayers, i)
        end
    end

    -- Checks if turn player needs to be moved to next player
    if nextTurn == true then
        NextPlayerTurn()
    end

    -- Card effects
    if cardEffect == true then
        cardEffect = false
        if cardPlayed.Number == 10 then     -- reverse
            reverse = not reverse
            NextPlayerTurn()    -- There are two because NextPlayerTurn() was earlier called
            NextPlayerTurn()
        end

        if cardPlayed.Number == 11 then     -- skip
            NextPlayerTurn()
        end

        if cardPlayed.Number == 12 then     -- +2
            local nextPlayer = gamePlayers[turnPlayerNumber]
                for i = 1, 2 do
                    local card = CardModule.DrawCard(deck)
                    nextPlayer:addCard(card)
                end
            NextPlayerTurn()
        end

        if cardPlayed.Number == 13 then     -- Wild

        -- More GUI stuff for player to choose color 
            activeColor =   -- Selected Color
        end

        if cardPlayed.Number == 14 then     -- Wild +4
            local nextPlayer = gamePlayers[turnPlayerNumber]
            for i = 1, 4 do
                local card = CardModule.DrawCard(deck)
                nextPlayer:addCard(card)
            end

            -- Gap for player choosing color
            activeColor =   -- Selected Color

            NextPlayerTurn()
        end
    end

end