-- Passive auction history: never posts, searches, changes prices or touches farms.
local _,SF=...
local A,I=C_AuctionHouse,C_Item
local f=CreateFrame('Frame')
local pending,confirmed,seen,seenOrder=nil,{},{},{}
local uncertain=false
local installed=false
local active=false
local function guid(v)
 return SF.str(v) and v:match('^Item%-') and v or nil
end
local function history()
 if type(SmartFarmDB)~='table' then return end
 if type(SmartFarmDB.postCounts)~='table' then SmartFarmDB.postCounts={} end
 return SmartFarmDB.postCounts
end
local function gear(item)
 if not I then return false end
 local id,_,_,equip,_,class=SF.safe(I.GetItemInfoInstant,item)
 local stack=SF.safe(I.GetItemMaxStackSizeByID,item)
 if stack==nil then
  local _,_,_,_,_,_,_,s=SF.safe(I.GetItemInfo,item);stack=s
 end
 return SF.num(id) and (class==2 or class==4) and SF.str(equip) and equip~='' and equip~='INVTYPE_NON_EQUIP' and stack==1,id
end
local function identity(loc)
 if not loc or not I then return end
 local g=guid(SF.safe(I.GetItemGUID,loc))
 local id=SF.safe(I.GetItemID,loc)
 local eligible=gear(id)
 if g and eligible then return g,id end
end
local function bagLocation(b,s)
 if not ItemLocation or not SF.num(s) or type(b)~='number' then return end
 return SF.safe(ItemLocation.CreateFromBagAndSlot,ItemLocation,b,s)
end
local function attempt(loc,_,quantity,bid,buyout)
 if not active then return end
 local g,id=identity(loc)
 if quantity~=1 or not g then if pending then uncertain=true end;pending=nil;return end
 if pending and pending.guid~=g then uncertain=true end
 -- ConfirmPostItem repeats the same candidate (a warning is not a listing).
 pending={guid=g,id=id,loc=loc,at=GetTime(),bid=bid,buyout=buyout}
end
local function otherPost() if pending then uncertain=true end;pending=nil end
local function remember(id)
 seen[id]=true;seenOrder[#seenOrder+1]=id
 if #seenOrder>256 then seen[table.remove(seenOrder,1)]=nil end
end
local function stillOwned(p)
 local loc=SF.safe(I.GetItemLocation,p.guid)
 if loc and guid(SF.safe(I.GetItemGUID,loc))==p.guid then return true end
 return guid(SF.safe(I.GetItemGUID,p.loc))==p.guid
end
local function settle()
 local db=history();if not db then return end
 for auction,p in pairs(confirmed) do
  -- The server acknowledgement may arrive before the bag update.
  -- Never credit a different physical copy or a rejected/cancelled attempt.
  if not stillOwned(p) then
   db[p.guid]=(tonumber(db[p.guid]) or 0)+1
   confirmed[auction]=nil
  elseif GetTime()-p.confirmedAt>10 then confirmed[auction]=nil end
 end
end
local function created(auction)
 if not SF.num(auction) or auction<=0 or seen[auction] then return end
 remember(auction)
 local p=pending;pending=nil
 if uncertain then uncertain=false;return end
 if not p or GetTime()-p.at>120 then return end
 local info=SF.safe(A.GetAuctionInfoByID,auction)
 if type(info)=='table' then
  local key=info.itemKey
  if type(key)=='table' and SF.num(key.itemID) and key.itemID~=p.id then return end
  if SF.num(info.quantity) and info.quantity~=1 then return end
 end
 p.confirmedAt=GetTime();confirmed[auction]=p
 settle()
 if confirmed[auction] and C_Timer and C_Timer.After then
  for _,delay in ipairs({.15,.5,2,5,11}) do C_Timer.After(delay,settle) end
 end
end
local function add(tooltip,g,id)
 if tooltip~=GameTooltip or not g or not gear(id) then return end
 local db=history();if not db then return end
 -- Modern tooltip callbacks and SetBagItem can both run for the same tooltip.
 -- Look for our actual line rather than deduplicating by item ID or hyperlink.
 local name=SF.safe(tooltip.GetName,tooltip)
 local n=SF.safe(tooltip.NumLines,tooltip) or 0
 if name then
  for i=1,n do
   local line=_G[name..'TextLeft'..i]
   local text=line and SF.safe(line.GetText,line)
   if SF.str(text) and text:match('^Times Posted:') then return end
  end
 end
 tooltip:AddLine('Times Posted: '..tostring(tonumber(db[g]) or 0),.65,.85,.72)
end
local function tooltipData(tooltip,data)
 if tooltip~=GameTooltip or type(data)~='table' then return end
 local g=guid(data.guid)
 if not g then return end
 local id=data.id
 if not SF.num(id) then
  local loc=SF.safe(I.GetItemLocation,g)
  id=loc and SF.safe(I.GetItemID,loc)
 end
 -- Only show counts for a concrete item instance, never a generic item link.
 add(tooltip,g,id)
end
local function bagTooltip(tooltip,b,s)
 local g,id=identity(bagLocation(b,s))
 if g then add(tooltip,g,id) end
end
local function equipTooltip(tooltip,unit,slot)
 if unit~='player' or not ItemLocation then return end
 local loc=SF.safe(ItemLocation.CreateFromEquipmentSlot,ItemLocation,slot)
 local g,id=identity(loc)
 if g then add(tooltip,g,id) end
end
local function install()
 if installed or not I or not A or not hooksecurefunc then return end
 installed=true
 for _,entry in ipairs({{'PostItem',attempt},{'ConfirmPostItem',attempt},
                        {'PostCommodity',otherPost},{'ConfirmPostCommodity',otherPost}}) do
  if type(A[entry[1]])=='function' then pcall(hooksecurefunc,A,entry[1],entry[2]) end
 end
 local kind=Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item
 if kind and TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall then
  pcall(TooltipDataProcessor.AddTooltipPostCall,kind,tooltipData)
 end
 if GameTooltip then
  if type(GameTooltip.SetBagItem)=='function' then pcall(hooksecurefunc,GameTooltip,'SetBagItem',bagTooltip) end
  if type(GameTooltip.SetInventoryItem)=='function' then pcall(hooksecurefunc,GameTooltip,'SetInventoryItem',equipTooltip) end
 end
end
for _,event in ipairs({'PLAYER_LOGIN','AUCTION_HOUSE_SHOW','AUCTION_HOUSE_CLOSED','AUCTION_HOUSE_POST_ERROR',
 'AUCTION_HOUSE_AUCTION_CREATED','BAG_UPDATE_DELAYED','BAG_UPDATE','PLAYER_LOGOUT'}) do
 pcall(f.RegisterEvent,f,event)
end
f:SetScript('OnEvent',function(_,event,arg)
 if event=='PLAYER_LOGIN' then install()
 elseif event=='AUCTION_HOUSE_SHOW' then active=true;pending=nil;uncertain=false;install()
 elseif event=='AUCTION_HOUSE_CLOSED' then active=false;pending=nil;uncertain=false;settle()
 elseif event=='AUCTION_HOUSE_POST_ERROR' then pending=nil;uncertain=false
 elseif event=='AUCTION_HOUSE_AUCTION_CREATED' then created(arg)
 elseif event=='BAG_UPDATE_DELAYED' or event=='BAG_UPDATE' or event=='PLAYER_LOGOUT' then
  if next(confirmed) then settle() end
 end
end)
