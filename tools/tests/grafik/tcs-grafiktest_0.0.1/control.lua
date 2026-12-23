-- Grafischer Test für trainConstructionSiteFork 0.5.10 (gestartet von tools/tests/grafik/run.sh).
-- Ergebnis: [TCSG]-Zeilen im Log, Bilder in script-output/tcs-grafik/.
--   A  Controller nach Umhängen (Wagen dahinter gebaut): Lebenspunkte voll, Depotnamen im
--      Fenster auswählen und bestätigen → kein Absturz (Absturz aus 0.5.9)
--   P  Controller ohne Trainbuilder: Fenster zeigt „Wartet auf passenden Zugbauer“
--   K  Trainbuilder (Waggon, Waggon, Lok), hinterster Waggon per Kabel abgeschaltet:
--      1-1-Züge; Kombinator schaltet ihn ein: 1-2-Züge
local EAST = defines.direction.east
local S, player
local A, P, K = {}, {}, {trains = {}, shots = {}}
local done = false

local function say(text) log("[TCSG] " .. text) end
local function check(ok, name, info) say((ok and "PASS " or "FAIL ") .. name .. (info and (" – " .. info) or "")) end

local function shot(name, position, zoom, gui)
  game.take_screenshot{player = player, by_player = player, position = position, zoom = zoom or 0.5,
    resolution = {1600, 900}, path = "tcs-grafik/" .. name .. ".png", show_gui = gui or false,
    show_entity_info = true, daytime = 0}
  say("bild " .. name)
end

local function create(name, x, y, raise)
  return S.create_entity{name = name, position = {x, y}, direction = EAST, force = "player", raise_built = raise or false}
end

local function rail(y) for x = -71, 81, 2 do create("straight-rail", x, y) end end

local function power(y)
  for _, x in pairs{-62, -48, -34} do create("substation", x, y - 6) end
  local eei = create("electric-energy-interface", -66, y - 6)
  eei.power_production = 1e9
  eei.electric_buffer_size = 1e9
end

local function machine(x, y, recipe)
  create("trainassembly-placeable", x, y, true)
  local m = S.find_entities_filtered{name = "trainassembly-machine", area = {{x - 1, y - 1}, {x + 1, y + 1}}}[1]
  m.set_recipe(recipe)
  return m
end

local function depot(y, name)
  local d = create("traindepot", 60, y + 2, true)
  d.backer_name = name
  return d
end

local function controllerData(c)
  local TC = remote.call("trainConstructionSite", "get_manager_data").TC_data
  local p = c.position
  local row = TC.trainControllers[S.index] and TC.trainControllers[S.index][p.y]
  return row and row[p.x]
end

local function feed(machines)
  for _, m in pairs(machines) do
    if m.is_crafting() and m.crafting_progress < 0.95 then m.crafting_progress = 0.95 end
    for _, i in pairs(m.get_recipe().ingredients) do
      if i.type == "item" and m.get_item_count(i.name) < i.amount * 2 then m.insert{name = i.name, count = i.amount * 2} end
    end
  end
end

