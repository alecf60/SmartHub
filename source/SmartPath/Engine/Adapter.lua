-- SmartPath standalone adapter; GPL-3.0-or-later. Upstream credits in ../THIRD_PARTY.md.
local _, ns = ...
local Adapter = {}; ns.SmartPathEngine=Adapter
local Path, Planner=ns.Path,ns.Planner
local function world(v) return {map=v.c,x=v.a,y=v.b} end
local function worldpoint(v,name) return {c=v.map,a=v.x,b=v.y,z=v.z,name=name or 'Waypoint'} end
local function region(v)
    local ok,id,pos=pcall(C_Map.GetMapPosFromWorldPos,v.map,CreateVector2D(v.x,v.y))
    if ok and id then
        local info=C_Map.GetMapInfo(id)
        if info and pos and C_Map.GetMapInfoAtPosition and info.mapType~=3 then
            local x,y=pos.x,pos.y; if pos.GetXY then x,y=pos:GetXY() end
            if x and y then local fine=C_Map.GetMapInfoAtPosition(id,x,y); if fine then info=fine end end
        end
        if info and info.name then return info.name end
    end
    return 'destination'
end
local function name(v,target)
    if v.kind=='goal' then return target.name or 'destination' end
    if v.kind=='taxi' then return ns.TaxiNodes[v.id].name end
    if v.kind=='teleport' and v.label then return v.label end
    if v.kind=='dock' then local d=ns.Docks[v.id]; return d.site and (d.site..' '..(d.name or '')) or (region(v)..' dock') end
    if v.label then return v.label end
    return region(v)
end
local function movement(settings,yards,wet)
    wet=math.max(0,wet or 0)
    -- The baked grid uses 3 running yards per water yard. Until the exact geometry is found this is an estimate.
    local land=math.max(0,yards-3*wet); local swim=wet/(settings.aquatic and 7.05 or 4.72)
    local best,mode=land/7+swim,'Run'
    local methods={{'mount60','Mount (60%)',11.2,3},{'mount100','Mount (100%)',14,3},{'travel','Travel Form',9.8,0},{'wolf','Ghost Wolf',9.8,0},{'cat','Cat Form',9.1,0}}
    for _,m in ipairs(methods) do if settings[m[1]] and land>0 then local t=land/m[3]+m[4]+swim; if t<best then best,mode=t,m[2] end end end
    if wet>0 then local water=settings.aquatic and 'Aquatic Form' or 'Swim'; mode=land>0 and (mode..' / '..water) or water end
    return best,mode
end
Adapter.Movement=movement
local factionRoutes={}
local plannerCache={}
local noFaction={}
local function routesForFaction(faction)
    local key=faction or noFaction
    local routes=factionRoutes[key]
    if not routes then
        routes={}
        for id,route in pairs(ns.Routes) do
            if not route.guardedFaction or route.guardedFaction==faction then routes[id]=route end
        end
        factionRoutes[key]=routes
    end
    return routes
end
local function movementProfile(db)
    local key,settings=0,{}
    for index,method in ipairs({'mount60','mount100','travel','wolf','cat','aquatic'}) do
        if db[method] then key=key+2^(index-1); settings[method]=true end
    end
    return key,settings
end

-- Personal transportation: only learned, enabled, usable travel spells.
local spellDefs={
 {18960,'Teleport: Moonglade','DRUID',1,7992,-2680},
 {3561,'Teleport: Stormwind','MAGE',0,-9003,870,17031,10059},
 {3562,'Teleport: Ironforge','MAGE',0,-4614,-915,17031,11416},
 {3565,'Teleport: Darnassus','MAGE',1,9664,2526,17031,11419},
 {3563,'Teleport: Undercity','MAGE',0,1773,61,17031,11418},
 {3566,'Teleport: Thunder Bluff','MAGE',1,-965,283,17031,11420},
 {3567,'Teleport: Orgrimmar','MAGE',1,1470,-4222,17031,11417},
 {1297659,'Teleport: Dalaran','MAGE'},
}
Adapter.TeleportDefs=spellDefs
local function known(id)
    for _,fn in ipairs({IsPlayerSpell or false,IsSpellKnown or false,C_SpellBook and C_SpellBook.IsSpellKnown or false}) do
        if fn then local ok,v=pcall(fn,id); if ok and v then return true end end
    end
    return false
