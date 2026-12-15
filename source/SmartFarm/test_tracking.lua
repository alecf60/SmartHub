local now=0
local event,registered=nil,{}
local guid='Creature-0-1-2-3-1821-00000001'
local zone=1422
local group=false
function CreateFrame() return {RegisterEvent=function(_,e) registered[e]=true end,IsEventRegistered=function(_,e) return registered[e] end,SetScript=function(_,_,fn) event=fn end} end
function UnitGUID(unit) return 'Player-1-ABC' end
function GetTime() return now end
function IsInGroup() return group end
C_Map={GetBestMapForUnit=function() return zone end}
function GetNumLootItems() return 1 end
function GetLootSourceInfo() return guid,1 end
SmartFarmSaleDB={}
assert(loadfile('source/SmartFarm/Tracking.lua'))()
local row={map_id=1422,npc_id=1821}
assert(not SmartFarmTrackingActive())
event(nil,'LOOT_OPENED')
assert(SmartFarmObservedRate(row)==nil)
SmartFarmToggleTracking()
assert(SmartFarmTrackingActive())
for i=1,40 do guid='Creature-0-1-2-3-1821-'..i;event(nil,'LOOT_OPENED');event(nil,'LOOT_OPENED') end
now=600;SmartFarmToggleTracking()
assert(not SmartFarmTrackingActive())
assert(SmartFarmObservedRate(row)==240)
SmartFarmToggleTracking()
for i=1,25 do guid='Creature-0-1-2-3-1821-X'..i;event(nil,'LOOT_OPENED') end
now=620;SmartFarmToggleTracking()
assert(SmartFarmObservedRate(row)==240)
SmartFarmToggleTracking()
group=true;event(nil,'GROUP_ROSTER_UPDATE');group=false
for i=1,40 do guid='Creature-0-1-2-3-1821-Y'..i;event(nil,'LOOT_OPENED') end
now=1220;SmartFarmToggleTracking()
assert(SmartFarmObservedRate(row)==240)
print('Tracking toggle, duplicate filtering, threshold, group rejection passed')
