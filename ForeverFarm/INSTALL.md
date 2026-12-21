# ForeverFarm v1.1.0 — Install & Test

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
- Reps > Darnassus Summary now prices the remaining runecloth:
  "Runecloth after quests: N stacks (~X at current price)", using
  the active price source (Auto = most recent Auctionator/AHledger
  scan) at unit price x 20 x stacks. With no scan price it says
  "scan AH for cost" instead of using bundled estimates.
- The Additional Runecloth turn-in row shows the same estimate as
  cost per stack plus the total for the stacks still needed.
- Retest: replace folder, `/reload` (chat says v0.9.6), scan the AH
  (or use an existing scan), expand Reps > Darnassus.

## v0.9.5 expanded-row collapse fix
- Clicking an expanded row's header now collapses it on every tab
  (Farms/Quests/Reps/Profs); clicking another row switches, clicking
  the same row again re-expands. Header sits above detail frames and
  the toggle reads current state at click time.
- Retest: replace folder, `/reload` (chat says v0.9.5), expand a row,
  click its header to collapse.

Commands: `/ffarm` (or `/foreverfarm`).

Free, visible code, official APIs only, no automation: every protected
action needs your click. See the repository README for features, price
sources (Auctionator/AHledger), and ToS-safe design notes.

## v0.9.5 trimmed Reps summary
- Expanded faction rows now open with a short Summary only: standing
  (+ rep to next standing), rep to Exalted, and quest rep left
  (with quest count). Rewards/notes paragraphs and the fastest-path
  estimate are gone from the top; mob farms, quests, and turn-ins
  remain in their sections below.
- Darnassus: the Nightsaber-path block is trimmed to two extra
  summary lines — runecloth stacks needed after quests, and the
  cloth turn-in NPC (Raedon Duskstriker, Darnassus). Quest-rep-by-
  zone, from-Honored/Revered variants, all-runecloth math, and
  mount/riding pricing removed.
- Retest: replace folder, `/reload` (chat says v0.9.5), expand
  Reps > Darnassus and another faction — summary is 3-5 lines,
  details below unchanged.

## v0.9.3 readability + resizable window
- Expanded rows on Farms / Quests / Reps / Profs are no longer a wall
  of text: gold section headers (Summary / Quests / Turn-ins / Mob
  farms / Drops / Materials / Value stack), short bullets, and table
  rows with the value (rep, XP, gold, cost) right-aligned. Zebra
  bands separate table rows; headers 13, body 12, secondary 11.
- Long lists show the top 10 first (quests, drops, materials) with a
  **Show all** button; pickup locations stay muted on the quest line.
- **Resizable panel:** drag the bottom-right corner (540x420 to
  900x900); size persists in SavedVariables and the list reflows.
  `/ffarm size reset` restores 560x560; `/ffarm size 700x650` sets a
  size directly. The session HUD also scales by dragging its
  bottom-right corner (persisted; reset with `/ffarm size reset`).
- Retest: replace folder, `/reload` (chat says v0.9.3), expand
  Reps > Darnassus, drag the panel bigger, `/reload` again and
  confirm the size stuck.

## v0.9.2 unknown-event load fix
- Real-client error `Attempt to register unknown event
  "TRADE_SKILL_UPDATE"` killed the main module in v0.9.1. Every
  `RegisterEvent` now goes through a pcall helper
  (`SafeRegisterEvent`); old + modern event names are registered
  side by side (`TRADE_SKILL_LIST_UPDATE` / `SKILL_LINES_CHANGED`
  replace the legacy trade-skill events) and any name the client
  doesn't know is skipped, never fatal.
- Retest: replace folder, `/reload` (chat says v0.9.2), `/ffarm`
  opens the panel, open a profession window and the bank/AH —
  no Lua errors.

## v0.9.1 load fix (minimap button + /ffarm)
- New `ForeverFarmCore.lua` loads first and registers `/ffarm` + the
  minimap coin button before any data file, so they work even if a
  later file errors. If the main module fails, `/ffarm` prints a
  diagnostic instead of "unknown command".
