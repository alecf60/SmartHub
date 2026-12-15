-- Local, opt-in farm sessions. No combat-log access or gameplay automation.
local f=CreateFrame('Frame')
local active=nil
local seen={}
local function safe(fn,...)
 if type(fn)~='function' then return nil end
 local ok,a,b,c=pcall(fn,...);if ok then return a,b,c end
end
local function store()
 if type(SmartFarmSaleDB)~='table' then return end
 local owner=safe(UnitGUID,'player')
 if type(owner)~='string' then return end
 local d=SmartFarmSaleDB
 d.personalFarmV2=d.personalFarmV2 or {}
 d.personalFarmV2[owner]=d.personalFarmV2[owner] or {}
 return d.personalFarmV2[owner]
end
local function map() return safe(C_Map and C_Map.GetBestMapForUnit,'player') end
local function npc(guid)
 if type(guid)~='string' then return end
 return tonumber(guid:match('^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-'))
end
local function report(s) print('SmartFarm: '..s) end
local function changed()
 if SmartFarmUpdateTrackingButton then SmartFarmUpdateTrackingButton() end
end
local function group()
 return (IsInGroup and IsInGroup()) or (IsInRaid and IsInRaid())
end
function SmartFarmTrackingActive() return active~=nil end
function SmartFarmTrackingStatus()
 if not active then return 'Tracking off' end
 return string.format('Tracking: %d corpses | %dm',active.total,math.floor((GetTime()-active.start)/60))
end
local function stop(quiet)
 if not active then return end
 local a=active;active=nil
 local duration=GetTime()-a.start
 local id,best=nil,0
 for k,v in pairs(a.counts) do if v>best then id,best=k,v end end
 local db=store()
 -- Do not extrapolate mixed farms, short runs, or group sessions.
 if db and duration>=300 and best>=20 and best>=a.total*.8 and not a.invalid then
  local key=tostring(a.zone)..':'..tostring(id)
  local v=db[key] or {seconds=0,corpses=0,sessions=0}
  v.seconds=v.seconds+duration;v.corpses=v.corpses+best;v.sessions=v.sessions+1;db[key]=v
  if not quiet then report(string.format('Saved %d corpses in %.1f min (%.0f/hr). Rankings updated.',best,duration/60,best*3600/duration)) end
 else
  if not quiet then report('Session not used: need 5+ minutes, 20+ corpses, mostly one mob type, solo in one zone.') end
 end
 changed()
 if not quiet and SmartFarmRefreshRanks then SmartFarmRefreshRanks() end
end
function SmartFarmToggleTracking()
 if active then stop(false);return end
 if not store() or not map() then report('Player location unavailable.');return end
 if group() then report('Solo farming only.');return end
 if not f:IsEventRegistered('LOOT_OPENED') then report('Loot events unavailable on this client.');return end
 active={zone=map(),start=GetTime(),counts={},total=0};seen={}
 report('Tracking started. Click Stop Tracking when finished.');changed()
end
local function onLoot()
 if not active or active.invalid then return end
 if group() or map()~=active.zone then active.invalid=true;return end
 local count=safe(GetNumLootItems)
 if type(count)~='number' or count<1 or count>100 then return end
 local guid
 for slot=1,count do
  local g,q,other=safe(GetLootSourceInfo,slot)
  if type(g)~='string' or other~=nil or not npc(g) or (guid and guid~=g) then return end
  guid=g
 end
 local id=npc(guid)
 if not id or seen[guid] then return end
 -- Deduplicate the corpse even when it is opened again or skinned.
 seen[guid]=true
 active.counts[id]=(active.counts[id] or 0)+1
 active.total=active.total+1
 changed()
end
function SmartFarmObservedRate(row)
 local db=store();if not db or not row.npc_id then return end
 local v=db[tostring(row.map_id)..':'..tostring(row.npc_id)]
 if not v or v.seconds<600 or v.corpses<40 then return end
 return math.min(360,v.corpses*3600/v.seconds)
end
function SmartFarmObservationCommand(msg)
 if msg=='start' or msg=='on' then if not active then SmartFarmToggleTracking() end
 elseif msg=='stop' or msg=='off' then if active then SmartFarmToggleTracking() end
 elseif msg=='reset' then report('Saved history retained. Use the tracking button.')
 else report(SmartFarmTrackingStatus()..'. Use the Start/Stop Tracking button.') end
end
f:SetScript('OnEvent',function(_,event)
 if event=='LOOT_OPENED' then pcall(onLoot)
 elseif event=='PLAYER_LOGOUT' then stop(true)
 elseif event=='ZONE_CHANGED_NEW_AREA' or event=='GROUP_ROSTER_UPDATE' then
  if active and (group() or map()~=active.zone) then active.invalid=true end
 end
end)
for _,e in ipairs({'LOOT_OPENED','PLAYER_LOGOUT','ZONE_CHANGED_NEW_AREA','GROUP_ROSTER_UPDATE'}) do pcall(f.RegisterEvent,f,e) end
