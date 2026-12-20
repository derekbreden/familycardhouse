# Play it the way this house plays it

An invitation, a chair, a relative's voice and a place to keep the score can be common to six games. A deck, simultaneous multi-deck piles, or a bag of tiles, a turn and even the meaning of a partnership can be very different. Document one actual round before generalizing.

## Pitch first

The starting family plays 13-point Pitch with 54 cards: “13 point 54 card deck pitch is 95% of what we play.” Most of the rest is Nerts, a multiplayer solitaire with a deck per player, and Rolling Green Shuffle. Five-handed setup is a recurring favor. A related physical game-table study drew a **four**-player game and a particular rule variation. Use that as a list of questions. A scripted four-player demonstration cannot settle the rules for five.

[Play solo](https://familycardhouse.com/#solo) on the website deals five-handed Pitch with four computer players. Each chooses from its own seat view. To try another decision on the same deal, open Menu and choose Replay this deal. The score resets to the start of that deal.

The five-seat loopback rehearsal (`cargo run --locked`) uses a deliberately constructed end position. Grandpa called the ace of hearts and Sam has it. All remaining cards are ordinary hearts. Highest wins, winner leads. No auction, jokers or point calculation enters this exercise.

| Seat in lead order | Starting cards | Example first play |
| --- | --- | --- |
| Grandpa | K♥ 9♥ | Play the king first |
| May | 10♥ 5♥ | Play the ten first |
| Frank | 8♥ Q♥ | Play the eight first |
| Jo | 6♥ 7♥ | Play the six first |
| Sam | A♥ 4♥ | Choose either card |

With the four first, Grandpa wins and leads the nine. The ace takes the queen. With the ace first, Sam leads the four and Frank takes the last trick. This teaches the effect of taking a partner's trick without prescribing how the house declares a partner. The development host lets all five people choose. The real game must hide an unannounced partner to the extent the house requires.

### What to observe at the next actual deal

| Moment | Capture as an example |
| --- | --- |
| People sit down | Five, a late arrival, an absent regular and a different player count. Who sits where? What changes for four or six? |
| Deal | Who deals and cuts? Number of cards, order, stock, misdeal, redeal. Does the family want the social ritual even if the computer shuffles? |
| Auction | Minimum, passes, dealer stuck or free, tied bids, moon, going alone, all pass. Who names trump and when? |
| Partner | How a card is called. Who knows what, when it becomes public, what happens if the card is in the stock or bidder’s own hand. |
| Exchange | Stock, pickup, discard, replacement, players with no trump, excess trump. Count every physical card once, including unplayed cards. |
| Play | Lead and follow obligations, when a player sits out, joker order, off-jack and off-three, low, last trick. Record a legal and an illegal example for each dispute. |
| Score | Walk a made bid, a set, a tie, the game-ending bid and a rescue after a bad connection all the way to the family's score sheet. Check whether low belongs to its holder or its captor. |
| Next deal | Dealer change, score carryover, a guest taking over, a rewind agreed at the table and a different lineup next Sunday. |

**Candidate scoring to verify.** High, low, jack, off-jack, two jokers and ten at one each, both threes at three each, totaling thirteen. The physical study used a nine-card deal, a 5–13 auction with a moon option, six retained cards and a particular joker order. Confirm every one of those for five. Keep ten-point and three-point family traditions in the notes without quietly adding them to launch scope.

### Write the examples so the software can follow

For each observed case, keep an invented deal with the same decisions, rules version, dealer and seat order, then the actions, each seat's visible information, legal choices and final score. A rejoin should reconstruct that exact view. Test cards conserved across all zones, never authorizing a move from a spectator, no duplicate score on retry and no hidden information in the public history. Include one counterexample to every rule inferred from a single hand.

## Five other games that shape the design

**Rolling Green Shuffle.** The family described four or more decks face down in a rough circle, pushed around by hand between hands. That push is the shuffle, and it is part of the game: “shuffling by hand in an easier way is already part of that game.” Nobody has described the play itself yet. Ask to watch the actual game, then decide whether the table lets people push the pile around together or shuffles for them. How much of the pile can each person reach? Can two people move cards together? Are locations meaningful? Can a card stay in place between rounds? Two identical faces must have distinct identities. Do not assume every game uses a single ordered pack or enforces one active player. Do not substitute a similarly named game.

**Nerts.** Multiplayer solitaire where each player (typically four, scaling across 2–8) shuffles their own 52-card deck with a distinct back, builds a personal Nerts pile and four-column tableau, flips three-card waste stacks, and races simultaneously to build shared Ace-up foundation piles in the center. There is no turn lock: the server arbitrates overlapping foundation plays atomically so fast clicks never duplicate or drop a card, stops the round when a player clears their Nerts pile, and totals round and cumulative scores.

Cribbage and Bridge come from the wider culture the founder wants to reach, “all the other many card games there are on trickster, and that there are in the culture I am interested in targeting here.” Find families who play them to observe.

**Cribbage.** Observe a family's player count, how they cut, discard to the crib, peg, count aloud, correct a count and end a game. Test a phone-sized pegging track someone can read from across a table. Decide when scoring is automatic and when people want to count.

**Bridge.** Record the chosen form and scoring before implementing a match. Distinguish seating, partnerships, bidding, opening lead, the point at which dummy is exposed and who can play those cards. Separate seeing cards from having permission to move them. Test a reconnect on both sides of the reveal.

**Tiles.** Two of the family play a crossword tile game every week, on a board in person and online over a video call. At the board nothing checks a word as it goes down. They challenge every word and look each one up. A challenge costs nothing, and a wrong word only loses the turn. Online, the game marks each word valid or invalid while it is being placed and won't accept a wrong one, which changes the game. Keeping their own rule means finding the skip-turn button. The call runs in a second app.

At this table a player lays tiles and submits any word. Nothing marks it right or wrong until someone challenges, and a house can treat every word as challenged. A wrong word takes its tiles back and passes the turn. A failed challenge costs nothing. Show the lookup to both players, since looking every word up is how this family plays. The board and the call share one window.

This family also plays with extra high-scoring letters: extra Q, Z and X tiles go in the bag. The founder sees it as something the software can “subtly progressively enhance” and offer: a house setting a host comes across when they want it, not a step everyone takes at setup.

Lay out its board and set its tile counts and values ourselves. **Tiles** is our own crossword tile game, not a copy of another. Find out which dictionary settles a challenge, how many extra tiles go in, whether a move with several words is checked as a whole, how the game ends and how tiles left on a rack count. A word list shipped with the game needs a license that allows it. Two players every week make a second real group to test with, alongside Sunday Pitch.

The first Rust example uses simple ranks because each rank appears only once there. It is disposable as a deck representation. When generalizing, use physical card or tile identity, face, location, visibility and permission separately. Keep rule variation in the house and choices like sort order, handedness, contrast and index size with the person.
