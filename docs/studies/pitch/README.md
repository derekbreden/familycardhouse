# Five-handed Pitch study

An offline table for trying hand layout, bids and trick play. Four practice players sit in the camera positions. Everything runs in the tab, including the existing Rust Pitch engine. The practice players and the human share a local process. The study never joins a House or turns on a camera.

From the repository root, with Rust and Node installed, run these commands.

```sh
rustup target add wasm32-unknown-unknown
./docs/studies/pitch/build.sh
node --test docs/studies/pitch/*.test.mjs docs/studies/pitch/*/*.test.mjs
local-url --open docs/studies/pitch/tricks.html
```

Any static HTTP server rooted at the repository root also works. The build writes the Wasm module under the ignored `target/` folder here.

## [Which cards can I play?](choice/index.html)

Try [calling J♥](choice/index.html#call/rim/plain), [the lead after that call](choice/index.html#pickup/rim/now), [finding the called jack at the bottom of the kitty](choice/index.html#found/rim/now) and [Jo’s lead](choice/index.html#six/rim/reach/before). Both tables share one deal and one private choice. On a narrow screen use the double arrow to switch between them. Replay starts one decision earlier. Select a card, switch tables, and press the same card again. The [findings](choice/index.html#findings) include the recommendation and comparisons with other ways to show a choice.

Serve from the repository root with `local-url docs/studies/pitch/choice/index.html`. This study reads the existing Solo engine in `site/solo/`. Run `node --test docs/studies/pitch/choice/deals.test.mjs` for all starting positions, legal replies and scoring.

To repeat the movement comparison, use [one table](choice/index.html?single=1#six/rim/now/before). Size the inner table to 390 × 814 or 1024 × 768 CSS pixels. Use the right-handed spread. For each card, measure the center of the bounding rectangle of `.pc-indices > g:first-child` inside its button before Jo acts and again after her ace settles. Compare the largest straight-line distance for each treatment. These are layout measurements. The interruption test is whether someone returning mid-conversation knows where to press.

## [What’s your lead?](arena/index.html)

Choose a lead from six playable cards. Watch the 4♦ and 5♦ travel under that card while five cards stay in hand. The [point-card deal](arena/index.html#points) and [partner exchanges](arena/index.html#kitty) use the Solo engine in `site/solo/` directly. Serve from the repository root with `local-url docs/studies/pitch/arena/index.html`. The source links in the study open external articles and footage.

Run `node --test docs/studies/pitch/arena/deals.test.mjs` to check every legal lead, both point totals through scoring, the return pass between full hands and all three destinations for the final card.

## Playing a card at a full table

[Start with Play solo](hand.html?home), [watch the opening lead](hand.html?lead), [play the first trick](hand.html) or [start with the three selected](hand.html?selected). The [size comparison](sizes.html) keeps the table at one CSS pixel per pixel of the selected viewport. Rotate or change sizes during a turn to carry the same selection across layouts.

The practice hand starts after the auction. Grandpa took the bid for seven, chose hearts and called the queen. Open the slip at his seat to see everyone’s bid. May plays that queen on the first trick, revealing her partnership with Grandpa. Open Scores for each player’s running total. Menu lets you leave the table and resume the same hand. Play solo starts this deal again.

Each seat shows one back per remaining card. The gold marker follows the player who needs to act. Select a card, wait as long as you like and press the same spot or its blue Play tab. The face stays put. Another card changes the choice. Tap the felt or press Escape to clear it. Dragging a card up and releasing also plays it.

To check the [first trick](hand.html) on demand, run this in its browser console.

```js
(await import("./check-hand.mjs")).checkHand()
```

The check compares the four camera frames, visible backs, bidder and active seat. It also samples both edges and the middle of each card every five pixels, checks that each face stays in place, and tries the same points after selection, including when switching from another card. To check understanding, let someone turn away mid-choice, then see where they press when they return and what they expect to happen.

## Who took the three?

[Play or step through deal 42](tricks.html). This table runs the web Pitch renderer against the shared Rust engine. It uses the five-player, 13-point trump-only rule. The illustrations, optional card sound, playback controls and second layout are confined to this study. Add [the stock deck option](tricks.html?stock) to check the live card artwork.

* [Start before the first card](tricks.html?step=0). You bid seven in hearts and called the jack of diamonds. Tap **Play this hand** to choose your own four plays. The other seats follow their own card order, and the engine decides the lead and score.
* [Stop just before Jo plays](tricks.html?step=4). Advance once. Switch between **By seat** and **In play order** without changing the cards. Scrub to the third trick, when May leads and Grandpa is out.
* [Take the last turn](tricks.html?play&step=19). Grandpa and May have already gone out. You still hold two cards. Show the ace of spades to the table if you like, then say “I’m out.” The ace stays out of the trick and the other hands come down together.
* Switch Jo’s first card. Only the order of her three and nine changes in the recording. [The three on trick one](tricks.html?step=20&focus=three) goes to your ace. [The three on trick two](tricks.html?step=20&jo=9&focus=three) goes to May’s queen. The same four tricks go to the same winners. You and Grandpa collect eight or five, scoring +8 or −7.
* In the score, open either three. The winner has a check. The selected point is marked under the corresponding card. The scorekeeper uses the engine’s actual award recipient, including rules that give low to the player who played it.

### What the comparison measures

The live table uses play order. You led the second trick and played fourth on the third. Compare that movement with **By seat**, which keeps the same place for each player even as people go out. The recording includes 17 cards and three declarations. Watch Grandpa’s four backs stay up until his turn on the third trick.

Distance is a layout measurement. To check comprehension, let a player miss the last card while talking, then ask who took the three, how they know and who leads next. Let them recover unaided. Alternate the order of layouts and the location of the three between players. A confident wrong answer deserves investigation even if every card rendered and every automated check passed.

To reproduce the geometry and interruption checks, run these once in the browser console from a freshly loaded [paused recording](tricks.html). The second check plays both variants on a temporary table with the web deck. It covers duplicate updates, immediate leads, keeping a review open, returning mid-trick, all four closing plays, and opening each scoring card.

```js
const checks = await import("./check-tricks.mjs")
checks.compare()
await checks.interruptions()
```

## [Bidding and exchange study](index.html)

The opening deal stops with Grandpa high at six. Tap any suit in your hand to try it as trump, then tap it again to return to suit order. Sort hand also works for suits you don't hold. Only a confirmed bid goes to the table.

Pass to see the off-jack and hidden partner. Bid seven and pick diamonds to see where the low joker fits after picking up the stock. Swap cards between the proposed discards and the fan before keeping six. Raise a legal card and tap again to play it, or slide it up onto the table.

Pause to replay the bidding, change the pace or start a shuffled game. The score sheet shows who collected each point in the latest hand. Refreshing starts over.

This separate all-suits exercise lets you choose off-suit discards and follow suit. In the [family game](tricks.html?play), only trump enters a trick, and the called card has to fall on the first one.
