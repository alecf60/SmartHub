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
function SF.minimumMinutes(db)
 local value=db and db.minimumFarmMinutes
 if value==0 or value==5 or value==10 or value==15 or value==30 then return value end
 return 15
end
function SF.minimumSeconds(db) return SF.minimumMinutes(db)*60 end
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
-- The active snapshot holds only items seen in the most recent successful
-- scan. Its history holds only currently absent items, with their last price
-- and observation time. Keep neutral and faction prices isolated.
function SF.marketForHouse(db,house)
 local current=db.market
 if current and current.house==house then return current end
 return db.inactiveMarkets and db.inactiveMarkets[house] or nil
end
function SF.acceptScan(db,house,prices,at)
 local old=SF.marketForHouse(db,house)
 local history={}
 if old then
  for id,row in pairs(old.history or {}) do
   if not prices[id] and SF.num(row.price) and row.price>0 then history[id]={price=row.price,quantity=row.quantity,at=row.at} end
  end
  -- The prior latest snapshot is newer than its historical fallbacks.
  for id,row in pairs(old.prices or {}) do
   if not prices[id] and SF.num(row.price) and row.price>0 then history[id]={price=row.price,quantity=row.quantity,at=row.at or old.at} end
  end
 end
 local inactive=db.inactiveMarkets or {}
 local current=db.market
 if current and current.house and current.house~=house then inactive[current.house]=current end
 inactive[house]=nil
 db.inactiveMarkets=inactive
 db.market={prices=prices,history=history,at=at,house=house}
 return db.market
end
function SF.item(id)
 local fn=C_Item and C_Item.GetItemInfo or GetItemInfo
 local name,link,quality,ilvl,req,typ,sub,stack,equip,icon,vendor,cls,subcls,bind=SF.safe(fn,id)
 return {quality=SF.num(quality) and quality or nil,name=SF.str(name) and name or nil,icon=SF.num(icon) and icon or nil,vendor=SF.num(vendor) and vendor or nil,bind=SF.num(bind) and bind or nil,class=SF.num(cls) and cls or nil}
end
function SF.value(id,q,market)
 local info=SF.item(id);local vendor=info.vendor or 0
 local key=tostring(id)
 -- Known bound and quest items cannot be auctioned. If item metadata is
 -- still loading, a recorded auction listing is provisional evidence.
 local canAH=info.bind~=1 and info.bind~=4 and info.class~=12
 if canAH then
  local recent=(market.prices or {})[key]
  local cut=market.house=='neutral' and .85 or .95
  if recent and SF.num(recent.price) and recent.price>0 then
   return q*recent.price*cut,'AH',info,recent.at or market.at
  end
  local older=(market.history or {})[key]
  if older and SF.num(older.price) and older.price>0 then
   return q*older.price*cut,'AH cached',info,older.at
  end
 end
 return q*vendor,'vendor',info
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
  or cached.market~=market or cached.prices~=market.prices or cached.history~=market.history or cached.at~=market.at or cached.house~=market.house
  or (cached.pending>0 and now-cached.checked>=5) then
  cached={session=session,revision=revision,market=market,prices=market.prices,history=market.history,at=market.at,house=market.house,checked=now,pending=0,ah=0,cachedAH=0,cachedItems=0,vendor=0,items=0}
  for id,q in pairs(session.items or {}) do
   local value,source,info=SF.value(tonumber(id),q,market)
   local bucket=source=='AH' and 'ah' or (source=='AH cached' and 'cachedAH' or 'vendor');cached[bucket]=cached[bucket]+value;cached.items=cached.items+q
   if source=='AH cached' then cached.cachedItems=cached.cachedItems+q end
   if not info.name or info.vendor==nil or info.bind==nil then cached.pending=cached.pending+q end
  end
  liveCache=cached
 end
 local coin=session.coin or 0
 local total=coin+cached.ah+cached.cachedAH+cached.vendor
 return {coin=coin,ah=cached.ah+cached.cachedAH,freshAH=cached.ah,cachedAH=cached.cachedAH,cachedItems=cached.cachedItems,vendor=cached.vendor,total=total,
  elapsed=math.max(0,elapsed or 0),gph=elapsed and elapsed>0 and total*3600/math.max(1,elapsed) or 0,
  items=cached.items,pending=cached.pending,at=market.at,
  partial=session.moneyUnparsed or session.lootUnparsed or false}
end
function SF.finish(session,elapsed,db)
 if not session or (elapsed<SF.minimumSeconds(db) and (db.minimumFarmMinutes~=nil or not session.interrupted)) or elapsed<=0 or session.invalid or (session.kills==0 and not next(session.items) and session.coin==0) then return nil end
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
 farm.partial=farm.partial or elapsed<SF.minimumSeconds(db) or session.hidden or session.moneyUnparsed or session.lootUnparsed or false
 for id,q in pairs(session.items) do farm.items[id]=(farm.items[id] or 0)+q end
 for id,v in pairs(session.mobs) do local m=farm.mobs[id] or {count=0,name=v.name};m.count=m.count+v.count;m.name=v.name or m.name;farm.mobs[id]=m end
 if SF.invalidateSavedRank then SF.invalidateSavedRank() end
 return farm
end
function SF.rank(db,market)
 local rows={}
 for _,farm in ipairs(db.farms) do
  local total=farm.coin;local loot={};local top,topValue=nil,-1
  for id,q in pairs(farm.items) do
   local value,source,info,priceAt=SF.value(tonumber(id),q,market)
   total=total+value
   loot[#loot+1]={id=tonumber(id),quantity=q,value=value,source=source,priceAt=priceAt,name=info.name or ('Item '..id),pending=not info.name or info.vendor==nil or info.bind==nil}
   if value>topValue or (value==topValue and tonumber(id)<(top or math.huge)) then top,topValue=tonumber(id),value end
  end
  table.sort(loot,function(a,b) return a.value>b.value end)
  local mob=farm.mobID and farm.mobs[farm.mobID]
  rows[#rows+1]={farm=farm,item=top,name=top and (SF.item(top).name or ('Item '..top)) or 'Coin farm',mob=mob and (mob.name or ('NPC '..farm.mobID)) or 'Unknown / gathering',loot=loot,gph=total*3600/math.max(1,farm.seconds),kph=farm.kills*3600/math.max(1,farm.seconds)}
 end
 table.sort(rows,function(a,b) if a.gph==b.gph then return a.farm.id<b.farm.id end return a.gph>b.gph end)
 return rows
end

-- Cache the archived ledger independently from the live meter.
local savedRank
function SF.invalidateSavedRank() savedRank=nil end
function SF.cachedRank(db,market)
 if not savedRank or savedRank.db~=db or savedRank.farms~=db.farms or savedRank.count~=#db.farms or savedRank.market~=market then
  local rows=SF.rank(db,market);local pending={}
  for _,r in ipairs(rows) do for _,item in ipairs(r.loot) do if item.pending then pending[item.id]=true end end end
  savedRank={db=db,farms=db.farms,count=#db.farms,market=market,rows=rows,pending=pending}
 end
 return savedRank.rows
end
function SF.savedItemLoaded(id)
 if savedRank and savedRank.pending[tonumber(id) or 0] then SF.invalidateSavedRank();return true end
 return false
end
