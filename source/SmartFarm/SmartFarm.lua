local U=SmartFarmUI
local f=U.Panel('SmartFarmWindow',390,310,'MEDIUM')
-- Only the explicit close button may dismiss the farm overlay.
local function removeEscapeRegistration()
 if type(UISpecialFrames)=='table' then
  for i=#UISpecialFrames,1,-1 do
   if UISpecialFrames[i]=='SmartFarmWindow' then table.remove(UISpecialFrames,i) end
  end
 end
end
removeEscapeRegistration()
local label=U.Label
local title=label(f.head,'GameFontNormal',7,-8,'SmartFarm | Top 10')
local status=label(f,'GameFontDisableSmall',12,-43)
local header=label(f,'GameFontNormalSmall',12,-62,'Item')
local priceHeader=label(f,'GameFontNormalSmall',0,0,'AH price')
local goldHeader=label(f,'GameFontNormalSmall',0,0,'Gold/hr')
local data={rows={}}
local cachedMarket=false
local function coin(n)
 n=math.max(0,math.floor((tonumber(n) or 0)+.5));local g=math.floor(n/10000);local s=math.floor(n/100)%100;local c=n%100
 local t={};if g>0 then t[#t+1]=g..'g' end;if s>0 then t[#t+1]=s..'s' end;if c>0 or #t==0 then t[#t+1]=c..'c' end;return table.concat(t,' ')
end
local pinSerial=0
local function pin(v)
 if not (C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates and C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint) then print('SmartFarm: waypoint API unavailable.');return end
 if C_Map.CanSetUserWaypointOnMap and not C_Map.CanSetUserWaypointOnMap(v.map_id) then print('SmartFarm: cannot set waypoint on this map.');return end
 pinSerial=pinSerial+1;local serial=pinSerial
 local ok=pcall(function()
  C_SuperTrack.SetSuperTrackedUserWaypoint(false)
  C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(v.map_id,v.x,v.y))
  -- Setting a waypoint may automatically select it. Explicitly deselect it so
  -- SmartPath sees a false-to-true transition even when another pin was active.
  C_SuperTrack.SetSuperTrackedUserWaypoint(false)
 end)
 if not ok then print('SmartFarm: waypoint failed.');return end
 local function activate()
  if serial~=pinSerial then return end
  local p=C_Map.GetUserWaypoint and C_Map.GetUserWaypoint()
  if not p or p.uiMapID~=v.map_id or not p.position then return end
  local x,y=p.position.x,p.position.y
  if type(x)~='number' or type(y)~='number' or math.abs(x-v.x)>.0001 or math.abs(y-v.y)>.0001 then return end
  -- SmartPath reconciles selection every 0.10s and ignores held map clicks.
  if WorldMapFrame and WorldMapFrame:IsShown() and IsMouseButtonDown and IsMouseButtonDown('LeftButton') then C_Timer.After(.15,activate);return end
  pcall(C_SuperTrack.SetSuperTrackedUserWaypoint,true)
 end
 C_Timer.After(.25,activate)
end
local scroll=CreateFrame('ScrollFrame','SmartFarmRankScroll',f,'UIPanelScrollFrameTemplate');scroll:SetPoint('TOPLEFT',10,-80);scroll:SetPoint('BOTTOMRIGHT',-28,53)
local content=CreateFrame('Frame',nil,scroll);content:SetSize(350,220);scroll:SetScrollChild(content)
local rows={};local displayed={};local rowHeight=22
-- Native item tooltip plus a separate farming tooltip, both owned by the row.
local farmTip=CreateFrame('GameTooltip','SmartFarmInfoTooltip',UIParent,'GameTooltipTemplate')
farmTip:Hide()
local hoverRow
local function hideFarmTips()
 if hoverRow and GameTooltip:IsOwned(hoverRow) then GameTooltip:Hide() end
 farmTip:Hide();hoverRow=nil
