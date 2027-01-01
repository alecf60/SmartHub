-- Offline mock of physical item instances, listing acknowledgement, and tooltip APIs.
local frame,callback,hooks,clock
clock=0;hooks={};local slots,info={},{}
function CreateFrame()
 local o={RegisterEvent=function()end,SetScript=function(self,_,fn) self.event=fn end}
 frame=o;return o
end
function hooksecurefunc(o,key,fn) hooks[key]=fn end
function GetTime() return clock end
C_Timer={After=function() end}
C_AuctionHouse={PostItem=function()end,ConfirmPostItem=function()end,PostCommodity=function()end,
 ConfirmPostCommodity=function()end,GetAuctionInfoByID=function(a) return info[a] end}
ItemLocation={CreateFromBagAndSlot=function(_,b,s) return {b=b,s=s} end}
local function k(loc) return loc.b..':'..loc.s end
C_Item={
 GetItemGUID=function(loc) return slots[k(loc)] and slots[k(loc)].g end,
 GetItemID=function(loc) return slots[k(loc)] and slots[k(loc)].id end,
 GetItemLocation=function(g) for key,v in pairs(slots) do if v.g==g then local b,s=key:match('(%d+):(%d+)');return {b=tonumber(b),s=tonumber(s)} end end end,
 GetItemInfoInstant=function(id) if id==100 or id==101 then return id,'Armor','Mail','INVTYPE_SHOULDER',0,4 end
  if id==200 then return id,'Trade Goods','Cloth','',0,7 end end,
 GetItemMaxStackSizeByID=function(id) if id==100 or id==300 or id==301 or id==302 then return 1 elseif id==303 then return nil elseif id==304 then return 0 end return 20 end,
 GetItemInfo=function(id) if id==303 then return 'Misc',nil,nil,nil,nil,nil,nil,1 end end
}
Enum={TooltipDataType={Item=1}}
TooltipDataProcessor={AddTooltipPostCall=function(_,fn) callback=fn end}
local lines={}
GameTooltip={SetBagItem=function()end,SetInventoryItem=function()end,
 GetName=function()return 'GameTooltip'end,NumLines=function()return #lines end,
 AddLine=function(_,s) lines[#lines+1]=s;_G['GameTooltipTextLeft'..#lines]={GetText=function() return s end} end}
local S={}
assert(loadfile('source/SmartFarmGold/Core.lua'))('SmartFarmGold',S)
assert(loadfile('source/SmartFarmGold/PostHistory.lua'))('SmartFarmGold',S)
SmartFarmGoldDB={characters={test={farms={'preserve'}}}}
local function event(e,a) frame.event(frame,e,a) end
local function loc(s) return ItemLocation:CreateFromBagAndSlot(0,s) end
local function put(s,g,id) slots['0:'..s]={g=g,id=id or 100} end
local function remove(s) slots['0:'..s]=nil end
local function post(s) hooks.PostItem(loc(s),1,1,0,100) end
local function success(a,id) info[a]={itemKey={itemID=id or 100},quantity=1};event('AUCTION_HOUSE_AUCTION_CREATED',a) end
local function tooltip(g,id,s,expected)
 lines={};callback(GameTooltip,{guid=g,id=id});if s then hooks.SetBagItem(GameTooltip,0,s) end
 assert(#lines==(expected and 1 or 0), 'unexpected line count '..#lines)
 if expected then assert(lines[1]==expected,lines[1]) end
end
event('PLAYER_LOGIN');event('AUCTION_HOUSE_SHOW')
put(1,'Item-A');put(2,'Item-B')
tooltip('Item-A',100,1,'Times Posted: 0')
post(1);success(1);assert(not SmartFarmGoldDB.postCounts['Item-A']) -- before bag settlement
remove(1);event('BAG_UPDATE_DELAYED')
assert(SmartFarmGoldDB.postCounts['Item-A']==1)
event('AUCTION_HOUSE_AUCTION_CREATED',1);assert(SmartFarmGoldDB.postCounts['Item-A']==1)
put(3,'Item-A');tooltip('Item-A',100,3,'Times Posted: 1')
tooltip('Item-B',100,2,'Times Posted: 0')
post(3);event('AUCTION_HOUSE_POST_ERROR');assert(SmartFarmGoldDB.postCounts['Item-A']==1)
post(3);hooks.ConfirmPostItem(loc(3),1,1,0,100);remove(3);success(2)
assert(SmartFarmGoldDB.postCounts['Item-A']==2)
put(4,'Item-A');post(4);remove(4);success(3)
put(4,'Item-C');tooltip('Item-C',100,4,'Times Posted: 0')
put(5,'Item-Stack',101);tooltip('Item-Stack',101,5,nil)
put(6,'Item-Cloth',200);tooltip('Item-Cloth',200,6,nil)
tooltip(nil,100,nil,nil)
post(2);hooks.PostCommodity(loc(6),1,5,100);event('AUCTION_HOUSE_AUCTION_CREATED',4)
assert(not SmartFarmGoldDB.postCounts['Item-B'])
-- Ambiguous overlapping attempts never assign the first success to another item.
post(2);post(4);remove(2);success(5);remove(4);success(6)
assert(not SmartFarmGoldDB.postCounts['Item-B'] and not SmartFarmGoldDB.postCounts['Item-C'])
assert(SmartFarmGoldDB.characters.test.farms[1]=='preserve')
-- Standalone recipes, patterns, blueprints and miscellaneous items.
event('AUCTION_HOUSE_CLOSED');event('AUCTION_HOUSE_SHOW')
for i,id in ipairs({300,301,302,303}) do
 local g='Item-RecipeOrMisc'..id
 put(7,g,id);tooltip(g,id,7,'Times Posted: 0')
 post(7);remove(7);success(10+i,id)
 assert(SmartFarmGoldDB.postCounts[g]==1)
 put(7,g,id);tooltip(g,id,7,'Times Posted: 1')
 put(8,g..'-new',id);tooltip(g..'-new',id,8,'Times Posted: 0')
end
put(7,'Item-Unknown',304);tooltip('Item-Unknown',304,7,nil)
put(7,'Item-StackableRecipe',305);tooltip('Item-StackableRecipe',305,7,nil)
post(7);remove(7);success(20,305);assert(not SmartFarmGoldDB.postCounts['Item-StackableRecipe'])
-- Even one currently owned unit of a stackable item is excluded.
put(7,'Item-Stackable',200);hooks.PostCommodity(loc(7),1,1,100);remove(7);success(21,200)
assert(not SmartFarmGoldDB.postCounts['Item-Stackable'])
-- If the client sends a standalone item through the commodity method, count it too.
put(7,'Item-SingleCommodity',300);hooks.PostCommodity(loc(7),1,1,100);remove(7);success(22,300)
assert(SmartFarmGoldDB.postCounts['Item-SingleCommodity']==1)
assert(SmartFarmGoldDB.postCounts['Item-A']==3)
print('Per-instance counts, standalone recipes/blueprints/misc, fallback metadata, stack exclusions and history preservation passed')
