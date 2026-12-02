# CSCI-45 Final Project: Roblox UNO

A multiplayer UNO-inspired card game built in Roblox Studio with Luau, for our CSCI 45 final project.

**Team:** Matt Chen and Ethan Xiong

## How to play
- Up to 4 players per table. Empty seats are filled with bots.
- Match the top card by color, number, or symbol. Tap a lifted card to play it, or tap the **+** pile to draw.
- Special cards: Skip, Reverse, +2, Wild, and Wild +4 (you pick the new color).
- Down to 2 cards? Tap **UNO!** If you forget, you draw 2.
- You have 15 seconds per turn before you automatically draw.
- First player to empty their hand wins.

## Features
- Server-side game logic: the server checks every move, so players can't cheat
- Bots that play cards, pick wild colors, and (usually) remember to call UNO
- Card animations, sound effects, sorted hands, and a glow on newly drawn cards
- Opponent hand sizes shown with card fans and count badges
- Turn timer and a win counter for the session

## Project structure
| Path | What it does |
|---|---|
| `GameMechanics/CardModule.luau` | Builds the 108-card deck, shuffles, deals, and checks if a card can be played |
| `GameMechanics/PlayerClass.luau` | Player object that holds a hand of cards |
| `GameMechanics/OptionalRules.luau` | Rule settings like starting hand size and optional rules |
| `GameMechanics/GameLoop.luau` | Our early prototype of the turn loop (later replaced by GameServer) |
| `src/server/GameServer.server.luau` | Runs each match: turns, special cards, bots, UNO calls, timer, wins |
| `src/client/GameUI.client.luau` | Everything on screen: cards, buttons, animations, and sounds |

## Running it
1. Install [Rojo](https://rojo.space) 7.7.1 (we use Aftman: run `aftman install`).
2. Run `rojo serve` in this folder.
3. Open the place in Roblox Studio and click **Plugins → Rojo → Connect**.
4. Press **Play**.

## Who did what
- **Matt:** 
- **Ethan:**