end
local function showFarmTips(row)
 local v=row.value;if not v then hideFarmTips();return end
 hideFarmTips();hoverRow=row
 local rightSpace=UIParent:GetWidth()-(row:GetRight() or 0)
 local leftSpace=row:GetLeft() or 0
 local right=rightSpace>=580 or rightSpace>=leftSpace
 GameTooltip:SetOwner(row,'ANCHOR_NONE')
 GameTooltip:ClearAllPoints()
 if right then GameTooltip:SetPoint('TOPLEFT',row,'TOPRIGHT',8,0) else GameTooltip:SetPoint('TOPRIGHT',row,'TOPLEFT',-8,0) end
 GameTooltip:SetClampedToScreen(true)
 local ok=false
 if GameTooltip.SetItemByID then ok=pcall(GameTooltip.SetItemByID,GameTooltip,v.item_id) end
 if not ok then ok=pcall(GameTooltip.SetHyperlink,GameTooltip,'item:'..v.item_id) end
 if not ok or GameTooltip:NumLines()==0 then
  GameTooltip:SetText(v.name);GameTooltip:AddLine('Item information loading...',.7,.7,.7)
  if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID,v.item_id) end
 end
 GameTooltip:Show()
 farmTip:SetOwner(row,'ANCHOR_NONE');farmTip:ClearAllPoints()
 farmTip:SetText(v.name)
 farmTip:AddLine(v.zone..' - '..v.mob,1,1,1,true)
 farmTip:AddLine(string.format('Level %d-%d | Drop %.1f%%',v.min_level,v.max_level,v.chance*100))
 farmTip:AddLine(v.source or 'Unverified older snapshot',.8,.8,.8,true)
 farmTip:AddLine('AH price: '..coin(v.price),1,1,1)
 farmTip:AddLine(string.format('Kills/hr: %.0f | Units/hr: %.1f',v.rate or 0,v.expected_units or 0))
 local measured=SmartFarmObservedRate and SmartFarmObservedRate(v);if measured then farmTip:AddLine('Personal looted corpses/hr: '..math.floor(measured)..' (conservative)',.6,1,.6,true) end
 farmTip:AddLine('Selected item: '..coin(v.contribution or 0)..'/hr')
 farmTip:AddLine('Estimated farm income: '..coin(v.gph*10000)..'/hr',1,.82,.35)
 for i=1,math.min(4,#(v.breakdown or {})) do local l=v.breakdown[i];farmTip:AddLine(l.name..': '..coin(l.gph*10000)..'/hr',.8,.8,.8) end
 farmTip:AddLine('Left click: navigate',.4,1,.4)
 farmTip:AddLine('Right click: exclude item',1,.65,.3)
 farmTip:SetClampedToScreen(true)
 farmTip:Show()
 -- Keep farm information directly above the native item tooltip.
 local gap=3
 local top=GameTooltip:GetTop() or (row:GetTop() or 0)
 local maxTop=UIParent:GetHeight()-farmTip:GetHeight()-gap-8
 local shift=math.max(0,top-maxTop)
 if shift>0 then
  GameTooltip:ClearAllPoints()
  if right then GameTooltip:SetPoint('TOPLEFT',row,'TOPRIGHT',8,-shift)
  else GameTooltip:SetPoint('TOPRIGHT',row,'TOPLEFT',-8,-shift) end
 end
 farmTip:ClearAllPoints()
 if right then farmTip:SetPoint('BOTTOMLEFT',GameTooltip,'TOPLEFT',0,gap)
 else farmTip:SetPoint('BOTTOMRIGHT',GameTooltip,'TOPRIGHT',0,gap) end
end
local itemInfo=CreateFrame('Frame')
itemInfo:RegisterEvent('GET_ITEM_INFO_RECEIVED')
itemInfo:SetScript('OnEvent',function(_,_,id,success)
 if success and hoverRow and hoverRow.value and tonumber(id)==hoverRow.value.item_id and hoverRow:IsMouseOver() then showFarmTips(hoverRow) end
end)
local function blacklist()
 local d=SmartFarmSaleDB;if not d then return {} end;d.blacklist=d.blacklist or {};return d.blacklist
end
local function exclude(v)
 blacklist()[tostring(v.item_id)]=v.name;SmartFarmRefreshRanks()
end
for i=1,10 do
 local b=CreateFrame('Button',nil,content);b:SetPoint('TOPLEFT',0,-(i-1)*22);b:SetHeight(22);b:SetHighlightTexture('Interface\\QuestFrame\\UI-QuestTitleHighlight','ADD')
 local n=label(b,'GameFontHighlightSmall',0,-4,i..'.');local icon=b:CreateTexture(nil,'ARTWORK');icon:SetSize(17,17);icon:SetPoint('LEFT',20,0)
 local name=label(b,'GameFontHighlightSmall',42,-4);name:SetJustifyH('LEFT');name:SetWordWrap(false)
 local price=label(b,'GameFontHighlightSmall',0,0);price:SetJustifyH('RIGHT');price:SetWordWrap(false)
 local gold=label(b,'GameFontNormalSmall',0,0);gold:SetJustifyH('RIGHT');gold:SetWordWrap(false)
 b:RegisterForClicks('LeftButtonUp','RightButtonUp');b:SetScript('OnClick',function(self,button) if self.value then if button=='RightButton' then hideFarmTips();exclude(self.value) else pin(self.value) end end end)
 b:SetScript('OnEnter',showFarmTips)
 b:SetScript('OnLeave',hideFarmTips)
 b:HookScript('OnHide',function(self) if hoverRow==self then hideFarmTips() end end)
 rows[i]={b=b,n=n,icon=icon,name=name,price=price,gold=gold};b:Hide()
end
local function prefs() return SmartFarmSaleDB end
local exclusions=U.Panel('SmartFarmExclusions',340,300,'FULLSCREEN_DIALOG')
label(exclusions.head,'GameFontNormal',10,-8,'Excluded items')
local exScroll=CreateFrame('ScrollFrame',nil,exclusions,'UIPanelScrollFrameTemplate');exScroll:SetPoint('TOPLEFT',12,-42);exScroll:SetPoint('BOTTOMRIGHT',-30,15)
local exContent=CreateFrame('Frame',nil,exScroll);exContent:SetSize(290,1);exScroll:SetScrollChild(exContent)
local exRows={}
local function refreshExclusions()
 local entries={};for id,name in pairs(blacklist()) do entries[#entries+1]={id=id,name=name} end
 table.sort(entries,function(a,b) return a.name<b.name end)
 for i,e in ipairs(entries) do
  local r=exRows[i]
  if not r then
   r=CreateFrame('Frame',nil,exContent);r:SetSize(290,27)
   r.name=label(r,'GameFontHighlightSmall',0,-7);r.name:SetWidth(195);r.name:SetWordWrap(false)
   r.restore=U.Button(r,'Restore',75,24,function() end);r.restore:SetPoint('RIGHT',0,0)
   exRows[i]=r
  end
  r:SetPoint('TOPLEFT',0,-(i-1)*28);r.name:SetText(e.name);r.restore:SetScript('OnClick',function() blacklist()[e.id]=nil;SmartFarmRefreshRanks();refreshExclusions() end);r:Show()
 end
 for i=#entries+1,#exRows do exRows[i]:Hide() end
 exContent:SetHeight(math.max(1,#entries*28))
end
function SmartFarmToggleExclusions() if exclusions:IsShown() then exclusions:Hide() else refreshExclusions();exclusions:Show();exclusions:Raise() end end
exclusions:Hide()
local saleButton,trackingButton,trackingStatus
local function layout()
 local width=f:GetWidth();local w=math.max(1,width-38);local narrow=width<285;local showPrice=width>=350
 rowHeight=narrow and 38 or 22;content:SetWidth(w);status:SetWidth(width-24);status:SetWordWrap(false)
 title:SetText(width<260 and 'SmartFarm' or 'SmartFarm | Top 10')
 if saleButton then saleButton:SetWidth(width<260 and 60 or 76) end
 if trackingButton then trackingButton:SetWidth(math.min(150,width-28)) end
 if trackingStatus then trackingStatus:SetWidth(width-24) end
 header:SetText(narrow and 'Farm / Gold per hour' or 'Item')
 priceHeader:ClearAllPoints();priceHeader:SetPoint('TOPRIGHT',f,'TOPRIGHT',-126,-62);priceHeader:SetShown(showPrice)
 goldHeader:ClearAllPoints();goldHeader:SetPoint('TOPRIGHT',f,'TOPRIGHT',-38,-62);goldHeader:SetShown(not narrow)
 for i,r in ipairs(rows) do
  r.b:ClearAllPoints();r.b:SetPoint('TOPLEFT',0,-(i-1)*rowHeight);r.b:SetWidth(w);r.b:SetHeight(rowHeight)
  r.n:SetShown(not narrow);r.icon:ClearAllPoints();r.name:ClearAllPoints();r.price:ClearAllPoints();r.gold:ClearAllPoints()
  if narrow then
   r.icon:SetPoint('TOPLEFT',1,-2);r.name:SetPoint('TOPLEFT',22,-3);r.name:SetWidth(math.max(1,w-24))
   r.gold:SetPoint('TOPLEFT',22,-21);r.gold:SetWidth(math.max(1,w-24));r.gold:SetJustifyH('LEFT');r.price:Hide()
  else
   r.icon:SetPoint('LEFT',20,0);r.name:SetPoint('TOPLEFT',42,-4);r.name:SetWidth(math.max(1,w-(showPrice and 218 or 130)))
   r.price:SetPoint('RIGHT',r.b,'RIGHT',-88,0);r.price:SetWidth(84);r.price:SetShown(showPrice)
   r.gold:SetPoint('RIGHT',r.b,'RIGHT',0,0);r.gold:SetWidth(84);r.gold:SetJustifyH('RIGHT')
  end
 end
 content:SetHeight(math.max(1,#displayed*rowHeight));local max=math.max(0,content:GetHeight()-scroll:GetHeight());if scroll:GetVerticalScroll()>max then scroll:SetVerticalScroll(max) end
end
function SmartFarmRefreshRanks()
 hideFarmTips()
 local d=prefs();local rate=d and d.killsPerHour or 270;local blocked=blacklist();displayed={}
 for _,original in ipairs(data.rows or {}) do
  local v={};for k,x in pairs(original) do v[k]=x end
  local measured=SmartFarmObservedRate and SmartFarmObservedRate(v);local baseline=math.min(rate,3600/math.max(1,v.seconds_per_action or 12),(v.spawns or 1)*3600/math.max(1,v.respawn or 300));local newRate=measured and math.min(baseline,measured) or baseline;local oldRate=math.max(1,v.rate or 80)
  if v.loot_values then
   local total=newRate*(v.coin_per_kill or 0);local best=0;v.item_id=nil;v.breakdown={};v.coin_income=total
   for _,l in ipairs(v.loot_values) do local units=newRate*l.chance*l.quantity;local a=l.auction and not blocked[tostring(l.id)] and math.min(units,l.sold or units) or 0;local value=a*l.price*.95+(units-a)*l.vendor;total=total+value;if value>0 then v.breakdown[#v.breakdown+1]={name=l.name,gph=value/10000} end;local uplift=a*(l.price*.95-l.vendor);if uplift>best then best=uplift;v.name=l.name;v.item_id=l.id;v.price=l.price;v.chance=l.chance;v.source=l.source or 'Unverified older snapshot';v.contribution=value;v.expected_units=units end end;table.sort(v.breakdown,function(a,b) return a.gph>b.gph end)
   v.gph=total/10000
   if best<=0 then v.item_id=nil end
  else v.gph=v.gph*newRate/oldRate end
  v.rate=newRate;if v.item_id and not blocked[tostring(v.item_id)] then displayed[#displayed+1]=v end
 end
 table.sort(displayed,function(a,b) return a.gph>b.gph end);local unique,seen={},{};for _,v in ipairs(displayed) do if not seen[v.item_id] then seen[v.item_id]=true;unique[#unique+1]=v;if #unique==10 then break end end end;displayed=unique
 for i,r in ipairs(rows) do local v=displayed[i];r.b.value=v;if v then r.name:SetText(v.name);r.price:SetText(coin(v.price));r.gold:SetText(coin(v.gph*10000)..(v.partial and '*' or ''));r.icon:SetTexture((GetItemIcon and GetItemIcon(v.item_id)) or (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(v.item_id)) or 134400);r.b:Show() else r.b:Hide() end end
 if not data.timestamp or data.timestamp==0 then status:SetText('No data - run companion') elseif #displayed==0 then status:SetText('No eligible farms in snapshot') else local age=math.max(0,time()-data.timestamp);status:SetText(string.format('%s%.1fh old%s',cachedMarket and 'Cached | ' or 'Market | ',age/3600,age>7200 and ' (STALE)' or '')) end
 layout()
end
function f:SavePosition() local d=prefs();local x,y=self:GetCenter();local px,py=UIParent:GetCenter();if d and x and y and px and py then d.overlayX=x-px;d.overlayY=y-py;d.overlayW=self:GetWidth();d.overlayH=self:GetHeight() end end
f:SetResizable(true);if f.SetResizeBounds then f:SetResizeBounds(180,140,760,600) else f:SetMinResize(180,140);f:SetMaxResize(760,600) end
local grip=CreateFrame('Button',nil,f);grip:SetSize(18,18);grip:SetPoint('BOTTOMRIGHT',-4,4);grip:SetNormalTexture('Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up');grip:SetHighlightTexture('Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight');grip:SetPushedTexture('Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down');grip:SetFrameLevel(f:GetFrameLevel()+15);grip:SetScript('OnMouseDown',function(_,key) if key=='LeftButton' then f:StartSizing('BOTTOMRIGHT') end end);grip:SetScript('OnMouseUp',function() f:StopMovingOrSizing();f:SavePosition() end);grip:SetScript('OnHide',function() f:StopMovingOrSizing() end)
f:SetScript('OnSizeChanged',layout)
saleButton=U.Button(f.head,'Settings',76,23,function() SmartFarmToggleSaleSettings() end);saleButton:SetPoint('RIGHT',f.close,'LEFT',-3,0);saleButton:SetFrameLevel(f.head:GetFrameLevel()+5);saleButton:RegisterForClicks('LeftButtonUp');saleButton:EnableMouse(true)
trackingButton=U.Button(f,'Start Tracking',150,23,function() SmartFarmToggleTracking() end)
trackingButton:SetPoint('BOTTOM',0,20);trackingButton:SetFrameLevel(f:GetFrameLevel()+15)
trackingButton:RegisterForClicks('LeftButtonUp');trackingButton:EnableMouse(true)
trackingStatus=f:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall')
trackingStatus:SetPoint('BOTTOM',0,5);trackingStatus:SetJustifyH('CENTER')
function SmartFarmUpdateTrackingButton()
 trackingButton:SetText(SmartFarmTrackingActive() and 'Stop Tracking' or 'Start Tracking')
 trackingStatus:SetText(SmartFarmTrackingStatus())
end
SmartFarmUpdateTrackingButton()
f.close:SetFrameLevel(f:GetFrameLevel()+21)
local function setOverlayWanted(wanted)
 local d=prefs();if d then d.overlayShown=wanted end
 if wanted then f:Show() else f:Hide() end
end
f:SetScript('OnShow',function() SmartFarmUpdateTrackingButton();removeEscapeRegistration();local d=prefs();if d then U.OverlayOpacity(d.overlayOpacity or .85) end;SmartFarmRefreshRanks() end)
-- Loading screens and UI teardown must never change the user's preference.
f:SetScript('OnHide',hideFarmTips)
f.close:SetScript('OnClick',function() setOverlayWanted(false) end)
SLASH_SMARTFARM1='/sf';SlashCmdList.SMARTFARM=function(msg) if msg=='settings' then SmartFarmToggleSaleSettings() elseif msg=='excluded' then SmartFarmToggleExclusions() elseif msg:sub(1,5)=='track' then if SmartFarmObservationCommand then SmartFarmObservationCommand(msg:sub(7)) end else setOverlayWanted(true) end end
local function usable(snapshot)
 return type(snapshot)=='table' and type(snapshot.timestamp)=='number' and snapshot.timestamp>0 and type(snapshot.rows)=='table' and #snapshot.rows>0
end
local login=CreateFrame('Frame');login:RegisterEvent('PLAYER_LOGIN');login:SetScript('OnEvent',function() C_Timer.After(0,function()
 local d=prefs();if not d then return end
 local incoming=SmartFarmData
 if usable(incoming) and (not usable(d.lastMarket) or incoming.timestamp>=d.lastMarket.timestamp) then d.lastMarket=incoming end
 data=usable(d.lastMarket) and d.lastMarket or (type(incoming)=='table' and incoming or {rows={}})
 cachedMarket=usable(data) and data~=incoming
 f:SetSize(math.max(180,math.min(760,tonumber(d.overlayW) or 390)),math.max(140,math.min(600,tonumber(d.overlayH) or 310)))
 if d.overlayX and d.overlayY then f:ClearAllPoints();f:SetPoint('CENTER',UIParent,'CENTER',d.overlayX,d.overlayY) end
 SmartFarmRefreshRanks();if d.overlayShown==nil then d.overlayShown=true end;setOverlayWanted(d.overlayShown==true)
end) end)
local entering=CreateFrame('Frame');entering:RegisterEvent('PLAYER_ENTERING_WORLD');entering:SetScript('OnEvent',function()
 C_Timer.After(0,function() removeEscapeRegistration();local d=prefs();if d and d.overlayShown==true then f:Show() end end)
end)

