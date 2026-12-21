# ForeverFarm

## v1.1.0 prerequisite quest chains + navigate to next quest
- Quests and Reps quest entries no longer say "Chain: finish
  quest #### first". Each uncompleted quest gets a prominent
  **Navigate to next quest: <name>** button (or "Navigate to:
  <quest>" when the chain is already clear) that arms map pins +
  navigation arrow + travel plan (hearth/boat/gryphon legs) to
  the FIRST uncompleted prerequisite step's pickup.
- **Prerequisite chain (N steps)** toggle expands the full
  ordered chain: numbered steps with quest level, pickup NPC /
  zone / coords, turn-in NPC, gold (Quests) or rep (Reps) value,
  a Pins button per located step, completed steps checked off,
  "complete ONE of" alternative groups (class/faction variants
  filtered to your character), chain total incl. the target, and
  the target quest last, highlighted.
- **Auto-advance:** while chain navigation is armed, turning in
  the navigated quest re-arms pins/nav to the following step and
  announces it in chat ("Quest complete - next: ..."). Finishing
  the target announces chain complete and clears nav. The world
  map does not pop open on auto-advance. `/ffarm clear` (or Clear
  map) stops auto-advance.
- Chain data: QuestieDB Forever preQuestGroup/preQuestSingle +
  CMaNGOS classic-db quest_template PrevQuestId/ExclusiveGroup
  (tools/gen-quest-chains.py -> ForeverFarmQuestChains.lua).
  Coverage: 440 of 795 dungeon+rep target quests have prereq
  chains (177/320 dungeon, 280/524 rep; the rest have no
  prerequisites). 1,077 quest infos bundled. Gold/XP/rep values
  are classic baseline; Forever may retune. Item-started steps
  (e.g. General Drakkisath's Command) show the item as pickup
  with no map pin.
- Retest: replace folder, `/reload` (chat says v1.1.0),
  `/ffarm quests`, expand Upper Blackrock Spire, click
  "Navigate to next quest" on Egg Collection, open its
  Prerequisite chain, turn in the navigated quest and watch nav
  auto-advance. Same in Reps > Darnassus quest list.

## v1.0.0 typography & visual polish
- One type system across panel/HUD: Friz Quadrata headers/body
  (GameFontNormalLarge/GameFontHighlight templates) with soft drop
  shadows, Arial Narrow for right-aligned numeric columns
  (g/hr, prices, rep/XP values), gold/parchment/muted hierarchy.
- Section headers: uppercase gold on a bordered band with a gold
  tick; table rows get hairline dividers and warmer zebra bands;
  positive stack adds are green, totals/g-per-hr stay gold.
- Item icons (GetItemIconByID/GetItemIcon) and real item quality
  colors on farm drops, node yields, skinning leather, profession
  materials/output/schematic where the item ID is known.
- Rows: hover lift, expanded row gets gold border + left accent
  bar. Tabs: active tab is gold with a gold underline accent and
  locked highlight (brackets removed). Panel: richer dark-stone
  backdrop, header band and gold hairlines. Action buttons
  (Start Farm/Macro/Pins/Route/Clear map/Show all/...) get small
  icons and gold hover text.
- No layout or function changes.
- Retest: replace folder, `/reload` (chat says v1.0.0), expand a
  farm (Drops icons/quality), hover rows, switch tabs.

## v0.9.9 Darnassus runecloth from current rep
- Reps > Darnassus Summary now shows ONE cloth figure based on
  current reputation only: "Runecloth to Exalted: N stacks
  (~X at current price)", where N = ceil(rep to Exalted / 50).
  Quest rep left stays as its own separate line and no longer
  reduces the cloth figure.
- The Additional Runecloth turn-in row total uses the same
  current-rep stack count.
- Retest: replace folder, `/reload` (chat says v0.9.9), expand
  Reps > Darnassus.

## v0.9.8 Get recipes: farm / quest / vendor / reputation sources
- Profs > **Get recipes** (was Buy recipes) no longer depends on
  AH schematic prices: unlearned recipes show how to acquire them
  - **AH schematic** (active-scan price + payback crafts),
  **Vendor** (NPC, zone, vendor price), **Reputation** (faction +
  standing needed vs your current standing, met/not met),
  **Quest** (quest + giver), **Drop farm** (mob, zone, drop %,
  level), **Trainer** (NPC, zone, train cost).
- **Source** dropdown filters All / AH schematic / Vendor /
  Reputation / Quest / Drop farm / Trainer. Ranking inside a
  source is still profit x frequency; recipes with unknown profit
  (no AH scan yet) still list below priced ones instead of the
  list coming up empty. Known recipes stay excluded (v0.9.7 sync).
- Expanded rows have a **How to get it** section with a Pins
  button per located source (vendor/mob/quest giver/trainer).
- Source data: QuestieDB Forever + CMaNGOS classic-db
  (item_template/npc_vendor/creature_loot/quest/npc_trainer).
  Coverage: 1,019 of 2,263 catalog recipes have a bundled source
  (trainer 359, drop 327, vendor 196, reputation 99, quest 73;
  AH schematic item known for 747). Vendor prices and drop
  chances are classic baseline - Forever may retune. Recipes with
  no bundled source and no schematic item do not list.
- Retest: replace folder, `/reload` (chat says v0.9.8),
  `/ffarm profs get`, try Source = Reputation and Drop farm,
  expand a row, click a Pins button.

## v0.9.7 Profs buy-recipes fix
- Buy recipes now lists UNKNOWN recipes only. Known recipes sync
  when you open each profession window (Mining smelts included):
  recipe IDs, names, and product item IDs are captured per
  profession into SavedVariables and matched by ID, product, and
  normalized name, so a known smelt is never recommended again.
- If no profession has synced yet, Profs shows a banner: open
  each profession window once to sync known recipes.
- Ranking uses the active Auctionator/AHledger scan (product sell
  price x frequency/listed qty). Every row shows the recipe
  price from the active scan plus payback crafts; recipes with
  no priced schematic are labeled "recipe price unknown
  (trainer/vendor/drop)" and rank below priced ones.
- Retest: replace folder, `/reload` (chat says v0.9.7), open
  Mining + Engineering windows once, then Profs > Buy recipes -
  Smelt Thorium should be gone.

## v0.9.6 runecloth cost estimate
- Reps > Darnassus Summary prices the remaining runecloth
  ("N stacks (~X at current price)") from the active Auctionator /
  AHledger scan source; no scan price shows "scan AH for cost"
  rather than a bundled estimate.
- The Additional Runecloth turn-in row shows cost per stack and
  the total for the stacks still needed after quests.
- Retest: replace folder, `/reload` (chat says v0.9.6), expand
  Reps > Darnassus.

## v0.9.5 expanded-row collapse fix
- Clicking an expanded row's header now collapses it on every tab
  (Farms/Quests/Reps/Profs); clicking another row switches, clicking
  the same row again re-expands. Header sits above detail frames and
  the toggle reads current state at click time.
- Retest: replace folder, `/reload` (chat says v0.9.5), expand a row,
  click its header to collapse.

A ranked farming companion addon for **WoW Forever**. Instead of telling you the
single "best" farm in the abstract, ForeverFarm ranks farms for *your*
character: your class, your professions, your location, your available session
length, and today's auction-house prices.

Free, open, and built only on Blizzard's official addon API. No automation:
every protected action requires your own click or keypress.

<!-- Screenshots: add panel / route map / navigation arrow screenshots here,
     e.g. ![Farm panel](docs/panel.png) -->

## Features

- **Ranked farm list, discovery-first** — expandable rows (rank, name, zone,
  gold/hour); click a row for the full drop table with chance, price, and
  demand, plus Start Farm / Macro / Pins / Spawn map.
- **Total-value stacking** — a farm's number is mob drops + cloth/vendor +
  skinning (if you know it) + nearby gathering nodes, with the breakdown shown
  per row. A mediocre mob next to thorium veins can beat the headline farm.
- **All 9 classes** — class-specific dungeon/solo farms (rogue pickpocket
  loops, mage AoE, hunter tribute, paladin undead AoE, …), tagged with
  requirements and checked against your scanned character. Other classes'
  farms are hidden by default.
- **Gathering routes for every zone** — Mining and Herbalism routes computed
  from node spawn data: full-map, terrain-followable loops paced to node
  respawn, drawn on the world map as a line with numbered waypoints.
- **Navigation arrow + travel planner** — Zygor/RestedXP-style arrow with
  distance and ETA; the planner knows your hearthstone bind/cooldown, flight
  points, boats, and tram, and recommends the fastest way to the farm.
- **Session-length ranking** — 15/30/60/120-minute selector; ranking is
  effective gold/hour *after* travel, so a distant farm correctly loses when
  you only have half an hour. Includes a **Rotation** view: three varied
  farms within ~15% of top value, so sessions don't get boring.
- **Session HUD** — timer, kills, average kill time, gold looted, loot value
  split vendor vs auction house, and actual vs projected gold/hour.
- **Character auto-read** — class, professions, known recipes, stats, gear,
  gold, and reputations read in-game via official APIs and saved for export.
- **Map pins** — small Questie-style dots; preview any farm's zone from
  anywhere to decide where to fly. One-click **Clear map**.

## Trimmed Reps summary (v0.9.4)
Expanded faction rows open with a short summary (standing, rep to
Exalted, quest rep left; Darnassus adds runecloth stacks after
quests + cloth turn-in NPC). Rewards/notes, quest-rep-by-zone,
path variants, and mount/riding pricing removed; mob farms,
quests, and turn-ins remain below.

## Readability + resizable window (v0.9.3)
Expanded rows use section headers, bullets, and right-aligned table
values instead of a wall of text; long quest/drop/material lists show
the top 10 with **Show all**. Drag the panel's bottom-right corner to
resize (persisted; `/ffarm size reset` restores 560x560,
`/ffarm size 700x650` sets a size). The session HUD scales the same way.

## Load fix (v0.9.2)
Unknown-event registrations (e.g. legacy `TRADE_SKILL_UPDATE` on the
modern client) can no longer kill the addon: every `RegisterEvent`
is pcall-guarded and old + modern event names are registered side
by side.

## Load fix (v0.9.1)
`ForeverFarmCore.lua` loads first and registers `/ffarm` + the
draggable minimap button before any data file, so entry points work
even if a later file errors (with a chat diagnostic).
`/ffarm minimap show|hide|reset`; right-click button = Settings.

## Panel (v0.9.0)

One window, five tabs: **Farms | Quests | Reps | Profs | Settings**.
Filters are dropdown lists (farm type, session length, sorts,
frequency, profession, price source with dataset ages); checkboxes
are only on/off toggles. The panel remembers your last tab;
`/ffarm farms|quests|reps|profs|settings` opens a specific tab.

## Prices: Auctionator / AHledger

ForeverFarm does not scan the auction house itself and never touches the
network (addons can't). It reprices from data you already collect:

1. Install [Auctionator](https://www.curseforge.com/wow/addons/auctionator)
   and/or AHledger.
2. Run a scan at the auction house like you normally do.
3. Close the AH window — ForeverFarm detects it and reprices everything
   automatically. No `/reload` needed.

The Settings tab **Prices** dropdown (**Auto / Auctionator / AHledger**,
plus **Refresh prices**) shows each dataset's age; **Auto** uses whichever addon scanned most recently.
Before your first scan, bundled estimates are used and labeled as such.
Farm values, routes, skinning, and HUD loot values all recompute from
current prices, so the ranking re-sorts with the market.

## Professions (v0.7.0)

- **Craft with my mats:** known recipes craftable from bags + cached
  bank, recursive base materials (ore/stone -> bars/powder -> ammo),
  craft value vs selling mats raw, demand-cap and saturation warnings.
- **Get recipes:** unlearned recipes ranked by profit/craft scaled by
  frequency (units listed in latest AHledger scan — supply proxy, not
  sales), frequency filter, schematic price + payback crafts.
- Prices from Auctionator/AHledger scan (Auto = most recent).

## Dungeon quest tracker (v0.6.0)
**Quests** tab / `/ffarm quests`: all dungeons with uncompleted
quests for your faction/class, sorted by XP still available at your
level (Forever scaling; gold shown at 60), expandable quest list
with pickups and chain prerequisites, entrance pins + nav arrow.

## Install

1. Download the latest release zip (or clone this repo) and copy the
   **ForeverFarm** folder into your WoW Forever AddOns folder:
   `World of Warcraft\_classic_\Interface\AddOns\ForeverFarm\`
   (the folder containing your other addons; the path segment may differ).
   Final check: `...\Interface\AddOns\ForeverFarm\ForeverFarm.toc` exists —
   not nested twice.
2. Fully restart the game the first time.
3. At character select → **AddOns** → enable **ForeverFarm** (tick
   "Load out of date AddOns" if the client flags the interface version).
4. Log in and type `/ffarm` (or click the minimap button).

See `ForeverFarm/INSTALL.md` for the full test checklist and slash commands
(`/ffarm prices`, `/ffarm pins debug`, `/ffarm nav`, …).

## ToS-safe design

ForeverFarm is designed to stay inside Blizzard's
[UI Add-On Development Policy](https://us.forums.blizzard.com/en/wow/t/ui-add-on-development-policy/24534)
and the WoW EULA:

- **Official Lua API only** — no memory reading, packet inspection, DLLs,
  injection, or external programs interacting with the game.
- **No automation** — one hardware event, one protected action. The target
  button is a secure button you press; macros are created out of combat;
  nothing casts, moves, loots, vendors, mails, or posts auctions for you.
- **No secret-value workarounds** — where Forever restricts combat data,
  the addon skips it (`issecretvalue` guards); it does not register for
  combat-log events. Kill times come from `PARTY_KILL` and, optionally, the
  sanctioned `WoWCombatLog.txt` file parsed outside the game.
- **No network access from the addon** (impossible in the sandbox anyway) —
  data leaves only via SavedVariables files you choose to upload.
- **Prices read from other addons' public data** — no aggressive AH scanning
  of our own, no auto-buy/bid/cancel/post.
- **Free, visible, unobfuscated code; no ads, donations, or premium gates.**

No addon can be *guaranteed* against future policy changes, but ForeverFarm
sits in the same established category as Questie, GatherMate, and
Auctionator: display, bookkeeping, and guidance — you still play the game.

## Credits & data sources

- **AHledger** — auction-house price data and market methodology; bundled
  price snapshot credited to AHledger (Normal Alliance US).
- **QuestieDB** (Questie project) — bundled mob/node spawn data derived from
  QuestieDB Forever, used under the GNU General Public License v3.0. See
  [Questie/QuestieDB](https://github.com/Questie/QuestieDB).
- **Auctionator** — price API integration.
- Drop chances and class-farm gold/hour figures are modeled estimates
  (labeled in-game) and will be calibrated against measured session data.

## License

Addon code: MIT (see `LICENSE`). Bundled spawn data derived from QuestieDB
remains under GPL-3.0 as noted above; price snapshots are credited to
AHledger. World of Warcraft and WoW Forever are trademarks of their
respective owners; this is an unofficial fan-made addon, not affiliated
with or endorsed by Blizzard Entertainment.

## Reputation guide (v0.8.0)
**Reps** panel tab (or `/ffarm reps`): 24 factions with current
standing/progress, sorted closest-to-next-standing (Darnassus pinned
first). Expand a faction for a short summary (standing, rep to
Exalted, quest rep left; Darnassus adds runecloth stacks to
Exalted from current rep + cloth turn-in NPC), then best mob farms (rep/kill,
standing cap, ~rep/hr, optional Gold+Rep stack), quests left with
+rep prominent (quest sort: Rep descending / Level / Zone — same
setting sorts the dungeon quest tracker by XP/level), and
repeatable turn-ins with cost per 100 rep at current AH prices.
Farm pins / Hub pins + nav.
Rep values are classic-db baseline (QuestieDB Forever quest/NPC
data, GPL-3.0); Forever may retune. Standing reads via official
faction APIs — open the reputation pane once if a faction shows
"standing unknown".
