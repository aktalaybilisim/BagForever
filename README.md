<p align="center"><img src="media/BagForever_logo-400.png" alt="Bag Forever" width="220"></p>

# Bag Forever

Version 0.5.5 · WoW Forever (1.60.1) & Classic Era (1.15.9) · [Türkçe README](README.tr.md)

**All your bags in one window, and every item on every character one search away.**

Bag Forever puts your bags in one window and your bank in another, and remembers what each of your characters carries: bags, bank, equipped gear, mail and gold. Hover an item to see who has it, search for it on all your characters at once, or open your bank and your alts' bags from anywhere.

<p align="center"><img src="media/shot_bags.png" alt="The Bag Forever bag window"></p>

## Features

### Bags and bank
- **One bag window:** all your bags in one grid, with quality borders, quest items marked, subtle golden glow on newly acquired items, `BoE` / `BoU` badges on unbound gear, and a smart search box.
- **Smart search filters:** search by item name, `#ID`, or tags in English & Turkish (`boe`, `bound`, `new`, `quest`, `oldquest`, `donequest`, `junk`, `green`, `blue`, `epic`, `equip`, `reagent`, `>50s`, `!junk`) in bags, bank, and Search All Characters.
- **Completed & stale quest item cleanup:** 3-layer detection (WoW Quest Log API + optional `QuestieDB` / `Questie` support + active objective scan) marks leftover quest items from completed or abandoned quests with a red/orange `×` and tooltip quest name, while protecting quest rewards, permanent dungeon tools/keys (*Goblin Transponder*, *Scepter of Celebras*, etc.), repeatable quests, unread quest starters (`!`), and anything a quest in your log might still need (in doubt an item is not marked). Open the safe **Stale Quest Items** cleanup window from the contextual **`Quest (N)`** button or `/bagf questclean` (every deletion asks for an explicit Blizzard-style confirmation popup, plus a **Keep** ignore list).
- **Color-coded profession & specialty bags:** Herb, Mining, Skinning / Leatherworking (including WoW Forever's Apprentice gathering satchels), Soul, Enchanting, Engineering, Gem, Inscription, Fishing, Cooking, Quiver, Ammo, Reagent, and Keyring bags each get distinct slot tints, colored dividers, and separate free-slot badges in the footer so profession space is never mistaken for normal bag space.
- **Bag bar:** shows each bag's free slots. Click a bag to see only its slots; drag it or Shift + right-click it to swap or take it off. The Keyring opens from the bar too.
- **Bank anywhere:** at the banker the bank window is live; anywhere else it shows what was there on your last visit. Buy a new bank bag slot from the window. Hold Shift when you open the banker to get Blizzard's own bank window instead.
- **Opens with** the vendor, the bank and the mailbox, closes with Esc.
- **Minimap button:** left click opens the bags, right click the search over all characters, Shift + right click the bank. Drag it round the minimap to move it. Shift + left click hides it; `/bagf minimap` or the box in the settings brings it back.

<p align="center"><img src="media/shot_bag_bar.png" alt="Hovering a bag in the bag bar shows its free slots and lights up its items" width="52%"> <img src="media/shot_keyring.png" alt="The Keyring under the bags" width="43%"></p>

<p align="center"><img src="media/shot_bank_offline.png" alt="The saved bank next to the bags, away from the banker"></p>

### All your characters
- **Settings of their own:** every character has its own settings, window places and reserved slots. Only the language is shared.
- **Remembered for every character:** bags, bank, equipped gear, mail in your inbox (with expiry timers and attached gold), mail you sent to your alts, and gold. Open any alt's bags, bank or mailbox with the Characters and Mail buttons.
- **Mailbox viewer & live countdowns:** click the envelope button or type `/bagf mail` to inspect one character's or all characters' cached mailboxes, sorted soonest expiring first. Tooltips, search and chat show how many days remain and whether expired mail returns to the sender or is deleted; a red alert dot and login notice warn when mail expires within 3 days.
- **Counts in tooltips:** hover an item in your bags, a quest, a trade skill or a chat link to see how many each character has, where (including remaining mail days), and the total. Counts can be limited to this realm or to your faction.
- **Search All Characters:** type an item name or ID and see every match with its count on each character. Click a row to open it on that character, Shift + click to link it in chat.
- **Gold:** hover your gold to see every character's gold (plus uncollected gold waiting in mail) and the total.

<p align="center"><img src="media/shot_bank_tooltip.png" alt="A tooltip showing how many of an item each character has, in bags and bank"></p>

<p align="center"><img src="media/shot_search.png" alt="Search All Characters window" width="47%"> <img src="media/shot_characters.png" alt="The Characters button lists every saved character with its gold" width="49%"></p>

<p align="center"><img src="media/shot_mailbox.png" alt="Offline mailbox viewer with live expiry timers" width="52%"></p>

### Sort, junk and loot
- **Sort:** one click sorts by item type and fills up part stacks, with gray junk at the bottom. You can still drag items where you want them. Right-click the sort button to turn the visual sort on or off.
- **Reserved slots:** hold Alt and click a slot to reserve it. Items in reserved slots can't be sold, disenchanted or put in the bank from the bag window; you get a warning instead. The padlock button turns the protection on (closed padlock) and off (open padlock), pointing at it lights up the reserved slots, and Settings choose what it blocks. Good for a fishing pole, trinkets and spare gear: what you wear from a reserved slot trades places with what you had on, and an off-hand that a two-hander takes off is protected too. Drag an item to another slot, or let the game's own bag sort move it, and its padlock goes with it.
- **Sell junk & auto-repair:** optionally sell all gray items and/or repair gear automatically when you open a vendor (both off until you turn them on).
- **Del Junk:** deletes your cheapest gray item below the price limit (0c to 10s, or any value with `/bagf price`), one item per click.
- **Smart Loot** (off until you turn it on): gray items worth less than the price limit stay in the corpse when you loot. Hold Shift to loot everything. The loot window can close by itself afterwards.

Bag Forever sells and deletes only gray items, never quest items, and only when you ask.

<p align="center"><img src="media/shot_sort.png" alt="The sort button and what its clicks do" width="52%"> <img src="media/shot_settings.png" alt="Bag Forever settings" width="43%"></p>

## Commands

| Command | Turkish alias | Action |
|---|---|---|
| `/bagf` | | Toggle the bags |
| `/bagf bank` | `banka` | Toggle the bank (live at a banker, saved copy elsewhere) |
| `/bagf mail [all]` | `posta` | Open the offline mailbox viewer with live expiry timers |
| `/bagf search [name]` | `ara` | Open Search All Characters |
| `/bagf <item name>` | | Print the counts on all characters in chat |
| `/bagf gold` | `altin` | Print every character's gold |
| `/bagf sort` | `duzenle` | Sort the bags (`/bagf sort bank` for the bank) |
| `/bagf reserve on\|off` | `rezerv` | Turn the reserved slot protection on or off |
| `/bagf deljunk` | `copsil` | Delete the cheapest gray item below the price limit |
| `/bagf questclean` | `gorevtemizle` | Open the Stale / Completed Quest Item Cleanup window |
| `/bagf price 1s` | `fiyat` | Set the price limit for Del Junk and Smart Loot |
| `/bagf loot on\|off` | | Turn Smart Loot on or off |
| `/bagf repair on\|off` | `onar` | Turn auto-repair at vendors on or off |
| `/bagf minimap [on\|off]` | `ac\|kapat` | Hide or show the minimap button |
| `/bagf settings` | `ayar` | Open the settings |
| `/bagf cols 6-16` | `sutun` | Set the number of bag columns |
| `/bagf lang tr\|en` | `dil` | Switch the interface language |
| `/bagf reset` | | Reset the window positions |
| `/bagf log` | | Show the last errors |
| `/bagf help` | `yardim` | List the commands |

`/bagforever` works the same as `/bagf`. Key bindings for bags, bank, mailbox, search, sort and Del Junk are in Esc > Key Bindings > Bag Forever.

## Installation

1. Download `BagForever-0.5.5.zip` from the [releases](https://github.com/aktalaybilisim/BagForever/releases) (or install it from [CurseForge](https://www.curseforge.com/wow/addons/bag-forever)).
2. Extract the `BagForever` folder into your client's `Interface\AddOns\` folder:
   - WoW Forever: `...\World of Warcraft\_forever_\Interface\AddOns\BagForever`
   - WoW Classic Era: `...\World of Warcraft\_classic_era_\Interface\AddOns\BagForever`
3. Start the game. Log in once on each character and visit the bank and a mailbox, so Bag Forever knows what they have.

## Development

```powershell
cd tools\test
npm install   # first time only
npm test
npm run globals

# Build the release zip (.release\BagForever-0.5.5.zip)
powershell -NoProfile -File tools\package.ps1
```

## License

MIT, see [LICENSE](LICENSE).
