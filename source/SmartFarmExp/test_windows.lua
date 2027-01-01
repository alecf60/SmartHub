-- Lightweight mock of frame API to exercise command dispatch and close persistence.
unpack=unpack or table.unpack
local objects,labels={},{}
local noop=function() end
local methods={}
function methods:SetScript(k,cb) self.scripts[k]=cb end
function methods:SetSize(w,h) self.w,self.h=w,h end
function methods:SetWidth(w) self.w=w end
function methods:SetHeight(h) self.h=h end
function methods:GetWidth() return self.w or 420 end
function methods:GetHeight() return self.h or 360 end
function methods:GetCenter() return rawget(self,'x') or 0,rawget(self,'y') or 0 end
function methods:SetPoint(point,relative,relativePoint,x,y) if point=='CENTER' and type(x)=='number' then self.x=x;self.y=y end end
function methods:SetText(t) self.text=t end
function methods:GetVerticalScrollRange() return 0 end
function methods:GetVerticalScroll() return 0 end
function methods:Show() self.shown=true;if self.scripts.OnShow then self.scripts.OnShow(self) end end
function methods:Hide() self.shown=false end
function methods:SetShown(v) self.shown=v end
local function object(name)
 local o=setmetatable({scripts={},shown=true},{__index=function(_,k) return methods[k] or noop end})
 if name then _G[name]=o end
 objects[#objects+1]=o
 return o
end
function methods:CreateTexture() return object() end
function methods:CreateFontString() local o=object();labels[#labels+1]=o;return o end
CreateFrame=function(_,name) return object(name) end
UIParent=object()
StaticPopupDialogs={};SlashCmdList={};YES='Yes';NO='No'
UnitLevel=function() return 44 end
UnitXP=function() return 11800 end
UnitXPMax=function() return 111800 end
GetXPExhaustion=function() return 0 end
local function test(order)
 local exp={db={farms={},nextID=1}}
 assert(loadfile('source/SmartFarmExp/Core.lua'))('SmartFarmExp',exp)
 exp.context=function() return 'solo' end
 exp.active=function() return nil end
 exp.elapsed=function() return 0 end
 local gold={db={farms={},nextID=1},active=function() return nil end,scanning=function() return false end,market=function() return {prices={}} end,rank=function() return {} end}
 for _,which in ipairs(order) do
  if which=='gold' then assert(loadfile('source/SmartFarmGold/SmartFarmGold.lua'))('SmartFarmGold',gold)
  else assert(loadfile('source/SmartFarmExp/SmartFarmExp.lua'))('SmartFarmExp',exp) end
 end
 local g,e=SmartFarmGoldWindow,SmartFarmExpWindow
 g:Hide();e:Hide()
 SlashCmdList.SMARTFARMGOLD();assert(g.shown and not e.shown)
 g:Hide();SlashCmdList.SMARTFARMEXP('');assert(e.shown and not g.shown)
 e:Hide();SlashCmdList.SMARTFARMBOTH();assert(g.shown and e.shown)
 assert(SLASH_SMARTFARMGOLD1=='/sfg' and SLASH_SMARTFARMEXP1=='/sfe' and SLASH_SMARTFARMBOTH1=='/sf')
 g.x,g.y,g.w,g.h=-200,80,450,370;e.x,e.y,e.w,e.h=250,60,470,400
 g.CloseButton.scripts.OnClick();e.CloseButton.scripts.OnClick()
 assert(gold.db.position.x==-200 and gold.db.position.w==450 and gold.db.position.h==370 and gold.db.shown==false)
 assert(exp.db.position.x==250 and exp.db.position.w==470 and exp.db.position.h==400 and exp.db.shown==false)
 SlashCmdList.SMARTFARMBOTH();assert(g.shown and e.shown and gold.db.shown and exp.db.shown)
 exp.db.farms={{id=1,kills=100,xp=10000,seconds=600,zone='Zone',mobs={m={name='Mob',level=44,playerLevel=44,count=100,known=100,xp=10000,base=10000,context='solo'}}}}
 exp.refresh()
 local title,value
 for _,label in ipairs(labels) do if label.text=='Time to level:' then title=true elseif type(label.text)=='string' and label.text:find('best saved solo',1,true) then value=true end end
 assert(title and value)
end
test({'gold','exp'});test({'exp','gold'})
print('Independent slash commands, both-window dispatch in either load order, close position/size persistence and main ETA passed')
