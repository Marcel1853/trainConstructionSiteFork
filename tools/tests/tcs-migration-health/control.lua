-- Migrationstest Lebenspunkte. Mit 0.5.9: Trainbuilder mit Controller bauen, danach einen
-- Wagen anhängen. Der Controller wartet kurz und wird wieder aktiv – mit 0 Lebenspunkten.
-- Mit der neuen Version: Spielstand laden (Migration läuft) und Lebenspunkte prüfen.
local function report(ok, name, info)
  log(string.format("[SELFTEST] %s %s%s", ok and "PASS" or "FAIL", name, (info and info ~= "") and (" – " .. info) or ""))
end

local function controller(s)
  return s.find_entities_filtered{name = "traincontroller", area = {{-20, -10}, {30, 10}}, limit = 1}[1]
end

local function isActive(s, c)
  local d = remote.call("trainConstructionSite", "get_manager_data").TC_data.trainControllers[s.index]
  local p = c.position
  return d ~= nil and d[p.y] ~= nil and d[p.y][p.x] ~= nil
end

local function wagon(s, x)
  s.create_entity{name = "trainassembly-placeable", position = {x, 1}, direction = defines.direction.east, force = "player", raise_built = true}
  s.find_entities_filtered{name = "trainassembly-machine", position = {x, 1}, limit = 1}[1].set_recipe("locomotive-fluid-locomotive")
end

script.on_nth_tick(60, function(event)
  local s = game.surfaces.nauvis
  local version = script.active_mods["trainConstructionSiteFork"]
  if version == "0.5.9" then
    if event.tick == 60 then
      local tiles = {}
      for x = -60, 60 do for y = -60, 60 do tiles[#tiles + 1] = {name = "refined-concrete", position = {x, y}} end end
      for _, e in pairs(s.find_entities_filtered{area = {{-60, -60}, {60, 60}}}) do e.destroy() end
      s.set_tiles(tiles)
      for x = -21, 21, 2 do s.create_entity{name = "straight-rail", position = {x, -41}, direction = defines.direction.east, force = "player"} end
      s.create_entity{name = "traindepot", position = {0, -39}, direction = defines.direction.east, force = "player", raise_built = true}
      for x = -25, 31, 2 do s.create_entity{name = "straight-rail", position = {x, 1}, direction = defines.direction.east, force = "player"} end
      wagon(s, 2)
      s.create_entity{name = "traincontroller", position = {6, 3}, direction = defines.direction.east, force = "player", raise_built = true}
      wagon(s, -5) -- Trainbuilder ändert sich, der Controller wartet
    elseif event.tick == 360 then
      local c = controller(s)
      report(c ~= nil and isActive(s, c) and c.health == 0, "alt: Controller wieder aktiv, aber mit 0 Lebenspunkten",
        c and string.format("aktiv %s, Lebenspunkte %s", tostring(isActive(s, c)), tostring(c.health)) or "kein Controller")
      game.server_save("migration")
      log("[SELFTEST] SAVED")
    end
  elseif event.tick >= 420 and not storage.checked then
    storage.checked = true
    local c = controller(s)
    report(c ~= nil and c.health == c.max_health and isActive(s, c), "neu: Controller nach Migration mit vollen Lebenspunkten",
      c and string.format("Lebenspunkte %s von %s, aktiv %s", tostring(c.health), tostring(c.max_health), tostring(isActive(s, c))) or "kein Controller")
    log("[SELFTEST] DONE")
  end
end)
