-- Mock the UI to ensure the live panel exists outside the scroll list and
-- responds to the normal one-second frame update, including a final reading.
unpack=unpack or table.unpack
local labels={}
local noop=function() end
local methods={}
function methods:SetScript(k,cb) self.scripts[k]=cb end
function methods:SetSize(w,h) self.w,self.h=w,h end
function methods:SetWidth(w) self.w=w end
function methods:SetHeight(h) self.h=h end
function methods:GetWidth() return rawget(self,'w') or 420 end
function methods:GetHeight() return rawget(self,'h') or 360 end
function methods:GetVerticalScrollRange() return 0 end
function methods:GetVerticalScroll() return 0 end
function methods:SetText(t) self.text=t end
function methods:SetShown(v) self.shown=v end
function methods:Hide() self.shown=false end
function methods:IsShown() return self.shown~=false end
function methods:Show() self.shown=true end
local function object(name,parent)
 local o=setmetatable({scripts={},parent=parent},{__index=function(_,k) return methods[k] or noop end})
 if name then _G[name]=o end
 return o
end
function methods:CreateTexture() return object(nil,self) end
function methods:CreateFontString() local o=object(nil,self);labels[#labels+1]=o;return o end
CreateFrame=function(_,name,parent) return object(name,parent) end
UIParent=object();StaticPopupDialogs={};SlashCmdList={};YES='Yes';NO='No'
local SF={db={farms={},nextID=1}}
assert(loadfile('source/SmartFarmGold/Core.lua'))('SmartFarmGold',SF)
local a,elapsed,c,casualElapsed,clicks,resets
SF.active=function() return a end
SF.elapsed=function() return elapsed end
SF.scanning=function() return false end
SF.casual=function() return c end
SF.casualElapsed=function() return casualElapsed end
clicks,resets=0,0
SF.casualToggle=function()
 clicks=clicks+1
 if not c then c={coin=0,items={},valueRevision=0,runningSince=0};casualElapsed=0
 elseif c.runningSince then c.runningSince=nil else c.runningSince=0 end
 SF.refresh()
end
SF.casualReset=function() resets=resets+1;c.coin=0;casualElapsed=0;SF.refresh() end
GameTooltip=setmetatable({},{__index=function() return noop end})
assert(loadfile('source/SmartFarmGold/SmartFarmGold.lua'))('SmartFarmGold',SF)
local function label(text)
 for _,l in ipairs(labels) do if l.text==text then return l end end
end
SF.refresh()
assert(label('Start casual meter') and label('--'))
a={coin=10000,items={},kills=1,valueRevision=0};elapsed=60
SmartFarmGoldWindow.scripts.OnUpdate(nil,1)
local title=assert(label('Live gold / hour'));local value=assert(label('60g 00s 00c/hr'))
assert(title.parent==value.parent and title.parent.parent.parent==SmartFarmGoldWindow)
local panel=title.parent;panel.scripts.OnClick(panel,'LeftButton');panel.scripts.OnClick(panel,'RightButton');assert(clicks==0 and resets==0)
elapsed=120;SmartFarmGoldWindow.scripts.OnUpdate(nil,1);assert(value.text=='30g 00s 00c/hr')
a.coin=20000;SmartFarmGoldWindow.scripts.OnUpdate(nil,1);assert(value.text=='60g 00s 00c/hr')
SF.db.lastLive=SF.liveStats(a,elapsed,SF.market());a=nil
SF.refresh();assert(title.text=='Last gold / hour' and value.text=='60g 00s 00c/hr')
panel.scripts.OnClick(panel,'LeftButton');assert(clicks==1 and title.text=='Casual gold / hour')
c.coin=10000;casualElapsed=60;SmartFarmGoldWindow.scripts.OnUpdate(nil,1);assert(value.text=='60g 00s 00c/hr')
panel.scripts.OnClick(panel,'LeftButton');assert(clicks==2 and title.text=='Casual paused / hr')
panel.scripts.OnClick(panel,'RightButton');assert(resets==1 and value.text=='0g 00s 00c/hr')
print('Main-window live meter, one-second updates, stopped session display and casual click controls passed')
