# ForeverFarm — Tester TL;DR

WoW Forever farming companion. Free, no login, nothing automated (one click = one action).

**Which version?** This guide covers **v1.2.21**: Favorites, Dungeons Gold/Quests, Free Farm, custom routes (multi-lap optimization + step markers + Discord sharing), node counter, corpse-run navigation, route-line appearance, and HUD waypoint editing.

## Install (1 minute)
1. Download: https://github.com/gtstylez18-beep/ForeverFarm → green **Code** button → **Download ZIP** (or use the test zip you were sent)
2. Unzip, move the inner **ForeverFarm** folder into `Interface/AddOns/`
   - Correct: `Interface/AddOns/ForeverFarm/ForeverFarm.toc`
   - Wrong: `ForeverFarm/ForeverFarm/...` (nested = won't load)
3. Character screen → AddOns → ForeverFarm enabled + **Load out of date AddOns** checked
4. In game: chat says "ForeverFarm vX.Y.Z loaded". Open with the **minimap button** or `/ffarm`

## First-time setup (2 minutes)
- Open the Auction House and run a full scan with **Auctionator** or **AHledger**, then close the AH. Prices auto-refresh from whichever scan is newest. No scan = bundled estimates only.
- Open each of your **profession windows once** (incl. Mining/Herbalism) so it learns which recipes you already know.
- Open your **reputation pane once** so standings read correctly.

## What to test
- **Farms tab** — ranked gold farms for your class/professions/session length. *(1.2.14)* Click the **>** play button at the right of any row to start it instantly, or expand a row - **Start Farm / Route** buttons are now in an action bar at the TOP of the expanded row, no scrolling. Expand a row: drops, travel plan, value stack. **Start Farm** = target macro + map pins + session HUD. **Route** = gathering route line on the map (also on minimap *(1.2.8)*). Try the Type filter (Dungeon / Mining / Rotation) and Session length. *(1.2.8)* Click the **Name | Travel | g/hr** column headers to sort; star a farm to favorite it.
- **Favorites tab** *(1.2.8)* — your starred farms, same sorting/Start/Route.
- **Free Farm** *(1.2.8)* — header button or `/ffarm free`: HUD only, no route/nav, tracks kills/loot/nodes/AH value/actual g/hr while you do your own thing.
- **Node counter** *(1.2.8)* — every session HUD shows `Nodes: N (Mining x, Herb y, Skinning z)` + nodes/hr, also in the minimized bar and Stop summary. One vein tap counts once.
- **Quests tab** (v1.1.0) / **Dungeons tab** *(1.2.8)* — dungeon quests you haven't done, sorted by gold/XP left; *(1.2.8)* split into **Gold** (estimated coin/trash/BoE/disenchant per person, party-size selector) and **Quests** sub-tabs. Expand one: full prerequisite chain by name. **▶ Navigate to next quest** points the arrow at your next step and auto-advances when you turn it in.
- **Reps tab** — pick a faction: quests left, mob farms, turn-ins with cost. Navigate button works here too.
- **Profs tab** — *Craft with my mats*: what to craft vs sell raw from your bags. *Get recipes*: unknown recipes worth getting, filter by source (AH / vendor / reputation / quest / drop / trainer), Pins button navigates to the source.
- **Settings tab** — price source + scan ages, pin size, nav arrow size/color *(1.2.8)*, toggles.
- **Navigation arrow** — start any farm/quest nav and follow it; it should point the right way with distance + ETA, and *(1.2.8)* follow the route path instead of cutting straight across terrain.
- **Window** — drag bottom-right corner to resize; drag minimap button around the rim; right-click minimap button = Settings.

## Route color, learning + editing *(1.2.10 test zip; white default 1.2.19)*
- Route line defaults to white with a dark outline (map + minimap). Settings > Route color: White/Zygor (bright orange)/Green/Gold/Cyan/Magenta. Explicit picks stick across updates.
- **Route line appearance** *(1.2.20)* — Settings > Route line: presets, **Custom color...** color wheel (live, Cancel reverts), thickness 1-8px and opacity 10-100% sliders with preview. Applies to map/minimap/dots/arrows.
- **Route learning:** ride a pre-made route; on lap/Stop, if your path consistently deviates, a dialog suggests waypoint changes with old-vs-new map preview. Accept/Reject - nothing changes without Accept (unless you tick accept-all-future for that route). Expanded row shows refined runs + **Reset route**.
- **Edit waypoints** (route row, or **HUD Edit waypoints** button *(1.2.21)*): drag numbered dots, click line to add, right-click dot to delete, Undo, Save/Cancel. Minimap + arrow update live while editing and on Save/Cancel *(1.2.21)*. Save = refined override; Reset restores original.
- **HUD Add waypoint** *(1.2.21)*: inserts a waypoint at your current position into the active route (nearest segment order), saved immediately; chat confirms the point number. `/ffarm waypoint edit|add` + keybinds too.

## Custom routes (record + share) *(1.2.8)*
- **Record:** Farms tab **Record route** (or `/ffarm record start`), ride your loop - points drop every ~40 yd, **Add point** for manual ones - then **Stop & save**, name it, pick Mining/Herb/Mob/Free.
- **Multi-lap:** keep riding past your start point and it counts laps; saving after 2+ laps optimizes the line and prunes one-off node detours (save dialog shows pruned count).
- **Markers:** **Add marker** on the recording bar at NPC / Slow Fall / flight / portal spots, pick a type + label. They show on map/minimap, the nav arrow calls them out, and they export with the route.
- Your route shows under Farms **Custom (N)** *(1.2.13)* (count = your recorded/imported routes; Favorites > Custom = starred ones): star it, Start Farm, follow the line/minimap/nav like a built-in route.
- **Share to Discord** *(1.2.13)*: expand the route → **Export** → **Copy for Discord** (selects the message, Ctrl+C) → paste in Discord. It posts the route name, zone/kind/author, and the route code in a code block. **Raw string** button if you want just the code.
- **Import from Discord** *(1.2.13)*: copy a friend's whole Discord message, Farms **Import route** (or `/ffarm import`), paste it all in — the addon finds the `FFROUTE2:...` code itself and ignores the rest. Bare codes and old FFROUTE1 strings still work. *(1.2.14)* Import box focus fixed - it grabs focus on open, click the bordered box if needed; Escape unfocuses without closing.
- The favorite **star is at the far left** of each farm row *(1.2.13)*; column headers (star | Name | Travel | g/hr) click to sort on Farms/Favorites/Custom and every other list.
- Rename/Delete are in the expanded row too. g/hr shows 0 until you run it - the session HUD measures your actual.

## Corpse run *(1.2.18)*
- Die mid-session/route: arrow says **Run back to your body** with a
  red minimap/world-map marker; route pauses, timer keeps running,
  HUD counts deaths. Resurrect and the route resumes at the nearest
  point. Spirit-healer/instance resurrects resume too.

## Your data survives updates *(1.2.17)*
- Custom routes, favorites, settings and refined routes are saved on your **account** (SavedVariables in the `WTF` folder), not in the addon folder. Updating = replace `Interface/AddOns/ForeverFarm`; your stuff stays. Don't delete `WTF/Account/<ACCOUNT>/SavedVariables/ForeverFarm.lua`.
- **Settings > Data**: **Export data** gives a copyable `FFDATA1:` backup string (save it anywhere); **Import data** restores it (also moves data to another account); **Restore backup** undoes the last import/reset; resets ask first and back up. `/ffarm data export|import|restore` too.

## Useful commands
- `/ffarm` panel · `/ffarm quests|reps|profs|settings` jump to tab
- `/ffarm free` Free Farm session *(1.2.8)*
- `/ffarm record start|point|marker|stop` custom route · `/ffarm import` paste a friend's Discord route message *(1.2.13)*
- `/ffarm data export|import|restore` backup/restore all data *(1.2.17)*
- `/ffarm clear` clear pins/route/nav · `/ffarm minimap reset` if button gets lost
- `/ffarm size reset` window size · `/ffarm prices` price source debug

## If something breaks
1. Type `/console scriptErrors 1`, then `/reload`
2. Screenshot the Lua error (message + file/line) and send it over
3. Also helpful: screenshot of anything ugly, overlapping, or confusing, and note your class/professions and addon version

## Notes
- Prices are only as fresh as your last AH scan — scan before judging rankings.
- Gold/hour figures are estimates (drop rates + prices), not guarantees.
- Update by replacing the whole ForeverFarm folder with the new download, then `/reload`. Your settings/sessions are kept.
