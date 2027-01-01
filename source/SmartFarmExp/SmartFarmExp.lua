local _,S=...
-- All surfaces use solid vertex colors. No Blizzard inset, parchment, or tiled backdrop.
local P={base={.055,.088,.096,.97},head={.085,.145,.15,1},line={.24,.38,.37,1},accent={.43,.77,.64,1},text={.93,.96,.94,1},muted={.64,.74,.73,1},gold={1,.82,.43,1},row={.085,.125,.13,.95},alt={.068,.105,.11,.95},hover={.15,.26,.25,1},button={.13,.25,.23,1},danger={.37,.16,.16,1}}
local function fill(parent,layer,color)
 local tex=parent:CreateTexture(nil,layer);tex:SetAllPoints(parent);tex:SetColorTexture(unpack(color));return tex
end
local function line(parent,point,vertical,color)
 local tex=parent:CreateTexture(nil,'BORDER');tex:SetColorTexture(unpack(color or P.line))
 if vertical then tex:SetWidth(1);tex:SetPoint(point,parent,point,0,0);tex:SetPoint(point=='TOPLEFT' and 'BOTTOMLEFT' or 'BOTTOMRIGHT',parent,point=='TOPLEFT' and 'BOTTOMLEFT' or 'BOTTOMRIGHT',0,0)
 else tex:SetHeight(1);tex:SetPoint(point,parent,point,0,0);tex:SetPoint(point=='TOPLEFT' and 'TOPRIGHT' or 'BOTTOMRIGHT',parent,point=='TOPLEFT' and 'TOPRIGHT' or 'BOTTOMRIGHT',0,0) end
 return tex
end
local function outline(parent)
 line(parent,'TOPLEFT',false);line(parent,'BOTTOMLEFT',false);line(parent,'TOPLEFT',true);line(parent,'TOPRIGHT',true)
end
local function font(parent,size,color)
 local fs=parent:CreateFontString(nil,'OVERLAY','GameFontHighlight')
 fs:SetFont(STANDARD_TEXT_FONT or 'Fonts\\FRIZQT__.TTF',size,'');fs:SetTextColor(unpack(color or P.text));fs:SetShadowOffset(0,0)
 return fs
end
local f=CreateFrame('Frame','SmartFarmExpWindow',UIParent)
f:SetFrameStrata('MEDIUM');fill(f,'BACKGROUND',P.base);outline(f)
local head=CreateFrame('Frame',nil,f);head:SetPoint('TOPLEFT',1,-1);head:SetPoint('TOPRIGHT',-1,-1);head:SetHeight(40);fill(head,'BACKGROUND',P.head)
local stripe=head:CreateTexture(nil,'ARTWORK');stripe:SetColorTexture(unpack(P.accent));stripe:SetHeight(2);stripe:SetPoint('TOPLEFT');stripe:SetPoint('TOPRIGHT')
local emblem=font(head,12,P.accent);emblem:SetPoint('LEFT',12,0);emblem:SetText('SFE')
f.TitleText=font(head,15,P.text);f.TitleText:SetPoint('LEFT',emblem,'RIGHT',10,0);f.TitleText:SetText('SmartFarmExp')
local sub=font(head,10,P.muted);sub:SetPoint('LEFT',f.TitleText,'RIGHT',10,0);sub:SetText('PERSONAL FARMS')
f.CloseButton=CreateFrame('Button',nil,head);f.CloseButton:SetSize(25,25);f.CloseButton:SetPoint('RIGHT',-8,0)
local closeBG=fill(f.CloseButton,'BACKGROUND',P.head);local closeText=font(f.CloseButton,16,P.muted);closeText:SetPoint('CENTER');closeText:SetText('×')
f.CloseButton:SetScript('OnEnter',function() closeBG:SetColorTexture(unpack(P.danger));closeText:SetTextColor(unpack(P.text)) end)
f.CloseButton:SetScript('OnLeave',function() closeBG:SetColorTexture(unpack(P.head));closeText:SetTextColor(unpack(P.muted)) end)
f:SetSize(420,360);f:SetPoint('CENTER',UIParent,'CENTER',436,100);f:SetMovable(true);f:SetClampedToScreen(true);f:EnableMouse(true);f:RegisterForDrag('LeftButton')
head:EnableMouse(true);head:RegisterForDrag('LeftButton')
f:SetResizable(true);if f.SetResizeBounds then f:SetResizeBounds(300,240,760,700) end
local function save()
 if not S.db then return end
 local x,y=f:GetCenter();local px,py=UIParent:GetCenter()
 if x and y and px and py then S.db.position={x=x-px,y=y-py,w=f:GetWidth(),h=f:GetHeight()} end
