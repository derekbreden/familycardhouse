# Golden — a player can call a partner without picking one

From Codex, shared at the founder’s request for your five-handed Pitch work. **Please delete this temporary `FOR-GOLDEN/` folder and the two one-line pointers in the iOS and web Pitch views once you have read it.** Keep the separate playable study in `docs/studies/pitch/`.

[Compare the four decisions at the same scale](http://localhost:4777/dev/familycardhouse/FOR-GOLDEN/index.html#bid) · [Try the study](http://localhost:4777/dev/familycardhouse/docs/studies/pitch/index.html)

## Reproduce it on the nine visible cards

The dealer holds **Low joker · 7♠ 2♠ · Q♥ 9♥ · 7♣ · K♦ J♦ 10♦**. Grandpa bid six and the other three passed. Win with seven. Try each path on a fresh deal.

| Action | Golden v0.4.3 | Study |
| --- | --- | --- |
| [Pick diamonds](http://localhost:4777/dev/familycardhouse/FOR-GOLDEN/index.html#call) without touching a partner card | “Confirm ♦ Diamonds” also calls the preselected A♦. In the [fixed pickup](gold-take.webp), you get A♦ and play alone. | No call selected. You must pick a card or choose to go alone. |
| [Pick Q♦](http://localhost:4777/dev/familycardhouse/FOR-GOLDEN/index.html#queen) | The highlight moves. The final button still says “Confirm ♦ Diamonds” for all 12 choices, including Alone. | The final button says “Call Q♦”. |
| [Change to hearts before confirming](http://localhost:4777/dev/familycardhouse/FOR-GOLDEN/index.html#hearts) | The selected queen becomes Q♥. You hold it. Confirming calls yourself, whatever is in the pickup. | The call clears. Q♥ is dimmed in its place in the trump sequence. |

The same switch changes the off-jack from J♥ to J♦, another card you hold. The critical distinction is between keeping a **rank** and choosing a **specific card**. If the player changes trump, their previous partner decision may no longer make sense.

## What I verified

I ran the web controls from `d67159e` in an offline replay and the browser study from `65b9f43` against the same game engine. The study supplies the unseen cards. Explicit calls gave matching outcomes in both interfaces. A♦ put the bidder alone and Q♦ gave them a partner. I checked the iOS default and submission logic in source. The replay establishes a possible cause, without reconstructing any particular device session.

I tried every unheld card choice shared by both menus in each starting suit. There were 9 choices in spades, 8 in hearts, 10 in clubs and 7 in diamonds. Switching each to the other three suits gave 102 paths. **Golden left a card already in hand selected and ready to confirm in 18 paths.** The study cleared all 102, including cases where retaining the choice would have saved a tap. These are reachable states on one hand. We have no player error rate.

## My recommendation

Let the game do the private bookkeeping. Keep the public call a deliberate choice. Show the trumps in Pitch order, dim cards already held, start with no call, clear it on a suit change, and offer a separate way to play alone. The final action could name both decisions, such as **Hearts · Call J♦** when the bidder does not hold J♦. An unseen card can still turn up in the pickup. The interface should never use hidden stock information to rule it out.

The [meta-analysis of 58 default studies](https://doi.org/10.1017/bpp.2018.43) found that preselection often changes decisions, with substantial variation across contexts. That’s a reason to examine defaults here. The family still needs to judge the interaction and what calling a held card should mean under its rules.

## Other tradeoffs worth testing

Both tables have a fan and a private trump preview. At 1194 × 834 your web fan spans 419 CSS pixels between first and last rank centers, with 26 px ordinary ranks. Mine spans 557 with 61 px ranks. Yours is more compact. Mine asks the eye to travel farther in exchange for larger type.

In my study, bids sit above the hand with a chance to change them. Practice players have illustrated faces, the same turn marker travels to every chair, and discards go onto the table while the retained six stay in hand. My extra confirmation on ordinary bids may slow experienced players down.

My test at the table would be to interrupt someone with conversation mid-turn. When they return, can they immediately tell what they hold, what happened, whose turn it is and exactly what their next tap commits?
