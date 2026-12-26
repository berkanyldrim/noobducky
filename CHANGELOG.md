# Changelog

## Unreleased

- Game server: rules, three bot levels, friend rooms by code, turn clock, reconnecting, cosmetics catalog.
- Design document (Godot 4.7 client, plugins for ads and purchases) and the web prototype.
- Godot app: 3D pond, ducks assembled from cosmetic slots, offline matches against three bot levels, Android test build.
- App: leaves tip over and go down in bubbles, a duck hit by CUP! ends head down with its feet in the air, and the scoreboard shows both ducks.
- Player profiles in PostgreSQL with owned items, five leagues, online and ranked matchmaking, giving up a match.
- App: main menu, profile with wardrobe, matches with a friend by code, online and ranked matches.
- Accounts: sign-up by e-mail code, sign-in, forgotten passwords, sessions, mail templates, checked Google and Apple sign-ins, limits against guessing. Guest accounts and `ORDEK_SECRET` are gone.
- World ranking, a five-second countdown before matches between people, invite links with a page of their own.
- App: account screens, a VS screen with both ducks, the world ranking, invite links that open the Android app (exports now use Gradle).
- Three themes the player switches between (Sunny Pond, Lantern Night, Lotus Garden): colours, fonts, home screens, pond and garden.
- Backgrounds for each player's half of the VS screen, two free and four locked until the shop exists.
- Design document: income plan with two currencies, a shop, rewarded ads and an ad every five matches.
- Emotes and a chat in matches: the chat lives only during the match, with masked bad words, links and phone numbers, blocking and reporting. Rude names are refused.
- Accounts can be deleted in the app.
- Server: a player's world rank no longer counts the whole table on every call, two players waiting at once are both found by later ones, and passwords are hashed before a database connection is taken.
- Design document: currencies are named İnci and Ekmek kırıntısı, and a few simple items cost Ekmek kırıntısı.
- Wallet and shop: matches on the server pay Ekmek kırıntısı up to a daily limit, every change is written to a ledger, and four new duck colours cost it. Items for İnci are shown but cannot be bought yet.
- App, after the first try on a phone: changing the theme no longer freezes the game, trying clothes on no longer lifts the duck, and the pond is less bright. The VS screen now also opens before matches with the bot, and tapping a VS background shows it full screen.
- App: Google and Apple buttons on the sign-up and sign-in screens, which can be opened without a server too. Google sign-in is built for Android and waits for its client ID; Apple waits for its IDs.
- App: a richer picture. Leafy trees and bushes, a fence, stone, wood, roof and feather textures with normal maps, light that shines through leaves and feathers, real reflections of the ducks and the garden on the water, drifting caustics, beams of light, glow on the move rings and lanterns, and a darker edge around the picture. Slow phones turn effects off by themselves. The pond has fewer triangles than before.
- A boss in matches with the bot, with friends and online, but not in ranked: the frog king shows where it will jump after both players have moved, and whoever stands there loses the round. The bots see it coming.
- The duck became a chicken, with a comb, a new brown colour and emotes of its own; hats, scarves and colours carry over. It lays an egg on the tile it leaves, and nobody can go there. In the catalog the slot `duck` is now `chicken`, and in a match `sunk` is `blocked` and the reason `cup` is `hit`.
- App: a wooden board on a farm takes the place of the pond, and a won match ends on a stage with stands, a crown and confetti. The water, its reflections and caustics are gone. A hit is "GÜM!", and the water splash became a dust cloud.
- Three more bosses take turns with the frog king, one a round: the bull runs down a whole row or column, the mole comes up anywhere and is dangerous next to it too, and the crow drops two stones that break tiles. All show the tiles they will strike. In a match `boss` now holds `kind`, `at`, `goal`, `danger`, `wait` and `broken`.
- App: an egg breaks on the loser's head on the stage, and on the board after a round lost for want of a move. A hat flies off first.
- App: phones that turn the glow off to keep up no longer get a picture that is too bright, and a tile that a boss broke stays broken when a match is joined again.
- App: in matches with the bot, the point goes to the winner when the boss catches the chicken that has just moved. It went to the loser.
- App: the round marks are gone. Lights that fill a tile show where to go: a footprint to walk, a wing to fly, red with a badge to hit, and purple frames with running arrows where a boss strikes. A landing lights up the edges of the tiles around it.
- App: sound. Chickens, bosses, eggs, blows, buttons and the countdown are heard, with jingles for a round and a match. It is turned off in the new Ayarlar tab of the profile, or in a match.
- App: a fuller farm and chicken. The chicken is covered in real feathers, with a tail that lags behind, wings that open, a new comb, claws and warmer eyes. Wood, straw, grass, bark and shingles come from photographed surfaces, and a new coop, straw bales, barrels, baskets and thicker trees stand around the board (free CC0 pieces from Poly Haven). Richer light with soft shadows where things touch.
- App: new movements. The chicken walks one tile in steps with a nodding head, beats its open wings to fly and brakes before it lands, pecks and looks about while it waits, and loses feathers when it takes off or is hit.
- The bull charges diagonally too and does not run straight back, so it crosses the whole board instead of keeping to its edge.
- Items appear on the board, except in ranked matches: golden wings (one move of up to three cells in any direction), a shield (the rival cannot land on it for three turns, and a boss breaks only the shield) and corn (one more move). In a match `items`, `shield` and `wings` tell about them; the bots use them.
- App: no more chimes, tunes or button sounds. Only what animals and things make is heard.
