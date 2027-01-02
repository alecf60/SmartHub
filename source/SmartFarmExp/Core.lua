local _,S=...
local function readable(v) return not (issecretvalue and issecretvalue(v)) and (not canaccessvalue or canaccessvalue(v)) end
function S.safe(fn,...)
 if type(fn)~='function' then return end
 local ok,a,b,c,d=pcall(fn,...);if ok then return a,b,c,d end
end
function S.num(v) return readable(v) and type(v)=='number' and v==v and v>=0 and v<math.huge end
function S.str(v) return readable(v) and type(v)=='string' end
function S.minimumMinutes(db)
 local value=db and db.minimumFarmMinutes
 if value==0 or value==5 or value==10 or value==15 or value==30 then return value end
 return 0
end
function S.minimumSeconds(db) return S.minimumMinutes(db)*60 end
function S.init()
 SmartFarmExpDB=type(SmartFarmExpDB)=='table' and SmartFarmExpDB or {}
 local key=S.safe(UnitGUID,'player');if not S.str(key) then return end
 SmartFarmExpDB.characters=SmartFarmExpDB.characters or {}
 local t=SmartFarmExpDB.characters
 if not t[key] then
  local old=SmartFarmGoldDB or SmartFarmDB
  local source=type(old)=='table' and old.characters and old.characters[key]
  local pos=source and source.position
  t[key]={farms={},nextID=1,position=pos and {x=pos.x+pos.w+16,y=pos.y,w=pos.w,h=pos.h} or nil,shown=source and source.shown}
 end
 S.db=t[key];return S.db
end
function S.gray(l)
 if l<=5 then return 0 elseif l<40 then return l-math.floor(l/10)-5 elseif l<60 then return l-math.floor(l/5)-1 end
 return l-9
end
function S.zd(l)
 if l<8 then return 5 elseif l<10 then return 6 elseif l<12 then return 7 elseif l<16 then return 8 elseif l<20 then return 9 elseif l<30 then return 11 elseif l<40 then return 12 elseif l<45 then return 13 elseif l<50 then return 14 elseif l<55 then return 15 elseif l<60 then return 16 end
 return 17
end
-- Forever community observations suggest lower-level XP uses mob level.
-- Calibrate using actual observed non-rested XP, rather than assuming a universal server multiplier.
function S.model(l,m)
 if not m or m<1 or l>=60 or m<=S.gray(l) then return 0 end
 local d=m-l
 if d>=0 then return (45+5*l)*(1+.05*math.min(4,d)) end
 return (45+5*m)*math.max(0,1+d/S.zd(l))
