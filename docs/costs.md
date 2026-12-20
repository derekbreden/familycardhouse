# The 60¢ Sunday

**The 60¢ is video: every face at a five-person, four-hour table relayed at list price.** The cards themselves cost fractions of a cent. This is a reconstruction of the December 2026 discussion. Recheck all rate cards, program eligibility, bundling and taxes before quoting a customer. The static preview incurs none of the sample video workload.

Open the [Sunday calculator](studies/sunday.html) from a local checkout. Change the number of receiving seats, delivered bitrate, awake time and number of paying families. The last section adds desktop families to the same traffic allowance.

## Five people, four hours

Assume a steady **⅓ megabit per second per remote face**, effective including any audio and overhead. Five people each see four others. A self-view uses no delivery service. Use decimal gigabytes.

| Quantity | Calculation | Result |
| --- | --- | ---: |
| One delivered view | 14,400 seconds × ⅓ Mb/s ÷ 8,000 | 0.6 GB |
| One viewer | Four views × 0.6 GB | 2.4 GB |
| All 20 views | Five viewers × 2.4 GB | 12 GB |
| Full delivery at $0.05 per GB | 12 GB × $0.05 | 60¢ |
| One viewer via TURN | Four views × 3¢ | 12¢ |
| All pairs direct | No billed relay traffic | 0¢ |

Model [TURN egress to the client](https://developers.cloudflare.com/realtime/turn/faq/) and [forwarding rates](https://developers.cloudflare.com/realtime/sfu/platform/pricing/) at the relevant boundary. Do not double-count both legs. The calculator treats a relayed receiving seat as four views. A real seat may need a relay for a single direction or part of a call. At 1 Mb/s the all-forwarded case becomes $1.80, before allowances. Direct paths still use the players' bandwidth and devices.

### Cards and hosting

An alternative baseline to compare against running our own service, illustrated by [Durable Objects](https://developers.cloudflare.com/durable-objects/platform/pricing/) and [Workers](https://developers.cloudflare.com/workers/platform/pricing/). [Trickster's credits](https://www.trickstercards.com/help/credits/) prompted the video comparison. Its actual bill is unknown.

| Per afternoon | Assumption | Illustrative list cost |
| --- | --- | ---: |
| Game compute | 0.128 GB × 14,400 seconds × $12.50 per million GB-seconds | 2.304¢ |
| Same game sleeping 99% of the time | 144 active seconds | 0.02304¢ |
| Requests, moves and persistence | 10 requests, 50 ms CPU, 55 billed object requests, 1,000 writes and 10,000 reads | 0.102225¢ |
| Static assets, connection checks | Included or negligible in this scenario | 0¢ incremental |
| Everything above with full video, awake | 60 + 2.304 + 0.102225 | **62.406225¢** |

The request estimate uses dollar rates per million of 0.30, 0.02, 0.15, 1 and 0.001 respectively. This is a sample traffic mix. Real moves, alarms, games, writes, retries, stored history and open-idle time need measurement.

The account calculation is separate from list-cost arithmetic. It assumes each group plays every Sunday, eight four-Sunday months and four five-Sunday months, the first 1,000 GB of video per month pooled, with no other account traffic. It models a free tier if the daily compute and write thresholds fit, otherwise $5/month plus $12.50 per started million GB-seconds after 400,000 included. Request and storage volumes are assumed covered at the displayed scales. No round-the-clock active game process per subscription is assumed. A house that can wake when someone arrives has different economics from a continuously busy server. Price both against actual infrastructure.

## One purchase versus recurring work

These are channel examples from the conversation. No seller account, checkout or distribution channel is chosen here.

| $20 transaction | Assumed deduction | Available before delivery |
| --- | ---: | ---: |
| [Direct card payment](https://stripe.com/pricing) | 2.9% + 30¢ | $19.12 |
| [Windows game through the Store](https://learn.microsoft.com/en-us/windows/apps/publish/publish-your-app/why-distribute-through-store) | 12% | $17.60 |
| [Apple standard subscription (Year 1 → Year 2+)](https://developer.apple.com/app-store/subscriptions/) | 30% Year 1, 15% Year 2+ (separate [membership](https://developer.apple.com/programs/)) | $14.00 → $17.00 |
| [Apple small business example](https://developer.apple.com/app-store/small-business-program/) | 15% if enrolled & eligible (<$1M/yr across associated accounts) | $17.00 |
| [Google Play subscription](https://support.google.com/googleplay/android-developer/answer/112622) | 15% from Day 1 | $17.00 |
| [Monthly payment and billing](https://stripe.com/billing/pricing) | 2.9% + 30¢ + 0.7% | $18.98 |

At $17.60 over five years of weekly games, the entire allowance is **6.77¢ per Sunday**. At a fully metered 60¢ per Sunday, a copy covers about 29 afternoons. With no shared allowance remaining, the most it could cover across 260 afternoons is 11.28% of those video bytes, even spending every cent on video. A single viewer receiving all four streams through a paid relay each week costs $31.20 over five years. That is why video goes direct wherever it can, and why the relay is the part of the minimal service to keep small. The five-year horizon is Codex's framing, not a term of the sale.

| 100 monthly families, all forwarding, always awake during play | Annual |
| --- | ---: |
| Receipts | $24,000 |
| Processing and billing, 1,200 charges | −$1,224 |
| Video, 62,400 GB less 12,000 included | −$2,520 |
| Hosted games, 12 × $17.50 | −$210 |
| **Balance before labor and other costs** | **$20,046** |

Now add 100 active desktop families at 20% relayed video. The paying group used up the shared allowance, so another 12,480 GB costs **$624 a year**. The comparable subscription balance is **$19,422**, excluding any new one-time sales. In this stress case, where every desktop house relays a fifth of its video every Sunday for five years after the free pool is gone, that video costs $13.60 more than a $17.60 sale. These are two ways to assign one expense. Never charge it to both.

### What to measure

Measure per stream with permission. Keep durations, relay direction, bytes and outcomes locally without recording hands, faces, participant identifiers or contact lists. Try one four-hour session, a full month, a five-Sunday month, mixed connections and a household that always needs assistance. Keep cohorts of older desktop purchases in the forecast. A free pool can make the first pilot look deceptively good.

Include connection service, bandwidth, abuse controls, databases, backups, observability, domain renewal, certificates and signing, device testing, membership, updates, support, disputes, refunds, taxes and labor. The original Apple comparison included a $99 annual fee assumption. Measure baseline fixed and marginal costs separately. Budget for being able to honor published terms when no new copies sell. If relayed video runs high, change the media design. Never change the price or disable seats silently.