local function setup()
  S = game.surfaces.nauvis
  player = game.get_player(1)
  S.always_day = true
  local area = {{-90, -70}, {90, 50}}
  S.destroy_decoratives{area = area}
  for _, e in pairs(S.find_entities_filtered{area = area}) do if e.type ~= "character" then e.destroy() end end
  local tiles = {}
  for x = -90, 90 do for y = -70, 50 do tiles[#tiles + 1] = {name = "refined-concrete", position = {x, y}} end end
  S.set_tiles(tiles)
  game.forces.player.research_all_technologies()
  player.teleport({0, 30})
  game.speed = 2

  -- A: erst ein Wagen mit Controller, dann ein Wagen dahinter → Controller wird umgehängt
  rail(-41); power(-41); depot(-41, "Depot A")
  A.machines = {machine(-41, -41, "locomotive-fluid-locomotive")}
  A.controller = create("traincontroller", -37, -39, true)
  A.machines[2] = machine(-48, -41, "locomotive-fluid-locomotive")

  -- P: Controller ohne Trainbuilder (von „Bots“ gesetzt, kein Spieler) → wartet
  rail(-21)
  P.controller = create("traincontroller", -37, -19, true)

  -- K: hinten Waggon, Waggon, vorne Lok; hinterster Waggon hängt per rotem Kabel am Kombinator
  rail(1); power(1); depot(1, "Depot K")
  K.machines = {machine(-55, 1, "cargo-wagon-fluid-cargo-wagon"), machine(-48, 1, "cargo-wagon-fluid-cargo-wagon"),
                machine(-41, 1, "locomotive-fluid-locomotive")}
  K.combinator = create("constant-combinator", -54.5, -2.5)
  K.machines[1].get_wire_connector(defines.wire_connector_id.circuit_red, true)
    .connect_to(K.combinator.get_wire_connector(defines.wire_connector_id.circuit_red, true))
  local cb = K.machines[1].get_or_create_control_behavior()
  cb.circuit_enable_disable = true
  cb.circuit_condition = {first_signal = {type = "virtual", name = "signal-A"}, comparator = ">", constant = 0}
  K.controller = create("traincontroller", -37, 3, true)
  K.controller.backer_name = "Depot K"
  remote.call("trainConstructionSite", "set_depot_request_count", "player", S.index, "Depot K", 1)
  say("aufgebaut")
end

local function click(name, index)
  return remote.call("tcs-test", "click", player.index, name, index)
end

local steps = {
  [60] = setup,
  [420] = function()
    local data = controllerData(A.controller)
    check(data ~= nil, "A Controller nach dem Umhängen aktiv")
    check(A.controller.health == A.controller.max_health, "A Controller hat volle Lebenspunkte",
      string.format("%s von %s", A.controller.health, A.controller.max_health))
    player.opened = A.controller
    check(remote.call("tcs-test", "has", player.index, "selected-depot-list"), "A Fenster des Controllers offen")
  end,
  [450] = function()
    click("traincontroller-tab-selection")
    local ok, info = click("selected-depot-list", "Depot A")
    check(ok, "A Depot „Depot A“ in der Liste ausgewählt", info)
  end,
  [480] = function() shot("A1-fenster-depot-auswahl", {-40, -40}, 0.5, true) end,
  [510] = function()
    local ok, info = click("selected-depot-enter")
    check(ok, "A Bestätigen geklickt, kein Absturz", info)
    check(A.controller.valid and A.controller.backer_name == "Depot A", "A Controller heißt jetzt „Depot A“",
      A.controller.valid and A.controller.backer_name or "weg")
  end,
  [540] = function() shot("A2-nach-bestaetigen", {-40, -40}, 0.5, true) end,
  [570] = function()
    player.opened = nil
    player.opened = P.controller
    check(remote.call("tcs-test", "has", player.index, "statistics-builder-status-value"), "P Fenster des wartenden Controllers offen")
    check(controllerData(P.controller) == nil, "P Controller ist nicht aktiv (wartet)")
  end,
  [600] = function() shot("P1-wartender-controller", {-37, -19}, 0.5, true) end,
  [630] = function() player.opened = nil; player.opened = K.controller end,
  [660] = function() shot("K0-fenster-und-bauplatz", {-45, 1}, 0.4, true); player.opened = nil end,
}

script.on_event(defines.events.on_tick, function(event)
  local step = steps[event.tick]
  if step then step() end
  if not K.machines or done or event.tick % 30 ~= 0 then return end

  feed(K.machines); feed(A.machines)
  local loco = S.find_entities_filtered{type = "locomotive", area = {{40, 0}, {81, 2}}, limit = 1}[1]
  if loco and loco.train and loco.train.state == defines.train_state.wait_station then
    local size = #loco.train.carriages
    if not K.shots[size] then
      -- Bild erst rendern lassen (Ende des Ticks), den Zug beim nächsten Durchgang entfernen
      K.shots[size] = true
      shot("K" .. size .. "-zug-am-depot", {45, 1}, 0.4)
      return
    end
    K.trains[#K.trains + 1] = size
    for _, c in pairs(loco.train.carriages) do c.destroy() end
    if #K.trains == 2 then
      check(K.trains[1] == 2 and K.trains[2] == 2, "K hinterster Waggon aus: 1-1-Züge", table.concat(K.trains, ","))
      local combinatorControl = K.combinator.get_or_create_control_behavior()
      local section = combinatorControl.get_section(1) or combinatorControl.add_section()
      section.set_slot(1,
        {value = {type = "virtual", name = "signal-A", quality = "normal"}, min = 1})
      K.switchedAt = #K.trains
      say("Kombinator gibt A=1: hinterster Waggon an")
    end
    if K.switchedAt and #K.trains >= K.switchedAt + 3 then
      check(K.trains[#K.trains] == 3 and K.trains[#K.trains - 1] == 3, "K hinterster Waggon wieder an: 1-2-Züge",
        table.concat(K.trains, ","))
      done = true
      say("fertig")
    end
  end
  if event.tick > 12000 and not done then
    check(false, "K Zeitlimit", table.concat(K.trains, ","))
    done = true
    say("fertig")
  end
end)
