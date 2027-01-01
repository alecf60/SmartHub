local SF={}
assert(loadfile('source/SmartFarmGold/Core.lua'))('SmartFarmGold',SF)
local now=0
GetTime=function() return now end
local metadata={
 [5]={name='Trade good',vendor=100,bind=0,quality=1},
 [6]={name='BoP loot',vendor=250,bind=1,quality=2},
}
local reads=0
C_Item={GetItemInfo=function(id)
 reads=reads+1
 local m=metadata[id]
 if m then return m.name,'',m.quality,1,1,'','',20,'',42,m.vendor,7,0,m.bind end
end}
local scripts={}
CreateFrame=function() return {SetScript=function(_,k,fn) scripts[k]=fn end,RegisterEvent=function() end} end
UnitGUID=function(unit) return unit=='player' and 'Player-1' end
C_Map={GetBestMapForUnit=function() return 1 end,GetPlayerMapPosition=function() return {x=.2,y=.3} end,GetMapInfo=function() return {name='Zone'} end}
LOOT_ITEM_SELF_MULTIPLE='You receive loot: %sx%d.'
LOOT_ITEM_SELF='You receive loot: %s.'
YOU_LOOT_MONEY='You loot %s.'
LOOT_MONEY_SPLIT='Your share of the loot is %s.'
SF.db={farms={},nextID=1,market={prices={['5']={price=1000},['6']={price=10000000},['7']={price=5000}},house='faction',at=100}}
assert(loadfile('source/SmartFarmGold/Tracking.lua'))('SmartFarmGold',SF)
local event=scripts.OnEvent
local function stats() return SF.liveStats(SF.active(),SF.elapsed(),SF.market()) end
local function loot(id,qty) event(nil,'CHAT_MSG_LOOT','You receive loot: |Hitem:'..id..':0|h[Item]|hx'..qty..'.') end
SF.toggle()
assert(stats().total==0 and stats().gph==0)
now=60;loot(5,3);loot(6,2)
event(nil,'CHAT_MSG_MONEY','You loot 1 Gold 2 Silver 3 Copper.')
local m=stats()
assert(m.coin==10203 and m.ah==2850 and m.vendor==500 and m.total==13553 and m.gph==13553*60 and m.items==5)
local before=reads
now=120;assert(stats().gph==m.gph/2 and reads==before)
-- Vendor sales, purchases and unrelated wallet changes never count as loot.
event(nil,'PLAYER_MONEY');assert(stats().total==13553)
event(nil,'CHAT_MSG_MONEY','Your share of the loot is 5 Silver.')
assert(stats().coin==10703 and reads==before)
-- Missing item data uses a provisional scanned price and resolves on metadata arrival.
loot(7,1);assert(stats().pending==1 and stats().total==18803)
metadata[7]={name='New loot',vendor=10,bind=0,quality=1}
SF.invalidateLiveValues();assert(stats().pending==0 and stats().ah==7600 and stats().total==18803)
-- A different scan/revision reprices consistently with the saved ledger.
SF.db.market={prices={['5']={price=2000},['6']={price=10000000},['7']={price=5000}},house='neutral',at=200}
assert(stats().ah==9350)
local short=stats()
SF.toggle();assert(#SF.db.farms==0 and SF.db.lastLive.total==short.total and SF.db.lastLive.gph==short.gph)
assert(SF.db.draft==nil and SF.active()==nil)
local raw=SF.db.lastLiveSession;assert(raw.elapsed==short.elapsed and raw.coin==short.coin and raw.items['5']==3)
local fresh=SF.acceptScan(SF.db,'neutral',{['5']={price=3000}},300)
local repriced=SF.liveStats(raw,raw.elapsed,fresh)
assert(repriced.total>short.total and repriced.coin==short.coin and repriced.cachedItems==1)
SF.toggle();assert(stats().total==0 and stats().gph==0)
now=1020;loot(5,2);event(nil,'CHAT_MSG_MONEY','You loot 1 Gold.')
local live=stats();SF.toggle()
assert(#SF.db.farms==1 and SF.db.lastLive.total==live.total)
assert(SF.rank(SF.db,SF.market())[1].gph==live.gph)
print('Live meter: loot quantities, raw coin, group coin, AH/vendor selection, cached valuation, elapsed rates, missing metadata, repricing, short-session retention and archived parity passed')
