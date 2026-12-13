-- SmartFarm sale alerts. Tracking approach informed by AuctionPayday (MIT, vdebeaupte).
local frame=CreateFrame('Frame')
local db, char, opened, preview, current, elapsed
local queue={}
local dragging=false
local A=C_AuctionHouse
local E=Enum or {}
local soldStatus=E.AuctionStatus and E.AuctionStatus.Sold or 1
local soldNotice=E.AuctionHouseNotification and E.AuctionHouseNotification.AuctionSold
local function safe(fn,...)
 if not fn then return end
 local ok,v=pcall(fn,...); if ok then return v end
end
local function plain(s)
 if type(s)~='string' or (issecretvalue and issecretvalue(s)) then return end
 return safe(function() return s:match('|h%[(.-)%]|h') or s:match('^%[(.-)%]$') or s end)
end
local function salePattern(fmt)
 if type(fmt)~='string' then return end
 local token='\001';fmt=fmt:gsub('%%[%d]+%$s',token):gsub('%%s',token)
 return '^'..fmt:gsub('[%(%)%.%+%-%*%?%[%]%^%$%%]','%%%0'):gsub(token,'(.+)')..'$'
end
local pattern=salePattern(ERR_AUCTION_SOLD_S)
local function saleName(text)
 if type(text)~='string' then return end
 local captured=pattern and safe(string.match,text,pattern)
 return plain(captured or text)
end
local function money(n)
 n=math.floor(n); local g=math.floor(n/10000); local s=math.floor(n/100)%100; local c=n%100
 return (g>0 and g..'g ' or '')..(s>0 and s..'s ' or '')..(c>0 and c..'c' or (g==0 and s==0 and '0c' or ''))
end
local alert=CreateFrame('Frame',nil,UIParent); alert:SetFrameStrata('HIGH'); alert:SetMovable(true); alert:SetClampedToScreen(true); alert:RegisterForDrag('LeftButton'); alert:Hide()
local font=alert:CreateFontString(nil,'OVERLAY','GameFontNormalLarge'); font:SetPoint('CENTER'); font:SetTextColor(1,.85,.35); font:SetJustifyH('CENTER'); font:SetShadowColor(0,0,0,1); font:SetShadowOffset(1,-1)
local function layout()
 local path=STANDARD_TEXT_FONT or 'Fonts\\FRIZQT__.TTF'
 local ok,result=pcall(font.SetFont,font,path,db.size,'OUTLINE')
 if not ok or result==false then
  local fallback=GameFontNormalLarge and GameFontNormalLarge:GetFont()
  if fallback then pcall(font.SetFont,font,fallback,db.size,'OUTLINE') end
 end
 -- The inherited font is always usable before assigning any text.
 font:SetWidth(0);font:SetHeight(0)
 local width=math.max(60,math.min(UIParent:GetWidth()-30,font:GetStringWidth()+16))
 alert:SetSize(width,math.max(db.size+18,font:GetStringHeight()+16))
 font:SetWidth(width-8)
end
local function position() alert:ClearAllPoints(); alert:SetPoint('CENTER',UIParent,'CENTER',db.x,db.y) end
local function nextAlert()
 if preview or not db then return end
 current=table.remove(queue,1); elapsed=0
 if not current or not db.enabled then current=nil; alert:EnableMouse(false); alert:Hide(); return end
 layout();font:SetText(current);layout();position();alert:SetAlpha(1);alert:SetFrameStrata('TOOLTIP');alert:SetFrameLevel(200);font:Show();alert:EnableMouse(false);alert:Show();alert:Raise()
end
alert:SetScript('OnUpdate',function(self,dt)
 if preview or not current then return end
 elapsed=elapsed+dt; local fade=math.min(.5,db.duration/2)
 self:SetAlpha(math.max(0,math.min(1,(db.duration-elapsed)/fade)))
 if elapsed>=db.duration then nextAlert() end
end)
local function savePosition()
 local x,y=alert:GetCenter();local px,py=UIParent:GetCenter()
 if db and x and y and px and py then db.x=x-px;db.y=y-py end
