-- SmartSort 1.2.8: deterministic inventory policy, no vendor actions.
local _, S = ...
S = S or {}
local C = C_Container
local num = C and C.GetContainerNumSlots or GetContainerNumSlots
local free = C and C.GetContainerNumFreeSlots or GetContainerNumFreeSlots
local pickup = C and C.PickupContainerItem or PickupContainerItem
local itemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
local instant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
local frame = CreateFrame("Frame")
local db, dirty, index, protected = nil, {}, {}, {}
local plan, pending, queued, requested, halted, busy = nil, nil, false, false, false, {}
local waitData, retries, retryCount, retryQueued = {}, {}, {}, {}
local last = "Ready"
local bankOpen, bankRequested, scope = false, false, "inventory"
local questIDs, tooltipChecked = {}, {}
local tooltip
local function positiveQuest(a,b)
  if type(a)=="table" then return a.isQuestItem==true or a.isQuestItem==1 or a.isQuestStarter==true or (tonumber(a.questID) or 0)>0 end
  return a==true or a==1 or (tonumber(b) or 0)>0
end
local function questAPI(b,s,id)
  local api=C and C.GetContainerItemQuestInfo or GetContainerItemQuestInfo
  if api then
    local ok,a,q=pcall(api,b,s)
    if ok and positiveQuest(a,q) then return true end
  end
  -- Bagnon's compatibility layer can expose quest flags that the raw client API lacks.
  if LibStub then
    local ok,lib=pcall(function() return LibStub("C_Everywhere",true) end)
    local compat=ok and lib and lib.Container and lib.Container.GetContainerItemQuestInfo
    if compat and compat~=api then
      local success,a,q=pcall(compat,b,s)
      if success and positiveQuest(a,q) then return true end
    end
  end
  local f=S.BagFrame and S.BagFrame((b<0 or b>4) and "bank" or "inventory")
  local g=f and f.ItemGroup
  local item=type(g)=="table" and g.byBag and g.byBag[b] and g.byBag[b][s]
  if item and item.GetQuestInfo and item.info and item.info.itemID==id and (not f.IsCached or not f:IsCached(b)) then
    local ok,a,bang=pcall(item.GetQuestInfo,item)
    if ok and (a or bang) then return true end
  end
  return false
end
local function questTooltip(id,link,b,s)
  if tooltipChecked[id] or InCombatLockdown() then return false end
  local labels={}
  for _,v in ipairs({ITEM_BIND_QUEST or "Quest Item",ITEM_QUEST_ITEM or "Quest Item",ITEM_STARTS_QUEST or "This Item Begins a Quest"}) do labels[v:lower()]=true end
  if not tooltip then tooltip=CreateFrame("GameTooltip","SmartSortQuestScan",UIParent,"GameTooltipTemplate") end
  tooltip:SetOwner(UIParent,"ANCHOR_NONE"); tooltip:ClearLines()
  local ok=pcall(tooltip.SetBagItem,tooltip,b,s)
  local lines=ok and tooltip:NumLines() or 0
  local found=false
  for i=2,lines do
    local region=_G["SmartSortQuestScanTextLeft"..i]
    local t=region and region:GetText()
    if t then t=t:lower():match("^%s*(.-)%s*$"); if labels[t] or t=="quest item" or t=="this item begins a quest" or t=="starts a quest" then found=true; break end end
  end
  tooltip:Hide()
  if lines>1 then tooltipChecked[id]=true end
  return found
