# Changelog

## 1.5.2 - 2026-12-26

- Fixed: Summoners and Helpers on a Shift now accept the Advertiser's invite automatically (#29). The invite dialog closes and the chat says "Accepted the invite from <Advertiser>." Invites from anyone else, or outside a Shift, stay manual.

## 1.5.1 - 2026-12-26

- Fixed: the Thoradin's Wall Summoner skipped paid Customers who had walked from Loch Modan over the border into the Wetlands. **Summon next** at the Final Stop now also offers paid Customers standing in the Wetlands. The Loch Modan Stop itself still only covers Loch Modan.

## 1.5.0 - 2026-12-02

- Changed: **every Summoner** (not only Westfall's) moves a Customer from groups 1-2 to groups 3-4 once they've paid the Minimum payment, with the usual whispers (#27).
- Changed: payment whispers only go to Customers in groups 1-2. Gold from someone already in groups 3-4 (a tip) is only recorded in the ledger. A Summoner paid by someone outside the raid only records it, while the Advertiser still takes advance payments and invites.
- The Payment settings are shown to every Summoner.

## 1.4.0 - 2026-12-02

- New: Summoners and Helpers on a Shift auto-reply to whispers from players outside the raid: `Hi! For more information and an invite, please whisper "{advertiser}".` (#10)
  - At most once every 10 minutes per player.
  - Never to the Advertiser, raid members or automatic replies.
  - Without an Advertiser name it says "whisper the Advertiser".
  - The text is the account-wide setting "Auto-reply to whispers"; empty it to turn the reply off.

## 1.3.0 - 2026-12-02

- New: separate **Price** and **Minimum payment** (#23).
  - The **Price** is what every text shows as `{price}`. Your existing amount is moved there on update, and when importing an older export.
  - The **Minimum payment** (default 3g, never above the Price) is the least that moves a Customer to groups 3-4, so counter-offers that reach it are accepted with the normal "payment received" whisper.
  - "Trade another {remaining}" counts up to the Price, so the minimum stays private.
  - The settings refuse a minimum above the Price, and setting the Price below the minimum lowers the minimum.
- New placeholder `{min_price}`, usable in every text.

## 1.2.0 - 2026-12-02

- Changed: the Advertiser answers **every** whisper during a Shift with an **info message**: all 5 Stops, the price, and "whisper ready when you have the gold" (#22). It goes to each player at most once every 5 minutes, and never to players already in the raid.
  - A whisper with a **Ready keyword** (`invite, inv, ready, rdy, understood, agree, agreed`) after the info message gets an invite, or a Waitlist spot when groups 1-2 are full.
  - "ready" without the info message first gets the info message, not an invite.
- Removed settings: "Invite anyone", "Keywords" and "Auto-reply to requests". They're deleted from saved settings on load and replaced by "Ready keywords" and "Info message".
- Export/import: a text exported by 1.1.0 imports fine. The removed settings in it are ignored.

## 1.1.0 - 2026-11-29

- New: **Export settings** and **Import settings** copy every account-wide setting to another WoW account (#7). Use the buttons at the top of `/sl config`, or `/sl export-settings` and `/sl import-settings`. The settings travel as one line of text that you copy and paste. Import checks the text and asks for confirmation before replacing your settings. Role, Stop, ledger and Shift aren't included, and a pasted text is never run as code.
- Changed: the settings page shows the **Payment** section above **Customers**.

## 1.0.0 - 2026-11-28

First stable release, after in-game testing of every feature.

- Summon pending: once a summon cast has started, that Customer is **Summon pending** for 90 seconds and Summon next skips them (#9). A failed cast doesn't count. When they arrive within 30 yards, the summon is delivered; otherwise they're offered again after 90 seconds. The panel shows pending Customers with a countdown.

## 0.5.2 - 2026-11-28 (hotfix)

- Fixed: Customers in a subzone (e.g. Alexston Farmstead, Thoradin's Wall) didn't count as being in the Stop's zone (#18). Summon next skipped them, summons weren't counted as delivered, and Customers weren't thanked at the Final Stop. Zones now come from the world map; the raid list's text is only the fallback.
- Changed: removing Customers needs a click. Forever blocks addons from kicking raid members by themselves. Customers who reached the Final Stop or are below the Minimum level go on a Remove list, and the Advertiser's new **Remove (N)** button (keybind "Remove finished / too-low Customers") runs `/uninvite` for all of them.

## 0.5.1 - 2026-11-28 (hotfix)

- Changed the Final Stop raid warning on Log off. It no longer says "that was the last summon", and it says the next team starts summoning the next group: "{stop} team is logging off. Thanks for using our summoning service, and good luck with the last step! The {next} team logs in now to start summoning the next group."
- A saved text that still holds the old default is updated on load. Texts you edited yourself are kept.

## 0.5.0 - 2026-11-28 (beta)

- New **Log off** button for Summoners and Helpers (#11). For Summoners, it sends a raid warning that this team is logging off and names the next one, then runs `/camp`.
  - Greyed out while Customers can still be summoned; Shift+click forces it.
  - At Westfall it stays hidden until everyone summoned has paid, and the addon says who hasn't.
  - The Final Stop has its own raid warning text. Both texts are account-wide settings for Summoners.
  - Helpers get a plain `/camp` button without a raid warning.
- When nobody is left to summon, Summon next says "Everyone has been summoned to <Stop>".

## 0.4.0 - 2026-11-28 (beta)

- A character without a role gets one guessed on login and `/reload`, from its class, level and zone (#5). In a Stop's zone, a warlock of level 20+ becomes the Summoner and anyone else a Helper, at that Stop. In Stormwind City or Ironforge, or at level 60, the character becomes the Advertiser.
- New **Update role** button on the panel (and `/sl role`): guesses again and overwrites the role and Stop. Without a possible guess, it keeps the current role.

## 0.3.0 - 2026-11-28 (beta)

- The panel opens by itself when you log in or `/reload` while the Shift is on, and when you start a Shift. In combat, it opens once combat ends (#4).
- Fixed: the Summoner panel raised a Lua error when opened before the first roster update.

## 0.2.0 - 2026-11-28 (beta)

- Every setting is now shared by all characters on the WoW account, including the Advertiser's name. Only role and Stop are saved per character (#6).
- An Advertiser name saved per character by 0.1.x is moved to the account settings on first load.

## 0.1.1 - 2026-11-28 (hotfix)

- Fixed: Customers who paid the Minimum payment weren't moved to groups 3-4 (#2). In WoW: Forever, characters have a first and last name and there are no realms. The addon built names as `First-Last`, while the raid roster says `First Last`. It now uses the roster's form everywhere: for your own character, the trade partner and the summon target.
- Ledger rows from 0.1.0 still hold the old `First-Last` names.

## 0.1.0 - 2026-11-26 (beta)

First playable version.

- Advertiser: answers requests (any whisper or keywords only), auto-invites, converts the party to a raid, keeps a Waitlist with an "Invite next" button, checks the Minimum level after joining, invites Staff who report for duty and places them in groups 5-8, promotes Summoners to assistant.
- Raid layout: Waiting groups 1-2, Paid groups 3-4, Staff groups 5-8.
- Payments: trades to the Advertiser or the Westfall Summoner that reach the Minimum payment move the Customer to groups 3-4. The Customer is whispered what was received, or how much is still missing.
- Westfall: free summon for groups 1-4, a pay reminder and one raid warning per Batch for unpaid Customers.
- Summoner: one-click "Summon next" button with a key binding, the summon order per Stop, a whisper per Stop, delivered summons (within 30 yards, sticky), summons left (Soul Shards).
- Final Stop: the Advertiser thanks and removes Customers.
- Account-wide gold ledger during Shifts, with `/sl ledger` and a CSV export.
- Settings page that only shows the settings of the character's role.
