local _,SF=...
local f=CreateFrame('Frame')
local active
local function report(s) print('SmartFarmGold: '..s) end
local function update() if SF.refresh then SF.refresh() end end
local function location()
 local map=SF.safe(C_Map and C_Map.GetBestMapForUnit,'player')
 local p=map and SF.safe(C_Map.GetPlayerMapPosition,map,'player')
 if not map then map=0 end
 if not p or not SF.num(p.x) or not SF.num(p.y) then return map,nil,nil,SF.safe(GetRealZoneText) or 'Unknown zone' end
 local info=SF.safe(C_Map.GetMapInfo,map)
 return map,p.x,p.y,info and info.name or ('Map '..map)
end
local function group() return SF.safe(IsInGroup) or SF.safe(IsInRaid) end
local function checkpoint()
 if not active or not SF.db then return end
 active.elapsed=active.elapsed or 0
 SF.db.draft=active
end
function SF.elapsed()
 if not active then return 0 end
 return (active.elapsed or 0)+(active.runningSince and math.max(0,GetTime()-active.runningSince) or 0)
end
-- Casual loot meter has its own persisted accumulator and timer. It never
-- creates a farm record, collects mob/location data, or gates AH scanning.
function SF.casual() return SF.db and SF.db.casual or nil end
function SF.casualElapsed()
 local c=SF.casual()
 if not c then return 0 end
 return (c.elapsed or 0)+(c.runningSince and math.max(0,GetTime()-c.runningSince) or 0)
end
local function pauseCasual(c)
 if not c or not c.runningSince then return end
 c.elapsed=SF.casualElapsed();c.runningSince=nil
end
local function suspendCasual()
 local c=SF.casual()
 if c and c.runningSince then pauseCasual(c);c.resumeAfterFarm=true end
end
local function resumeCasualAfterFarm()
 local c=SF.casual()
 if c and c.resumeAfterFarm then c.resumeAfterFarm=nil;c.runningSince=GetTime() end
end
function SF.casualToggle()
 if not SF.db or active then return end
 local c=SF.casual()
 if not c then
  c={elapsed=0,coin=0,items={},valueRevision=0};SF.db.casual=c
 end
 if c.runningSince then pauseCasual(c)
 else c.runningSince=GetTime();c.resumeAfterFarm=nil;c.resumeOnLogin=nil end
 update()
end
function SF.casualReset()
 if not SF.db or active then return end
 local c=SF.casual();if not c then return end
 local running=c.runningSince~=nil
 SF.db.casual={elapsed=0,coin=0,items={},valueRevision=0,runningSince=running and GetTime() or nil}
 SF.invalidateLiveValues();update()
end
local casualRestored=false
local function restoreCasual()
 if casualRestored then return end;casualRestored=true
 local c=SF.casual();if not c then return end
 local wasRunning=c.resumeOnLogin or c.runningSince~=nil
 c.runningSince=nil;c.resumeOnLogin=nil
 c.items=c.items or {};c.coin=c.coin or 0;c.valueRevision=c.valueRevision or 0;c.elapsed=c.elapsed or 0
 if SF.db.draft then
  if wasRunning then c.resumeAfterFarm=true end
 elseif wasRunning or c.resumeAfterFarm then
  c.resumeAfterFarm=nil;c.runningSince=GetTime()
 end
end
local function context()
 -- Group and instance recording are supported.
end
local function reconcile()
 if not active then return end
 local reason=context()
 if reason then
  if active.runningSince then
   active.elapsed=SF.elapsed();active.runningSince=nil;active.interrupted=true
   report('Paused ('..reason..'). Recorded data retained.')
  end
  active.paused=reason
 else
  if not active.runningSince then
   active.runningSince=GetTime()
   if active.paused then report('Tracking resumed.') end
  end
  active.paused=nil
 end
 checkpoint()
end
function SF.restoreDraft()
 if active or not SF.db then return end
 restoreCasual()
 if type(SF.db.draft)~='table' then return end
 active=SF.db.draft;active.runningSince=nil;active.seen=active.seen or {};active.names=active.names or {};active.valueRevision=active.valueRevision or 0
 active.interrupted=true;active.paused='previous session'
 reconcile();report('Previous recording restored. Stop Tracking to save it.')
