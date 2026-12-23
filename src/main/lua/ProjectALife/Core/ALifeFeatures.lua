ProjectALife = ProjectALife or {}

if ProjectALife.Features ~= nil then return ProjectALife.Features end

local Features = {
    keys = {},
    metrics = { off = 0 },
}
ProjectALife.Features = Features

function Features.key(name)
    local key = Features.keys[name]
    if key == nil then
        key = "Feature_" .. tostring(name)
        Features.keys[name] = key
    end
    return key
end

function Features.on(name)
    local lab = ProjectALife.Experiments
    if lab == nil or type(lab.enabled) ~= "function" or lab.enabled("features_page") ~= true then return true end
    local options = ProjectALife.Options
    if options == nil or type(options.get) ~= "function" then return true end
    return options.get(Features.key(name)) ~= false
end

function Features.off(name)
    return not Features.on(name)
end

Features.handlers = {
    ALifeCarActionServer = "NpcCars", ALifeCarLeaveServer = "NpcCars", ALifeCarLifeServer = "NpcCars",
    ALifeCarOfflineServer = "NpcCars", ALifeCarReinforceServer = "NpcCars", ALifeCars2Server = "NpcCars",
    ALifeCarsStartServer = "NpcCars", ALifeDrivingFleetServer = "NpcCars", ALifeDrivingMultiplayerServer = "NpcCars",
    ALifeVehicleArrivals = "NpcCars", ALifeVehicleArrivalDoors = "NpcCars", ALifeVirtualTrafficServer = "NpcCars",
    ALifeMissionService = "Quests", ALifeTaskBoard = "Quests", ALifeTaskDirector = "Quests", ALifeTaskTalk = "Quests",
    ALifeVisitLeave = "Visitors",
    ALifeEndingDirector = "Endings", ALifeTowerWar = "Endings", ALifeEndingClient = "Endings",
}

Features.subsystems = { traffic_seed = "NpcCars" }

Features.memo = { values = {} }

function Features.frameOn(name)
    local handlers = ProjectALife.Handlers
    local stamp = handlers ~= nil and handlers.frameMs or nil
    if stamp == nil then return Features.on(name) end
    local memo = Features.memo
    if memo.stamp ~= stamp then
        local lab = ProjectALife.Experiments
        memo.stamp, memo.values = stamp, {}
        memo.live = lab ~= nil and type(lab.enabled) == "function" and lab.enabled("perf2_feature_memo") == true
    end
    if memo.live ~= true then return Features.on(name) end
    local value = memo.values[name]
    if value == nil then
        value = Features.on(name)
        memo.values[name] = value
    end
    return value
end

function Features.wrap(feature, fn)
    return function(...)
        if Features.frameOn(feature) then return fn(...) end
    end
end

function Features.subsystemOff(name)
    local feature = Features.subsystems[name]
    return feature ~= nil and not Features.on(feature)
end

function Features.denied(name)
    Features.metrics.off = Features.metrics.off + 1
    return false
end

return Features