end
local function endDrag()
 if dragging then alert:StopMovingOrSizing();dragging=false;savePosition();position() end
end
alert:SetScript('OnDragStart',function(self) if preview then dragging=true;self:StartMoving() end end)
alert:SetScript('OnDragStop',endDrag)
local function notify(s,amount,estimated,unit)
 if s.shown or not s.name then return end
 if amount and amount<=0 then amount=nil end
 if not amount then
  if s.pendingShown then return end
  s.pendingShown=true
 else s.shown=true end
 if not db.enabled then return end
 if amount then
  queue[#queue+1]='Your '..s.name..' has sold for '..(estimated and '~' or '')..money(amount):gsub('%s+$','')..(unit and ' each.' or '.')
 else queue[#queue+1]='Your '..s.name..' has sold. Price pending.' end
 if not current and not preview then nextAlert() end
end
local function query() if opened and A then safe(A.QueryOwnedAuctions,{}) end end
local function record(name,id,source)
 if not char or not name then return end
 local now=time()
 for _,s in ipairs(char.sales) do
  if now-s.at>=0 and now-s.at<=8 and s.name==name and not s[source] and (not id or not s.id or id==s.id) then s[source]=true; return end
 end
 local listing=id and char.listings[id]; local found=id
 if not listing then
  for k,v in pairs(char.listings) do if v.name==name and (not listing or v.price/math.max(1,v.commodity and 1 or v.qty)<listing.price/math.max(1,listing.commodity and 1 or listing.qty)) then found=k; listing=v end end
 end
 local s={name=name,id=found,at=now,[source]=true}; char.sales[#char.sales+1]=s
 if listing and listing.price and listing.price>0 then
  local partial=listing.commodity and listing.qty>1
  notify(s,listing.price,true,partial)
  -- Quantity sold is unknown for commodities; keep the unit-price snapshot.
  if not partial then char.listings[found]=nil end
 else notify(s,nil,false) end
 if opened then C_Timer.After(1,query) end
end
local function scan()
 if not opened or not char or not A then return end
 local list={}
 if A.GetNumOwnedAuctions and A.GetOwnedAuctionInfo then
  local count=safe(A.GetNumOwnedAuctions); if type(count)~='number' then return end
  for i=1,count do local v=safe(A.GetOwnedAuctionInfo,i); if not v then return end; list[#list+1]=v end
 elseif A.GetOwnedAuctions then list=safe(A.GetOwnedAuctions); if type(list)~='table' then return end else return end
 local map=C_Map and safe(C_Map.GetBestMapForUnit,'player'); local neutral=map==1434 or map==1446 or map==1452
 local fresh={}; local used={}; local now=time()
 for k,v in pairs(char.listings) do if v.neutral~=neutral then fresh[k]=v end end
 for _,v in ipairs(list) do
  local id=v.auctionID; local item=v.itemKey and v.itemKey.itemID
  local name=(item and safe(C_Item and C_Item.GetItemInfo or GetItemInfo,item)) or plain(v.itemLink)
  if not name and item then safe(C_Item and C_Item.RequestLoadItemDataByID,item) end
  local qty=v.quantity or 1
  if id and name and v.status==soldStatus then
   local paid=v.bidAmount; if not paid or paid<=0 then paid=v.buyoutAmount end
   if paid and paid>0 and v.timeLeftSeconds then
    local at=now+v.timeLeftSeconds-3600; local match,best
    for _,s in ipairs(char.sales) do if not used[s] and s.id==id and (not s.exact or s.qty==qty) and math.abs(s.at-at)<=120 then local gap=math.abs(s.at-at); if not best or gap<best then match=s;best=gap end end end
    if not match then for _,s in ipairs(char.sales) do if not used[s] and not s.exact and s.name==name and math.abs(s.at-at)<=120 then match=s;break end end end
    if not match then match={name=name,id=id,at=at}; char.sales[#char.sales+1]=match end
    used[match]=true; match.exact=true;match.id=id;match.qty=qty;match.at=at; notify(match,paid,false)
   end
  elseif id and v.status~=soldStatus then
   local price=v.buyoutAmount; if not price or price<=0 then price=v.bidAmount or 0 end
   local cs=item and safe(A.GetItemCommodityStatus,item); local commodity=qty>1
   if cs~=nil and E.ItemCommodityStatus then if cs==E.ItemCommodityStatus.Item then commodity=false elseif cs==E.ItemCommodityStatus.Commodity then commodity=true end end
   if name then fresh[id]={name=name,price=price,qty=qty,commodity=commodity,neutral=neutral} elseif char.listings[id] then fresh[id]=char.listings[id] end
  end
 end
 char.listings=fresh
end
local U=SmartFarmUI
local settings=U.Panel('SmartFarmSaleSettings',370,424,'FULLSCREEN_DIALOG')
U.Label(settings,'GameFontNormalLarge',15,-12,'SmartFarm Settings')
local check=CreateFrame('CheckButton',nil,settings,'UICheckButtonTemplate');check:SetSize(26,26);check:SetPoint('TOPLEFT',14,-44)
local label=settings:CreateFontString(nil,'OVERLAY','GameFontNormal');label:SetPoint('LEFT',check,'RIGHT',5,0);label:SetText('Enable auction sale notifications')
check:SetScript('OnClick',function(self) db.enabled=not not self:GetChecked();if not db.enabled then queue={};current=nil;if not preview then alert:Hide() end end end)
local function slider(key,title,lo,hi,step,y,format)
 local s=CreateFrame('Slider','SmartFarmSale'..key,settings,'OptionsSliderTemplate');s:SetPoint('TOPLEFT',30,y);s:SetWidth(310);s:SetMinMaxValues(lo,hi);s:SetValueStep(step);s:SetObeyStepOnDrag(true)
 local function fmt(v) return format and format(v) or tostring(v) end
 _G[s:GetName()..'Low']:SetText(fmt(lo));_G[s:GetName()..'High']:SetText(fmt(hi))
 local function update(v) _G[s:GetName()..'Text']:SetText(title..': '..fmt(v)) end
 s:SetScript('OnValueChanged',function(self,v) if not db then return end;db[key]=math.max(lo,math.min(hi,math.floor(v/step+.5)*step));update(db[key]);if key=='overlayOpacity' then U.OverlayOpacity(db[key]) elseif key=='killsPerHour' then if SmartFarmRefreshRanks then SmartFarmRefreshRanks() end elseif preview or current then layout() end end)
 s.Refresh=function() s:SetValue(db[key]);update(db[key]) end;return s
end
local size=slider('size','Text size',12,40,1,-96)
local duration=slider('duration','Notification duration',1,5,.5,-153,function(v) return string.format('%g sec',v) end)
local opacity=slider('overlayOpacity','Top 10 background opacity',0,1,.05,-210,function(v) return string.format('%d%%',math.floor(v*100+.5)) end)
local kills=slider('killsPerHour','Kills per hour',30,360,5,-267)
local hint=U.Label(settings,'GameFontHighlightSmall',15,-307,'Click Test & Move, then drag the sample text.');hint:SetWidth(340);hint:SetJustifyH('CENTER')
local test=U.Button(settings,'Test & Move Notification',210,26,function() end);test:SetPoint('BOTTOM',0,15)
local exclusionsButton=U.Button(settings,'Excluded items',210,25,function() if SmartFarmToggleExclusions then SmartFarmToggleExclusions() end end);exclusionsButton:SetPoint('BOTTOM',0,48);exclusionsButton:SetFrameLevel(settings:GetFrameLevel()+15)
local function stopPreview()
 if not preview then return end
 endDrag();savePosition();preview=false;alert:EnableMouse(false);alert:SetFrameStrata('HIGH');alert:Hide()
 test:SetText('Test & Move Notification');hint:SetText('Position saved.');if current then table.insert(queue,1,current);current=nil end;nextAlert()
end
local function startPreview()
 preview=true;test:SetText('Finish Positioning');hint:SetText('Drag the sample text, then click Finish Positioning.')
 layout();font:SetText('Your Rugged Leather has sold for 12g 50s.');layout();position();alert:SetAlpha(1);alert:SetFrameStrata('TOOLTIP');alert:SetFrameLevel(200);font:Show();alert:EnableMouse(true);alert:Show();alert:Raise()
 -- Keep settings controls accessible if the preview overlaps them. Only the
 -- preview is repositioned, and only when its saved location overlaps the panel.
 local ax,ay=alert:GetCenter();local sx,sy=settings:GetCenter()
 if ax and ay and sx and sy and math.abs(ax-sx)<(alert:GetWidth()+settings:GetWidth())/2 and math.abs(ay-sy)<(alert:GetHeight()+settings:GetHeight())/2 then
  alert:ClearAllPoints();alert:SetPoint('TOP',UIParent,'TOP',0,-65)
 end
 alert:SetAlpha(1);alert:Show();alert:Raise()

end
test:RegisterForClicks('LeftButtonUp');test:SetFrameLevel(settings:GetFrameLevel()+15);test:EnableMouse(true)
test:SetScript('OnClick',function() if preview then stopPreview() else startPreview() end end)
settings:SetScript('OnHide',stopPreview);settings:SetScript('OnShow',function() check:SetChecked(db.enabled);size.Refresh();duration.Refresh();opacity.Refresh();kills.Refresh();hint:SetText('Click Test & Move, then drag the sample text.') end)
function SmartFarmToggleSaleSettings() if not db then return end;if settings:IsShown() then settings:Hide() else settings:Show();settings:Raise() end end
frame:SetScript('OnEvent',function(_,event,...)
 if event=='PLAYER_LOGIN' then
  SmartFarmSaleDB=type(SmartFarmSaleDB)=='table' and SmartFarmSaleDB or {};db=SmartFarmSaleDB; if db.enabled==nil then db.enabled=true end; db.size=math.max(12,math.min(40,tonumber(db.size) or 22));db.duration=math.max(1,math.min(5,tonumber(db.duration) or 3));db.overlayOpacity=math.max(0,math.min(1,tonumber(db.overlayOpacity) or .85));if not db.rateModel5 then if not db.killsPerHour or db.killsPerHour==80 then db.killsPerHour=270 end;db.rateModel5=true end;db.killsPerHour=math.max(30,math.min(360,tonumber(db.killsPerHour) or 270));db.x=tonumber(db.x) or 0;db.y=tonumber(db.y) or 180;db.characters=db.characters or {};local key=tostring(safe(UnitGUID,'player') or UnitName('player'));db.characters[key]=db.characters[key] or {listings={},sales={}};char=db.characters[key];for i=#char.sales,1,-1 do if time()-char.sales[i].at>86400 then table.remove(char.sales,i) end end
 elseif event=='AUCTION_HOUSE_SHOW' then opened=true;query()
 elseif event=='AUCTION_HOUSE_CLOSED' then opened=false
 elseif event=='AUCTION_HOUSE_AUCTION_CREATED' then C_Timer.After(1,query)
 elseif event=='OWNED_AUCTIONS_UPDATED' then scan()
 elseif event=='GET_ITEM_INFO_RECEIVED' and opened then scan()
 elseif event=='AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION' then local kind,text,id=...;if soldNotice and kind==soldNotice then local listing=char and id and char.listings[id];local name=(listing and listing.name) or saleName(text);record(name,id,'notice') end
 elseif event=='CHAT_MSG_SYSTEM' then local msg=...;local name=pattern and plain(safe(string.match,msg,pattern));if name then C_Timer.After(2,function() record(name,nil,'chat') end) end end
end)
for _,e in ipairs({'PLAYER_LOGIN','AUCTION_HOUSE_SHOW','AUCTION_HOUSE_CLOSED','AUCTION_HOUSE_AUCTION_CREATED','OWNED_AUCTIONS_UPDATED','GET_ITEM_INFO_RECEIVED','AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION','CHAT_MSG_SYSTEM'}) do pcall(frame.RegisterEvent,frame,e) end
