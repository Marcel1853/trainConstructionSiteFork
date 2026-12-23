-- Baut eine feste Anlage aus vielen Trainbuildern, damit --benchmark die UPS-Kosten zeigt.
local LINES = 30      -- Anzahl Trainbuilder
local WAGONS = 4      -- Wagen je Trainbuilder

local function build()
  local s = game.surfaces.nauvis
  local area = {{-200, -200}, {200, 200}}
  s.destroy_decoratives{area = area}
  for _, e in pairs(s.find_entities_filtered{area = area}) do e.destroy() end
  local tiles = {}
  for x = -200, 200 do for y = -200, 200 do tiles[#tiles + 1] = {name = "refined-concrete", position = {x, y}} end end
  s.set_tiles(tiles)
  game.forces.player.research_all_technologies()

  local function railLine(x1, x2, y)
    for x = x1, x2, 2 do
      s.create_entity{name = "straight-rail", position = {x, y}, direction = defines.direction.east, force = "player"}
    end
  end

  -- Depot
  railLine(-21, 21, -191)
  s.create_entity{name = "traindepot", position = {0, -189}, direction = defines.direction.east, force = "player", raise_built = true}

  -- Strom für die Maschinen
  local eei = s.create_entity{name = "electric-energy-interface", position = {-150, -150}, force = "player"}
  eei.power_production = 1e9
  eei.electric_buffer_size = 1e9
  for x = -160, 160, 16 do
    for y = -160, 160, 16 do
      s.create_entity{name = "substation", position = {x, y}, force = "player"}
    end
  end

  -- Trainbuilder mit Controller
  local built = 0
  for i = 0, LINES - 1 do
    local y = -150 + i * 10
    local xs = -120
    railLine(xs - 10, xs + 7 * WAGONS + 10, y)
    for w = 0, WAGONS - 1 do
      s.create_entity{name = "trainassembly-placeable", position = {xs + 7 * w, y}, direction = defines.direction.east, force = "player", raise_built = true}
      local m = s.find_entities_filtered{name = "trainassembly-machine", position = {xs + 7 * w, y}, limit = 1}[1]
      if m then m.set_recipe("locomotive-fluid-locomotive") end
    end
    local c = s.create_entity{name = "traincontroller", position = {xs + 7 * (WAGONS - 1) + 4, y + 2},
      direction = defines.direction.east, force = "player", raise_built = true}
    if c then built = built + 1 end
  end
  log(string.format("[SELFTEST] Lasttest: %d Trainbuilder mit je %d Wagen", built, WAGONS))
  storage.built = true
end

-- Im Server-Lauf einmal aufbauen und speichern; der Messlauf lädt diesen Spielstand,
-- damit der teure Aufbau-Tick nicht in den Schnitt eingeht.
script.on_nth_tick(10, function()
  script.on_nth_tick(10, nil)
  if storage.built then return end
  build()
  if game.is_multiplayer() then
    game.server_save("bench")
    log("[SELFTEST] SAVED")
  end
end)
