local _,S=...
local f=CreateFrame('Frame')
local active,cache,pending,unmatched,seen=nil,{},{},{},{}
local function report(msg) print('SmartFarmExp: '..msg) end
local function redraw() if S.refresh then S.refresh() end end
local function context()
 if S.safe(IsInRaid) then return 'raid' end
 if S.safe(IsInGroup) then return 'group' end
 return 'solo'
end
function S.context()
 local c=context()
 if S.safe(IsInInstance) then return 'instance-'..c end
 return c
end
local function location()
 local map=S.safe(C_Map and C_Map.GetBestMapForUnit,'player') or 0
 local p=map>0 and S.safe(C_Map.GetPlayerMapPosition,map,'player')
 local info=map>0 and S.safe(C_Map.GetMapInfo,map)
 local zone=S.safe(GetRealZoneText) or (info and info.name) or 'Unknown zone'
 local sub=S.safe(GetSubZoneText)
 if S.str(sub) and sub~='' and sub~=zone then zone=zone..' / '..sub end
 if p and S.num(p.x) and S.num(p.y) then return map,p.x,p.y,zone end
 return map,nil,nil,zone
end
local function stamp(k)
 k.map,k.x,k.y,k.zone=location();k.playerLevel=S.safe(UnitLevel,'player') or 1;k.context=context();k.mode=S.context();k.at=GetTime()
 return k
end
local function capture(unit)
 local g=S.safe(UnitGUID,unit);local n=S.safe(UnitName,unit);local l=S.safe(UnitLevel,unit)
 if not S.str(g) or not g:match('^Creature%-') or not S.str(n) then return end
 cache[g]={name=n,level=S.num(l) and l>0 and l or nil,id=g:match('^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-'),at=GetTime()}
end
local function targets()
 for _,u in ipairs({'target','mouseover','focus','pettarget'}) do capture(u) end
 if C_NamePlate and C_NamePlate.GetNamePlates then
  for _,p in ipairs(S.safe(C_NamePlate.GetNamePlates) or {}) do if p.namePlateUnitToken then capture(p.namePlateUnitToken) end end
 end
 if context()=='raid' then for i=1,40 do capture('raid'..i..'target') end elseif context()=='group' then for i=1,4 do capture('party'..i..'target') end end
end
local function byName(name)
 local found
 for _,v in pairs(cache) do
  if v.name==name and GetTime()-v.at<30 then
   if found and (found.level~=v.level or found.id~=v.id) then return {name=name} end
   found=v
  end
 end
 return found or {name=name}
end
local function make(g)
 local v=cache[g] or {};return stamp({name=v.name,level=v.level,id=v.id or g:match('^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-')})
end
local function eligible(g)
 if g==S.safe(UnitGUID,'player') or g==S.safe(UnitGUID,'pet') then return true end
 if context()=='solo' then return false end
 for i=1,40 do
  if g==S.safe(UnitGUID,'raid'..i) or g==S.safe(UnitGUID,'raidpet'..i) or (i<=4 and (g==S.safe(UnitGUID,'party'..i) or g==S.safe(UnitGUID,'partypet'..i))) then return true end
 end
 return false
end
function S.elapsed() return active and ((active.seconds or 0)+(active.since and math.max(0,GetTime()-active.since) or 0)) or 0 end
function S.active() return active end
local function record(k,msg)
 if not active then return end
 if msg then
  k.name=k.name or msg.name
  if not k.level and msg.k then k.level=msg.k.level;k.id=k.id or msg.k.id end
  -- The death observation retains the player level at kill time.
  S.record(active,k,msg.xp,msg.bonus,true)
 else S.record(active,k,0,0,k.level~=nil and k.level<=S.gray(k.playerLevel)) end
end
local function flush(force)
 local now=GetTime()
 for i=#unmatched,1,-1 do local m=unmatched[i];if force or now-m.at>=1 then record(m.k,m);table.remove(unmatched,i) end end
 for i=#pending,1,-1 do local k=pending[i];if force or now-k.at>=1 then record(k);table.remove(pending,i) end end
end
local function popMatch(list,name,allowUnknown)
 for i,v in ipairs(list) do if v.name==name and name then return table.remove(list,i) end end
 if allowUnknown then
  local idx
  for i,v in ipairs(list) do if not v.name and not idx then idx=i end end
  if idx then return table.remove(list,idx) end
 end
