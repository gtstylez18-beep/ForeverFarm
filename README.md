# ForeverFarm

## v1.2.21 Waypoint editing sync + HUD Edit/Add
- Waypoint edits on the world map now sync live to the minimap
  route and navigation arrow during edit preview
  (drag/add/delete/Undo) and on Save/Cancel/Reset, accepted
  route-learning refinements, and data import/restore.
- Session HUD gains **Edit waypoints** (opens map edit mode for
  the active route) and **Add waypoint** (inserts your current
  position ordered by nearest segment, saved immediately as the
  refined override; chat confirms point number/position).
- `/ffarm waypoint edit|add` slash commands and matching
  keybinds under Key Bindings > ForeverFarm.

## v1.2.20 Route line color wheel + thickness + opacity (test build; not yet on GitHub)
- Settings > Route line: presets (White default, Zygor orange,
  Green, Gold, Cyan, Magenta) plus Custom color via the Blizzard
  color wheel (live apply, Cancel reverts, RGB saved in settings
  and data exports; dark colors get a light outline).
- Thickness slider 1-8px, opacity slider 10-100%, live preview
  line/swatch/hex. Applies to world map, minimap, waypoint dots,
  direction arrows, refine preview and waypoint-edit overlay;
  outline alpha scales with opacity.

## v1.2.19 White route line (test build; not yet on GitHub)
- Default route line is white with a dark outline (world map,
  minimap, waypoint dots, direction arrows). Bright orange is
  still available as Settings > Route color > Zygor, with Green,
  Gold, Cyan and Magenta presets. Untouched old orange defaults
  migrate to white; explicitly chosen colors are preserved.

## v1.2.18 Corpse-run navigation (test build; not yet on GitHub)
- On death during a session/navigation: arrow + red minimap/world-map
  marker point back to your body, route advance pauses, farming timer
  keeps running, deaths/dead time counted in HUD. Resurrect (corpse,
  spirit healer, instance) resumes the route at its nearest point;
  travel legs replan. Stop/Clear map/new farm cancels.

## v1.2.17 Data persistence (test build; not yet on GitHub)
- Custom routes/favorites/settings/refined routes/sessions live in
  account SavedVariables (`WTF\Account\<ACCOUNT>\SavedVariables\ForeverFarm.lua`),
  not the addon folder - replacing `Interface\AddOns\ForeverFarm`
  to update keeps everything. Do not delete the WTF file.
- Versioned data schema with automatic pre-migration backup;
  Settings > Data: Export/Import all data as a copyable `FFDATA1:`
  string, Restore backup, confirmed resets. `/ffarm data export|import|restore`.

## v1.2.16 Nav text + minimized bar button
- Nav text single-line/truncated, wider frame; minimized expand "+" at bar right end.

## v1.2.15 Hyjal South loop corrected (test build; not yet on GitHub)

South loop waypoints redrawn from a tester-corrected map line: Tainted Foothills east/north edge, south-edge return, Shrine of Aviana to Cradle of Tranquility lane, west-side descent. Highfeather Maverick Slow Fall retained.

## v1.2.14 Quick start + import edit-box fix (test build; not yet on GitHub)
- **Quick-start play button:** every farm row (Farms/Favorites,
  incl. Custom) now has a **>** button at the far right -
  one click starts the farm (macro, pins/route, navigation,
  session HUD) without expanding the row. Travel and g/hr
  columns shifted left to make room; column headers still align.
- **Action bar at the top of expanded rows:** Start Farm
  (primary), Macro, Route/Pins, Edit waypoints, and for custom
  routes Export/Rename/Delete (Reset route when refined) now sit
  in a wrapping bar directly under the row header - visible the
  moment the row expands, no scrolling to the bottom of the
  detail text. The old bottom footer buttons are gone (no
  duplicates); detail text starts below the bar.
