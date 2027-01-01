local SF={}
assert(loadfile('source/SmartFarmGold/Core.lua'))('SmartFarmGold',SF)
local now=0
GetTime=function() return now end
local scripts={}
CreateFrame=function() return {SetScript=function(_,k,fn) scripts[k]=fn end,RegisterEvent=function() end} end
UnitGUID=function(unit) return unit=='player' and 'Player-1' end
C_Map={GetBestMapForUnit=function() return 1 end,GetPlayerMapPosition=function() return {x=.2,y=.3} end,GetMapInfo=function() return {name='Zone'} end}
LOOT_ITEM_SELF_MULTIPLE='You receive loot: %sx%d.'
LOOT_ITEM_SELF='You receive loot: %s.'
YOU_LOOT_MONEY='You loot %s.'
LOOT_MONEY_SPLIT='Your share of the loot is %s.'
C_Item={GetItemInfo=function(id) return 'Item','','1',1,1,'','',20,'',42,100,7,0,0 end}
SF.db={farms={},nextID=1,market={prices={['5']={price=1000}},house='faction',at=100}}
local function reload() assert(loadfile('source/SmartFarmGold/Tracking.lua'))('SmartFarmGold',SF);SF.restoreDraft() end
reload()
local function money(value) scripts.OnEvent(nil,'CHAT_MSG_MONEY','You loot '..value..'.') end
local function loot(n) scripts.OnEvent(nil,'CHAT_MSG_LOOT','You receive loot: |Hitem:5:0|h[Item]|hx'..n..'.') end
local function stats() return SF.liveStats(SF.casual(),SF.casualElapsed(),SF.market()) end
money('1 Gold');assert(not SF.casual() and not SF.active())
SF.casualToggle();now=60;loot(2);money('1 Gold')
assert(not SF.active() and #SF.db.farms==0 and SF.casual().runningSince~=nil and SF.casualElapsed()==60)
assert(stats().total==11900 and stats().gph==714000)
scripts.OnEvent(nil,'PARTY_KILL','Player-1','Creature-0-1-2-3-12-1')
assert(not SF.casual().mobs and not SF.casual().map and not SF.db.draft)
SF.casualToggle();now=120;loot(10);money('3 Gold')
assert(SF.casualElapsed()==60 and stats().total==11900)
SF.casualToggle();now=180;money('1 Gold')
assert(SF.casualElapsed()==120 and stats().total==21900)
-- A failed formal start does not pause or reset casual tracking.
SF.scanning=function() return true end;SF.toggle();assert(not SF.active() and SF.casual().runningSince~=nil)
SF.scanning=function() return false end
SF.toggle();assert(SF.active() and SF.casual().resumeAfterFarm and not SF.casual().runningSince)
now=1080;loot(1);money('3 Gold')
assert(SF.active().coin==30000 and SF.casual().coin==20000 and SF.casualElapsed()==120)
local original=SF.casual();SF.casualToggle();SF.casualReset();assert(SF.casual()==original)
SF.toggle();assert(#SF.db.farms==1 and SF.db.farms[1].coin==30000 and SF.casual().runningSince~=nil)
now=1140;money('1 Gold');assert(SF.casualElapsed()==180 and SF.casual().coin==30000)
-- Reset preserves running/paused state.
SF.casualReset();assert(SF.casualElapsed()==0 and stats().total==0 and SF.casual().runningSince~=nil and #SF.db.farms==1)
now=1200;loot(1);SF.casualToggle();SF.casualReset();assert(SF.casualElapsed()==0 and stats().total==0 and not SF.casual().runningSince)
-- A previously manually paused casual session must not restart after a farm.
SF.toggle();now=1260;money('1 Gold');SF.toggle();assert(not SF.casual().runningSince and not SF.casual().resumeAfterFarm)
-- Reload resumes only running casual meters, excluding offline time.
SF.casualToggle();now=1320;money('1 Gold');scripts.OnEvent(nil,'PLAYER_LOGOUT')
assert(SF.casual().resumeOnLogin and SF.casualElapsed()==60)
now=5000;reload();assert(SF.casualElapsed()==60 and SF.casual().runningSince~=nil)
now=5060;assert(SF.casualElapsed()==120)
-- A farm spanning a reload still suspends casual until the farm ends.
SF.toggle();now=5120;loot(1);scripts.OnEvent(nil,'PLAYER_LOGOUT')
now=9000;reload();assert(SF.active() and SF.casual().resumeAfterFarm and SF.casualElapsed()==120 and not SF.casual().runningSince)
now=9060;SF.toggle();assert(SF.casual().runningSince~=nil and SF.casualElapsed()==120 and SF.casual().coin==10000)
SF.casualToggle();scripts.OnEvent(nil,'PLAYER_LOGOUT');now=10000;reload()
assert(not SF.casual().runningSince and SF.casualElapsed()==120)
print('Casual independent loot and timer, pause/reset, formal isolation and automatic resume, reload/offline safety, no farm history passed')
