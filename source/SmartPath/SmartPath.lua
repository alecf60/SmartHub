local _, ns = ...
local db, target, kind, route
local animP,animQ,transportWait
local revision=0
local backendCache,backendPending={},{}
local routeReason,selectedQuestID
local direction
local routeRevision
local departedTaxi={}
local flightDeparture,landingUntil,landingPoint,landingStable
local flightTarget
local flightOrigin
local lastTaxiDeparture,lastTaxiPosition,lastTaxiAt
local travelSignature,travelCast,travelStarted,travelOrigin,travelLoading
local travelChecks={}
local function targetKey(b) return string.format('%s:%.5f:%.5f',b.map,b.x,b.y) end
local function backend() return ns.SmartPathEngine end
local f=CreateFrame('Frame'); local function say(s) print('|cff55ff55SmartPath:|r '..s) end
local function xy(p)
    if not p then return end
    if type(p.GetXY)=='function' then return p:GetXY() end
    return p.x,p.y
end
local function point(m,p,name)
    if not m or not p then return end
    local x,y=xy(p)
    if type(x)~='number' or type(y)~='number' then return end
    local vector=p
    if type(p.GetXY)~='function' and type(CreateVector2D)=='function' then vector=CreateVector2D(x,y) end
    local ok,c,w=pcall(C_Map.GetWorldPosFromMapPos,m,vector)
    if not ok or not c or not w then return end
    local a,b=xy(w)
    if type(a)~='number' or type(b)~='number' then return end
    return {map=m,x=x,y=y,c=c,a=a,b=b,name=name or 'Destination'}
end
local function player() local m=C_Map.GetBestMapForUnit('player'); return m and point(m,C_Map.GetPlayerMapPosition(m,'player'),'Current location') end
local function dist(a,b) if not a or not b or a.c~=b.c then return math.huge end return math.sqrt((a.a-b.a)^2+(a.b-b.b)^2) end
local methods={{'mount60','60% mount',11.2,3},{'mount100','100% mount',14,3},{'travel','Travel Form',9.8,0},{'aquatic','Aquatic Form',7.05,0},{'wolf','Ghost Wolf',9.8,0},{'cat','Cat Form (30% speed)',9.1,0}}
-- Embedded planner: no external addon or direct-line fallback.
local function plan(a,b,channel)
    if not a or not b then return end
    channel=channel or 'active'
    if channel=='active' and (UnitOnTaxi('player') or landingUntil) then return nil,'calculating' end
    local key=targetKey(b)
    -- A click on a hovered marker adopts its search rather than launching a second one.
    if channel=='active' and not next(departedTaxi) then
        local cached=backendCache.hover
        if cached and cached.key==key and cached.rev==revision and GetTime()-cached.at<30 and dist(a,cached.origin)<100 then
            backendCache.active=cached; backendCache.hover=nil
        end
        local h=backendPending.hover
        if h and h.key==key and h.rev==revision and dist(a,h.origin)<100 and not backendPending.active then
            backendPending.hover=nil; backendPending.active=h; h.channel='active'
        end
    end
    local old=backendCache[channel]
    if old and old.key==key and old.rev==revision and GetTime()-old.at<30 and dist(a,old.origin)<100 then return old.route,old.reason end
    local pending=backendPending[channel]
    if not pending or pending.key~=key or pending.rev~=revision or dist(a,pending.origin)>=100 then
        if pending and pending.cancel then pending.cancel() end
        local request={key=key,rev=revision,channel=channel,origin=a}; backendPending[channel]=request
        local function received(r,reason)
            local channel=request.channel
            if backendPending[channel]~=request then return end
            backendPending[channel]=nil
            if request.rev~=revision or (channel=='active' and (UnitOnTaxi('player') or landingUntil)) then return end
            backendCache[channel]={key=key,at=GetTime(),origin=a,rev=request.rev,route=r,reason=reason}
            if channel=='active' and target and target.map==b.map and math.abs(target.x-b.x)<.00001 and math.abs(target.y-b.y)<.00001 then route=r; routeReason=reason; routeRevision=request.rev end
        end
        local ok,cancel=pcall(backend().Plan,a,b,db,received,channel=='active' and departedTaxi or nil)
        if ok then request.cancel=cancel else received(nil,'Planner error: '..tostring(cancel)) end
        if backendPending[channel]~=request then local result=backendCache[channel]; return result and result.route,result and result.reason end
    end
    if old and old.key==key and old.rev==revision and dist(a,old.origin)<100 then return old.route,old.reason end
    return nil,'calculating'
