# Five-handed Pitch study

An offline table for trying hand layout, bids and trick play. Four practice players sit in the camera positions. Everything runs in the tab, including the existing Rust Pitch engine. The practice players and the human share a local process. The study never joins a House or turns on a camera.

From the repository root, with Rust and Node installed, run these commands.

```sh
rustup target add wasm32-unknown-unknown
./docs/studies/pitch/build.sh
node --test docs/studies/pitch/deal.test.mjs
local-url --open docs/studies/pitch/index.html
```

Any static HTTP server rooted at this directory also works. The build writes the Wasm module under the ignored `target/` folder here.

## At the table

The opening deal stops with Grandpa high at six. Tap any suit in your hand to try it as trump, then tap it again to return to suit order. Sort hand also works for suits you don't hold. Only a confirmed bid goes to the table.

Pass to see the off-jack and hidden partner. Bid seven and pick diamonds to see where the low joker fits after picking up the stock. Swap cards between the proposed discards and the fan before keeping six. Raise a legal card and tap again to play it, or slide it up onto the table.

Pause to replay the bidding, change the pace or start a shuffled game. The score sheet shows who collected each point in the latest hand. Refreshing starts over.

The study uses the engine's current five-player, 13-point rules. It skips the cut. The fixed opening cards and the computer players' decisions are practice examples. The family's own rules still need to be observed.
