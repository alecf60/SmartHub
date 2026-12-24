local _, S = ...
local panel, refresh, installed
local autoButtons={}
local info=C_Item and C_Item.GetItemInfo or GetItemInfo
local function text(parent,font,value)
  local t=parent:CreateFontString(nil,"OVERLAY",font or "GameFontNormal")
  t:SetText(value or ""); return t
end
local function button(parent,label,w,h,click)
  local b=CreateFrame("Button",nil,parent,"UIPanelButtonTemplate")
  b:SetSize(w,h); b:SetText(label); b:SetScript("OnClick",click); return b
end
local function border(parent,edge,shade)
  if parent.SetBackdrop then
    parent:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8",edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",
      edgeSize=12,insets={left=3,right=3,top=3,bottom=3}})
    parent:SetBackdropColor(.045,.055,.06,shade or .95)
    parent:SetBackdropBorderColor(unpack(edge or {.38,.35,.28,1}))
  end
end
local function cursorID()
  local k,id,link=GetCursorInfo()
  if k~="item" then return nil end
  return tonumber(id) or (link and tonumber(link:match("item:(%d+)")))
end
local function createPanel()
  local f=CreateFrame("Frame","SmartSortWindow",UIParent,BackdropTemplateMixin and "BackdropTemplate" or nil)
  f:SetSize(660,500); f:SetPoint("CENTER"); f:SetFrameStrata("DIALOG")
  f:SetClampedToScreen(true); f:SetMovable(true); f:EnableMouse(true)
  border(f,{.64,.51,.30,1},.98)
  local header=CreateFrame("Frame",nil,f)
  header:SetPoint("TOPLEFT",9,-9); header:SetPoint("TOPRIGHT",-9,-9); header:SetHeight(48)
  header:EnableMouse(true); header:RegisterForDrag("LeftButton")
  header:SetScript("OnDragStart",function() f:StartMoving() end)
  header:SetScript("OnDragStop",function() f:StopMovingOrSizing() end)
  local emblem=header:CreateTexture(nil,"ARTWORK"); emblem:SetSize(34,34); emblem:SetPoint("LEFT",9,0)
  emblem:SetTexture("Interface\\Icons\\INV_Misc_Bag_08")
  local title=text(header,"GameFontNormalLarge","SmartSort"); title:SetPoint("LEFT",emblem,"RIGHT",12,7)
  local sub=text(header,"GameFontHighlightSmall","Inventory organization"); sub:SetPoint("LEFT",title,"LEFT",0,-19)
  local close=CreateFrame("Button",nil,f,"UIPanelCloseButton"); close:SetPoint("TOPRIGHT",-4,-4)
  local line=f:CreateTexture(nil,"ARTWORK"); line:SetColorTexture(.55,.44,.26,.65)
  line:SetPoint("TOPLEFT",20,-62); line:SetPoint("TOPRIGHT",-20,-62); line:SetHeight(1)
  local auto=CreateFrame("CheckButton",nil,f,"UICheckButtonTemplate")
  auto:SetPoint("TOPLEFT",19,-73); auto:SetSize(26,26)
  local autoLabel=text(f,"GameFontNormal","Automatic loot placement"); autoLabel:SetPoint("LEFT",auto,"RIGHT",4,0)
  local autoHint=text(f,"GameFontDisableSmall","New loot is stacked and moved into its appropriate group.")
  autoHint:SetPoint("TOPLEFT",autoLabel,"BOTTOMLEFT",0,-3)
  auto:SetScript("OnClick",function(self) S.SetAuto(self:GetChecked()) end)
  local silent=CreateFrame("CheckButton",nil,f,"UICheckButtonTemplate")
  silent:SetPoint("TOPLEFT",19,-108); silent:SetSize(24,24)
  local silentLabel=text(f,"GameFontNormal","Silent sorting"); silentLabel:SetPoint("LEFT",silent,"RIGHT",4,0)
  silent:SetScript("OnClick",function(self) local db=S.GetDB(); if db then db.silentSort=not not self:GetChecked() end end)
  silent:SetScript("OnEnter",function(self)
    GameTooltip:SetOwner(self,"ANCHOR_TOP"); GameTooltip:SetText("Silent sorting")
    GameTooltip:AddLine("Suppress item pickup/drop sounds during SmartSort moves only.",1,1,1,true); GameTooltip:Show()
  end)
  silent:SetScript("OnLeave",function() GameTooltip:Hide() end)
  local search=CreateFrame("EditBox",nil,f,"InputBoxTemplate"); search:SetSize(205,24)
  search:SetPoint("TOPRIGHT",-25,-78); search:SetAutoFocus(false)
  search:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
  local placeholder=text(f,"GameFontDisableSmall","Filter item preferences")
  placeholder:SetPoint("LEFT",search,"LEFT",7,0)
  local columns={}
  for i,rule in ipairs({"keep","sell"}) do
    local color=rule=="keep" and {.24,.63,.35,1} or {.69,.48,.23,1}
    local col=CreateFrame("Frame",nil,f,BackdropTemplateMixin and "BackdropTemplate" or nil)
    col:SetSize(304,300); col:SetPoint("TOPLEFT",i==1 and 21 or 335,-145)
    border(col,color)
    local title=text(col,"GameFontNormalLarge",rule=="keep" and "Keep List" or "Sell List")
    title:SetTextColor(color[1]+.15,color[2]+.12,color[3]+.10); title:SetPoint("TOPLEFT",13,-13)
    local count=text(col,"GameFontHighlightSmall","0 items"); count:SetPoint("TOPRIGHT",-13,-17)
    local hint=text(col,"GameFontDisableSmall",rule=="keep" and "Bottom of bags" or "Top of bags; does not sell")
    hint:SetPoint("TOPLEFT",13,-36)
    local scroll=CreateFrame("ScrollFrame",nil,col,"UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT",10,-57); scroll:SetSize(265,180)
    local child=CreateFrame("Frame",nil,scroll); child:SetSize(265,180); scroll:SetScrollChild(child)
    local drop=CreateFrame("Button",nil,col,BackdropTemplateMixin and "BackdropTemplate" or nil)
    drop:SetPoint("BOTTOMLEFT",10,10); drop:SetPoint("BOTTOMRIGHT",-10,10); drop:SetHeight(43); border(drop,color,.8)
    local dropTitle=text(drop,"GameFontHighlight","Drop item here")
    dropTitle:SetPoint("CENTER",0,7)
    local dropSub=text(drop,"GameFontDisableSmall","Applies to all copies")
    dropSub:SetPoint("CENTER",0,-8)
    local function assign()
      local id=cursorID()
      if id then
        ClearCursor()
        S.SetRule(id,rule)
      end
    end
    drop:SetScript("OnReceiveDrag",assign); drop:SetScript("OnClick",assign)
    col:EnableMouse(true); col:SetScript("OnReceiveDrag",assign)
    drop:SetScript("OnEnter",function(self) if self.SetBackdropColor then self:SetBackdropColor(.11,.15,.12,1) end end)
    drop:SetScript("OnLeave",function(self) if self.SetBackdropColor then self:SetBackdropColor(.045,.055,.06,.8) end end)
    columns[rule]={child=child,rows={},count=count,scroll=scroll}
  end
  local state=text(f,"GameFontDisableSmall",""); state:SetPoint("BOTTOMLEFT",24,19)
  state:SetWidth(315); state:SetJustifyH("LEFT"); state:SetWordWrap(false)
  local sort=button(f,"Sort Bags",125,29,function() S.Request(true,true,"inventory") end); sort:SetPoint("BOTTOMRIGHT",-23,13)
  local reverse=button(f,"Reverse Order",126,29,function() S.Reverse() end); reverse:SetPoint("RIGHT",sort,"LEFT",-8,0)
  reverse:SetScript("OnEnter",function(self)
    GameTooltip:SetOwner(self,"ANCHOR_TOP"); GameTooltip:SetText("Reverse displayed bag direction")
    GameTooltip:AddLine("Use only if your bag layout is reversed.",1,1,1); GameTooltip:Show()
  end)
  reverse:SetScript("OnLeave",function() GameTooltip:Hide() end)
  refresh=function()
    local db=S.GetDB(); if not db then return end
    local query=search:GetText():lower(); placeholder:SetShown(query=="")
    auto:SetChecked(db.auto)
    silent:SetChecked(db.silentSort)
    for rule,col in pairs(columns) do
      local ids,total={},0
      for id,v in pairs(db.rules) do
        if v==rule then
          total=total+1
          local name=info(id) or ("Item "..id)
          if query=="" or name:lower():find(query,1,true) or tostring(id):find(query,1,true) then
            ids[#ids+1]={id=id,name=name}
          end
        end
      end
      table.sort(ids,function(a,b) if a.name==b.name then return a.id<b.id end return a.name<b.name end)
      col.count:SetText(total..(total==1 and " item" or " items"))
      for _,r in ipairs(col.rows) do r:Hide() end
      for i,item in ipairs(ids) do
        local r=col.rows[i]
        if not r then
          r=CreateFrame("Frame",nil,col.child); r:SetSize(265,29); r:SetPoint("TOPLEFT",0,-(i-1)*29)
          r:EnableMouse(true)
          local bg=r:CreateTexture(nil,"BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(.7,.7,.7,i%2==0 and .045 or .015)
          r.icon=r:CreateTexture(nil,"ARTWORK"); r.icon:SetSize(23,23); r.icon:SetPoint("LEFT",3,0)
          r.icon:SetTexCoord(.08,.92,.08,.92)
          r.label=text(r,"GameFontHighlightSmall",""); r.label:SetPoint("LEFT",r.icon,"RIGHT",7,0)
          r.label:SetWidth(172); r.label:SetJustifyH("LEFT"); r.label:SetWordWrap(false)
          r.switch=button(r,rule=="keep" and ">" or "<",23,23,function() S.SetRule(r.id,rule=="keep" and "sell" or "keep") end)
          r.switch:SetPoint("RIGHT",-26,0)
          r.remove=button(r,"X",23,23,function() S.SetRule(r.id,nil) end); r.remove:SetPoint("RIGHT",0,0)
          r:SetScript("OnEnter",function(self)
            GameTooltip:SetOwner(self,"ANCHOR_RIGHT"); GameTooltip:SetHyperlink("item:"..self.id); GameTooltip:Show()
          end)
          r:SetScript("OnLeave",function() GameTooltip:Hide() end)
          col.rows[i]=r
        end
        r.id=item.id
        local name,_,quality,_,_,_,_,_,_,icon=info(item.id)
        r.icon:SetTexture(icon or 134400); r.label:SetText(name or item.name)
        if quality and GetItemQualityColor then
          local red,green,blue=GetItemQualityColor(quality); r.label:SetTextColor(red,green,blue)
        else r.label:SetTextColor(1,1,1) end
        r:Show()
      end
      col.child:SetHeight(math.max(180,#ids*29))
    end
    local status=S.Status(); state:SetText(status)
  end
  search:SetScript("OnTextChanged",refresh)
  f:SetScript("OnShow",refresh); f:Hide()
  tinsert(UISpecialFrames,"SmartSortWindow"); panel=f
end
function S.RefreshUI()
  local db=S.GetDB(); if db then for _,b in pairs(autoButtons) do b:SetChecked(db.auto) end end
  if panel and panel:IsShown() then refresh() end
end
function S.Toggle()
  if not panel then createPanel() end
  if panel:IsShown() then panel:Hide() else panel:Show() end
end
local function makeBagButton(f,kind)
  local b=CreateFrame("Button",nil,f)
  b:SetSize(20,20); b:RegisterForClicks("LeftButtonUp","RightButtonUp")
  local bg=b:CreateTexture(nil,"BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(.12,.085,.035,1)
  local edge=b:CreateTexture(nil,"ARTWORK"); edge:SetAllPoints(); edge:SetTexture("Interface\\Buttons\\UI-Quickslot2")
  local function bar(x,y,w,h,r,g,bl)
    local t=b:CreateTexture(nil,"OVERLAY"); t:SetPoint("TOPLEFT",x,-y); t:SetSize(w,h); t:SetColorTexture(r,g,bl,1)
  end
  -- Three descending bars and a distinct downward arrow, not another bag.
  bar(3,4,8,2,1,.78,.31); bar(3,8,6,2,1,.78,.31); bar(3,12,4,2,1,.78,.31)
  bar(14,4,2,10,1,.85,.45); bar(12,12,6,2,1,.85,.45); bar(13,14,4,2,1,.85,.45); bar(14,16,2,1,1,.85,.45)
  b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square","ADD")
  b:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
  b:SetScript("OnClick",function(_,key)
    if key=="RightButton" then S.Toggle()
    else
      -- Browsing another character's cached Bagnon bags/bank is read-only.
      if type(f.IsCached)=="function" then
        local ok,cached=pcall(f.IsCached,f)
        if not ok or cached then return end
      end
      S.Request(true,true,kind)
    end
  end)
  b:SetScript("OnEnter",function(self)
    GameTooltip:SetOwner(self,"ANCHOR_TOP"); GameTooltip:SetText("SmartSort")
    GameTooltip:AddLine(kind=="bank" and "Left-click: sort bank" or "Left-click: sort bags",1,1,1)
    GameTooltip:AddLine("Right-click: settings",1,1,1); GameTooltip:Show()
  end)
  b:SetScript("OnLeave",function() GameTooltip:Hide() end)
  return b
end
local attached={}
local function makeAuto(f)
  local auto=CreateFrame("CheckButton",nil,f,"UICheckButtonTemplate"); auto:SetSize(20,20)
  auto:SetScript("OnClick",function(self) S.SetAuto(self:GetChecked()) end)
  auto:SetScript("OnEnter",function(self) GameTooltip:SetOwner(self,"ANCHOR_TOP"); GameTooltip:SetText("SmartSort: automatic loot placement"); GameTooltip:AddLine("Check to automatically sort incoming items.",1,1,1,true); GameTooltip:Show() end)
  auto:SetScript("OnLeave",function() GameTooltip:Hide() end)
  autoButtons[f]=auto; local db=S.GetDB(); if db then auto:SetChecked(db.auto) end
  return auto
end
local function anchorOutside(f,entry)
  local b,auto=entry.button,entry.auto
  b:ClearAllPoints(); b:SetPoint("BOTTOMLEFT",f,"TOPLEFT",4,1); b:Show()
  if auto then auto:ClearAllPoints(); auto:SetPoint("LEFT",b,"RIGHT",2,0); auto:Show() end
end
local function layout(f,entry)
  if entry.native or not entry.wrapper then anchorOutside(f,entry); return end
  -- Reinstall if a profile change replaces the extra-button provider.
  if f.GetExtraButtons~=entry.wrapper then
    local old=f.GetExtraButtons
    if type(old)~="function" then anchorOutside(f,entry); return end
    entry.old=old; f.GetExtraButtons=entry.wrapper
  end
  local ok=pcall(f.Layout,f)
  if not ok then
    if f.GetExtraButtons==entry.wrapper then f.GetExtraButtons=entry.old end
    entry.wrapper=nil
    anchorOutside(f,entry); return
  end
  if entry.button:GetNumPoints()==0 or not entry.button:IsShown() or
      (entry.auto and (entry.auto:GetNumPoints()==0 or not entry.auto:IsShown())) then
    anchorOutside(f,entry)
  end
end
local function attachFrame(f,kind,native)
  if not f or InCombatLockdown() or not f:IsShown() then return end
  local entry=attached[f]
  if entry then
    if entry.kind~=kind then
      -- A pooled frame has changed roles. Reuse its button for the new scope.
      if entry.wrapper and f.GetExtraButtons==entry.wrapper then f.GetExtraButtons=entry.old end
      entry.button:Hide(); if entry.auto then entry.auto:Hide(); autoButtons[f]=nil end
      attached[f]=nil
    else
      if native then entry.button:Show(); if entry.auto then entry.auto:Show() end
      elseif entry.wrapper and f.GetExtraButtons~=entry.wrapper then layout(f,entry) end
      return
    end
  end
  entry={kind=kind,native=native,button=makeBagButton(f,kind)}
  if kind=="inventory" then entry.auto=makeAuto(f) end
  attached[f]=entry
  if not native and type(f.GetExtraButtons)=="function" and type(f.Layout)=="function" then
    entry.old=f.GetExtraButtons
    entry.wrapper=function(self,...)
      local original=entry.old(self,...) or {}
      local buttons={}
      for _,v in ipairs(original) do if v and v~=entry.button and v~=entry.auto then buttons[#buttons+1]=v end end
      buttons[#buttons+1]=entry.button
      if entry.auto then buttons[#buttons+1]=entry.auto end
      return buttons
    end
    f.GetExtraButtons=entry.wrapper
  end
  layout(f,entry)
  -- Hidden windows are laid out again by their own OnShow scripts.
  if type(f.HookScript)=="function" then f:HookScript("OnShow",function()
    if not InCombatLockdown() and attached[f]==entry and not entry.native then layout(f,entry) end
  end) end
end

local function visible(f)
  if not f or type(f.IsShown)~="function" then return false end
  if type(f.IsVisible)=="function" then return f:IsVisible() end
  return f:IsShown()
end
local function nativeInventory()
  if visible(ContainerFrameCombinedBags) then return ContainerFrameCombinedBags end
  for i=1,NUM_CONTAINER_FRAMES or 13 do
    local f=_G["ContainerFrame"..i]
    if visible(f) and type(f.GetID)=="function" and f:GetID()==0 then return f end
  end
end
local watched, hooked={},{ }
local function watch(f)
  if not f or watched[f] or type(f.HookScript)~="function" then return end
  watched[f]=true
  f:HookScript("OnShow",function() C_Timer.After(0,S.Attach) end)
end
local function watchBagnon()
  local addon=_G.Bagnon
  if not addon or not hooksecurefunc then return end
  for _,object in ipairs({addon,addon.Frames}) do
    if object then
      hooked[object]=hooked[object] or {}
      for _,method in ipairs({"Show","Toggle","ShowFrame","ToggleFrame"}) do
        if not hooked[object][method] and type(object[method])=="function" then
          local ok=pcall(hooksecurefunc,object,method,function()
            C_Timer.After(0,S.Attach); C_Timer.After(.4,S.Attach)
          end)
          if ok then hooked[object][method]=true end
        end
      end
    end
  end
end
function S.Attach()
  if InCombatLockdown() then return end
  watchBagnon()
  local inventory=S.BagFrame("inventory",true)
  local bank=S.BagFrame("bank",true)
  watch(inventory); watch(bank); watch(BankFrame); watch(ContainerFrameCombinedBags)
  for i=1,NUM_CONTAINER_FRAMES or 13 do watch(_G["ContainerFrame"..i]) end
  local ni=not visible(inventory) and nativeInventory()
  local nb=not visible(bank) and visible(BankFrame) and BankFrame
  for f,entry in pairs(attached) do
    if entry.native and f~=ni and f~=nb then
      entry.button:Hide(); if entry.auto then entry.auto:Hide() end
    end
  end
  if visible(inventory) then attachFrame(inventory,"inventory") elseif ni then attachFrame(ni,"inventory",true) end
  if visible(bank) then attachFrame(bank,"bank") elseif nb then attachFrame(nb,"bank",true) end
end