end
local function timefmt(t) return string.format('%dm %02ds',math.floor(t/60),math.floor(t%60)) end
local ARRIVAL_RADIUS=50
local arrow=CreateFrame('Frame',nil,UIParent)
arrow:SetSize(190,85); arrow:SetPoint('CENTER',UIParent,'CENTER',0,180)
arrow:SetMovable(true); arrow:SetClampedToScreen(true); arrow:EnableMouse(true)
arrow:RegisterForDrag('LeftButton'); arrow:Hide()
local dragging=false
local function saveArrowPosition()
    if not db then return end
    local x,y=arrow:GetCenter()
    local px,py=UIParent:GetCenter()
    if type(x)=='number' and type(y)=='number' and type(px)=='number' and type(py)=='number' then
        db.arrowPosition={x=x-px,y=y-py}
    end
end
local function stopArrowDrag()
    if dragging then
        arrow:StopMovingOrSizing(); dragging=false; saveArrowPosition()
    end
end
local function applyArrowLock()
    if db.arrowLocked then stopArrowDrag() end
    arrow:EnableMouse(not db.arrowLocked)
end
local function restoreArrowPosition()
    local pos=db.arrowPosition
    if type(pos)=='table' and type(pos.x)=='number' and type(pos.y)=='number' and math.abs(pos.x)<math.huge and math.abs(pos.y)<math.huge then
        arrow:ClearAllPoints(); arrow:SetPoint('CENTER',UIParent,'CENTER',pos.x,pos.y)
    end
    applyArrowLock()
end
arrow:SetScript('OnDragStart',function(self)
    if db and not db.arrowLocked then self:StartMoving(); dragging=true end
end)
arrow:SetScript('OnDragStop',stopArrowDrag)
arrow:SetScript('OnHide',stopArrowDrag)
local tex=arrow:CreateTexture(nil,'ARTWORK'); tex:SetSize(48,48); tex:SetPoint('TOP'); tex:SetTexture('Interface\\AddOns\\SmartPath\\Arrow'); local label=arrow:CreateFontString(nil,'OVERLAY','GameFontNormal'); label:SetPoint('TOP',tex,'BOTTOM',0,-2); local distance=arrow:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall'); distance:SetPoint('TOP',label,'BOTTOM',0,-3)
local function clear() departedTaxi={}; flightDeparture=nil; flightTarget=nil; flightOrigin=nil; local p=backendPending.active; backendPending.active=nil; if p and type(p.cancel)=='function' then pcall(p.cancel) end; backendCache.active=nil; target=nil; route=nil; kind=nil; selectedQuestID=nil; animP=nil; animQ=nil; transportWait=nil; arrow:Hide() end
local function destinationDistance(p,q)
    local d=dist(p,q)
    if d<math.huge then return math.floor(d)..' yd to destination' end
end
local function showPending(p)
    animP=nil; animQ=nil
    label:SetText('Calculating route...')
    distance:SetText('Finding travel connections')
    tex:SetAlpha(.45); tex:SetRotation(0)
    if p and target and p.c==target.c then
        animP=p; animQ=target
        local heading=GetPlayerFacing()
        if heading and direction then tex:SetRotation(direction(p,target,heading)) end
    end
    arrow:Show()
end
local function selectPoint(p,k)
    -- Native tracking and the mouse observer may report the same click twice.
    if p and target and kind==k and targetKey(p)==targetKey(target) then return end
    clear(); target=p; kind=k
    if p then
        local origin=player()
        showPending(origin)
        route,routeReason=plan(origin,p); routeRevision=revision
    end
end
local function pinPoint() local p=C_Map.GetUserWaypoint(); return p and point(p.uiMapID,p.position,'Map pin') end
local function questPoint(pin)
    local m=pin.GetMap and pin:GetMap(); local id=m and m.GetMapID and m:GetMapID() or (WorldMapFrame and WorldMapFrame:GetMapID())
    local x,y;if pin.GetPosition then x,y=pin:GetPosition() end
    if type(x)~='number' or type(y)~='number' then x,y=pin.x,pin.y end
    local qid=pin.questID or (pin.GetQuestID and pin:GetQuestID()) or (pin.questInfo and pin.questInfo.questID)
    local title=qid and C_QuestLog and C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(qid)
    if id and type(x)=='number' and type(y)=='number' then return point(id,{x=x,y=y},title or 'Quest objective'),qid end
    return nil,qid