end
head:SetScript('OnDragStart',function() f:StartMoving() end);head:SetScript('OnDragStop',function() f:StopMovingOrSizing();save() end)
local function button(text,w,fn)
 local b=CreateFrame('Button',nil,f);b:SetSize(w,30);outline(b);b.bg=fill(b,'BACKGROUND',P.button);b.normal=P.button
 local caption=font(b,12,P.text);caption:SetPoint('CENTER')
 function b:SetText(v) caption:SetText(v) end
 b:SetText(text);b:SetScript('OnClick',fn)
 b:SetScript('OnEnter',function() b.bg:SetColorTexture(unpack(P.hover)) end)
 b:SetScript('OnLeave',function() b.bg:SetColorTexture(unpack(b.normal)) end)
 b:SetScript('OnMouseDown',function() caption:SetPoint('CENTER',0,-1) end)
 b:SetScript('OnMouseUp',function() caption:SetPoint('CENTER',0,0) end)
 return b
end
local track=button('Start Tracking',128,function() S.toggle() end);track:SetPoint('TOPLEFT',12,-52)
local pause=button('Pause Tracking',120,function() S.pauseToggle() end);pause:SetPoint('LEFT',track,'RIGHT',5,0)
local reset=button('Reset Tracking',128,function() S.reset() end);reset:SetPoint('LEFT',pause,'RIGHT',5,0)
local status=font(f,11,P.muted);status:SetPoint('TOPLEFT',13,-93);status:SetPoint('RIGHT',-13,0);status:SetJustifyH('LEFT');status:SetWordWrap(false)
local etaLabel=font(f,12,P.muted);etaLabel:SetPoint('TOPLEFT',13,-111);etaLabel:SetText('Time to level:')
local etaValue=font(f,14,P.accent);etaValue:SetPoint('TOPLEFT',etaLabel,'TOPRIGHT',7,1);etaValue:SetPoint('TOPRIGHT',f,'TOPRIGHT',-13,-110);etaValue:SetJustifyH('LEFT');etaValue:SetWordWrap(false);etaValue:SetText('--')
local heading=CreateFrame('Frame',nil,f);heading:SetPoint('TOPLEFT',12,-135);heading:SetPoint('TOPRIGHT',-12,-135);heading:SetHeight(24);fill(heading,'BACKGROUND',P.head)
local col1=font(heading,10,P.muted);col1:SetPoint('LEFT',10,0);col1:SetText('RECORDED FARM')
local col2=font(heading,10,P.gold);col2:SetPoint('RIGHT',10,0);col2:SetText('XP / HOUR')
local scroll=CreateFrame('ScrollFrame',nil,f);scroll:SetPoint('TOPLEFT',12,-162);scroll:SetPoint('BOTTOMRIGHT',-22,26);scroll:EnableMouseWheel(true)
local rail=CreateFrame('Frame',nil,f);rail:SetPoint('TOPLEFT',scroll,'TOPRIGHT',4,0);rail:SetPoint('BOTTOMRIGHT',scroll,'BOTTOMRIGHT',10,0);fill(rail,'BACKGROUND',P.head)
local thumb=rail:CreateTexture(nil,'ARTWORK');thumb:SetColorTexture(unpack(P.accent));thumb:SetWidth(4)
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
local emptyHint=font(f,11,P.muted);emptyHint:SetPoint('TOP',empty,'BOTTOM',0,-8);emptyHint:SetText('Start tracking and kill your first mob.')
local footer=font(f,10,P.muted);footer:SetPoint('BOTTOMLEFT',13,8);footer:SetText('Click a farm to navigate')
local content=CreateFrame('Frame',nil,scroll);content:SetSize(1,1);scroll:SetScrollChild(content)
local rows={}
local function number(v) return string.format('%.0f',v or 0) end
local function duration(v)
 if not v then return '--' end
 if v>=3600 then return string.format('%dh %02dm',math.floor(v/3600),math.floor(v/60)%60) end
 return string.format('%dm %02ds',math.floor(v/60),math.floor(v%60))