- Minimap button: drag around the minimap rim (position saved),
  left-click panel, right-click Settings, Shift+right-click stop
  session. `/ffarm minimap show|hide|reset`; Settings checkbox too.
- If nothing loads at all: character-select AddOns list — enable
  ForeverFarm and check "Load out of date AddOns", ensure the folder
  is `Interface/AddOns/ForeverFarm/ForeverFarm.toc` (not nested),
  then `/reload`. `/console scriptErrors 1` shows Lua errors.

## Panel tabs + dropdowns (v0.9.0)

Single window, five tabs across the top: **Farms | Quests | Reps |
Profs | Settings** (gold = active). The panel remembers your last
tab; `/ffarm` reopens it, `/ffarm farms|quests|reps|profs|settings`
opens a specific tab. Crowded filter-button rows are now dropdown
lists; checkboxes are only true on/off toggles. Header keeps title,
price status line, **Clear map** and close on every tab.

Where every old control went:

| Old control | Now |
|---|---|
| All/Open/Dungeon/Mining/Herbalism/Skinning/Rotation buttons | Farms tab **Type** dropdown (Best for me/Open world/Dungeon/Mining/Herbalism/Skinning/Rotation) |
| Shuffle | Farms tab, next to Type |
| Session 15/30/60/120 buttons | Farms tab **Session** dropdown |
| Search box | Farms/Quests/Reps/Profs tabs, right of controls |
| My lvl only / Hide done checkboxes | Quests tab checkboxes |
| Quest sort (was Reps button) | Quests + Reps **Quest sort** dropdowns |
| Reps Sort / Gold+Rep buttons | Reps **Sort** dropdown + **Gold+Rep** checkbox |
| Profs Craft/Buy, Freq, Prof buttons | Profs **List / Freq / Prof** dropdowns |
| Prices Auto/Auctionator/AHledger buttons + ages | Settings **Prices** dropdown (each option shows dataset age) + **Refresh prices** |
| Pin size cycle button | Settings **Pin size** dropdown |
| Skull/Pet atk/Hunter's Mark/Skinning value/Stack nodes/Other classes | Settings checkboxes (Other classes also on Farms tab) |
| Pins/Node dots/Nav arrow/Use TomTom/Lock arrow | Settings checkboxes |
| HUD in session/Combat log | Settings checkboxes |
| Character/professions/gold | Settings character summary (+ epic-riding fund %) |
| Help/commands, version, price ages | Settings tab, bottom sections |

Dropdowns are a custom button+menu frame (no UIDropDownMenu), so
they behave the same across Forever client builds. Retest: replace
folder, `/reload` (chat says v0.9.1), click each tab, open each
dropdown and pick an option, confirm the list re-ranks/filters and
the panel reopens on your last tab.

## Professions (v0.7.0)

Panel **Profs** filter (or `/ffarm profs [buy|craft]`), two lists:

- **Craft with my mats** (default): known recipes only, from bags +
  cached bank (bank scanned when opened). Recursive base mats count:
  Dense Stone + Thorium Ore can become Dense Blasting Powder +
  Thorium Bar, then Thorium Shells. Each row: max craftable,
  recommended cap (~10% of listed supply), mat breakdown from your
  inventory, craft value vs selling consumed mats raw, verdict
  Craft / Sell raw / Hold. Saturated markets are flagged.
- **Get recipes**: unlearned recipes for your professions, ranked
  by profit/craft (output after 5% AH cut - mat cost) scaled by
  frequency, with acquisition sources (AH schematic / vendor /
  reputation / quest / drop farm / trainer) and a Source filter. **Freq** filter: Any / 10+ / 100+ / 1000+
  listed. Frequency = units listed in the latest AHledger scan —
  a supply proxy, not sales (high can mean popular or saturated;
  Auctionator has no listed-qty data). Schematic AH price and
  payback crafts shown when the schematic item is priced in the
  active scan; vendor/rep/quest/drop/trainer sources are bundled
  (see v0.9.8 above).
- **Prof** filter cycles All / your professions. Prices from the
  active source (Auto = newest Auctionator/AHledger scan). Open
  your profession window once if known recipes look wrong.
