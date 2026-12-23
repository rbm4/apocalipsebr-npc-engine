ProjectALife = ProjectALife or {}
if ProjectALife.VehicleList then return ProjectALife.VehicleList end

local List = { limit = 1024 }
ProjectALife.VehicleList = List

function List.eachIn(list, fn)
    if list == nil or type(fn) ~= "function" then return 0 end
    local seen = 0
    if list.iterator ~= nil then
        local made, iterator = pcall(list.iterator, list)
        if made and iterator ~= nil then
            for _ = 1, List.limit do
                if not iterator:hasNext() then break end
                seen = seen + 1
                fn(iterator:next())
            end
            return seen
        end
    end
    if list.toArray ~= nil then
        local made, array = pcall(list.toArray, list)
        if made and type(array) == "table" then
            for _, vehicle in pairs(array) do
                if seen >= List.limit then break end
                seen = seen + 1
                fn(vehicle)
            end
            return seen
        end
    end
    if list.size ~= nil and list.get ~= nil then
        for index = 0, math.min(list:size(), List.limit) - 1 do
            seen = seen + 1
            fn(list:get(index))
        end
    end
    return seen
end

function List.each(cell, fn)
    if cell == nil or cell.getVehicles == nil then return 0 end
    local made, list = pcall(cell.getVehicles, cell)
    if not made then return 0 end
    return List.eachIn(list, fn)
end

return List
