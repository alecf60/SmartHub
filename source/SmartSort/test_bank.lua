local S={}
function CreateFrame() return {RegisterEvent=function() end,SetScript=function() end} end
assert(loadfile('source/SmartSort/SmartSort.lua'))('SmartSort',S)
local function api(ids) return {FetchPurchasedBankTabIDs=function() return ids end} end
local a,b=S.BuildBankIDs(api({6,7,14}),0)
assert(#a==3 and b[6] and b[14] and not b[5])
for i=0,5 do local x,y=S.BuildBankIDs(api({6,i}),0);assert(#x==0 and not next(y)) end
assert(#S.BuildBankIDs(nil,0)==0)
for _,keyring in ipairs({-1,-2,-3,-4}) do assert(#S.BuildBankIDs(api({keyring,6}),0)==0) end
assert(S.IsInventoryBag(0) and S.IsInventoryBag(4) and not S.IsInventoryBag(5))
assert(not S.IsBankBag(6))
print('Bank ownership isolation checks passed')
