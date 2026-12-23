-- 0.5.10: Lebenspunkte der Controller wiederherstellen.
-- 0.5.8 und 0.5.9 setzten die Lebenspunkte eines Controllers auf 0, wenn sein Trainbuilder
-- geändert wurde (z. B. Bots bauen eine Blaupause und setzen den Controller vor dem letzten
-- Wagen). Der Controller blieb dabei stehen, und das Umbenennen im Fenster stürzte ab.
-- Hier bekommen alle Controller mit 0 Lebenspunkten ihre vollen Lebenspunkte zurück.
-- Braucht kein storage, läuft aber trotzdem nur, wenn die Mod schon Daten hat.
if storage.TC_data then
  for _, surface in pairs(game.surfaces) do
    for _, controller in pairs(surface.find_entities_filtered{name = "traincontroller"}) do
      if controller.health == 0 then
        controller.health = controller.max_health
      end
    end
  end
end
