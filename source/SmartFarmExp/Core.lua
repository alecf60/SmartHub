local _,S=...
local function readable(v) return not (issecretvalue and issecretvalue(v)) and (not canaccessvalue or canaccessvalue(v)) end
function S.safe(fn,...)
 if type(fn)~='function' then return end
 local ok,a,b,c,d=pcall(fn,...);if ok then return a,b,c,d end
end
function S.num(v) return readable(v) and type(v)=='number' and v==v and v>=0 and v<math.huge end
function S.str(v) return readable(v) and type(v)=='string' end
function S.init()
 SmartFarmExpDB=type(SmartFarmExpDB)=='table' and SmartFarmExpDB or {}
 local key=S.safe(UnitGUID,'player');if not S.str(key) then return end
 SmartFarmExpDB.characters=SmartFarmExpDB.characters or {}
 local t=SmartFarmExpDB.characters
 if not t[key] then
  local old=SmartFarmGoldDB or SmartFarmDB
  local source=type(old)=='table' and old.characters and old.characters[key]
  local pos=source and source.position
  t[key]={farms={},nextID=1,position=pos and {x=pos.x,y=pos.y,w=pos.w,h=pos.h} or nil,shown=source and source.shown}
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
function S.goal(level)
 -- User's 40k/h example anchored at 44; adjustable per-character.
 return (S.db and S.db.goal44 or 40000)*(45+5*level)/265
end
function S.record(a,k,xp,bonus,known)
 local level=k.playerLevel or 1
 local mob=k.name or 'Unknown creature'
 local id=table.concat({k.id or mob,k.level or '?',level,k.zone or a.zone,k.context or 'solo'},'|')
 local v=a.mobs[id] or {name=mob,level=k.level,playerLevel=level,zone=k.zone or a.zone,context=k.context,count=0,xp=0,base=0,known=0,x=k.x,y=k.y,map=k.map}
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
function S.rank(level)
 local r={}
 local function add(a,live)
  local seconds=live and S.elapsed() or a.seconds
  local base,coverage=S.project(a,level,seconds)
  local measured=a.xp*3600/math.max(1,seconds)
  local name,count='Unknown creature',0
  local totals={}
  for _,m in pairs(a.mobs) do totals[m.name]=(totals[m.name] or 0)+m.count end
  for n,c in pairs(totals) do if c>count or (c==count and n<name) then name,count=n,c end end
  r[#r+1]={farm=a,name=name,seconds=seconds,kph=a.kills*3600/math.max(1,seconds),rate=base,measured=measured,coverage=coverage,live=live}
 end
 for _,a in ipairs(S.db.farms) do add(a,false) end
 local a=S.active();if a and a.kills>0 then add(a,true) end
 table.sort(r,function(a,b) if a.rate==b.rate then return a.farm.id<b.farm.id end return a.rate>b.rate end)
 return r
end
function S.eta(rate,left,rest)
 if rate<=0 then return end
 -- Rested XP pool is bonus XP; each bonus point replaces one base XP point while rested.
 return 3600*math.max(0,left-math.min(rest or 0,left/2))/rate
end
