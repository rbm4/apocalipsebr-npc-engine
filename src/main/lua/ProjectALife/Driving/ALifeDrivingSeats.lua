require "ProjectALife/Driving/ALifeCarGuard"
ProjectALife=ProjectALife or {}
local S={records={},live=0,idleOn=false,collisionGuards=setmetatable({},{__mode="k"})}
ProjectALife.DrivingSeats=S
S.captive=setmetatable({},{__mode="k"})

function S.record(npc)
    local guard=ProjectALife.CarGuard
    if guard==nil or not guard.seatOn() then return S.recordRaw(npc) end
    local ok,result=pcall(S.recordRaw,npc)
    if ok then return result end
    guard.vanished(npc,result)
    return nil
end

function S.recordRaw(npc)
    local r=S.records[npc]
    if not r then return end
    local data=npc:getModData()
    local native=npc:getVehicle()
    if data.ProjectALifeUID~=r.uid or data.ProjectALifeGeneration~=r.generation
            or getVehicleById(r.vehicle:getId())~=r.vehicle or native and native~=r.vehicle then return end
    local registry=ProjectALife.ActorRegistry
    local actor=registry and registry.peek and registry.peek(r.uid)
    if actor and (actor.generation~=r.generation or actor.lifecycle~="active") then return end
    local animation=ProjectALife.AnimationClient
    local announced=animation and animation.announcedOnline and animation.announcedOnline[r.announceKey or ("uid:"..r.uid..":"..r.generation)]
    if announced~=nil and npc:getOnlineID()~=announced then return end
    local fleet=ProjectALife.DrivingFleet
    if r.identity and fleet and fleet.vehicleIdentity(r.vehicle)~=r.identity then return end
    local occupant=r.vehicle:getCharacter(r.seat)
    if occupant and occupant~=npc then return end
    return r
end

function S.vehicle(npc)
    if npc==nil then return nil end
    local native=npc:getVehicle()
    if native then return native end
    local r=S.record(npc)
    return r and r.vehicle
end

function S.retain(car,npc,seat)
    if not isClient() or isServer() or not instanceof(npc,"IsoZombie") then return false end
    local data=npc:getModData()
    if not data.ProjectALifeUID or data.ProjectALifeGeneration==nil or npc:isDead()
            or car:getCharacter(seat)~=npc or npc:getVehicle() and npc:getVehicle()~=car then return false end
    local r=S.record(npc)
    if not r or r.vehicle~=car or r.seat~=seat then
        local fleet=ProjectALife.DrivingFleet
        r={npc=npc,vehicle=car,seat=seat,uid=data.ProjectALifeUID,generation=data.ProjectALifeGeneration,
            identity=fleet and fleet.vehicleIdentity(car),boarded=true,phase="seated",
            announceKey="uid:"..data.ProjectALifeUID..":"..data.ProjectALifeGeneration}
        if S.records[npc]==nil then S.live=S.live+1 end
        S.records[npc]=r
    end
    npc:setVehicle(nil)
    return true
end

function S.enter(car,seat,npc)
    if car==nil or npc==nil then return false end
    local current=S.vehicle(npc)
    if current and current~=car or car:getCharacter(seat) and car:getCharacter(seat)~=npc then return false end
    local data=npc:getModData()
    local networkSeat=isClient() and not isServer() and instanceof(npc,"IsoZombie")
        and data.ProjectALifeUID~=nil and data.ProjectALifeGeneration~=nil and not npc:isDead()
    local nativeCar=car
    if networkSeat then nativeCar=nil end
    if not car:enterRSync(seat,npc,nativeCar) then return false end
    S.retain(car,npc,seat)
    return true
end

function S.attach(car,npc,seat)
    if S.retain(car,npc,seat) then return true end
    npc:setVehicle(car)
    return true
end

function S.forget(npc,car)
    local r=S.records[npc]
    if not r or car and r.vehicle~=car then return end
    S.records[npc]=nil
    S.live=math.max(0,S.live-1)
    local data=npc:getModData()
    if r.visualFloor~=nil and not npc:getVehicle() and data.ProjectALifeUID==r.uid and data.ProjectALifeGeneration==r.generation then
        npc:setZ(r.visualFloor)
        if type(npc.setLastZ)=="function" then npc:setLastZ(r.visualFloor) end
    end
