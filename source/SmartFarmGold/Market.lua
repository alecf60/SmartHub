local _,SF=...
local A=C_AuctionHouse
local f=CreateFrame('Frame')
local open,scan=false,nil
local ownSend=false
local function refresh() if SF.refresh then SF.refresh() end end
local function status(s) SF.scanStatus=s;refresh() end
local function fail(reason)
 scan=nil;status(reason..'; previous prices retained.')
end
local function ready()
 return not A.IsThrottledMessageSystemReady or SF.safe(A.IsThrottledMessageSystemReady)==true
end
local function count(t) local n=0;for _ in pairs(t or {}) do n=n+1 end;return n end
local function send()
 if not scan or not ready() then return end
 local sort=Enum.AuctionHouseSortOrder
 scan.phase='waiting';scan.last=GetTime();scan.requested=false
 ownSend=true
 local ok=pcall(A.SendBrowseQuery,{searchString='',sorts={{sortOrder=sort.Price,reverseSort=false},{sortOrder=sort.Name,reverseSort=false}},filters={}})
 ownSend=false
 if not ok then fail('Scan could not start') end
end
function SF.scanning() return scan~=nil end
function SF.startScan()
 if scan then fail('Scan cancelled');return end
 if not SF.db then return end
 if not open or not A then status('Open your auction house first.');return end
 if SF.active() then status('Stop farming before scanning.');return end
 if not A.SendBrowseQuery or not A.GetBrowseResults or not A.HasFullBrowseResults or not A.RequestMoreBrowseResults then fail('Auction browse API unavailable');return end
 local sort=Enum and Enum.AuctionHouseSortOrder
 if not sort or not sort.Price or not sort.Name then fail('Auction sort API unavailable');return end
 local house=SF.house();local old=SF.marketForHouse(SF.db,house)
 scan={started=GetTime(),last=GetTime(),house=house,phase='send',attempt=1,baseline=old and count(old.prices) or 0}
 status('Waiting for auction house...');send()
end
local function read()
 if not scan or scan.phase=='send' then return end
 local rows=SF.safe(A.GetBrowseResults)
 if type(rows)~='table' then fail('Unreadable auction results');return end
 scan.last=GetTime();scan.requested=false
 scan.phase='results';scan.results=#rows
 status('Scanning: '..#rows..' item keys')
end
local function complete()
 local rows=SF.safe(A.GetBrowseResults)
 if type(rows)~='table' then fail('Unreadable auction results');return end
 local prices={}
 for _,r in ipairs(rows) do
  local id=r.itemKey and r.itemKey.itemID
  if SF.num(id) and id>0 and SF.num(r.minPrice) and r.minPrice>0 then
   local key=tostring(id);local existing=prices[key]
   if not existing or r.minPrice<existing.price then prices[key]={price=r.minPrice,quantity=SF.num(r.totalQuantity) and r.totalQuantity or 0} end
  end
 end
 local n=count(prices)
 -- A full-results flag alone is not proof of a full unfiltered market snapshot.
 -- Reject suspiciously small responses, even if the server says they are complete.
 local floor=math.max(100,math.floor(scan.baseline*.5))
 if n<floor then
  if scan.attempt<2 then
   scan.attempt=scan.attempt+1;scan.phase='send';scan.last=GetTime();scan.requested=false
   status('Only '..n..' prices returned; retrying full scan...')
  else fail('Incomplete scan ('..n..' prices)') end
  return
 end
 local market=SF.acceptScan(SF.db,scan.house,prices,time());scan=nil
 status('Scan complete: '..n..' current | '..count(market.history)..' cached')
end
-- Other addons and the auction UI share the browse result buffer. Do not
-- mistake another search's results for the full-market query.
if A and A.SendBrowseQuery and hooksecurefunc then
 pcall(hooksecurefunc,A,'SendBrowseQuery',function()
  if scan and not ownSend then fail('Another auction search interrupted the scan') end
 end)
end
f:SetScript('OnEvent',function(_,event)
 if event=='AUCTION_HOUSE_SHOW' then open=true;refresh()
 elseif event=='AUCTION_HOUSE_CLOSED' then open=false;if scan then fail('Scan interrupted') else refresh() end
 elseif scan and (event=='AUCTION_HOUSE_BROWSE_RESULTS_UPDATED' or event=='AUCTION_HOUSE_BROWSE_RESULTS_ADDED') then
  local ok=pcall(read);if not ok then fail('Auction result error') end
 end
end)
f:SetScript('OnUpdate',function()
 if not scan then return end
 local now=GetTime()
 if now-scan.last>45 or now-scan.started>600 then fail('Scan timed out');return end
 if scan.phase=='send' then
  if now-scan.last>=1 and ready() then send() end
 elseif scan.phase=='results' and not scan.requested and now-scan.last>=1 then
  if SF.safe(A.HasFullBrowseResults)==true then
   local ok=pcall(complete);if not ok then fail('Auction result error') end
  elseif ready() then
   scan.requested=true
   if not pcall(A.RequestMoreBrowseResults) then fail('Scan page failed') end
  end
 end
end)
for _,e in ipairs({'AUCTION_HOUSE_SHOW','AUCTION_HOUSE_CLOSED','AUCTION_HOUSE_BROWSE_RESULTS_UPDATED','AUCTION_HOUSE_BROWSE_RESULTS_ADDED'}) do pcall(f.RegisterEvent,f,e) end