- Data: 2,263 recipes (Engineering, Alchemy, Blacksmithing,
  Leatherworking, Tailoring, Enchanting, Cooking, First Aid,
  Mining smelts) from the AHledger crafting catalog; item names
  QuestieDB Forever (GPL-3.0).

## v0.5.4 route fix
Gathering routes regenerated: full-map loops (nodes respawn slowly, so
routes cover the zone and target a ~12min+ loop; ~12min respawn assumed
in the g/hr model), terrain-followable path polyline through node-dense
corridors instead of straight lines over mountains/lava, direction
arrows on the path, numbered waypoints in loop order. Expanded route
rows show loop minutes + expected harvests/pass. Route g/hr values
recalibrated under the respawn model (some move a lot vs v0.5.3).

## v0.5.3 price sources

- **Web and Baked buttons removed.** Those datasets only age; scan
  data is the source of truth. Prices row is now **Auto /
  Auctionator / AHledger + Refresh**, each with its dataset age.
  Auto = whichever of Auctionator vs AHledger has the most recent
  data (button shows e.g. "Auto -> Auctionator (2h)"), else bundled
  estimates. Re-evaluated on Refresh and when the AH closes.
  Bundled estimates remain only as a silent internal fallback when no
  scan data exists (header says so; scan the AH to update). A saved
  Web/Baked choice migrates to Auto automatically.
- **Auctionator detection (v0.5.2):** API v1 requires `RegisterAddon`
  before price calls; now registers and tries several API paths.
  `/ffarm prices debug` prints exactly which path worked/failed.
- **No /reload after a scan:** prices auto-refresh when the AH
  closes / Auctionator DB updates, plus a **Refresh prices** button
  in the Prices row.

## Install (2 minutes)

1. Unzip `ForeverFarm-0.5.5.zip` (replace any older ForeverFarm folder). You get a
   folder named **ForeverFarm** containing `ForeverFarm.toc`, `ForeverFarm.lua`,
   `ForeverFarmData.lua`, `ForeverFarmRoutes.lua`, `ForeverFarmClassFarms.lua`,
   `INSTALL.md`, `Media/dot.tga`, `Media/arrow.tga`.