- **Import dialog typing/paste fixed:** the share edit box had
  no anchor point as a scroll child and no visible backdrop, and
  dialogs shared the panel's strata so the panel could intercept
  clicks. Now: bordered text well (click anywhere in it to
  focus), anchored multi-line edit box, mouse-enabled, dialogs
  raised above the panel (FULLSCREEN_DIALOG), focus grabbed on
  open with a one-tick retry, Escape drops focus without closing.
  Same focus/mouse/level treatment for Export, route save
  (name/notes), marker label, and panel search boxes.
- Retest: expand the Hyjal south loop - Start Farm/Route visible
  immediately at the top; click **>** on a collapsed row to
  start it; open Import route and type/paste (Ctrl+V) a Discord
  route message; Escape, then click the box and type again.

## v1.2.14 Route fixes: last 8 mining routes (test build; not yet on GitHub)
- Route-only pass, no UI/feature changes: Swamp of Sorrows, Western
  Plaguelands, Westfall, Redridge, Dustwallow, Stonetalon, Duskwood
  and Hillsbrad mining rebuilt as followable full-map loops
  (max segment <15, zero crossings; audit 111 routes, crossings 0).
  WPL lap 5.8->8.5min and Dustwallow 4.4->6.4min (were too short
  for respawn pacing); loopMin rescaled, gph/coverage estimates
  still pre-date the fix. Not terrain-verified until ridden -
  spot-check WPL east leg, Dustwallow north join, Stonetalon
  Charred Vale->Malaka'jin first.

## v1.2.13 Custom filter + Discord route sharing (test build; not yet on GitHub)
- **Custom filter:** Farms and Favorites type rows now have a
  **Custom (N)** button (live count) showing only routes you
  recorded or imported. On Favorites it shows your starred
  custom routes. Empty states explain how to record/import.