end
local function pinSelected()
    return C_SuperTrack and C_SuperTrack.IsSuperTrackingUserWaypoint and C_SuperTrack.IsSuperTrackingUserWaypoint()
end
local lastNativePin=false
local lastNativeQuest
local questClickInProgress=false
local function trackedQuest()
    local q=C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID and C_SuperTrack.GetSuperTrackedQuestID()
    if type(q)=='number' and q>0 then return q end
end
local function nativeQuestPoint(q)
    if not q or not C_QuestLog then return end
    local m=GetQuestUiMapID and GetQuestUiMapID(q,true)
    if not m or m<=0 then m=GetQuestUiMapID and GetQuestUiMapID(q,false) end
    local pois=m and m>0 and C_QuestLog.GetQuestsOnMap and C_QuestLog.GetQuestsOnMap(m)
    local wmap,x,y
    if C_QuestLog.GetNextWaypoint then wmap,x,y=C_QuestLog.GetNextWaypoint(q) end
    local loc=ns.Planner.QuestDestination(q,C_QuestLog.GetTitleForQuestID(q),C_QuestLog.IsComplete and C_QuestLog.IsComplete(q),m,pois,{uiMapID=wmap,x=x,y=y})
    if loc then return point(loc.uiMapID,{x=loc.x,y=loc.y},loc.label) end
end
local function syncSelection()
    -- Do not process native selection changes halfway through a map click.
    -- The mouse observer reconciles the final state on release.
    if questClickInProgress or (WorldMapFrame and WorldMapFrame:IsShown() and type(IsMouseButtonDown)=='function' and IsMouseButtonDown('LeftButton')) then return end
    local selected=pinSelected() and true or false
    local q=trackedQuest()
    local pinChanged=selected~=lastNativePin
    local questChanged=q~=lastNativeQuest
    local oldQuest=lastNativeQuest
    lastNativePin=selected; lastNativeQuest=q
    if pinChanged and selected then
        local p=pinPoint(); if p then selectPoint(p,'pin') end
    elseif pinChanged and not selected and kind=='pin' then
        -- Deselecting a pin may cause Blizzard to restore an older quest. Do not start that quest automatically.
        -- A deliberate quest marker click is handled by observePins.
        clear()
    elseif questChanged and q and not selected then
        local ok,p=pcall(nativeQuestPoint,q)
        if ok and p then selectPoint(p,'quest'); selectedQuestID=q
        elseif kind=='pin' then clear() end
    elseif questChanged and not q and kind=='quest' and (not selectedQuestID or selectedQuestID==oldQuest) then clear() end
    if kind=='pin' and (not selected or not pinPoint()) then clear() end
end
-- Observe mouse focus only. Never hook or modify Blizzard's pin acquisition,
-- click handlers, scripts, or native tooltips.
local routeTip=CreateFrame('GameTooltip','SmartPathRouteTooltip',UIParent,'GameTooltipTemplate')
routeTip:Hide()
local hovered,hoverKey,lastDown=nil,nil,false
local pressedPin,pressedKind,pressedPoint,pressedQuest,pressedWasActive
local nextTipRefresh=0
local templates={WaypointLocationPinTemplate='pin',UserWaypointPinTemplate='pin',QuestPinTemplate='quest',QuestOfferPinTemplate='quest',QuestTurnInPinTemplate='quest',QuestiePinTemplate='quest',WorldQuestPinTemplate='quest',QuestPOIPinTemplate='quest',QuestObjectivePinTemplate='quest',QuestLogPinTemplate='quest',QuestBlobPinTemplate='quest',QuestStartPinTemplate='quest',QuestCompletePinTemplate='quest',QuestOfferPinTemplate='quest',AdventureMapQuestPinTemplate='quest'}
local function hideRouteTip()
    hovered=nil; hoverKey=nil; routeTip:Hide(); local p=backendPending.hover; backendPending.hover=nil; if p and p.cancel then p.cancel() end
end
local function focusPin()
    local obj
    if type(GetMouseFoci)=='function' then local foci=GetMouseFoci(); obj=foci and foci[1] end
    if not obj and type(GetMouseFocus)=='function' then obj=GetMouseFocus() end
    for i=1,10 do
        if not obj then break end
        local template=obj.pinTemplate; local k=templates[template]
        if not k and type(template)=='string' and string.find(string.lower(template),'quest',1,true) then k='quest' end
        if not k and (obj.questID or obj.GetQuestID) and obj.GetPosition then k='quest' end
        if k then return obj,k end
        obj=obj.GetParent and obj:GetParent() or nil
    end
