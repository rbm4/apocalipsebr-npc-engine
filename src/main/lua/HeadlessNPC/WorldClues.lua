-- Bridge detached server evidence to the original investigation and building-search policies.
local Investigation = require "ProjectALife/Senses/ALifeInvestigation"
local Clues = require "ProjectALife/Senses/ALifeClues"

local function newer(id, previous)
    return previous == nil or #id > #previous or (#id == #previous and id > previous)
end

local function near(body, point)
    return body.z == point.z and (body.x-point.x)^2 + (body.y-point.y)^2 <= 2.25
end

return function(port, actor, shell)
    local sample, soundHigh, claim, route, goals, goalIndex, deadline, visited
    local searches, roomsVisited, soundLeads = 0, 0, 0
    local planner = {}

    function planner.observe(world)
        if world == nil or world.sample == sample then return end
        sample = world.sample
        local knowledge = world.knowledge
        if knowledge == nil then return end
        local previousHigh = soundHigh
        for _, clue in ipairs(knowledge.clues or {}) do
            if clue.kind == "sound" then
                if newer(clue.id, previousHigh) then
                    Investigation.note(clue.x, clue.y, clue.z, clue.radius, 20000, nil, "noise",
                        nil, nil, clue.ageMs, clue.occluded)
                end
                if newer(clue.id, soundHigh) then soundHigh = clue.id end
            else
                local kind = clue.kind == "player_built" and "playerBuilt" or clue.kind
                Clues.record(kind, clue.x, clue.y, clue.z, nil, clue.buildingId)
            end
        end
    end

    function planner.stop()
        if route ~= nil and route.status == "running" then port.cancelRoute(route) end
        if claim ~= nil then Clues.release(actor, claim.key) end
        route, claim, goals, goalIndex, deadline, visited = nil, nil, nil, nil, nil, nil
    end

    function planner.status()
        return searches, roomsVisited, soundLeads
    end

    function planner.tick(now, body, world)
        if world == nil or world.knowledge == nil then planner.stop(); return false end
        if route ~= nil then
            if route.status == "running" then return true end
            if route.status ~= "complete" then
                if claim ~= nil then Clues.cooldowns[claim.key] = now + 5000 end
                planner.stop()
                return false
            end
            route = nil
        end
        if port.routeBusy() then return false end
        if claim ~= nil then
            if now >= deadline or not Clues.hold(actor, claim.key, now) then planner.stop(); return false end
            if goals == nil and not near(body, claim) then
                route = port.route(claim)
                if route == nil then planner.stop(); return false end
                return true
            end
            if goals == nil then
                for _, building in ipairs(world.knowledge.buildings or {}) do
                    if claim.key == "b:" .. building.id then
                        goals = Clues.roomsToSearch(nil, Clues.maximumRooms, building)
                        break
                    end
                end
                if goals == nil and string.sub(claim.key, 1, 2) == "b:" then
                    Clues.cooldowns[claim.key] = now + 5000
                    planner.stop()
                    return false
                end
                goals, goalIndex, visited = goals or {}, 1, 0
            end
            while goalIndex <= #goals do
                local goal = goals[goalIndex]
                if not near(body, goal) then
                    route = port.route(goal)
                    if route ~= nil then return true end
                else
                    roomsVisited = roomsVisited + 1
                    visited = visited + 1
                end
                goalIndex = goalIndex + 1
            end
            if visited > 0 or string.sub(claim.key, 1, 2) ~= "b:" then
                Clues.markSearched(actor, claim.key, now)
                searches = searches + 1
            else
                Clues.cooldowns[claim.key] = now + 5000
                Clues.release(actor, claim.key)
            end
            claim, goals, goalIndex, deadline, visited = nil, nil, nil, nil, nil
            return false
        end
        local heard = Investigation.destinationFor(actor, shell, now)
        if heard ~= nil and heard.z == body.z and Clues.mayInvestigate(actor, shell, now) then
            route = port.route(heard)
            if route ~= nil then
                Clues.beginInvestigating(actor, shell, now, 15000)
                Investigation.consume(actor, heard)
                soundLeads = soundLeads + 1
                return true
            end
        end
        local zone = Clues.selectZone(actor, shell, now, Clues.searchRadius, world.knowledge.squares)
        if zone ~= nil and zone.z == body.z then
            claim, deadline = zone, now + 45000
            return planner.tick(now, body, world)
        elseif zone ~= nil then
            Clues.release(actor, zone.key)
        end
        return false
    end
    return planner
end