end
local function recordName(guid,id)
 for _,unit in ipairs({'target','mouseover','focus','pettarget'}) do
  local g=SF.safe(UnitGUID,unit)
  if SF.str(g) and g==guid then local n=SF.safe(UnitName,unit);if SF.str(n) then return n end end
 end
 return active.names[id]
end
local function cacheTarget(unit)
 if not active then return end
 local g=SF.safe(UnitGUID,unit);local id=SF.npc(g);local name=SF.safe(UnitName,unit)
 if id and SF.str(name) then active.names[tostring(id)]=name end
end
local function kill(attacker,target)
 if not active then return end
 local player=SF.safe(UnitGUID,'player');local pet=SF.safe(UnitGUID,'pet')
 if not SF.str(attacker) or not SF.str(target) then active.hidden=true;return end
 if attacker~=player and attacker~=pet then
  if not group() then return end
  local member=false
  for i=1,40 do for _,prefix in ipairs({'raid','raidpet','party','partypet'}) do if SF.safe(UnitGUID,prefix..i)==attacker then member=true;break end end;if member then break end end
  if not member then return end
 end
 local id=SF.npc(target)
 if not id then active.hidden=true;return end
 if active.seen[target] then return end
 active.seen[target]=true;active.kills=active.kills+1;id=tostring(id)
 local v=active.mobs[id] or {count=0,name=recordName(target,id)}
 v.count=v.count+1;active.mobs[id]=v
