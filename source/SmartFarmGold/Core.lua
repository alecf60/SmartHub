-- SmartFarmGold 3: local measurements only; no external drop tables.
local _, SF = ...
SF=SF or {}
SmartFarmGoldCore=SF
local function readable(v)
 return not (issecretvalue and issecretvalue(v)) and (not canaccessvalue or canaccessvalue(v))
end
function SF.safe(fn,...)
 if type(fn)~='function' then return end
 local ok,a,b,c,d,e,g,h,i,j,k,l,m,n,o=pcall(fn,...)
 if ok then return a,b,c,d,e,g,h,i,j,k,l,m,n,o end
end
function SF.num(v) return readable(v) and type(v)=='number' and v==v and v>=0 and v<math.huge end
function SF.str(v) return readable(v) and type(v)=='string' end
function SF.npc(g) if SF.str(g) then return tonumber(g:match('^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-')) end end
local function copy(v)
 if type(v)~='table' then return v end
 local t={};for k,x in pairs(v) do t[k]=copy(x) end;return t
end
function SF.init()
 if type(SmartFarmGoldDB)~='table' then
  SmartFarmGoldDB=type(SmartFarmDB)=='table' and copy(SmartFarmDB) or {}
  SmartFarmGoldSaleDB=copy(SmartFarmSaleDB)
 end
 local d=SmartFarmGoldDB;d.characters=d.characters or {};d.markets=d.markets or {}
 local key=SF.safe(UnitGUID,'player');if not SF.str(key) then return end
 d.characters[key]=d.characters[key] or {farms={},nextID=1}
 SF.db=d.characters[key];SF.db.farms=SF.db.farms or {};SF.db.nextID=SF.db.nextID or 1
 return SF.db
end
function SF.house()
 -- Separate neutral from faction market. Character GUID isolates realm.
 local z=SF.safe(C_Map and C_Map.GetBestMapForUnit,'player')
 if z==1434 or z==1446 or z==1452 then return 'neutral' end
 return 'faction'
end
function SF.market()
 if not SF.db then return {prices={}} end
 SF.db.market=SF.db.market or {prices={}}
 return SF.db.market
end
function SF.item(id)
 local fn=C_Item and C_Item.GetItemInfo or GetItemInfo
 local name,link,quality,ilvl,req,typ,sub,stack,equip,icon,vendor,cls,subcls,bind=SF.safe(fn,id)
 return {quality=SF.num(quality) and quality or nil,name=SF.str(name) and name or nil,icon=SF.num(icon) and icon or nil,vendor=SF.num(vendor) and vendor or nil,bind=SF.num(bind) and bind or nil,class=SF.num(cls) and cls or nil}
end
function SF.value(id,q,market)
 local info=SF.item(id);local vendor=info.vendor or 0
 local row=market.prices[tostring(id)]
 local canAH=info.bind~=nil and info.bind~=1 and info.bind~=4 and info.class~=12 and info.quality~=0
 local cut=market.house=='neutral' and .85 or .95
 local listed=canAH and row and SF.num(row.price) and row.price*cut or 0
 return q*math.max(vendor,listed),listed>vendor and 'AH' or 'vendor',info
