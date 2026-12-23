-- Szenario I: parallele Trainbuilder (gemeldet 19.12.2026 im Mod-Portal).
-- Gleis A fährt laufend ab, auf Gleis B wartet ein fertiger Zug. B darf A nicht blockieren.
-- Läuft auf einer eigenen Oberfläche, damit es die anderen Szenarien nicht stört.
local Parallel = {}

local CASES = {
  {dist = 6}, {dist = 8}, {dist = 10}, {dist = 12},
  {dist = 6, vertical = true},
}
local START = -41      -- Platz des Wagens entlang des Gleises
local S
local pairsList = {}
local blocked          -- Gegenprobe: Zug auf dem eigenen Gleis

-- Gleisachse (along) und Querachse (across) in Kartenkoordinaten umrechnen
local function pos(case, along, across)
  if case.vertical then return {x = -across, y = along} end
  return {x = along, y = across}
end

local function dir(case)
  return case.vertical and defines.direction.south or defines.direction.east
end

local function create(case, name, along, across, raise)
  return S.create_entity{name = name, position = pos(case, along, across), direction = dir(case),
    force = "player", raise_built = raise or false}
end

local function area(case, along1, along2, across)
  local a, b = pos(case, along1, across), pos(case, along2, across)
  return {{math.min(a.x, b.x) - 1, math.min(a.y, b.y) - 1}, {math.max(a.x, b.x) + 1, math.max(a.y, b.y) + 1}}
end

local function power(case, across)
  create(case, "substation", -50, across)
  local eei = create(case, "electric-energy-interface", -54, across)
  eei.power_production = 1e9
  eei.electric_buffer_size = 1e9
end

local function site(case, across, name, parkedLoco)
  for along = -61, 81, 2 do create(case, "straight-rail", along, across) end
  local depot = create(case, "traindepot", 60, across + 2, true)
  depot.backer_name = name
  if parkedLoco then create(case, "locomotive", START + 10, across) end
  create(case, "trainassembly-placeable", START, across, true)
  local machine = S.find_entities_filtered{name = "trainassembly-machine", area = area(case, START, START, across)}[1]
  machine.set_recipe("locomotive-fluid-locomotive")
  local controller = create(case, "traincontroller", START + 4, across + 2, true)
  controller.backer_name = name
  return {across = across, machine = machine, controller = controller, left = 0}
end

local function status(s)
  if not (s.controller and s.controller.valid) then return 0 end
  local TC = remote.call("trainConstructionSite", "get_manager_data").TC_data
  local p = s.controller.position
  local row = TC.trainControllers[S.index] and TC.trainControllers[S.index][p.y]
  return row and row[p.x] and row[p.x].controllerStatus or 0
end

local function feed(s)
  local m = s.machine
  -- Fertigung abkürzen, geprüft wird nur der Zugbau
  if m.is_crafting() and m.crafting_progress < 0.95 then m.crafting_progress = 0.95 end
  for _, i in pairs(m.get_recipe().ingredients) do
    if i.type == "item" and m.get_item_count(i.name) < i.amount * 2 then m.insert{name = i.name, count = i.amount * 2} end
  end
end

function Parallel.setup()
  S = game.create_surface("tcs-parallel", {width = 500, height = 500})
  S.always_day = true
  S.request_to_generate_chunks({0, 0}, 8)
  S.force_generate_chunk_requests()
  for _, e in pairs(S.find_entities()) do e.destroy() end
  local tiles = {}
  for x = -240, 240 do for y = -240, 240 do tiles[#tiles + 1] = {name = "refined-concrete", position = {x, y}} end end
  S.set_tiles(tiles)

  for i, case in ipairs(CASES) do
    -- waagerechte Fälle oben, der senkrechte links unten
    local across = case.vertical and 151 or (-221 + (i - 1) * 40)
    local p = {case = case, a = site(case, across, "I-A" .. i), b = site(case, across + case.dist, "I-B" .. i)}
    power(case, across - 6)
    power(case, across + case.dist + 6)
    remote.call("trainConstructionSite", "set_depot_request_count", "player", S.index, "I-A" .. i, 5)
    pairsList[i] = p
  end

  local case = {}
  blocked = site(case, -41, "I-C", true)
  power(case, -47)
end

-- alle 30 Ticks: Material nachlegen, abgefahrene Züge von A zählen und entfernen
function Parallel.update()
  if not S then return end
  for _, p in ipairs(pairsList) do
    feed(p.a); feed(p.b)
    for _, loco in pairs(S.find_entities_filtered{type = "locomotive", area = area(p.case, 0, 80, p.a.across)}) do
      loco.destroy()
      p.a.left = p.a.left + 1
    end
  end
  feed(blocked)
end

function Parallel.check(report)
  for _, p in ipairs(pairsList) do
    report(p.a.left > 5 and status(p.b) == 3,
      string.format("I parallele Trainbuilder, Abstand %d%s", p.case.dist, p.case.vertical and " senkrecht" or ""),
      string.format("A abgefahren: %d, Status A %d, Status B %d (3 = Zug wartet)", p.a.left, status(p.a), status(p.b)))
  end
  local locos = S.count_entities_filtered{type = "locomotive", area = area({}, START - 10, 80, blocked.across)}
  local fluid = blocked.machine.get_fluid(1)
  report(status(blocked) == 1 and locos == 1 and fluid ~= nil, "I Zug auf dem eigenen Gleis blockiert den Bau weiterhin",
    string.format("Status %d (1 = wartet auf freies Gleis), Loks %d, fertige Teile %s", status(blocked), locos,
      tostring(fluid and fluid.amount or 0)))
end

return Parallel
