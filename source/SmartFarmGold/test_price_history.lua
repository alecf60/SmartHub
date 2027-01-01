local SF={}
assert(loadfile('source/SmartFarmGold/Core.lua'))('SmartFarmGold',SF)
local meta={
 [1]={vendor=1000,bind=0,quality=1},
 [2]={vendor=100,bind=0,quality=1},
 [3]={vendor=50,bind=0,quality=0},
 [4]={vendor=200,bind=1,quality=2},
 [5]={vendor=111,bind=0,quality=1},
 [6]={vendor=111,bind=0,quality=1},
}
C_Item={GetItemInfo=function(id)
 local m=meta[id];if m then return 'Item '..id,'',m.quality,1,1,'','',20,'',1,m.vendor,7,0,m.bind end
end}
local db={market={house='faction',at=10,prices={['1']={price=100},['2']={price=1000},['3']={price=300},['4']={price=9000}}}}
-- Existing saved snapshot is the starting point; a missing listing survives.
local first=SF.acceptScan(db,'faction',{['1']={price=200},['5']={price=500}},20)
assert(first.prices['2']==nil and first.history['2'].at==10)
local v,source,info,at=SF.value(1,2,first)
assert(v==380 and source=='AH' and at==20) -- latest AH takes priority even when vendor is higher
v,source,info,at=SF.value(2,2,first);assert(v==1900 and source=='AH cached' and at==10)
v,source=SF.value(3,1,first);assert(v==285 and source=='AH cached') -- auctionable grey
v,source=SF.value(4,1,first);assert(v==200 and source=='vendor') -- BoP never auctionable
v,source=SF.value(6,1,first);assert(v==111 and source=='vendor') -- never scanned
local second=SF.acceptScan(db,'faction',{['2']={price=2000}},30)
assert(second.history['2']==nil and second.history['1'].at==20 and second.history['3'].at==10)
v,source=SF.value(2,1,second);assert(v==1900 and source=='AH')
local third=SF.acceptScan(db,'faction',{['5']={price=1000}},40)
v,source,info,at=SF.value(2,1,third);assert(v==1900 and source=='AH cached' and at==30)
-- House changes never contaminate each other's latest known observations.
local neutral=SF.acceptScan(db,'neutral',{['2']={price=10000}},50)
v,source=SF.value(2,1,neutral);assert(v==8500 and source=='AH')
v,source=SF.value(1,1,neutral);assert(v==1000 and source=='vendor')
local faction=SF.acceptScan(db,'faction',{['6']={price=700}},60)
v,source,info,at=SF.value(2,1,faction);assert(v==1900 and source=='AH cached' and at==30)
assert(db.inactiveMarkets.faction==nil and db.inactiveMarkets.neutral==neutral)
local farm={id=1,coin=100,kills=1,seconds=3600,items={['2']=1,['6']=1,['4']=1},mobs={}}
local live=SF.liveStats(farm,3600,faction)
local ranked=SF.rank({farms={farm}},faction)[1]
assert(live.freshAH==665 and live.cachedAH==1900 and live.cachedItems==1 and live.vendor==200)
assert(live.total==2865 and ranked.gph==live.gph)
assert(ranked.loot[1].source=='AH cached' and ranked.loot[1].priceAt==30)
print('Latest > last-observed > vendor; repeated gaps, reappearance, strict priority, house isolation, BoP exclusion and live/archived parity passed')