2. Copy the whole **ForeverFarm** folder into your WoW Forever AddOns folder:
   `World of Warcraft\_classic_\Interface\AddOns\ForeverFarm\`
   (path may be `_forever_` or similar depending on the client install —
   the right folder is the one containing your other addons like Questie).
   Final check: `...\Interface\AddOns\ForeverFarm\ForeverFarm.toc` exists.
   Do NOT leave it nested as `AddOns\ForeverFarm\ForeverFarm\...`.
3. Fully restart the game (not just /reload) the first time.
4. At character select: **AddOns** button (bottom left) → tick **ForeverFarm** →
   also tick **"Load out of date AddOns"** at the top. Our Interface version
   (16001) is a best estimate; if the client complains the addon is out of
   date, that checkbox is the fix, and note the correct number shown
   by your other working addons.
5. Log in. You should see in chat:
   `ForeverFarm: v0.8.0 loaded...` and `ForeverFarm: Character scanned: <name> lvl 60 Hunter...`

## New in v0.4.0 (carried into v0.5.0) (class-aware dungeon farms — all 9 classes)

Send it to your rogue friend: he gets rogue farms, not hunter farms.
Every farm is tagged with suitable classes + requirements, and the
panel personalizes ranking by the scanned character's class.
Other classes' farms are hidden by default — tick **Other classes**
in panel settings to see them (badged "[Mage - other class]" etc.).
Expanded rows show a requirements checklist vs your scan:
[ok] / [missing] for professions, faction and key items in bags/
keyring; [check] for spec/kit reminders (talents aren't readable).

Modeled class dungeon farms (honest estimates anchored to Forever
reports checked 2026-12-20, 5 entries/hr cap, ranges in each note):

- **Rogue:** BRD pickpocket+coffers ~62, LBRS pickpocket+chests ~55,
  DM East stealth chests/books ~55, ZF bosses ~68 (with Enchanting)
- **Mage:** DM East lashers+herbs ~62, Maraudon AoE ~55,
  Sunken Temple ledge ~50. NO ZF graveyard: zombie loot was nerfed
  Nov 12, old guides still advertise it — we don't.
- **Paladin:** Stockades AoE ~50 (real-hour, cap-adjusted),
  ZF bosses ~58, Stratholme undead ~36, Scholomance ~28 (untested)
- **Druid:** BRD feral bosses ~62, Maraudon stealth ~50,
  DM East lashers+herbs ~44
- **Warlock:** DM East jump ~56, Maraudon Princess ~47, ZF ~42
- **Priest:** DM East shadow bosses/books ~68, Maraudon ~45,
  DM East Holy Nova lashers ~36 (untested model)
- **Hunter:** Tribute ~78.9 (existing), Maraudon/DM East tagged,
  ZF bosses ~50
- **Warrior:** ZF bosses+DE ~68, Maraudon ~50, Shadowfang Keep ~27
  (lower-level, labeled — warrior solo options are thin, no parity
  invented)
- **Shaman:** Maraudon inner ~44, ZF ~38, Scarlet Monastery ~24
  (lower-level; thinnest kit, best available labeled as such)

Open-world farms stay all-class with a per-class pace factor
(hunter-paced base; e.g. Paladin x0.84 melee travel) shown in the
expanded row. Once you have >=5 measured session kills on a mob,
your measured kill time replaces the factor. Profession-gated
values drop when you don't know the profession (e.g. mage DM East
without Herbalism ranks at ~42, not 62).

Session length (new): **Session: 15/30/60/120m** selector in the
panel (default 60, saved). Ranking shows effective g/hr for that
session — farm value x minutes left after travel (planner estimate)
+ setup, spread over the whole session. Expanded rows show travel
minutes + net session gold; farms whose travel eats >40% of the
session are flagged "travel-heavy for 30m" etc. Rotation trio
respects the session length too.

Travel planner (new): arming a farm/route in another zone prints a
fastest-route plan once in chat and in the expanded panel row, e.g.
"Hearth to Ironforge (ready) -> gryphon to Menethil Harbor -> boat
to Auberdine -> gryphon to Astranaar -> gryphon to Talonbranch
Glade ~24 min" vs the no-hearth alternative. Graph: Alliance flight
points, boats (Menethil-Theramore, Auberdine-Menethil/Rut'theran,
Booty Bay-Ratchet; avg wait+ride), Deeprun Tram, hearthstone bind +
cooldown, mage portals. Zeppelins are Horde-only, not routed.
Minutes are estimates. The arrow targets the next leg (FP/dock/
hearth prompt) and retargets as you change zones. Known flight
points are recorded when you open a taxi map; until then main hubs
are assumed known, with a note if the destination FP is unknown.

Navigation arrow (v0.6.0, Zygor/RestedXP style): no box — a big
green arrow with centered outlined text under it (action / next
step / distance + ETA, e.g. "218 yd 0:31"). Arrow rotates smoothly
and shifts green (facing it) -> yellow -> red (facing away).
Appears when a farm/route is armed (Pins/Start Farm); route
waypoints auto-advance within ~30yd and loop; on arrival it shows
"Arrived" briefly and hides. Cross-zone legs read like "Go to
Ironforge / Fly to Morgan's Vigil"; hearth/portal prompts show
travel-plan minutes instead of a fake distance. Drag to move
(position saved); settings **Nav arrow** (default on), **Lock
arrow**, **Use TomTom** (hand waypoints to TomTom instead);
`/ffarm nav scale 1.3` resizes, `/ffarm nav lock|unlock`,
`/ffarm nav` shows target, `/ffarm nav off` hides, Clear map
clears it. Display only, no movement automation. Distance is
approximate (map-size based); bearing uses GetPlayerFacing — if
the arrow points mirrored on Forever, report it as an issue.

Chat-spam fix: the "Pins armed for X — you're viewing Y" warning no
longer repeats while traveling or browsing other zone maps. It prints
once ever (first time), then stays silent; wrong-map detail lives in
`/ffarm pins debug` ("last draw" + "zone hint seen"). Same for the
route/pin navigation-failure warning.

Retest: replace folder, `/reload` (chat says v0.4.0), open panel —
count line says "for Hunter", Dungeon filter shows Tribute/Maraudon/
DM East/ZF, no rogue/mage entries. Tick **Other classes** to see
all. `/ffarm classdebug` prints per-class farm counts. On a rogue
alt/friend: BRD pickpocket should rank near the top.

## Retest v0.3.4 (icons, Clear map, row collapse, loot valuation)

the tester's Felwood screenshot: mob pins were bright yellow squares, no
way to clear map icons, expanded rows would not collapse. Fixes:

- Icons are now true round dots (bundled Media/dot.tga: softer gold,
  dark outline, soft edge), 8px default so clusters don't form a
  solid block. Route waypoints are smaller numbered dots; node dots
  (toggle, off by default) match. Pin size setting still works.
- **Clear map** button at the top of the panel, plus a small
  **Clear map** button on the world map itself whenever pins/a route
  are active. Clears pins, route line/markers and node dots and
  disarms the display; a running session is untouched.
  `/ffarm clear` does the same.
- Expandable rows collapse: click the row header (▸/▾) to open or
  close; clicking another row switches.
- Session HUD loot valuation: every looted item is tracked and valued
  at vendor price and AH price (bundled AHledger prices, after 5%
  cut; items with no AH price show vendor-only). HUD shows time,
  kills, gold looted, loot vendor vs AH, and total actual g/hr
  (gold looted + loot value) vs projected. **Loot ▸** button expands
  the top items with counts and per-item vendor/AH. The loot ledger
  saves into the session record for later analysis, and stopping a
  session prints vendor vs AH totals in chat.

Retest: replace folder (keep the Media folder inside ForeverFarm),
`/reload` (chat says v0.3.4). Pins on a Felwood farm should be small
round gold dots; expand/collapse a few panel rows; hit Clear map in
the panel and on the world map; run a short session and watch the HUD
loot lines, expand Loot, then Stop for the chat summary.

## Retest v0.3.3 (route line not rendering + panel overlap)

the tester's screenshot: Route on Burning Steppes mining opened the correct
Burning Steppes map, but no route line/markers rendered, and panel rows
overlapped the g/hr value. v0.3.4 fixes:

- Zone-match no longer falls back to your character's zone when the
  viewed map's id/name is unreadable (that hid the route on the correct
  map); matching is by uiMapID first, name second, unknown = show.
- Route/pin frames render on HIGH strata above map art/map-addon
  overlays; circle masks removed (mask texture may not exist on
  Forever and could make dots invisible).
- Each route segment is double-drawn (Line widget + rotated texture
  bar) with counter-scaled thickness, so it stays visible at any
  canvas zoom/map-addon scale.
- Chat now confirms: `Route drawn: Burning Steppes, 25 waypoints ...`
  or prints the explicit failure reason. Navigation retries at
  0.1/0.3/0.6/1.2s and verifies by uiMapID; if a map addon blocks it,
  the route stays armed and draws when you open the zone manually.
- Panel rows: titles truncate before a fixed right-aligned g/hr
  column; rows fit the scroll viewport (were 520px in a ~508px view).

Retest: replace folder, `/reload` (chat says v0.3.4), Mining filter ->
expand Burning Steppes -> **Route**. Expect: panel closes, map opens to
Burning Steppes, gold loop + numbered waypoints visible, chat says
"Route drawn: Burning Steppes, 25 waypoints". If still invisible, run
`/ffarm pins debug` with the map open and send the full output - it
now reports route zone, bundled/resolved/current uiMapID, nav attempts,
last-draw result, and route frames/line segments shown.

## 5-minute test checklist

1. **Panel:** type `/ffarm` (or left-click the coin minimap button).
   Ranked list appears, Tribute run #1. Try the All / Open world / Dungeon /
   Mining / Herbalism filters and type `essence` in search.
2. **Expand:** click the **Tar Lord** row → drops with rarity colors, chance,
   price + Start Farm / Macro / Pins buttons.
3. **Macro:** click **Macro**, then open `/macro` — a `ForeverFarm` macro exists.
   Drag it to a bar. (Settings row controls skull/pet/Hunter's Mark lines;
   defaults: skull ON, pet attack ON, Hunter's Mark OFF.)
4. **Start Farm:** click **Start Farm** on any open-world row → panel closes,
   session HUD appears (drag it anywhere), target button in HUD is armed.
   Kill 3–5 mobs: kills count up, kill time shows, loot lines appear,
   actual g/hr updates.
5. **Pins:** click **Pins** (or Start Farm) from ANYWHERE → the world map
   opens directly to the farm's zone with small gold dot pins on spawn points,
   and chat prints the spawn-cluster `/way` line + nearest Alliance flight
   point, so you can see where to fly before you go. Dungeon farms open
   the entrance zone's map instead (e.g. Dire Maul → Feralas). Pins only
   render on the farm's own zone map; `/ffarm pins` re-opens the map to
   the farm, `/ffarm pins off` clears, `/ffarm pins force` shows pins
   on whatever map you're viewing without navigating.
   **Pin size (new in v0.3.2):** mob pins are now small Questie-like gold
   dots with a dark border (9px, no skull) and route waypoints are smaller
   numbered dots (14px). Change via the **Pin size: Small/Medium/Large**
   button in the panel settings (default Small; Medium = 12px/16px,
   Large = old 16px/18px) or `/ffarm pins size small|medium|large`.
   The choice is saved and pins redraw immediately; size stays constant
   on screen at any map zoom.
   **Pins not visible?** With the map open on the farm's zone, type
   `/ffarm pins debug` and include the full chat output in an issue report — it reports
   the farm, coord count, current map id/name, canvas size, pin count and
   any map addons detected (Mapster/Leatrix/etc.).
6. **Gathering routes (new in v0.3.1):** Mining filter lists a computed
   route for every zone with ore spawns, Herbalism likewise — ranked by
   estimated g/hr. Expand a route for node breakdown, loop time and
   flight point. Click **Route** (or Start Farm) from anywhere → world
   map opens to that zone with the route drawn as a gold line + numbered
   waypoints (follow the numbers; it's a loop). Chat prints the loop-start
   `/way` line + nearest Alliance flight point. Individual node dots are
   OFF by default so they don't flood the map — tick **Node dots** in the
   panel settings if you want them. Start Farm on a route runs the normal
   session HUD; ore/herb loot is tracked.
7. **Skinning + total-value stacking (new in v0.3.1):** ranking now uses
   stacked total value = mob drops (incl. cloth/vendor) + skinning yield
   (only counted if your character knows Skinning; otherwise shown greyed
   as potential) + opportunistic nearby Mining/Herbalism nodes (15% of
   that zone's route g/hr, only if you know the profession). Expand any
   row to see the value-stack breakdown. **Skinning** filter lists the
   top skinnable mob farms (21 bundled, incl. a modeled Devilsaur entry).
   Toggles: **Skinning value** and **Stack nodes** in panel settings
   (both default ON; skinning still only counts if known). Skinning
   model: lvl 50+ Rugged Leather ~1.4/skin + 8% Rugged Hide, under 50
   Thick Leather/Hide, special scales on scorpids/broodlings/Devilsaur;
   ~2.5s skin time lowers effective kills/hr. Leather prices are from
   the 2026-12-17 AHledger scan (API was rate-limited at build time).
   Note for Mining/Engineering characters: skinning shows as potential only,
   nearby-node stack applies to your Mining.
8. **Rotation (new in v0.3.1):** **Rotation** filter suggests 3 varied
   farms (different zone + type, e.g. dungeon / mob farm / gathering
   route) within ~15% of the top stacked g/hr so sessions don't get
   boring. **Shuffle** deals another trio.
9. **Stop + save:** `/ffarm stop` (or HUD Stop / Shift+right-click minimap button)
   → summary in chat. Then `/reload` — this flushes SavedVariables to disk.
10. **Scan check:** `/ffarm scan` → confirms character read. The saved file
   for later analysis is:
   `WTF\Account\<ACCOUNT>\SavedVariables\ForeverFarm.lua`
   Upload that file to the dashboard / keep it for your records.

Optional: tick **Combat log** in the panel settings if you want
`WoWCombatLog.txt` written during sessions (default OFF). Kill-time
import uses that file.

## If something errors

- Screenshot the Lua error popup (full text) **and** note which checklist step
  you were on. Include both in an issue report.
- If the panel/HUD looks broken but no error: screenshot it.
- If nothing loads at all: screenshot the AddOns list at character select
  showing ForeverFarm's status (out of date / missing / disabled).
- `/ffarm help` lists all commands; v0.1 commands (`macro`, `target`,
  `button`, `start`, `stop`, `opts`, `status`) still work.

## Known limits (honest list)

- Bundled price estimates are a build-time snapshot used only until
  your first Auctionator/AHledger scan data is found; after that,
  prices come from your scans. The addon itself cannot fetch prices
  in-game (no network in addons).
- Drop chances are estimates, not measured rates; ranking will sharpen as
  your session data + Drop Tables rates merge in.
- Tainted Shrubbery has no spawn pins (Forever-only mob, no coords yet).
- Surname read is best-effort (API may not expose it); everything else in
  the character scan uses standard APIs with fallbacks.
- Route g/hr is a model, not a promise: spawn points are not active
  nodes. It assumes ~6% of spawn points active per pass, a 35%
  competition haircut, 60%-mount speed and a ~25-min respawn floor on
  repeat loops. Competition/layer will move actuals a lot.
- Fishing is not modeled yet: reference data has no fishing pool nodes
  (node types are ore/herb/chest only). Gap noted for a future data pass.
- Mount Hyjal has no node data in the reference set yet, so its mining
  entry stays a modeled estimate without a drawn route.
- Untested in the real client until your test tonight — syntax-verified and
  data-verified offline only.

## Price refresh + source control (v0.5.3)

AH addons fight for scans, so ForeverFarm lets you choose which dataset
prices the ranking. The panel **Prices row** has three source buttons —
**Auto / Auctionator / AHledger** — each labeled with how old that
dataset is (fresh = green under 6h, stale = orange over 24h,
active = gold), plus a **Refresh prices** button. Clicking switches
and reprices immediately; ages update every time the panel opens.
Same via chat: `/ffarm prices [auto|auctionator|ahledger]`.

- **Auto** (default): whichever dataset is most recent — Auctionator's
  age is sampled across farm items (median `GetAuctionAgeByItemID`)
  and compared with your AHledger scan timestamp; the button shows
  the winner and its age, e.g. "Auto -> AHledger (30m)". If
  Auctionator's age is unavailable it counts as older than a
  timestamped AHledger scan. Re-evaluated on Refresh / AH close.
- **Auctionator**: prices from Auctionator's database; its age is
  sampled from per-item last-seen ages. Prices auto-refresh
  after a scan / when the AH closes — no `/reload` needed.
- **AHledger**: your latest AHledger scan, with its age on the button.

There is no Web or Baked source anymore: downloaded/bundled snapshots
only go stale. Bundled estimates are kept solely as a silent fallback
so the panel still ranks before your first scan; the header then reads
"no scan data — using bundled estimates, scan AH to update".

`/ffarm prices` shows the active source, each dataset's age/match
count, and top price movers vs the bundled estimates. Explicit modes
fall back to bundled estimates with the reason stated if that source
has no data. Dungeon/class farms are modeled runs (coin/vendor/chest)
and don't reprice; open-world farms, routes, skinning, and session
loot values do.


## Dungeon quest tracker (v0.6.0)
Panel **Quests** filter (or `/ffarm quests`): every dungeon with
uncompleted quests for your faction/class, all levels shown by
default, sorted by XP still available at your level. Expand a row
for the quest list (done checkmarks, pickup NPC/zone/coords, chain
prerequisites), Entrance pins + nav arrow to the entrance.
XP uses Forever scaling (full to quest level +5, 80% +6, 60% +7,
50% floor +8); at 60 it shows gold instead (XP converts to gold).
Toggles: **My lvl only** (off by default), **Hide done** (on).
Quest data: QuestieDB Forever (GPL-3.0); quest XP from CMaNGOS
classic-db (GPL-3.0), Forever-only quests estimated (~).

## Reputation guide (v0.8.0)
Panel **Reps** tab (or `/ffarm reps`): 24 factions with current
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
