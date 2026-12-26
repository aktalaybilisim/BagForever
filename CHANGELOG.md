# Changelog

## 0.5.6

- **The Keyring is on the bag bar before your first key too:** its button was missing on a character without a key, although the game shows its own keyring there. From such a character the keyrings of your other characters could not be opened either. An empty Keyring says so in its tooltip.

## 0.5.5

- **A padlock goes with its item when you move it by hand:** drag a reserved item to another slot or another bag and the padlock moves along; the slot it left is a plain slot again. Before, only the game's own bag sort took it along, and an item you moved yourself lost its protection.
  - Two items that trade places keep their own padlocks, a reserved stack put into another stack protects that one, and an item dragged into an empty reserved slot leaves both slots reserved.
  - The slot stays reserved when the item leaves your bags: gear you wear from it still trades places with what you had on, and a used up item leaves its slot for the next one.

## 0.5.4

- **Every character has its own settings:** the boxes and numbers in the settings, the window places, the minimap button and the quest items you chose to keep are saved with the character. Before, one set was shared, so a change on one character changed all of them. Each character starts with the settings you have now. The language is still the same for all.
- **Padlocks stay with their items when the bags are sorted:** a reserved slot now remembers its item. When the game's own bag sort moves the items, which other addons can start too, the padlocks go with them; before, they stayed on the old slots and protected whatever landed there. This also works when the bags were sorted while Bag Forever was off. Moving an item by hand still leaves the slot reserved, and gear you wear from a reserved slot still trades places with what you had on.
  - Padlocks that ended up on the wrong items before this version have to be moved once, with Alt + click.
- **The bags make their sound:** opening and closing them plays the game's own bag sound. The game plays it for its own bag windows, which Bag Forever keeps hidden, so until now its window was silent.
- `/bagf log` says what started the game's bag sort.

## 0.5.3

- **Buying a bank slot works on WoW Forever:** "Buy Slot" and the locked slots in the bank's bag bar ended in "BagForever has been blocked from an action only available to the Blizzard UI", because Forever takes a bank tab purchase only from its own code. A click now opens the game's own purchase popup, and the bank shows the new slot after Yes. Classic Era is unchanged.

## 0.5.2

- **Leftover quest items are found again when you use Questie:** since 0.5.1 one delivery quest in your log (a quest without an objective line) was enough to keep every leftover out of the quest item cleanup. Questie knows those quests, but it names an item's quests almost only on the quests' side, where Bag Forever did not look. Now it reads what each quest asks for, uses and hands out, once per session, a few milliseconds in each frame and not in combat. So an item is matched to its quest by ID: it is listed when that quest is finished or not in your log, with the quest's name, and kept when a quest in your log, or the next one of its chain, needs it.
  - Keys and usable items that belong to one quest are listed too once that quest is finished or dropped. Rare items whose quest is still to be done are left alone.
- The cleanup window no longer says "Bags clean" while it is not certain about an item: it says how many there are and why. Without Questie, a delivery quest in your log still makes it uncertain about items it cannot match.
- **Reserved slots and quest items:** an item in a reserved slot gets no red or orange cross, no tooltip warning and is not found by `oldquest`, besides staying out of the cleanup list.

## 0.5.1

