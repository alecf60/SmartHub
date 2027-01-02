local _,SF=...
-- All surfaces use solid vertex colors. No Blizzard inset, parchment, or tiled backdrop.
local P={base={.055,.088,.096,.97},head={.085,.145,.15,1},line={.24,.38,.37,1},accent={.43,.77,.64,1},text={.93,.96,.94,1},muted={.64,.74,.73,1},gold={1,.82,.43,1},row={.085,.125,.13,.95},alt={.068,.105,.11,.95},hover={.15,.26,.25,1},button={.13,.25,.23,1},danger={.37,.16,.16,1}}
local appearance={background={},foreground={}}
local function opacity(key)
 local v=SF.db and SF.db[key..'Opacity']
 return type(v)=='number' and v==v and math.max(0,math.min(1,v)) or 1
end
local trackingAppearance=true
local function appearanceRegion(region,key)
 if trackingAppearance then
  local list=appearance[key];list[#list+1]=region;region:SetAlpha(key=="background" and opacity(key) or 1)
 end
 return region
end
local function applyOpacity(key)
 for _,region in ipairs(appearance[key]) do region:SetAlpha(key=="background" and opacity(key) or 1) end
end
local function fill(parent,layer,color,group)
 local tex=parent:CreateTexture(nil,layer);tex:SetAllPoints(parent);tex:SetColorTexture(unpack(color));return appearanceRegion(tex,group or "background")
end
local function line(parent,point,vertical,color,group)
 local tex=parent:CreateTexture(nil,'BORDER');tex:SetColorTexture(unpack(color or P.line))
 if vertical then tex:SetWidth(1);tex:SetPoint(point,parent,point,0,0);tex:SetPoint(point=='TOPLEFT' and 'BOTTOMLEFT' or 'BOTTOMRIGHT',parent,point=='TOPLEFT' and 'BOTTOMLEFT' or 'BOTTOMRIGHT',0,0)
 else tex:SetHeight(1);tex:SetPoint(point,parent,point,0,0);tex:SetPoint(point=='TOPLEFT' and 'TOPRIGHT' or 'BOTTOMRIGHT',parent,point=='TOPLEFT' and 'TOPRIGHT' or 'BOTTOMRIGHT',0,0) end
 return appearanceRegion(tex,group or "background")
end
local function outline(parent,group)
 line(parent,'TOPLEFT',false,nil,group);line(parent,'BOTTOMLEFT',false,nil,group);line(parent,'TOPLEFT',true,nil,group);line(parent,'TOPRIGHT',true,nil,group)
end
local function font(parent,size,color)
 local fs=parent:CreateFontString(nil,'OVERLAY','GameFontHighlight')
 fs:SetFont(STANDARD_TEXT_FONT or 'Fonts\\FRIZQT__.TTF',size,'');fs:SetTextColor(unpack(color or P.text));fs:SetShadowOffset(0,0)
 return appearanceRegion(fs,"foreground")
end
-- The outer window stays unscaled so native dragging and saved dimensions remain stable.
local minWidth,minHeight=150,150
local baseWidth,baseHeight=300,240
local window=CreateFrame('Frame','SmartFarmGoldWindow',UIParent)
window:SetFrameStrata('MEDIUM')
local f=CreateFrame('Frame',nil,window)
f:SetPoint('TOPLEFT',window,'TOPLEFT',0,0)
fill(f,'BACKGROUND',P.base);outline(f)
local head=CreateFrame('Frame',nil,f);head:SetPoint('TOPLEFT',1,-1);head:SetPoint('TOPRIGHT',-1,-1);head:SetHeight(40);fill(head,'BACKGROUND',P.head)
local stripe=appearanceRegion(head:CreateTexture(nil,'ARTWORK'),'background');stripe:SetColorTexture(unpack(P.accent));stripe:SetHeight(2);stripe:SetPoint('TOPLEFT');stripe:SetPoint('TOPRIGHT')
local emblem=font(head,12,P.accent);emblem:SetPoint('LEFT',12,0);emblem:SetText('SFG')
f.TitleText=font(head,15,P.text);f.TitleText:SetPoint('LEFT',emblem,'RIGHT',10,0);f.TitleText:SetText('SmartFarmGold')
local sub=font(head,10,P.muted);sub:SetPoint('LEFT',f.TitleText,'RIGHT',10,0);sub:SetText('PERSONAL FARMS')
f.CloseButton=CreateFrame('Button',nil,head);f.CloseButton:SetSize(25,25);f.CloseButton:SetPoint('RIGHT',-8,0)
local closeBG=fill(f.CloseButton,'BACKGROUND',P.head,'foreground');local closeText=font(f.CloseButton,16,P.muted);closeText:SetPoint('CENTER');closeText:SetText('×')
f.CloseButton:SetScript('OnEnter',function() closeBG:SetColorTexture(unpack(P.danger));closeText:SetTextColor(unpack(P.text)) end)
f.CloseButton:SetScript('OnLeave',function() closeBG:SetColorTexture(unpack(P.head));closeText:SetTextColor(unpack(P.muted)) end)
f.SettingsButton=CreateFrame('Button',nil,head);f.SettingsButton:SetSize(25,25);f.SettingsButton:SetPoint('RIGHT',f.CloseButton,'LEFT',-2,0)
local settingsCog=appearanceRegion(f.SettingsButton:CreateTexture(nil,'ARTWORK'),'foreground');settingsCog:SetSize(16,16);settingsCog:SetPoint('CENTER');settingsCog:SetTexture('Interface\\AddOns\\SmartFarmGold\\SettingsCog.tga');settingsCog:SetVertexColor(unpack(P.muted))
f.SettingsButton:SetScript('OnEnter',function() settingsCog:SetVertexColor(unpack(P.text)) end)
f.SettingsButton:SetScript('OnLeave',function() settingsCog:SetVertexColor(unpack(P.muted)) end)
window.CloseButton=f.CloseButton
window:SetSize(420,360);window:SetPoint('CENTER',UIParent,'CENTER',0,100);window:SetMovable(true);window:SetClampedToScreen(true);window:EnableMouse(true)
f:SetSize(420,360);f:EnableMouse(true)
local layoutLiveMeter
local function resizeContents()
 local w,h=window:GetWidth(),window:GetHeight()
 if w<=0 or h<=0 then return end
 local scale=math.min(1,w/baseWidth,h/baseHeight)
 f:SetScale(scale)
 f:SetSize(w/scale,h/scale)
 if layoutLiveMeter then layoutLiveMeter() end
end
head:EnableMouse(true);head:RegisterForDrag('LeftButton')
window:SetResizable(true);if window.SetResizeBounds then window:SetResizeBounds(minWidth,minHeight,760,700) elseif window.SetMinResize then window:SetMinResize(minWidth,minHeight);window:SetMaxResize(760,700) end
local function save()
 if not SF.db then return end
 local x,y=window:GetCenter();local px,py=UIParent:GetCenter()
 if x and y and px and py then SF.db.position={x=x-px,y=y-py,w=window:GetWidth(),h=window:GetHeight()} end
end
head:SetScript('OnDragStart',function() window:StartMoving() end);head:SetScript('OnDragStop',function() window:StopMovingOrSizing();save() end)
local function button(text,w,fn)
 local b=CreateFrame('Button',nil,f);b:SetSize(w,30);outline(b,'foreground');b.bg=fill(b,'BACKGROUND',P.button,'foreground');b.normal=P.button
 local caption=font(b,12,P.text);caption:SetPoint('CENTER')
 function b:SetText(v) caption:SetText(v) end
 b:SetText(text);b:SetScript('OnClick',fn)
 b:SetScript('OnEnter',function() b.bg:SetColorTexture(unpack(P.hover)) end)
 b:SetScript('OnLeave',function() b.bg:SetColorTexture(unpack(b.normal)) end)
 b:SetScript('OnMouseDown',function() caption:SetPoint('CENTER',0,-1) end)
 b:SetScript('OnMouseUp',function() caption:SetPoint('CENTER',0,0) end)
 return b
end
local track=button('Start Tracking',128,function() SF.toggle() end);track:SetPoint('TOPLEFT',12,-52)
local scan=button('Scan AH',105,function() SF.startScan() end);scan:SetPoint('LEFT',track,'RIGHT',5,0)
local status=font(f,11,P.muted);status:SetPoint('TOPLEFT',13,-104);status:SetPoint('RIGHT',-13,0);status:SetJustifyH('LEFT');status:SetWordWrap(false)
local livePanel=CreateFrame('Button',nil,f);livePanel:SetHeight(48);livePanel:EnableMouse(true);livePanel:RegisterForClicks('LeftButtonUp','RightButtonUp')
local liveBG=fill(livePanel,'BACKGROUND',{0,0,0,0})
local liveLabel=font(livePanel,11,P.muted);liveLabel:SetPoint('TOP',0,-3);liveLabel:SetText('Gold / hour');liveLabel:SetWordWrap(false)
local liveValue=font(livePanel,20,P.gold);liveValue:SetPoint('CENTER',0,-9);liveValue:SetText('--');liveValue:SetWordWrap(false)
local meterWidth,lastFittedText,lastFittedWidth
local meterFont=liveValue:GetFont()
local function fitLiveValue()
 local value=liveValue:GetText()
 if not meterWidth or (lastFittedText==value and lastFittedWidth==meterWidth) then return end
 lastFittedText,lastFittedWidth=value,meterWidth
 liveValue:SetFont(meterFont,20,'')
 local wanted=math.max(1,meterWidth-8)
 local measured=liveValue:GetStringWidth()
 if measured>wanted then liveValue:SetFont(meterFont,math.max(8,math.floor(20*wanted/measured)),'') end
end
layoutLiveMeter=function()
 local width=f:GetWidth()
 local compact=width<405
 track:SetSize(128,compact and 22 or 30)
 scan:ClearAllPoints()
 if compact then
  scan:SetSize(128,22);scan:SetPoint('TOPLEFT',track,'BOTTOMLEFT',0,-4)
 else
  scan:SetSize(105,30);scan:SetPoint('LEFT',track,'RIGHT',5,0)
 end
 local left=12+(compact and 128 or 238)+8
 livePanel:ClearAllPoints();livePanel:SetPoint('TOPLEFT',left,-52);livePanel:SetPoint('TOPRIGHT',-12,-52)
 meterWidth=width-left-12
 fitLiveValue()
end
layoutLiveMeter()
local heading=CreateFrame('Frame',nil,f);heading:SetPoint('TOPLEFT',12,-122);heading:SetPoint('TOPRIGHT',-12,-122);heading:SetHeight(24);fill(heading,'BACKGROUND',P.head)
local col1=font(heading,10,P.muted);col1:SetPoint('LEFT',10,0);col1:SetText('RECORDED FARM')
local col2=font(heading,10,P.gold);col2:SetPoint('RIGHT',-10,0);col2:SetText('GOLD / HOUR')
local scroll=CreateFrame('ScrollFrame',nil,f);scroll:SetPoint('TOPLEFT',12,-149);scroll:SetPoint('BOTTOMRIGHT',-22,26);scroll:EnableMouseWheel(true)
local rail=CreateFrame('Frame',nil,f);rail:SetPoint('TOPLEFT',scroll,'TOPRIGHT',4,0);rail:SetPoint('BOTTOMRIGHT',scroll,'BOTTOMRIGHT',10,0);fill(rail,'BACKGROUND',P.head)
local thumb=appearanceRegion(rail:CreateTexture(nil,'ARTWORK'),'foreground');thumb:SetColorTexture(unpack(P.accent));thumb:SetWidth(4)
local function syncThumb()
 local range=math.max(0,scroll:GetVerticalScrollRange());local h=rail:GetHeight()
 thumb:ClearAllPoints()
 if range<=0 or h<=0 then thumb:Hide();return end
 local size=math.max(18,h*h/(h+range));thumb:SetHeight(math.min(h,size));thumb:SetPoint('TOP',rail,'TOP',0,-(h-size)*scroll:GetVerticalScroll()/range);thumb:Show()
end
scroll:SetScript('OnMouseWheel',function(self,delta) self:SetVerticalScroll(math.max(0,math.min(self:GetVerticalScrollRange(),self:GetVerticalScroll()-delta*48)));syncThumb() end)
scroll:SetScript('OnVerticalScroll',syncThumb)
scroll:SetScript('OnScrollRangeChanged',syncThumb)
local empty=font(f,13,P.text);empty:SetPoint('CENTER',scroll,'CENTER',0,12);empty:SetText('No recorded farms')
local emptyHint=font(f,11,P.muted);emptyHint:SetPoint('TOP',empty,'BOTTOM',0,-8);emptyHint:SetText('Start tracking a farm.')
local footer=font(f,10,P.muted);footer:SetPoint('BOTTOMLEFT',13,8);footer:SetText('Click a farm to navigate')
local content=CreateFrame('Frame',nil,scroll);content:SetSize(1,1);scroll:SetScrollChild(content)
local rows={}
local function coin(v)
 v=math.max(0,math.floor(v+.5));return string.format('%dg %02ds %02dc',math.floor(v/10000),math.floor(v/100)%100,v%100)
end
local lastMeter,meterMode
local function meterText()
 local a=SF.active()
 local c=SF.casual and SF.casual()
 local last=SF.db.lastLiveSession
 local m,title
 if a then
  meterMode='farm';m=SF.liveStats(a,SF.elapsed(),SF.market())
  title=a.paused and 'Paused gold / hour' or 'Live gold / hour'
 elseif c then
  meterMode='casual';m=SF.liveStats(c,SF.casualElapsed(),SF.market())
  title=c.runningSince and 'Casual gold / hour' or 'Casual paused / hr'
 elseif last then
  meterMode='last';m=SF.liveStats(last,last.elapsed,SF.market());title='Last gold / hour'
 elseif SF.db.lastLive then
  meterMode='last';m=SF.db.lastLive;title='Last gold / hour'
 else
  meterMode='idle';title='Start casual meter'
 end
 lastMeter=m;liveLabel:SetText(title)
 liveValue:SetText(m and (coin(m.gph)..'/hr') or '--');fitLiveValue()
 if m and (m.pending>0 or m.partial) then liveValue:SetTextColor(1,.65,.35,1)
 else liveValue:SetTextColor(unpack(P.gold)) end
end
local function meterTooltip()
 GameTooltip:SetOwner(livePanel,'ANCHOR_RIGHT')
 local c=SF.casual and SF.casual()
 local names={farm='Current farm',casual='Casual meter',last='Last farm',idle='Casual meter'}
 GameTooltip:SetText(names[meterMode] or 'Gold meter')
 if meterMode=='farm' then
  GameTooltip:AddLine('Stop Tracking to return to the casual meter.',.65,.75,.73,true)
 elseif meterMode=='casual' then
  GameTooltip:AddLine(c and c.runningSince and 'Left click: pause | Right click: reset' or 'Left click: resume | Right click: reset',.5,1,.5,true)
 else
  GameTooltip:AddLine('Left click: start casual meter (not a recorded farm).',.5,1,.5,true)
 end
 if not lastMeter then GameTooltip:Show();return end
 local m=lastMeter
 GameTooltip:AddLine('Estimated gold/hour: '..coin(m.gph),1,.82,.43)
 GameTooltip:AddLine('Total estimated loot value: '..coin(m.total),1,1,1)
 GameTooltip:AddLine('Raw coin looted: '..coin(m.coin))
 GameTooltip:AddLine('Auction value after AH cut: '..coin(m.ah))
 if m.cachedItems and m.cachedItems>0 then
  GameTooltip:AddLine('Latest scan value: '..coin(m.freshAH or 0),.65,.75,.73)
  GameTooltip:AddLine('Last known price value: '..coin(m.cachedAH or 0)..' ('..m.cachedItems..' items)',1,.78,.4,true)
 end
 GameTooltip:AddLine('Vendor value: '..coin(m.vendor))
 GameTooltip:AddLine(string.format('%d items | %d:%02d elapsed',m.items,math.floor(m.elapsed/60),math.floor(m.elapsed%60)),.65,.75,.73)
 if m.at then GameTooltip:AddLine('AH scan: '..date('%m/%d %H:%M',m.at),.65,.75,.73)
 else GameTooltip:AddLine('No AH scan: vendor values only.',.65,.75,.73) end
 if m.pending>0 then GameTooltip:AddLine(m.pending..' items awaiting complete item data; estimate may change.',1,.65,.35,true) end
 if m.partial then GameTooltip:AddLine('Some loot/coin messages were unreadable.',1,.65,.35,true) end
 if m.elapsed<60 then GameTooltip:AddLine('Early sample; gold/hour can fluctuate.',1,.75,.3,true) end
 if meterMode=='casual' then
  local last=SF.db.lastLiveSession
  local prior=last and SF.liveStats(last,last.elapsed,SF.market()) or SF.db.lastLive
  if prior then GameTooltip:AddLine('Last formal farm: '..coin(prior.gph)..'/hr',.65,.75,.73,true) end
 end
 GameTooltip:AddLine('Loot estimate only; selling items or spending gold does not change it.',.65,.75,.73,true)
 GameTooltip:Show()
end
livePanel:SetScript('OnEnter',function() if not SF.active() then liveBG:SetColorTexture(unpack(P.hover)) end;meterTooltip() end)
livePanel:SetScript('OnLeave',function() liveBG:SetColorTexture(0,0,0,0);GameTooltip:Hide() end)
livePanel:SetScript('OnClick',function(_,click)
 if SF.active() or not SF.db then return end
 if click=='RightButton' then SF.casualReset() else SF.casualToggle() end
 meterTooltip()
end)
local function pin(farm)
 if not (farm.map and farm.map>0 and farm.x and farm.y) then return end
 if not (C_Map and C_Map.SetUserWaypoint and UiMapPoint and C_SuperTrack) then return end
 local ok=pcall(function()
  C_SuperTrack.SetSuperTrackedUserWaypoint(false)
  C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(farm.map,farm.x,farm.y))
  C_SuperTrack.SetSuperTrackedUserWaypoint(false)
 end)
 if ok then C_Timer.After(.25,function()
  local p=C_Map.GetUserWaypoint()
  if p and p.uiMapID==farm.map and p.position and math.abs(p.position.x-farm.x)<.0001 and math.abs(p.position.y-farm.y)<.0001 then pcall(C_SuperTrack.SetSuperTrackedUserWaypoint,true) end
 end) end