end
-- Parse localized global formats, including positional argument specifiers.
local function parse(fmt,msg)
 if not S.str(fmt) then return end
 local out,slots={},{};local i,seq=1,0
 while i<=#fmt do
  local tail=fmt:sub(i);local pos,kind,rest=tail:match('^%%(%d+)%$([sd])(.*)$')
  local used
  if pos then used=#tail-#rest else kind=tail:match('^%%([sd])');if kind then seq=seq+1;pos=seq;used=2 end end
  if used then out[#out+1]=kind=='d' and '(%d+)' or '(.-)';slots[#slots+1]=tonumber(pos);i=i+used
  else local c=fmt:sub(i,i);out[#out+1]=c:gsub('([%^%$%(%)%%%.%[%]%*%+%-%?])','%%%1');i=i+1 end
 end
 local val={msg:match('^'..table.concat(out)..'$')};if #val==0 then return end
 local result={};for j,v in ipairs(val) do result[slots[j]]=v end
 return result[1],tonumber(result[2]),result[3]
end
function S.parseXP(msg)
 if not S.str(msg) then return end
 for _,key in ipairs({'COMBATLOG_XPGAIN_EXHAUSTION1_GROUP','COMBATLOG_XPGAIN_EXHAUSTION1_RAID','COMBATLOG_XPGAIN_EXHAUSTION1','COMBATLOG_XPGAIN_FIRSTPERSON_GROUP','COMBATLOG_XPGAIN_FIRSTPERSON_RAID','COMBATLOG_XPGAIN_FIRSTPERSON'}) do
  local name,xp,extra=parse(_G[key],msg)
  if name and xp then return name,xp,key:find('EXHAUSTION') and tonumber(tostring(extra):match('%d+')) or 0 end
 end
 local n,x,tail=msg:match('^(.+) dies, you gain (%d+) experience%.?(.*)$')
 if n then return n,tonumber(x),tonumber(tail:match('%+?(%d+)%s*exp%s')) or 0 end
end
local function xpEvent(msg)
 local name,xp,bonus=S.parseXP(msg)
 if not name then return end -- quest, exploration and other non-kill XP are excluded
 local k=popMatch(pending,name,true)
 local v=byName(name)
 local m={name=name,xp=xp,bonus=bonus,at=GetTime(),k=stamp({name=name,id=v.id,level=v.level})}
 if k then if not k.name then k.id=nil end;record(k,m) else unmatched[#unmatched+1]=m end
end
local function kill(attacker,g)
 if not S.str(attacker) or not S.str(g) or not g:match('^Creature%-') or not eligible(attacker) or seen[g] then return end
 seen[g]=GetTime();local k=make(g)
 local m=popMatch(unmatched,k.name,false)
 if not m and not k.name and #unmatched>0 then m=table.remove(unmatched,1);k.id=nil end
 if m then record(k,m) else pending[#pending+1]=k end
end
local function pause(reason)
 if not active or not active.since then return end
 flush(true);active.seconds=S.elapsed();active.since=nil;active.paused=reason;redraw()
end
local function resume()
 if not active or active.since then return end
 if S.safe(UnitIsDeadOrGhost,'player') then report('Cannot resume while dead.');return end
 active.since=GetTime();active.paused=nil;targets();redraw()
end
local function new()
 local map,x,y,zone=location()
 active={id=S.db.nextID,map=map,x=x,y=y,zone=zone,seconds=0,since=GetTime(),kills=0,xp=0,mobs={},sessions=1}
 S.db.nextID=S.db.nextID+1;S.db.draft=active;cache={};seen={};pending={};unmatched={};targets()
 if S.safe(UnitIsDeadOrGhost,'player') then pause('Dead') end
end
function S.toggle()
 if not S.db then return end
 if active then
  pause('Stopped');if active.seconds<S.minimumSeconds(S.db) then report('Discarded: session under '..S.minimumMinutes(S.db)..' minutes.')
  elseif active.kills>0 and active.seconds>0 then S.db.farms[#S.db.farms+1]=active;report('Farm saved.') end
  active=nil;S.db.draft=nil;pending={};unmatched={}
 else new() end
 redraw()
end
function S.pauseToggle() if active then if active.since then pause('Manual') else resume() end end end
function S.reset()
 if not active then return end
 local wasPaused=not active.since;local reason=active.paused
 new();if wasPaused then pause(reason or 'Manual') end;redraw()
end
function S.restoreDraft()
 if S.db and S.db.draft then active=S.db.draft;active.since=nil;active.paused='Previous session';redraw() end
end
f:SetScript('OnEvent',function(_,e,...)
 if e=='PLAYER_LEVEL_UP' or e=='PLAYER_XP_UPDATE' or e=='UPDATE_EXHAUSTION' then redraw();return end
 if not active then return end
 if e=='PLAYER_LOGOUT' then pause('Previous session');return end
 if e=='PLAYER_DEAD' then pause('Dead');return end
 if not active.since then return end
 if e=='PLAYER_TARGET_CHANGED' then capture('target')
 elseif e=='UPDATE_MOUSEOVER_UNIT' then capture('mouseover')
 elseif e=='NAME_PLATE_UNIT_ADDED' then capture(...)
 elseif e=='PARTY_KILL' then kill(...)
 elseif e=='CHAT_MSG_COMBAT_XP_GAIN' then xpEvent(...) end
end)
for _,e in ipairs({'PLAYER_LEVEL_UP','PLAYER_XP_UPDATE','UPDATE_EXHAUSTION','PLAYER_LOGOUT','PLAYER_DEAD','PLAYER_TARGET_CHANGED','UPDATE_MOUSEOVER_UNIT','NAME_PLATE_UNIT_ADDED','PARTY_KILL','CHAT_MSG_COMBAT_XP_GAIN'}) do pcall(f.RegisterEvent,f,e) end
local tick,lastTargets=0,0
f:SetScript('OnUpdate',function(_,dt)
 if not active or not active.since then return end
 tick=tick+dt;if tick<.25 then return end;tick=0
 if S.safe(UnitIsDeadOrGhost,'player') then pause('Dead');return end
 flush(false)
 local now=GetTime();if now-lastTargets>=1 then lastTargets=now;targets() end;for g,v in pairs(cache) do if now-v.at>60 then cache[g]=nil end end
 for g,t in pairs(seen) do if now-t>60 then seen[g]=nil end end
end)
