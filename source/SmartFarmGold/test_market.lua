local SF={}
assert(loadfile('source/SmartFarmGold/Core.lua'))('SmartFarmGold',SF)
local now,rows,full,ready,queries,pages=0,{},false,true,0,0
local scripts={}
CreateFrame=function() return {SetScript=function(_,k,fn) scripts[k]=fn end,RegisterEvent=function() end} end
GetTime=function() return now end
time=function() return 1000+now end
SF.active=function() return false end
SF.house=function() return 'faction' end
Enum={AuctionHouseSortOrder={Price=1,Name=2}}
local hook
hooksecurefunc=function(_,_,fn) hook=fn end
C_AuctionHouse={SendBrowseQuery=function(q) assert(q.searchString=='');queries=queries+1;if hook then hook() end end,GetBrowseResults=function() return rows end,HasFullBrowseResults=function() return full end,RequestMoreBrowseResults=function() pages=pages+1 end,IsThrottledMessageSystemReady=function() return ready end}
local function result(n,done)
 rows={};for i=1,n do rows[i]={itemKey={itemID=i},minPrice=i,totalQuantity=2} end
 full=done;scripts.OnEvent(nil,'AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
end
local function tick() now=now+2;scripts.OnUpdate() end
local old={prices={},house='faction',at=100}
for i=1,1000 do old.prices[tostring(i)]={price=i} end
SF.db={market=old}
assert(loadfile('source/SmartFarmGold/Market.lua'))('SmartFarmGold',SF)
scripts.OnEvent(nil,'AUCTION_HOUSE_SHOW')
ready=false;SF.startScan();assert(queries==0);ready=true;tick();assert(queries==1)
result(18,true);tick();assert(SF.db.market==old and SF.scanning());tick();assert(queries==2)
result(18,true);tick();assert(SF.db.market==old and not SF.scanning())
SF.startScan();result(100,false);tick();assert(pages==1);result(900,true);tick();assert(not SF.scanning() and SF.db.market~=old and SF.db.market.prices['900'].price==900)
assert(SF.db.market.prices['901']==nil and SF.db.market.history['901'].price==901 and SF.db.market.history['901'].at==100)
-- Another complete scan keeps omitted prices and updates returning items.
SF.startScan();result(800,true);rows[1].minPrice=500;tick()
assert(SF.db.market.prices['1'].price==500 and SF.db.market.history['1']==nil)
assert(SF.db.market.history['900'].price==900 and SF.db.market.history['900'].at>100)
assert(SF.db.market.history['901'].at==100)
SF.startScan();result(900,true);rows[900].minPrice=777;tick()
assert(SF.db.market.prices['900'].price==777 and SF.db.market.history['900']==nil and SF.db.market.history['901'].at==100)
local good=SF.db.market
SF.startScan();C_AuctionHouse.SendBrowseQuery({searchString='' });assert(not SF.scanning() and SF.db.market==good)
SF.startScan();scripts.OnEvent(nil,'AUCTION_HOUSE_CLOSED');assert(not SF.scanning() and SF.db.market==good)
print('Scan throttle, short response retry/rejection, pagination, foreign search and close protection passed')