end
local function tooltip(self)
 local r=self.value;if not r then return end
 GameTooltip:SetOwner(self,'ANCHOR_RIGHT');GameTooltip:SetText(r.name)
 GameTooltip:AddLine(r.farm.zone..' | '..r.mob,1,1,1,true)
 GameTooltip:AddLine(string.format('%d sessions | %.2f hours',r.farm.sessions,r.farm.seconds/3600))
 GameTooltip:AddLine(string.format('%d observed kills | %.0f/hr',r.farm.kills,r.kph))
 if r.farm.partial then GameTooltip:AddLine('Some event data unavailable; totals may be incomplete.',1,.5,.2,true) end
 GameTooltip:AddLine('Looted coin: '..coin(r.farm.coin))
 GameTooltip:AddLine('Estimated value/hr: '..coin(r.gph),1,.82,.3)
 for _,l in ipairs(r.loot) do GameTooltip:AddLine(l.quantity..' x '..l.name..' | '..coin(l.value)..' ('..l.source..(l.source=='AH cached' and l.priceAt and ' '..date('%m/%d %H:%M',l.priceAt) or '')..')'..(r.farm.kills>0 and string.format(' | %.2f units/100 kills',100*l.quantity/r.farm.kills) or ''),.8,.8,.8,true) end
 GameTooltip:AddLine('Left click: navigate | Right click: delete',.5,1,.5);GameTooltip:Show()
