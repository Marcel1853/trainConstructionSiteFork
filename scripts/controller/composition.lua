---@diagnostic disable: undefined-global, inject-field, duplicate-set-field
-- Traincontroller.Builder: Welche Wagen des Trainbuilders gehören zum nächsten Zug?
--
-- Wagen, deren Maschine per Schaltkreis abgeschaltet ist, werden ausgelassen. So baut ein
-- Trainbuilder mit drei Wagen mal einen 1-2- und mal einen 1-1-Zug (Wunsch aus dem Mod-Portal).
-- Festgelegt wird das, wenn ein neuer Zug beginnt. Wird während des Baus umgeschaltet, gilt die
-- neue Auswahl, solange noch kein Teil steht oder alle gebauten Teile dazugehören; passt sie gar
-- nicht mehr, wartet der Trainbuilder, bis wieder umgeschaltet wird.
-- Die eingeschalteten Wagen müssen ein lückenloses Stück bilden (sonst zerfiele der Zug), und
-- ist etwas abgeschaltet, muss eine Lok dabei sein (sonst fährt der Zug nie los).
-- Gespeichert in den Controller-Daten als trainParts = {[Schlüssel im Trainbuilder] = true};
-- nil heißt: alle Wagen (Spielstände von vor 0.5.10).

local trainRecipe = require("compat.train_recipe")

function Traincontroller.Builder:isPartEnabled(machineEntity)
  local controlBehavior = machineEntity.get_control_behavior()
  return not (controlBehavior and controlBehavior.disabled)
end

function Traincontroller.Builder:usesPart(trainParts, builderKey)
  return trainParts == nil or trainParts[builderKey] == true
end

-- Wagen für den nächsten Zug; nil, wenn so gerade kein Zug gebaut werden kann.
function Traincontroller.Builder:chooseTrainParts(trainBuilderIndex)
  local trainBuilder = Trainassembly:getTrainBuilder(trainBuilderIndex)
  if not trainBuilder then return nil end

  local parts, allEnabled = {}, true
  for builderKey, builderLocation in pairs(trainBuilder) do
    if type(builderKey) == "number" then
      local machineEntity = Trainassembly:getMachineEntity(builderLocation["surfaceIndex"], builderLocation["position"])
      if not (machineEntity and machineEntity.valid) then return nil end
      local enabled = self:isPartEnabled(machineEntity)
      allEnabled = allEnabled and enabled
      parts[#parts + 1] = {key = builderKey, position = builderLocation["position"], machine = machineEntity, enabled = enabled}
    end
  end
  if #parts == 0 then return nil end

  local trainParts = {}
  if allEnabled then
    for _, part in pairs(parts) do trainParts[part.key] = true end
    return trainParts
  end

  -- entlang des Gleises sortieren (alle Wagen liegen auf einer Achse)
  local horizontal = parts[1].position.y == parts[#parts].position.y
  table.sort(parts, function(a, b)
    if horizontal then return a.position.x < b.position.x end
    return a.position.y < b.position.y
  end)

  local first, last
  for i, part in ipairs(parts) do
    if part.enabled then
      first = first or i
      last = i
    end
  end
  if not first then return nil end

  local hasLocomotive = false
  for i = first, last do
    if not parts[i].enabled then return nil end -- Lücke in der Mitte
    trainParts[parts[i].key] = true
    local recipe = parts[i].machine.get_recipe()
    local _, partType = trainRecipe.parse_name(recipe and recipe.name)
    hasLocomotive = hasLocomotive or partType == "locomotive"
  end
  if not hasLocomotive then return nil end

  return trainParts
end

-- Steht schon ein Teil des nächsten Zugs?
function Traincontroller.Builder:hasCreatedParts(trainBuilderIndex)
  for _, builderLocation in pairs(Trainassembly:getTrainBuilder(trainBuilderIndex) or {}) do
    local createdEntity = Trainassembly:getCreatedEntity(builderLocation["surfaceIndex"], builderLocation["position"])
    if createdEntity and createdEntity.valid then return true end
  end
  return false
end

-- Gehört jedes schon gebaute Teil auch zu dieser Zusammenstellung?
function Traincontroller.Builder:coversCreatedParts(trainBuilderIndex, trainParts)
  for builderKey, builderLocation in pairs(Trainassembly:getTrainBuilder(trainBuilderIndex) or {}) do
    if type(builderKey) == "number" and not self:usesPart(trainParts, builderKey) then
      local createdEntity = Trainassembly:getCreatedEntity(builderLocation["surfaceIndex"], builderLocation["position"])
      if createdEntity and createdEntity.valid then return false end
    end
  end
  return true
end

-- Stehen alle Wagen des Zugs noch im Trainbuilder?
function Traincontroller.Builder:isTrainComplete(trainBuilderIndex, trainParts)
  for builderKey, builderLocation in pairs(Trainassembly:getTrainBuilder(trainBuilderIndex) or {}) do
    if type(builderKey) == "number" and self:usesPart(trainParts, builderKey) then
      local createdEntity = Trainassembly:getCreatedEntity(builderLocation["surfaceIndex"], builderLocation["position"])
      if not (createdEntity and createdEntity.valid) then return false end
    end
  end
  return true
end
