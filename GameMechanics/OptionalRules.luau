local Rules = {}

function Rules.make()
    local temp = {
        Stacking = false,  -- stack +2 and +4
        JumpIn = false,  -- Play out of turn if card matches color and number
        SevenZero = false,  -- 7 = swap hands, 0 = rotate hands
        Progressive = false,  -- only stack +2 or +4
        ShuffleHands = false,  -- new card that mixes all player hands and redistribute equally
        DrawToMatch = false, -- Draw cards until you can play a card
        MustPlay = true, -- Must play a card if you can
        firstWin = true,  -- first win ends the game
        StartingDeal = 7
    }
    return temp
end

return Rules