end
StaticPopupDialogs.SMARTFARMGOLD_DELETE={text='Delete this recorded farm permanently?',button1=YES,button2=NO,OnAccept=function(_,id)
 for i,v in ipairs(SF.db.farms) do if v.id==id then table.remove(SF.db.farms,i);break end end
 SF.refresh()
end,timeout=0,whileDead=true,hideOnEscape=true}
local function row(i)
 if rows[i] then return rows[i] end
 local b=CreateFrame('Button',nil,content);b:SetHeight(48);b.normal=i%2==0 and P.alt or P.row;b.bg=fill(b,'BACKGROUND',b.normal);b:RegisterForClicks('LeftButtonUp','RightButtonUp')
 b.icon=appearanceRegion(b:CreateTexture(nil,'ARTWORK'),'foreground');b.icon:SetSize(28,28);b.icon:SetPoint('LEFT',8,0)
 b.name=font(b,12,P.text);b.name:SetPoint('TOPLEFT',44,-8);b.name:SetJustifyH('LEFT');b.name:SetWordWrap(false)
 b.detail=font(b,10,P.muted);b.detail:SetPoint('TOPLEFT',44,-27);b.detail:SetJustifyH('LEFT');b.detail:SetWordWrap(false)
 b.gold=font(b,12,P.gold);b.gold:SetPoint('TOPRIGHT',-8,-8)
 b:SetScript('OnEnter',function(self) self.bg:SetColorTexture(unpack(P.hover));tooltip(self) end);b:SetScript('OnLeave',function(self) self.bg:SetColorTexture(unpack(self.normal));GameTooltip:Hide() end)
 b:SetScript('OnClick',function(self,click) if not self.value then return end;if click=='RightButton' then StaticPopup_Show('SMARTFARMGOLD_DELETE',nil,nil,self.value.farm.id) else pin(self.value.farm) end end)
 rows[i]=b;return b
