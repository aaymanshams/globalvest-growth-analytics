# Generator notes (answer key)

These are the patterns built into `generate_data.py`. The analysis in `/sql`, the notebook and the
memo don't refer to this file. It is kept separate so you can check whether the analysis found what
was planted. All values are set in the constants at the top of the generator.

| Pattern | How it is generated |
|---|---|
| Big KYC drop at address proof | `ADDRESS_P`: 70% / 62% / 48% of PAN submitters upload address proof (Tier 1/2/3); Android x0.96, iOS x1.04 |
| Higher Tier-3 rejection | `APPROVE_P`: 91% / 86% / 68% first-decision approval; `REJECT_P` weights address_mismatch and blurry_document higher in Tier 3; 35% of rejected users resubmit, 72% of those are approved |
| Influencer: cheap signups, low funding | signup 88%, KYC start 62%, funding (given bank linked) 27%, median first deposit Rs 12k, cost per install Rs 140; skews Tier 2/3 and 18-24; share of installs grows each month (`channel_weights`) |
| Referral: best funding and LTV | KYC start 85%, funding 78%, SIP take-up 32%, monthly survival 0.86, cost per install Rs 120 (rewards) |
| Partner broker: high-value depositors | median first deposit Rs 110k, skews Tier 1 and older users, cost per install Rs 450 |
| Deposits fall when USD/INR spikes | Rate path has two spikes (24 Feb, 17 Sep). Deposit dates are thinned by `exp(-0.9 x dev)`, where dev is the % the rate is above its 30-day average; funding probability x0.85 if the bank was linked during a spike |
| Deposits rise after salary days | Day-of-month weight 1.45 for days 1-7, 0.9 for days 22+; SIP auto-debits land in days 1-7 |
| SIP users retain better | SIP adds +0.10 to monthly survival and raises monthly activity from 62% to 85% |
| Android tracking bug | `ANDROID_GAP`: no `kyc_started` from Android between 2025-08-11 and 2025-08-31 (later events still sent) |
| Duplicate events | 1.2% of events re-sent with a new event_id (client retry); 0.2% of rows loaded twice with the same event_id |
| Null UTMs | 4% of users lose source/medium/campaign; another 1.5% lose only campaign; 3% of referral users have no referral code |
| Orphan events | 160 events from QA devices with user ids not in `users` |
| Out-of-order events | 0.2% of events (bank_linked, first_trade, kyc_approved) shifted 2-72 hours earlier (clock skew) |
| Multi-touch journeys | Before the last-touch channel, 10-55% of users (by channel) had 1-3 earlier touches, weighted towards influencer and Meta |

Seed: 42. 60,000 installs. Data ends 2025-12-31; anything scheduled after that is dropped.