end
Adapter.KnownTravelSpell=known
local function count(id)
    local fn=C_Item and C_Item.GetItemCount or GetItemCount
    if not fn then return 0 end
    local ok,n=pcall(fn,id); return ok and tonumber(n) or 0
end
local function cooldown(id,item)
    local fns
    if item then fns={(C_Container and C_Container.GetItemCooldown) or false,GetItemCooldown or false}
    else fns={(C_Spell and C_Spell.GetSpellCooldown) or false,GetSpellCooldown or false} end
    local ok,a,b,c
    for _,fn in ipairs(fns) do
        if fn then
            ok,a,b,c=pcall(fn,id)
            if ok and (type(a)=='table' or type(a)=='number') then break end
        end
    end
    if not ok then return nil end
    if type(a)=='table' then c=a.isEnabled; b=a.duration; a=a.startTime end
    if c==0 or c==false or type(a)~='number' or type(b)~='number' then return nil end
    return math.max(0,a+b-GetTime())
end
local function usable(id,reagent)
    if not known(id) then return false end
    if reagent and count(reagent)<1 then return false end
    local fn=C_Spell and C_Spell.IsSpellUsable or IsUsableSpell
    if fn then local ok,u=pcall(fn,id); if ok and u==false then return false end end
    return true
end
local function bindName() return GetBindLocation and GetBindLocation() or nil end
-- Forever's Classic map IDs and verified innkeeper coordinates.
-- The innkeeper location is an estimate of the actual bind arrival, replaced by observation.
local innRows={
 {1453,60.4,75.3,'Stormwind City','Stormwind','Trade District','The Gilded Rose','Gilded Rose'},
 {1455,18.1,51.5,'Ironforge','The Commons','Stonefire Tavern'},
 {1457,67.4,15.7,'Darnassus',"Craftsmen's Terrace"},
 {1458,67.7,37.9,'Undercity','Trade Quarter'},
 {1431,73.5,46.8,'Darkshire','Scarlet Raven Tavern'},
 {1437,10.7,61.0,'Menethil Harbor','Deepwater Tavern'},
 {1436,52.9,53.7,'Sentinel Hill'},
 {1424,50.6,57.1,'Southshore'},
}
local function normalize(s)
    return type(s)=='string' and s:lower():gsub("^%s+",""):gsub("%s+$","") or ''
end
local function inferHome(n)
    local key=normalize(n)
    if key=='' then return end
    for _,row in ipairs(innRows) do
        for i=4,#row do
            if normalize(row[i])==key then
                local ok,map,p=pcall(function() return C_Map.GetWorldPosFromMapPos(row[1],CreateVector2D(row[2]/100,row[3]/100)) end)
                if ok and map and p then
                    local x,y
                    if p.GetXY then x,y=p:GetXY() else x,y=p.x,p.y end
                    if type(x)=='number' and type(y)=='number' then return {name=n,map=map,x=x,y=y,estimated=true} end
                end
            end
        end
    end
end
local function resolveHome(db)
    local n=bindName(); if not n or n=='' then return end
    local home=db.travelHome
    if home and home.owner==UnitGUID('player') and home.name==n and type(home.map)=='number' and type(home.x)=='number' and type(home.y)=='number' then return home end
    return inferHome(n)
end
Adapter.ResolveHome=resolveHome
function Adapter.RecordBind(db,p)
    local n=bindName()
    if p and n and n~='' then db.travelHome={name=n,owner=UnitGUID('player'),map=p.c,x=p.a,y=p.b,estimated=true} end