end
local function statusText()
 local a=SF.active()
 meterText()
 track:SetText(a and 'Stop Tracking' or 'Start Tracking');scan:SetText(SF.scanning() and 'Cancel Scan' or 'Scan AH');track.normal=a and P.danger or P.button;track.bg:SetColorTexture(unpack(track.normal));status:SetTextColor(unpack(a and P.accent or P.muted))
 if a then local elapsed=SF.elapsed();status:SetText(string.format('%s | %d:%02d | %d kills',a.paused and 'Paused' or 'Recording',math.floor(elapsed/60),math.floor(elapsed%60),a.kills));return end
 if SF.scanStatus then status:SetText(SF.scanStatus);return end
 local m=SF.market();status:SetText(m.at and ('AH prices: '..date('%m/%d %H:%M',m.at)) or 'No AH scan yet | vendor values')
end
function SF.refresh()
 if not SF.db or not window:IsShown() then return end
 local minimum=SF.minimumMinutes(SF.db);emptyHint:SetText(minimum>0 and ('Track a farm for at least '..minimum..' minutes.') or 'Start tracking a farm.');statusText();local ranked=SF.cachedRank(SF.db,SF.market());local w=math.max(1,f:GetWidth()-34);sub:SetShown(f:GetWidth()>=405)
 content:SetWidth(w);content:SetHeight(math.max(1,#ranked*50))
 for i,r in ipairs(ranked) do
  local b=row(i);if b.value~=r or b.layoutWidth~=w then b.value=r;b.layoutWidth=w;b:ClearAllPoints();b:SetPoint('TOPLEFT',0,-(i-1)*50);b:SetWidth(w)
  b.name:SetWidth(math.max(1,w-154));b.detail:SetWidth(math.max(1,w-52));b.name:SetText(i..'. '..r.name);b.detail:SetText(r.farm.zone..' | '..r.mob)
  b.gold:SetText(coin(r.gph)..'/hr');b.icon:SetTexture(r.item and SF.item(r.item).icon or 134400);end;b:Show()
 end
 for i=#ranked+1,#rows do rows[i]:Hide() end
 empty:SetShown(#ranked==0);emptyHint:SetShown(#ranked==0);footer:SetText(#ranked..' recorded farms  |  Click to navigate');syncThumb()
end
local grip=CreateFrame('Button',nil,f);grip:SetSize(18,18);grip:SetPoint('BOTTOMRIGHT',-3,3);local handle=font(grip,13,P.muted);handle:SetPoint('CENTER');handle:SetText('///')
grip:SetScript('OnMouseDown',function() window:StartSizing('BOTTOMRIGHT') end);grip:SetScript('OnMouseUp',function() window:StopMovingOrSizing();save() end)
window:SetScript('OnSizeChanged',function() resizeContents();SF.refresh() end)
window:SetScript('OnShow',function() if SF.db then SF.db.shown=true;SF.refresh() end end)
f.CloseButton:SetScript('OnClick',function() save();if SF.db then SF.db.shown=false end;window:Hide() end)
local itemEvents=CreateFrame('Frame');itemEvents:RegisterEvent('GET_ITEM_INFO_RECEIVED');itemEvents:SetScript('OnEvent',function(_,_,id,success) SF.invalidateLiveValues();if success~=false and SF.savedItemLoaded(id) then SF.refresh() elseif SF.db and window:IsShown() then statusText() end end)
-- Independent settings window; no main-window opacity is inherited here.
trackingAppearance=false
local settings=CreateFrame('Frame','SmartFarmGoldSettings',UIParent)
settings:SetSize(340,355);settings:SetPoint('CENTER');settings:SetFrameStrata('DIALOG');settings:SetMovable(true);settings:SetClampedToScreen(true);settings:EnableMouse(true);settings:Hide()
fill(settings,'BACKGROUND',P.base);outline(settings)
local settingHead=CreateFrame('Frame',nil,settings);settingHead:SetPoint('TOPLEFT',1,-1);settingHead:SetPoint('TOPRIGHT',-1,-1);settingHead:SetHeight(40);fill(settingHead,'BACKGROUND',P.head)
local settingStripe=settingHead:CreateTexture(nil,'ARTWORK');settingStripe:SetColorTexture(unpack(P.accent));settingStripe:SetHeight(2);settingStripe:SetPoint('TOPLEFT');settingStripe:SetPoint('TOPRIGHT')
local settingsTitle=font(settingHead,15,P.text);settingsTitle:SetPoint('LEFT',12,0);settingsTitle:SetText('SmartFarmGold settings')
local settingsClose=CreateFrame('Button',nil,settingHead);settingsClose:SetSize(25,25);settingsClose:SetPoint('RIGHT',-8,0);local closeLabel=font(settingsClose,16,P.muted);closeLabel:SetPoint('CENTER');closeLabel:SetText('×')
settingsClose:SetScript('OnClick',function() settings:Hide() end)
settingHead:EnableMouse(true);settingHead:RegisterForDrag('LeftButton');settingHead:SetScript('OnDragStart',function() settings:StartMoving() end);settingHead:SetScript('OnDragStop',function() settings:StopMovingOrSizing() end)
local durationTitle=font(settings,12,P.accent);durationTitle:SetPoint('TOPLEFT',15,-52);durationTitle:SetText('DISCARD FARM')
local choices={}
local function updateChoices()
 for _,choice in ipairs(choices) do choice.mark:SetShown(SF.minimumMinutes(SF.db)==choice.minutes) end
end
for i,minutes in ipairs({5,10,15,30,0}) do
 local b=CreateFrame('Button',nil,settings);b:SetSize(310,23);b:SetPoint('TOPLEFT',15,-72-(i-1)*24)
 local bullet=CreateFrame('Frame',nil,b);bullet:SetSize(15,15);bullet:SetPoint('LEFT',0,0);fill(bullet,'BACKGROUND',P.button);outline(bullet)
 b.mark=bullet:CreateTexture(nil,'ARTWORK');b.mark:SetPoint('TOPLEFT',3,-3);b.mark:SetPoint('BOTTOMRIGHT',-3,3);b.mark:SetColorTexture(unpack(P.accent))
 local label=font(b,12,P.text);label:SetPoint('LEFT',bullet,'RIGHT',9,0);label:SetText(minutes==0 and 'Do not discard based on duration' or ('Less than '..minutes..' minutes'))
 b.minutes=minutes;choices[#choices+1]=b
 b:SetScript('OnClick',function() if SF.db then SF.db.minimumFarmMinutes=minutes;updateChoices();SF.refresh() end end)
end
local sliders={}
local function opacitySlider(key,label,y)
 local title=font(settings,12,P.text);title:SetPoint('TOPLEFT',15,y);title:SetText(label)
 local value=font(settings,12,P.accent);value:SetPoint('TOPRIGHT',-15,y)
 local slider=CreateFrame('Slider',nil,settings);slider:SetOrientation('HORIZONTAL');slider:SetMinMaxValues(0,100);slider:SetValueStep(5);if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end
 slider:SetSize(310,20);slider:SetPoint('TOPLEFT',15,y-18);slider:EnableMouse(true)
 local rail=slider:CreateTexture(nil,'BACKGROUND');rail:SetPoint('LEFT');rail:SetPoint('RIGHT');rail:SetHeight(6);rail:SetColorTexture(unpack(P.line))
 local thumb=slider:CreateTexture(nil,'ARTWORK');thumb:SetSize(12,18);thumb:SetColorTexture(unpack(P.accent));slider:SetThumbTexture(thumb)
 slider:SetScript('OnValueChanged',function(_,amount)
  value:SetText(string.format('%d%%',math.floor(amount+.5)))
  if SF.db then SF.db[key..'Opacity']=amount/100;if key=='window' then window:SetAlpha(opacity('window')) else applyOpacity(key) end end
 end)
 sliders[#sliders+1]={slider=slider,key=key,value=value}
end
opacitySlider('background','Background & borders opacity',-205)
opacitySlider('window','Entire window opacity',-265)
local function openSettings()
 if not SF.db then return end
 updateChoices()
 for _,entry in ipairs(sliders) do local n=opacity(entry.key)*100;entry.slider:SetValue(n);entry.value:SetText(string.format('%d%%',math.floor(n+.5))) end
 settings:Show()
end
f.SettingsButton:SetScript('OnClick',openSettings)
trackingAppearance=true
local tick=0;window:SetScript('OnUpdate',function(_,dt) tick=tick+dt;if tick>=1 then tick=0;if SF.db then statusText() end end end)
SLASH_SMARTFARMGOLD1='/sfg';SlashCmdList.SMARTFARMGOLD=function(msg) if msg=='settings' then openSettings();return end;window:Show() end
SLASH_SMARTFARMBOTH1='/sf'
SlashCmdList.SMARTFARMBOTH=function()
 if SmartFarmGoldWindow then SmartFarmGoldWindow:Show() end
 if SmartFarmExpWindow then SmartFarmExpWindow:Show() end
end
local login=CreateFrame('Frame');login:RegisterEvent('PLAYER_LOGIN');login:SetScript('OnEvent',function()
 if not SF.init() then return end
 if SF.db.shown==false then window:Hide() end
 SF.restoreDraft()
 local p=SF.db.position
 if p then window:ClearAllPoints();window:SetPoint('CENTER',UIParent,'CENTER',p.x,p.y);window:SetSize(math.max(minWidth,math.min(760,p.w)),math.max(minHeight,math.min(700,p.h))) end
 resizeContents();applyOpacity('background');window:SetAlpha(opacity('window'))
 SF.refresh();if SF.db.shown==false then window:Hide() else window:Show() end
end)