end
-- Live meter uses the exact same valuation rule as the saved farm ledger.
-- Cache only item totals, not time or raw coins. Loot changes, a completed
-- scan, or asynchronous item-info events invalidate the cache immediately.
local liveCache
function SF.invalidateLiveValues() liveCache=nil end
function SF.liveStats(session,elapsed,market)
 if not session then return end
 market=market or {prices={}}
 local now=SF.safe(GetTime) or 0
 local revision=session.valueRevision
 local cached=liveCache
 if not cached or revision==nil or cached.session~=session or cached.revision~=revision
  or cached.market~=market or cached.prices~=market.prices or cached.at~=market.at or cached.house~=market.house
  or (cached.pending>0 and now-cached.checked>=5) then
  cached={session=session,revision=revision,market=market,prices=market.prices,at=market.at,house=market.house,checked=now,pending=0,ah=0,vendor=0,items=0}
  for id,q in pairs(session.items or {}) do
   local value,source,info=SF.value(tonumber(id),q,market)
   local bucket=source=='AH' and 'ah' or 'vendor';cached[bucket]=cached[bucket]+value;cached.items=cached.items+q
   if not info.name or info.vendor==nil or info.bind==nil then cached.pending=cached.pending+q end
  end
  liveCache=cached
 end
 local coin=session.coin or 0
 local total=coin+cached.ah+cached.vendor
 return {coin=coin,ah=cached.ah,vendor=cached.vendor,total=total,
  elapsed=math.max(0,elapsed or 0),gph=elapsed and elapsed>0 and total*3600/math.max(1,elapsed) or 0,
  items=cached.items,pending=cached.pending,at=market.at,
  partial=session.moneyUnparsed or session.lootUnparsed or false}
end
function SF.finish(session,elapsed,db)
 if not session or (elapsed<900 and not session.interrupted) or elapsed<=0 or session.invalid or (session.kills==0 and not next(session.items) and session.coin==0) then return nil end
 local lead,best=nil,0
 for id,v in pairs(session.mobs) do if v.count>best or (v.count==best and tostring(id)<tostring(lead)) then lead,best=id,v.count end end
 local farm
 -- Same dominant creature and nearby starting point; keep the original pin.
 for _,v in ipairs(db.farms) do
  if v.map==session.map and v.mobID==lead and ((v.x and session.x and (v.x-session.x)^2+(v.y-session.y)^2<=.025^2) or (not v.x and not session.x and v.zone==session.zone)) then farm=v;break end
 end
 if not farm then
  farm={id=db.nextID,map=session.map,x=session.x,y=session.y,zone=session.zone,mobID=lead,seconds=0,kills=0,coin=0,items={},mobs={},sessions=0,unknownKills=0}
  db.nextID=db.nextID+1;db.farms[#db.farms+1]=farm
 end
 farm.seconds=farm.seconds+elapsed;farm.sessions=farm.sessions+1;farm.kills=farm.kills+session.kills;farm.coin=farm.coin+session.coin
 farm.unknownKills=farm.unknownKills+(session.unknownKills or 0)
 farm.partial=farm.partial or elapsed<900 or session.hidden or session.moneyUnparsed or session.lootUnparsed or false
 for id,q in pairs(session.items) do farm.items[id]=(farm.items[id] or 0)+q end
 for id,v in pairs(session.mobs) do local m=farm.mobs[id] or {count=0,name=v.name};m.count=m.count+v.count;m.name=v.name or m.name;farm.mobs[id]=m end
 return farm
end
function SF.rank(db,market)
 local rows={}
 for _,farm in ipairs(db.farms) do
  local total=farm.coin;local loot={};local top,topValue=nil,-1
  for id,q in pairs(farm.items) do
   local value,source,info=SF.value(tonumber(id),q,market)
   total=total+value
   loot[#loot+1]={id=tonumber(id),quantity=q,value=value,source=source,name=info.name or ('Item '..id)}
   if value>topValue or (value==topValue and tonumber(id)<(top or math.huge)) then top,topValue=tonumber(id),value end
  end
  table.sort(loot,function(a,b) return a.value>b.value end)
  local mob=farm.mobID and farm.mobs[farm.mobID]
  rows[#rows+1]={farm=farm,item=top,name=top and (SF.item(top).name or ('Item '..top)) or 'Coin farm',mob=mob and (mob.name or ('NPC '..farm.mobID)) or 'Unknown / gathering',loot=loot,gph=total*3600/math.max(1,farm.seconds),kph=farm.kills*3600/math.max(1,farm.seconds)}
 end
 table.sort(rows,function(a,b) if a.gph==b.gph then return a.farm.id<b.farm.id end return a.gph>b.gph end)
 return rows
end