end
local function observePins()
    local down=type(IsMouseButtonDown)=='function' and IsMouseButtonDown('LeftButton') or false
    local clicked=lastDown and not down; local pressed=down and not lastDown; lastDown=down
    local visible=WorldMapFrame and WorldMapFrame:IsShown()
    local pin,k
    if visible then pin,k=focusPin() end
    local p,qid
    if pin then if k=='pin' then p=pinPoint() else p,qid=questPoint(pin); if not p and qid then p=nativeQuestPoint(qid) end end end
    if pressed then
        pressedPin,pressedKind,pressedPoint,pressedQuest=pin,k,p,qid
        questClickInProgress=pin~=nil and k=='quest'
        pressedWasActive=questClickInProgress and kind=='quest' and target~=nil and p~=nil and
            ((qid and selectedQuestID==qid and targetKey(target)==targetKey(p)) or targetKey(target)==targetKey(p))
    end
    if clicked then
        if pressedPin and pressedPoint then
            if pressedKind=='quest' then
                lastNativePin=pinSelected() and true or false
                lastNativeQuest=trackedQuest()
                if pressedWasActive then
                    clear()
                else
                    selectPoint(pressedPoint,'quest'); selectedQuestID=pressedQuest
                end
            elseif pressedKind=='pin' then
                -- Native tracking is authoritative: clicking a pin can deselect it.
                lastNativePin=pinSelected() and true or false
                if lastNativePin then if kind~='pin' then selectPoint(pinPoint(),'pin') end elseif kind=='pin' then clear() end
            end
        end
        pressedPin,pressedKind,pressedPoint,pressedQuest,pressedWasActive=nil,nil,nil,nil,nil
        questClickInProgress=false
    end
    if not p or not IsShiftKeyDown() then hideRouteTip(); return end
    local key=string.format('%s:%s:%.6f:%.6f:%s',k,p.map,p.x,p.y,revision)
    if hovered==pin and hoverKey==key and routeTip:IsShown() and GetTime()<nextTipRefresh then return end
    hovered=pin; hoverKey=key; nextTipRefresh=GetTime()+.5
    local same=target and targetKey(target)==targetKey(p)
    local r,reason
    if same and (route or transportWait) then r=route; reason=routeReason else r,reason=plan(player(),p,same and 'active' or 'hover') end
    routeTip:SetOwner(pin,'ANCHOR_BOTTOMRIGHT')
    routeTip:ClearLines(); routeTip:AddLine('SmartPath',.3,1,.3)
    if r then
        for i,step in ipairs(r.steps) do routeTip:AddLine(i..'. '..step.label,1,1,1,true) end
        routeTip:AddLine('Estimated travel time: '..timefmt(r.eta),.3,1,.3)
        if r.remoteEstimate then routeTip:AddLine('Remote terrain estimated; recalculated after travel',1,.65,.2,true) end
        if r.unknownFlight then routeTip:AddLine('Flight unlocks unverified',1,.65,.2) end
    elseif reason=='calculating' or reason=='loading' then routeTip:AddLine('Calculating route...',1,1,1)
    else routeTip:AddLine('Route unavailable: '..tostring(reason or 'unknown'),1,.6,.2) end
    routeTip:Show()
end
-- Isolate optional hover functionality from navigation and the native map.
local hoverFailed=false
local hoverRetry=0
local function safeObserve()
    if GetTime()<hoverRetry then return end
    local ok,err=pcall(observePins)
    if not ok then hoverRetry=GetTime()+2; routeTip:Hide(); if not hoverFailed then hoverFailed=true; say('Map hover error: '..tostring(err)) end end
end
-- Map world-coordinate axes differ from map screen axes. Build a local north/east basis.
local basisCache={}
local function basis(p)
    local b=basisCache[p.map]; if b and b.c==p.c then return b end
    local center=point(p.map,{x=.5,y=.5}); local north=point(p.map,{x=.5,y=.4}); local east=point(p.map,{x=.6,y=.5})
    if not center or not north or not east or center.c~=p.c or north.c~=p.c or east.c~=p.c then return end
    local na,nb=north.a-center.a,north.b-center.b; local ea,eb=east.a-center.a,east.b-center.b
    local nl,el=math.sqrt(na*na+nb*nb),math.sqrt(ea*ea+eb*eb)
    if nl<.001 or el<.001 then return end
    b={c=p.c,na=na/nl,nb=nb/nl,ea=ea/el,eb=eb/el}; basisCache[p.map]=b; return b
