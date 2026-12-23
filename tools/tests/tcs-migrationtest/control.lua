-- Migrationstest. Mit 0.5.7: zwei Builder bauen, den zuerst gebauten entfernen (altes
-- Umnummerieren macht die Daten kaputt) und den Spielstand speichern.
-- Mit der neuen Version: Spielstand laden (Migration läuft) und Daten prüfen.
local function report(ok, name, info)
  log(string.format("[SELFTEST] %s %s%s", ok and "PASS" or "FAIL", name, (info and info ~= "") and (" – " .. info) or ""))
end

local function railLine(s, x1, x2, y)
  for x = x1, x2, 2 do
    s.create_entity{name = "straight-rail", position = {x, y}, direction = defines.direction.east, force = "player"}
  end
end

local function builder(s, xs, y, n)
  for i = 0, n - 1 do
    s.create_entity{name = "trainassembly-placeable", position = {xs + 7 * i, y}, direction = defines.direction.east, force = "player", raise_built = true}
    s.find_entities_filtered{name = "trainassembly-machine", position = {xs + 7 * i, y}, limit = 1}[1].set_recipe("locomotive-fluid-locomotive")
  end
  return s.create_entity{name = "traincontroller", position = {xs + 7 * (n - 1) + 4, y + 2}, direction = defines.direction.east, force = "player", raise_built = true}
end

local function linked(s)
  -- Controller und ersten Wagen von Builder 2 an ihrer tatsächlichen Position suchen
  local controller = s.find_entities_filtered{name = "traincontroller", area = {{-10, 8}, {20, 18}}, limit = 1}[1]
  local machine = s.find_entities_filtered{name = "trainassembly-machine", area = {{-8, 8}, {-2, 14}}, limit = 1}[1]
  if not (controller and machine) then return false, "Entities fehlen" end
  local cx, cy, mx, my = controller.position.x, controller.position.y, machine.position.x, machine.position.y
  local d = remote.call("trainConstructionSite", "get_manager_data")
  local c = d.TC_data.trainControllers[s.index] and d.TC_data.trainControllers[s.index][cy] and d.TC_data.trainControllers[s.index][cy][cx]
  local a = d.TA_data.trainAssemblers[s.index] and d.TA_data.trainAssemblers[s.index][my] and d.TA_data.trainAssemblers[s.index][my][mx]
  if not (c and a) then return false, "Daten fehlen" end
  local b = d.TA_data.trainBuilders[a.trainBuilderIndex or -1]
  return c.trainBuilderIndex == a.trainBuilderIndex and b ~= nil,
    string.format("Controller→%s, Wagen→%s", tostring(c.trainBuilderIndex), tostring(a.trainBuilderIndex))
end

script.on_nth_tick(60, function(event)
  local s = game.surfaces.nauvis
  local version = script.active_mods["trainConstructionSiteFork"]
  if version == "0.5.7" and event.tick == 60 then
    local tiles = {}
    for x = -60, 60 do for y = -60, 60 do tiles[#tiles + 1] = {name = "refined-concrete", position = {x, y}} end end
    for _, e in pairs(s.find_entities_filtered{area = {{-60, -60}, {60, 60}}}) do e.destroy() end
    s.set_tiles(tiles)
    railLine(s, -21, 21, -41)
    s.create_entity{name = "traindepot", position = {0, -39}, direction = defines.direction.east, force = "player", raise_built = true}
    railLine(s, -11, 31, 1); railLine(s, -11, 31, 11)
    builder(s, -5, 1, 2)           -- Builder 1
    builder(s, -5, 11, 2)          -- Builder 2, Controller bei (6, 13)
    -- Builder 1 entfernen: 0.5.7 verschiebt Builder 2 auf Nummer 1, der Controller zeigt weiter auf 2
    for _, m in pairs(s.find_entities_filtered{name = "trainassembly-machine", area = {{-10, -3}, {15, 4}}}) do
      m.destroy{raise_destroy = true}
    end
    local ok, info = linked(s)
    report(not ok, "alt: Daten kaputt wie erwartet", info)
    game.server_save("migration")
    log("[SELFTEST] SAVED")
  elseif version ~= "0.5.7" and event.tick >= 120 and not storage.checked then
    storage.checked = true
    local ok, info = linked(s)
    report(ok, "neu: Controller nach Migration an eigenem Builder", info)
    log("[SELFTEST] DONE")
  end
end)