end

function S.bodyInCar(npc)
    local lab=ProjectALife.Experiments
    if npc==nil or lab==nil or not lab.enabled("car_seated_nocombat") then return false end
    local ok,car=pcall(S.vehicle,npc)
    return ok and car~=nil
end

function S.stillSeated(car,spec)
    local lab=ProjectALife.Experiments
    if lab==nil or not lab.enabled("car_driverdeath_exit") or car==nil or spec==nil then return false end
    local ok,seated=pcall(function()
        local body=ProjectALife.DrivingDemo.findNpc(spec.uid,spec.generation)
        return body~=nil and S.vehicle(body)==car
    end)
    return ok and seated==true
end

function S.onCarBody(car,sq)
    if sq==nil then return true end
    if type(sq.getVehicleContainer)=="function" and sq:getVehicleContainer()~=nil then return true end
    if type(car.isIntersectingSquare)=="function" and car:isIntersectingSquare(sq) then return true end
    return false
end

S.freed=0

function S.clearOfCar(car,npc)
    local lab=ProjectALife.Experiments
    if lab==nil or not lab.enabled("car_exit_free_square") or car==nil or npc==nil then return false end
    local ok,moved=pcall(function()
        local cell=getCell()
        if cell==nil then return false end
        local x,y,z=npc:getX(),npc:getY(),math.floor(npc:getZ())
        local fx,fy=math.floor(x),math.floor(y)
        if not S.onCarBody(car,cell:getGridSquare(fx,fy,z)) then return false end
        for ring=1,6 do
            local best,bestD
            for dx=-ring,ring do
                for dy=-ring,ring do
                    if math.max(math.abs(dx),math.abs(dy))==ring then
                        local c=cell:getGridSquare(fx+dx,fy+dy,z)
                        if c~=nil and c:isFree(false) and not c:isSolid() and not S.onCarBody(car,c) then
                            local cx,cy=c:getX()+0.5,c:getY()+0.5
                            local d=(cx-x)*(cx-x)+(cy-y)*(cy-y)
                            if bestD==nil or d<bestD then best,bestD=c,d end
                        end
                    end
                end
            end
            if best~=nil then
                local px,py=best:getX()+0.5,best:getY()+0.5
                npc:setX(px) npc:setY(py) npc:setZ(best:getZ())
                if type(npc.setLastX)=="function" then npc:setLastX(px) npc:setLastY(py) end
                S.freed=S.freed+1
                return true
            end
        end
        return false
    end)
    return ok and moved==true
end

function S.exit(car,npc)
    if car==nil or npc==nil then return false end
    if npc:getVehicle() and npc:getVehicle()~=car then return false end
    local r=S.record(npc)
    local seated=r and r.vehicle==car
    local result=car:exitRSync(npc)
    if seated and car:getSeat(npc)<0 then
        car:setCharacterPosition(npc,r.seat,"outside")
        result=true
    end
    S.clearOfCar(car,npc)
    S.forget(npc,car)
    return result
end

function S.ensure(member)
    local npc,car,seat=member.npc,member.vehicle,member.seat or 0
    local r=S.record(npc)
    if not r or r.vehicle~=car or r.seat~=seat or r.uid~=member.uid or r.generation~=member.generation
            or npc:isDead() or not ProjectALife.DrivingLifecycle.loaded(car) then return false end
    local brakes=ProjectALife.DrivingBrakeRelease
    if brakes and brakes.holding(car,npc) then return true end
    if not car:isSeatInstalled(seat) then return false end
    if car:getCharacter(seat)~=npc then
        if car:getCharacter(seat) or car:isSeatOccupied(seat) or not S.enter(car,seat,npc) then return false end
        r.repairs=(r.repairs or 0)+1
    end
    S.retain(car,npc,seat)
    return true
end

function S.member(key)
    if type(key)~="string" then return S.record(key) end
    for npc,r in pairs(S.records) do if r.uid==key and S.record(npc)==r then return r end end
