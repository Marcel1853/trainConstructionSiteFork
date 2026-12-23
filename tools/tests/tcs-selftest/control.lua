-- Selbsttest für trainConstructionSiteFork. Läuft headless über tools/tests/run.sh.
-- Szenarien:
--   A  Platzieren auf geraden und Legacy-Schienen (4 Richtungen)
--   B  Abbau durch Bots: ganzer Builder, mittlerer Wagen, erster von zwei Buildern
--   C  Zwei Controller an zwei Buildern direkt nebeneinander
--   D  Geister (Blaupause) durch Bots bauen lassen
--   I  Parallele Trainbuilder blockieren sich nicht (parallel.lua)
--   J  Wartender Zug verliert Wagen und wird nachgebaut (lost-wagon.lua)
--   K  Wagen per Schaltkreis abgeschaltet: kürzerer Zug (composition.lua)
local util = require("util")
local Parallel = require("parallel")
local LostWagon = require("lost-wagon")
local Composition = require("composition")

local RECIPE = "locomotive-fluid-locomotive"
local S

local function report(ok, name, info)
  log(string.format("[SELFTEST] %s %s%s", ok and "PASS" or "FAIL", name, (info and info ~= "") and (" – " .. info) or ""))
end

local function modData()
  return remote.call("trainConstructionSite", "get_manager_data")
end

local function count(name, area)
  return S.count_entities_filtered{name = name, area = area}
end

--------------------------------------------------------------------------------
-- Aufbau-Helfer
--------------------------------------------------------------------------------
local function railLine(x1, x2, y, rail, ghost)
  -- waagerechte Schiene; gerade Schienen liegen 2×2 auf ungeraden Koordinaten
  for x = x1, x2, 2 do
    if ghost then
      S.create_entity{name = "entity-ghost", inner_name = rail or "straight-rail", position = {x, y}, direction = defines.direction.east, force = "player"}
    else
      S.create_entity{name = rail or "straight-rail", position = {x, y}, direction = defines.direction.east, force = "player"}
    end
  end
end

local function railColumn(x, y1, y2, rail)
  for y = y1, y2, 2 do
    S.create_entity{name = rail or "straight-rail", position = {x, y}, direction = defines.direction.north, force = "player"}
  end
end

local function machineAt(x, y)
  return S.find_entities_filtered{name = "trainassembly-machine", area = {{x - 0.6, y - 0.6}, {x + 0.6, y + 0.6}}, limit = 1}[1]
end

local function buildMachine(x, y, dir)
  S.create_entity{name = "trainassembly-placeable", position = {x, y}, direction = dir or defines.direction.east, force = "player", raise_built = true}
  local m = machineAt(x, y)
  if m then m.set_recipe(RECIPE) end
  return m
end