end
-- User-approved base benchmarks (non-rested XP/hour).
local benchmarkRows={
 {40,20000,28000,37000,50000},
 {44,20000,30000,40000,55000},
 {48,22000,32000,43000,60000},
 {50,23000,34000,45000,65000},
 {55,25000,36000,48000,70000},
 {59,26000,39000,51000,75000},
}
function S.baseBenchmarks(level)
 local lo,hi=benchmarkRows[1],benchmarkRows[1]
 for i=2,#benchmarkRows do
  hi=benchmarkRows[i]
  if level<=hi[1] then break end
  lo=hi
 end
 if level<=40 then
  lo=benchmarkRows[1];hi=lo
 elseif level>=59 then
  lo=benchmarkRows[#benchmarkRows];hi=lo
 end
 local t=hi[1]~=lo[1] and (level-lo[1])/(hi[1]-lo[1]) or 0
 local scale=level<40 and (45+5*math.max(1,level))/245 or 1
 local b={}
 for i,key in ipairs({'poor','decent','good','excellent'}) do
  b[key]=math.floor((lo[i+1]+(hi[i+1]-lo[i+1])*t)*scale+.5)
 end
 return b
end
-- Keep distinct solo, group, raid and dungeon performance profiles.
function S.farmContext(a)
 if a and a.mode then return a.mode end
 local counts,best,name={},0,'solo'
 for _,m in pairs(a and a.mobs or {}) do
  local mode=m.mode or m.context or 'solo'
  counts[mode]=(counts[mode] or 0)+m.count
 end
 for mode,n in pairs(counts) do
  if n>best or (n==best and mode<name) then best,name=n,mode end
 end
 return name
end
local function savedRatio(a,level,mode)
 if a.seconds<600 or a.kills<20 or S.farmContext(a)~=mode then return end
 local xp,expected,known,near,total=0,0,0,0,0
 for _,m in pairs(a.mobs) do
  total=total+m.count
  if math.abs(m.playerLevel-level)<=8 then near=near+m.count end
  known=known+m.known;xp=xp+m.base
  expected=expected+m.count*S.baseBenchmarks(m.playerLevel).good
 end
 if total==0 or known/total<.9 or near/total<.9 or xp<=0 then return end
 -- Normalize the observed run to the benchmark at its recorded level,
 -- not the currently projected yield of an old (possibly grey) farm.
 local originalGoal=expected/total
 return xp*3600/a.seconds/originalGoal
end
function S.benchmarks(level,mode)
 local b=S.baseBenchmarks(level)
 mode=mode or 'solo'
 local ratios={}
 local farms=S.db and S.db.farms or {}
 -- Latest 12 qualifying saved farms; current session never moves its own target.
 for i=#farms,1,-1 do
  local ratio=savedRatio(farms[i],level,mode)
  if ratio then ratios[#ratios+1]=ratio;if #ratios==12 then break end end
 end
 local count=#ratios
 local factor=1
 if count>=3 then
  table.sort(ratios)
  local mid=ratios[math.ceil(count*.75)]
  -- Shrink toward the default and bound how far a noisy sample can move it.
  local weight=math.min(.75,count/(count+5))
  factor=math.max(.8,math.min(1.35,1+(mid-1)*weight))
 end
 local override=S.db and S.db.benchmarkScale or 1
 for k,v in pairs(b) do b[k]=math.floor(v*factor*override+.5) end
 b.factor=factor;b.samples=count;b.mode=mode
 return b
end
function S.goal(level,mode) return S.benchmarks(level,mode).good end
function S.tier(rate,b)
 if rate>=b.excellent then return 'excellent'
 elseif rate>=b.good then return 'good'
 elseif rate>=b.decent then return 'decent'
 elseif rate<=b.poor then return 'poor'
 else return 'below' end
end
function S.record(a,k,xp,bonus,known)
 local level=k.playerLevel or 1
 local mob=k.name or 'Unknown creature'
 local id=table.concat({k.id or mob,k.level or '?',level,k.zone or a.zone,k.context or 'solo',k.mode or k.context or 'solo'},'|')
 local v=a.mobs[id] or {name=mob,level=k.level,playerLevel=level,zone=k.zone or a.zone,context=k.context,mode=k.mode,count=0,xp=0,base=0,known=0,x=k.x,y=k.y,map=k.map}
 v.count=v.count+1;v.xp=v.xp+xp;v.base=v.base+math.max(0,xp-(bonus or 0));v.known=v.known+(known and 1 or 0)
 a.mobs[id]=v;a.kills=a.kills+1;a.xp=a.xp+xp
end
function S.project(a,level,seconds)
 local xp,covered=0,0
 for _,v in pairs(a.mobs) do
  if v.playerLevel==level then xp=xp+v.base;covered=covered+v.known
  elseif v.level and S.model(v.playerLevel,v.level)>0 then
   xp=xp+v.base*S.model(level,v.level)/S.model(v.playerLevel,v.level);covered=covered+v.known
  elseif v.level and v.level<=S.gray(level) then covered=covered+v.known end
 end
 return xp*3600/math.max(1,seconds),covered/math.max(1,a.kills)
end
local function rankRow(a,level,live)
 local seconds=live and S.elapsed() or a.seconds
 local base,coverage=S.project(a,level,seconds)
 local measured=a.xp*3600/math.max(1,seconds)
 local name,count='Unknown creature',0
 local totals={}
 for _,m in pairs(a.mobs) do totals[m.name]=(totals[m.name] or 0)+m.count end
 for n,c in pairs(totals) do if c>count or (c==count and n<name) then name,count=n,c end end
 return {farm=a,name=name,seconds=seconds,kph=a.kills*3600/math.max(1,seconds),rate=base,measured=measured,coverage=coverage,live=live,mode=S.farmContext(a)}
end
local function rankBefore(a,b)
 if a.rate==b.rate then return a.farm.id<b.farm.id end
 return a.rate>b.rate
end
local function calculateSaved(level)
 local rows={}
 for _,a in ipairs(S.db.farms) do rows[#rows+1]=rankRow(a,level,false) end
 table.sort(rows,rankBefore)
 return rows
end
local history
function S.invalidateHistory() history=nil end
local function refreshHistory(level)
 local now=S.safe(GetTime) or 0
 local db=S.db
 local newClock=not history or history.db~=db or now<history.at or now>=history.nextAt
 if newClock or history.farms~=db.farms or history.count~=#db.farms or history.scale~=db.benchmarkScale then
  -- Opening starts the hourly clock. Saving/deleting updates the list immediately,
  -- but does not delay the next scheduled hourly refresh.
  local deadline=newClock and now+3600 or history.nextAt
  history={db=db,farms=db.farms,count=#db.farms,level=level,scale=db.benchmarkScale,at=now,nextAt=deadline,rows=calculateSaved(level),benchmarks={}}
 end
 return history
end
function S.cachedBenchmarks(level,mode)
 local h=refreshHistory(level)
 mode=mode or 'solo'
 if not h.benchmarks[mode] then h.benchmarks[mode]=S.benchmarks(h.level,mode) end
 return h.benchmarks[mode]
end
function S.rank(level,useCache)
 local saved=useCache and refreshHistory(level).rows or calculateSaved(level)
 local a=S.active()
 if not a or a.kills==0 then return saved end
 -- Insert the live row into already sorted saved rows, without reprojecting history.
 local r={};local live=rankRow(a,level,true);local placed=false
 for _,v in ipairs(saved) do
  if not placed and rankBefore(live,v) then r[#r+1]=live;placed=true end
  r[#r+1]=v
 end
 if not placed then r[#r+1]=live end
 return r
end
function S.eta(rate,left,rest)
 if rate<=0 then return end
 -- Rested XP pool is bonus XP; each bonus point replaces one base XP point while rested.
 return 3600*math.max(0,left-math.min(rest or 0,left/2))/rate
end

function S.forecast(level,ranked,mode)
 if level>=60 then return nil,'max level' end
 local active=S.active()
 if active then
  local rate,coverage=S.project(active,level,S.elapsed())
  if active.kills==0 or rate<=0 then return nil,'waiting for kills' end
  return rate,active.paused and 'paused farm' or 'current farm',coverage
 end
 -- Prefer reliable saved farms in the player's current play context.
 local fallback
 for _,r in ipairs(ranked or S.rank(level)) do
  if not r.live and r.rate>0 and r.coverage>=.8 and r.seconds>=60 and r.farm.kills>=5 then
   fallback=fallback or r
   if r.mode==mode then return r.rate,'best saved '..mode,r.coverage end
  end
 end
 if fallback then return fallback.rate,'best saved '..fallback.mode,fallback.coverage end
 return nil,'no reliable farm'
end
function S.remaining()
 local max=S.safe(UnitXPMax,'player');local current=S.safe(UnitXP,'player')
 if not S.num(max) or not S.num(current) or max<=0 then return end
 local rest=S.safe(GetXPExhaustion)
 return math.max(0,max-current),S.num(rest) and rest or 0
end