end
local inventoryRequested=false
-- Forever has a carried reagent bag at ID 5. Never interpret it as bank storage.
-- Camelot bank tabs are provided by C_Bank, not legacy Classic enum ranges.
local bankMain=-1
local bankIDs,bankSet={},{}
local function carried(b) return type(b)=="number" and b%1==0 and b>=0 and b<=5 end
local function buildBankIDs(api,bankType)
  local ids,set={},{}
  if not api or type(api.FetchPurchasedBankTabIDs)~="function" or bankType==nil then return ids,set end
  local ok,tabs=pcall(api.FetchPurchasedBankTabIDs,bankType)
  if not ok or type(tabs)~="table" then return ids,set end
  for _,b in ipairs(tabs) do
    -- Reject the entire layout if any advertised bank ID is carried or ambiguous.
    if type(b)~="number" or b%1~=0 or carried(b) or b<0 then return {},{} end
    if not set[b] then ids[#ids+1]=b;set[b]=true end
  end
  return ids,set
end
S.BuildBankIDs=buildBankIDs
local function refreshBankIDs()
  bankIDs,bankSet=buildBankIDs(C_Bank,Enum and Enum.BankType and Enum.BankType.Character)
  bankMain=bankIDs[1] or -1
end
local bankLastStatus="Bank not sorted yet"
-- Reagent bags remain outside general sorting; they are NEVER bank slots.
local function isInventory(b) return carried(b) and b<=4 end
local function isBank(b) return bankOpen and type(b)=="number" and b>=0 and not carried(b) and bankSet[b]==true end
local function inScope(b)
  if scope=="bank" then return isBank(b) end
  return scope=="inventory" and isInventory(b)
end
local function sameScope(a,b)
  return inScope(a) and inScope(b) and
    ((isInventory(a) and isInventory(b)) or (isBank(a) and isBank(b)))
end
S.IsInventoryBag=isInventory; S.IsBankBag=isBank
local externalSettleUntil=0
local function now() return GetTime() end
local function say(s) print("|cff69cc79SmartSort:|r "..s) end
local function timer(t, f) C_Timer.After(t, f) end
local function allDirty()
  if scope=="bank" then
    if not bankOpen then return end
    for _,b in ipairs(bankIDs) do if isBank(b) then dirty[b]=true end end
  else for b=0,4 do dirty[b]=true end end
end
local function cursor() return GetCursorInfo() ~= nil end
local function blocked()
  return InCombatLockdown() or cursor() or next(busy) ~= nil
end
local function meta(id, link)
  local m = db.cache[id]
  if m then return m end
  local name,_,q,_,_,_,_,maxStack,equip,icon,price,class,sub,bind = itemInfo(id)
  if not name and link then name,_,q,_,_,_,_,maxStack,equip,icon,price,class,sub,bind=itemInfo(link) end
  if name and q ~= nil and class ~= nil and sub ~= nil and price ~= nil then
    m={name=name,q=q,stack=maxStack or 1,equip=equip or "",icon=icon,
       price=price,class=class,sub=sub,bind=bind}
    db.cache[id]=m; waitData[id]=nil; retries[id]=nil; retryCount[id]=nil
    return m
  end
  local _,_,_,ie,ic,cl,sc
  if instant then _,_,_,ie,ic,cl,sc=instant(id) end
  waitData[id]=true
  if C_Item and C_Item.RequestLoadItemDataByID and (not retries[id] or now()-retries[id]>5) then
    retries[id]=now()
    pcall(C_Item.RequestLoadItemDataByID,id)
  end
  if not retryQueued[id] and (retryCount[id] or 0)<4 then
    retryQueued[id]=true
    timer(2,function()
      retryQueued[id]=nil
      if waitData[id] and S.RetryItem then
        retryCount[id]=(retryCount[id] or 0)+1
        S.RetryItem(id)
      end
    end)
  end
  return {name=name or ("Item "..id),q=q,stack=maxStack or 1,equip=equip or ie or "",
    icon=icon or ic,price=price,class=class or cl,sub=sub or sc,bind=bind,temporary=true}
end
local function slot(b,s)
  local id,n,lock,link,q,bound,quest
  if C and C.GetContainerItemInfo then
    local v=C.GetContainerItemInfo(b,s)
    if v then id,n,lock,link,q,bound=v.itemID,v.stackCount,v.isLocked,v.hyperlink,v.quality,v.isBound end
  else
    local texture,readCount,readLock,readQuality,readable,lootable,readLink,filtered,noValue,readID,readBound=GetContainerItemInfo(b,s)
    id,n,lock,link,q,bound=readID,readCount,readLock,readLink,readQuality,readBound
  end
  if not id and link then id=tonumber(link:match("item:(%d+)")) end
  if not id then return {b=b,s=s,locked=lock,key="",sig="",n=0} end
  if bound==nil and C_Item and C_Item.IsBound and ItemLocation and ItemLocation.CreateFromBagAndSlot then
    local ok,v=pcall(C_Item.IsBound,ItemLocation:CreateFromBagAndSlot(b,s))
    if ok then bound=v end
  end
  local m=meta(id,link)
  quest=questIDs[id] or m.class==12 or m.bind==4
  if not quest then local ok,v=pcall(questAPI,b,s,id); quest=ok and v or false end
  if not quest then local ok,v=pcall(questTooltip,id,link,b,s); quest=ok and v or false; if not ok and tooltip then tooltip:Hide() end end
  if bound==nil then bound=(m.bind==1) end
  -- Quest identity comes from the item class even when per-slot quest flags differ.
  if (m.class==12 or quest) and not questIDs[id] then questIDs[id]=true; plan=nil end
  quest=questIDs[id] or false
  -- Keep variant links distinct, and never merge bound and unbound stacks.
  local variant=link and link:match("|H(item:[^|]+)|h") or ("item:"..id)
  -- Preserve full link identity for safe physical swaps and stacking.
  local key=variant..(bound and ":B" or ":U")
  n=n or 1
  local guid
  if C_Item and C_Item.GetItemGUID and ItemLocation and ItemLocation.CreateFromBagAndSlot then
    local ok,v=pcall(function() return C_Item.GetItemGUID(ItemLocation:CreateFromBagAndSlot(b,s)) end)
    if ok then guid=v end
  end
  return {b=b,s=s,id=id,n=n,locked=lock,link=link,q=q,bound=bound,quest=quest,guid=guid,
    m=m,key=key,sig=key.."#"..n}
end
local function isGeneral(b)
  if not num or (num(b) or 0)==0 then return false end
  if b==0 or b==bankMain or not free then return true end
  local _,family=free(b)
  return family==nil or family==0
end
local function rescan(b)
  local a={}
  if isGeneral(b) then
    for s=1,num(b) do a[s]=slot(b,s) end
  end
  index[b]=a
end
local function refreshProtected()
  protected={[6948]=true}
  local api=C_EquipmentSet
  if api and api.GetEquipmentSetIDs and api.GetItemIDs then
    local ok,ids=pcall(api.GetEquipmentSetIDs)
    ids=ok and type(ids)=="table" and ids or {}
    for _,setID in pairs(ids) do
      local ok,items=pcall(api.GetItemIDs,setID)
      if ok and type(items)=="table" then
        for _,id in pairs(items) do
          if type(id)=="number" and id>0 then protected[id]=true end
        end
      end
    end
  elseif GetNumEquipmentSets and GetEquipmentSetInfo and GetEquipmentSetItemIDs then
    for i=1,GetNumEquipmentSets() do
      local name=GetEquipmentSetInfo(i)
      if name then
        local ok,items=pcall(GetEquipmentSetItemIDs,name)
        if ok and type(items)=="table" then
          for _,id in pairs(items) do if type(id)=="number" and id>0 then protected[id]=true end end
        end
      end
    end
  end
end
-- Class/subclass IDs, not localized names. Unknown metadata stays safe.
-- 1 auction, 2 vendor, 3 empty, 4 keep. All policy is pure and testable.
local function policy(v, rules, keepProtected)
  if not v.id then return 3,0,0 end
  local m=v.m or {}; local cl,sc=m.class,m.sub or 0
  local q=m.q; if q==nil then q=v.q end
  local rule=rules[v.id]
  local safe=v.quest or cl==12 or keepProtected[v.id]
  local junk=q==0 and (m.price or 0)>0
  local cat=90
  if cl==12 or v.quest then return 4,100,0
  elseif cl==2 or cl==4 then cat=10
  elseif cl==0 then
    -- potions/elixirs/flasks, food/drink, bandages, other consumables
    if sc==1 or sc==2 or sc==3 then cat=20
    elseif sc==5 then cat=30
    elseif sc==7 then cat=40
    else cat=45 end
  elseif cl==7 or cl==5 or cl==3 or (cl==15 and sc==1) then cat=50
  elseif cl==9 or cl==16 then cat=60
  elseif cl==8 then cat=45
  elseif cl==15 then cat=80
  elseif cl==1 then cat=85 end
  if safe or rule=="keep" then return 4,cat,sc end
  if junk then return 2,cat,sc end
  if m.temporary and (cl==nil or q==nil or (q==0 and m.price==nil)) then return 4,cat,sc end
  if rule=="sell" then
    if v.bound or m.bind==1 then
      if (m.price or 0)>0 then return 2,cat,sc end
      return 4,cat,sc
    end
    return 1,cat,sc
  end
  if v.bound or m.bind==1 or cl==0 or cl==1 or cl==13 or cl==17 or (cl==15 and sc~=0 and sc~=1) then
    return 4,cat,sc
  end
  if cl==2 or cl==4 or cl==7 or cl==5 or cl==3 or cl==9 or cl==8 or cl==16 or (cl==15 and (sc==0 or sc==1)) then return 1,cat,sc end
  -- Uncategorized items are kept, not silently marked as disposable.
  return 4,cat,sc
end
S.Policy=policy
-- Bagnon can construct different frames for each character/profile and can
-- recycle them after login. Prefer a visible matching frame, not a fixed suffix.
local foundFrames={inventory={},bank={}}
local lastDiscovery=-math.huge
local function frameObject(f)
  return (type(f)=="table" or type(f)=="userdata") and type(f.IsShown)=="function"
end
local function frameVisible(f) return f and (type(f.IsVisible)=="function" and f:IsVisible() or type(f.IsVisible)~="function" and f:IsShown()) end
local function frameKind(f)
  if not frameObject(f) then return end
  local id=type(f.id)=="string" and f.id:lower()
  if id=="inventory" or id=="bank" then return id end
  local name=type(f.GetName)=="function" and f:GetName()
  name=type(name)=="string" and name:lower() or ""
  if name:match("^bagnoninventory%d*$") or name:match("^bagnonframeinventory%d*$") then return "inventory" end
  if name:match("^bagnonbank%d*$") or name:match("^bagnonframebank%d*$") then return "bank" end
end
local function remember(f,kind)
  if frameObject(f) then foundFrames[kind][f]=true; return f end
end
local function discoverFrames()
  if not EnumerateFrames or now()-lastDiscovery<.5 then return end
  lastDiscovery=now()
  local f=EnumerateFrames()
  while f do
    local name=type(f.GetName)=="function" and f:GetName()
    -- Match Bagnon frames, including generic numbered windows with a frame ID;
    -- don't mistake another addon's inventory widget for a Bagnon window.
    if (type(name)=="string" and name:lower():match("^bagnon")) or
        (not name and f.ItemGroup and type(f.GetExtraButtons)=="function" and type(f.Layout)=="function") then
      local kind=frameKind(f)
      if kind and (type(f.GetExtraButtons)=="function" or f.ItemGroup or
          (name and (name:lower():match("^bagnonframe") or name:lower():match("^bagnon"..kind.."%d*$")))) then
        remember(f,kind)
      end
    end
    f=EnumerateFrames(f)
  end
end
local function bagFrame(kind,discover)
  kind=kind or "inventory"
  local candidates=foundFrames[kind]
  if not candidates then return end
  local addon=_G.Bagnon
  local frames=addon and addon.Frames
  local preferred
  if frames and type(frames.Get)=="function" then
    local ok,f=pcall(frames.Get,frames,kind)
    if ok then preferred=remember(f,kind) end
  end
  for _,name in ipairs(kind=="bank" and {"BagnonBank","BagnonFramebank","BagnonFrameBank"} or
      {"BagnonInventory","BagnonFrameinventory","BagnonFrameInventory"}) do
    remember(_G[name],kind)
  end
  -- Current Bagnon pools may allocate more than twelve frames.
  local prefix=kind=="bank" and "BagnonBank" or "BagnonInventory"
  for i=1,12 do
    local f=_G[prefix..i]
    if frameObject(f) and (not f.id or frameKind(f)==kind) then remember(f,kind) end
  end
  if discover then discoverFrames() end
  if preferred and frameVisible(preferred) and (not frameKind(preferred) or frameKind(preferred)==kind) then return preferred end
  local fallback
  for f in pairs(candidates) do
    local actual=frameKind(f)
    if actual and actual~=kind then candidates[f]=nil
    elseif frameVisible(f) then return f
    else fallback=fallback or f end
  end
  return preferred or fallback
end
S.BagFrame=bagFrame
local function order()
  local out, bags, seen={}, {}, {}
  local f=bagFrame(scope)
  local profile=f and f.profile
  local group=f and f.ItemGroup
  if type(group)=="table" and group.bags then
    for _,proxy in ipairs(group.bags) do
      local b=proxy.id
      if type(b)=="number" and inScope(b) and not seen[b] then
        bags[#bags+1]=b; seen[b]=true
      end
    end
  end
  if scope=="bank" then
    for _,b in ipairs(bankIDs) do if isBank(b) and not seen[b] then bags[#bags+1]=b;seen[b]=true end end
  else for b=0,4 do if not seen[b] then bags[#bags+1]=b end end end
  local rb=profile and profile.reverseBags
  local rs=profile and profile.reverseSlots
  for k=rb and #bags or 1,rb and 1 or #bags,rb and -1 or 1 do
    local a=index[bags[k]] or {}
    for j=rs and #a or 1,rs and 1 or #a,rs and -1 or 1 do
      local v=a[j]
      if v and v.b==bags[k] and inScope(v.b) then out[#out+1]=v end
    end
  end
  if (scope=="bank" and db.bankReverse) or (scope=="inventory" and db.reverse) then
    for i=1,math.floor(#out/2) do out[i],out[#out-i+1]=out[#out-i+1],out[i] end
  end
  return out
end
local ordinals={first=1,second=2,third=3,fourth=4,fifth=5,sixth=6,seventh=7,eighth=8,ninth=9,tenth=10,eleventh=11,twelfth=12}
local function questGroup(name)
  local lower=name:lower()
  local word,rest=lower:match("^(%a+)%s+(.+)$")
  if word and ordinals[word] then return rest,ordinals[word] end
  local prefix,suffix=lower:match("^(.-)%s+(%d+)$")
  if prefix then return prefix,tonumber(suffix) end
  return lower,0
end
S.QuestGroup=questGroup
local function decorate(v)
  if v.id and questIDs[v.id] then v.quest=true end
  v.section,v.category,v.sub=policy(v,db.rules,protected)
  -- Bank is storage: group all non-junk gear and materials together regardless of sale intent.
  if scope=="bank" then
    if not v.id then v.section=4
    elseif v.category==100 then v.section=3
    elseif v.section==2 then v.section=1
    else v.section=2 end
  end
  v.name=v.m and v.m.name or ""
  v.class=v.category==100 and 0 or (v.m and v.m.class or 99)
  v.equip=v.category==100 and "" or (v.m and v.m.equip or "")
  v.group,v.sequence=v.name:lower(),0
  if v.category==100 then v.group,v.sequence=questGroup(v.name) end
  return v
end
local function less(a,b)
  if a.section~=b.section then return a.section<b.section end
  if a.category~=b.category then return a.category<b.category end
  if a.class~=b.class then return a.class<b.class end
  if a.sub~=b.sub then return a.sub<b.sub end
  if a.equip~=b.equip then return a.equip<b.equip end
  if a.group~=b.group then return a.group<b.group end
  if a.sequence~=b.sequence then return a.sequence<b.sequence end
  if a.name~=b.name then return a.name<b.name end
  if a.id~=b.id then return (a.id or 0)<(b.id or 0) end
  return false
end
S.Less=less
local function stackMove(a)
  local partial={}
  for _,v in ipairs(a) do
    if v.id and not v.m.temporary and v.m.stack>1 and v.n<v.m.stack then
      local p=partial[v.key]
      if p then
        -- Prefer filling the earlier stack, preserving complete stack counts.
        return v,p,math.min(v.n,p.m.stack-p.n)
      end
      partial[v.key]=v
    end
  end
end
S.StackMove=stackMove
local function desired(a)
  local d={}
  for _,v in ipairs(a) do if v.id and v.quest then questIDs[v.id]=true end end
  local groups={}
  for i,v in ipairs(a) do
    d[i]=decorate(v)
    if v.id then
      local k=v.section..":"..v.id
      local g=groups[k]
      if not g then groups[k]=v else
        v.category,v.class,v.sub,v.equip,v.name,v.group,v.sequence=g.category,g.class,g.sub,g.equip,g.name,g.group,g.sequence
      end
    end
  end
  -- Stable tie-break retains current order of otherwise equivalent copies.
  local position={}; for i,v in ipairs(d) do position[v]=i end
  table.sort(d,function(x,y) if less(x,y) then return true elseif less(y,x) then return false else return position[x]<position[y] end end)
  local keys={}
  for i,v in ipairs(d) do keys[i]=v.key end
  return keys
end
local function findMove(a,d)
  -- Compare item identity, not stack size; identical copies are interchangeable.
  local positions={}
  for i,v in ipairs(a) do
    if v.key~=d[i] then
      local p=positions[v.key] or {}; positions[v.key]=p; p[#p+1]=i
    end
  end
  for i,v in ipairs(a) do
    if v.key~=d[i] then
      local p=positions[d[i]]
      if p then
        for _,j in ipairs(p) do if j~=i and d[j]==v.key then return v,a[j] end end
        for _,j in ipairs(p) do if j~=i then return v,a[j] end end
      end
      return nil,nil,"Inventory changed while planning"
    end
  end
end
S.FindMove=findMove
local function signature(key,n) return n>0 and (key.."#"..n) or "" end
local function matches(actual,expected,count,merge)
  if not actual or actual.locked then return false end
  if count==0 then return not actual.id end
  if actual.id~=expected.id or actual.n~=count then return false end
  if not merge and actual.guid and expected.guid then return actual.guid==expected.guid end
  return true
end
S.MatchesMove=matches
local function describe(v)
  if not v then return "unavailable" end
  return (v.b..":"..v.s.." id="..tostring(v.id).." count="..v.n.." locked="..tostring(v.locked))
end
local function suspend(msg)
  pending=nil; plan=nil; requested=false; halted=true
  last=msg
  if scope=="bank" then bankLastStatus=msg end
  say(msg.."  /ss sort to retry.")
end
local pump
local function schedule(delay)
  if not db or queued or halted or not requested then return end
  queued=true
  timer(delay or 0,function() queued=false; pump() end)
end
-- Only item pickup/drop files; never toggle global audio CVars.
local function quietMove(fn)
  if not db.silentSort or type(MuteSoundFile)~="function" or type(UnmuteSoundFile)~="function" then return fn() end
  local muted={}
  for id=567542,567577 do
    local already=false
    if type(IsSoundFileMuted)=="function" then
      local ok,value=pcall(IsSoundFileMuted,id)
      already=ok and value
    end
    if not already then
      local ok,result=pcall(MuteSoundFile,id)
      if ok and result~=false then muted[#muted+1]=id end
    end
  end
  local ok,result=pcall(fn)
  for _,id in ipairs(muted) do pcall(UnmuteSoundFile,id) end
  if not ok then error(result,0) end
  return result
end
local function move(p,q,merge)
  -- Last-line protection before any cursor operation, including stack merges.
  if not sameScope(p.b,q.b) then
    suspend("Blocked a cross-container sort; no items moved."); return false
  end
  if blocked() or (scope=="bank" and not bankOpen) or (scope=="inventory" and bankOpen) then return false end
  local a,b=slot(p.b,p.s),slot(q.b,q.s)
  if not sameScope(a.b,b.b) then
    suspend("Blocked an invalid container snapshot; no items moved."); return false
  end
  if a.sig~=p.sig or b.sig~=q.sig then
    dirty[p.b]=true; dirty[q.b]=true; plan=nil; schedule(.03); return false
  end
  if a.locked or b.locked then
    if not S.lockSince then S.lockSince=now() end
    if now()-S.lockSince>2 then suspend("Items stayed locked; sorting stopped.") else schedule(.08) end
    return false
  end
  S.lockSince=nil
  if not a.id then a,b=b,a end
  if not a.id then return false end
  if a.key==b.key and not merge then plan=nil; schedule(0); return false end
  local e1,e2
  if merge then
    e1=signature(a.key,a.n-merge); e2=signature(b.key,b.n+merge)
  else e1,e2=b.sig,a.sig end
  local moved=quietMove(function()
  local ok,err=pcall(pickup,a.b,a.s)
  if not ok or GetCursorInfo()~="item" then
    suspend("Client refused pickup; no further moves attempted.")
    return false
  end
  ok,err=pcall(pickup,b.b,b.s)
  -- The swapped item, or leftover partial stack, goes back into the source.
  if GetCursorInfo()=="item" then pcall(pickup,a.b,a.s) end
  if GetCursorInfo()=="item" then
    -- ClearCursor returns a picked-up bag item to its original location.
    pcall(ClearCursor)
    suspend("Move interrupted; check your cursor and bags.")
    return false
  end
  if not ok then suspend("Client refused destination; sorting stopped."); return false end
  return true
  end)
  if not moved then return false end
  pending={a=a,b=b,e1=e1,e2=e2,at=now(),merge=merge,settled=0}
  last="Waiting for item move"
  dirty[a.b]=true; dirty[b.b]=true
  schedule(0)
  return true
end
pump=function()
  if halted or not requested then return end
  if scope=="bank" and not bankOpen then requested=false; pending=nil; plan=nil; return end
  -- Never run inventory moves during a bank visit, including queued callbacks.
  if bankOpen and scope=="inventory" then requested=false;pending=nil;plan=nil;inventoryRequested=true;return end
  if blocked() then last="Waiting for combat, cursor or interaction"; return end
  if not pending and bankOpen and now()<externalSettleUntil then
    schedule(externalSettleUntil-now()); return
  end
  -- On inventory events only dirty bags are read. The cached index is the
  -- authoritative planning snapshot; the two moved slots are revalidated.
  local changed=false
  for b in pairs(dirty) do
    if inScope(b) then
    local old=index[b] or {}
    rescan(b)
    local new=index[b]
    if #old~=#new then changed=true end
    for s,v in ipairs(new) do
      local before=old[s]
      if not before or before.sig~=v.sig or before.quest~=v.quest or (before.m and before.m.temporary)~=(v.m and v.m.temporary) then
        if not pending or not ((b==pending.a.b and s==pending.a.s) or
            (b==pending.b.b and s==pending.b.s)) then changed=true end
      end
    end
    dirty[b]=nil
    end
  end
  if changed then plan=nil end
  if pending then
    if not sameScope(pending.a.b,pending.b.b) then
      suspend("Stopped an out-of-scope pending move."); return
    end
    local a=index[pending.a.b] and index[pending.a.b][pending.a.s]
    local b=index[pending.b.b] and index[pending.b.b][pending.b.s]
    local p=pending
    local ok
    if p.merge then
      ok=matches(a,p.a,p.a.n-p.merge,true) and matches(b,p.b,p.b.n+p.merge,true)
    else
      ok=matches(a,p.b,p.b.n,false) and matches(b,p.a,p.a.n,false)
    end
    if ok then
      -- Recompute if links/binding changed, rather than using a stale permutation.
      if p.merge or a.sig~=p.e1 or b.sig~=p.e2 then plan=nil end
      pending=nil
    elseif now()-p.at>5 then
      S.moveDetail="Before: "..describe(p.a).." / "..describe(p.b).."; after: "..describe(a).." / "..describe(b)
      suspend("Move not confirmed after 5 seconds; sorting stopped. /ss move for details.")
      return
    else
      dirty[pending.a.b]=true; dirty[pending.b.b]=true
      schedule(.03); return
    end
  end
  local a=order()
  local layout={}
  for i,v in ipairs(a) do layout[i]=v.b..":"..v.s end
  local layoutKey=table.concat(layout,",")
  if S.layoutKey~=layoutKey then plan=nil; S.layoutKey=layoutKey end
  if #a==0 then
    requested=false; plan=nil; last="No general bag slots"
    if scope=="bank" then
      bankLastStatus="No eligible bank slots detected"; say(bankLastStatus.." (/ss bankstatus)")
      -- No inventory work until bank close.
    elseif bankOpen and bankRequested then
      bankRequested=false; S.Request(true,false,"bank")
    end
    return
  end
  if not plan then
    local p,q,n=stackMove(a)
    if p then move(p,q,n); return end
    plan=desired(a)
  end
  local p,q,err=findMove(a,plan)
  if err then plan=nil; allDirty(); schedule(.04); return end
  if not p then
    local n,q=0,0; for _,v in ipairs(a) do if v.id then n=n+1; if v.quest then q=q+1 end end end
    requested=false; plan=nil; last=("Sorted (%s: %d items, %d quest, %d slots)"):format(scope,n,q,#a)
    if scope=="inventory" and bankOpen and bankRequested then
      bankRequested=false; scope="bank"; allDirty(); requested=true; schedule(0)
    elseif scope=="bank" then
      bankLastStatus=last
      -- Keep bank scope until the bank closes. Inventory work is deferred.
    end
    return
  end
  move(p,q)
end
function S.Request(full,manual,target)
  if not db then return end
  target=target or "inventory"
  if target~="bank" and target~="inventory" then return end
  if manual then halted=false; S.lockSince=nil end
  if halted then return end
  if target=="bank" then
    if not bankOpen then if manual then say("Open your bank first.") end; return end
    if scope~="bank" then scope="bank"; pending=nil;plan=nil; full=true; bankRequested=false end
    if #bankIDs==0 then refreshBankIDs();full=true end
    if #bankIDs==0 then bankLastStatus="Bank tab IDs unavailable; sorting skipped";return end
  elseif target=="inventory" and bankOpen then
    for b=0,4 do dirty[b]=true end
    inventoryRequested=true
    return
  end
  if full then allDirty(); plan=nil end
  requested=true; schedule(0)
end
function S.SetRule(id,rule)
  id=tonumber(id); if not id or id<=0 then return end
  if rule=="keep" or rule=="sell" then db.rules[id]=rule else db.rules[id]=nil end
  plan=nil
  if S.RefreshUI then S.RefreshUI() end
  -- Reclassification uses the same engine even with auto placement disabled.
  S.Request(false,true,"inventory")
  if bankOpen then S.Request(true,true,"bank") end
end
function S.SetAuto(value)
  db.auto=value and true or false
  if db.auto then S.Request(true,true,"inventory"); if bankOpen then S.Request(true,true,"bank") end
  else requested=false; bankRequested=false; inventoryRequested=false; plan=nil; pending=nil; scope="inventory"; last="Auto placement disabled" end
  if S.RefreshUI then S.RefreshUI() end
end
function S.RetryItem(id)
  local found,link=false,nil
  for b,a in pairs(index) do
    for _,v in ipairs(a) do if v.id==id then found=true; link=v.link; dirty[b]=true; break end end
  end
  if not found then waitData[id]=nil; retries[id]=nil; retryCount[id]=nil; return end
  meta(id,link); plan=nil
  if db.auto or requested then
    for b in pairs(dirty) do if b>=0 and b<=4 then S.Request(false,false,"inventory"); break end end
    if bankOpen then for b in pairs(dirty) do if isBank(b) then S.Request(false,false,"bank"); break end end end
  end
end
function S.GetDB() return db end
function S.Status() return last,halted,requested end
function S.Reverse()
  db.reverse=not db.reverse; S.Request(true,true,"inventory")
  say("Bag traversal "..(db.reverse and "reversed." or "normal."))
end
local function attach()
  if S.Attach then
    local ok,err=pcall(S.Attach)
    if not ok and not S.attachError then S.attachError=true; say("Bagnon button unavailable; /ss still works.") end
  end
end
local function login()
  SmartSortDB=type(SmartSortDB)=="table" and SmartSortDB or {}
  db=SmartSortDB
  db.rules=type(db.rules)=="table" and db.rules or {}
  if db.auto==nil then db.auto=true end
  if db.silentSort==nil then db.silentSort=true end
  local build=select(2,GetBuildInfo())
  if db.cacheSchema~=5 or db.cacheBuild~=build or type(db.cache)~="table" then
    db.cache={}; db.cacheSchema=5; db.cacheBuild=build
  end
  SLASH_SMARTSORT1="/ss"
  SlashCmdList.SMARTSORT=function(msg)
    msg=(msg or ""):lower():match("^%s*(.-)%s*$")
    if msg=="sort" then S.Request(true,true,"inventory")
    elseif msg=="bank" then S.Request(true,true,"bank")
    elseif msg=="bankstatus" then
      say(bankLastStatus.."; open="..tostring(bankOpen).."; active="..scope.."; queued="..tostring(bankRequested))
      if bankOpen then
        for _,b in ipairs(bankIDs) do local n=num(b) or 0; print("Confirmed bank tab "..b..": "..n.." slots") end
      end
    elseif msg=="reversebank" then db.bankReverse=not db.bankReverse; S.Request(true,true,"bank")
    elseif msg=="reverse" then S.Reverse()
    elseif msg=="layout" then
      local a=order(); for i,v in ipairs(a) do local x=decorate(v); print(("%d %d:%d %s section=%d category=%d quest=%s"):format(i,x.b,x.s,x.name,x.section,x.category,tostring(x.quest))) end
    elseif msg=="inspect" then
      local f=bagFrame("inventory"); local g=f and f.ItemGroup
      say("Inventory inspection; yellow-border items should report quest=true.")
      for b=0,4 do
        if isGeneral(b) then for s=1,num(b) do
          local v=decorate(slot(b,s))
          if v.id then
            print(("%d:%d  %d  %s  quest=%s class=%s bind=%s section=%d"):format(b,s,v.id,v.name,tostring(v.quest),tostring(v.m.class),tostring(v.m.bind),v.section))
          end
        end end
      end
    elseif msg=="move" then
      say(S.moveDetail or "No failed move recorded this session.")
    elseif msg=="status" then
      local n=0; for _ in pairs(db.cache) do n=n+1 end
      say(last.."; cached item types: "..n.."; auto: "..tostring(db.auto))
    elseif msg=="stop" then halted=true; requested=false; plan=nil; pending=nil; say("Stopped.")
    elseif S.Toggle then S.Toggle() end
  end
  for _,fn in ipairs({"ToggleAllBags","ToggleBackpack","OpenAllBags","OpenBackpack"}) do
    if type(_G[fn])=="function" and hooksecurefunc then
      pcall(hooksecurefunc,fn,function() timer(0,attach); timer(.4,attach); timer(1.5,attach) end)
    end
  end
  attach(); timer(.5,attach); timer(2,attach); timer(5,attach)
  -- Register commands and UI first: an unavailable item or equipment API on
  -- a newly logged-in character must not prevent SmartSort's controls loading.
  refreshProtected(); allDirty()
  for b=0,4 do
    local ok=pcall(rescan,b)
    if ok then dirty[b]=nil end
  end
  if db.auto then timer(.5,function() if db.auto then S.Request(true,false) end end) end
end
local starts={MERCHANT_SHOW="merchant",TRADE_SHOW="trade",AUCTION_HOUSE_SHOW="auction"}
local ends={MERCHANT_CLOSED="merchant",TRADE_CLOSED="trade",AUCTION_HOUSE_CLOSED="auction"}
local events={"PLAYER_LOGIN","BAG_UPDATE","BAG_UPDATE_DELAYED","ITEM_LOCK_CHANGED",
  "CURSOR_UPDATE","PLAYER_REGEN_ENABLED","GET_ITEM_INFO_RECEIVED","ITEM_DATA_LOAD_RESULT",
  "EQUIPMENT_SETS_CHANGED","BAG_OPEN","ADDON_LOADED","PLAYER_ENTERING_WORLD",
  "MERCHANT_SHOW","MERCHANT_CLOSED","BANKFRAME_OPENED","BANKFRAME_CLOSED",
  "TRADE_SHOW","TRADE_CLOSED","MAIL_SHOW","MAIL_CLOSED","MAIL_INBOX_UPDATE","PLAYERBANKSLOTS_CHANGED","PLAYERBANKBAGSLOTS_CHANGED","AUCTION_HOUSE_SHOW","AUCTION_HOUSE_CLOSED"}
for _,event in ipairs(events) do pcall(frame.RegisterEvent,frame,event) end
frame:SetScript("OnEvent",function(_,event,arg,success)
  if event=="PLAYER_LOGIN" then login(); return end
  if not db then return end
  if bankOpen and not pending and (event=="BAG_UPDATE" or event=="PLAYERBANKSLOTS_CHANGED" or event=="PLAYERBANKBAGSLOTS_CHANGED") then
    -- Let native right-click deposits/withdrawals settle before either local sort.
    externalSettleUntil=now()+.25
  end
  if event=="BANKFRAME_OPENED" then
    bankOpen=true; externalSettleUntil=now()+.25
    inventoryRequested=inventoryRequested or requested or pending~=nil
    requested=false;pending=nil;plan=nil;index={};dirty={};scope="bank";refreshBankIDs()
    timer(0,attach); timer(.3,attach); timer(1.5,attach); timer(4,attach)
    if db.auto then
      -- Bank slots can arrive after the open event; allow the UI and server data to settle.
      timer(.25,function() if bankOpen and db.auto then S.Request(true,false,"bank") end end)
      timer(1,function() if bankOpen and db.auto then S.Request(true,false,"bank") end end)
    end
  elseif event=="BANKFRAME_CLOSED" then
    bankOpen=false; bankRequested=false; externalSettleUntil=0
    bankIDs={};bankSet={};index={};dirty={};scope="inventory";pending=nil;plan=nil;requested=false
    local resume=db.auto or inventoryRequested;inventoryRequested=false
    if resume then S.Request(true,false,"inventory") end
  elseif event=="PLAYERBANKSLOTS_CHANGED" or event=="PLAYERBANKBAGSLOTS_CHANGED" then
    if bankOpen and db.auto then
      if event=="PLAYERBANKSLOTS_CHANGED" then if isBank(bankMain) then dirty[bankMain]=true end; S.Request(false,false,"bank")
      else S.Request(true,false,"bank") end
    end
  elseif event=="MAIL_INBOX_UPDATE" or event=="MAIL_CLOSED" then
    if db.auto then S.Request(true,false,"inventory") end
  elseif event=="BAG_UPDATE" then
    if isInventory(arg) then
      dirty[arg]=true
      if db.auto and not halted then S.Request(false,false,"inventory") end
    elseif type(arg)=="number" and bankOpen and isBank(arg) then
      dirty[arg]=true
      if db.auto then S.Request(false,false,"bank") end
    end
  elseif event=="BAG_UPDATE_DELAYED" then
    if db.auto and not halted then for b in pairs(dirty) do if inScope(b) then requested=true; break end end end
    schedule(0); attach()
  elseif event=="GET_ITEM_INFO_RECEIVED" or event=="ITEM_DATA_LOAD_RESULT" then
    if arg and waitData[arg] and success~=false then
      db.cache[arg]=nil
      for b,a in pairs(index) do for _,v in ipairs(a) do if v.id==arg then dirty[b]=true; break end end end
      plan=nil
      if db.auto and not halted then
        for b in pairs(dirty) do if b>=0 and b<=4 then S.Request(false,false,"inventory"); break end end
        if bankOpen then for b in pairs(dirty) do if isBank(b) then S.Request(false,false,"bank"); break end end end
      end
      schedule(0)
    end
    if db.rules[arg] and S.RefreshUI then S.RefreshUI() end
  elseif event=="EQUIPMENT_SETS_CHANGED" then
    refreshProtected(); plan=nil; if db.auto then S.Request(false,false,"inventory"); if bankOpen then S.Request(true,false,"bank") end end
  elseif starts[event] then busy[starts[event]]=true
  elseif ends[event] then busy[ends[event]]=nil; schedule(0)
  elseif event=="PLAYER_REGEN_ENABLED" or event=="CURSOR_UPDATE" or event=="ITEM_LOCK_CHANGED" then
    schedule(0); if event=="PLAYER_REGEN_ENABLED" then attach() end
  elseif event=="BAG_OPEN" or event=="ADDON_LOADED" or event=="PLAYER_ENTERING_WORLD" then timer(0,attach); if event~="ADDON_LOADED" then timer(.3,attach); timer(1.5,attach) end end
end)
