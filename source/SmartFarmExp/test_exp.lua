local S={}
assert(loadfile('source/SmartFarmExp/Core.lua'))('SmartFarmExp',S)
local now,level,group,instance,dead=0,44,false,false,false
local guid='Creature-0-1-2-3-123-1'
local scripts={}
CreateFrame=function() return {SetScript=function(_,k,fn) scripts[k]=fn end,RegisterEvent=function() end} end
GetTime=function() return now end
UnitGUID=function(u) if u=='player' then return 'Player-1' elseif u=='target' then return guid elseif u=='party1' then return 'Player-2' end end
UnitLevel=function(u) return u=='player' and level or 44 end
UnitName=function(u) return u=='target' and 'Mob' or 'Player' end
IsInGroup=function() return group end
IsInInstance=function() return instance end
UnitIsDeadOrGhost=function() return dead end
C_Map={GetBestMapForUnit=function() return 1 end,GetPlayerMapPosition=function() return {x=.2,y=.3} end,GetMapInfo=function() return {name='Zone'} end}
GetRealZoneText=function() return 'Zone' end
COMBATLOG_XPGAIN_EXHAUSTION1='%s dies, you gain %d experience. (%s exp %s bonus)'
COMBATLOG_XPGAIN_FIRSTPERSON='%s dies, you gain %d experience.'
assert(S.init())
assert(loadfile('source/SmartFarmExp/Tracking.lua'))('SmartFarmExp',S)
local event=scripts.OnEvent
local function tick() scripts.OnUpdate(nil,.25) end
local function msg(x) event(nil,'CHAT_MSG_COMBAT_XP_GAIN',x) end
local function kill(n,attacker)
 guid='Creature-0-1-2-3-123-'..n;event(nil,'PLAYER_TARGET_CHANGED');event(nil,'PARTY_KILL',attacker or 'Player-1',guid)
end
S.toggle();now=60;kill(1);msg('Mob dies, you gain 530 experience. (+265 exp Rested bonus)')
assert(S.active().xp==530 and S.active().kills==1)
local live=S.rank(level)[1];assert(live.live and live.measured==31800 and live.rate==15900)
S.pauseToggle();now=120;kill(2);msg('Mob dies, you gain 265 experience.');assert(S.active().kills==1 and S.elapsed()==60)
S.pauseToggle();now=180;group=true;instance=true
kill(2,'Player-2');msg('Mob dies, you gain 265 experience.');assert(S.active().kills==2 and S.elapsed()==120)
now=240;S.toggle();assert(#S.db.farms==1 and S.db.farms[1].xp==795 and S.db.farms[1].seconds==180)
local original=S.rank(44)[1].rate;assert(S.rank(48)[1].rate<original)
assert(S.model(56,44)==0)
assert(S.eta(36000,10000,1000)==900)
S.toggle();now=300;kill(3,'Player-2');msg('Mob dies, you gain 265 experience.');S.reset();assert(S.active().kills==0 and #S.db.farms==1)
now=360;msg('Mob dies, you gain 265 experience.');now=362;tick();assert(S.active().kills==1)
dead=true;event(nil,'PLAYER_DEAD');now=420;assert(S.active().paused=='Dead' and S.elapsed()==62)
S.toggle();assert(#S.db.farms==2)
print('XP tracking, rested bonus, pause, group/instance kills, level projection, reset, fallback and death passed')
