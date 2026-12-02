# SummonLedger

A WoW: Forever addon for running a summoning service for the Cozy Sleeping Bag quest chain. It answers requests, invites Customers, checks their level, keeps the raid groups in order, takes payments with a gold ledger, gives Summoners a one-click "Summon next" button, and removes Customers once they reach the Final Stop.

The language used here (Customer, Staff, Stop, Batch, Shift, ...) is defined in [GLOSSARY.md](GLOSSARY.md). Design decisions are in [docs/adr](docs/adr).

## Install

The addon is the `SummonLedger` folder. Link it into the game once, from an **admin** Command Prompt:

```
mklink /J "D:\games\Battle.net\World of Warcraft\_forever_\Interface\AddOns\SummonLedger" "F:\media\hermes\projects\summon-ledger\SummonLedger"
```

Changes to the files then show up in game after `/reload`. Every Staff member needs the addon. Others can simply copy the folder into their `AddOns`.

## Setup

`/sl config` (or Esc > Options > AddOns > SummonLedger):

Only **Role** and **Stop** are saved per character. Every other setting is shared by all characters on the WoW account, so you set it once.

Several WoW accounts (WoW1, WoW2, ... under one Battle.net login) don't share settings. Copy them over with **Export settings** at the top of `/sl config` (or `/sl export-settings`), then **Import settings** (or `/sl import-settings`) on the other account. You confirm before your settings are replaced. Role, Stop and the ledger aren't included.

- **Role** (per character): Advertiser, Summoner or Helper. **Stop** (per character): which Stop this Summoner/Helper character is parked at.
  - A character without a role gets one guessed on login. In a Stop's zone, a warlock of level 20+ becomes the Summoner and anyone else a Helper, at that Stop. In Stormwind City or Ironforge, or at level 60, the character becomes the Advertiser. **Update role** on the panel (or `/sl role`) guesses again and overwrites the role.
- **Advertiser's character name**: Summoners and Helpers whisper their check-in to this name.
- Summoners and Helpers: during a Shift, a whisper from someone outside the raid gets an auto-reply to whisper the Advertiser, at most once every 10 minutes per player. Edit or empty it under "Auto-reply to whispers".
- Advertiser and Summoners: set the **Price** (what every text shows as `{price}`) and the **Minimum payment** (default 3g, at most the Price): the least that moves a Customer to groups 3-4, so counter-offers that reach it are accepted. `{min_price}` works in every text too.
- Advertiser: the info message, Ready keywords, whisper texts.
- Summoner: a whisper per Stop, sent to the Customer on "Summon next" (empty = none). Westfall has a second text for Customers who already paid.
- The page only shows the settings for this character's role. With no role chosen, only the role selector is shown.
- Key Bindings > AddOns: bind **Summon next customer** (Summoners), and **Invite next from the waitlist** and **Remove finished / too-low Customers** (Advertiser).

## Running a Shift

1. Advertiser: `/sl on`, open the panel with `/sl`.
2. Summoners and Helpers: `/sl on` once. The Shift stays on across relogs, and each character not yet in the raid whispers "`<Stop> <role> reporting for duty`" to the Advertiser 5 seconds after login. The Advertiser's addon invites them, converts to a raid, moves Staff to groups 5-8 and makes Summoners assistant.
3. Every whisper to the Advertiser gets the **info message** (all 5 Stops, the price, "whisper ready when you have the gold"), at most once every 5 minutes per player and never to players already in the raid. A whisper with a **Ready keyword** (`invite, inv, ready, rdy, understood, agree, agreed`) after the info message gets an invite, or a Waitlist spot when groups 1-2 are full. Below the Minimum level they're told and put on the Remove list.
4. The Westfall Summoner presses **Summon next**: advance payers first, then the longest-waiting Customer in groups 1-2, as long as groups 3-4 have room.
5. On arrival in Westfall, unpaid Customers get a pay reminder and the raid gets one warning naming the Westfall Summoner. Paying the Minimum payment to the Advertiser or any Summoner moves them from groups 1-2 to groups 3-4. Payment whispers only go to Customers in groups 1-2; gold from someone already in groups 3-4 (a tip) is only recorded in the ledger.
6. The next Summoners summon paid Customers standing at the previous Stop. When everyone has been summoned, press **Log off**: the Summoner's raid warning says this team is logging off and names the next one, then `/camp` runs. While Customers can still be summoned it's greyed out (Shift+click forces it). At Westfall it stays hidden until everyone summoned has paid. Helpers get a plain Log off button. At Thoradin's Wall the Advertiser's addon thanks them and puts them on the **Remove** list. Customers below the Minimum level go on that list too. Forever only lets a real click or key press remove raid members, so the Advertiser presses **Remove** (or its keybind), which runs `/uninvite` for everyone on the list.
7. `/sl off` ends the Shift. `/sl ledger` shows totals, `/sl export` the CSV.

## Commands

`/sl` panel · `/sl on|off` · `/sl config` · `/sl ledger` · `/sl export` · `/sl next` · `/sl announce` · `/sl report` · `/sl role` · `/sl export-settings` · `/sl import-settings` · `/sl reset-ledger`

## Tests

The game logic in `SummonLedger/Core/Rules.lua` is pure Lua. `tests/smoke.lua` loads the whole addon against a mocked WoW API and plays a service run:

```
lua5.1 tests/unit.lua
lua5.1 tests/smoke.lua
```

These don't replace testing in game. The mock only models what the addon calls.
