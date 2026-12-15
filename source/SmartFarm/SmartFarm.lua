local _,SF=...
local f=CreateFrame('Frame','SmartFarmWindow',UIParent,'BasicFrameTemplateWithInset')
f:SetSize(420,360);f:SetPoint('CENTER',UIParent,'CENTER',0,100);f:SetMovable(true);f:SetClampedToScreen(true);f:EnableMouse(true);f:RegisterForDrag('LeftButton')
f.TitleText:SetText('SmartFarm | Personal Farms')
f:SetResizable(true);if f.SetResizeBounds then f:SetResizeBounds(260,200,760,700) end
local function save()
 if not SF.db then return end
 local x,y=f:GetCenter();local px,py=UIParent:GetCenter()
 if x and y and px and py then SF.db.position={x=x-px,y=y-py,w=f:GetWidth(),h=f:GetHeight()} end
end
f:SetScript('OnDragStart',f.StartMoving);f:SetScript('OnDragStop',function(self) self:StopMovingOrSizing();save() end)
local function button(text,w,fn)
 local b=CreateFrame('Button',nil,f,'UIPanelButtonTemplate');b:SetSize(w,25);b:SetText(text);b:SetScript('OnClick',fn);return b
end
local track=button('Start Tracking',128,function() SF.toggle() end);track:SetPoint('TOPLEFT',12,-31)
local scan=button('Scan AH',105,function() SF.startScan() end);scan:SetPoint('LEFT',track,'RIGHT',5,0)
local status=f:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall');status:SetPoint('TOPLEFT',12,-64);status:SetPoint('RIGHT',-12,0);status:SetJustifyH('LEFT');status:SetWordWrap(false)
local scroll=CreateFrame('ScrollFrame',nil,f,'UIPanelScrollFrameTemplate');scroll:SetPoint('TOPLEFT',12,-84);scroll:SetPoint('BOTTOMRIGHT',-30,18)
local content=CreateFrame('Frame',nil,scroll);content:SetSize(1,1);scroll:SetScrollChild(content)
local rows={}
local function coin(v)
 v=math.max(0,math.floor(v+.5));return string.format('%dg %02ds %02dc',math.floor(v/10000),math.floor(v/100)%100,v%100)
end
local function pin(farm)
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
 for _,l in ipairs(r.loot) do GameTooltip:AddLine(l.quantity..' x '..l.name..' | '..coin(l.value)..' ('..l.source..')'..(r.farm.kills>0 and string.format(' | %.2f units/100 kills',100*l.quantity/r.farm.kills) or ''),.8,.8,.8,true) end
 GameTooltip:AddLine('Left click: navigate | Right click: delete',.5,1,.5);GameTooltip:Show()
end
StaticPopupDialogs.SMARTFARM_DELETE={text='Delete this recorded farm permanently?',button1=YES,button2=NO,OnAccept=function(_,id)
 for i,v in ipairs(SF.db.farms) do if v.id==id then table.remove(SF.db.farms,i);break end end
 SF.refresh()
end,timeout=0,whileDead=true,hideOnEscape=true}
local function row(i)
 if rows[i] then return rows[i] end
 local b=CreateFrame('Button',nil,content);b:SetHeight(44);b:SetHighlightTexture('Interface\\QuestFrame\\UI-QuestTitleHighlight','ADD');b:RegisterForClicks('LeftButtonUp','RightButtonUp')
 b.icon=b:CreateTexture(nil,'ARTWORK');b.icon:SetSize(24,24);b.icon:SetPoint('LEFT',2,0)
 b.name=b:CreateFontString(nil,'OVERLAY','GameFontNormal');b.name:SetPoint('TOPLEFT',32,-5);b.name:SetJustifyH('LEFT');b.name:SetWordWrap(false)
 b.detail=b:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall');b.detail:SetPoint('TOPLEFT',32,-23);b.detail:SetJustifyH('LEFT');b.detail:SetWordWrap(false)
 b.gold=b:CreateFontString(nil,'OVERLAY','GameFontNormalSmall');b.gold:SetPoint('TOPRIGHT',-2,-5)
 b:SetScript('OnEnter',tooltip);b:SetScript('OnLeave',function() GameTooltip:Hide() end)
 b:SetScript('OnClick',function(self,click) if not self.value then return end;if click=='RightButton' then StaticPopup_Show('SMARTFARM_DELETE',nil,nil,self.value.farm.id) else pin(self.value.farm) end end)
 rows[i]=b;return b