end

function S.perfbOn()
    local lab=ProjectALife.Experiments
    local row=lab and lab.features and lab.features.perfb_zombie_handlers
    return row~=nil and row.enabled==true
end

function S.idleGate()
    local lab=ProjectALife.Experiments
    S.idleOn=lab~=nil and type(lab.enabled)=="function" and lab.enabled("perfe_seat_guard_idle")==true
    return S.idleOn
end

function S.guardCollision(npc)
    if S.idleOn==true and S.live<=0 then
        local passengers=ProjectALife.DrivingPassengers
        if passengers==nil or passengers.seatLatch~=true then return false end
    end
    local quick=S.perfbOn()
    local r
    if not quick or S.records[npc] then r=S.record(npc) end
    local source="seat cache"
    if not r then
        if quick and npc~=nil and type(npc.hasModData)=="function" and npc:hasModData()==false then return false end
        local passengers=ProjectALife.DrivingPassengers
        r=passengers and passengers.collisionSeat and passengers.collisionSeat(npc)
        source="server seating order"
    end
    if not r or npc:isDead() then return false end
    if type(npc.setVehicle4TestCollision)=="function" then npc:setVehicle4TestCollision(nil) end
    npc:setCollidable(false)
    local guard=S.collisionGuards[npc] or {}
    guard.uid,guard.generation,guard.at,guard.source=r.uid,r.generation,getTimestampMs(),source
    S.collisionGuards[npc]=guard
    return true
end

function S.coreOn(name)
    local lab = ProjectALife.Experiments
    return lab ~= nil and type(lab.enabled) == "function" and lab.enabled(name) == true
end

function S.sweepGuards(now)
    if not S.coreOn("core_seat_guard_sweep") then return end
    if now<(S.guardSweepAt or 0) then return end
    S.guardSweepAt=now+10000
    local gone={}
    for npc,guard in pairs(S.collisionGuards) do
        if now-(guard.at or 0)>30000 then gone[#gone+1]=npc end
    end
    for _,npc in ipairs(gone) do S.collisionGuards[npc]=nil end
end

function S.tick()
    S.sweepGuards(getTimestampMs())
    S.idleGate()
    local protection=ProjectALife.DrivingProtection
    if not protection then return end
    local guard=ProjectALife.CarGuard
    local guarded=guard~=nil and guard.seatOn()
    for npc,r in pairs(S.records) do
        if guarded then
            local ok,err=pcall(S.tickRecord,protection,npc,r)
            if not ok then guard.vanished(npc,err) end
        else S.tickRecord(protection,npc,r) end
    end
end

function S.tickRecord(protection,npc,r)
    do
        if S.record(npc)~=r or npc:isDead() then
            local data=npc:getModData()
            if data.ProjectALifeUID==r.uid and data.ProjectALifeGeneration==r.generation then
                if r.vehicle:getCharacter(r.seat)==npc then r.vehicle:clearPassenger(r.seat) end
                local native=npc:getVehicle()
                if not native or native==r.vehicle then
                    if native then npc:setVehicle(nil) end
                    ProjectALife.DrivingEntry.clear(npc)
                    npc:setCollidable(true)
                end
            end
            S.forget(npc,r.vehicle)
        else
            local passengers=ProjectALife.DrivingPassengers
            local b=passengers and passengers.source and S.captive[npc]~=r.uid and passengers.source(r.vehicle:getId())
            local spec=b and passengers.spec(b,r.uid,r.generation)
            if b and (not spec or spec.passengerPhase=="outside" or spec.passengerPhase=="walkaway") then
                S.exit(r.vehicle,npc)
                ProjectALife.DrivingEntry.clear(npc)
                npc:setCollidable(true)
            else
                local demo=ProjectALife.DrivingDemo
                if not demo or not demo.observeHeld or demo.observeHeld(r)~=false then protection.sync(r) end
            end
        end
    end
end

if type(Events)=="table" and Events.OnTick then Events.OnTick.Add(S.tick) end
if type(Events)=="table" and Events.OnZombieUpdate then Events.OnZombieUpdate.Add(S.guardCollision) end
return S
