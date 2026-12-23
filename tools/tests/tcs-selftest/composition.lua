-- Szenario K: Wagen eines Trainbuilders per Schaltkreis abschalten (Wunsch aus dem Mod-Portal).
-- Trainbuilder wie bei Taschentischer: hinten Waggon, Waggon, vorne Lok (Fahrt nach Osten).
--   K1  hinterster Waggon aus → 1-1-Züge; danach eingeschaltet → 1-2-Züge
--   K2  mittlerer Waggon aus (Lücke) → kein Zug, kein Teil gebaut
--   K3  Lok aus (Zug könnte nicht fahren) → kein Zug, kein Teil gebaut
-- Läuft auf einer eigenen Oberfläche, damit es die anderen Szenarien nicht stört.
local Composition = {}

local EAST = defines.direction.east
local PARTS = { -- von hinten nach vorne
  {x = -55, recipe = "cargo-wagon-fluid-cargo-wagon"},
  {x = -48, recipe = "cargo-wagon-fluid-cargo-wagon"},
  {x = -41, recipe = "locomotive-fluid-locomotive"},
}
local SWITCH_TICK = 3510 -- K1 (Vielfaches von 30, update läuft alle 30 Ticks): hinterster Waggon wird eingeschaltet
local S
local sites = {}

local function create(name, x, y, raise)
  return S.create_entity{name = name, position = {x, y}, direction = EAST, force = "player", raise_built = raise or false}
end

local function switchOff(machine)
  -- ohne angeschlossenes Kabel wertet das Spiel die Bedingung nicht aus: Kombinator anschließen
  local p = machine.position
  local combinator = S.create_entity{name = "constant-combinator", position = {p.x + 0.5, p.y - 3.5}, force = "player"}
  machine.get_wire_connector(defines.wire_connector_id.circuit_red, true)
    .connect_to(combinator.get_wire_connector(defines.wire_connector_id.circuit_red, true))
  local controlBehavior = machine.get_or_create_control_behavior()
  controlBehavior.circuit_enable_disable = true
  controlBehavior.circuit_condition = {first_signal = {type = "virtual", name = "signal-A"}, comparator = ">", constant = 0}
end

local function switchOn(machine)
  machine.get_or_create_control_behavior().circuit_enable_disable = false
end

local function site(y, name, offIndex)
  for x = -71, 81, 2 do create("straight-rail", x, y) end
  create("traindepot", 60, y + 2, true).backer_name = name
  local s = {y = y, name = name, machines = {}, trains = {}}
  for i, part in ipairs(PARTS) do
    create("trainassembly-placeable", part.x, y, true)
    local machine = S.find_entities_filtered{name = "trainassembly-machine", area = {{part.x - 1, y - 1}, {part.x + 1, y + 1}}}[1]
    machine.set_recipe(part.recipe)
    s.machines[i] = machine
  end
  if offIndex then switchOff(s.machines[offIndex]) end
  s.controller = create("traincontroller", -37, y + 2, true)
  s.controller.backer_name = name
  for _, x in pairs{-62, -48} do create("substation", x, y - 6) end
  local eei = create("electric-energy-interface", -66, y - 6)
  eei.power_production = 1e9
  eei.electric_buffer_size = 1e9
  remote.call("trainConstructionSite", "set_depot_request_count", "player", S.index, name, 1)
  return s
end

local function status(s)
  local TC = remote.call("trainConstructionSite", "get_manager_data").TC_data
  local p = s.controller.position
  local row = TC.trainControllers[S.index] and TC.trainControllers[S.index][p.y]
  return row and row[p.x] and row[p.x].controllerStatus or 0
end

local function stock(s, x1, x2)
  return S.find_entities_filtered{type = {"locomotive", "cargo-wagon"}, area = {{x1, s.y - 1}, {x2, s.y + 1}}}
end

function Composition.setup()
  S = game.create_surface("tcs-composition", {width = 400, height = 400})
  S.always_day = true
  S.request_to_generate_chunks({0, 0}, 7)
  S.force_generate_chunk_requests()
  for _, e in pairs(S.find_entities()) do e.destroy() end
  local tiles = {}
  for x = -100, 100 do for y = -100, 100 do tiles[#tiles + 1] = {name = "refined-concrete", position = {x, y}} end end
  S.set_tiles(tiles)
  sites.K1 = site(-61, "K1", 1)
  sites.K2 = site(-21, "K2", 2)
  sites.K3 = site(19, "K3", 3)
end

-- alle 30 Ticks: Material nachlegen, abgefahrene Züge zählen und entfernen
function Composition.update(tick)
  if not S then return end
  for _, s in pairs(sites) do
    for _, m in pairs(s.machines) do
      if m.is_crafting() and m.crafting_progress < 0.95 then m.crafting_progress = 0.95 end
      for _, i in pairs(m.get_recipe().ingredients) do
        if i.type == "item" and m.get_item_count(i.name) < i.amount * 2 then m.insert{name = i.name, count = i.amount * 2} end
      end
    end
    local leaving = stock(s, 20, 81)[1]
    if leaving and leaving.valid then
      local carriages = leaving.train.carriages
      s.trains[#s.trains + 1] = {tick = tick, size = #carriages}
      for _, carriage in pairs(carriages) do carriage.destroy() end
    end
  end
  if tick == SWITCH_TICK then switchOn(sites.K1.machines[1]) end
end

function Composition.check(report)
  local before, after, sizes = {}, {}, {}
  for _, t in pairs(sites.K1.trains) do
    sizes[#sizes + 1] = t.size
    if t.tick < SWITCH_TICK then before[#before + 1] = t.size elseif t.tick > SWITCH_TICK + 1000 then after[#after + 1] = t.size end
  end
  local function all(list, size)
    if #list == 0 then return false end
    for _, v in pairs(list) do if v ~= size then return false end end
    return true
  end
  report(#before >= 2 and all(before, 2), "K1 hinterster Waggon aus: 1-1-Züge fahren los",
    "Wagen je Zug: " .. table.concat(sizes, ","))
  report(all(after, 3), "K1 hinterster Waggon wieder an: 1-2-Züge fahren los",
    "Wagen je Zug: " .. table.concat(sizes, ","))
  for _, key in pairs{"K2", "K3"} do
    local s = sites[key]
    report(#s.trains == 0 and #stock(s, -70, -30) == 0 and status(s) == 1,
      key .. (key == "K2" and " mittlerer Waggon aus (Lücke)" or " Lok aus") .. ": kein Zug, kein Teil gebaut",
      string.format("Züge %d, Teile am Bauplatz %d, Status %d (1 = wartet)", #s.trains, #stock(s, -70, -30), status(s)))
  end
end

return Composition