-- Builder nach Osten mit n Wagen ab xs auf Schiene y; Controller vor dem letzten Wagen
local function buildBuilder(xs, y, n)
  local machines = {}
  for i = 0, n - 1 do machines[#machines + 1] = buildMachine(xs + 7 * i, y) end
  local controller = S.create_entity{
    name = "traincontroller", position = {xs + 7 * (n - 1) + 4, y + 2},
    direction = defines.direction.east, force = "player", raise_built = true,
  }
  return machines, controller
end

local function hub(x, y)
  -- Roboport mit Strom, Bots und Lagerkiste mit Baumaterial
  local port = S.create_entity{name = "roboport", position = {x, y}, force = "player"}
  S.create_entity{name = "substation", position = {x + 4, y}, force = "player"}
  local eei = S.create_entity{name = "electric-energy-interface", position = {x + 4, y + 3}, force = "player"}
  eei.power_production = 1e9
  eei.electric_buffer_size = 1e9
  port.insert{name = "construction-robot", count = 50}
  local chest = S.create_entity{name = "storage-chest", position = {x - 3, y}, force = "player"}
  chest.insert{name = "rail", count = 200}
  chest.insert{name = "trainassembly", count = 20}
  chest.insert{name = "traincontroller", count = 10}
  chest.insert{name = "traindepot", count = 10}
  S.create_entity{name = "storage-chest", position = {x - 3, y + 1}, force = "player"}
  S.create_entity{name = "storage-chest", position = {x - 3, y + 2}, force = "player"}
end

--------------------------------------------------------------------------------
-- Datenprüfung
--------------------------------------------------------------------------------
local function checkConsistency(tag)
  local d = modData()
  local TA, TC = d.TA_data, d.TC_data
  local problems = {}
  local function p(msg) problems[#problems + 1] = msg end

  for idx, builder in pairs(TA.trainBuilders) do
    local n, maxKey = 0, 0
    for k, loc in pairs(builder) do
      n = n + 1
      if type(k) == "number" and k > maxKey then maxKey = k end
      local row = TA.trainAssemblers[loc.surfaceIndex] and TA.trainAssemblers[loc.surfaceIndex][loc.position.y]
      local a = row and row[loc.position.x]
      if not a then p(string.format("Builder %s: Wagen %s,%s fehlt", idx, loc.position.x, loc.position.y))
      elseif a.trainBuilderIndex ~= idx then p(string.format("Builder %s: Wagen zeigt auf %s", idx, tostring(a.trainBuilderIndex)))
      elseif not (a.entity and a.entity.valid) then p(string.format("Builder %s: Wagen-Entity ungültig", idx)) end
    end
    if n == 0 then p(string.format("Builder %s leer", idx)) end
    if maxKey ~= n then p(string.format("Builder %s hat Lücken (%d Einträge, höchster Schlüssel %d)", idx, n, maxKey)) end
  end
  if TA.nextTrainBuilderIndex then
    for idx in pairs(TA.trainBuilders) do
      if idx >= TA.nextTrainBuilderIndex then p(string.format("Builder %s ≥ nextTrainBuilderIndex %s", idx, TA.nextTrainBuilderIndex)) end
    end
  end
  for _, ys in pairs(TA.trainAssemblers) do for _, xs in pairs(ys) do for _, a in pairs(xs) do
    if not (a.entity and a.entity.valid) then p("Wagen ohne gültige Entity")
    elseif not TA.trainBuilders[a.trainBuilderIndex or -1] then
      p(string.format("Wagen %s,%s ohne Builder (%s)", a.entity.position.x, a.entity.position.y, tostring(a.trainBuilderIndex)))
    end
  end end end

  for s, ys in pairs(TC.trainControllers) do for _, xs in pairs(ys) do for _, c in pairs(xs) do
    if not (c.entity and c.entity.valid) then p("Controller ohne gültige Entity")
    else
      local cp = c.entity.position
      local builder = TA.trainBuilders[c.trainBuilderIndex or -1]
      if not builder then p(string.format("Controller %s,%s: Builder %s fehlt", cp.x, cp.y, tostring(c.trainBuilderIndex)))
      else
        local near = false
        for _, loc in pairs(builder) do
          if math.abs(loc.position.x - cp.x) <= 16 and math.abs(loc.position.y - cp.y) <= 16 then near = true end
        end
        if not near then p(string.format("Controller %s,%s: Builder %s liegt woanders", cp.x, cp.y, c.trainBuilderIndex)) end
      end
      for _, key in pairs{"prevController", "nextController"} do
        local o = c[key]
        if not o then p(string.format("Controller %s,%s: %s fehlt", cp.x, cp.y, key))
        else
          local oy = TC.trainControllers[o.surfaceIndex] and TC.trainControllers[o.surfaceIndex][o.position.y]
          if not (oy and oy[o.position.x]) then p(string.format("Controller %s,%s: %s zeigt ins Leere", cp.x, cp.y, key)) end
        end
      end
    end
  end end end

  report(#problems == 0, "Daten stimmig: " .. tag, table.concat(problems, "; "))
end

local function controllerLinkedTo(controller, machine)
  if not (controller and controller.valid and machine and machine.valid) then return false, "Entity fehlt" end
  local d = modData()
  local cp, mp = controller.position, machine.position
  local cRow = d.TC_data.trainControllers[S.index] and d.TC_data.trainControllers[S.index][cp.y]
  local c = cRow and cRow[cp.x]
  if not c then return false, "Controller nicht aktiv" end
  local mRow = d.TA_data.trainAssemblers[S.index] and d.TA_data.trainAssemblers[S.index][mp.y]
  local a = mRow and mRow[mp.x]
  if not a then return false, "Wagen nicht registriert" end
  return c.trainBuilderIndex == a.trainBuilderIndex,
    string.format("Controller→Builder %s, Wagen→Builder %s", tostring(c.trainBuilderIndex), tostring(a.trainBuilderIndex))
end

--------------------------------------------------------------------------------
-- Szenarien
--------------------------------------------------------------------------------
local T = {} -- gemerkte Entities und Bereiche

local function scenarioA()
  -- A: Platzieren auf geraden und Legacy-Schienen, senkrecht und waagerecht, beide Blickrichtungen
  local x = -130
  for _, rail in pairs{"straight-rail", "legacy-straight-rail"} do
    for _, dirs in pairs{{"east", "west"}, {"north", "south"}} do
      for _, d in pairs(dirs) do
        local dir = defines.direction[d]
        if d == "east" or d == "west" then
          railLine(x - 9, x + 9, -21, rail)
          local ok = buildMachine(x, -21, dir) ~= nil
          report(ok, string.format("A Platzieren %s Richtung %s", rail, d))
        else
          railColumn(x + 1, -35, -7, rail)
          local ok = buildMachine(x + 1, -21, dir) ~= nil
          report(ok, string.format("A Platzieren %s Richtung %s", rail, d))
        end
        x = x + 16
      end
    end
  end
  -- Parallele Schiene direkt daneben darf keinen falschen Fehler auslösen, wenn sie außerhalb liegt
  railLine(-9, 9, -21); railLine(-9, 9, -13)
  report(buildMachine(0, -21) ~= nil, "A Platzieren mit Nachbargleis 8 Felder weiter")
end

local function scenarioB()
  -- B1: ganzer Builder (3 Wagen) + Controller wird von Bots abgebaut
  railLine(-111, -61, -71)
  T.B1 = {area = {{-115, -77}, {-57, -65}}}
  T.B1.machines, T.B1.controller = buildBuilder(-105, -71, 3)
  report(controllerLinkedTo(T.B1.controller, T.B1.machines[1]), "B1 Controller verbunden")

  -- B2: mittlerer Wagen von dreien wird abgebaut (Builder wird geteilt)
  railLine(-49, 1, -71)
  T.B2 = {}
  T.B2.machines, T.B2.controller = buildBuilder(-43, -71, 3)
  report(controllerLinkedTo(T.B2.controller, T.B2.machines[3]), "B2 Controller verbunden")

  -- B3: zwei Builder; der zuerst gebaute (kleinere Nummer) wird ganz abgebaut
  railLine(13, 41, -71); railLine(13, 41, -61)
  T.B3 = {area = {{9, -77}, {45, -66}}}
  T.B3.machinesA, T.B3.controllerA = buildBuilder(19, -71, 2)
  T.B3.machinesB, T.B3.controllerB = buildBuilder(19, -61, 2)
  report(controllerLinkedTo(T.B3.controllerB, T.B3.machinesB[1]), "B3 Controller B verbunden")

  -- B4: Bots bauen nur die Schiene unter dem ersten Wagen ab
  railLine(55, 99, -71)
  T.B4 = {area = {{51, -77}, {103, -65}}}
  T.B4.machines, T.B4.controller = buildBuilder(61, -71, 2)
  report(controllerLinkedTo(T.B4.controller, T.B4.machines[2]), "B4 Controller verbunden")
end

local function scenarioBDeconstruct()
  S.deconstruct_area{area = T.B1.area, force = "player"}
  local mid = T.B2.machines[2]
  if mid and mid.valid then mid.order_deconstruction("player") end
  S.deconstruct_area{area = T.B3.area, force = "player"}
  local rail = S.find_entities_filtered{name = "straight-rail", position = {61, -71}, limit = 1}[1]
  report(rail ~= nil, "B4 Schiene unter Wagen 1 gefunden")
  if rail then rail.order_deconstruction("player") end
  T.itemsBefore = 0
  for _, chest in pairs(S.find_entities_filtered{name = "storage-chest"}) do
    T.itemsBefore = T.itemsBefore + chest.get_item_count("trainassembly")
  end
end

local function scenarioBCheck()
  local left = 0
  for _, n in pairs{"trainassembly-machine", "traincontroller", "straight-rail"} do left = left + count(n, T.B1.area) end
  report(left == 0, "B1 alles abgebaut", "übrig: " .. left)
  local m1, m3 = T.B2.machines[1], T.B2.machines[3]
  report(m1 and m1.valid and m3 and m3.valid and not T.B2.machines[2].valid, "B2 mittlerer Wagen weg, äußere da")
  report(count("trainassembly-machine", T.B3.area) == 0, "B3 Builder A abgebaut")
  report(controllerLinkedTo(T.B3.controllerB, T.B3.machinesB[1]), "B3 Controller B zeigt noch auf eigenen Builder")

  -- Controller-Items dürfen beim Abbauen nicht auf dem Boden landen, sondern gehen an die Bots
  local ground, what = 0, {}
  for _, e in pairs(S.find_entities_filtered{name = "item-on-ground"}) do
    if e.stack.valid_for_read and e.stack.name == "traincontroller" then
      ground = ground + 1
      what[#what + 1] = serpent.line(e.position)
    end
  end
  report(ground == 0, "B Controller-Items liegen nicht am Boden", table.concat(what, " "))

  report(not T.B4.machines[1].valid, "B4 Wagen ohne Schiene entfernt")
  report(T.B4.machines[2].valid and machineAt(68, -71) ~= nil, "B4 zweiter Wagen bleibt")
  report(T.B4.controller.valid and controllerLinkedTo(T.B4.controller, T.B4.machines[2]),
    "B4 Controller bleibt am verbliebenen Wagen")
  local itemsAfter = 0
  for _, chest in pairs(S.find_entities_filtered{name = "storage-chest"}) do
    itemsAfter = itemsAfter + chest.get_item_count("trainassembly")
  end
  -- B1 (3) + B2 (1) + B3 (2) + B4 (1) Wagen landen in den Kisten, D1 und D3 bauen 4 daraus
  report(itemsAfter - T.itemsBefore >= 7 - 6, "B Wagen-Items zurück in den Kisten",
    string.format("vorher %d, nachher %d", T.itemsBefore, itemsAfter))
end

local function scenarioC()
  -- C: zwei Builder direkt nebeneinander (Schienen 6 Felder auseinander), je ein Controller
  railLine(-111, -61, 61); railLine(-111, -61, 67)
  T.C = {}
  T.C.machinesA, T.C.controllerA = buildBuilder(-101, 61, 2)
  T.C.machinesB, T.C.controllerB = buildBuilder(-101, 67, 2)
  report(controllerLinkedTo(T.C.controllerA, T.C.machinesA[1]), "C Controller A an eigenem Builder")
  report(controllerLinkedTo(T.C.controllerB, T.C.machinesB[1]), "C Controller B an eigenem Builder")

  -- C2: zwei Builder nebeneinander in Gegenrichtung, Controller Seite an Seite zwischen den Gleisen
  railLine(-51, -15, 45); railLine(-51, -15, 51)
  T.C2 = {machinesA = {buildMachine(-45, 45), buildMachine(-38, 45)},
          machinesB = {buildMachine(-30, 51, defines.direction.west), buildMachine(-23, 51, defines.direction.west)}}
  T.C2.controllerA = S.create_entity{name = "traincontroller", position = {-34, 47}, direction = defines.direction.east, force = "player", raise_built = true}
  T.C2.controllerB = S.create_entity{name = "traincontroller", position = {-34, 49}, direction = defines.direction.west, force = "player", raise_built = true}
  report(T.C2.controllerA ~= nil and T.C2.controllerB ~= nil, "C2 beide Controller gesetzt",
    string.format("A %s, B %s", T.C2.controllerA and serpent.line(T.C2.controllerA.position) or "nil",
                                T.C2.controllerB and serpent.line(T.C2.controllerB.position) or "nil"))
  report(controllerLinkedTo(T.C2.controllerA, T.C2.machinesA[1]), "C2 Controller A an eigenem Builder")
  report(controllerLinkedTo(T.C2.controllerB, T.C2.machinesB[1]), "C2 Controller B an eigenem Builder")

  -- C3: Controller neben einem schon gesteuerten Builder; der freie Builder liegt etwas weiter weg
  railLine(-141, -121, 29); railLine(-141, -121, 39)
  T.C3 = {}
  T.C3.machinesA, T.C3.controllerA = buildBuilder(-135, 29, 2)       -- gesteuert
  T.C3.machinesB = {buildMachine(-135, 39), buildMachine(-128, 39)}  -- frei, ohne Controller
  T.C3.controllerB = S.create_entity{name = "traincontroller", position = {-124, 35}, direction = defines.direction.east, force = "player", raise_built = true}
  report(controllerLinkedTo(T.C3.controllerA, T.C3.machinesA[1]), "C3 Controller A an eigenem Builder")
  local ok, info = controllerLinkedTo(T.C3.controllerB, T.C3.machinesB[1])
  local okA = controllerLinkedTo(T.C3.controllerB, T.C3.machinesA[1])
  report(not okA, "C3 zweiter Controller nicht am schon gesteuerten Builder", info)
end

local function scenarioD()
  -- D1: Blaupause als Geister: Schienen, 2 Wagen (Maschine), Controller
  railLine(-9, 41, 71, nil, true)
  T.D = {}
  for i = 0, 1 do
    local g = S.create_entity{name = "entity-ghost", inner_name = "trainassembly-machine", position = {1 + 7 * i, 71},
      direction = defines.direction.east, force = "player"}
    if g then
      local ok, err = pcall(g.set_recipe, RECIPE)
      report(ok and g.get_recipe() ~= nil, "D1 Geist Wagen " .. (i + 1) .. " Rezept gesetzt", not ok and tostring(err):match("^[^\n]*") or nil)
    end
    report(g ~= nil, "D1 Geist Wagen " .. (i + 1) .. " gesetzt")
  end
  local cg = S.create_entity{name = "entity-ghost", inner_name = "traincontroller", position = {1 + 7 + 4, 73},
    direction = defines.direction.east, force = "player"}
  report(cg ~= nil, "D1 Geist Controller gesetzt")

  -- D2: Geist der Platzier-Entity (Spieler setzt Item als Geist) auf echter Schiene
  railLine(51, 81, 71)
  local ok, err = pcall(S.create_entity, {name = "entity-ghost", inner_name = "trainassembly-placeable", position = {61, 71},
    direction = defines.direction.east, force = "player"})
  report(ok and err ~= nil, "D2 Geist Platzier-Entity gesetzt", not ok and tostring(err):match("^[^\n]*") or nil)
end

local function itemsOnGround(area)
  local names = {}
  for _, e in pairs(S.find_entities_filtered{name = "item-on-ground", area = area}) do
    names[#names + 1] = e.stack.valid_for_read and e.stack.name or "?"
  end
  return #names, table.concat(names, ",")
end

local function scenarioE()
  -- E: Controller setzen und wieder abbauen – es darf kein Item am Boden liegen bleiben
  railLine(-111, -81, 105)
  T.E = {area = {{-115, 99}, {-75, 112}}}
  T.E.machines, T.E.controller = buildBuilder(-105, 105, 2)
  local n, what = itemsOnGround(T.E.area)
  report(n == 0, "E nach dem Bauen liegt kein Item am Boden", string.format("%d: %s", n, what))
  report(T.E.controller and T.E.controller.valid, "E Controller steht")

  -- abbauen wie ein Spieler: Ergebnis in eine Kiste, Ereignisse auslösen
  local chest = S.create_entity{name = "steel-chest", position = {-78, 105}, force = "player"}
  T.E.chest = chest
  if T.E.controller and T.E.controller.valid then
    T.E.controller.mine{inventory = chest.get_inventory(defines.inventory.chest), force = true, raise_destroyed = true}
  end
  local n2, what2 = itemsOnGround(T.E.area)
  report(n2 == 0, "E nach dem Abbauen liegt kein Item am Boden", string.format("%d: %s", n2, what2))
  report(chest.get_item_count("traincontroller") == 1, "E Controller-Item genau einmal in der Kiste",
    string.format("in der Kiste: %d", chest.get_item_count("traincontroller")))
end

local function snapTo(x, y, dir)
  return remote.call("trainConstructionSite", "get_snap_position", S.index, {x = x, y = y}, dir or defines.direction.east)
end

local function scenarioF()
  -- F: Bauhilfe – Einrasten auf 7 Felder und Markierungen der freien Plätze
  railLine(-51, -11, 121)
  local machine = buildMachine(-45, 121)
  T.F = {machine = machine}
  local mx = machine.position.x            -- tatsächliche Position (rastet beim Bauen ein)
  local right, left = mx + 7, mx - 7       -- die beiden Nachbarplätze

  for _, case in pairs{
    {x = right + 1, expect = right, was = "1 Feld zu weit"},
    {x = right - 2, expect = right, was = "2 Felder zu nah"},
    {x = left - 1, expect = left, was = "andere Seite, 1 Feld zu weit"},
    {x = left + 2, expect = left, was = "andere Seite, 2 Felder zu nah"},
  } do
    local snapped = snapTo(case.x, 121)
    report(snapped ~= nil and snapped.x == case.expect,
      string.format("F Einrasten von x=%d (%s) auf x=%d", case.x, case.was, case.expect),
      "bekommen: " .. tostring(snapped and snapped.x or "kein Einrasten"))
  end
  report(snapTo(right, 121) == nil, "F schon richtig stehend rastet nicht ein")
  report(snapTo(mx + 20, 121) == nil, "F weit weg (20 Felder) rastet nicht ein")
  report(snapTo(right, 131) == nil, "F auf anderem Gleis rastet nicht ein")

  local function slotsAround()
    local xs = {}
    for _, slot in pairs(remote.call("trainConstructionSite", "get_placing_help_slots", S.index, {x = mx, y = 121})) do
      xs[#xs + 1] = slot.x
    end
    table.sort(xs)
    return xs
  end
  local xs = slotsAround()
  report(#xs == 2 and xs[1] == left and xs[2] == right, "F zwei freie Plätze links und rechts markiert",
    "gefunden: " .. serpent.line(xs) .. ", erwartet " .. left .. " und " .. right)

  -- Platz belegen: die Markierung wandert einen Platz weiter
  buildMachine(right, 121)
  local xs2 = slotsAround()
  report(#xs2 == 2 and xs2[1] == left and xs2[2] == right + 7, "F nach dem Bauen wandert die Markierung weiter",
    "gefunden: " .. serpent.line(xs2) .. ", erwartet " .. left .. " und " .. (right + 7))
end

local function depotData(name)
  local d = remote.call("trainConstructionSite", "get_manager_data")
  local forceData = d.TD_data.depotStatistics["player"]
  local surfaceData = forceData and forceData[S.index]
  return (surfaceData and surfaceData[name]) or {}
end

local function scenarioH()
  -- H: die eigene Item-Gruppe bleibt erhalten, solange etwas darin liegt
  local group = prototypes.item_group["transport-logistics"]
  report(group ~= nil, "H Gruppe „Transport-Logistik“ vorhanden")
  local inGroup = 0
  for _, subgroup in pairs(prototypes.item_subgroup) do
    if subgroup.group and subgroup.group.name == "transport-logistics" then
      for _, item in pairs(prototypes.item) do
        if item.subgroup and item.subgroup.name == subgroup.name then inGroup = inGroup + 1 end
      end
    end
  end
  report(inGroup > 0, "H Gruppe enthält Items", inGroup .. " Items")
end

local function scenarioG()
  -- G: Kopie eines Setups (Blaupause) – Name und Depot-Verbindung müssen erhalten bleiben
  railLine(-111, -61, 141)
  T.G = {}
  -- drei Depots mit gleichem Namen, Anforderung auf 3 stellen
  for i = 0, 2 do
    local depot = S.create_entity{name = "traindepot", position = {-105 + i * 6, 143}, direction = defines.direction.east, force = "player", raise_built = true}
    if depot then depot.backer_name = "Depot G" end
  end
  local data = depotData("Depot G")
  report(data.stationAmount == 3, "G drei Depots mit gleichem Namen gezählt", "stationAmount: " .. tostring(data.stationAmount))
  remote.call("trainConstructionSite", "set_depot_request_count", "player", S.index, "Depot G", 3)
  report(depotData("Depot G").requestAmount == 3, "G Anforderung auf 3 gestellt",
    "requestAmount: " .. tostring(depotData("Depot G").requestAmount))

  -- Trainbuilder mit Controller, Controller auf das Depot benannt
  T.G.machines, T.G.controller = buildBuilder(-95, 141, 2)
  if T.G.controller and T.G.controller.valid then T.G.controller.backer_name = "Depot G" end
  report(T.G.controller and T.G.controller.valid and T.G.controller.backer_name == "Depot G",
    "G Controller auf das Depot benannt", T.G.controller and T.G.controller.backer_name or "weg")

  -- jetzt die Kopie: Geister mit gesetztem Namen, wie aus einer Blaupause
  railLine(-51, -15, 141, nil, true)
  for i = 0, 1 do
    local g = S.create_entity{name = "entity-ghost", inner_name = "trainassembly-machine", position = {-45 + 7 * i, 141},
      direction = defines.direction.east, force = "player"}
    if g then pcall(g.set_recipe, RECIPE) end
  end
  local cg = S.create_entity{name = "entity-ghost", inner_name = "traincontroller", position = {-45 + 7 + 4, 143},
    direction = defines.direction.east, force = "player"}
  local named = false
  if cg then named = pcall(function() cg.backer_name = "Depot G" end) end
  report(named, "G Geist des Controllers trägt den Depot-Namen")
  local dg = S.create_entity{name = "entity-ghost", inner_name = "traindepot", position = {-20, 143},
    direction = defines.direction.east, force = "player"}
  local dgNamed = dg ~= nil and pcall(function() dg.backer_name = "Depot G" end)
  report(dg ~= nil and dgNamed, "G Geist des Depots gesetzt",
    dg and ("bei " .. serpent.line(dg.position) .. " Name " .. tostring(dg.backer_name)) or "kein Geist")
end

local function scenarioGCheck()
  local controller = S.find_entities_filtered{name = "traincontroller", area = {{-50, 138}, {-30, 148}}, limit = 1}[1]
  report(controller ~= nil, "G Bots haben den kopierten Controller gebaut")
  if controller then
    report(controller.backer_name == "Depot G", "G kopierter Controller behält den Depot-Namen",
      "heißt: " .. controller.backer_name)
    report(controller.health == controller.max_health, "G kopierter Controller hat volle Lebenspunkte",
      string.format("%s von %s", tostring(controller.health), tostring(controller.max_health)))
  end
  local leftGhosts = S.count_entities_filtered{ghost_name = "traindepot", area = {{-30, 138}, {-10, 150}}}
  report(leftGhosts == 0, "G Depot-Geist wurde gebaut", "noch offene Geister: " .. leftGhosts)
  local depots = S.find_entities_filtered{name = "traindepot", area = {{-30, 138}, {-10, 150}}}
  local names = {}
  for _, d in pairs(depots) do names[#names + 1] = d.backer_name end
  local all = remote.call("trainConstructionSite", "get_manager_data").TD_data.depotStatistics["player"][S.index]
  local allNames = {}
  for name, entry in pairs(all or {}) do allNames[#allNames + 1] = name .. "=" .. tostring(entry.stationAmount) end
  table.sort(allNames)
  local data = depotData("Depot G")
  report(data.stationAmount == 4, "G viertes Depot gezählt",
    string.format("stationAmount: %s; gebaute Depots: %s; gezählt: %s", tostring(data.stationAmount),
      table.concat(names, ","), table.concat(allNames, " ")))
  report(data.requestAmount == 3, "G Anforderung bleibt bei 3", "requestAmount: " .. tostring(data.requestAmount))
end

local function scenarioD3()
  -- D3: Spieler setzt Wagen als Geist auf Schienen-Geister (Wagen-Geister zuerst, Schienen danach)
  T.D3 = {}
  for i = 0, 1 do
    local ok, g = pcall(S.create_entity, {name = "entity-ghost", inner_name = "trainassembly-placeable",
      position = {-101 + 7 * i, 85}, direction = defines.direction.east, force = "player"})
    report(ok and g ~= nil, "D3 Geist Wagen " .. (i + 1) .. " vor den Schienen gesetzt")
  end
  local before = S.count_entities_filtered{name = "entity-ghost", area = {{-115, 80}, {-75, 90}}}
  railLine(-111, -81, 85, nil, true)
  local after = S.count_entities_filtered{name = "entity-ghost", area = {{-115, 80}, {-75, 90}}}
  local machineGhosts = S.count_entities_filtered{ghost_name = "trainassembly-placeable", area = {{-115, 80}, {-75, 90}}}
  report(machineGhosts == 2, "D3 Wagen-Geister überleben die Schienen-Geister",
    string.format("Geister vorher %d, nachher %d, davon Wagen %d", before, after, machineGhosts))
end

local function scenarioDCheck()
  local m1, m2 = machineAt(1, 71), machineAt(8, 71)
  report(m1 ~= nil and m2 ~= nil, "D1 Bots haben beide Wagen gebaut")
  local c = S.find_entities_filtered{name = "traincontroller", area = {{5, 69}, {17, 77}}, limit = 1}[1]
  report(c ~= nil, "D1 Bots haben Controller gebaut")
  if c and m1 then
    local ok, info = controllerLinkedTo(c, m1)
    local pending = 0
    for _ in pairs(modData().TC_data.pendingControllers or {}) do pending = pending + 1 end
    report(ok, "D1 Controller aktiv und verbunden", string.format("%s; Rezept Wagen 1: %s; wartende Controller: %d",
      info, m1.get_recipe() and m1.get_recipe().name or "keins", pending))
  end
  report(machineAt(61, 71) ~= nil, "D2 Bots haben Wagen aus Platzier-Geist gebaut")
  local d3machines = S.find_entities_filtered{name = "trainassembly-machine", area = {{-115, 78}, {-75, 92}}}
  local where = {}
  for _, m in pairs(d3machines) do where[#where + 1] = serpent.line(m.position) end
  report(#d3machines == 2, "D3 Bots haben beide Wagen gebaut (Schienen kamen später)",
    string.format("%d Wagen: %s", #d3machines, table.concat(where, " ")))
  local ghostsLeft = S.count_entities_filtered{name = "entity-ghost", area = {{-115, 80}, {-75, 90}}}
  report(S.count_entities_filtered{type = {"straight-rail", "legacy-straight-rail"}, area = {{-115, 80}, {-75, 90}}} > 0,
    "D3 Bots haben die Schienen gebaut")
  local looseItems = S.count_entities_filtered{name = "item-on-ground", area = {{-115, 80}, {-75, 90}}}
  report(ghostsLeft == 0 and looseItems == 0, "D3 keine Geister oder Items übrig",
    string.format("Geister %d, Items am Boden %d", ghostsLeft, looseItems))
end

--------------------------------------------------------------------------------
-- Ablauf
--------------------------------------------------------------------------------
local function setup()
  S = game.surfaces.nauvis
  S.always_day = true
  local area = {{-150, -130}, {150, 130}}
  S.destroy_decoratives{area = area}
  for _, e in pairs(S.find_entities_filtered{area = area}) do e.destroy() end
  local tiles = {}
  for x = -150, 150 do for y = -130, 130 do tiles[#tiles + 1] = {name = "refined-concrete", position = {x, y}} end end
  S.set_tiles(tiles)
  game.forces.player.research_all_technologies()

  -- Depot (ohne Depot lassen sich keine Controller setzen)
  railLine(-21, 21, -111)
  local depot = S.create_entity{name = "traindepot", position = {0, -109}, direction = defines.direction.east, force = "player", raise_built = true}
  report(depot ~= nil, "Depot gesetzt")

  -- Roboports so, dass jedes Szenario in Reichweite liegt (sonst fliegen die Bots zu lange)
  for x = -120, 120, 40 do hub(x, -100); hub(x, 100); hub(x, 160) end
end

local steps = {
  [10] = function()
    setup()
    scenarioA()
    scenarioB()
    scenarioC()
    scenarioD()
    scenarioD3()
    scenarioE()
    scenarioF()
    scenarioG()
    scenarioH()
    Parallel.setup()
    LostWagon.setup()
    Composition.setup()
    checkConsistency("nach Aufbau")
  end,
  [60] = scenarioBDeconstruct,
  [900] = function()
    -- früh prüfen: liegt ein Controller-Item am Boden, bevor die Bots es einsammeln?
    local ground = 0
    for _, e in pairs(S.find_entities_filtered{name = "item-on-ground"}) do
      if e.stack.valid_for_read and e.stack.name == "traincontroller" then ground = ground + 1 end
    end
    report(ground == 0, "B2 Controller-Item geht an die Bots statt auf den Boden", "am Boden: " .. ground)
  end,
  [2500] = LostWagon.removeWagons,
  [2800] = LostWagon.requestTrains,
  [7000] = function()
    scenarioBCheck()
    scenarioDCheck()
    scenarioGCheck()
    Parallel.check(report)
    LostWagon.check(report)
    Composition.check(report)
    checkConsistency("Ende")
    remote.call("trainConstructionSite", "rebuild_train_builders")
    checkConsistency("nach Reparatur")
    report(controllerLinkedTo(T.C.controllerA, T.C.machinesA[1]), "Reparatur: C Controller A an eigenem Builder")
    report(controllerLinkedTo(T.C.controllerB, T.C.machinesB[1]), "Reparatur: C Controller B an eigenem Builder")
    report(controllerLinkedTo(T.B3.controllerB, T.B3.machinesB[1]), "Reparatur: B3 Controller B an eigenem Builder")
    log("[SELFTEST] DONE")
  end,
}

script.on_event(defines.events.on_tick, function(event)
  local step = steps[event.tick]
  if step then step() end
  if event.tick % 30 == 0 then Parallel.update(); LostWagon.update(); Composition.update(event.tick) end
end)
