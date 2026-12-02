
-- UNO Card System

local CardModule = {}

-- Card colors
CardModule.Colors = {
    "Red",
    "Blue",
    "Green",
    "Yellow"
}

--[[
Number meanings:
0-9: regular cards
10: reverse
11: skip
12: +2
13: wild
14: wild +4
15: Shuffle Hands (custom rule card)
]]

-- Makes a card with the same properties used by the game
local function MakeCard(color, number)
    return {
        Color = color,
        Number = number,
        canBePlayed = false,
        selected = false
    }
end

-- Creates a random card
-- Keeping this so other scripts can call CreateCard()
function CardModule.CreateCard(includeShuffleHands)
    local colorIndex = math.random(1, #CardModule.Colors)
    local color = CardModule.Colors[colorIndex]
    local number = math.random(0, includeShuffleHands and 15 or 14)

    if number >= 13 then
        color = "Wild"
    end

    return MakeCard(color, number)
end

-- Creates a full 108-card deck, optionally adding four custom Shuffle Hands cards.
function CardModule.CreateDeck(includeShuffleHands)
    local deck = {}

    for _, color in ipairs(CardModule.Colors) do
        table.insert(deck, MakeCard(color, 0))

        -- Regular number cards
        for number = 1, 9 do
            for i = 1, 2 do
                table.insert(deck, MakeCard(color, number))
            end
        end

        -- Reverse, skip, and +2 cards
        for number = 10, 12 do
            for i = 1, 2 do
                table.insert(deck, MakeCard(color, number))
            end
        end
    end

    -- Four wild cards and four wild +4 cards
    for number = 13, 14 do
        for i = 1, 4 do
            table.insert(deck, MakeCard("Wild", number))
        end
    end

    if includeShuffleHands then
        for i = 1, 4 do
            table.insert(deck, MakeCard("Wild", 15))
        end
    end

    return deck
end

-- Shuffles the cards in the deck
-- Changes the original deck instead of making a new one
function CardModule.ShuffleDeck(deck)
    for i = #deck, 2, -1 do
        local j = math.random(1, i)
        deck[i], deck[j] = deck[j], deck[i]
    end

    return deck
end

-- Takes one card from the deck
-- Returns nil if the deck is empty
function CardModule.DrawCard(deck)
    if #deck == 0 then
        return nil
    end

    return table.remove(deck)
end

-- Gives a player a starting hand
-- We can use 7 as the amount when the game starts
function CardModule.DealCards(deck, amount)
    local hand = {}

    for i = 1, amount do
        local card = CardModule.DrawCard(deck)

        if card == nil then
            break
        end

        table.insert(hand, card)
    end

    return hand
end

-- Checks if a card matches the current card
-- activeColor is used when someone chooses a wild color
function CardModule.CanPlayCard(card, topCard, activeColor)
    if not card or not topCard then
        return false
    end

    -- Wild cards can be played on any color for now
    if card.Number >= 13 then
        return true
    end

    local currentColor = activeColor or topCard.Color

    -- Match by color
    if card.Color == currentColor then
        return true
    end

    -- Match by number or action type
    if topCard.Number < 13
        and card.Number == topCard.Number then
        return true
    end

    return false
end

-- Checks for action and custom Shuffle Hands cards.
function CardModule.IsSpecialCard(card)
    if not card then
        return false
    end

    return (card.Number >= 10 and card.Number <= 12) or card.Number == 15
end

-- Checks if the card is wild or wild +4
function CardModule.IsWildCard(card)
    if not card then
        return false
    end

    return card.Number == 13 or card.Number == 14 or card.Number == 15
end

-- Updates whether a card can currently be played
-- Useful when updating the player's hand
function CardModule.UpdatePlayableCards(hand, topCard, activeColor)
    for _, card in ipairs(hand) do
        card.canBePlayed = CardModule.CanPlayCard(
            card,
            topCard,
            activeColor
        )
    end
end

-- Returns the number of cards left
function CardModule.GetDeckSize(deck)
    return #deck
end

return CardModule
