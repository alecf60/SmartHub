local _, addon = ...
local db, offset, rows = nil, 0, {}
local refresh
local fullScan, scanState, scanCache, historyCache, scanMessage
local scanRequested=false
local firstAHOpen=true
local showHidden = false
local live, pending, queue, quote = {}, nil, {}, nil
local scanPage, buyRow, cancelWork, checkRow, openItem, requestItem, finishBuy
local requestedItem, purchaseIntent
local function defer(fn) if C_Timer and C_Timer.After then C_Timer.After(0,fn) else fn() end end
local browseKeys, browsePrices = {}, {}
local AH = C_AuctionHouse
local function atAH() return AuctionHouseFrame and AuctionHouseFrame:IsShown() end
local function recent(v) return v and type(v.stamp)=='number' and time()-v.stamp >= 0 and time()-v.stamp <= 60 end

local function money(v)
  v = math.max(0, math.floor(tonumber(v) or 0))
  local g = math.floor(v / 10000)
  local s = math.floor(v / 100) % 100
  local c = v % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = string.format("|cffffd700%dg|r", g) end
  if s > 0 or g > 0 then parts[#parts + 1] = string.format("|cffc7c7cf%ds|r", s) end
  parts[#parts + 1] = string.format("|cffeda55f%dc|r", c)
  return table.concat(parts, " ")
end

local panel = CreateFrame('Frame', 'SmartAuctionWindow', UIParent, 'BasicFrameTemplateWithInset')
panel:SetSize(1010, 600)
panel:SetPoint('CENTER')
panel:SetMovable(false)
panel:SetClampedToScreen(true)
panel:EnableMouse(true)

panel:Hide()
panel.TitleText:SetText('SmartAuction')

-- Register with Blizzard's normal Escape-key window handling.
if UISpecialFrames then
  table.insert(UISpecialFrames, panel:GetName())
end

local art='Interface\\AddOns\\SmartAuction\\Media\\'
local theme={
  leather=art..'Charcoal',
  border='Interface\\DialogFrame\\UI-DialogBox-Gold-Border',
  metal='Interface\\Tooltips\\UI-Tooltip-Border',
}
local function texturedButton(b)
  b:SetNormalTexture(art..'RedButton')
  b:SetPushedTexture(art..'RedPressed')
  b:SetHighlightTexture(art..'AmberHighlight','ADD')
  b:SetDisabledTexture(art..'DisabledButton')
  return b
end
local function frameSkin(parent, edge)
  local frame=CreateFrame('Frame',nil,parent,'BackdropTemplate')
  frame:SetBackdrop({bgFile=theme.leather,edgeFile=edge or theme.metal,
    tile=true,tileSize=128,edgeSize=edge and 24 or 12,insets={left=3,right=3,top=3,bottom=3}})
  frame:SetBackdropColor(1,1,1,1)
  frame:SetBackdropBorderColor(.91,.70,.37,1)
  return frame
end
if panel.Inset and panel.Inset.Bg then panel.Inset.Bg:SetAlpha(0) end
if panel.Bg then panel.Bg:SetAlpha(0) end
local surface=frameSkin(panel,theme.border)
surface:SetPoint('TOPLEFT',1,-17)
surface:SetPoint('BOTTOMRIGHT',-1,0)
surface:SetFrameLevel(math.max(0,panel:GetFrameLevel()-1))
local navigation=frameSkin(surface)
navigation:SetPoint('TOPLEFT',850,-8)
navigation:SetFrameLevel(panel:GetFrameLevel())
navigation:SetPoint('BOTTOMRIGHT',-9,9)
local titleMetal=panel:CreateTexture(nil,'ARTWORK')
titleMetal:SetTexture(art..'TitlePlaque')
titleMetal:SetSize(320,48)
titleMetal:SetPoint('TOP',0,17)
panel.TitleText:SetFontObject(GameFontNormalLarge)
panel.TitleText:ClearAllPoints()
panel.TitleText:SetPoint('TOP',0,1)
panel.TitleText:SetTextColor(1,.78,.25)
local titleFont,_,titleFlags=panel.TitleText:GetFont()
if titleFont then panel.TitleText:SetFont(titleFont,23,titleFlags) end

local columnBar=frameSkin(panel)
columnBar:SetPoint('TOPLEFT',17,-108)
columnBar:SetPoint('TOPRIGHT',-167,-108)
columnBar:SetHeight(24)
local headerArt=columnBar:CreateTexture(nil,'BACKGROUND',nil,1)
headerArt:SetAllPoints()
headerArt:SetTexture(art..'RowShade')
for _,column in ipairs({{'Item',10},{'Quantity',328},{'Total cost',422},{'Est. profit',576}}) do
  local label=columnBar:CreateFontString(nil,'OVERLAY','GameFontNormalSmall')
  label:SetPoint('LEFT',column[2],0)
  label:SetText(column[1])
end
local emblem=navigation:CreateTexture(nil,'ARTWORK')
emblem:SetTexture('Interface\\TargetingFrame\\UI-PVP-Alliance')
emblem:SetSize(119,144)
emblem:SetPoint('TOP',0,-371)
emblem:SetVertexColor(.76,.58,.31,.20)

local topNote = panel:CreateFontString(nil, 'OVERLAY', 'GameFontHighlightSmall')
topNote:SetPoint('TOPLEFT', 22, -68)
topNote:SetPoint('TOPRIGHT', -167, -68)
topNote:SetJustifyH('LEFT')
topNote:SetText('Full market scan | Four-day median | Refresh to rescan.')

local status = panel:CreateFontString(nil, 'OVERLAY', 'GameFontNormal')
status:SetPoint('TOPLEFT', 22, -86)
status:SetPoint('TOPRIGHT', -167, -86)
status:SetJustifyH('LEFT')

local function button(text, x, y, w, fn)
  local b = CreateFrame('Button', nil, panel, 'UIPanelButtonTemplate')
  texturedButton(b)
  b:SetSize(w, 28)
  b:SetPoint('TOPLEFT', x, y)
  b:SetText(text)
  b:SetScript('OnClick', fn)
  return b
end

local function field(text, x, width)
  local l = panel:CreateFontString(nil, 'OVERLAY', 'GameFontNormalSmall')
  l:SetPoint('TOPLEFT', x, -36)
  l:SetText(text)
  local e = CreateFrame('EditBox', nil, panel, 'InputBoxTemplate')
  e:SetSize(width or 55, 22)
  e:SetPoint('LEFT', l, 'RIGHT', 8, 0)
  e:SetAutoFocus(false)
  e:SetNumeric(true)
  e.label=l
  return e
end

local profit = field('Min profit (g)', 18, 55)
local discount = field('Min discount %', 188, 55)
local cap = field('Max cost (g)', 372, 55)

local pageText = panel:CreateFontString(nil, 'OVERLAY', 'GameFontHighlight')
pageText:SetPoint('BOTTOM', panel, 'BOTTOM', 87, 42)

local rowFrames = {}
local openRowMenu,closeRowMenu
local selectedDeal
for i = 1, 7 do
  local row = CreateFrame('Button', nil, panel)
  row:SetSize(824, 53)
  row:SetPoint('TOPLEFT', 18, -133 - (i - 1) * 55)

  row:SetFrameLevel(panel:GetFrameLevel()+3)
  local bevel=frameSkin(row)
  bevel:SetAllPoints()
  bevel:SetFrameLevel(row:GetFrameLevel())
  bevel:SetBackdropColor(0,0,0,0)
  bevel:SetBackdropBorderColor(.36,.36,.38,1)
  row.bg = row:CreateTexture(nil, 'BORDER')
  row.bg:SetAllPoints(row)
  row.bg:SetTexture(art..'RowShade')
  if i % 2 == 0 then row.bg:SetVertexColor(.79,.79,.82,1) end

  row.highlight = row:CreateTexture(nil, 'HIGHLIGHT')
  row.highlight:SetAllPoints(row)
  row.highlight:SetTexture(art..'AmberHighlight')
  row.selection=row:CreateTexture(nil,'ARTWORK')
  row.selection:SetAllPoints()
  row.selection:SetTexture(art..'AmberHighlight')
  row.selection:Hide()
  row:SetScript('OnEnter',function() bevel:SetBackdropBorderColor(.95,.73,.32,1) end)
  row:SetScript('OnLeave',function() bevel:SetBackdropBorderColor(.36,.36,.38,1) end)

  -- Fixed columns keep values readable and avoid the action buttons.
  local function cell(template, x, y, width, size)
    local fs = row:CreateFontString(nil, 'OVERLAY', template)
    fs:SetPoint('TOPLEFT', x, y)
    fs:SetWidth(width)
    fs:SetJustifyH('LEFT')
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    if size and fs.GetFont and fs.SetFont then
      local path, _, flags = fs:GetFont()
      if path then fs:SetFont(path, size, flags) end
    end
    return fs
  end
  row.title = cell('GameFontNormalLarge', 60, -3, 260, 17)
  row.line1 = cell('GameFontHighlight', 60, -21, 260, 13)
  row.line2 = cell('GameFontHighlight', 60, -36, 260, 13)
  row.qtyValue = cell('GameFontHighlightLarge', 328, -15, 85, 17)
  row.note = cell('GameFontHighlightSmall', 328, -35, 88, 11)
  row.costValue = cell('GameFontHighlightLarge', 422, -18, 145, 18)
  row.profitValue = cell('GameFontHighlightLarge', 576, -18, 158, 18)

  row.iconButton = CreateFrame('Button', nil, row)
  row.iconButton:SetSize(42,42)
  local iconFrame=frameSkin(row.iconButton)
  iconFrame:SetPoint('TOPLEFT',-3,3)
  iconFrame:SetPoint('BOTTOMRIGHT',3,-3)
  iconFrame:SetBackdropColor(0,0,0,0)
  row.iconButton:SetPoint('LEFT', 9, 0)
  row.icon = row.iconButton:CreateTexture(nil, 'ARTWORK')
  row.icon:SetAllPoints()
  row.icon:SetTexCoord(.07,.93,.07,.93)
  row.iconButton:SetScript('OnEnter', function(self)
    if not row.itemID then return end
    GameTooltip:SetOwner(self, 'ANCHOR_RIGHT')
    GameTooltip:SetHyperlink('item:' .. row.itemID)
    GameTooltip:Show()
  end)
  row.iconButton:SetScript('OnLeave', function(self)
    if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
  end)
  row.itemName = nil
  row:RegisterForClicks('LeftButtonUp','RightButtonUp')
  row.iconButton:RegisterForClicks('RightButtonUp')
  row.iconButton:SetScript('OnClick',function() if row.itemID then openRowMenu(row) end end)
  row:SetScript('OnClick', function(self,mouseButton)
    if not self.itemID then return end
    if mouseButton=='RightButton' then openRowMenu(self); return end
    closeRowMenu()
    selectedDeal=self.itemID
    requestItem(self.itemID,self.itemName,self.deal and self.deal.low)
    refresh()
  end)
  row.buyButton = CreateFrame('Button', nil, row, 'UIPanelButtonTemplate')
  texturedButton(row.buyButton)
  row.buyButton:SetSize(76,27)
  row.buyButton:SetPoint('RIGHT', -8,0)
  row.buyButton:SetText('Buy')
  row.buyButton:Disable()
  row.buyButton:SetScript('OnClick', function() closeRowMenu(); buyRow(row) end)
  rowFrames[i] = row
end

local rowMenu=frameSkin(UIParent,theme.border)
rowMenu:SetSize(208,103)
rowMenu:SetFrameStrata('DIALOG')
rowMenu:SetClampedToScreen(true)
rowMenu:EnableMouse(true)
rowMenu:Hide()
local copyDialog=frameSkin(UIParent,theme.border)
copyDialog:SetSize(380,84)
copyDialog:SetPoint('CENTER')
copyDialog:SetFrameStrata('DIALOG')
copyDialog:Hide()
local copyLabel=copyDialog:CreateFontString(nil,'OVERLAY','GameFontNormal')
copyLabel:SetPoint('TOP',0,-10)
copyLabel:SetText('Copy item link with Ctrl+C')
local copyField=CreateFrame('EditBox',nil,copyDialog,'InputBoxTemplate')
copyField:SetSize(338,24)
copyField:SetPoint('CENTER',0,-5)
copyField:SetAutoFocus(false)
copyField:SetScript('OnEscapePressed',function() copyDialog:Hide() end)
copyField:SetScript('OnEnterPressed',function() copyDialog:Hide() end)
local menuItem,menuName,menuHide
closeRowMenu=function() rowMenu:Hide() end
local function rowAction(index,label,iconID,action)
  local option=CreateFrame('Button',nil,rowMenu)
  option:SetSize(192,28)
  option:SetPoint('TOPLEFT',8,-7-(index-1)*29)
  local icon=option:CreateTexture(nil,'ARTWORK')
  icon:SetSize(16,16)
  icon:SetPoint('LEFT',7,0)
  icon:SetTexture(iconID)
  icon:SetVertexColor(1,.78,.37)
  local text=option:CreateFontString(nil,'OVERLAY','GameFontHighlight')
  text:SetPoint('LEFT',30,0)
  text:SetText(label)
  local hover=option:CreateTexture(nil,'HIGHLIGHT')
  hover:SetAllPoints()
  hover:SetTexture(art..'AmberHighlight')
  option:SetScript('OnClick',function() closeRowMenu(); action() end)
  return text
end
menuHide=rowAction(1,'Hide item',132320,function()
  db.hidden[menuItem]=not db.hidden[menuItem] or nil
  offset=0; refresh(true)
end)
rowAction(2,'Add to shopping list',133784,function()
  local row=menuItem and addon.menuDeal
  local item=db.shopping[menuItem]
  db.shopping[menuItem]={name=menuName,quantity=(item and item.quantity or 0)+math.max(1,row and row.qty or 1)}
end)
rowAction(3,'Copy item link',134328,function()
  local getInfo=C_Item and C_Item.GetItemInfo or GetItemInfo
  local _,link
  if getInfo then _,link=getInfo(menuItem) end
  copyField:SetText(link or ('item:'..menuItem))
  copyDialog:Show()
  copyField:SetFocus()
  copyField:HighlightText()
end)
openRowMenu=function(row)
  menuItem,menuName,addon.menuDeal=row.itemID,row.itemName,row.deal
  menuHide:SetText(db.hidden[menuItem] and 'Unhide item' or 'Hide item')
  local x,y=GetCursorPosition()
  local scale=UIParent:GetEffectiveScale()
  rowMenu:ClearAllPoints()
  rowMenu:SetPoint('TOPLEFT',UIParent,'BOTTOMLEFT',x/scale,y/scale)
  rowMenu:Show()
end
local dismissMenu=CreateFrame('Frame')
pcall(dismissMenu.RegisterEvent,dismissMenu,'GLOBAL_MOUSE_DOWN')
dismissMenu:SetScript('OnEvent',function()
  if rowMenu:IsShown() and not rowMenu:IsMouseOver() then closeRowMenu() end
  if copyDialog:IsShown() and not copyDialog:IsMouseOver() then copyDialog:Hide() end
end)
panel:HookScript('OnHide',function() closeRowMenu(); copyDialog:Hide() end)

local credit = panel:CreateFontString(nil, 'OVERLAY', 'GameFontHighlightSmall')
credit:SetPoint('BOTTOMLEFT', 18, 16)
credit:SetText('History: local auction scans')

local sideTabs={}
local counts = {}
local function historicalPrice(id)
  local today=math.floor(time()/86400)
  local localDays=historyCache and historyCache[id]
  if not localDays then return nil,0 end
  local prices={}
  for day=today-4,today-1 do
    local price=localDays[day]
    if type(price)=='number' and price>0 and price<math.huge then
      prices[#prices+1]=price
    end
  end
  if #prices<4 then return nil,#prices end
  table.sort(prices)
  return (prices[2]+prices[3])/2,#prices
end
local function compareListings(entry)
  if not entry or not entry.lots then return end
  local nextPrice,offers
  for _,lot in ipairs(entry.lots) do
    local unit=lot.buyout/lot.size
    if unit>entry.price then
      if nextPrice and unit>nextPrice then break end
      nextPrice=unit
      offers=(offers or 0)+lot.count
    end
  end
  return nextPrice,offers or 0
end
local function makeRow(id,verification)
  local entry=scanCache and scanCache.items and scanCache.items[id]
  local checked=verification and live[id] or entry
  local low=checked and checked.price or 0
  local historical=historicalPrice(id)
  local nextPrice,offers=compareListings(entry)
  if verification then
    nextPrice=checked and checked.nextPrice
    offers=checked and checked.nextOffers or 0
  end
  local ref=historical
  if nextPrice and (historical or offers>=2) then ref=math.min(historical or nextPrice,nextPrice) end
  local qty=checked and checked.qty or 0
  local profit=ref and math.floor(ref*.95*qty-low*qty) or 0
  local pct=ref and (ref-low)/ref*100 or 0
  local total=low*qty
  local eligible=ref~=nil and low>0 and qty>0 and profit>0
    and profit>=db.minProfit*10000 and pct>=db.discount and total<=db.cap*10000
  return {id=id,name=(entry and entry.name) or tostring(id),low=low,ref=ref or 0,
    p=qty>0 and profit/qty or 0,profit=profit,qty=qty,checked=checked,nextPrice=nextPrice,
    discount=math.floor(pct+.5),eligible=eligible,hasHistory=historical~=nil,reference=ref~=nil}
end
local function buildRows()
  rows={}
  counts={total=0,history=0,competition=0,hidden=0,filters=0,price=0}
  for id,entry in pairs(scanCache and scanCache.items or {}) do
    counts.total=counts.total+1
    local r=makeRow(id)
    if db.hidden[id] then counts.hidden=counts.hidden+1; if showHidden then rows[#rows+1]=r end
    elseif not showHidden then
      if not r.reference then counts.history=counts.history+1
      elseif r.eligible then rows[#rows+1]=r else counts.filters=counts.filters+1 end
    end
  end
  table.sort(rows,function(a,b) local ap,bp=a.profit,b.profit; if ap==bp then return a.id<b.id end return ap>bp end)
end

refresh = function(rebuild)
  closeRowMenu()
  if rebuild then buildRows() end
  local perPage = #rowFrames
  local maxOffset = math.max(0, (math.ceil(#rows / perPage)-1)*perPage)
  if offset < 0 then offset = 0 end
  if offset > maxOffset then offset = maxOffset end

  for i, row in ipairs(rowFrames) do
    local r = rows[i + offset]
    if r then
      row.itemName = r.name
      row.itemID = r.id
      local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(r.id)
      if not icon and GetItemIcon then icon = GetItemIcon(r.id) end
      row.icon:SetTexture(icon or 134400)
      if not icon and C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(r.id) end
      row.selection:SetShown(row.itemID==selectedDeal)
      row.title:SetText(r.name)
      row.deal = r
      local current = r.checked and money(r.low) or 'No price'
      row.line1:SetText('Current price: '..current)
      row.line2:SetText('Next listed price: '..(r.nextPrice and money(r.nextPrice) or 'Unavailable'))
      row.qtyValue:SetText(r.qty and tostring(r.qty) or '—')
      local total=r.qty and r.low*r.qty
      local estimate=r.profit
      row.costValue:SetText(total and money(total) or '—')
      row.profitValue:SetText(estimate and ((estimate<0 and '-' or '')..money(math.abs(estimate))) or '—')
      if estimate and estimate>0 then
        row.profitValue:SetTextColor(1,.82,.30)
        -- Money strings contain inline coin colors; retain those for legibility.
      elseif estimate and estimate<0 then row.profitValue:SetTextColor(1,.3,.3)
      else row.profitValue:SetTextColor(.85,.85,.85) end
      if not r.checked then
        row.note:SetText('No scan')
      elseif not r.eligible then
        row.note:SetText('Not a deal')
      elseif not r.hasHistory then
        row.note:SetText('Scan estimate')
      elseif total and total>db.cap*10000 then
        row.note:SetText('Over cap')
      else
        row.note:SetText('')
      end
      row.buyButton:SetText(r.checked and r.checked.commodity==false and 'Search' or 'Buy')
      if not scanState and not showHidden and not quote and not purchaseIntent and atAH() and (r.checked and (r.checked.commodity==false or (r.eligible and total and total<=db.cap*10000 and total<=GetMoney()))) then row.buyButton:Enable() else row.buyButton:Disable() end
      row:Show()
    else
      row.itemName = nil
      row.itemID = nil
      row.deal = nil
      row.buyButton:Disable()
      row.title:SetText('')
      row.line1:SetText('')
      row.line2:SetText('')
      row.qtyValue:SetText('')
      row.costValue:SetText('')
      row.profitValue:SetText('')
      row.note:SetText('')
      row:Hide()
    end
  end

  if scanState then status:SetText(scanMessage or 'Scanning full auction house...')
  elseif scanCache and scanCache.stamp then
    status:SetText(string.format('%d %s | Scan: %s',#rows,showHidden and 'hidden items' or 'deals found',date('%m/%d %H:%M',scanCache.stamp)))
  else status:SetText('No completed market scan. Open auction house and Refresh.') end
  topNote:SetText((not scanState and scanMessage) or string.format('%d scanned items | %d without a comparison price',counts.total or 0,counts.history or 0))

  local currentPage = math.floor(offset / perPage) + 1
  local totalPages = math.max(1, math.ceil(#rows / perPage))
  pageText:SetText(string.format('Page %d / %d', currentPage, totalPages))
end

local applyButton=button('Apply', 560, -30, 90, function()
  db.minProfit = math.max(0, tonumber(profit:GetText()) or 1)
  db.discount = math.max(0, math.min(100, tonumber(discount:GetText()) or 20))
  db.cap = math.max(0, tonumber(cap:GetText()) or 50)
  offset = 0
  refresh(true)
end)
button('Refresh', 660, -30, 125, function() fullScan(true) end)
local previousButton=button('Previous', 18, -532, 110, function() offset = offset - #rowFrames; refresh() end)
local nextButton=button('Next', 138, -532, 110, function() offset = offset + #rowFrames; refresh() end)
local hiddenButton
hiddenButton=button('Show hidden', 258, -532, 130, function() showHidden=not showHidden; hiddenButton:SetText(showHidden and 'Show deals' or 'Show hidden'); offset=0; refresh(true) end)

local mode='Sniping'
local selectedCraft
local recipes={}
local recipeRevision=0
local craftWork,craftResults,craftStamp,craftRevision
local renderCrafting
local craftLines,shoppingButtons={},{}
local function recipeOutput(link)
  return type(link)=='string' and tonumber(link:match('item:(%d+)'))
end

local function loadRecipes()
  recipeRevision=recipeRevision+1
  local api=C_TradeSkillUI
  if api and api.GetAllRecipeIDs and api.GetRecipeInfo and api.GetRecipeSchematic then
    for _,recipeID in ipairs(api.GetAllRecipeIDs() or {}) do
      local info=api.GetRecipeInfo(recipeID)
      if info and info.learned then
        local schematic=api.GetRecipeSchematic(recipeID,false)
        local id=schematic and schematic.outputItemID
        if not id and api.GetRecipeItemLink then id=recipeOutput(api.GetRecipeItemLink(recipeID)) end
        local output=schematic and schematic.quantityMin
        local slots=schematic and schematic.reagentSlotSchematics
        if id and output and output>0 and type(slots)=='table' then
          local reagents={}
          local supported=true
          for _,slot in ipairs(slots) do
            local options=slot.reagents
            local required=slot.required or (slot.required==nil and not slot.isOptional)
            if required then
              if not options or #options~=1 or not options[1].itemID or not slot.quantityRequired or slot.quantityRequired<=0 then
                supported=false; break
              end
              reagents[#reagents+1]={id=options[1].itemID,quantity=slot.quantityRequired}
            end
          end
          if supported and #reagents>0 then recipes[id]={id=id,output=output,reagents=reagents,name=info.name or tostring(id)} end
        end
      end
    end
  elseif GetNumTradeSkills and GetTradeSkillInfo and GetTradeSkillItemLink and GetTradeSkillNumReagents and GetTradeSkillReagentItemLink and GetTradeSkillReagentInfo then
    for index=1,GetNumTradeSkills() do
      local name,kind=GetTradeSkillInfo(index)
      local id=kind~='header' and recipeOutput(GetTradeSkillItemLink(index))
      if id then
        local reagents={}
        local supported=true
        for slot=1,GetTradeSkillNumReagents(index) do
          local reagent=recipeOutput(GetTradeSkillReagentItemLink(index,slot))
          local _,_,quantity=GetTradeSkillReagentInfo(index,slot)
          if not reagent or not quantity or quantity<=0 then supported=false; break end
          reagents[#reagents+1]={id=reagent,quantity=quantity}
        end
        local output=GetTradeSkillNumMade and GetTradeSkillNumMade(index) or 1
        if supported and output>0 and #reagents>0 then recipes[id]={id=id,output=output,reagents=reagents,name=name or tostring(id)} end
      end
    end
  end
end

local craftView=CreateFrame('Frame',nil,panel)
craftView:SetPoint('TOPLEFT',18,-112)
craftView:SetPoint('BOTTOMRIGHT',-170,68)
craftView:Hide()
local headline=craftView:CreateFontString(nil,'OVERLAY','GameFontNormal')
headline:SetPoint('TOPLEFT',0,0)
local chooser=CreateFrame('Button',nil,craftView,'UIPanelButtonTemplate')
texturedButton(chooser)
chooser:SetSize(120,28)
chooser:SetPoint('BOTTOMLEFT',0,0)
chooser:SetText('Next recipe')
local paging=CreateFrame('Button',nil,craftView,'UIPanelButtonTemplate')
texturedButton(paging)
paging:SetSize(120,28)
paging:SetPoint('BOTTOMLEFT',126,0)
paging:SetText('Next page')
local craftIndex,shoppingPage=1,0
for i=1,10 do
  local line=craftView:CreateFontString(nil,'OVERLAY','GameFontHighlight')
  line:SetPoint('TOPLEFT',0,-30*i)
  craftLines[i]=line
  local search=CreateFrame('Button',nil,craftView,'UIPanelButtonTemplate')
  texturedButton(search)
  search:SetSize(104,26)
  search:SetPoint('TOPRIGHT',0,-30*i+4)
  search:SetText('Find auction')
  search:Hide()
  shoppingButtons[i]=search
end

local function estimateDeposit(id,quantity)
  if not atAH() or not AH or not AH.CalculateCommodityDeposit or not AH.MakeItemKey or not AH.GetItemKeyInfo then return end
  local ok,deposit=pcall(function()
    local info=AH.GetItemKeyInfo(AH.MakeItemKey(id,0,0,0))
    if info and info.isCommodity then return AH.CalculateCommodityDeposit(id,1,quantity) end
  end)
  if ok and type(deposit)=='number' and deposit>=0 then return deposit end
end

local function observeOwned()
  if not db or not AH or not AH.GetOwnedAuctions then return end
  local ok,owned=pcall(AH.GetOwnedAuctions)
  if not ok or type(owned)~='table' then return end
  local statuses=Enum and Enum.AuctionStatus
  for _,auction in ipairs(owned) do
    addon.VendorGuard.Observe(db.vendorGuard,auction.auctionID,auction.itemKey and auction.itemKey.itemID)
    if statuses and statuses.Sold~=nil and auction.status==statuses.Sold then
      addon.VendorGuard.Outcome(db.vendorGuard,auction.auctionID,'sold')
    end
  end
end

renderCrafting=function()
  for i,line in ipairs(craftLines) do
    line:SetText('')
    shoppingButtons[i]:Hide()
  end
  chooser:SetShown(mode=='Crafting')
  paging:Hide()
  if mode=='Settings' then
    headline:SetText('Sniping filters')
    craftLines[1]:SetText('Minimum discount is relative to the four-day median. The default is 20%.')
    craftLines[2]:SetText('Maximum cost applies to the full purchase, including all units.')
    craftLines[3]:SetText('To record a confirmed deposit, enter /sa deposit <auction ID> <copper>.')
    return
  end
  if mode=='Selling' then
    headline:SetText('Owned auctions and observed competition')
    if not atAH() or not AH or not AH.GetOwnedAuctions then
      craftLines[1]:SetText('Open the auction house to view supported owned auction data.')
      return
    end
    local ok,owned=pcall(AH.GetOwnedAuctions)
    if not ok or type(owned)~='table' or #owned==0 then
      craftLines[1]:SetText('No owned auctions in the client cache. Open the native Auctions tab to load them.')
      return
    end
    local totals=addon.VendorGuard.Summary(db.vendorGuard)
    local pages=math.ceil(#owned/#craftLines)
    shoppingPage=shoppingPage%pages
    paging:SetShown(pages>1)
    local stamp=scanCache and scanCache.stamp
    local fresh=stamp and time()>=stamp and time()-stamp<=7200
    for i,line in ipairs(craftLines) do
      local auction=owned[shoppingPage*#craftLines+i]
      if auction then
        local id=auction.itemKey and auction.itemKey.itemID
        local entry=fresh and id and scanCache.items and scanCache.items[id]
        local buyout,quantity=tonumber(auction.buyoutAmount),tonumber(auction.quantity)
        local unit=buyout and quantity and buyout>0 and quantity>0 and buyout/quantity
        local name=auction.itemLink or (id and GetItemInfo and GetItemInfo(id)) or 'Unknown item'
        local marketPrice=entry and entry.price
        local undercut=unit and marketPrice and marketPrice<unit
        local vendor=id and GetItemInfo and select(11,GetItemInfo(id))
        local stats=totals[id]
        local deposit=unit and id and estimateDeposit(id,quantity)
        local expected=unit and marketPrice and math.floor(math.min(unit,marketPrice)*quantity*.95)
        local recommendation=addon.VendorGuard.Recommend(type(vendor)=='number' and quantity and vendor*quantity,
          expected,deposit,stats and stats.lost)
        if stats and stats.unknownLosses>0 and recommendation=='Safe to repost' then
          recommendation='Deposit history incomplete'
        end
        line:SetText(name..'  |  Market: '..(marketPrice and money(marketPrice) or 'Unavailable')..
          (undercut and ' (below yours)' or '')..'  |  Net: '..(expected and money(expected) or 'Unavailable')..
          '  |  '..recommendation..'  |  ID '..tostring(auction.auctionID or '?'))
      end
    end
    return
  end
  if mode=='History' then
    headline:SetText('Price and supply history for the selected item')
    local id=addon.historyItem
    if not id then craftLines[1]:SetText('Select a deal in Sniping to inspect its history.'); return end
    local days=historyCache and historyCache[id] or {}
    local supplies=scanCache and scanCache.dailySupply and scanCache.dailySupply[id] or {}
    local entry=scanCache and scanCache.items and scanCache.items[id]
    craftLines[1]:SetText(entry and entry.name or ('Item '..id))
    local today=math.floor(time()/86400)
    for i=1,4 do
      local day=today-i
      local low=days[day]
      local supply=supplies[day]
      craftLines[i+1]:SetText(date('!%m/%d',day*86400)..' UTC   |   Low: '..(low and money(low) or 'Unavailable')..
        '   |   Last observed supply: '..(supply and tostring(supply) or 'Unavailable'))
    end
    return
  end
  if mode=='Shopping' then
    headline:SetText('Shopping list')
    local wanted={}
    for id,count in pairs(selectedCraft and selectedCraft.shopping or {}) do wanted[id]=count end
    for id,item in pairs(db.shopping) do wanted[id]=(wanted[id] or 0)+item.quantity end
    local ids={}
    for id in pairs(wanted) do ids[#ids+1]=id end
    if #ids==0 then craftLines[1]:SetText('Add an item from Sniping or select a profitable craft.'); return end
    table.sort(ids)
    local pages=math.max(1,math.ceil(#ids/#craftLines))
    shoppingPage=shoppingPage%pages
    paging:SetShown(pages>1)
    for i,line in ipairs(craftLines) do
      local id=ids[shoppingPage*#craftLines+i]
      if id then
        local count=wanted[id]
        local owned=GetItemCount and GetItemCount(id) or 0
        local name=GetItemInfo and GetItemInfo(id) or (db.shopping[id] and db.shopping[id].name) or ('Item '..id)
        line:SetText(string.format('%s   |   Planned purchase quantity: %d   |   Owned: %d',name,count,owned))
        local search=shoppingButtons[i]
        search:SetShown(atAH())
        search:SetScript('OnClick',function() requestItem(id,name) end)
      end
    end
    return
  end
  headline:SetText('Profitable crafts')
  local stamp=scanCache and scanCache.stamp
  if not stamp or time()-stamp>7200 or time()<stamp then
    craftLines[1]:SetText('Refresh the auction scan to price your recipes.')
    selectedCraft=nil
    return
  end
  if not next(recipes) then
    craftLines[1]:SetText('Open each learned profession once so SmartAuction can read its recipes.')
    selectedCraft=nil
    return
  end
  if craftStamp~=stamp or craftRevision~=recipeRevision then
    craftStamp,craftRevision=stamp,recipeRevision
    craftResults=nil
    craftWork=coroutine.create(function()
      local results={}
      local entries=scanCache.items or {}
      local market=setmetatable({}, {__index=function(_,id) return entries[id] and entries[id].lots end})
      for id,recipe in pairs(recipes) do
        local output=entries[id]
        if output and output.price and output.price>0 then
          local median=historicalPrice(id)
          local resale=math.min(output.price,median or output.price)
          local net=math.floor(resale*recipe.output*.95)
          local result=addon.Crafting.Evaluate(recipe,market,recipes,100,net)
          if result.count>0 then
            results[#results+1]={recipe=recipe,result=result,resale=resale,history=median~=nil}
          end
        end
        coroutine.yield()
      end
      table.sort(results,function(a,b)
        if a.result.profit==b.result.profit then return a.recipe.id<b.recipe.id end
        return a.result.profit>b.result.profit
      end)
      craftResults=results
    end)
    craftIndex=1
  end
  if not craftResults then
    craftLines[1]:SetText('Checking learned recipes against the scan…')
    selectedCraft=nil
    return
  end
  if #craftResults==0 then
    craftLines[1]:SetText('No learned recipes have a positive estimated profit with this scan.')
    craftLines[2]:SetText('Recipes need a scanned output price and enough priced materials.')
    selectedCraft=nil
    return
  end
  craftIndex=(craftIndex-1)%#craftResults+1
  local result=craftResults[craftIndex]
  local recipe=result.recipe
  selectedCraft=result.result
  chooser:SetShown(#craftResults>1)
  local deposit=estimateDeposit(recipe.id,recipe.output)
  craftLines[1]:SetText(recipe.name..'  ('..craftIndex..' / '..#craftResults..' profitable recipes)')
  craftLines[2]:SetText('Profitable crafts: '..selectedCraft.count..'   |   Estimated resale: '..money(result.resale)..
    ' per unit '..(result.history and '' or '(current scan)'))
  craftLines[3]:SetText('Material investment: '..money(selectedCraft.cost))
  craftLines[4]:SetText('Estimated profit after auction fees: '..money(selectedCraft.profit))
  craftLines[5]:SetText(deposit and ('Upfront deposit per craft: '..money(deposit)..' (returned on sale).')
    or 'Deposit estimate unavailable. Profit assumes a successful sale.')

end

local craftDriver=CreateFrame('Frame',nil,panel)
craftDriver:SetScript('OnUpdate',function()
  if not craftWork or mode~='Crafting' then return end
  for _=1,4 do
    local ok,err=coroutine.resume(craftWork)
    if not ok then
      craftWork=nil
      craftResults={}
      geterrorhandler()(err)
      renderCrafting()
      return
    end
    if coroutine.status(craftWork)=='dead' then
      craftWork=nil
      renderCrafting()
      return
    end
  end
end)

local function selectMode(nextMode)
  closeRowMenu()
  mode=nextMode
  for name,fill in pairs(sideTabs) do fill:SetShown(name==mode) end
  local sniping=mode=='Sniping'
  local filters=sniping or mode=='Settings'
  profit:SetShown(filters)
  discount:SetShown(filters)
  cap:SetShown(filters)
  applyButton:SetShown(filters)
  for _,field in ipairs({profit,discount,cap}) do field.label:SetShown(filters) end
  craftView:SetShown(not sniping)
  previousButton:SetShown(sniping)
  nextButton:SetShown(sniping)
  hiddenButton:SetShown(sniping)
  pageText:SetShown(sniping)
  columnBar:SetShown(sniping)
  if sniping then refresh(true)
  else
    for _,row in ipairs(rowFrames) do row:Hide() end
    renderCrafting()
  end
end
chooser:SetScript('OnClick',function() craftIndex=craftIndex+1; renderCrafting() end)
paging:SetScript('OnClick',function() shoppingPage=shoppingPage+1; renderCrafting() end)
for index,spec in ipairs({
  {'Sniping',132212},{'Crafting',136241},{'Shopping',133784},
  {'History',134939},{'Selling',134328},{'Settings',134429},
}) do
  local name=spec[1]
  local tab=CreateFrame('Button',nil,panel)
  tab:SetSize(141,43)
  tab:SetPoint('TOPLEFT',858,-84-(index-1)*49)
  tab:SetFrameLevel(panel:GetFrameLevel()+4)
  local bezel=tab:CreateTexture(nil,'BACKGROUND')
  bezel:SetAllPoints()
  bezel:SetTexture(art..'Navigation')
  local icon=tab:CreateTexture(nil,'ARTWORK')
  icon:SetSize(24,24)
  icon:SetPoint('LEFT',10,0)
  icon:SetTexture(art..'NavIcons')
  local col=(index-1)%4
  local row=math.floor((index-1)/4)
  icon:SetTexCoord(col/4,(col+1)/4,row/2,(row+1)/2)
  local label=tab:CreateFontString(nil,'OVERLAY','GameFontNormal')
  label:SetPoint('LEFT',43,0)
  label:SetTextColor(1,.87,.65)
  label:SetText(name)
  local fill=tab:CreateTexture(nil,'BACKGROUND',nil,1)
  fill:SetAllPoints()
  fill:SetTexture(art..'NavigationActive')
  fill:SetShown(name==mode)
  local hover=tab:CreateTexture(nil,'HIGHLIGHT')
  hover:SetAllPoints()
  hover:SetTexture(art..'AmberHighlight')
  sideTabs[name]=fill
  tab:SetScript('OnClick',function()
    if name=='Crafting' then pcall(loadRecipes) end
    shoppingPage=0
    selectMode(name)
  end)
end
for _,row in ipairs(rowFrames) do
  row:HookScript('OnClick',function(self) addon.historyItem=self.itemID end)
end
local refreshSniping=refresh
refresh=function(rebuild)
  refreshSniping(rebuild)
  if mode~='Sniping' then
    for _,row in ipairs(rowFrames) do row:Hide() end
    if rebuild then renderCrafting() end
  end
end

local function dock()
  local ah=AuctionHouseFrame
  if not ah or not ah:IsShown() then return end
  panel:ClearAllPoints()
  local rootScale=UIParent:GetEffectiveScale()
  local rootWidth,rootHeight=UIParent:GetWidth(),UIParent:GetHeight()
  local ahScale=ah:GetEffectiveScale()/rootScale
  local available=rootWidth-(ah:GetRight() or 0)*ahScale-12
  local vertical=math.max(0,math.min(ah:GetHeight()*ahScale,(ah:GetTop() or 0)*ahScale))
  if available>=1010*.45 and vertical>=600*.45 then
    panel:SetScale(math.min(1,available/1010,vertical/600))
    panel:SetPoint('TOPLEFT',ah,'TOPRIGHT',6,0)
  else
    panel:SetScale(math.min(1,(rootWidth-24)/1010,(rootHeight-32)/600))
    panel:SetPoint('TOPRIGHT',UIParent,'TOPRIGHT',-12,-24)
  end
end
local function show()
  if not db then return end
  profit:SetText(tostring(db.minProfit))
  discount:SetText(tostring(db.discount))
  cap:SetText(tostring(db.cap))
  refresh(true)
  dock()
  panel:Show()
  
end

SLASH_SMARTAUCTION1 = '/sa'
SLASH_SMARTAUCTION2 = '/smartauction'
SlashCmdList.SMARTAUCTION = function(message)
  local auctionID,deposit=(message or ''):match('^%s*deposit%s+(%d+)%s+(%d+)%s*$')
  if auctionID and db then
    local recorded=addon.VendorGuard.Deposit(db.vendorGuard,tonumber(auctionID),tonumber(deposit))
    print(recorded and 'SmartAuction: deposit recorded.' or 'SmartAuction: auction ID is unknown.')
    if mode=='Selling' and panel:IsShown() then renderCrafting() end
    return
  end
  if panel:IsShown() then panel:Hide() else show() end
end

local f = CreateFrame('Frame')
f:RegisterEvent('ADDON_LOADED')
f:RegisterEvent('AUCTION_HOUSE_SHOW')
f:RegisterEvent('AUCTION_HOUSE_CLOSED')
f:RegisterEvent('ITEM_DATA_LOAD_RESULT')
pcall(f.RegisterEvent,f,'TRADE_SKILL_SHOW')
pcall(f.RegisterEvent,f,'TRADE_SKILL_LIST_UPDATE')
pcall(f.RegisterEvent,f,'TRADE_SKILL_DATA_SOURCE_CHANGED')
for _,event in ipairs({'OWNED_AUCTIONS_UPDATED','AUCTION_HOUSE_AUCTION_CREATED','AUCTION_HOUSE_AUCTIONS_EXPIRED','AUCTION_CANCELED'}) do
  pcall(f.RegisterEvent,f,event)
end

f:SetScript('OnEvent', function(_, e, arg)
  if e == 'ADDON_LOADED' and arg == 'SmartAuction' then
    SmartAuctionDB = SmartAuctionDB or {}
    db = SmartAuctionDB
    db.shopping=type(db.shopping)=='table' and db.shopping or {}
    db.recipes=type(db.recipes)=='table' and db.recipes or {}
    recipes=db.recipes
    db.vendorGuard=type(db.vendorGuard)=='table' and db.vendorGuard or {}
    db.hidden = db.hidden or {}
    db.minProfit = db.minProfit or 1
    db.discount = db.discount or 20
    db.cap = db.cap or 50
    db.scanV3=db.scanV3 or {}; db.historyV3=db.historyV3 or {}
    local scope=(GetRealmName and GetRealmName() or '?')..':'..(UnitFactionGroup and UnitFactionGroup('player') or '?')
    db.scanV3[scope]=db.scanV3[scope] or {}; scanCache=db.scanV3[scope]
    db.historyV3[scope]=db.historyV3[scope] or {}; historyCache=db.historyV3[scope]
    print('|cff55ff55SmartAuction:|r /sa opens market. Full scan prices; live purchase verification required.')
  elseif e=='OWNED_AUCTIONS_UPDATED' or e=='AUCTION_HOUSE_AUCTION_CREATED' or e=='AUCTION_HOUSE_AUCTIONS_EXPIRED' or e=='AUCTION_CANCELED' then
    if not db then return end
    if e=='AUCTION_HOUSE_AUCTION_CREATED' then addon.VendorGuard.Observe(db.vendorGuard,arg)
    elseif e=='AUCTION_HOUSE_AUCTIONS_EXPIRED' then addon.VendorGuard.Outcome(db.vendorGuard,arg,'expired')
    elseif e=='AUCTION_CANCELED' then addon.VendorGuard.Outcome(db.vendorGuard,arg,'canceled') end
    observeOwned()
    if mode=='Selling' and panel:IsShown() then renderCrafting() end
  elseif e == 'TRADE_SKILL_SHOW' or e=='TRADE_SKILL_LIST_UPDATE' or e=='TRADE_SKILL_DATA_SOURCE_CHANGED' then
    pcall(loadRecipes)
    if mode=='Crafting' then renderCrafting() end
  elseif e == 'ITEM_DATA_LOAD_RESULT' then
    for _, row in ipairs(rowFrames) do
      if row.itemID == arg then
        local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(arg)
        if not icon and GetItemIcon then icon = GetItemIcon(arg) end
        if icon then row.icon:SetTexture(icon) end
      end
    end
  elseif e == 'AUCTION_HOUSE_SHOW' then
    observeOwned()
    show()
    if firstAHOpen then
      firstAHOpen=false
      if not scanCache.stamp or time()-scanCache.stamp>=900 then defer(function() if atAH() then fullScan(false) end end) end
    end
  elseif e == 'AUCTION_HOUSE_CLOSED' then
    cancelWork()
    if scanState then scanState=nil; scanMessage='Scan interrupted. Refresh to retry.' end
    panel:Hide()
  end
end)

local boundTooltipLines={}
for _,key in ipairs({
  'ITEM_SOULBOUND','ITEM_ACCOUNTBOUND','ITEM_BNETACCOUNTBOUND',
  'ITEM_ACCOUNTBOUND_UNTIL_EQUIP','ITEM_BIND_TO_ACCOUNT','ITEM_BIND_TO_BNETACCOUNT',
  'ITEM_BIND_TO_ACCOUNT_UNTIL_EQUIP','ITEM_WARBOUND','ITEM_WARBOUND_UNTIL_EQUIP','ITEM_BIND_ON_PICKUP','ITEM_BIND_QUEST',
}) do
  local label=_G[key]
  if type(label)=='string' and label~='' then boundTooltipLines[label]=true end
end

local function hoveredItemLocation(tooltip,data)
  if data.guid and C_Item and C_Item.GetItemLocation then
    local ok,location=pcall(C_Item.GetItemLocation,data.guid)
    if ok and location then return location end
  end
  local info=tooltip.GetProcessingTooltipInfo and tooltip:GetProcessingTooltipInfo()
  if info and info.getterName=='GetBagItem' and info.getterArgs and ItemLocation then
    local bag,slot=info.getterArgs[1],info.getterArgs[2]
    if type(bag)=='number' and type(slot)=='number' then
      return ItemLocation:CreateFromBagAndSlot(bag,slot)
    end
  end
end

local function auctionableTooltip(data, entry, median, location)
  if type(data.lines)~='table' or #data.lines==0 then return false end
  for _,line in ipairs(data.lines) do
    local label=line.leftText
    if issecretvalue and issecretvalue(label) then return false end
    if type(label)=='string' and boundTooltipLines[label] then return false end
  end

  if location then
    if C_Item and C_Item.IsBound then
      local checked,bound=pcall(C_Item.IsBound,location)
      if not checked or bound~=false then return false end
    end
    if AH and AH.IsSellItemValid then
      local checked,valid=pcall(AH.IsSellItemValid,location,false)
      if checked then return valid==true end
    end
  end

  -- Without a live ItemLocation, a realm-local listing is the positive evidence we have.
  return (entry and type(entry.price)=='number' and entry.price>0) or median~=nil
end

if TooltipDataProcessor and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(t, data)
    if t ~= GameTooltip then return end
    t.smartAuctionPricing=nil
    if not data or not data.id then return end
    local entry=scanCache and scanCache.items and scanCache.items[data.id]
    local median=historicalPrice(data.id)
    local location=hoveredItemLocation(t,data)
    if not auctionableTooltip(data,entry,median,location) then return end
    local itemInfo=C_Item and C_Item.GetItemInfo or GetItemInfo
    local vendorPrice=itemInfo and select(11,itemInfo(data.id))
    local count=1
    if IsShiftKeyDown() and location and C_Item and C_Item.GetStackCount then
      local ok,quantity=pcall(C_Item.GetStackCount,location)
      if ok and type(quantity)=='number' and quantity>1 then count=quantity end
    end
    local suffix=count>1 and (' stack ('..count..')') or ' per unit'
    local function price(value,fallback)
      return type(value)=='number' and money(value*count) or fallback
    end
    t.smartAuctionPricing=true
    t:AddLine(' ')
    t:AddLine('|cff55ff55SmartAuction|r', .33,1,.33)
    t:AddLine('Vendor'..suffix..': '..price(vendorPrice,'Unavailable'),.3,1,.3)
    t:AddLine('Auction Price'..suffix..': '..price(entry and entry.price,'Unavailable'),.3,1,.3)
    t:AddLine('Average price: '..price(median,'Not enough history'),.3,1,.3)
  end)
end

local modifierWatcher=CreateFrame('Frame')
modifierWatcher:RegisterEvent('MODIFIER_STATE_CHANGED')
modifierWatcher:SetScript('OnEvent',function(_,_,key)
  if key~='LSHIFT' and key~='RSHIFT' then return end
  if GameTooltip and GameTooltip.smartAuctionPricing and GameTooltip:IsShown() then
    if GameTooltip.RebuildFromTooltipInfo then GameTooltip:RebuildFromTooltipInfo()
    elseif GameTooltip.RefreshData then GameTooltip:RefreshData() end
  end
end)

-- Targeted searches verify the live price before a purchase.
local driver = CreateFrame('Frame')
local function say(msg) print('|cff55ff55SmartAuction:|r '..msg) end
local function safe(fn, ...)
  if type(fn)~='function' then return false end
  return pcall(fn,...)
end
local function sameKey(a,b)
  return a and b and a.itemID==b.itemID and (a.itemLevel or 0)==(b.itemLevel or 0) and (a.itemSuffix or 0)==(b.itemSuffix or 0) and (a.battlePetSpeciesID or 0)==(b.battlePetSpeciesID or 0)
end
local function clearQuote()
  local q=quote; quote=nil
  if q and AH then safe(AH.CancelCommoditiesPurchase) end
  if StaticPopup_Hide then StaticPopup_Hide('SMARTAUCTION_CONFIRM_LIVE') end
end
cancelWork=function()
  queue={}; pending=nil; requestedItem=nil; purchaseIntent=nil; clearQuote(); live={}; browseKeys={}; browsePrices={}
end
local function ready()
  return AH and AH.IsThrottledMessageSystemReady and AH.IsThrottledMessageSystemReady()
end
openItem=function(id,name,price)
  local ah=AuctionHouseFrame
  if not atAH() or not AH then return end
  local ok,err=pcall(function()
    local key=browseKeys[id] or AH.MakeItemKey(id,0,0,0)
    local info=AH.GetItemKeyInfo(key)
    if not info or info.isCommodity==nil then error('Item data unavailable') end
    ah:SelectBrowseResult({itemKey=key,minPrice=price or 0})
    local context=AuctionHouseSearchContext and (info.isCommodity and AuctionHouseSearchContext.BuyCommodities or AuctionHouseSearchContext.BuyItems)
    if context and ah.QueryItem then ah:QueryItem(context,key) else
      local sort=Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price
      AH.SendSearchQuery(key,sort and {{sortOrder=sort,reverseSort=false}} or {},false)
    end
  end)
  if not ok then say('Search unavailable for '..name..': '..tostring(err)) end
end
requestItem=function(id,name,price)
  if not atAH() or quote or scanState then return end
  purchaseIntent=nil; queue={}
  requestedItem={id=id,name=name,price=price}
end
local function nextSearch()
  if pending or quote or requestedItem or #queue==0 or not atAH() or not ready() then return end
  local id=table.remove(queue,1)
  local ok,key=true,browseKeys[id]
  if not key then ok,key=safe(AH.MakeItemKey,id,0,0,0) end
  if not ok or not key then purchaseIntent=nil; say('Cannot create item search.'); refresh(); return end
  pending={id=id,key=key,deadline=GetTime()+12}
  local sort=Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price
  local sorts=sort and {{sortOrder=sort,reverseSort=false}} or {}
  local sent=safe(AH.SendSearchQuery,key,sorts,true)
  if not sent then pending=nil; purchaseIntent=nil; say('Live search unavailable in this client.'); queue={}; refresh() end
end
local function positiveInteger(value)
  return type(value)=='number' and value>0 and value<math.huge and value%1==0
end
local function affordable(unit,quantity,cap,gold)
  return positiveInteger(unit) and positiveInteger(quantity)
    and unit*quantity<=cap and unit*quantity<=gold
end
local function collect(kind)
  local p=pending; if not p then return end
  local full, count, info, arg, more
  if kind=='commodity' then
    full,count,info,arg,more=AH.HasFullCommoditySearchResults,AH.GetNumCommoditySearchResults,AH.GetCommoditySearchResultInfo,p.id,AH.RequestMoreCommoditySearchResults
  else
    full,count,info,arg,more=AH.HasFullItemSearchResults,AH.GetNumItemSearchResults,AH.GetItemSearchResultInfo,p.key,AH.RequestMoreItemSearchResults
  end
  local ok,complete=safe(full,arg)
  if not ok then return end
  if not complete then
    if ready() and (not p.moreAt or GetTime()-p.moreAt>1) then p.moreAt=GetTime(); safe(more,arg) end
    return
  end
  local success,n=safe(count,arg); if not success or type(n)~='number' then return end
  local price,qty,ownAtLow,nextPrice,lowOffers,nextOffers=nil,0,false,nil,0,0
  for i=1,n do
    local got,r=safe(info,arg,i)
    if not got or not r then return end
    local amount=tonumber(r.quantity)
    local unit
    if positiveInteger(amount) then
      if kind=='commodity' then
        if positiveInteger(r.unitPrice) then unit=r.unitPrice end
      elseif positiveInteger(r.buyoutAmount) then
        unit=r.buyoutAmount/amount
      end
    end
    if unit then
      if not price or unit<price then
        nextPrice,nextOffers=price,lowOffers
        price,qty,ownAtLow,lowOffers=unit,0,false,0
      elseif unit>price then
        if not nextPrice or unit<nextPrice then nextPrice,nextOffers=unit,1
        elseif unit==nextPrice then nextOffers=nextOffers+1 end
      end
      if unit==price then
        local own=r.containsOwnerItem or r.containsAccountItem or (tonumber(r.numOwnerItems) or 0)>0 or r.isOwnerItem or r.isAccountItem
        if own then ownAtLow=true end
        qty=qty+amount
        lowOffers=lowOffers+1
      end
    end
  end
  live[p.id]={price=price or 0,qty=qty,commodity=kind=='commodity' and not ownAtLow,stamp=time(),nextPrice=nextPrice,nextOffers=nextOffers}
  pending=nil; refresh()
  if purchaseIntent and purchaseIntent.id==p.id then local intent=purchaseIntent; purchaseIntent=nil; finishBuy(intent) end
end
checkRow=function(row)
  if not atAH() or pending or quote or #queue>0 or not row.itemID then return end
  if not AH or not AH.SendSearchQuery then say('Live search API unavailable.'); return end
  live[row.itemID]=nil
  queue[1]=row.itemID
  refresh(); nextSearch()
end
buyRow=function(row)
  local r=row.deal
  if scanState or showHidden or not r or db.hidden[r.id] or not atAH() or quote or purchaseIntent then return end
  if r.checked and r.checked.commodity==false then requestItem(r.id,r.name,r.low); return end
  requestedItem=nil; queue={r.id}
  purchaseIntent={id=r.id,name=r.name,price=r.checked and r.low or nil,qty=r.checked and r.qty or nil}
  -- A pre-existing search is not a fresh purchase verification.
  if pending and pending.id==r.id then purchaseIntent.waitForNew=true end
  refresh(); nextSearch()
end
finishBuy=function(intent)
  if intent.waitForNew then intent.waitForNew=nil; purchaseIntent=intent; return end
  local r=makeRow(intent.id,true)
  if not recent(r.checked) then say('Live check failed.'); return end
  if not r.checked.commodity then requestItem(r.id,r.name,r.low); return end
  if not intent.price or intent.price~=r.low or intent.qty~=r.qty then say('Price or quantity changed. Purchase cancelled. Refresh market when available.'); refresh(); return end
  if not r.eligible then say('Live price does not meet your deal filters.'); return end
  local total=r.low*r.qty
  if not affordable(r.low,r.qty,db.cap*10000,GetMoney()) or not ready() then say('Purchase exceeds budget or auction house is busy.'); return end
  if not AH.StartCommoditiesPurchase or not AH.ConfirmCommoditiesPurchase or not AH.CancelCommoditiesPurchase or not StaticPopupDialogs then say('Protected purchase API unavailable.'); return end
  quote={id=r.id,name=r.name,qty=r.qty,price=r.low,total=total,deadline=GetTime()+8,confirmed=false}
  local ok=safe(AH.StartCommoditiesPurchase,r.id,r.qty)
  if not ok then clearQuote(); say('Could not request purchase quote.') end
  refresh()
end
if StaticPopupDialogs then
  StaticPopupDialogs.SMARTAUCTION_CONFIRM_LIVE={
    text='Buy %s for %s total?', button1='Buy',button2='Cancel',timeout=7,whileDead=false,hideOnEscape=true,
    OnAccept=function(_,q)
      if not q or quote~=q or not q.confirmed or GetTime()>q.deadline or not atAH() or not ready() or not affordable(q.price,q.qty,db.cap*10000,GetMoney()) then clearQuote(); say('Quote expired or changed. Refresh first.'); return end
      quote=nil; live[q.id]=nil
      local ok=safe(AH.ConfirmCommoditiesPurchase,q.id,q.qty)
      if not ok then safe(AH.CancelCommoditiesPurchase); say('Purchase could not be submitted.') else say('Purchase submitted; check native auction confirmation.') end
      refresh()
    end,
    OnCancel=function() clearQuote(); refresh() end,
  }
end
-- Request a native full-market snapshot.
fullScan=function(manual)
  if not atAH() or not db then return end
  if scanState or pending or quote or purchaseIntent or requestedItem then return end
  scanRequested=true
  if not AH or not AH.ReplicateItems or not AH.GetReplicateItemInfo or not AH.GetNumReplicateItems or not AH.GetReplicateItemLink then scanMessage='Full scan API unavailable.'; refresh(); return end
  local now=time()
  local last=tonumber(db.lastFullScanRequest) or 0
  if now-last<900 then scanMessage='Full scan cooldown: '..math.ceil((900-now+last)/60)..' min remaining. Cached scan kept.'; refresh(); return end
  if not ready() then scanMessage='Auction house busy. Click Refresh again.'; refresh(); return end
  scanState={phase='waiting',deadline=GetTime()+45}
  db.lastFullScanRequest=now
  scanMessage='Requesting full market scan...'; refresh()
  local ok=safe(AH.ReplicateItems)
  if not ok then scanState=nil; scanMessage='Full scan request failed; cached prices kept.'; refresh() end
end
local function processScan()
  local st=scanState
  if not st then return end
  if st.phase=='waiting' then
    if GetTime()>st.deadline then scanState=nil; scanMessage='Scan timed out (server cooldown possible). Cached prices kept.'; refresh() end
    return
  end
  -- Limit both elapsed time and row count per scan tick.
  local deadline=debugprofilestop and debugprofilestop()+2
  for j=1,600 do
    if st.i>=st.n or (deadline and j>1 and debugprofilestop()>=deadline) then break end
    local ok,name,texture,qty,quality,usable,level,levelType,minBid,minInc,buyout,bid,high,bidder,owner,ownerFull,sale,itemID,hasInfo=safe(AH.GetReplicateItemInfo,st.i)
    local linkOK,link=safe(AH.GetReplicateItemLink,st.i)
    st.i=st.i+1
    if ok and type(itemID)=='number' and itemID>0 and type(qty)=='number' and qty>0 and type(buyout)=='number' and buyout>0 then
      local suffix=type(link)=='string' and link:match('item:%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:([^:|]*)')
      -- Do not mix random enchantment variants with base-item history.
      if (suffix and (suffix=='' or tonumber(suffix)==0)) or (type(link)=='string' and not suffix and link:match('item:%d+|')) then
        local unit=buyout/qty
        local r=st.items[itemID]
        if not r then
          r={price=unit,qty=0,name=name or ('Item '..itemID),lots={},supply=0}
          st.items[itemID]=r
        end
        local lotKey=qty..':'..buyout
        local lot=r.lots[lotKey]
        if lot then lot.count=lot.count+1
        else r.lots[lotKey]={size=qty,buyout=buyout,count=1} end
        r.supply=r.supply+qty
        if unit<r.price then r.nextPrice=r.price; r.price=unit; r.qty=0
        elseif unit>r.price and (not r.nextPrice or unit<r.nextPrice) then r.nextPrice=unit end
        if unit==r.price then r.qty=r.qty+qty end
      else st.skipped=st.skipped+1 end
    end
  end
  scanMessage='Scanning auctions: '..st.i..' / '..st.n; status:SetText(scanMessage)
  if st.i>=st.n then
    if not next(st.items) then scanState=nil; scanMessage='No usable auction rows; previous scan kept.'; refresh(); return end
    scanCache.items=st.items; scanCache.stamp=time(); live={}
    local day=math.floor(time()/86400)
    local supplies=scanCache.dailySupply or {}
    scanCache.dailySupply=supplies
    for id,r in pairs(st.items) do
      local lots={}
      for _,lot in pairs(r.lots) do lots[#lots+1]=lot end
      table.sort(lots,function(a,b)
        local left,right=a.buyout*b.size,b.buyout*a.size
        if left==right then return a.size<b.size end
        return left<right
      end)
      r.lots=lots
      local h=historyCache[id] or {}; historyCache[id]=h
      h[day]=math.min(h[day] or r.price,r.price)
      local supply=supplies[id] or {}
      supplies[id]=supply
      supply[day]=r.supply
    end
    for id,h in pairs(historyCache) do for d in pairs(h) do if d<day-4 then h[d]=nil end end; if not next(h) then historyCache[id]=nil end end
    for id,days in pairs(supplies) do
      for d in pairs(days) do if d<day-4 then days[d]=nil end end
      if not next(days) then supplies[id]=nil end
    end
    scanState=nil; scanMessage=st.skipped>0 and (st.skipped..' variant or unresolved listings excluded.') or nil; offset=0; refresh(true)
  end
end
for _,event in ipairs({'REPLICATE_ITEM_LIST_UPDATE','COMMODITY_SEARCH_RESULTS_UPDATED','COMMODITY_SEARCH_RESULTS_RECEIVED','COMMODITY_SEARCH_RESULTS_ADDED','ITEM_SEARCH_RESULTS_UPDATED','ITEM_SEARCH_RESULTS_ADDED','COMMODITY_PRICE_UPDATED','COMMODITY_PRICE_UNAVAILABLE','COMMODITY_PRICE_UNAVAILABLE_SELF_FOUND','COMMODITY_PURCHASE_FAILED','COMMODITY_PURCHASE_SUCCEEDED'}) do
  safe(driver.RegisterEvent,driver,event)
end
driver:SetScript('OnEvent',function(_,event,a,b)
  if event=='REPLICATE_ITEM_LIST_UPDATE' then
    if not scanState or scanState.phase~='waiting' then return end
    local ok,n=safe(AH.GetNumReplicateItems)
    if not ok or type(n)~='number' or n<=0 then scanState=nil; scanMessage='Empty scan; previous prices kept.'; refresh(); return end
    scanState.phase='processing'; scanState.n=n; scanState.i=0; scanState.items={}; scanState.skipped=0
  elseif event=='COMMODITY_PRICE_UPDATED' and quote then
    local q=quote
    if a~=q.price or b~=q.total or GetTime()>q.deadline then clearQuote(); live[q.id]=nil; say('Price or quantity changed. Purchase cancelled.'); refresh(); return end
    if not q.confirmed then q.confirmed=true; StaticPopup_Show('SMARTAUCTION_CONFIRM_LIVE',q.qty..' x '..q.name,money(q.total),q) end
  elseif (event=='COMMODITY_PRICE_UNAVAILABLE' or event=='COMMODITY_PRICE_UNAVAILABLE_SELF_FOUND') and quote then clearQuote(); say('Price unavailable.'); refresh()
  elseif event=='COMMODITY_PURCHASE_FAILED' or event=='COMMODITY_PURCHASE_SUCCEEDED' then clearQuote(); refresh()
  elseif pending and event:find('^COMMODITY_SEARCH') and a==pending.id then pending.kind='commodity'; collect('commodity')
  elseif pending and event:find('^ITEM_SEARCH') and sameKey(a,pending.key) then pending.kind='item'; collect('item') end
end)
local elapsed=0
driver:SetScript('OnUpdate',function(_,dt)
  if scanState and atAH() then processScan(); return end
  elapsed=elapsed+dt; if elapsed<.25 then return end; elapsed=0
  if not atAH() then if pending or quote or #queue>0 then cancelWork() end; return end
  if quote and GetTime()>quote.deadline then clearQuote(); refresh() end
  if pending then
    if GetTime()>pending.deadline then say('Live check timed out.'); pending=nil; purchaseIntent=nil; refresh()
    elseif pending.kind then collect(pending.kind) end
  end
  if requestedItem and not pending and not quote and ready() then local target=requestedItem; requestedItem=nil; openItem(target.id,target.name,target.price) end
  if not pending and not quote and #queue>0 then nextSearch() end
  if pending or #queue>0 then status:SetText('Checking live prices... '..(#queue+(pending and 1 or 0))..' remaining') end
end)
