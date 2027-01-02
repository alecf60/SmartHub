local S={}
assert(loadfile('source/SmartFarmExp/Core.lua'))('SmartFarmExp',S)
local now,level,group,instance,dead,afk=0,44,false,false,false,false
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
local afkReads=0
UnitIsAFK=function() afkReads=afkReads+1;return afk end
UnitXPMax=function() return 111800 end
UnitXP=function() return 11800 end
GetXPExhaustion=function() return 10000 end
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
S.toggle();now=30;afk=true;event(nil,'PLAYER_FLAGS_CHANGED','player');tick();assert(S.active().since and S.elapsed()==30 and afkReads==0);afk=false;now=60;kill(1);msg('Mob dies, you gain 530 experience. (+265 exp Rested bonus)')
assert(S.active().xp==530 and S.active().kills==1)
local live=S.rank(level)[1];assert(live.live and live.measured==31800 and live.rate==15900)
local rate,source=S.forecast(level,S.rank(level),'solo');assert(rate==15900 and source=='current farm');local left,rest=S.remaining();assert(left==100000 and rest==10000)
S.pauseToggle();assert(select(2,S.forecast(level,S.rank(level),'solo'))=='paused farm');now=120;kill(2);msg('Mob dies, you gain 265 experience.');assert(S.active().kills==1 and S.elapsed()==60)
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
assert(S.farmContext(S.db.farms[2])=='instance-group')
print('XP tracking, manual AFK, rested bonus, pause, group/instance kills, level projection, reset, fallback and death passed')
local levels={{40,20000,28000,37000,50000},{44,20000,30000,40000,55000},{48,22000,32000,43000,60000},{50,23000,34000,45000,65000},{55,25000,36000,48000,70000},{59,26000,39000,51000,75000}}
for _,row in ipairs(levels) do
 local b=S.baseBenchmarks(row[1]);assert(b.poor==row[2] and b.decent==row[3] and b.good==row[4] and b.excellent==row[5])
end
assert(S.baseBenchmarks(46).good==41500 and S.baseBenchmarks(20).good<S.baseBenchmarks(40).good)
local function farm(id,rate,seconds,mode,atLevel)
 atLevel=atLevel or 44
 local count=100;local xp=rate*seconds/3600
 return {id=id,seconds=seconds,kills=count,xp=xp,mobs={m={name='Mob',playerLevel=atLevel,level=atLevel,context='solo',mode=mode,count=count,known=count,xp=xp,base=xp}}}
end
S.db.farms={farm(1,60000,600,'solo'),farm(2,62000,600,'solo')}
assert(S.benchmarks(44,'solo').good==40000)
S.db.farms[3]=farm(3,64000,600,'solo')
local b=S.benchmarks(44,'solo');assert(b.good>40000 and b.good<64000 and b.samples==3)
local base=S.benchmarks(44,'instance-group');assert(base.good==40000 and base.samples==0)
S.db.farms[4]=farm(4,1000000,30,'solo');assert(S.benchmarks(44,'solo').good==b.good)
S.db.farms[5]=farm(5,1000000,600,'solo',25);assert(S.benchmarks(44,'solo').good==b.good)
assert(S.tier(b.poor,b)=='poor' and S.tier(b.decent,b)=='decent' and S.tier(b.good,b)=='good' and S.tier(b.excellent,b)=='excellent')
assert(S.benchmarks(59,'solo').good==51000) -- old farms outside calibration level band
S.db.farms={farm(1,8000,600,'solo'),farm(2,10000,600,'solo'),farm(3,12000,600,'solo')}
assert(S.benchmarks(44,'solo').good>=32000 and S.benchmarks(44,'solo').good<40000)
S.db.farms={farm(1,60000,600,'solo'),farm(2,90000,600,'instance-group')}
local savedRate,savedSource=S.forecast(44,S.rank(44),'solo');assert(savedRate==60000 and savedSource=='best saved solo')
assert(select(1,S.forecast(44,S.rank(44),'raid'))==90000)
assert(select(1,S.forecast(60,S.rank(60),'solo'))==nil)
print('Exact benchmarks, interpolation, tier boundaries, adaptive filters, bounded adjustments and idle ETA passed')

dead=false;group=false;instance=false
S.db.farms={}
for _,minutes in ipairs({0,5,10,15,30}) do
 S.db.minimumFarmMinutes=minutes
 local before=#S.db.farms
 if minutes>0 then
  S.toggle();now=now+minutes*60-1;kill(100+minutes);msg('Mob dies, you gain 265 experience.');S.toggle();assert(#S.db.farms==before)
 end
 S.toggle();now=now+math.max(1,minutes*60);kill(200+minutes);msg('Mob dies, you gain 265 experience.');S.toggle();assert(#S.db.farms==before+1)
end
print('Configurable XP farm cutoff boundary and no minimum passed')

S.db.farms={farm(90,40000,600,'solo')}
S.invalidateHistory()
local cached=S.rank(44,true)
local cachedBench=S.cachedBenchmarks(44,'solo')
now=now+3599
assert(S.rank(45,true)==cached and S.cachedBenchmarks(45,'solo')==cachedBench)
S.toggle();now=now+.5;kill(999);msg('Mob dies, you gain 265 experience.')
local activeRows=S.rank(45,true)
assert(#activeRows==2 and (activeRows[1]==cached[1] or activeRows[2]==cached[1]))
now=now+.5
local hourly=S.rank(45,true)
assert(hourly[1]~=cached[1] and hourly[2]~=cached[1])
S.invalidateHistory()
local reopened=S.rank(45,true)
assert(reopened[1]~=hourly[1] and reopened[2]~=hourly[2])
print('Saved XP history cached between opening and hourly refresh; live row independent')
