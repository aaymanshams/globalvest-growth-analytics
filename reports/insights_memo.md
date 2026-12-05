# Tideway growth review, Jan-Dec 2025

To: Head of Growth | From: Growth Analytics | Data: SIMULATED (see Limitations)

In 2025 we had 60,000 installs, 50,550 signups and 7,681 funded users. That is 15.2% of signups,
or 12.8% of installs. Most of the loss happens inside KYC.

## Key findings

1. **Half of the users who start KYC never get approved, and most of the loss is at address proof.**
   Of 36,211 users who started KYC, 18,030 (49.8%) were approved. 12,218 (33.7% of starters) submitted
   PAN and then never uploaded address proof. In Tier-3 cities only 47% get past this step, against 69% in
   Tier 1. Submitted applications are approved 90% of the time overall but only 77% in Tier 3, and
   46% of Tier-3 rejections are for address mismatch.
   *Charts: `reports/figures/02_funnel_overall.png`, `03_kyc_steps_by_tier.png`, `03_rejection_reasons.png`*

2. **Influencer signups are cheap but rarely become investors, and influencer budget tripled in share.**
   YouTube influencer has the cheapest signups of any ad channel (Rs 162, against Rs 306-506) but only 5.7% of them fund. That
   makes it the most expensive per funded user (CAC Rs 2,857), with a 6-month LTV:CAC of 0.08. Its share of
   paid spend went from 12% in January to 33% in December. Referral (LTV:CAC 2.37, CAC Rs 539) and
   partner_broker (1.61, average first deposit $2,355) are the only paid channels that pay back within
   6 months. Google (0.38) and Meta (0.29) do not.
   *Charts: `05_cps_vs_cac.png`, `05_ltv_cac.png`*

3. **Last-touch attribution undercounts influencer.** Under first-touch credit, influencer has 1,474
   funded users instead of 757, and its CAC falls to Rs 1,467. Google Ads loses 39% of its credit, because
   it is often the last click after an influencer video or a Meta ad.
   *Chart: `06_attribution.png`*

4. **Users who set up a SIP in their first 30 days are much more likely to still be active at month 3.**
   78.0% of SIP users traded in month 3, against 32.6% of users without a SIP (n = 948 vs 4,604;
   z = 25.9, p < 0.001). Counting only trades users placed themselves (SIP auto-buys removed), the gap is
   still 34 points. Only 16.7% of funded users set up a SIP in their first 30 days.
   *Chart: `09_sip_retention.png`*

5. **Deposits react to the exchange rate and to payday.** When USD/INR is more than 1% above its 30-day
   average, deposits run at 0.61x their normal level. This happened on 20-26 Feb and 14-18 Sep. Deposits
   in the first week of the month are about 2x the monthly average. Separately, the "High-value at risk"
   segment (large depositors inactive for about 170 days) is 22% of funded users and holds 35% of deposits.
   *Charts: `08_fx_deposits.png`, `07_segments.png`*

## Recommendations (in priority order)

1. **Fix the address-proof step.** Offer DigiLocker or Aadhaar-based address fetch as the default instead
   of a photo upload. Add an on-device blur and crop check before submit. Expected impact: if a quarter of
   the 12,218 users who drop here get through, then at today's address-to-funded rate (38%) that is about
   **1,160 more funded users a year (+15%)**, mostly from Tier 2 and Tier 3.
2. **Move about Rs 10 lakh a year from influencer to referral and partner_broker, and test it first.**
   All three influencer campaigns have a CAC between Rs 2,898 and 3,061, so there is no single bad campaign;
   the cut has to be across the channel.
   Assume the money buys funded users at 1.5x the current referral and partner CAC, and that we lose
   the influencer users attributed today. Net that is roughly +100 to +450 funded users. The bigger
   change is about Rs 12 lakh more 6-month revenue, because referral and partner users deposit far more.
   Because influencer also starts journeys other channels finish (finding 3), run this as a geo or
   language holdout for 6-8 weeks. Judge it on total funded users, not on attributed ones.
3. **Put a SIP prompt in onboarding, right after the first deposit, and A/B test it.** If it raises SIP
   take-up from 17% to 30%, and half of the 34-point gap is actually caused by the SIP, month-3 active
   investors rise by about 2 points (about 170 more active users a year at current volume). It also adds
   recurring deposits that arrive in the payday week.

## The tracking bug and how it would have misled us

From **11 to 31 August 2025**, the Android app sent no `kyc_started` events, about 1,570 missing. The
`pan_submitted` events right after it kept arriving, so users were not actually blocked. On a raw-events
funnel, Android signup-to-KYC-start fell from 71% in July to 24% in August, while the true figure was 67%.
The likely reactions would have been to roll back the August Android release, open a KYC vendor incident, or
pause Android-heavy campaigns (72% of installs are Android). None of those would have been needed.
The funnel in this review counts a step as reached if any later step happened. We should also add a daily
alert on the ratio of `kyc_started` to `pan_submitted` per platform (chart `01_tracking_gap.png`).

## Limitations

- **All data is simulated** by `pipeline/generate_data.py`, and the patterns were built into it. The numbers
  show the method, not real market facts.
- LTV is a 6-month proxy: 0.5% FX markup plus 1% a year on deposits, which comes to 1% of 6-month deposits.
  It ignores withdrawals, subscription revenue and anything after month 6, and uses Jan-Jun installs only.
- Organic channels have no spend data, so they have no CAC.
- The SIP result is observational (people who choose SIPs may differ), and SIP auto-buys count as trades.
  The impact estimates above are rough and assume current conversion rates hold.
- December cohorts have had only a few weeks to fund, so their funded rate (9%) is not comparable.