- **Share to Discord:** Export now opens a Discord-ready
  message - route name, zone / kind / author / waypoints /
  markers line, import instructions, and the route code in a
  ```text code block. **Copy for Discord** selects it
  (Ctrl+C, paste in Discord). **Raw string** toggles to the
  bare code if you prefer that.
- **Import from Discord:** copy a friend's whole Discord
  message and paste it into Import route (or `/ffarm import`).
  The addon finds the `FFROUTE2:` code automatically and
  ignores the title, instructions, code fences and surrounding
  chat - even if the code got line-wrapped. Bare codes and
  older `FFROUTE1:` strings still import; format/checksum
  unchanged, validation unchanged.
- **Star + headers:** the favorite star moved to the far left
  of each farm row (before rank/name); the column header row
  shows a star icon over it, then Name | Travel | g/hr.
  Clickable sort headers are on every list - Farms, Favorites
  (incl. the Custom filter), Dungeons Gold/Quests, Reps, Profs.
- Retest: Farms > Custom (count matches your routes), star one
  and check Favorites > Custom; Export a route, paste the
  Discord message into a chat/Discord, copy it back with extra
  text around it, Import, and confirm the route (markers
  included) lands under Farms > Custom.

## v1.2.12 Route fixes + HUD layout (test build; not yet on GitHub)
- 22 gathering routes rebuilt against published laps (no crossings,
  max segment <15), Hyjal routes tweaked (full circuit open
  FP->FP, fly back), derived sub-areas corrected/renamed with
  explicit loops. Audit: 111 routes, crossings 0.
- Session HUD: fixed user-resized size, scrollable loot list,
  pinned title/summary/buttons, minimized bar fits node count.
  Resizing never changes font size.
- Settings > Appearance (panel + HUD): font family, font size
  slider, text color presets, separate HUD scale. Live, persisted.

## v1.2.10 Route color + route learning + waypoint editing (test build; not yet on GitHub)
- **Route line copies Zygor:** the pale-gold line on parchment is
  gone. Default is now Zygor's gathering ant-trail look - saturated
  red-orange core (#FF5C05) over a dark outline, thicker, on the
  world map, minimap, waypoint dots and direction arrows (built-in,
  sub-area and custom routes). **Settings > Route color** presets:
  Zygor / Green / Gold / Cyan / Magenta, persisted, applied live.
  Mob pins stay gold, travel pin sky blue, step markers keep their
  type colors.
- **Route learning (suggestions, never silent):** while running any
  pre-made route session the addon tracks the path you actually
  ride. On lap complete / Stop, if it consistently deviates from
  the stored line you get a **"Refine route from this run?"**
  dialog: N waypoint changes across N stretches, biggest shift,
  one-off node detours pruned (a deviation ridden repeatedly is
  adopted). **Preview on map** draws the NEW line in route color
  over the OLD line faded. **Accept** persists the refined line
  (SavedVariables override, used everywhere the route draws/navs);
  **Reject** changes nothing; **"Accept all future refinements for
  this route"** opts that route into auto-accept. Expanded row
  shows refined runs and a **Reset route** button restoring the
  original. Custom routes refine the same way (export shares the
  refined line). Toggle: Settings > Map & navigation > Route
  learning. Ridden points are never saved raw - only an accepted
  refined line persists.
- **Manual waypoint editing:** **Edit waypoints** on any route row
  opens map edit mode - drag numbered dots to move them, click a
  line segment to insert a point there, right-click a dot to
  delete it, **Undo** steps back, **Save/Cancel** on the edit bar.
  Save stores the edited line as the same refined override (Reset
  route restores the original); Cancel changes nothing.
- Retest: open a mining route - line should read red-orange like
  Zygor's trail; change Settings > Route color and watch map +
  minimap recolor. Ride a loop deliberately off-line (terrain
  shortcut) for a lap, Stop, check the suggestion dialog +
  preview, Accept, reopen route (new line, runs shown), Reset.
  Edit waypoints: drag/add/delete/undo, Save, reopen; Cancel path
  leaves the line untouched.

## v1.2.9 Bindings header fix (test build; not yet on GitHub)
- Fixed "Binding header FOREVERFARM was attempted to be loaded more
  than once": Bindings.xml declared header="FOREVERFARM" on all
  three bindings; the header attribute registers the section, so
  repeats re-register it. Now only the first binding carries the
  header, the other two inherit the section. Bindings.xml is
  auto-loaded by the client and correctly absent from the .toc.
  All three keybinds (record point / toggle / marker) unchanged.

## v1.2.8 Multi-lap custom routes + step markers (test build; not yet on GitHub)
- **Ride it more than once, it optimizes itself:** keep recording
  lap after lap - returning near your start point completes a lap
  (chat + recording bar show the lap count) and the next lap
  starts automatically. On save, the laps build a consensus
  centerline: the shortest lap is the spine, other laps vote on
  where the line sits, and offshoots to grab a node (points far
  from the spine) are pruned instead of becoming part of the
  route. A detour you ride every lap is consensus and stays.
  The save dialog shows laps recorded, points recorded/pruned/
  kept, and any partial last lap left out. One lap saves exactly
  as before.
- **Step markers:** **Add marker** on the recording bar (or
  `/ffarm record marker`, optional keybind in Key Bindings >
  ForeverFarm) drops an instruction at your spot - type buttons
  **Talk to NPC / Slow Fall / Flight point / Portal / Note** plus
  a label (e.g. the slow-fall NPC's name). Direct form:
  `/ffarm record marker slowfall Highfeather Maverick`. Markers
  dropped every lap dedupe to one. They show as lettered,
  type-colored dots on the world map and minimap, the nav arrow
  calls the instruction out as you approach (headline when you
  arrive), and the expanded route row lists them.
- **Sharing v2:** Export now produces `FFROUTE2:...` strings
  carrying markers + recorded lap count. Import accepts both
  FFROUTE2 and older FFROUTE1 strings; markers are validated
  (type whitelist, coords, max 50) before saving.
- Retest: record a loop twice with a deliberate node detour on
  one lap only, add a marker at an NPC spot, save - check the
  pruned count and that the line skips the detour; export,
  delete, import back and check the marker survived; follow the
  route and watch the arrow call out the marker.

## v1.2.7 Node counter on every farm (test build; not yet on GitHub)
- **Nodes hit counter for ANY session** - mining/herb routes, mob
  farms, Free Farm and custom routes alike. HUD shows
  `Nodes: 23 (Mining 20, Herb 3)` with a per-hour rate (farming
  time), the minimized bar appends the node total, and the Stop
  summary + `/ffarm status` + panel session line report it too.
  Skinning has its own tally; Fishing is tracked separately and
  is not counted as a node.
- Counting is by successful gather completion (spellcast), with
  loot lines as a deduped fallback: ore + stone + crystal from
  one vein tap counts once, never spellcast + loot twice.
  Multi-tap veins count once per completed tap. Leather looted
  from a mob does not fake a skinning node.
- Loot ledger distinguishes gathered yield: items from node taps
  are tagged `[gathered]` (or `[gathered xN]`) in the HUD loot
  list and saved per session (`nodeCounts`, `lootGathered`).
- Retest: start any farm (even a mob farm), mine/herb/skin a few
  nodes on the side, check HUD + minimized bar + Stop summary.

## v1.2.6 Custom routes + Hyjal slow-fall NPC (test build; not yet on GitHub)
- **Record your own route:** Farms tab **Record route** button or
  `/ffarm record start`, ride the loop (a waypoint drops every
  ~40 yd; **Add point** button / `/ffarm record point` / optional
  keybind in Key Bindings > ForeverFarm for manual points), then
  **Stop & save** / `/ffarm record stop` to name it and pick
  Mining / Herb / Mob / Free + optional notes. Light path
  smoothing on save (toggle in the dialog and in Settings).
  Leaving the start zone pauses recording until you return.
- Saved custom routes persist in SavedVariables and appear in the
  Farms tab (search "custom") like built-in routes: star/favorite,
  Start Farm, Route line + minimap route + nav arrow + session
  HUD. g/hr is unknown until you run it (HUD measures actual).
  Expanded row has **Export / Rename / Delete**.
- **Share with friends:** Export gives a copyable `FFROUTE1:...`
  string (name/zone/kind/author/notes/waypoints, delta-encoded +
  base64 + checksum). Friends paste it via Farms **Import route**
  button or `/ffarm import` (or `/ffarm import <string>`). Import
  validates prefix/checksum/kind/coords/waypoint count before
  saving; duplicate names get a "(2)" suffix. Manual copy/paste
  only - no addon comms, nothing automated.
- **Mount Hyjal South loop slow fall (verified):** the "harpy
  lady" is **Highfeather Maverick** at the Shrine of Aviana
  (54.3, 64.7, now a route waypoint). Talk to her for Aviana's
  Blessing of the Feather - 1-minute Slow Fall, removed by
  combat - at the little diving board off the cliff, then float
  southeast back to the Tainted Foothills start. Route is a
  half-circle: bottom FP, road hugging the edge west, up to the
  Shrine. A friend's lucky 30 min (>100g/hr with 5 Arcane
  Crystals) is noted as variance; modeled g/hr unchanged.
- Retest: record a short loop, save, star it, Start Farm and
  follow the line; Export, delete, Import the string back;
  ride the Hyjal South loop to the Shrine and check the
  Highfeather Maverick waypoint + slow-fall buff.

## v1.2.5 Free Farm button (test build; not yet on GitHub)
- **Free Farm** button in the panel header (next to Clear map), or
  `/ffarm free` (`/ffarm roam` also works): starts a free-roam
  session for doing your own thing - no selected farm, route,
  pins or navigation (any running session/nav is stopped first).
- HUD tracks it like any session: farming timer from the start
  (no travel phase, no projection), kills, loot counts with
  vendor/AH value summary, nodes gathered if you mine/herb/skin,
  actual g/hr, minimize bar, Stop. Target button targets the
  nearest enemy (`/targetenemy`); Route-to-map is hidden.
- Session is labeled with your start zone ("Free Farm - <zone>");
  if you change zones the HUD notes the current zone and the
  saved session record (`type = "free"`) lists zones visited.
- Also new: **Mount Hyjal mining - South loop (Tainted Foothills
  to Shrine)** - a friend's route from screenshot/chat: fly to
  Tainted Foothills, west along the south road past Felblood
  Scar, up the west side through Malorne's Retreat / Mourning's
  Rest, loop the Cradle of Tranquility lake, east to the Shrine
  of Aviana, then float/drop down southeast back to the start
  and repeat (dotted reset leg noted in the route description).
- Retest: hit Free Farm anywhere, kill/loot/mine a bit, check
  HUD counts + g/hr, minimize bar, Stop ends it with no nav left.

## v1.2.4 Page tabs, segmented buttons, column sorting (test build; not yet on GitHub)
- **Page tabs:** divider line under the tab row; the active tab is
  taller and merges into the content below, inactive tabs are
  recessed/dimmed.
- **Segmented buttons instead of dropdowns** for pick-one filters:
  farm Type, Session length, Dungeons Gold/Quests view, party size,
  quest sort, Profs list/frequency/source, Settings pin size and
  nav arrow size/color. Active option is gold/highlighted. Only the
  dynamic Profession filter and the Prices source (labels carry
  scan ages) remain dropdowns.
- **Sort by clicking column headers** (no sort button): header row
  above each list - Farms/Favorites Name | Travel | g/hr,
  Dungeons Gold Name | Travel | g/hr pp, Dungeons Quests
  Name | Level | Travel | Gold, Reps Name | Rep left, Profs
  Name | Frequency | Profit. Click sorts, click again reverses;
  arrow + gold highlight on the active column; choice persists
  per list. Defaults unchanged (g/hr desc, gold desc, rep-left
  closest, profit desc).
- **Travel time is its own column:** right-aligned "~Xm" (or
  "in zone", "*" = arrival flight point not in known list) before
  the g/hr/gold column on Farms/Favorites/Dungeons lists, instead
  of text inside the row title.
- **Favorites star fixed:** the star glyph rendered as a
  missing-glyph box; now a proper star texture - gold filled when
  favorited, grey when not, hover highlight + tooltip. Clicking it
  never expands the row. Expand +/- markers also no longer rely
  on glyphs that rendered as boxes.
- Retest: click Travel header on Farms (nearest first, click again
  reverses), Name header A-Z, Dungeons Gold Travel sort, Profs
  Frequency sort; star a farm and check gold/grey star; segmented
  Type/Session/party-size buttons switch lists immediately.

## v1.2.3 Session g/hr excludes travel (test build; not yet on GitHub)
- **Bug fixed:** session timer started at Start Farm, so gryphon/
  boat travel diluted actual g/hr, and farm ranking sorted by the
  travel-diluted effective rate. Now the session starts in a
  **travel phase**; the **farming timer starts on arrival** -
  entering the farm zone, or for gathering routes coming within
  minimap tracking range (~90 yd) of the route - or on first
  kill/loot/gather. Travel time is tracked and shown separately
  (HUD line, minimized bar reads "Travel mm:ss - farming timer on
  arrival", stop/status print farming + travel excluded).
- **Actual g/hr** (HUD, minimized bar, panel count, stop/status)
  divides by **farming time only**. Projected g/hr is the
  at-farm rate, not the effective rate. Once farming starts the
  clock keeps running through vendor trips/dungeon resets -
  stop the session to exclude those.
- **Ranking:** farm rows sort by **at-farm g/hr** (header value);
  effective incl. travel for the chosen session length is shown
  labeled in the expanded row ("Session 60 min incl. travel ...
  eff. incl. travel"), next to "Farm rate ... at farm".
- **Estimated travel per farm:** every row shows "~Xm travel"
  (or "in zone"); expanded row adds "Estimated travel ~Xm -
  fastest route". Estimate comes from the travel planner graph:
  hearthstone only when off cooldown, gryphon legs only into
  flight points recorded as known (open a taxi map once to
  record them; no taxi data yet = hubs assumed known), boats/
  tram included. If the arrival flight point is not in the
  known list, the row flags "(FP unknown)" and the estimate
  falls back to the unrestricted route instead of reading 0.
- **Toggle: Settings > Farming & macro > "Include travel in
  g/hr"** (default **off**, persisted). On: ranking sorts by
  effective incl. travel, row header shows the effective rate,
  and HUD actual divides by farming+travel. The session timer
  itself stays farming-only either way.
- Retest: in Stormwind, Start Farm on Burning Steppes mining -
  HUD should read Traveling with the farming timer at 00:00
  until you reach the route, then "Arrived - farming timer
  started (travel mm:ss excluded from g/hr)". Farm 30 min for
  ~15g and actual should read ~30g/hr, not diluted by the flight.

## v1.2.2 Cross-zone travel navigation (test build; not yet on GitHub)
- **Bug fixed:** starting a farm/route/quest in another zone from a
  capital (e.g. Stormwind) produced no travel plan - the planner
  seeded no start node because capitals report as their own zone
  ("Stormwind City") while graph nodes sit in the surrounding zone
  ("Elwynn Forest") - so the arrow pointed cross-zone at the farm
  ("walk 3094 yd"). Zone names are now canonicalized (Stormwind
  City/Ironforge/Darnassus/Blackrock Mountain/etc.).
- **Step-by-step travel legs:** Start Farm / Route / Pins / quest
  Navigate from another zone arms the plan leg by leg: ride to the
  flight master/dock/tram (arrow + sky-blue map pin), then
  "Fly: Stormwind -> Morgan's Vigil" (consecutive gryphon hops
  compressed into one taxi ride), boat/tram/hearthstone/portal
  legs, final ride into the farm zone, then the route joins at
  its nearest point. Legs advance on arrival at the flight
  master, on landing, or on entering the arrival/farm zone;
  flyover zones never replan. Map still opens to the destination
  zone with route/pins drawn.
- **Graph verified:** Stormwind/Ironforge <-> Morgan's Vigil and
  Thorium Point, Deeprun Tram (arrow targets the tram station),
  boats Menethil <-> Theramore/Auberdine, Auberdine <->
  Rut'theran, Booty Bay <-> Ratchet, Mount Hyjal via Everlook +
  Darkwhisper Gorge ride to Tainted Foothills FP, then in-zone
  gryphon to Summit of Eternity. Hearthstone is never suggested
  to the city you are already in. Cross-zone with no plan now
  reads "Travel to <zone> - fly to <flight point>", never a
  walk-yardage readout. Start Farm arms travel nav even when
  map pins are toggled off.
- Retest: in Stormwind, Start Farm on Burning Steppes mining -
  arrow should say "Go to Stormwind flight master", then
  "Fly: Stormwind -> Morgan's Vigil", landing joins the route.

## v1.2.1 Mount Hyjal + sub-area routes (test build; not yet on GitHub)
- **Why Hyjal showed no route:** the reference node set has no Mount
  Hyjal spawns, so no route was generated and the old modeled entry
  had no coords to draw. Fixed with hand-built coverage loops from
  published Forever references (warcraftmaps Mount Hyjal farming
  guide; bytetavern Heavy Thorium guide / QuestieDB Forever counts),
  labeled estimated in-game.
- **Mount Hyjal mining per valuable area:** Tainted Foothills &
  Felblood Scar (densest, 42 Heavy spots), Malorne's Retreat &
  Mourning's Rest, Cradle / Shrine of Aviana / Dae'gun, Summit of
  Eternity (Nordrassil), plus the full south-to-Summit circuit
  (fly back - the road is not a circle). Heavy Thorium needs
  Mining 300; Fel Crystal/Torbernite proc rate unpublished, so
  g/hr is a modeled estimate.
- **Mount Hyjal herbalism per fel patch:** Felblood Scar,
  Mourning's Rest & Cradle (densest Marefoil), Dae'gun ridge &
  blighted field. Marefoil/Demonsage need Herbalism 300.
- **Sub-area options for similar multi-area zones:** Silithus
  hives, Winterspring, Eastern Plaguelands, Azshara, Un'Goro
  Crater and Felwood now also list shorter sub-area loops derived
  from the full-zone route node data; the full-zone route stays
  for long sessions.
- Hyjal flight points added to travel guidance: Tainted Foothills
  (55.1, 82.5) and Summit of Eternity (68.6, 44.1); enter via
  Darkwhisper Gorge from Everlook.
- **Nav arrow customization (Settings):** Arrow size Small/Medium/Large/XL and arrow color Green/Gold/Red/Blue/Purple/White, persisted and applied live. Facing tint toggle (Map & navigation, default on): aligned = chosen color, turning = yellow, away = red; off = always chosen color.
- Retest: search "Hyjal" on Farms, expand a sub-area row, Route
  button draws the loop; start it mid-zone (joins nearest point).


## v1.2.0 (packaged for tester feedback; not yet on GitHub)
- **Favorites tab:** star any farm row (☆/★ in the header) to pin
  it; Favorites tab lists starred spots ranked with live prices,
  same Start Farm/Pins/Route rows. `/ffarm favorites`.
- **Quests tab renamed Dungeons**, split into **Quests** (existing
  tracker + chains) and **Gold** sub-tabs (View dropdown).
  `/ffarm dungeons gold|quests`; `/ffarm quests` still works.
- **Dungeons > Gold:** estimated gold per full-clear run = coin +
  trash vendor + expected BoEs (AH, after cut) + disenchant value
  (counted only with Enchanting, else shown as potential). BoE/DE
  reprice from the active Auctionator/AHledger scan via
  representative items, modeled averages otherwise. **Party size**
  selector Solo/Duo/Trio/4/5: loot split per person, clear-time
  scaling, 5 runs/hr cap, per-person g/hr, feasibility note.
  Figures are modeled Classic-bracket estimates, not measured.
- **Coverage routes:** gathering routes regenerated as coverage
  paths - smoothed (simplify + corner rounding), optimized so
  node spawns sit within minimap tracking range (~90 yd) of the
  line; route detail shows node coverage % and loop time.
- **Route navigation:** joining a route targets the NEAREST point
  on the loop, the arrow follows the path segment by segment
  (no straight-line through terrain), and waypoints advance at
  tracking range or when passed - no exact waypoint contact, no
  cave detours. **Minimap route line** drawn while navigating
  (zoom/rotate aware, green next-point marker; Settings toggle
  "Minimap route").
- **Gathering session HUD:** nodes gathered + item counts + loot
  AH value + actual vs projected g/hr; button becomes
  **Next waypoint** for gathering (Target stays for mob farms).
- **HUD minimize/resize:** drag corner to scale (persisted);
  "-" minimizes to a compact bar (timer · est. gold so far ·
  actual g/hr), click bar or "+" to expand. State persists.
  `/ffarm hud min|reset`.
- **HUD Route to map:** redraws current farm/route pins+line and
  opens the world map to the farm zone, re-arming if cleared,
  without restarting the session.
- **HUD loot summary:** loot vendor/AH totals sit at the HUD
  bottom as a larger gold summary line with a divider, distinct
  from the item list.
- **Stop stops navigation:** HUD Stop (or `/ffarm stop`) ends
  the session AND stops navigation - arrow, minimap route and
  pins/route cleared. No close button; the minimize bar covers
  shrinking the HUD. `/ffarm hud show|hide|toggle` hides/restores
  the HUD without stopping the session (show also un-minimizes).
- **UI pass:** hover tooltips on tabs, buttons, dropdowns and
  HUD controls; search box placeholder + clear (x) button, Esc
  clears search; empty-state messages when filters/search match
  nothing; first-run hint until an AH scan backs the prices;
  Clear map greys out when nothing is pinned; count line shows
  live session status while farming.
- Retest: star a farm, check Favorites; Dungeons > Gold at Solo
  vs Party of 5; start a mining route mid-zone (joins nearest,
  minimap line visible, advance without touching waypoints);
  HUD minimize/expand, Stop clears navigation, Next waypoint,
  Route to map after
  `/ffarm clear`.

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