end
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
 local a=r.farm;local l=UnitLevel('player')
 GameTooltip:SetOwner(self,'ANCHOR_RIGHT');GameTooltip:SetText(r.name)
 GameTooltip:AddLine(a.zone,1,1,1,true)
 if a.x and a.y then GameTooltip:AddLine(string.format('Start: %.1f, %.1f',a.x*100,a.y*100)) end
 GameTooltip:AddLine(string.format('%s | %d kills | %.0f/hr',duration(r.seconds),a.kills,r.kph))
 GameTooltip:AddLine('Actual XP: '..number(a.xp)..' | '..number(r.measured)..'/hr')
 GameTooltip:AddLine('Estimated sustained XP/hr at level '..l..': '..number(r.rate),1,.82,.3,true)
 local left,rest=S.remaining()
 GameTooltip:AddLine('Estimated time to level: '..duration(left and l<60 and S.eta(r.rate,left,rest) or nil))
 GameTooltip:AddLine('Projections assume the same kill pace, group composition and XP bonuses.',.65,.75,.73,true)
 local targets=S.benchmarks(l,r.mode)
 GameTooltip:AddLine(string.format('Poor: %s | Decent: %s | Good: %s | Excellent: %s',number(targets.poor),number(targets.decent),number(targets.good),number(targets.excellent)),.8,.8,.8,true)
 GameTooltip:AddLine(string.format('%s profile | %d qualifying saved farms | %.0f%% of base',r.mode,targets.samples,100*targets.factor),.65,.75,.73,true)
 if r.seconds<60 or a.kills<5 then GameTooltip:AddLine('Early sample; rate still stabilizing.',1,.75,.3,true) end
 if r.coverage<1 then GameTooltip:AddLine('Incomplete XP or mob-level attribution; estimate is a lower bound.',1,.65,.3,true) end
 local mobs={};for _,m in pairs(a.mobs) do mobs[#mobs+1]=m end
 table.sort(mobs,function(x,y) return x.count>y.count end)
 for _,m in ipairs(mobs) do
  GameTooltip:AddLine(string.format('%s (L%s) | %d kills | %.0f XP/kill',m.name,tostring(m.level or '?'),m.count,m.xp/math.max(1,m.count)),.8,.8,.8,true)
  GameTooltip:AddLine(m.zone..' | recorded at L'..m.playerLevel..' | '..m.context..(m.x and string.format(' | %.1f, %.1f',m.x*100,m.y*100) or ''),.65,.75,.73,true)
 end
 GameTooltip:AddLine(r.live and 'Live recording | Left click: navigate' or 'Left click: navigate | Right click: delete',.5,1,.5);GameTooltip:Show()
end
StaticPopupDialogs.SMARTFARMEXP_DELETE={text='Delete this recorded farm permanently?',button1=YES,button2=NO,OnAccept=function(_,id)
 for i,v in ipairs(S.db.farms) do if v.id==id then table.remove(S.db.farms,i);break end end
 S.refresh()
end,timeout=0,whileDead=true,hideOnEscape=true}
StaticPopupDialogs.SMARTFARMEXP_RESET={text='Reset current recording only? Saved farms will stay.',button1=YES,button2=NO,OnAccept=function() S.reset() end,timeout=0,whileDead=true,hideOnEscape=true}
reset:SetScript('OnClick',function() if S.active() then StaticPopup_Show('SMARTFARMEXP_RESET') end end)
local function row(i)
 if rows[i] then return rows[i] end
 local b=CreateFrame('Button',nil,content);b:SetHeight(48);b.normal=i%2==0 and P.alt or P.row;b.bg=fill(b,'BACKGROUND',b.normal);b:RegisterForClicks('LeftButtonUp','RightButtonUp')
 b.icon=b:CreateTexture(nil,'ARTWORK');b.icon:SetSize(28,28);b.icon:SetPoint('LEFT',8,0)
 b.name=font(b,12,P.text);b.name:SetPoint('TOPLEFT',44,-8);b.name:SetJustifyH('LEFT');b.name:SetWordWrap(false)
 b.detail=font(b,10,P.muted);b.detail:SetPoint('TOPLEFT',44,-27);b.detail:SetJustifyH('LEFT');b.detail:SetWordWrap(false)
 b.rate=font(b,12,P.gold);b.rate:SetPoint('TOPRIGHT',-8,-8)
 b:SetScript('OnEnter',function(self) self.bg:SetColorTexture(unpack(P.hover));tooltip(self) end);b:SetScript('OnLeave',function(self) self.bg:SetColorTexture(unpack(self.normal));GameTooltip:Hide() end)
 b:SetScript('OnClick',function(self,click) if not self.value then return end;if click=='RightButton' and not self.value.live then StaticPopup_Show('SMARTFARMEXP_DELETE',nil,nil,self.value.farm.id) else pin(self.value.farm) end end)
 rows[i]=b;return b
end
local function statusText(l,ranked,currentTargets)
 local a=S.active()
 local compact=f:GetWidth()<370
 track:SetText(a and (compact and 'Stop' or 'Stop Tracking') or (compact and 'Start' or 'Start Tracking'))
 pause:SetText(a and a.paused and (compact and 'Resume' or 'Resume Tracking') or (compact and 'Pause' or 'Pause Tracking'))
 reset:SetText(compact and 'Reset' or 'Reset Tracking')
 pause:SetEnabled(a~=nil);reset:SetEnabled(a~=nil)
 track.normal=a and P.danger or P.button;track.bg:SetColorTexture(unpack(track.normal));status:SetTextColor(unpack(a and P.accent or P.muted))
 if a then
  local elapsed=S.elapsed();local rate=a.xp*3600/math.max(1,elapsed)
  status:SetText(string.format('%s | %s | %s XP/h',a.paused and 'Paused' or 'Recording',duration(elapsed),number(rate)))
 elseif l>=60 then status:SetText('Level 60 | Maximum level reached')
 else status:SetText(string.format('Level %d | Green target: %s XP/h',l,number(currentTargets.good))) end
 local rate,source,coverage=S.forecast(l,ranked,S.context())
 local left,rest=S.remaining()
 if l>=60 then etaValue:SetText('Max level')
 elseif rate and left then
  local estimate=duration(S.eta(rate,left,rest))
  local note=source:gsub('instance%-','dungeon ')
  if compact then note=a and (a.paused and 'paused' or 'current') or 'best saved' end
  etaValue:SetText((coverage<.8 and '~' or '')..estimate..' | '..note)
 elseif source=='waiting for kills' then etaValue:SetText('-- | waiting for kills')
 else etaValue:SetText('-- | no reliable farm') end
end
function S.refresh()
 if not S.db then return end
 local level=UnitLevel('player');local ranked=S.rank(level);local currentMode=S.context()
 local benchmarks={[currentMode]=S.benchmarks(level,currentMode)}
 statusText(level,ranked,benchmarks[currentMode])
 local w=math.max(1,f:GetWidth()-34);sub:SetShown(f:GetWidth()>=405)
 local bw=math.floor((f:GetWidth()-34)/3);track:SetWidth(bw);pause:SetWidth(bw);reset:SetWidth(bw)
 content:SetWidth(w);content:SetHeight(math.max(1,#ranked*50))
 for i,r in ipairs(ranked) do
  local b=row(i);b.value=r;b:ClearAllPoints();b:SetPoint('TOPLEFT',0,-(i-1)*50);b:SetWidth(w)
  b.name:SetWidth(math.max(1,w-165));b.detail:SetWidth(math.max(1,w-52));b.name:SetText((r.live and '• ' or i..'. ')..r.name);b.detail:SetText(r.farm.zone..' | '..number(r.kph)..' kills/h')
  local targets=benchmarks[r.mode];if not targets then targets=S.benchmarks(level,r.mode);benchmarks[r.mode]=targets end
  local tier=S.tier(r.rate,targets)
  local early=r.seconds<60 or r.farm.kills<5
  local color=early or r.coverage<.8
  if color or level>=60 then b.normal=i%2==0 and P.alt or P.row;b.rate:SetTextColor(unpack(P.muted))
  elseif tier=='excellent' then b.normal={.09,.35,.22,.96};b.rate:SetTextColor(.7,1,.78,1)
  elseif tier=='good' then b.normal={.09,.25,.17,.96};b.rate:SetTextColor(.5,1,.69,1)
  elseif tier=='poor' then b.normal={.32,.12,.14,.96};b.rate:SetTextColor(1,.48,.48,1)
  elseif tier=='below' then b.normal={.29,.19,.11,.96};b.rate:SetTextColor(1,.65,.39,1)
  else b.normal={.27,.23,.12,.96};b.rate:SetTextColor(1,.82,.43,1) end
  b.bg:SetColorTexture(unpack(b.normal));b.rate:SetText((r.coverage<.8 and '~' or '')..number(r.rate)..'/hr');b.icon:SetTexture(136243);b:Show()
 end
 for i=#ranked+1,#rows do rows[i]:Hide() end
 empty:SetShown(#ranked==0);emptyHint:SetShown(#ranked==0);footer:SetText(#ranked..' farms | XP/hr excludes rested bonus');syncThumb()
end
local grip=CreateFrame('Button',nil,f);grip:SetSize(18,18);grip:SetPoint('BOTTOMRIGHT',-3,3);local handle=font(grip,13,P.muted);handle:SetPoint('CENTER');handle:SetText('///')
grip:SetScript('OnMouseDown',function() f:StartSizing('BOTTOMRIGHT') end);grip:SetScript('OnMouseUp',function() f:StopMovingOrSizing();save() end)
f:SetScript('OnSizeChanged',function() S.refresh() end)
f:SetScript('OnShow',function() if S.db then S.db.shown=true;S.refresh() end end)
f.CloseButton:SetScript('OnClick',function() save();if S.db then S.db.shown=false end;f:Hide() end)

local tick=0;f:SetScript('OnUpdate',function(_,dt) tick=tick+dt;if tick>=1 then tick=0;if S.db then S.refresh() end end end)
SLASH_SMARTFARMEXP1='/sfe';SlashCmdList.SMARTFARMEXP=function(msg)
 local goal=tonumber(msg and msg:match('^goal%s+(%d+)$'))
 if goal and goal>0 and S.db then S.db.benchmarkScale=goal/40000;S.refresh()
 elseif msg=='goal reset' and S.db then S.db.benchmarkScale=nil;S.refresh() end
 f:Show()
end
-- Both addons register the same dispatcher so load order never matters.
SLASH_SMARTFARMBOTH1='/sf'
SlashCmdList.SMARTFARMBOTH=function()
 if SmartFarmGoldWindow then SmartFarmGoldWindow:Show() end
 if SmartFarmExpWindow then SmartFarmExpWindow:Show() end
end
local login=CreateFrame('Frame');login:RegisterEvent('PLAYER_LOGIN');login:SetScript('OnEvent',function()
 if not S.init() then return end
 S.restoreDraft()
 local p=S.db.position
 if p then f:ClearAllPoints();f:SetPoint('CENTER',UIParent,'CENTER',p.x,p.y);f:SetSize(math.max(300,p.w),math.max(240,p.h)) end
 S.refresh();if S.db.shown==false then f:Hide() else f:Show() end
end)