end
direction=function(p,q,heading)
    local da,dbb=q.a-p.a,q.b-p.b; local b=basis(p)
    if b then
        local north=da*b.na+dbb*b.nb; local east=da*b.ea+dbb*b.eb
        return math.atan2(-east,north)-heading
    end
    -- Fallback reverses the original 0.1.1 bearing reported to point backwards.
    return math.atan2(dbb,da)-heading
end
local settings=CreateFrame('Frame','SmartPathSettings',UIParent,'BasicFrameTemplateWithInset'); settings:SetSize(360,350); settings:SetPoint('CENTER'); settings:Hide(); settings.TitleText:SetText('SmartPath settings');
settings:SetMovable(true); settings:SetClampedToScreen(true); settings:EnableMouse(true)
settings:RegisterForDrag('LeftButton')
local settingsDragging=false
local function stopSettingsDrag()
    if not settingsDragging then return end
    settings:StopMovingOrSizing(); settingsDragging=false
    if not db then return end
    local x,y=settings:GetCenter(); local px,py=UIParent:GetCenter()
    if type(x)=='number' and type(y)=='number' and type(px)=='number' and type(py)=='number' then
        db.settingsPosition={x=x-px,y=y-py}
    end
end
settings:SetScript('OnDragStart',function(self) self:StartMoving(); settingsDragging=true end)
settings:SetScript('OnDragStop',stopSettingsDrag)
settings:SetScript('OnHide',stopSettingsDrag)
local function restoreSettingsPosition()
    local pos=db.settingsPosition
    if type(pos)=='table' and type(pos.x)=='number' and type(pos.y)=='number' and math.abs(pos.x)<math.huge and math.abs(pos.y)<math.huge then
        settings:ClearAllPoints(); settings:SetPoint('CENTER',UIParent,'CENTER',pos.x,pos.y)
    end
