script.on_nth_tick(10, function()
  script.on_nth_tick(10, nil)
  local group = prototypes.item_group["transport-logistics"]
  log("[SELFTEST] " .. (group == nil and "PASS" or "FAIL") .. " leere Gruppe wurde entfernt")
  local rest = {}
  for name, sg in pairs(prototypes.item_subgroup) do
    if sg.group and sg.group.name == "transport-logistics" then rest[#rest + 1] = name end
  end
  log("[SELFTEST] " .. (#rest == 0 and "PASS" or "FAIL") .. " keine Untergruppe zeigt noch auf die Gruppe: " .. serpent.line(rest))
end)