end
-- Capture only items actually received, not every item offered by the corpse.
-- GlobalStrings are localized; the format parser supports positional placeholders.
local function pattern(fmt)
 if not SF.str(fmt) then return end
 local out,slots={},{};local i=1;local seq=0
 while i<=#fmt do
  local tail=fmt:sub(i);local pos,kind,rest=tail:match('^%%(%d+)%$([sd])(.*)$')
  local used
  if pos then used=#tail-#rest else kind=tail:match('^%%([sd])');if kind then seq=seq+1;pos=seq;used=2 end end
  if used then out[#out+1]=kind=='d' and '(%d+)' or '(.-)';slots[#slots+1]=tonumber(pos);i=i+used
  else local c=fmt:sub(i,i);out[#out+1]=c:gsub('([%^%$%(%)%%%.%[%]%*%+%-%?])','%%%1');i=i+1 end
 end
 return '^'..table.concat(out)..'$',slots
end
local function parse(fmt,msg)
 local p,slots=pattern(fmt);if not p then return end
 local captures={msg:match(p)};if #captures==0 then return end
 local values={};for i,v in ipairs(captures) do values[slots[i]]=v end
 return values[1],tonumber(values[2]) or 1
end
local function loot(session,msg)
 if not session then return end
 if not SF.str(msg) then session.lootUnparsed=true;return end
 local link,qty=parse(LOOT_ITEM_SELF_MULTIPLE,msg)
 if not link then link,qty=parse(LOOT_ITEM_SELF,msg) end
 if not link then return end
 local id=link:match('item:(%d+)');if not id or not SF.num(qty) or qty<1 then return end
 session.items[id]=(session.items[id] or 0)+qty
 session.valueRevision=(session.valueRevision or 0)+1
end
local function money(session,msg)
 if not session then return end
 if not SF.str(msg) then session.moneyUnparsed=true;return end
 local value=parse(YOU_LOOT_MONEY,msg)
 if not value then value=parse(LOOT_MONEY_SPLIT,msg) end
 if not value then return end
 -- Coin icons carry denominations; English long/short forms are fallback.
 local total=0
 for qty,denom in value:gmatch('(%d+)%s*|T[^|]-[Mm]oney%-([Gg][Oo][Ll][Dd])[^|]*|t') do total=total+tonumber(qty)*10000 end
 for qty in value:gmatch('(%d+)%s*|T[^|]-[Mm]oney%-[Ss]ilver[^|]*|t') do total=total+tonumber(qty)*100 end
 for qty in value:gmatch('(%d+)%s*|T[^|]-[Mm]oney%-[Cc]opper[^|]*|t') do total=total+tonumber(qty) end
 if total==0 then
  local lower=value:lower()
  local g=tonumber(lower:match('(%d+)%s*g')) or 0
  local s=tonumber(lower:match('(%d+)%s*s')) or 0
  local c=tonumber(lower:match('(%d+)%s*c')) or 0
  total=g*10000+s*100+c
 end
 if total>0 then session.coin=session.coin+total else session.moneyUnparsed=true end
end
function SF.active() return active end
function SF.toggle()
 if active then
  reconcile()
  local elapsed=SF.elapsed()
  local a=active;active=nil;SF.db.draft=nil
  -- Keep the final meter reading even for a short unsaved farm; archive rules are unchanged.
  SF.db.lastLive=SF.liveStats(a,elapsed,SF.market())
  -- Retain only the last run's raw valuation inputs; later scans can reprice
  -- the stopped meter without changing actual coin, quantities or elapsed time.
  SF.db.lastLiveSession={coin=a.coin,items=a.items,elapsed=elapsed,valueRevision=0,moneyUnparsed=a.moneyUnparsed,lootUnparsed=a.lootUnparsed}
  SF.invalidateLiveValues()
  if elapsed<SF.minimumSeconds(SF.db) and (SF.db.minimumFarmMinutes~=nil or not a.interrupted) then report('Discarded: session under '..SF.minimumMinutes(SF.db)..' minutes.')
  else
   local farm=SF.finish(a,elapsed,SF.db)
   if farm then report('Farm saved. '..a.kills..' observed kills in '..math.floor(elapsed/60)..' min.'..(a.hidden and ' Some kill events were hidden.' or '')..(a.moneyUnparsed and ' Some coin messages unreadable.' or '')) else report('No recorded farming activity; discarded.') end
  end
  resumeCasualAfterFarm();update();return
 end
 if SF.scanning and SF.scanning() then report('Finish the auction scan first.');return end
 if not SF.db then return end
 local map,x,y,zone=location();if not map then report('Current map coordinates unavailable.');return end

 suspendCasual()
 active={map=map,x=x,y=y,zone=zone,start=GetTime(),elapsed=0,runningSince=GetTime(),kills=0,coin=0,items={},valueRevision=0,mobs={},seen={},names={}};checkpoint()
 cacheTarget('target');report(SF.minimumMinutes(SF.db)>0 and ('Tracking started. Stop after at least '..SF.minimumMinutes(SF.db)..' minutes.') or 'Tracking started.');update()
end
f:SetScript('OnEvent',function(_,event,...)
 if event=='PLAYER_LOGOUT' then
  if active then active.elapsed=SF.elapsed();active.runningSince=nil;checkpoint() end
  local c=SF.casual()
  if c and c.runningSince then pauseCasual(c);c.resumeOnLogin=true end
  return
 end
 if active then
  reconcile()
  if active.paused then return end
  if event=='PARTY_KILL' then kill(...)
  elseif event=='CHAT_MSG_LOOT' then loot(active,...)
  elseif event=='CHAT_MSG_MONEY' then money(active,...)
  elseif event=='PLAYER_TARGET_CHANGED' then cacheTarget('target')
  elseif event=='UPDATE_MOUSEOVER_UNIT' then cacheTarget('mouseover') end
 else
  local c=SF.casual()
  if not c or not c.runningSince then return end
  if event=='CHAT_MSG_LOOT' then loot(c,...)
  elseif event=='CHAT_MSG_MONEY' then money(c,...) end
 end
end)
for _,e in ipairs({'PARTY_KILL','CHAT_MSG_LOOT','CHAT_MSG_MONEY','PLAYER_TARGET_CHANGED','UPDATE_MOUSEOVER_UNIT','ZONE_CHANGED_NEW_AREA','GROUP_ROSTER_UPDATE','PLAYER_LOGOUT'}) do pcall(f.RegisterEvent,f,e) end

local tick=0
f:SetScript('OnUpdate',function(_,dt)
 if not active then return end
 tick=tick+dt;if tick>=1 then tick=0;reconcile()
  if not active.paused then
   if C_NamePlate and C_NamePlate.GetNamePlates then for _,plate in ipairs(SF.safe(C_NamePlate.GetNamePlates) or {}) do if plate.namePlateUnitToken then cacheTarget(plate.namePlateUnitToken) end end end
   if SF.safe(IsInRaid) then for i=1,40 do cacheTarget('raid'..i..'target') end
   elseif group() then for i=1,4 do cacheTarget('party'..i..'target') end end
  end
 end
end)