end
local checks={}; for i,v in ipairs(methods) do local b=CreateFrame('CheckButton',nil,settings,'UICheckButtonTemplate'); b:SetPoint('TOPLEFT',18,-35-i*29); b.text:SetText(v[2]); b:SetScript('OnClick',function(self) db[v[1]]=self:GetChecked() and true or false; revision=revision+1; if target then route=plan(player(),target) end end); checks[i]=b end
local lock=CreateFrame('CheckButton',nil,settings,'UICheckButtonTemplate')
lock:SetPoint('TOPLEFT',18,-35-(#methods+1)*29); lock.text:SetText('Lock arrow position')
lock:SetScript('OnClick',function(self) db.arrowLocked=self:GetChecked() and true or false; applyArrowLock() end)
local travelTitle=settings:CreateFontString(nil,'OVERLAY','GameFontNormal')
local function refreshTravelSettings()
    for _,b in ipairs(travelChecks) do b:Hide() end
    local opts={}
    local class=select(2,UnitClass('player'))
    local engine=backend()
    opts[#opts+1]={'hearth','Hearthstone'}
    if class=='SHAMAN' then opts[#opts+1]={'astral','Astral Recall'} end
    for _,d in ipairs(engine.TeleportDefs or {}) do
        if d[3]==class and engine.KnownTravelSpell(d[1]) then opts[#opts+1]={tostring(d[1]),d[2]} end
        if d[3]==class and d[8] and engine.KnownTravelSpell(d[8]) then opts[#opts+1]={'portal'..d[8],'Portal: '..d[2]:gsub('^Teleport: ',''),true} end
    end
    travelTitle:ClearAllPoints(); travelTitle:SetPoint('TOPLEFT',20,-35-(#methods+2)*29); travelTitle:SetText('Personal transportation')
    db.personalTravel=db.personalTravel or {}
    for i,opt in ipairs(opts) do
        local b=travelChecks[i]
        if not b then b=CreateFrame('CheckButton',nil,settings,'UICheckButtonTemplate'); travelChecks[i]=b end
        b:ClearAllPoints(); b:SetPoint('TOPLEFT',18,-35-(#methods+2)*29-i*25)
        b.text:SetText(opt[2]); local key=opt[1]; local off=opt[3]
        b:SetChecked(off and db.personalTravel[key]==true or not off and db.personalTravel[key]~=false)
        b:SetScript('OnClick',function(self) db.personalTravel[key]=self:GetChecked() and true or false; revision=revision+1; if target then route=nil; route=plan(player(),target) end end)
        b:Show()
    end
    settings:SetHeight(375+#opts*25)
end
local help=settings:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall'); help:SetPoint('BOTTOMLEFT',20,20); help:SetWidth(320); help:SetJustifyH('LEFT'); help:SetText('Select every available travel method. Flight unlocks are learned when you open a flight master. /sp clear stops navigation.')
SLASH_SMARTPATH1='/sp'; SLASH_SMARTPATH2='/smartpath'; SlashCmdList.SMARTPATH=function(msg) if msg=='clear' then clear(); return end if msg=='status' then say(route and ('Estimated '..timefmt(route.eta)) or 'No route'); return end if msg=='home' then say(backend().HomeStatus(db)); return end for i,v in ipairs(methods) do checks[i]:SetChecked(db[v[1]]) end lock:SetChecked(db.arrowLocked and true or false); refreshTravelSettings(); settings:SetShown(not settings:IsShown()) end
f:RegisterEvent('ADDON_LOADED'); f:RegisterEvent('PLAYER_LOGIN'); f:RegisterEvent('USER_WAYPOINT_UPDATED'); f:RegisterEvent('SUPER_TRACKING_CHANGED'); f:RegisterEvent('TAXIMAP_OPENED'); f:RegisterEvent('UNIT_SPELLCAST_SUCCEEDED'); f:RegisterEvent('PLAYER_ENTERING_WORLD'); pcall(f.RegisterEvent,f,'HEARTHSTONE_BOUND')
f:SetScript('OnEvent',function(_,e,arg,...)
    if e=='ADDON_LOADED' and arg=='SmartPath' then
        SmartPathDB=SmartPathDB or {}; db=SmartPathDB
        db.engineTaxi=db.engineTaxi or {}
        restoreArrowPosition()
        restoreSettingsPosition()
        local build=GetBuildInfo and select(2,GetBuildInfo()) or 'unknown'
        if db.engineBuild~=build then db.flownTimes=nil; db.flightSamples=nil; db.anchors=nil; db.engineBuild=build end
    elseif e=='UNIT_SPELLCAST_SUCCEEDED' and db and arg=='player' then
        -- Event carries unit, cast GUID, spell ID. Captured below by vararg handler.
        local id=select(2,...)
        if backend().IsTravelSpell(id) then travelCast=id; travelStarted=GetTime(); travelOrigin=player(); travelLoading=false end
    elseif e=='HEARTHSTONE_BOUND' and db then
        db.travelHome=nil; revision=revision+1
        C_Timer.After(.2,function() if db then backend().RecordBind(db,player()); revision=revision+1; if target then route=nil; route=plan(player(),target) end end end)
    elseif e=='PLAYER_ENTERING_WORLD' and db then
        if travelCast then travelLoading=true end
        revision=revision+1
        if target then route=nil; transportWait=nil end
    elseif e=='PLAYER_LOGIN' and db then
        local ok,err=pcall(ns.StartObservers,db)
        if not ok then say('Transport observations unavailable: '..tostring(err)) end
        if ns.Timetable then ns.Timetable.OnChange(function() revision=revision+1 end) end
        say('Loaded. /sp opens settings.')
        syncSelection()
    elseif (e=='USER_WAYPOINT_UPDATED' or e=='SUPER_TRACKING_CHANGED') and db then
        syncSelection()
        if e=='USER_WAYPOINT_UPDATED' and kind=='pin' and pinSelected() then
            local p=pinPoint(); if p and (not target or target.map~=p.map or target.x~=p.x or target.y~=p.y) then selectPoint(p,'pin') end
        end
    elseif e=='TAXIMAP_OPENED' and db then
        local ok,updated,currentTaxi=pcall(backend().Scan,db)
        if ok and updated then
            lastTaxiDeparture=currentTaxi; lastTaxiPosition=player(); lastTaxiAt=GetTime()
            revision=revision+1; if target then route=plan(player(),target) end
        elseif not ok then say('Flight data unavailable: '..tostring(updated)) end
    end
end)
-- Navigation targets transportation departures or the final destination only.
-- Terrain probes remain in the planner for travel cost, never for arrow steering.
local function nextMilestone(steps, destination)
    for i,step in ipairs(steps) do
        if step.transport then return step.from,step,i end
    end
    return destination,nil,nil
end
-- Render the bearing every frame; expensive map and route queries are throttled separately.
local elapsed,refresh,onTaxi,pinRefresh,observeElapsed=0,0,false,0,0
f:SetScript('OnUpdate',function(_,dt)
    if not db then return end
    if animP and animQ and arrow:IsShown() then
        local heading=GetPlayerFacing()
        if heading then tex:SetRotation(direction(animP,animQ,heading)) end
    end
    elapsed=elapsed+dt; refresh=refresh+dt; pinRefresh=pinRefresh+dt
    observeElapsed=observeElapsed+dt
    if observeElapsed>=.5 then observeElapsed=0; ns.TickObservers() end
    if pinRefresh>=.05 then
        pinRefresh=0
        safeObserve()
    end
    if elapsed>=.10 then syncSelection() end
    if elapsed<.10 then return end
    elapsed=0
    local taxi=UnitOnTaxi('player')
    local current=(target or travelCast or onTaxi or landingUntil) and player()
    if taxi and not onTaxi then
        -- Save the departure before clearing route state; never guess an NPC ID
        -- from a zone name or ban a flight that the player never took.
        flightDeparture=nil; flightTarget=target and targetKey(target); flightOrigin=current
        if target and lastTaxiDeparture and lastTaxiPosition and lastTaxiAt and GetTime()-lastTaxiAt<120 and (not current or dist(current,lastTaxiPosition)<250) then
            flightDeparture=lastTaxiDeparture; flightOrigin=lastTaxiPosition
        end
        if target and route and not flightDeparture then
            for _,step in ipairs(route.steps) do
                if step.transport then
                    if step.transport=='Fly' and step.departureTaxi and current and dist(current,step.from)<200 then
                        flightDeparture=step.departureTaxi; flightOrigin=step.from
                    end
                    break
                end
            end
        end
        lastTaxiDeparture=nil; lastTaxiPosition=nil; lastTaxiAt=nil
        local pending=backendPending.active; backendPending.active=nil
        if pending and pending.cancel then pcall(pending.cancel) end
        backendCache.active=nil; revision=revision+1; route=nil; animP=nil; animQ=nil
        landingUntil=nil; landingPoint=nil; landingStable=nil
    elseif not taxi and onTaxi then
        -- UnitOnTaxi can clear before the client publishes the landing position.
        landingUntil=GetTime()+1.5; landingPoint=nil; landingStable=nil
        revision=revision+1; route=nil; animP=nil; animQ=nil
    end
    onTaxi=taxi
    if landingUntil then
        if current then
            if not landingPoint or current.map~=landingPoint.map or dist(current,landingPoint)>30 then
                landingPoint=current; landingStable=GetTime()
            end
        end
        if GetTime()<landingUntil or not landingStable or GetTime()-landingStable<.5 or not current then
            arrow:Hide(); return
        end
        landingUntil=nil; landingPoint=nil; landingStable=nil
        if target and flightTarget==targetKey(target) and flightDeparture and flightOrigin and dist(current,flightOrigin)>200 then
            departedTaxi[flightDeparture]=true
        end
        flightDeparture=nil; flightOrigin=nil; flightTarget=nil
        -- Hover results were calculated without journey history.
        local pending=backendPending.hover; backendPending.hover=nil
        if pending and pending.cancel then pcall(pending.cancel) end
        backendCache.active=nil; backendCache.hover=nil; revision=revision+1
        refresh=3
    end
    if travelCast and current then
        local moved=travelOrigin and (current.c~=travelOrigin.c or dist(current,travelOrigin)>300)
        if travelLoading and (moved or travelCast==8690 or travelCast==556) and GetTime()-travelStarted<60 then
            backend().RecordArrival(db,travelCast,current); travelCast=nil; revision=revision+1; transportWait=nil; route=nil
        elseif GetTime()-travelStarted>60 then travelCast=nil end
    end
    if not target then return end
    if kind=='pin' and (not C_Map.GetUserWaypoint() or not pinSelected()) then clear(); return end
    local p=current
    if not p then animP=nil; animQ=nil; arrow:Hide(); return end
    if dist(p,target)<=ARRIVAL_RADIUS then clear(); return end
    if taxi then arrow:Hide(); return end
    if transportWait then
        local step=transportWait
        local nearArrival=dist(p,step.point)<45
        local stillNear=dist(p,step.from)<120
        local ride=ns.CurrentRide and ns.CurrentRide()
        local speed=GetUnitSpeed and GetUnitSpeed('player') or 0
        if ride and step.routeID==ride then step.boarded=true end
        local now=GetTime()
        if not step.lastSample then step.lastSample=p; step.sampleAt=now
        elseif now-step.sampleAt>=.5 then
            local delta=dist(p,step.lastSample); local velocity=delta/(now-step.sampleAt)
            local data=step.routeID and ns.Routes[step.routeID]
            if data and delta<math.huge and velocity>16 and #ns.Model.Phases(data,p.c,p.a,p.b)>0 then step.boarded=true end
            step.lastSample=p; step.sampleAt=now
        end
        if p.c~=step.from.c or (not stillNear and (not canaccessvalue or canaccessvalue(speed)) and type(speed)=='number' and speed>16) then step.boarded=true end
        if nearArrival and (step.boarded or dist(step.from,step.point)>75) then
            transportWait=nil; revision=revision+1; route=nil; refresh=3
        elseif not stillNear and not step.boarded then
            transportWait=nil; revision=revision+1; route=nil; refresh=3
        else
            animP=nil; animQ=nil; tex:SetAlpha(1); label:SetText(step.label); distance:SetText(step.boarded and 'In transit' or 'Board transport'); arrow:Show(); return
        end
    end
    if refresh>2 then
        refresh=0
        local sig=backend().TravelSignature(db,p)
        if travelSignature~=sig then travelSignature=sig; revision=revision+1 end
        local first=route and route.steps[1]
        if not first or routeRevision~=revision or (route.remoteEstimate and route.originMap~=p.map) then
            if route and route.remoteEstimate and route.originMap~=p.map then backendCache.active=nil; route=nil end
            local r,why=plan(p,target); if r or why~='calculating' then route=r; routeRevision=revision end; routeReason=why
        end
    end
    if not route or not route.steps[1] then
        if routeReason=='calculating' or routeReason=='loading' then showPending(p)
        else
            animP=nil; animQ=nil; tex:SetAlpha(.45); tex:SetRotation(0)
            label:SetText('Route unavailable'); distance:SetText(tostring(routeReason or 'No route')); arrow:Show()
        end
        return
    end
    tex:SetAlpha(1)
    local q,transport,index=nextMilestone(route.steps,target)
    if transport and transport.transport=='Teleport' then
        -- Personal teleport has no departure waypoint: it is a manual action from here.
        if dist(p,transport.point)<100 or (transport.from and (p.c~=transport.from.c or dist(p,transport.from)>500)) then
            revision=revision+1; route=nil; refresh=3; showPending(p); return
        end
        animP=nil; animQ=nil; tex:SetRotation(0); tex:SetAlpha(.65)
        label:SetText(transport.label); distance:SetText('Cast manually'); arrow:Show(); return
    end
    local d=dist(p,q)
    if d==math.huge then animP=nil; animQ=nil; arrow:Hide(); return end
    if transport and d<35 then
        if transport.transport~='Fly' then transportWait=transport end
        -- Hold the departure bearing until boarding, avoiding an old terrain bearing.
        animP=p; animQ=q
        local heading=GetPlayerFacing()
        if heading and d>.1 then tex:SetRotation(direction(p,q,heading)) end
        if d<=.1 then animP=nil; animQ=nil end
        label:SetText(transport.label); distance:SetText(transport.transport=='Fly' and 'Speak to flight master' or 'Board transport'); arrow:Show(); return
    end
    animP=p; animQ=q
    local heading=GetPlayerFacing()
    if not heading then arrow:Hide(); return end
    local instruction
    if transport then
        local departure=q.name or 'transport'
        if transport.transport=='Fly' then
            if departure:find('Stormwind',1,true) then departure='Stormwind' end
            instruction='Go to '..departure..' Flight Path'
        else
            instruction='Go to '..departure..' ('..transport.transport..')'
        end
    else
        instruction='Run to '..(target.name or 'destination')
        local last=route.steps[#route.steps]
        if last and not last.transport and last.label then instruction=last.label end
    end
    tex:SetRotation(direction(p,q,heading)); label:SetText(instruction); distance:SetText(transport and ('Next stop: '..math.floor(d)..' yd') or destinationDistance(p,q)); arrow:Show()

end)