end
local cachedKey,cachedTeleports
local function travelOptions(db,a)
    local list,ready,keys={},{},{}
    local flags=db.personalTravel or {}
    local class=select(2,UnitClass('player'))
    local function add(id,label,map,x,y,cast,wait,bind,actual,learned)
        if type(wait)~='number' or wait>1.5 or not map or not x or not y then return end
        if a.c==map and (a.a-x)^2+(a.b-y)^2<100^2 then return end
        local v={spell=id,actual=actual or id,label=label,map=map,x=x,y=y,cast=cast,bind=bind or nil,learned=learned}
        list[#list+1]=v; ready[#list]=ns.NowMs()+wait*1000
        keys[#keys+1]=table.concat({id,v.actual,map,x,y,cast,label},':')
    end
    for _,d in ipairs(spellDefs) do
        local id,label,cl,map,x,y,reagent,portal=unpack(d)
        if class==cl then
            local recorded=db.travelArrivals and db.travelArrivals[id]
            if recorded and not map then map,x,y=recorded.map,recorded.x,recorded.y end
            local wait=flags[tostring(id)]~=false and usable(id,reagent) and cooldown(id) or nil
            local pw=portal and flags['portal'..portal]==true and usable(portal,17032) and cooldown(portal) or nil
            if pw and (not wait or pw+2<wait) then
                add(id,'Portal: '..label:gsub('^Teleport: ',''),map,x,y,12000,pw,false,portal,recorded~=nil)
            elseif wait then add(id,label,map,x,y,10000,wait,false,id,recorded~=nil) end
        end
    end
    local home=resolveHome(db)
    if home then
        if flags.hearth~=false and count(6948)>0 then add(8690,'Hearthstone: '..home.name,home.map,home.x,home.y,10000,cooldown(6948,true),true,8690,not home.estimated) end
        if class=='SHAMAN' and flags.astral~=false and usable(556) then add(556,'Astral Recall: '..home.name,home.map,home.x,home.y,10000,cooldown(556),true,556,not home.estimated) end
    end
    local key=table.concat(keys,'|')
    if cachedKey~=key then cachedKey=key; cachedTeleports=list end
    return cachedTeleports,ready,key
end
function Adapter.HomeStatus(db)
    local h=resolveHome(db); local n=bindName() or 'unknown'; local wait=cooldown(6948,true)
    return n..'; '..(h and (h.estimated and 'estimated inn location' or 'learned arrival') or 'unrecognized bind')..'; '..(wait and (math.floor(wait)..'s cooldown') or 'cooldown unavailable')..'; item count '..count(6948)
end
function Adapter.TravelSignature(db,a)
    if not a then return '' end
    local list,ready,key=travelOptions(db,a)
    local status={key}
    for i,v in ipairs(list) do status[#status+1]=tostring(ready[i]-ns.NowMs()>1500) end
    return table.concat(status,'|')
end
function Adapter.RecordArrival(db,id,p)
    if not p then return end
    if id==8690 or id==556 then
        local n=bindName(); if n then db.travelHome={name=n,owner=UnitGUID('player'),map=p.c,x=p.a,y=p.b} end
        return
    end
    for _,d in ipairs(spellDefs) do
        if id==d[1] or id==d[8] then
            db.travelArrivals=db.travelArrivals or {}; db.travelArrivals[d[1]]={map=p.c,x=p.a,y=p.b}; return
        end
    end
end
function Adapter.IsTravelSpell(id)
    if id==8690 or id==556 then return true end
    for _,d in ipairs(spellDefs) do if id==d[1] or id==d[8] then return true end end
    return false
end

-- A completed departure is not a valid flight destination again during the
-- same journey. The restriction is local to this request, never SavedVariables.
function Adapter.FilterTaxiPaths(paths,departed)
    if not departed or not next(departed) then return paths end
    local filtered={}
    for _,edge in ipairs(paths) do
        if not departed[edge.to] then filtered[#filtered+1]=edge end
    end
    return filtered
end
local function buildOptions(a,b,db,walks,departed)
    local faction=UnitFactionGroup('player')
    local routes=routesForFaction(faction)
    local known={}; local unknown={}; for id,node in pairs(ns.TaxiNodes) do
        local seen=db.engineTaxi and db.engineTaxi[id]
        if seen~=false then known[id]=true; if seen~=true and not node.class then unknown[id]=true end end
    end
    local profile,settings=movementProfile(db)
    local teleports,teleportReady=travelOptions(db,a)
    return {from=world(a),to=world(b),now=ns.NowMs(),walkSpeed=7,walkDuration=function(yards) return movement(settings,yards) end,strictFastest=true,cache=(departed and next(departed)) and {} or plannerCache,walkProfile=profile,
        faction=faction,class=select(2,UnitClass('player')),otherFaction=false,taxiKnown=known,docks=ns.Docks,routes=routes,taxiNodes=ns.TaxiNodes,taxiPaths=Adapter.FilterTaxiPaths(ns.TaxiPaths,departed),
        portals=ns.Portals,teleports=teleports,teleportReady=teleportReady,hearthMinimumSavings=0,landmasses=ns.Landmasses,baked=ns.Walks,bakedZones=ns.WalkZones,walks=walks,anchors=ns.db and ns.Timetable.Anchors() or {},taxiTimes=ns.db and ns.TaxiTimes.Snapshot() or nil},unknown,settings
end
local function key(a,b) return string.format('%d:%.6f:%.6f:%s>%d:%.6f:%.6f:%s',a.map,a.x,a.y,tostring(a.z or ''),b.map,b.x,b.y,tostring(b.z or '')) end
function Adapter.Plan(a,b,db,callback,departed)
    local cancelled=false; local job; local probes,walks={},{}; local attempts=0
    local options,unknown,settings=buildOptions(a,b,db,walks,departed)
    -- A verified local route is an independent baseline, not just a graph estimate.
    local direct, directChecked
    local function done(r,reason)
        if cancelled then return end
        if direct and (not r or direct.eta<=r.eta) then callback(direct) else callback(r,reason) end
    end
    local function publish(plan)
        if not plan then done(nil,'No available route'); return end
        local r={steps={},eta=0,estimated=false,originMap=a.map}
        for _,leg in ipairs(plan.legs) do
            local n=name(leg.to,b); local from=worldpoint(leg.from,name(leg.from,b)); local to=worldpoint(leg.to,n)
            local step={point=to,from=from,routeID=leg.route}; local seconds=(leg.arrive-leg.depart+(leg.wait or 0))/1000
            if leg.mode=='walk' then
                local probe=probes[key(leg.from,leg.to)]
                if probe and probe.remote then
                    step.label='Go to '..n..' (estimated)'; r.estimated=true; r.remoteEstimate=true
                else
                    if not probe or not probe.points then done(nil,'Terrain route could not be verified'); return end
                    local mode; seconds,mode=movement(settings,probe.cost,probe.points.wet); step.label=((mode=='Swim' or mode=='Aquatic Form') and 'Swim' or 'Run')..' to '..n; step.bends={}
                    for i=2,#probe.points do step.bends[#step.bends+1]=worldpoint(probe.points[i],n) end
                end
                if leg.to.kind=='taxi' then step.label='Go to '..n..' Flight Path' end
            elseif leg.mode=='teleport' then
                step.transport='Teleport'; step.spell=leg.teleport.actual or leg.teleport.spell; step.label='Use '..leg.teleport.label; step.point.name=leg.teleport.label
            elseif leg.mode=='flight' then
                step.transport='Fly'; step.label='Fly to '..n; step.departureTaxi=leg.from.id; step.arrivalTaxi=leg.to.id
                for _,hop in ipairs(leg.hops or {}) do if unknown[hop.from] or unknown[hop.to] then r.unknownFlight=true end end
            else
                step.transport=leg.mode; step.label='Take '..leg.mode..' to '..n
            end
            if leg.estimated then r.estimated=true end
            r.eta=r.eta+math.max(0,seconds); r.steps[#r.steps+1]=step
        end
        done(r)
    end
    local solve
    solve=function()
        if cancelled then return end
        attempts=attempts+1
        if attempts>12 then done(nil,'Terrain search needs more data'); return end
        job=Path.Run(function(j) return Planner.Plan(options,j) end,function(plan,err)
            if cancelled then return end
            if not plan then done(nil,err or 'No available route'); return end
            -- A personal teleport inside the destination zone must beat a real ground route.
            -- Only probe on demand, so ordinary local routing is not slowed down.
            if a.map==b.map and not directChecked then
                local usesPersonal=false
                for _,leg in ipairs(plan.legs) do if leg.mode=='teleport' then usesPersonal=true; break end end
                if usesPersonal then
                    directChecked=true
                    local from,to=world(a),world(b)
                    job=Path.Find(from.map,from,to,function(points,cost)
                        if cancelled then return end
                        local last=points and points[#points]
                        local good=last and type(cost)=='number' and cost>=0 and (last.x-to.x)^2+(last.y-to.y)^2<=30^2
                        if good then
                            local seconds,mode=movement(settings,cost,points.wet)
                            local n=b.name or 'destination'
                            local step={point=worldpoint(to,n),from=worldpoint(from,'Current location'),bends={},label=((mode=='Swim' or mode=='Aquatic Form') and 'Swim' or 'Run')..' to '..n}
                            for i=2,#points do step.bends[#step.bends+1]=worldpoint(points[i],n) end
                            direct={steps={step},eta=seconds,estimated=false,originMap=a.map}
                            probes[key(from,to)]={points=points,cost=cost}
                            walks[#walks+1]={from=from,to=to,cost=cost}
                            solve()
                        else
                            -- No verified direct baseline: retain the normal terrain search.
                            solve()
                        end
                    end,false,nil,true)
                    return
                end
            end
            local queue={}
            local travelled=false; local personallyTeleported=false
            for _,leg in ipairs(plan.legs) do
                if leg.mode=='walk' then
                    local k=key(leg.from,leg.to)
                    if not probes[k] then
                        -- Do not block the first actionable departure on remote terrain decoding.
                        -- The graph already supplies an estimated cost; validate locally after travel.
                        if (personallyTeleported and not direct) or (travelled and leg.to.kind=='goal' and a.map~=b.map) then
                            probes[k]={remote=true}
                        else
                            queue[#queue+1]={leg=leg,k=k}
                        end
                    end
                else travelled=true; if leg.mode=='teleport' then personallyTeleported=true end end
            end
            if #queue==0 then publish(plan); return end
            local index=1; local replan=false
            local function nextProbe()
                if cancelled then return end
                local entry=queue[index]
                if not entry then if replan then solve() else publish(plan) end; return end
                local leg=entry.leg
                job=Path.Find(leg.from.map,leg.from,leg.to,function(points,cost)
                    if cancelled then return end
                    local last=points and points[#points]
                    local limit=leg.to.kind=='goal' and 30 or 35
                    local good=last and type(cost)=='number' and (last.x-leg.to.x)^2+(last.y-leg.to.y)^2<=limit^2
                    probes[entry.k]={points=good and points or nil,cost=good and cost or false}
                    if leg.estimated then
                        walks[#walks+1]={from=leg.from,to=leg.to,cost=good and cost or false}; replan=true
                    elseif not good then done(nil,'Terrain route could not be verified'); return end
                    index=index+1; nextProbe()
                end,false,nil,true)
            end
            nextProbe()
        end)
    end
    solve()
    return function() cancelled=true; if job then Path.Cancel(job) end end
end
function Adapter.Scan(db)
    if not GetTaxiMapID or not C_TaxiMap or not TaxiNodeGetType then return false end
    local map=GetTaxiMapID(); if not map then return false end
    local nodes=C_TaxiMap.GetAllTaxiNodes(map) or {}; local listed={}; local continent,currentTaxi
    db.engineTaxi=db.engineTaxi or {}
    for _,node in ipairs(nodes) do
        local k=node.slotIndex and TaxiNodeGetType(node.slotIndex)
        local data=ns.TaxiNodes[node.nodeID]
        if data and (k=='CURRENT' or k=='REACHABLE') then listed[node.nodeID]=true; db.engineTaxi[node.nodeID]=true; continent=data.map; if k=='CURRENT' then currentTaxi=node.nodeID end end
    end
    if not continent then return false end
    -- Only rule out a directly linked node; disconnected taxi networks can show known nodes as DISTANT.
    for _,edge in ipairs(ns.TaxiPaths) do
        if listed[edge.from] and not listed[edge.to] and ns.TaxiNodes[edge.to].map==continent and not ns.TaxiNodes[edge.to].class then db.engineTaxi[edge.to]=false end
    end
    return true,currentTaxi
end
