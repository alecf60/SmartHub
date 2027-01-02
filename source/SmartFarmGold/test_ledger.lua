local SF={}
assert(loadfile('source/SmartFarmGold/Core.lua'))('SmartFarmGold',SF)
local db={farms={},nextID=1}
local s={map=1,x=.2,y=.3,zone='Test',kills=100,coin=10000,items={['5']=20},mobs={['12']={count=100,name='Mob'}}}
assert(SF.finish(s,899,db)==nil and #db.farms==0)
assert(SF.finish(s,900,db) and #db.farms==1)
assert(SF.finish(s,1800,db) and #db.farms==1)
assert(db.farms[1].kills==200 and db.farms[1].items['5']==40 and db.farms[1].seconds==2700)
assert(db.farms[1].x==.2 and db.farms[1].y==.3)
C_Item={GetItemInfo=function() return 'Material','',1,1,1,'','',20,'',1,100,7,0,0 end}
local a=SF.rank(db,{prices={['5']={price=1000}},house='faction'})[1]
local b=SF.rank(db,{prices={['5']={price=2000}},house='faction'})[1]
assert(math.abs(a.gph-(20000+40*950)*3600/2700)<.001)
assert(b.gph>a.gph)
s.x=.5;assert(SF.finish(s,900,db) and #db.farms==2)
print('15-minute cutoff, farm merge, start coordinates, repricing passed')
for _,minutes in ipairs({0,5,10,15,30}) do
 local d={farms={},nextID=1,minimumFarmMinutes=minutes}
 assert(SF.minimumMinutes(d)==minutes)
 if minutes>0 then assert(not SF.finish(s,minutes*60-1,d));s.interrupted=true;assert(not SF.finish(s,minutes*60-1,d));s.interrupted=nil end
 assert(SF.finish(s,math.max(1,minutes*60),d))
end


assert(SF.item(5).bind==0 and SF.item(5).quality==1)

local now,map,grouped,inst=0,1,false,false
local scripts={}
CreateFrame=function() return {SetScript=function(_,k,fn) scripts[k]=fn end,RegisterEvent=function() end} end
GetTime=function() return now end
IsInGroup=function() return grouped end
IsInRaid=function() return false end
IsInInstance=function() return inst end
UnitGUID=function(unit) if unit=='player' then return 'Player-1' end end
UnitName=function() return 'Mob' end
C_Map={GetBestMapForUnit=function() return map end,GetPlayerMapPosition=function() return {x=.2,y=.3} end,GetMapInfo=function(m) return {name='Zone '..m,mapType=3} end}
SF.db={farms={},nextID=1}
assert(loadfile('source/SmartFarmGold/Tracking.lua'))('SmartFarmGold',SF)
SF.toggle()
local event=scripts.OnEvent
local function kill(n) event(nil,'PARTY_KILL','Player-1','Creature-0-1-2-3-12-'..n) end
now=1000;kill(1)
map=nil;event(nil,'ZONE_CHANGED_NEW_AREA');assert(not SF.active().paused)
map=2;event(nil,'ZONE_CHANGED_NEW_AREA');assert(not SF.active().paused and SF.elapsed()==1000)
now=2000;kill(2);assert(SF.active().kills==2)
map=1;event(nil,'ZONE_CHANGED_NEW_AREA');assert(not SF.active().paused)
now=2100;kill(3);grouped=true;event(nil,'GROUP_ROSTER_UPDATE');assert(SF.elapsed()==2100)
now=3000;assert(SF.elapsed()==3000);SF.toggle();assert(#SF.db.farms==1 and SF.db.farms[1].seconds==3000 and SF.db.farms[1].kills==3)
grouped=false;SF.toggle();now=3200;kill(4);event(nil,'PLAYER_LOGOUT');assert(SF.db.draft.elapsed==200)
assert(loadfile('source/SmartFarmGold/Tracking.lua'))('SmartFarmGold',SF)
now=4000;SF.restoreDraft();now=4100;kill(5);SF.toggle()
assert(SF.db.farms[1].seconds==3300 and SF.db.farms[1].kills==5 and SF.db.draft==nil)
print('Transient map, unrestricted zone crossing, group continuation, resume, logout restore and partial save passed')

local market={prices={['5']={price=2000}},house='faction'}
local cached=SF.cachedRank(db,market)
assert(cached==SF.cachedRank(db,market))
assert(cached~=SF.cachedRank(db,{prices={},house='faction'}))
local last=SF.cachedRank(db,market)
assert(SF.finish(s,900,db))
assert(last~=SF.cachedRank(db,market))
print('Saved Gold cache invalidates on successful price snapshot and saved farm changes')
