-- Passive local observations only. Never reads combat logs or initiates gameplay.
local f=CreateFrame('Frame')
local active=nil
local seen={}
local function safe(fn,...)
 if type(fn)~='function' then return nil end
 local ok,a,b,c,d,e=pcall(fn,...)
 if ok then return a,b,c,d,e end
end
local function store()
 if type(SmartFarmSaleDB)~='table' then return nil end
 local d=SmartFarmSaleDB
 d.observations=type(d.observations)=='table' and d.observations or {}
 return d.observations
end
local function npc(guid)
 if type(guid)~='string' then return nil end
 return tonumber(guid:match('^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-'))
end
local function report(msg) print('SmartFarm: '..msg) end
local function map() return safe(C_Map and C_Map.GetBestMapForUnit,'player') end
local function record(id,zone,items)
 local db=store();if not db or not id or not zone then return end
 local key=tostring(zone)..':'..tostring(id)
 local v=db[key] or {samples=0,items={},elapsed=0,intervals=0}
 db[key]=v;v.samples=v.samples+1
 for item,qty in pairs(items) do
  local k=tostring(item);local l=v.items[k] or {hits=0,units=0};v.items[k]=l
  l.hits=l.hits+1;l.units=l.units+qty
 end
end
local function onLoot()
 -- Count only one unambiguous creature source per loot window. Skip auto-loot
 -- windows with no inspectable slots, mixed sources and unknown source IDs.
 if not SmartFarmSaleDB or SmartFarmSaleDB.trackLoot==false then return end
 local count=safe(GetNumLootItems)
 if type(count)~='number' or count<1 or count>100 then return end
 local guid,items=nil,{}
 for slot=1,count do
  local g,q,other=safe(GetLootSourceInfo,slot)
  if type(g)~='string' or other~=nil or not npc(g) or (guid and guid~=g) then return end
  guid=g
  local link=safe(GetLootSlotLink,slot)
  if type(link)=='string' then
   local id=tonumber(link:match('item:(%d+)'))
   if id and type(q)=='number' and q>0 then items[id]=(items[id] or 0)+q end
  end
 end
 local id=npc(guid);local zone=map()
 if not id or not zone or seen[guid] then return end
 -- A later skinning window can share the corpse GUID. Do not count it as a kill.
 seen[guid]=true
 local n=0;for _ in pairs(seen) do n=n+1 end
 if n>5000 then seen={};seen[guid]=true end
 record(id,zone,items)
 if active and active.zone==zone and active.npc==id then
  active.samples=active.samples+1
  for k,q in pairs(items) do active.items[k]=(active.items[k] or 0)+q end
 end
end
function SmartFarmObservedRate(row)
 local db=store();if not db or not row.npc_id then return nil end
 local v=db[tostring(row.map_id)..':'..tostring(row.npc_id)]
 if not v or (v.intervals or 0)<2 or (v.elapsed or 0)<600 then return nil end
 return math.min(360,(v.sessionSamples or 0)*3600/v.elapsed)
end
function SmartFarmObservationCommand(msg)
 local db=store();if not db then return end
 if msg=='off' then SmartFarmSaleDB.trackLoot=false;active=nil;report('Tracking disabled.')
 elseif msg=='on' then SmartFarmSaleDB.trackLoot=true;report('Passive loot tracking enabled.')
 elseif msg=='start' then
  local id=npc(safe(UnitGUID,'target'));local zone=map()
  if not id or not zone then report('Target the creature you intend to farm first.');return end
  if SmartFarmSaleDB.trackLoot==false then report('Enable tracking first with /sf track on.');return end
  active={npc=id,zone=zone,start=GetTime(),samples=0,items={}};report('Farm session started. Use /sf track stop when finished.')
 elseif msg=='stop' then
  if not active then report('No session running.');return end
  local a=active;active=nil;local duration=GetTime()-a.start
  if duration<300 or a.samples<10 then report('Session too short; need 5 minutes and 10 observed corpses.');return end
  local key=tostring(a.zone)..':'..tostring(a.npc);local v=db[key]
  if v then v.elapsed=(v.elapsed or 0)+duration;v.intervals=(v.intervals or 0)+1;v.sessionSamples=(v.sessionSamples or 0)+a.samples end
  report(string.format('%d observed corpses in %.1f minutes (%.0f/hr). Not a verified kill count.',a.samples,duration/60,a.samples*3600/duration))
  if SmartFarmRefreshRanks then SmartFarmRefreshRanks() end
 elseif msg=='reset' then SmartFarmSaleDB.observations={};active=nil;report('Local observations cleared.')
 else
  local n,s=0,0;for _,v in pairs(db) do n=n+1;s=s+(v.samples or 0) end
  report(string.format('%d creature/zone records, %d observed corpses. /sf track on|off|start|stop|reset',n,s))
 end
end
f:SetScript('OnEvent',function(_,event) if event=='LOOT_OPENED' then pcall(onLoot) elseif event=='PLAYER_ENTERING_WORLD' then active=nil;seen={} end end)
pcall(f.RegisterEvent,f,'LOOT_OPENED')
pcall(f.RegisterEvent,f,'PLAYER_ENTERING_WORLD')
