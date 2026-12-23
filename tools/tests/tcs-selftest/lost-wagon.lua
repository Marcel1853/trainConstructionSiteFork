-- Szenario J: ein fertig wartender 1-1-Zug verliert Wagen (abgebaut, zerstört).
-- Der Trainbuilder muss das fehlende Teil nachbauen und den Zug danach losschicken.
-- Läuft auf einer eigenen Oberfläche, damit es die anderen Szenarien nicht stört.
local LostWagon = {}

local CASES = {
  {name = "nichts verloren", lose = {}},
  {name = "Waggon verloren", lose = {"cargo-wagon"}},
  {name = "Lok verloren", lose = {"locomotive"}},
  {name = "ganzer Zug verloren", lose = {"cargo-wagon", "locomotive"}},
}
local EAST = defines.direction.east
local S
local sites = {}

local function create(name, x, y, raise)
  return S.create_entity{name = name, position = {x, y}, direction = EAST, force = "player", raise_built = raise or false}
end

local function site(y, name)
  for x = -61, 81, 2 do create("straight-rail", x, y) end
  create("traindepot", 60, y + 2, true).backer_name = name
  local s = {y = y, name = name, machines = {}}
  for x, recipe in pairs{[-48] = "cargo-wagon-fluid-cargo-wagon", [-41] = "locomotive-fluid-locomotive"} do
    create("trainassembly-placeable", x, y, true)
    local machine = S.find_entities_filtered{name = "trainassembly-machine", area = {{x - 1, y - 1}, {x + 1, y + 1}}}[1]
    machine.set_recipe(recipe)
    s.machines[#s.machines + 1] = machine
  end
  s.controller = create("traincontroller", -37, y + 2, true)
  s.controller.backer_name = name
  create("substation", -56, y - 6)
  create("substation", -41, y - 6)
  local eei = create("electric-energy-interface", -60, y - 6)
  eei.power_production = 1e9
  eei.electric_buffer_size = 1e9
  return s
end

local function request(s, amount)
  remote.call("trainConstructionSite", "set_depot_request_count", "player", S.index, s.name, amount)
end

local function status(s)
  if not (s.controller and s.controller.valid) then return 0 end
  local TC = remote.call("trainConstructionSite", "get_manager_data").TC_data
  local p = s.controller.position
  local row = TC.trainControllers[S.index] and TC.trainControllers[S.index][p.y]
  return row and row[p.x] and row[p.x].controllerStatus or 0
end

local function wagons(s, x1, x2)
  return S.find_entities_filtered{type = {"locomotive", "cargo-wagon"}, area = {{x1, s.y - 1}, {x2, s.y + 1}}}
end

function LostWagon.setup()
  S = game.create_surface("tcs-lost-wagon", {width = 400, height = 400})
  S.always_day = true
  S.request_to_generate_chunks({0, 0}, 7)
  S.force_generate_chunk_requests()
  for _, e in pairs(S.find_entities()) do e.destroy() end
  local tiles = {}
  for x = -100, 100 do for y = -100, 100 do tiles[#tiles + 1] = {name = "refined-concrete", position = {x, y}} end end
  S.set_tiles(tiles)
  for i in ipairs(CASES) do
    sites[i] = site(-81 + (i - 1) * 40, "J" .. i)
    request(sites[i], 0)
  end
end

-- alle 30 Ticks: Material nachlegen und die Fertigung abkürzen
function LostWagon.update()
  for _, s in ipairs(sites) do
    for _, m in pairs(s.machines) do
      if m.is_crafting() and m.crafting_progress < 0.95 then m.crafting_progress = 0.95 end
      for _, i in pairs(m.get_recipe().ingredients) do
        if i.type == "item" and m.get_item_count(i.name) < i.amount * 2 then m.insert{name = i.name, count = i.amount * 2} end
      end
    end
  end
end

function LostWagon.removeWagons()
  for i, case in ipairs(CASES) do
    case.statusBefore = status(sites[i])
    for _, lostType in pairs(case.lose) do
      for _, e in pairs(wagons(sites[i], -60, -30)) do
        if e.valid and e.type == lostType then e.destroy{raise_destroy = true} end
      end
    end
  end
end

function LostWagon.requestTrains()
  for _, s in ipairs(sites) do request(s, 1) end
end

function LostWagon.check(report)
  for i, case in ipairs(CASES) do
    local atDepot = wagons(sites[i], 30, 81)
    report(case.statusBefore == 3 and #atDepot == 2 and #atDepot[1].train.carriages == 2,
      "J wartender Zug, " .. case.name .. ": kompletter Zug kommt am Depot an",
      string.format("Status vorher %s (3 = Zug wartet), Wagen am Depot %d, Status jetzt %d",
        tostring(case.statusBefore), #atDepot, status(sites[i])))
  end
end

return LostWagon
