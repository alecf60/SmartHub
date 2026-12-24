-- Mock login, alternate Bagnon frame pools, late bank, profile changes, and native UI.
local frames, timers, time, combat = {}, {}, 0, false
local function noop() end
local function object(name,parent)
  local o={name=name,parent=parent,shown=true,children={},scripts={},points=0}
  function o:GetName() return self.name end
  function o:IsShown() return self.shown end
  function o:IsVisible() return self.shown and (not self.parent or self.parent:IsVisible()) end
  function o:Show() self.shown=true; if self.scripts.OnShow then self.scripts.OnShow(self) end end
  function o:Hide() self.shown=false end
  function o:SetScript(k,v) self.scripts[k]=v end
  function o:HookScript(k,v) local old=self.scripts[k]; self.scripts[k]=function(...) if old then old(...) end; v(...) end end
  function o:SetPoint() self.points=self.points+1 end
  function o:ClearAllPoints() self.points=0 end
  function o:GetNumPoints() return self.points end
  function o:SetChecked(v) self.checked=v end
  function o:GetChecked() return self.checked end
  function o:CreateTexture() return object() end
  for _,k in ipairs({"SetSize","RegisterForClicks","SetAllPoints","SetColorTexture","SetTexture","SetHighlightTexture","SetPushedTexture","RegisterEvent"}) do o[k]=noop end
  if parent then parent.children[#parent.children+1]=o end
  return o
end
function CreateFrame(_,name,parent)
  local o=object(name,parent); frames[#frames+1]=o
  if name then _G[name]=o end
  return o
end
function EnumerateFrames(previous)
  if not previous then return frames[1] end
  for i,f in ipairs(frames) do if f==previous then return frames[i+1] end end
end
function GetTime() return time end
function InCombatLockdown() return combat end
function GetBuildInfo() return "1.16","16001" end
function GetContainerNumSlots() return 0 end
function GetCursorInfo() end
C_EquipmentSet={GetEquipmentSetIDs=function() error("alt equipment data not ready") end,GetItemIDs=noop}
C_Timer={After=function(delay,fn) timers[#timers+1]={time+delay,fn} end}
SlashCmdList={}
function hooksecurefunc(...) end
function advance(target)
  for _=1,1000 do
    local index,min
    for i,v in ipairs(timers) do if v[1]<=target and (not min or v[1]<min) then index,min=i,v[1] end end
    if not index then time=target;return end
    local v=table.remove(timers,index);time=v[1];v[2]()
  end
  error("timer loop")
end
local function bagnon(name,id)
  local f=CreateFrame("Frame",name); f.id=id
  local original=object()
  function f:GetExtraButtons() return {original} end
  function f:Layout() for _,b in ipairs(self:GetExtraButtons()) do b:SetPoint(); b:Show() end end
  function f:IsCached() return self.cached end
  return f
end
local function button(f)
  local result
  for _,b in ipairs(f.children) do
    if b.scripts.OnClick and b:IsShown() and b.GetNumPoints and b:GetNumPoints()>0 then result=result or b end
  end
  assert(result,"missing sort button: "..tostring(f.name))
  return result
end
local S={}
assert(loadfile('source/SmartSort/SmartSort.lua'))('SmartSort',S)
assert(loadfile('source/SmartSort/Settings.lua'))('SmartSort',S)
local ev=frames[1].scripts.OnEvent
-- No per-character initialization dependency. Account preferences survive.
SmartSortDB={rules={[123]="keep"},auto=false,silentSort=false}
ev(nil,"PLAYER_LOGIN")
assert(S.GetDB()==SmartSortDB and S.GetDB().rules[123]=="keep")
assert(SlashCmdList.SMARTSORT)
advance(5)
local calls={}
S.Request=function(_,_,kind) calls[#calls+1]=kind end
S.Toggle=function() calls[#calls+1]="settings" end
local inv=bagnon("BagnonFrame42","inventory")
ev(nil,"BAG_OPEN")
advance(7)
local sort=button(inv)
assert(#inv:GetExtraButtons()==3)
sort.scripts.OnClick(sort,"LeftButton"); assert(calls[#calls]=="inventory")
sort.scripts.OnClick(sort,"RightButton"); assert(calls[#calls]=="settings")
inv.cached=true; local n=#calls; sort.scripts.OnClick(sort,"LeftButton"); assert(#calls==n); inv.cached=false
S.Attach(); S.Attach(); assert(#inv:GetExtraButtons()==3)
-- The direct provider may return an ordinary frame without a numeric [0] key.
local bank=bagnon("AltCustomBank","bank")
Bagnon={Frames={Get=function(_,kind) return kind=="bank" and bank or inv end}}
ev(nil,"BANKFRAME_OPENED"); advance(9)
local bankSort=button(bank)
assert(#bank:GetExtraButtons()==2)
bankSort.scripts.OnClick(bankSort,"LeftButton"); assert(calls[#calls]=="bank")
bank.cached=true; n=#calls; bankSort.scripts.OnClick(bankSort,"LeftButton"); assert(#calls==n);bank.cached=false
-- Profile resets menu provider; no duplicated buttons.
inv.GetExtraButtons=function() return {} end
S.Attach(); assert(#inv:GetExtraButtons()==2)
-- New profile with Bagnon disabled uses stock panels.
inv:Hide();bank:Hide();Bagnon=nil
local native=CreateFrame("Frame","ContainerFrame1"); function native:GetID() return 0 end
local nativeBank=CreateFrame("Frame","BankFrame")
S.Attach()
button(native).scripts.OnClick(button(native),"LeftButton"); assert(calls[#calls]=="inventory")
button(nativeBank).scripts.OnClick(button(nativeBank),"LeftButton"); assert(calls[#calls]=="bank")
-- A recycled native window ceases being a backpack.
function native:GetID() return 3 end
S.Attach(); assert(not native.children[1]:IsShown())
-- A delayed Bagnon frame that cannot use GetExtraButtons still gets a button.
local legacy=CreateFrame("Frame","BagnonInventory89"); legacy.id="inventory"
combat=true; ev(nil,"BAG_OPEN"); advance(11);assert(#legacy.children==0)
combat=false;ev(nil,"PLAYER_REGEN_ENABLED");advance(12)
button(legacy).scripts.OnClick(button(legacy),"LeftButton"); assert(calls[#calls]=="inventory")
print("Account initialization, delayed frames, menu reset, cached views, native UI, combat and button scope checks passed")
