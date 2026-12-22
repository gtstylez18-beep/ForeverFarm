-- ForeverFarmSubAreaRoutes.lua (v1.2.1) - sub-area gathering routes.
-- Mount Hyjal had NO node data in the reference set (QuestieDB Forever
-- ref_nodes has no Hyjal spawns), so no route was generated and the
-- modeled "Hyjal mining route" entry had coords={} - nothing to draw.
-- Hyjal routes below are hand-built coverage loops from published
-- Forever references (coords are zone %, estimated):
--   warcraftmaps.com/guides/mount-hyjal-farming (node counts, route
--   anchor coords: Tainted Foothills FP 55.1,82.5; Summit of Eternity
--   FP 68.6,44.1; Felblood Scar 46,73; Mourning's Rest 24,51;
--   Cradle of Tranquility 32,40; Dae'gun ridge 53,47; blighted field
--   62,31; eastern foothills 86.2,69.9; Elderwild edge 18,66;
--   below Shrine of Aviana 48,61; northern ridge 46,30; summit
--   slopes 80,30). Heavy Thorium 135 spawns, Rich Thorium 183,
--   Marefoil 37, Demonsage 57, Mountain Silversage 42, Dreamfoil 10.
--   bytetavern.com/wow-forever-heavy-thorium-farming (QuestieDB
--   Forever: 134 Heavy Thorium spots by subzone - Tainted Foothills
--   25, Dae'gun 24, Summit of Eternity 24, Felblood Scar/south road
--   17, Malorne's Retreat 15, Mourning's Rest 10, Cradle of
--   Tranquility 10, Shrine of Aviana 9; road does not close into a
--   circle, fly back between the two FPs).
-- Hyjal is therefore split per valuable area (the tester feedback), each
-- a short loop you can run alone or chain south->north. Waypoints are
-- coverage anchors, NOT node spawns: ride the line, Find Minerals /
-- Find Herbs shows nodes within ~90yd. gph/loop/coverage are modeled
-- estimates (Fel Crystal/Torbernite proc rate unpublished).
-- Other multi-area zones (Silithus hives, Winterspring, EPL,
-- Azshara, Un'Goro, Felwood) get sub-area variants DERIVED at load
-- from the generated full-zone route: waypoints/coords inside the
-- area box, re-looped around their centroid, value scaled. The
-- full-zone route stays as the long-session option.
ForeverFarmRoutes = ForeverFarmRoutes or { routes = {} }
ForeverFarmRoutes.routes = ForeverFarmRoutes.routes or {}
local routes = ForeverFarmRoutes.routes

local function add(r)
  r.trackYd = r.trackYd or 90
  r.path = r.path or r.waypoints
  r.coords = r.coords or r.waypoints
  r.level = r.level or 60
  routes[#routes + 1] = r
end

local HYJAL_FP_S = "Tainted Foothills (55.1, 82.5)"
local HYJAL_FP_N = "Summit of Eternity (68.6, 44.1)"
local function hyjalCounts(heavy, rich)
  return {
    { name = "Heavy Thorium Vein", count = heavy, val = 9000 },
    { name = "Rich Thorium Vein", count = rich, val = 11000 },
  }
end
local EST = "Estimated route (hand-built from published Forever coords; no Hyjal node data in reference set). "

-- Mount Hyjal mining, per valuable area (south -> north).
-- Friend's south loop (tester screenshot/chat 2026-12-21): fly to
-- Slow-fall NPC verified online 2026-12-21: Highfeather Maverick,
-- Shrine of Aviana 54.3,64.7, grants Aviana's Blessing of the
-- Feather (1-min Slow Fall, combat removes it) - method.gg Horn
-- of Ve'han guide + bindonforever.com Mount Hyjal guide/NPC page.
-- Tainted Foothills (first circle), follow the arrows west along
-- the south road past Felblood Scar, up the west side through
-- Malorne's Retreat / Mourning's Rest, loop the Cradle of
-- Tranquility lake, east to the Shrine of Aviana (circled end),
-- then the dotted leg: float/drop down southeast back to the
-- Tainted Foothills start and repeat. Waypoints approximate the
-- hand-drawn red line; the final southeast leg is the drop-down
-- reset, not a road.
add({ name = "Mount Hyjal mining — South loop (Tainted Foothills to Shrine)",
  zone = "Mount Hyjal", kind = "mining", prof = "Mining", mapID = 2482,
  gph = 32.0, loopMin = 13.0, coverage = 72, loopVal = 6.9,
  expHarvests = 13.0, nodes = 86, fp = HYJAL_FP_S,
  counts = hyjalCounts(86, 110),
  note = EST .. "Corrected by a tester's ride 2026-12-21 (green line): east through Tainted Foothills north edge, back west along the south edge, Shrine to Cradle northwest lane, down the west side. Friend's half-circle route: start at the bottom Tainted Foothills FP, follow the road hugging the edge west past Felblood Scar (nodes sit on the edge), up the west side through Malorne's Retreat and Mourning's Rest, loop the Cradle of Tranquility lake, then east to the Shrine of Aviana and its little diving board off the cliff. Talk to Highfeather Maverick (the harpy lady at the Shrine, 54.3, 64.7) for Aviana's Blessing of the Feather - 1 min Slow Fall, removed by combat - then float southeast back to the beginning and repeat. Covers the densest southern Heavy Thorium (Tainted 25 + Felblood/south road 17 + Malorne 15 + Mourning 10 + Cradle 10 + Shrine 9 spots); contested on busy layers. Friend reported a lucky 30 min (5 Arcane Crystals + 2 stacks Thorium, >100g/hr) - that is variance, not the modeled rate; quiet layer + procs decide it.",
  slowFall = "Talk to Highfeather Maverick at the Shrine of Aviana (54.3, 64.7) for Slow Fall (Aviana's Blessing of the Feather, 1 min, combat removes it) before the drop-down back to Tainted Foothills.",
  waypoints = { {55.1,82.5},{52,86},{56,87.5},{62,86.5},{68,84.5},{74,82},{80,79},{85,76},{88.5,73},{87,69.5},{82,68},{76,68.5},{70,67},{64,64.5},{58,62},{54.3,64.7},{50,59},{46,54.5},{42,50.5},{38,47},{34,44.5},{30.5,42},{28,39.5},{27.5,43},{30,46.5},{27,51},{24,57},{21.5,64},{20.5,71},{23,78},{27,83},{32,86.5},{38,88},{44,88.5},{49,87.5} } })
add({ name = "Mount Hyjal mining — Tainted Foothills & Felblood Scar",
  zone = "Mount Hyjal", kind = "mining", prof = "Mining", mapID = 2482,
  gph = 30.0, loopMin = 8.5, coverage = 70, loopVal = 4.3,
  expHarvests = 8.0, nodes = 42, fp = HYJAL_FP_S,
  counts = hyjalCounts(42, 55),
  note = EST .. "Densest Heavy Thorium in Hyjal (Tainted Foothills 25 + Felblood Scar/south road 17 spots). Quiet early area; circle the fel pools, eastern foothills out-and-back. Fly back / reverse at the end - Hyjal road is not a circle.",
  waypoints = { {55.1,82.5},{60,79},{66,75},{73,72},{79,70.5},{84,70.5},{82,75},{76,79.5},{69,83.5},{62,86.5},{55,88.5},{48,89},{43,87},{40.5,81},{41,74.5},{44,71.5},{48,71},{51.5,74},{53.5,78} } })
add({ name = "Mount Hyjal mining — Malorne's Retreat & Mourning's Rest",
  zone = "Mount Hyjal", kind = "mining", prof = "Mining", mapID = 2482,
  gph = 24.0, loopMin = 8.0, coverage = 65, loopVal = 3.2,
  expHarvests = 6.5, nodes = 25, fp = HYJAL_FP_S,
  counts = hyjalCounts(25, 34),
  note = EST .. "West side: Elderwild edge up to Mourning's Rest (15 + 10 Heavy spots). Mob-heavy graveyard; Fleshflayer Raveners slow with disease - skip Mourning's Rest if you cannot cure it. Pairs with the skinning beasts around Malorne's Retreat.",
  waypoints = { {38,76.5},{33,77.5},{27,76},{22.5,71},{20,64},{20.5,57},{23,51.5},{25.5,46.5},{29,43.5},{33,44},{35.5,48},{36,55},{36.5,62},{37.5,69} } })
add({ name = "Mount Hyjal mining — Cradle, Shrine of Aviana & Dae'gun",
  zone = "Mount Hyjal", kind = "mining", prof = "Mining", mapID = 2482,
  gph = 27.0, loopMin = 9.0, coverage = 68, loopVal = 4.1,
  expHarvests = 7.5, nodes = 43, fp = HYJAL_FP_N,
  counts = hyjalCounts(43, 56),
  note = EST .. "Central/north: Cradle of Tranquility lake, valley below Shrine of Aviana, Dae'gun demon camp hillsides (10 + 9 + 24 Heavy spots). Doomguards patrol Dae'gun; southern hillside is calmer. Demonsage lines the Dae'gun ridge if you also herb.",
  waypoints = { {30,40.5},{33,37.5},{37,38.5},{39,42},{40,47},{43,52},{46,57},{49,61},{52,63},{54.3,64.7},{53,62},{50,60},{47,56},{44,51},{41,46},{45,44},{49,46},{54,46.5},{59,45},{62,41},{62,35},{63,30},{58,27.5},{52,28.5},{46,30},{41,32.5},{35,35} } })
add({ name = "Mount Hyjal mining — Summit of Eternity (Nordrassil)",
  zone = "Mount Hyjal", kind = "mining", prof = "Mining", mapID = 2482,
  gph = 28.0, loopMin = 7.5, coverage = 72, loopVal = 3.5,
  expHarvests = 7.0, nodes = 24, fp = HYJAL_FP_N,
  counts = hyjalCounts(24, 38),
  note = EST .. "Summit plateau lap from the flight point (24 Heavy spots, 13 on north/east edges) through the blighted field. Shortest Hyjal loop; good when the south is crowded - run Hyjal backwards from here.",
  waypoints = { {68.6,44.1},{65,39},{62.5,34},{62,30},{66,26.5},{71,25.5},{76,27},{80.5,30.5},{83.5,35},{83,41},{79,45.5},{74,48.5},{69.5,49},{66.5,47} } })
add({ name = "Mount Hyjal mining — full circuit (south to Summit)",
  zone = "Mount Hyjal", kind = "mining", prof = "Mining", mapID = 2482,
  gph = 31.0, loopMin = 19.0, coverage = 71, loopVal = 9.8,
  expHarvests = 18.0, nodes = 134, fp = HYJAL_FP_S,
  counts = hyjalCounts(134, 183),
  note = EST .. "Whole-zone thorium circuit Tainted Foothills -> Summit of Eternity, then fly back (road does not close). Long session / low competition. Short on time: run one sub-area loop instead.",
  open = true, -- FP->FP, fly back; do not auto-close
  waypoints = { {55.1,82.5},{60,79},{66,75},{73,72},{79,70.5},{84,70.5},{82,75},{76,79.5},{69,83.5},{62,86.5},{55,88.5},{48,89},{43,87},{38,86},{32,84},{27,81},{23.5,76},{21.5,69},{20.5,62},{21.5,56},{24,51},{26,46},{29,43.5},{33,44},{37,45},{40,47},{43,52},{46,57},{49,61},{52,63},{54.3,64.7},{53,62},{50,60},{47,56},{44,51},{41,46},{45,44},{49,46},{54,46.5},{59,45},{62,41},{62,35},{63,30},{67,27},{72,26},{77,28},{81,32},{83,37},{81,42},{76,45.5},{71,46},{68.6,44.1} } })

-- Mount Hyjal herbalism, per fel-blighted patch.
local function hyjalHerbCounts(mare, demon, silver, dream)
  return {
    { name = "Marefoil", count = mare, val = 5500 },
    { name = "Demonsage", count = demon, val = 5000 },
    { name = "Mountain Silversage", count = silver, val = 1800 },
    { name = "Dreamfoil", count = dream, val = 4200 },
  }
end
add({ name = "Mount Hyjal herbalism — Felblood Scar",
  zone = "Mount Hyjal", kind = "herbalism", prof = "Herbalism", mapID = 2482,
  gph = 22.0, loopMin = 6.5, coverage = 75, loopVal = 2.4,
  expHarvests = 7.0, nodes = 40, fp = HYJAL_FP_S,
  counts = hyjalHerbCounts(12, 20, 6, 2),
  note = EST .. "Circle the fel pools clockwise (Demonsage east/north/west rims, Marefoil thickest south). Herbalism 300 for Marefoil/Demonsage.",
  waypoints = { {55.1,82.5},{52,86},{47,88.5},{43,87.5},{40.5,82},{41,75},{44,71.5},{48,71},{51.5,74},{53.5,78} } })
add({ name = "Mount Hyjal herbalism — Mourning's Rest & Cradle",
  zone = "Mount Hyjal", kind = "herbalism", prof = "Herbalism", mapID = 2482,
  gph = 21.0, loopMin = 7.0, coverage = 72, loopVal = 2.5,
  expHarvests = 7.0, nodes = 38, fp = HYJAL_FP_S,
  counts = hyjalHerbCounts(14, 10, 10, 4),
  note = EST .. "Densest Marefoil in Hyjal (14 of 37 spawns in Mourning's Rest), Silversage/Dreamfoil on the Malorne's Retreat road and around Cradle of Tranquility.",
  waypoints = { {38,76.5},{33,74},{28,68},{24.5,60},{24,53},{24.5,48},{27,44},{30.5,40.5},{34.5,38.5},{37.5,41},{37,47},{37.5,54},{38,62},{38,69} } })
add({ name = "Mount Hyjal herbalism — Dae'gun ridge & blighted field",
  zone = "Mount Hyjal", kind = "herbalism", prof = "Herbalism", mapID = 2482,
  gph = 20.0, loopMin = 6.0, coverage = 70, loopVal = 2.0,
  expHarvests = 6.0, nodes = 34, fp = HYJAL_FP_N,
  counts = hyjalHerbCounts(11, 27, 8, 2),
  note = EST .. "Demonsage lines the Dae'gun ridge; last Marefoil/Demonsage cluster in the blighted field north, ending at Summit of Eternity FP.",
  waypoints = { {47,47.5},{51,46.5},{55,45.5},{59,44},{61.5,39},{62,34},{62.5,29.5},{59,26.5},{64,26.5},{68,30},{70.5,35},{70,40},{68.6,44.1},{63,48},{57,49.5},{51,50} } })

-- Derived sub-area variants for other multi-area zones.
-- v1.2.12: corrected boxes/names + explicit overrides from parallel
-- route audit (route-fixes/batch3-derived.md, batch6 Felwood).
-- Old boxes misnamed/misplaced areas (Hive'Ashi box excluded the
-- hive, "Pestilent Scar (west)" covered Plaguewood, Irontree is
-- north not south) and margin=5 contaminated loops with neighbours.
local AREAS = {
  { zone = "Silithus", areas = {
    { "Hive'Ashi (north)", 32, 5, 55, 38, "Ooze-covered Rich Thorium in/around the hive; mine the outskirts, silithid swarm at the mouth." },
    { "Hive'Zora (west)", 12, 42, 40, 76, "West hive outskirts and cliff bases." },
    { "Hive'Regal (southeast)", 42, 66, 72, 100, "Southeast hive and Twilight camp edges." } } },
  { zone = "Winterspring", areas = {
    { "Everlook & Lake Kel'Theril", 32, 32, 78, 78, "Central loop around Everlook and the frozen lake." },
    { "Frostsaber Rock & Darkwhisper Gorge", 28, 0, 72, 40, "Northern cliffs; Darkwhisper Gorge is elite demon country on the Hyjal road." },
    { "Winterfall Village (east)", 58, 22, 100, 72, "Eastern ridge and Winterfall furbolg hills." } } },
  { zone = "Eastern Plaguelands", areas = {
    { "Light's Hope, Pestilent Scar & Noxious Glade (east)", 55, 28, 86, 78, "East end around Light's Hope Chapel and Pestilent Scar." },
    { "Northpass, Northdale & Zul'Mashar (north)", 38, 5, 80, 42, "Northern ridge and towers." },
    { "Plaguewood, Infectis Scar & Darrowshire (west)", 0, 15, 52, 82, "West scars, Plaguewood and Darrowshire." } } },
  { zone = "Azshara", areas = {
    { "North cliffs & Ravencrest", 30, 10, 95, 48, "All-Rich Thorium cliff bases along the north coast. Cliff-base out-and-back." },
    { "Central ruins", 15, 28, 80, 75, "Ruins in the middle of the zone." },
    { "Bay of Storms (south coast)", 25, 58, 70, 95, "Southern coast; some veins underwater - breathing help pays." } } },
  { zone = "Un'Goro Crater", areas = {
    { "West crater walls & tar pits", 15, 18, 48, 82, "Cliff bases and tar-pit edges; Living Essence mobs nearby." },
    { "Fire Plume Ridge & south-center", 32, 32, 72, 72, "Center ridge; elementals guard the best spots." },
    { "Marshal's Refuge & north tar pits", 28, 0, 82, 38, "North crater under Marshal's Refuge." } } },
  { zone = "Felwood", areas = {
    { "Jadefire Run, Irontree & Felpaw (north)", 22, 0, 88, 42, "Jadefire Run, Irontree Woods pond (south entrance) and Felpaw; Timbermaw tunnel mouth only." },
    { "Bloodvenom Falls, Jaedenar gate & Shatter Scar west road (central)", 22, 32, 82, 72, "Falls road, Jaedenar gate (not Shadow Hold), Shatter Scar west road." },
    { "Jadefire Glen, Deadwood & Morlos'Aran (south)", 22, 62, 88, 100, "Southern loop: Jadefire Glen, Deadwood Village, Morlos'Aran." } } },
}

-- Explicit corrected loops (crossings=0, max segment <=14 in audit).
local OVERRIDES = {
["Silithus|mining|Hive'Ashi (north)"] = { box = {32,5,55,38}, gph = 9.6, loopMin = 4,
  waypoints = {{41.1,14.4}, {37.7,17.2}, {32.2,23.1}, {32.5,28.1}, {44,29.4}, {47.8,29.4}, {49.1,23.7}, {40.9,21.3}, {45.8,13.8}} },
["Silithus|mining|Hive'Zora (west)"] = { box = {12,42,40,76}, gph = 8.4, loopMin = 4,
  waypoints = {{20.1,55}, {24.8,49.6}, {30.8,60.4}, {36.8,71.2}, {27.3,69.9}, {25,74.1}, {20.9,75.1}, {17.8,68}, {19.7,65.5}} },
["Silithus|mining|Hive'Regal (southeast)"] = { box = {42,66,72,100}, gph = 8.2, loopMin = 4,
  waypoints = {{48.9,86.9}, {57,90.8}, {62.1,78.4}, {64.3,73.2}, {54.1,75.7}, {44,78.2}} },
["Silithus|herbalism|West Silithus (ex-Hive'Zora)"] = { box = {12,42,48,82}, gph = 4.3, loopMin = 4.7,
  waypoints = {{16.9,70.7}, {16.5,78.1}, {23.8,74.5}, {27.7,68}, {31.6,61.4}, {38.7,63.8}, {45.8,66.3}, {44.4,57}, {43,47.6}, {41.7,42.5}, {34.2,44.6}, {26.8,46.8}, {21.9,58.8}} },
["Silithus|herbalism|South Silithus (ex-Hive'Regal)"] = { box = {12,58,72,100}, gph = 4.5, loopMin = 6.0,
  waypoints = {{16.9,70.7}, {16.5,78.1}, {20.1,83.8}, {32.3,79.9}, {44.5,75.9}, {56.7,72}, {67,80.2}, {65.2,71.3}, {62.6,63.8}, {58.2,58.6}, {52,62.5}, {45.8,66.3}, {38.7,63.8}, {31.6,61.4}, {27.7,68}, {23.8,74.5}} },
["Winterspring|mining|Frostsaber Rock & Darkwhisper Gorge"] = { box = {28,0,72,40}, gph = 16.2, loopMin = 5.5,
  waypoints = {{69.1,38.6}, {65.7,33.3}, {56.1,29.9}, {55.5,26.2}, {51.5,18.6}, {54.2,13.3}, {48.9,7.2}, {49.6,14.1}, {43.8,22.1}, {38.1,30}, {32.3,38}, {39.8,37.8}, {40.3,34.5}, {47.8,35.8}, {52.1,39.5}, {55.1,39.2}, {62.1,38.9}} },
["Winterspring|herbalism|Frostsaber Rock & Darkwhisper Gorge"] = { box = {28,0,72,40}, gph = 15.9, loopMin = 6.6,
  waypoints = {{42.5,36.9}, {32.2,38.3}, {30.8,35.5}, {40,26.2}, {49.1,17}, {49.6,7.8}, {56.4,15.4}, {50.9,22.7}, {60,24.5}, {65.1,29.5}, {67.7,38.9}, {59,34.9}, {50.4,30.9}} },
["Eastern Plaguelands|mining|Light's Hope, Pestilent Scar & Noxious Glade (east)"] = { box = {55,28,86,78}, gph = 4.8, loopMin = 4,
  waypoints = {{65.6,40.7}, {62.6,38.7}, {60.2,32.9}, {59.5,42}, {58.9,51.2}, {60.4,60.5}, {65.8,56.4}, {73.7,57.7}, {81.6,59}, {74.3,55}, {67,51}} },
["Eastern Plaguelands|herbalism|Light's Hope, Pestilent Scar & Noxious Glade (east)"] = { box = {55,28,86,78}, gph = 14.6, loopMin = 6.0,
  waypoints = {{61.9,29.8}, {63.5,31.2}, {72.4,34.1}, {71.1,42.2}, {69.7,50.3}, {72.2,57.4}, {81.6,59}, {74.1,68.7}, {73.7,72.9}, {65.4,65}, {62,62.5}, {58.1,59.5}, {59.4,49.6}, {60.6,39.7}} },
["Eastern Plaguelands|mining|Northpass, Northdale & Zul'Mashar (north)"] = { box = {38,5,80,42}, gph = 4.9, loopMin = 4,
  waypoints = {{53,22.8}, {55.4,22.4}, {59.1,16.1}, {63.9,21.9}, {60.2,32.9}, {62.6,38.7}, {65.6,40.7}, {57.5,40.7}, {49.5,40.7}, {51.2,31.8}} },
["Eastern Plaguelands|mining|Plaguewood, Infectis Scar & Darrowshire (west)"] = { box = {0,15,52,82}, gph = 4.9, loopMin = 5.4,
  waypoints = {{34,69.1}, {28.6,72.8}, {34,65}, {39.5,57.3}, {44.9,49.5}, {47.3,40.1}, {49.6,30.8}, {52,21.4}, {50.8,31.1}, {49.5,40.7}, {47.8,53.9}, {48.4,58}, {41,60.4}} },
["Eastern Plaguelands|herbalism|Plaguewood, Infectis Scar & Darrowshire (west)"] = { box = {0,15,52,82}, gph = 17.6, loopMin = 9.3,
  waypoints = {{25.3,59}, {13.6,54.6}, {14.9,41.1}, {16.1,27.6}, {15.1,25.9}, {18.6,26.1}, {23.1,30.7}, {32.5,26.4}, {42,22}, {45.2,23.2}, {41.4,31.9}, {40.1,40.5}, {34.8,43.1}, {43.5,45.5}, {45.7,45.2}, {51.9,56.7}, {40,58.8}, {33.6,60.3}, {30.8,63.5}, {28.7,72.3}, {23.3,72.9}, {24.7,67.8}} },
["Azshara|mining|North cliffs & Ravencrest"] = { box = {30,10,95,48}, gph = 8.8, loopMin = 7.6,
  waypoints = {{33.7,40.7}, {41.5,46.4}, {49.1,45.6}, {56.8,44.8}, {65.7,44}, {74.5,43.3}, {82.4,39.2}, {90.3,35.2}, {88.9,32.4}, {79.3,31.1}, {76.9,20.9}, {67.2,21}, {67.5,32}, {60.3,26.3}, {57.8,29.6}, {50.2,35.5}, {42.6,41.4}} },
["Azshara|mining|Central ruins"] = { box = {15,28,80,75}, gph = 8.4, loopMin = 9.0,
  waypoints = {{15.5,71.3}, {15,72.7}, {25.9,68.5}, {36.8,64.3}, {38,61}, {41.7,48.1}, {52,49.5}, {54.5,49.1}, {56.8,44.8}, {65.7,44}, {74.5,43.3}, {78.5,33.6}, {67.5,32}, {57.8,29.6}, {50.2,35.5}, {42.6,41.4}, {33.7,40.7}, {26.6,51.4}, {19.5,62}} },
["Azshara|herbalism|North cliffs & Ravencrest"] = { box = {30,10,95,48}, gph = 11.3, loopMin = 6.3,
  waypoints = {{38.9,41.2}, {37.2,46.6}, {46.7,45.9}, {56.3,45.3}, {65.8,44.6}, {70,38.1}, {74.2,31.6}, {78.8,21}, {67.5,22.4}, {56.6,26.1}, {55.3,27.4}, {53.2,30.8}, {46,25.5}, {43,23.4}, {41,30}} },
["Azshara|herbalism|Central ruins"] = { box = {15,28,80,75}, gph = 12.3, loopMin = 8.7,
  waypoints = {{38.9,41.2}, {37,47.9}, {32.4,49.7}, {26.6,54.4}, {22.7,57.8}, {18.9,63.9}, {16.2,70.1}, {15.2,73.5}, {28.1,73.4}, {41,73.3}, {47.8,73.7}, {53.8,64}, {59.8,54.3}, {65.8,44.6}, {73.9,33.7}, {63.6,32.2}, {53.2,30.8}, {41,30}} },
["Azshara|herbalism|Bay of Storms (south coast)"] = { box = {25,58,70,95}, gph = 11.1, loopMin = 4,
  waypoints = {{57.5,78.1}, {50.4,76.2}, {46.4,73.8}, {40.7,73.5}, {30.9,79.8}, {29.7,81.1}, {40.6,83.9}, {51.4,86.6}, {62.3,89.4}, {61,84.8}} },
["Un'Goro Crater|mining|Marshal's Refuge & north tar pits"] = { box = {28,0,82,38}, gph = 4.5, loopMin = 4.1,
  waypoints = {{67.3,15.8}, {62.7,18.2}, {54,12}, {45.2,5.8}, {50.1,15.5}, {55.1,25.2}, {60,34.9}, {63,33.4}, {75,32.2}, {70.7,21.8}} },
["Un'Goro Crater|herbalism|Marshal's Refuge & north tar pits"] = { box = {28,0,82,38}, gph = 8.9, loopMin = 5.9,
  waypoints = {{39.9,22.2}, {34.8,31.2}, {35,37.5}, {47.8,34.2}, {60.5,30.9}, {73.4,36.1}, {67.2,31.7}, {57.9,21.3}, {51,23.4}, {55.6,16.8}, {50.4,11.3}, {45.2,5.8}, {42.6,19.1}} },
["Un'Goro Crater|mining|Fire Plume Ridge & south-center"] = { box = {32,32,72,72}, gph = 4.2, loopMin = 4,
  waypoints = {{60.2,65.8}, {63.1,66.5}, {63.1,55.5}, {63,44.4}, {63,33.4}, {60,34.9}, {54,46.6}, {53.9,51.9}, {52.6,60}, {51.3,68}} },
["Un'Goro Crater|herbalism|Fire Plume Ridge & south-center"] = { box = {32,32,72,72}, gph = 8.8, loopMin = 6.4,
  waypoints = {{65.7,33.1}, {61.5,33.2}, {48.1,34.3}, {34.7,35.4}, {35,37.5}, {35.2,45.9}, {35.5,54.3}, {36.5,53.6}, {38.7,54.4}, {35.1,65.4}, {39.3,69.6}, {51.5,67.8}, {56.4,66.7}, {64.8,71}, {67.2,63}, {69.5,55.1}, {67.3,48.7}, {66.5,40.9}} },
["Un'Goro Crater|herbalism|West crater walls & tar pits"] = { box = {15,18,48,82}, gph = 9.0, loopMin = 7.1,
  waypoints = {{27.9,46.5}, {24.6,48.8}, {25,56.8}, {31.6,65.5}, {40.7,72.4}, {46.4,74.9}, {39.3,69.6}, {37.4,61.9}, {35.5,54.3}, {36.5,53.6}, {38.7,54.4}, {41.7,44.2}, {44.7,34.1}, {47.7,23.9}, {42.6,19.1}, {39.9,22.2}, {34.8,31.2}, {35,37.5}, {28.1,39.5}, {21.3,41.4}} },
["Felwood|herbalism|Jadefire & north Felwood"] = { box = {22,0,88,42}, gph = 10.2, loopMin = 4.2,
  waypoints = {{58.4,11.6}, {57.3,8.5}, {62.2,8.2}, {63.1,17.1}, {56.7,22.1}, {50.5,32.6}, {46.2,40.4}, {40.8,38.4}, {42.6,32.7}, {46.3,20.1}, {50.4,15.8}} },
["Felwood|herbalism|Central Felwood"] = { box = {22,32,82,72}, gph = 10.3, loopMin = 4,
  waypoints = {{42.5,67.1}, {39,58.4}, {39.8,49.4}, {38.8,45.1}, {41,41.6}, {42.6,32.7}, {50.1,33.6}, {46.2,40.9}, {45.1,46.7}, {43.8,56.9}} },
["Felwood|herbalism|Jadefire Run, Irontree & Felpaw (north)"] = { box = {22,0,88,42}, gph = 10.2, loopMin = 4.5,
  waypoints = { {42,27},{45,23},{48,27},{51,24},{54,20},{57,22},{60,20},{61,14},{63,9},{58,7.5},{52,9},{46,12},{42.5,15.5},{40.5,20},{40.5,25} } },
["Felwood|mining|Jadefire Run, Irontree & Felpaw (north)"] = { box = {22,0,88,42}, gph = 8.5, loopMin = 4.5,
  waypoints = { {42,27},{45,23},{48,27},{51,24},{54,20},{57,22},{60,20},{61,14},{63,9},{58,7.5},{52,9},{46,12},{42.5,15.5},{40.5,20},{40.5,25} } },
["Felwood|herbalism|Bloodvenom Falls, Jaedenar gate & Shatter Scar west road (central)"] = { box = {22,32,82,72}, gph = 10.2, loopMin = 4.5,
  waypoints = { {43,49.5},{42,55},{40,60},{37.5,65},{37,70},{40,72},{43,68},{44,61},{43.5,54},{44,47},{42.5,40},{41.5,34},{40.5,40},{40.5,46},{42,49} } },
["Felwood|mining|Bloodvenom Falls, Jaedenar gate & Shatter Scar west road (central)"] = { box = {22,32,82,72}, gph = 8.5, loopMin = 4.5,
  waypoints = { {43,49.5},{42,55},{40,60},{37.5,65},{37,70},{40,72},{43,68},{44,61},{43.5,54},{44,47},{42.5,40},{41.5,34},{40.5,40},{40.5,46},{42,49} } },
["Felwood|herbalism|Jadefire Glen, Deadwood & Morlos'Aran (south)"] = { box = {22,62,88,100}, gph = 10.2, loopMin = 4.5,
  waypoints = { {43,63},{40,68},{38,75},{40,82},{41,87},{45,90.5},{49,92},{53,88},{51.5,81},{48,75},{45,68} } },
["Felwood|mining|Jadefire Glen, Deadwood & Morlos'Aran (south)"] = { box = {22,62,88,100}, gph = 8.5, loopMin = 4.5,
  waypoints = { {43,63},{40,68},{38,75},{40,82},{41,87},{45,90.5},{49,92},{53,88},{51.5,81},{48,75},{45,68} } },
}
-- Loops dropped as duplicates/misnamed (see batch3 verdicts).
local DROP = {
  ["Silithus|herbalism|Hive'Ashi (north)"] = true,
  ["Silithus|herbalism|Hive'Zora (west)"] = true,
  ["Silithus|herbalism|Hive'Regal (southeast)"] = true,
  ["Azshara|mining|Central ruins"] = true,
  ["Eastern Plaguelands|mining|Plaguewood, Infectis Scar & Darrowshire (west)"] = true,
  ["Un'Goro Crater|mining|West crater walls & tar pits"] = true,
}

local function inBox(pt, a, margin)
  return pt[1] >= a[2] - margin and pt[1] <= a[4] + margin
     and pt[2] >= a[3] - margin and pt[2] <= a[5] + margin
end
local function filterPts(pts, a, margin)
  local out = {}
  for _, pt in ipairs(pts or {}) do
    if inBox(pt, a, margin) then out[#out + 1] = { pt[1], pt[2] } end
  end
  return out
end
local function loopOrder(pts)
  if #pts < 3 then return pts end
  local used, out = {}, { pts[1] }
  used[1] = true
  while #out < #pts do
    local last, best, bd = out[#out], nil, 1e9
    for i, p in ipairs(pts) do
      if not used[i] then
        local d = (p[1]-last[1])^2 + (p[2]-last[2])^2
        if d < bd then bd, best = d, i end
      end
    end
    used[best] = true; out[#out + 1] = pts[best]
  end
  local function dist(a, b) return math.sqrt((a[1]-b[1])^2 + (a[2]-b[2])^2) end
  local improved = true
  while improved do
    improved = false
    for i = 1, #out - 1 do
      for j = i + 2, #out do
        if not (i == 1 and j == #out) then
          local a, b = out[i], out[i + 1]
          local c, d = out[j], out[(j % #out) + 1]
          if dist(a, c) + dist(b, d) < dist(a, b) + dist(c, d) - 0.01 then
            local lo, hi = i + 1, j
            while lo < hi do out[lo], out[hi] = out[hi], out[lo]; lo = lo + 1; hi = hi - 1 end
            improved = true
          end
        end
      end
    end
  end
  return out
end
local function perimeter(pts)
  local total = 0
  for i, p in ipairs(pts or {}) do
    local q = pts[(i % #pts) + 1]
    total = total + math.sqrt((p[1]-q[1])^2 + (p[2]-q[2])^2)
  end
  return total
end
-- Subdivide long legs so nav/drawn line never chords >14 zone-%.
local function densify(pts)
  local out = {}
  for i, p in ipairs(pts) do
    out[#out + 1] = p
    local q = pts[(i % #pts) + 1]
    local d = math.sqrt((p[1]-q[1])^2 + (p[2]-q[2])^2)
    local steps = math.floor(d / 14)
    for s = 1, steps do
      out[#out + 1] = { p[1] + (q[1]-p[1]) * s / (steps + 1),
                        p[2] + (q[2]-p[2]) * s / (steps + 1) }
    end
  end
  return out
end

local parents = {}
for _, r in ipairs(routes) do
  if r.zone and r.kind and not parents[r.zone .. "|" .. r.kind] then
    parents[r.zone .. "|" .. r.kind] = r
  end
end
for _, def in ipairs(AREAS) do
  for _, kind in ipairs({ "mining", "herbalism" }) do
    local parent = parents[def.zone .. "|" .. kind]
    if parent and parent.waypoints then
      for _, a in ipairs(def.areas) do
        local key = def.zone .. "|" .. kind .. "|" .. a[1]
        if not DROP[key] then
          local ov = OVERRIDES[key]
          local box = ov and { a[1], ov.box[1], ov.box[2], ov.box[3], ov.box[4] } or a
          local wps = ov and ov.waypoints
            or densify(loopOrder(filterPts(parent.waypoints, a, 0)))
          local coords = filterPts(parent.coords, box, 0)
          if #wps >= 6 and #coords >= 8 then
            local frac = #coords / math.max(1, #(parent.coords or coords))
            local counts = {}
            for _, c in ipairs(parent.counts or {}) do
              counts[#counts + 1] = { name = c.name,
                count = math.max(1, math.floor(c.count * frac + 0.5)),
                val = c.val }
            end
            local perimRatio = perimeter(wps)
              / math.max(1, perimeter(parent.waypoints))
            add({ name = def.zone .. " " .. kind .. " — " .. a[1],
              zone = def.zone, kind = kind, prof = parent.prof,
              mapID = parent.mapID, fp = parent.fp,
              gph = ov and ov.gph or math.floor((parent.gph or 0)
                * (0.72 + 0.38 * frac) * 10 + 0.5) / 10,
              loopMin = ov and ov.loopMin or math.max(4,
                math.floor((parent.loopMin or 12) * perimRatio * 10 + 0.5) / 10),
              coverage = parent.coverage,
              loopVal = math.floor((parent.loopVal or 0) * frac * 10 + 0.5) / 10,
              expHarvests = math.floor((parent.expHarvests or 0) * frac * 10 + 0.5) / 10,
              nodes = #coords, counts = counts, waypoints = wps,
              coords = coords,
              note = "Sub-area loop from the full-zone " .. def.zone ..
                " " .. kind .. " route (same node data, shorter lap). " ..
                a[6] .. " Estimated sub-area loop - not terrain-verified." ..
                (def.zone == "Silithus" and kind == "mining"
                  and " Ooze-covered veins are inside the hive caves (elite silithids); this loop circuits cave mouths/outskirts - dive caves only with stealth/CC."
                  or "") })
          end
        end
      end
    end
  end
end