end
local function statusText()
 local a=SF.active()
 track:SetText(a and 'Stop Tracking' or 'Start Tracking');scan:SetText(SF.scanning() and 'Cancel Scan' or 'Scan AH')
 if a then status:SetText(string.format('Recording | %d:%02d | %d kills',math.floor((GetTime()-a.start)/60),math.floor((GetTime()-a.start)%60),a.kills));return end
 if SF.scanStatus then status:SetText(SF.scanStatus);return end
 local m=SF.market();status:SetText(m.at and ('AH prices: '..date('%m/%d %H:%M',m.at)) or 'No AH scan yet | vendor values')
end
function SF.refresh()
 if not SF.db then return end
 statusText();local ranked=SF.rank(SF.db,SF.market());local w=math.max(1,f:GetWidth()-44)
 content:SetWidth(w);content:SetHeight(math.max(1,#ranked*45))
 for i,r in ipairs(ranked) do
  local b=row(i);b.value=r;b:ClearAllPoints();b:SetPoint('TOPLEFT',0,-(i-1)*45);b:SetWidth(w)
  b.name:SetWidth(math.max(1,w-140));b.detail:SetWidth(math.max(1,w-36));b.name:SetText(i..'. '..r.name);b.detail:SetText(r.farm.zone..' | '..r.mob)
  b.gold:SetText(coin(r.gph)..'/hr');b.icon:SetTexture(r.item and SF.item(r.item).icon or 134400);b:Show()
 end
 for i=#ranked+1,#rows do rows[i]:Hide() end
 if #ranked==0 and not SF.active() and not SF.scanStatus then status:SetText('No farms yet. Start tracking for 15+ min.') end
end
local grip=CreateFrame('Button',nil,f);grip:SetSize(18,18);grip:SetPoint('BOTTOMRIGHT',-3,3);grip:SetNormalTexture('Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up')
grip:SetScript('OnMouseDown',function() f:StartSizing('BOTTOMRIGHT') end);grip:SetScript('OnMouseUp',function() f:StopMovingOrSizing();save() end)
f:SetScript('OnSizeChanged',function() SF.refresh() end)
f:SetScript('OnShow',function() if SF.db then SF.db.shown=true;SF.refresh() end end)
f.CloseButton:SetScript('OnClick',function() if SF.db then SF.db.shown=false end;f:Hide() end)
local itemEvents=CreateFrame('Frame');itemEvents:RegisterEvent('GET_ITEM_INFO_RECEIVED');itemEvents:SetScript('OnEvent',function() SF.refresh() end)
local tick=0;f:SetScript('OnUpdate',function(_,dt) tick=tick+dt;if tick>=1 then tick=0;if SF.db then statusText() end end end)
SLASH_SMARTFARM1='/sf';SlashCmdList.SMARTFARM=function() f:Show() end
local login=CreateFrame('Frame');login:RegisterEvent('PLAYER_LOGIN');login:SetScript('OnEvent',function()
 if not SF.init() then return end
 local p=SF.db.position
 if p then f:ClearAllPoints();f:SetPoint('CENTER',UIParent,'CENTER',p.x,p.y);f:SetSize(math.max(260,p.w),math.max(200,p.h)) end
 SF.refresh();if SF.db.shown==false then f:Hide() else f:Show() end
end)
