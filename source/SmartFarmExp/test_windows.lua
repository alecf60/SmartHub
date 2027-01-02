-- Lightweight mock of frame API to exercise command dispatch and close persistence.
unpack=unpack or table.unpack
local objects,labels={},{}
local noop=function() end
local methods={}
function methods:SetScript(k,cb) self.scripts[k]=cb end
function methods:SetSize(w,h) self.w,self.h=w,h end
function methods:SetScale(s) self.scale=s end
function methods:SetAlpha(a) self.alpha=a end
function methods:SetValue(v) self.value=v;if self.scripts.OnValueChanged then self.scripts.OnValueChanged(self,v) end end
function methods:SetResizeBounds(...) self.bounds={...} end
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
function methods:IsShown() return self.shown~=false end
function methods:SetShown(v) self.shown=v end
local function object(name,parent)
 local o=setmetatable({scripts={},shown=true,parent=parent},{__index=function(_,k) return methods[k] or noop end})
 if name then _G[name]=o end
 objects[#objects+1]=o
 return o
end
function methods:CreateTexture() return object(nil,self) end
function methods:CreateFontString() local o=object(nil,self);labels[#labels+1]=o;return o end
CreateFrame=function(_,name,parent) return object(name,parent) end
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
 local gold={db={farms={},nextID=1},minimumMinutes=function(db) return db.minimumFarmMinutes or 15 end,active=function() return nil end,scanning=function() return false end,market=function() return {prices={}} end,rank=function() return {} end,cachedRank=function() return {} end}
 for _,which in ipairs(order) do
  if which=='gold' then assert(loadfile('source/SmartFarmGold/SmartFarmGold.lua'))('SmartFarmGold',gold)
  else assert(loadfile('source/SmartFarmExp/SmartFarmExp.lua'))('SmartFarmExp',exp) end
 end
 local g,e=SmartFarmGoldWindow,SmartFarmExpWindow
 g:Hide();e:Hide()
 local oldGoldRank,oldExpRank=gold.cachedRank,exp.rank
 gold.cachedRank=function() error('Hidden Gold history refreshed') end
 exp.rank=function() error('Hidden XP history refreshed') end
 gold.refresh();exp.refresh()
 gold.cachedRank,exp.rank=oldGoldRank,oldExpRank
 SlashCmdList.SMARTFARMGOLD('settings');assert(SmartFarmGoldSettings.shown and not SmartFarmExpSettings.shown and not g.shown)
 SlashCmdList.SMARTFARMEXP('settings');assert(SmartFarmExpSettings.shown and not e.shown)
 for _,testCase in ipairs({{SmartFarmGoldSettings,g,gold},{SmartFarmExpSettings,e,exp}}) do
  local panel,root,ns=testCase[1],testCase[2],testCase[3]
  local sliderList,buttons={},{}
  for _,o in ipairs(objects) do
   if o.parent==panel and o.scripts.OnValueChanged then sliderList[#sliderList+1]=o end
   if o.parent==panel and type(rawget(o,'minutes'))=='number' then buttons[o.minutes]=o end
  end
  assert(#sliderList==2 and buttons[5] and buttons[30])
  buttons[5].scripts.OnClick();assert(ns.db.minimumFarmMinutes==5 and buttons[5].mark.shown and not buttons[30].mark.shown)
  buttons[30].scripts.OnClick();assert(ns.db.minimumFarmMinutes==30 and buttons[30].mark.shown and not buttons[5].mark.shown)
  local body
  for _,o in ipairs(objects) do if o.parent==root then body=o;break end end
  local background,heading
  for _,o in ipairs(objects) do if o.parent==body and rawget(o,'alpha')==1 then background=o;break end end
  for _,o in ipairs(labels) do if o.text=='SmartFarmGold' or o.text=='SmartFarmExp' then if o.parent and o.parent.parent==body then heading=o;break end end end
  assert(background and heading)
  sliderList[1]:SetValue(20);assert(ns.db.backgroundOpacity==.2 and background.alpha==.2 and heading.alpha==1)
  sliderList[2]:SetValue(50);assert(ns.db.windowOpacity==.5 and root.alpha==.5 and background.alpha==.2 and heading.alpha==1)
  assert(rawget(panel,'alpha')==nil or panel.alpha==1)
  sliderList[2]:SetValue(100);assert(root.alpha==1 and background.alpha==.2)
  panel:Hide()
 end
 for _,root in ipairs({g,e}) do
  local body
  for _,obj in ipairs(objects) do if obj.parent==root then body=obj;break end end
  assert(body and root.bounds[1]==150 and root.bounds[2]==150)
  for _,size in ipairs({{420,360,1},{300,240,1},{600,150,.625},{150,600,.5},{150,150,.5},{420,360,1}}) do
   root:SetSize(size[1],size[2]);root.scripts.OnSizeChanged()
   assert(math.abs(body.scale-size[3])<.0001)
   assert(math.abs(body.w*body.scale-size[1])<.0001 and math.abs(body.h*body.scale-size[2])<.0001)
   assert(body.w>=300 and body.h>=240)
  end
 end
 g:Hide();e:Hide()
 SlashCmdList.SMARTFARMGOLD();assert(g.shown and not e.shown)
 g:Hide();SlashCmdList.SMARTFARMEXP('');assert(e.shown and not g.shown)
 e:Hide();SlashCmdList.SMARTFARMBOTH();assert(g.shown and e.shown)
 assert(SLASH_SMARTFARMGOLD1=='/sfg' and SLASH_SMARTFARMEXP1=='/sfe' and SLASH_SMARTFARMBOTH1=='/sf')
 g.x,g.y,g.w,g.h=-200,80,150,370;e.x,e.y,e.w,e.h=250,60,470,150
 g.CloseButton.scripts.OnClick();e.CloseButton.scripts.OnClick()
 assert(gold.db.position.x==-200 and gold.db.position.w==150 and gold.db.position.h==370 and gold.db.shown==false)
 assert(exp.db.position.x==250 and exp.db.position.w==470 and exp.db.position.h==150 and exp.db.shown==false)
 SlashCmdList.SMARTFARMBOTH();assert(g.shown and e.shown and gold.db.shown and exp.db.shown)
 exp.db.farms={{id=1,kills=100,xp=10000,seconds=600,zone='Zone',mobs={m={name='Mob',level=44,playerLevel=44,count=100,known=100,xp=10000,base=10000,context='solo'}}}}
 exp.refresh()
 local title,value
 for _,label in ipairs(labels) do if label.text=='Time to level:' then title=true elseif type(label.text)=='string' and label.text:find('best saved solo',1,true) then value=true end end
 assert(title and value)
end
test({'gold','exp'});test({'exp','gold'})
print('Independent slash commands, both-window dispatch in either load order, close position/size persistence and main ETA passed')