- **The minimap button can be hidden:** Shift + left click on it hides it, and a chat line says how to bring it back. The new box "Show the minimap button" in the settings and `/bagf minimap` (`on` / `off`) hide and show it too.
- **The bank moved to Shift + right click** on the minimap button; before, Shift with either button opened it. Left click (bags) and right click (search) are unchanged.
- The minimap button's tooltip now names every click, how to hide it, and that it can be dragged.
- On a new install the minimap button starts a little further round (230 degrees instead of 225), clear of Navigator Forever's. A button you already have stays where it is.
- **Quest items you still need are no longer offered for deletion:** a quest that only wants something delivered has no objective line, so its letter or package was marked "not matched in active quests" and listed in the quest item cleanup. Now an item is not marked while a quest in your log might need it: one without objectives or a text the addon can read, one under a collapsed header, or one whose objectives or text name the item. This also holds for items of a finished quest, and for an item whose name the game has not loaded yet. So fewer leftovers are listed while you have such a quest.
- **Search tags and the BoE badge work on WoW Forever:** item type, class, price and bind type were read with a function that client does not have, so `equip`, `weapon`, `armor`, `consumable`, `reagent`, `recipe` and prices such as `>50s` found nothing. Items saved before are completed as you use them.
- **Bags opened in combat take clicks again** after you looked at another character; before, most slots stayed dead until you reopened the window after the fight.
- A window you are dragging when a fight starts no longer sticks to the mouse.
- With separate bags on WoW Forever, the second click on the backpack button, or its key, closes the bags instead of opening them again.
- **Less work while the window is open:** a change reads each slot once and leaves the slot buttons where they are. Before, every button was hidden and placed again, which could close an open stack-split box.
- The saved file no longer only grows: at login, records of items that none of your saved characters has any more are removed. Characters and what they own are not touched.
- "Auto-open bags at vendor" can really be turned off. Bags you opened yourself then also stay open when you leave the merchant.
- Smart Loot gives the game its auto loot setting back when you log out, so it is not left off after you disable or remove the addon. On Classic Era this is now remembered for each character. If you already used Smart Loot there, turn it off and on once on the character whose auto loot was on.
- Asking to delete a second quest item while the first question is still open deletes the second item; before, nothing happened.
- The settings list all saved characters, not only five (arrows or mouse wheel), and "Del" asks before it removes one.

## 0.5.0

- **Reserved slots:** hold Alt and click a bag slot to reserve it; it gets a small padlock. An item in a reserved slot can't be sold (merchant or auction house), disenchanted or put in the bank from the bag window: the click does nothing and a red message says why. You can still enchant and repair it, and away from merchants, the auction house and the bank the slot works as usual.
  - The new padlock button on the bag window turns the protection on and off and keeps your marked slots. It shows a closed padlock on green while protection is on and an open one on red while it is off, and so do the marked slots. Point at the button and the reserved slots light up. Settings choose which of the three are blocked. `/bagf reserve on|off` (`/bagf rezerv`) does the same as the button.
  - Gear you wear from a reserved slot trades places with what you had on, so that stays protected. When a fishing pole, a staff or another two-hander takes your off-hand off as well, the slot the off-hand lands in is reserved by itself, follows the off-hand if you move it, and is free again once you wear it.
  - Auto-sell junk, Del Junk and the quest item cleanup skip reserved slots, and Blizzard's own "sell all junk" button is blocked while a reserved slot holds a gray item.
  - Reserved slots are saved per character and stay at the front when you sort.
- **Sort fills part stacks completely:** one click now leaves at most one part stack of each item. Before, it stopped early while the server still held slots locked after a move (7 + 16 + 7 ended as 20 + 3 + 7), and after 20 moves. Part stacks in a profession or reagent bag are filled first, and the same item in a normal bag now joins them.

## 0.4.0

- **Completed & stale quest item detector (`QuestClean.lua`):** 3-layer detection identifies leftover quest items whose quests are already completed or no longer in your quest log:
  1. Native WoW API (`GetContainerItemQuestInfo` + `C_QuestLog.IsQuestFlaggedCompleted` / `IsOnQuest`).
  2. Optional zero-dependency `QuestieDB` / `Questie` integration (`GetLibQuestieDB(6)` / `QuestieLoader`) for `startQuest`, `relatedQuests`, `questRewards`, and repeatable/daily/weekly flags — also enhances unread quest-starter `!` detection when Blizzard omits `questID`.
  3. Native active Quest Log objective & special-item fallback when Questie is absent or for custom items.
- **6-layer protection for permanent tools & rewards:** quest reward items (`questRewards`), iconic permanent Classic/Forever utilities & keys (including *Goblin Transponder*, *Cenarion Beacon*, *Scepter of Celebras*, *Mallet of Zul'Farrak*, *Argent Dawn Commission*, *Aqual/Eternal Quintessence*, dungeon keys), usable (`Use:`) tools, utility keywords, Rare+ unknown items, and all Epic/Legendary quest items are never flagged as stale.
- **Visual markers, tooltips & search tags:** confirmed-completed quest items show a subtle red tint + corner `×`, unlogged/unmatched quest items show an orange `×` (kept on `ARTWORK` so they dim cleanly under Comprehend Scroll / Enchanting overlays), tooltips display the exact quest status and name, and bag search adds `oldquest` / `eskigorev` / `orphan` and `donequest` / `bitengorev` filter tags. Toggleable in Settings (`markStaleQuestItems`).
- **Safe Stale Quest Cleanup window (`/bagf questclean` / `/bagf gorevtemizle`):** a contextual **`Quest (N)`** button appears next to **Del Junk** whenever stale quest items are found (also accessible from Settings and Key Bindings). Every deletion opens a Blizzard-style confirmation popup displaying the item name, stack count, and quest status before executing hardware-safe deletion (`PickupContainerItem` + `DeleteCursorItem`, blocked in combat), and any item can be permanently protected via **Keep** (with **Reset Kept** in the footer). Auto-refreshes on `QUEST_LOG_UPDATE`, `QUEST_ACCEPTED`, `QUEST_TURNED_IN`, and `QUEST_REMOVED`.

## 0.3.2

- **Dynamic minimap button orbit (WoW Forever & square minimaps):** replaced the fixed 80px minimap radius with dynamic `LibDBIcon`-style ring positioning based on the live `Minimap` size (198px on WoW Forever vs 140px on Classic Era), plus `GetMinimapShape()` support for square/corner minimaps and an `OnSizeChanged` hook so the Bag Forever icon stays aligned on the outer minimap rim.
- **WoW Forever `C_Bank` slot purchase & Blizzard-style confirmation:** added `C_Bank` support (`FetchPurchasedBankTabData`, `FetchNextPurchasableBankTabData`, `PurchaseBankTab`, `BANK_TABS_CHANGED`) alongside Classic Era's `GetNumBankSlots` / `PurchaseSlot`. Unpurchased bank bag slots now display the exact gold price in tooltips and enable the bottom-right **Buy Slot** button. Clicking an unpurchased slot or **Buy Slot** always opens a native WoW confirmation popup showing the slot number and gold price (tinted red if short on gold), and validates gold upon clicking **Purchase** with Blizzard's native `UIErrorsFrame` warning + chat notice if funds are insufficient.
- **Crisp native `!` marker on unread quest-starting items:** replaced the small `AvailableQuestIcon` with Blizzard's full-slot dark-outlined `UI-Icon-QuestBang` (`!`) texture on the `ARTWORK` layer (keeping normal active quest items with soft yellow mist) so quest-starting scrolls stand out clearly while still dimming cleanly under Comprehend Scroll / Enchanting overlays.

## 0.3.1

- **`0c` junk price limit preset:** added a `0c` quick-select button next to `25c`–`10s` in Settings so fresh/low-level characters can loot every gray item (even 1c–5c drops) with one click while keeping Smart Loot auto-loot and 1s window auto-close active.
- **Stable Settings layout & sync:** fixed the width of the displayed junk limit value so buttons do not shift horizontally when toggling between `0c` and `10s`, and synced the Settings label when changed via `/bagf price`.

## 0.3.0

- **New-item highlight:** newly looted, bought, crafted, or received items get a subtle warm golden border glow and corner sparkle on the `ARTWORK` layer (dims cleanly under Blizzard targeting overlays). Dragging, swapping, or sorting existing items never falsely marks them as new; hovering a slot clears its glow and closing the bag window clears the rest. Toggleable in Settings (`highlightNewItems`, on by default).
- **Unbound BoE / BoU corner badge:** Uncommon+ unbound Bind-on-Equip (`BoE`) and Bind-on-Use (`BoU`) items display a compact corner tag so auctionable drops stand out at a glance, while soulbound copies hide the badge. Toggleable in Settings (`showBoEBadge`, on by default).
- **Smart search filters (English & Turkish):** bag, bank, and Search All Characters boxes now support filter tags (`boe`/`satilabilir`, `bound`/`bop`/`bagli`, `new`/`yeni`, `quest`/`gorev`, `junk`/`cop`/`gri`, `green`/`yesil`, `blue`/`rare`/`mavi`, `epic`/`mor`, `legendary`, `equip`/`ekipman`, `weapon`/`silah`, `armor`/`zirh`, `consumable`/`iksir`, `reagent`/`malzeme`, `recipe`/`tarif`), vendor-price comparisons (`>50s`, `>=1g`, `<50c`), and `!` exclusion (`equip !bound`, `!junk`), alongside normal item name and `#ID` search.
- **Turkish input glyph fix:** search boxes now normalize unsupported WoW font glyphs (`ş, ğ, ı, Ş, Ğ, İ`) as you type while preserving cursor position so search input never renders missing-glyph boxes (`▯`).
- **Optional auto-repair at vendors:** new Settings toggle and `/bagf repair on|off` (`/bagf onar`) command to repair gear automatically at repair merchants and print the cost in chat (off by default).
- **BankFrame taint hardening:** moved internal `BankFrame` override state out of Blizzard's `BankFrame` table into local addon variables.

## 0.2.1

- **Color-coded & separated profession bags:** every specialty bag type (Skinning / Leatherworking including WoW Forever's `Apprentice's Skinning Satchel`, Herb, Mining, Soul, Enchanting, Engineering, Gem, Inscription, Tackle Box / Fishing, Cooking, Quiver, Ammo Pouch, Reagent Bag, and Keyring) now renders with a distinct WoW-native slot tint, colored border rim, and its own separated section with a matching divider in both bags and bank.
- **Fallback for custom profession bags:** any non-zero bag family bitmask now falls back to bag-name matching and a warm amber-bronze default tone so specialty slots never blend in with normal black empty slots.
- **Separate normal vs. specialty free slot counts:** the footer now shows normal bag free space separately (highlighting `0` in red when normal bags are full) with color-coded `+N` badges for profession and reagent bag space and a full breakdown tooltip on hover.
- **Offline bag names & types:** bag bar tooltips now show the saved bag name even when inspecting offline characters, along with the bag's color-coded profession type.

## 0.2.0

- **Mailbox viewer & live expiry countdowns:** open any character's saved mailbox (or all characters at once, soonest expiring first) from the envelope button on the bag/bank toolbar, `/bagf mail` (`/bagf posta`), or a key binding.
- **Days left everywhere:** tooltips, Search All Characters, `/bagf <item>` chat lookups and the character menu show the live remaining time for mailed items and whether expired mail returns to the sender or is deleted.
- **Expiring mail alerts & mail gold:** a red dot on the mailbox button and a login chat notice warn when any character has mail expiring within 3 days; gold waiting in mail shows next to each character's gold.
- **Expired & COD mail accuracy:** mail past its expiry is excluded from item counts, gold totals and alerts; COD mail sent to an alt counts down from 3 days instead of 30.
- **Quest item highlight fix:** moved the soft yellow quest mist onto the `ARTWORK` layer with a neutral slot rim so Blizzard's item-targeting overlay (Comprehend Scroll, Enchanting, Disenchant) dims quest items cleanly without bleed-through.

## 0.1.0

- First release, for WoW Forever (1.60.1) and Classic Era (1.15.9) in one TOC.
- **One bag window** for all your bags, with quality borders, quest items marked, a search box and a bag bar (free slots per bag, click to filter, drag or Shift + right-click to swap or remove a bag, Keyring on the bar).
- **Bank window**, live at a banker and a saved read-only copy everywhere else, with a Buy Slot button for new bank bag slots. Hold Shift at the banker for Blizzard's own bank window.
- **Account-wide memory** of every character's bags, bank, equipped gear, inbox mail, mail sent to your alts, and gold. WoW Forever's first name + surname and rulesets (PvE, PvP, Hardcore, RP) are kept apart.
- **Characters button** to open any alt's bags or bank.
- **Counts in tooltips** for items in bags, quests, trade skills and chat links, optionally limited to this realm or your faction, and a gold tooltip with every character's gold.
- **Search All Characters** window (`/bagf search`) and chat lookup (`/bagf <item>`).
- **Sort** by item type with part stacks merged and gray junk at the bottom; visual sort (no item moves) on by default, physical sort with `/bagf sort native`.
- **Junk:** optional auto-sell of gray items at vendors, and a Del Junk button that deletes the cheapest gray item below a price limit (25c to 10s, or `/bagf price`).
- **Smart Loot** (off by default): leaves gray items below the price limit in the corpse; Shift loots everything; the loot window can close by itself afterwards.
- Bags open with the vendor, the bank and the mailbox; key bindings for bags, bank, search, sort and Del Junk; minimap button.
- English and Turkish interface (`/bagf lang en|tr`). The slash command is `/bagf` (also `/bagforever`), so it does not clash with other addons that use `/bf`.
