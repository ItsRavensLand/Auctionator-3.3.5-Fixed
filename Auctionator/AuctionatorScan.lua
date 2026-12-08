local addonName, addonTable = ...; 
local zc = addonTable.zc;

KM_NULL_STATE	= 0;
KM_PREQUERY		= 1;
KM_INQUERY		= 2;
KM_POSTQUERY	= 3;
KM_ANALYZING	= 4;
KM_SETTINGSORT	= 5;

local AUCTION_CLASS_WEAPON = 1;
local AUCTION_CLASS_ARMOR  = 2;

local gAllScans = {};

local BIGNUM = 999999999999;

local ATR_SORTBY_NAME_ASC = 0;
local ATR_SORTBY_NAME_DES = 1;
local ATR_SORTBY_PRICE_ASC = 2;
local ATR_SORTBY_PRICE_DES = 3;

-----------------------------------------

AtrScan = {};
AtrScan.__index = AtrScan;

-----------------------------------------

AtrSearch = {};
AtrSearch.__index = AtrSearch;

-----------------------------------------

function Atr_NewSearch (itemName, exact, rescanThreshold, callback)

	local srch = {};
	setmetatable (srch, AtrSearch);
	srch:Init (itemName, exact, rescanThreshold, callback);

	return srch;
end

-----------------------------------------

function AtrSearch:Init (searchText, exact, rescanThreshold, callback)

	if (searchText == nil) then
		searchText = "";
	end

	self.origSearchText = searchText;
	
	if (not exact) then
		if (zc.StringStartsWith (searchText, "\"") and zc.StringEndsWith (searchText, "\"")) then
			searchText = string.sub (searchText, 2, searchText:len()-1);
			exact = true;
		end
	end		

	self.searchText			= searchText;
	self.exact				= exact;
	self.processing_state	= KM_NULL_STATE
	self.current_page		= -1
	self.items				= {};
	self.query				= Atr_NewQuery();
	self.sortedScans		= nil;
	self.sortHow			= ATR_SORTBY_PRICE_ASC;
	self.callback			= callback;
	
	if (exact) then	

		if (rescanThreshold and rescanThreshold > 0) then
			local scan = Atr_FindScan (searchText);
			if (scan and (time() - scan.whenScanned) <= rescanThreshold) then
				self.items[searchText] = scan;
			end
		end
		
		if (not self.items[searchText]) then		
			self.items[searchText] = Atr_FindScanAndInit (searchText);
		end
		
	end
	
end

-----------------------------------------

function Atr_FindScanAndInit (itemName)

	return Atr_FindScan (itemName, true);
end

-----------------------------------------

function Atr_FindScan (itemName, init)

	if (itemName == nil or itemName == "") then
		itemName = "nil";
	end

	local itemNameLC = string.lower (itemName);

	if (gAllScans[itemNameLC] == nil) then

		local scn = {};
		setmetatable (scn, AtrScan);
		scn:Init (itemName);

		gAllScans[itemNameLC] = scn;
	elseif (init) then
		gAllScans[itemNameLC]:Init (itemName);
	end
	
	return gAllScans[itemNameLC];
end

-----------------------------------------

function Atr_ClearScanCache ()

--	zc.msg_red ("Clearing Scan Cache");

	for a,v in pairs (gAllScans) do
		if (a ~= "nil") then
			gAllScans[a] = nil;
		end
	end

end

-----------------------------------------

function AtrScan:Init (itemName)
	self.itemName			= itemName;
	self.itemLink			= nil;
	self.texture            = nil;
	self.scanData			= {};
	self.sortedData			= {};
	self.whenScanned		= 0;
	self.lowprices			= {BIGNUM, BIGNUM, BIGNUM};
	self.absoluteBest		= nil;
	self.itemClass			= 0;
	self.itemSubclass		= 0;
	self.yourBestPrice		= nil;
	self.yourWorstPrice		= nil;
	self.numYourSingletons	= 0;
	self.itemTextColor 		= { 1.0, 1.0, 1.0 };
	self.searchText			= nil;
	
	self:UpdateItemLink (Atr_GetItemLink (itemName));
end

-----------------------------------------

function AtrScan:UpdateItemLink (itemLink)

	self.itemLink = itemLink;
	
	if (itemLink) then
	
		Atr_AddToItemLinkCache (self.itemName, itemLink);

		local _, _, quality, _, _, sType, sSubType = GetItemInfo(itemLink);

		self.itemQuality	= quality;
		self.itemClass		= Atr_ItemType2AuctionClass (sType);
		self.itemSubclass	= Atr_SubType2AuctionSubclass (self.itemClass, sSubType);	

		self.itemTextColor = { 1.0, 1.0, 1.0 };

		if (quality == 0)	then	self.itemTextColor = { 0.6, 0.6, 0.6 };	end
		if (quality == 2)	then	self.itemTextColor = { 0.2, 1.0, 0.0 };	end
		if (quality == 3)	then	self.itemTextColor = { 0.0, 0.5, 1.0 };	end
		if (quality == 4)	then	self.itemTextColor = { 0.7, 0.3, 1.0 };	end
	end

end


-----------------------------------------

function AtrSearch:NumScans()

	if (self.sortedScans) then
		return #self.sortedScans;
	end

	local count = 0;
	for name,scn in pairs (self.items) do
		count = count + 1;
	end

	return count;
end

-----------------------------------------

function AtrSearch:NumSortedScans()

	if (self.sortedScans) then
		return #self.sortedScans;
	end

	return 0;
end

-----------------------------------------

function AtrSearch:GetFirstScan()

	if (self.sortedScans) then
		return self.sortedScans[1];
	end

	for name,scn in pairs (self.items) do
		return scn;
	end
	
	return nil;

end


-----------------------------------------

function AtrSearch:Start ()

    if (self.searchText == "") then
        return;
    end
	
	if (Atr_IsCompoundSearch (self.searchText)) then
			
		local _, itemClass = Atr_ParseCompoundSearch (self.searchText);
	
		if (itemClass == 0) then
			Atr_Error_Display (ZT("The first part of this compound\n\nsearch is not a valid category."));
			return;
		end

		self.sortHow = ATR_SORTBY_PRICE_DES;

	end
	
	self.processing_state = KM_SETTINGSORT;
    -- mark when this search started so callers can enforce a hard timeout
    self.started_when = (gAtr_ptime or 0);
	
	SortAuctionClearSort ("list");

	BrowseName:SetText (self.searchText);		-- not necessary but nice when user switches to Browse tab

    self.current_page		= 0;
    self.processing_state	= KM_PREQUERY;
    -- entering PREQUERY so a watchdog can measure stall time per stage
    self.prequery_when     = (gAtr_ptime or 0);

    self:Continue();
    
end

-----------------------------------------

function AtrSearch:Abort ()

	if (self.processing_state == KM_NULL_STATE) then
		return;
	end

	self.processing_state = KM_NULL_STATE;
	self:Init();
end

-----------------------------------------

function AtrSearch:CheckForDuplicatePage ()

	local isDup = self.query:CheckForDuplicatePage(self.current_page);

	if (isDup) then
--		zc.msg_red ("DUPLICATE PAGE FOUND: ", "  current_page: ", self.current_page, "  numDupPages: ", self.query.numDupPages);

		self.current_page	= self.current_page - 1;   -- requery the page
		
		self.processing_state = KM_PREQUERY;
        -- entering PREQUERY again after detecting duplicate page
        self.prequery_when   = (gAtr_ptime or 0);
	end
		
	return isDup;
end


-----------------------------------------

function AtrSearch:AnalyzeResultsPage()

	self.processing_state = KM_ANALYZING;

	if (self.query.numDupPages > 10) then 	 -- hopefully this will never happen but need check to avoid looping
		return true;						 -- done
	end


	local numBatchAuctions, totalAuctions = GetNumAuctionItems("list");

	if (self.current_page == 1 and totalAuctions > 3000) then -- give Blizz servers a break
		Atr_Error_Display (ZT("Too many results\n\nPlease narrow your search"));
		return true;  -- done
	end

	if (totalAuctions >= 50) then
		Atr_SetMessage (string.format (ZT("Scanning auctions: page %d"), self.current_page));
	end

	-- analyze

	local numNilOwners = 0;

	if (numBatchAuctions > 0) then

		local x;

		for x = 1, numBatchAuctions do

			local name, texture, count, quality, canUse, level, minBid, minIncrement, buyoutPrice, bidAmount, highBidder, owner = GetAuctionItemInfo("list", x);

			if (owner == nil) then
				numNilOwners = numNilOwners + 1;
			end
			
			local exactMatch = zc.StringSame (name, self.searchText);

			if (exactMatch or not self.exact) then

				if (self.items[name] == nil) then
					self.items[name] = Atr_FindScanAndInit (name);
                    self.items[name].texture = texture
				end
                if self.items[name].texture and texture ~= self.items[name].texture then
                    name = name .. " "
                    if (self.items[name] == nil) then
                        self.items[name] = Atr_FindScanAndInit (name);
                        self.items[name].texture = texture
                    end
                end
                
				local curpage = (tonumber(self.current_page)-1);

				local scn = self.items[name];

				scn:AddScanItem (name, count, buyoutPrice, owner, 1, curpage);
				
				if (scn.itemLink == nil or self.itemClass == nil) then
					scn:UpdateItemLink (GetAuctionItemLink("list", x));
				end

				if (self.callback) then
					self.callback (x, numBatchAuctions, count, buyoutPrice, owner);
				end
				
			end
		end
	end
	
	local done = (numBatchAuctions < 50);

	if (not done) then
        self.processing_state = KM_PREQUERY;
        -- entering PREQUERY to request next page
        self.prequery_when   = (gAtr_ptime or 0);
    end
	
	return done;
end

-----------------------------------------

function AtrScan:AddScanItem (name, stackSize, buyoutPrice, owner, numAuctions, curpage)

	local sd = {};
	local i;

	if (numAuctions == nil) then
		numAuctions = 1;
	end

	for i = 1, numAuctions do
		sd["stackSize"]		= stackSize;
		sd["buyoutPrice"]	= buyoutPrice;
		sd["owner"]			= owner;
		sd["pagenum"]		= curpage;

		tinsert (self.scanData, sd);
		
		if (buyoutPrice) then
			local itemPrice = math.floor (buyoutPrice / stackSize);

			Atr_AddToLowPrices (self.lowprices, itemPrice);
		end
	end

end


-----------------------------------------

function AtrScan:AddSDXToScan (price, owner, volume)	-- helper function for AddExternalDataToScan

	local sd = {};

	if (price and price > 0) then
		sd["stackSize"]		= 1;
		sd["buyoutPrice"]	= price;
		sd["owner"]			= owner;

		if (volume) then
			sd["volume"] = volume;
		end

		tinsert (self.scanData, sd);
	end
	
end

-----------------------------------------

function AtrScan:AddExternalDataToScan ()

	if (self.itemLink == nil) then
		return;
	end

	-- Wowecon

	if (Wowecon and Wowecon.API) then
	
		local priceG, volG = Wowecon.API.GetAuctionPrice_ByLink (self.itemLink, Wowecon.API.GLOBAL_PRICE)
		local priceS, volS = Wowecon.API.GetAuctionPrice_ByLink (self.itemLink, Wowecon.API.SERVER_PRICE)

		self:AddSDXToScan (priceG, "__wowEconG", volG);
		self:AddSDXToScan (priceS, "__wowEconS", volS);
		
	end
	
	-- GoingPrice Wowhead
	
	local id = zc.ItemIDfromLink (self.itemLink);
	
	id = tonumber(id);

	if (GoingPrice_Wowhead_Data and GoingPrice_Wowhead_Data[id] and GoingPrice_Wowhead_SV._index) then
		local index = GoingPrice_Wowhead_SV._index["Buyout price"];

		if (index ~= nil) then
			local price = GoingPrice_Wowhead_Data[id][index];
		
			self:AddSDXToScan (price, "__wowHead");
		end
	end

	-- GoingPrice Allakhazam
	
	if (GoingPrice_Allakhazam_Data and GoingPrice_Allakhazam_Data[id] and GoingPrice_Allakhazam_SV._index) then
		local index = GoingPrice_Allakhazam_SV._index["Median"];

		if (index ~= nil) then
			local price = GoingPrice_Allakhazam_Data[id][index];
		
			self:AddSDXToScan (price, "__allakhazam");
		end
	end

	-- most recent historical price
	
	local price = Atr_Process_Historydata();
	if (price ~= nil) then
		self:AddSDXToScan (price, "__atrLast");
	end

end

-----------------------------------------

function AtrScan:SubtractScanItem (name, stackSize, buyoutPrice)

	local sd;
	local i;

	for i,sd in ipairs (self.scanData) do
		
		if (sd.stackSize == stackSize and sd.buyoutPrice == buyoutPrice) then
			
			tremove (self.scanData, i);
			return;
		end
	end

end

-----------------------------------------

function Atr_IsCompoundSearch (searchString)
	
	return zc.StringContains (searchString, ">") or zc.StringContains (searchString, "/");
end

-----------------------------------------

function Atr_ParseCompoundSearch (searchString)

	local delim = "/";

	if (zc.StringContains (searchString, ">")) then
		delim = ">";
	end

	local tbl	= { strsplit (delim, searchString) };
	
	local queryString	= "";
	local itemClass		= 0;
	local itemSubclass	= 0;
	local minLevel		= nil;
	local maxLevel		= nil;
	local prevWasItemClass;
	local n;
	
	for n = 1,#tbl do
		local s = tbl[n];

		local handled = false;

		if (not handled and tonumber(s)) then
			if (minLevel == nil) then
				minLevel = tonumber(s);
			elseif (maxLevel == nil) then
				maxLevel = tonumber(s);
			end
			
			handled = true;
			prevWasItemClass = false;
		end
		
		if (not handled and prevWasItemClass and itemSubclass == 0) then
			itemSubclass = Atr_SubType2AuctionSubclass (itemClass, s);
			if (itemSubclass > 0) then
				handled = true;
				prevWasItemClass = false;
			end
		end
		
		if (not handled and itemClass == 0) then

			itemClass = Atr_ItemType2AuctionClass (s);

			if (itemClass > 0) then
				prevWasItemClass = true;
				handled = true;
			end
		end
		
		if (not handled) then
			queryString = s;
			handled = true;
		end
	end	

	return queryString, itemClass, itemSubclass, minLevel, maxLevel;
end

-----------------------------------------

function AtrSearch:Continue()

	if (CanSendAuctionQuery()) then

		self.processing_state = KM_INQUERY;

		local queryString = self.searchText;

--	zc.md (queryString.."  page:"..self.current_page);
		
		local itemClass		= 0;
		local itemSubclass	= 0;
		local minLevel		= nil;
		local maxLevel		= nil;
		
		if (self.exact) then
			local scn = self:GetFirstScan();
			itemClass		= scn.itemClass;
			itemSubclass	= scn.itemSubclass;
		end

		if (Atr_IsCompoundSearch(queryString)) then
		
			queryString, itemClass, itemSubclass, minLevel, maxLevel = Atr_ParseCompoundSearch (queryString);
		
		end

		queryString = zc.UTF8_Truncate (queryString,63);	-- attempting to reduce number of disconnects

		QueryAuctionItems (queryString, minLevel, maxLevel, nil, itemClass, itemSubclass, self.current_page, nil, nil);

		self.query_sent_when	= gAtr_ptime;
		self.processing_state	= KM_POSTQUERY;
		self.current_page		= self.current_page + 1;
	end

end

-----------------------------------------

local gSortScansBy;

-----------------------------------------

local function Atr_SortScans (x, y)

	if (gSortScansBy == ATR_SORTBY_NAME_ASC) then		return string.lower (x.itemName) < string.lower (y.itemName);	end
	if (gSortScansBy == ATR_SORTBY_NAME_DES) then		return string.lower (x.itemName) > string.lower (y.itemName);	end

	local xprice = 0;
	local yprice = 0;
	
	if (x.absoluteBest) then	xprice = zc.round(x.absoluteBest.buyoutPrice/x.absoluteBest.stackSize);		end;
	if (y.absoluteBest) then	yprice = zc.round(y.absoluteBest.buyoutPrice/y.absoluteBest.stackSize);		end;
	
	if (gSortScansBy == ATR_SORTBY_PRICE_ASC) then		return xprice < yprice;		end
	if (gSortScansBy == ATR_SORTBY_PRICE_DES) then		return xprice > yprice;		end

end

-----------------------------------------

function AtrSearch:Finish()

	local finishTime = time();
	
	self.processing_state	= KM_NULL_STATE;
	self.current_page		= -1;
	self.query_sent_when	= nil;
	
	self.sortedScans = nil;
	
	local wasExactSearch = (self:NumScans() == 1);		-- search returned only 1 item
	
	local x = 1;
	self.sortedScans = {};
	
	for name,scn in pairs (self.items) do
	
		self.sortedScans[x] = scn;
		x = x + 1;
		
		scn.whenScanned		= finishTime;
		scn.searchText		= self.searchText;

		scn:CondenseAndSort ();

		-- update the fullscan DB
		
		local newprice = Atr_CalcNewDBprice (scn.itemName, scn.lowprices);
		
		if (newprice > 0) then
			if (scn.itemQuality + 1 >= AUCTIONATOR_SCAN_MINLEVEL) then
				gAtr_ScanDB[scn.itemName] = newprice;
			end
		end
	end
	
	Atr_ClearBrowseListings();
	
	gSortScansBy = self.sortHow;
	table.sort (self.sortedScans, Atr_SortScans);
	
end

-----------------------------------------

function AtrSearch:ClickPriceCol()

	if (self.sortHow == ATR_SORTBY_PRICE_ASC) then
		self.sortHow = ATR_SORTBY_PRICE_DES;
	else
		self.sortHow = ATR_SORTBY_PRICE_ASC;
	end

	gSortScansBy = self.sortHow;
	table.sort (self.sortedScans, Atr_SortScans);

end

-----------------------------------------

function AtrSearch:ClickNameCol()

	if (self.sortHow == ATR_SORTBY_NAME_ASC) then
		self.sortHow = ATR_SORTBY_NAME_DES;
	else
		self.sortHow = ATR_SORTBY_NAME_ASC;
	end

	gSortScansBy = self.sortHow;
	table.sort (self.sortedScans, Atr_SortScans);
end

-----------------------------------------

function AtrSearch:UpdateArrows()

	Atr_Col1_Heading_ButtonArrow:Hide();
	Atr_Col3_Heading_ButtonArrow:Hide();
	
	if (self.sortHow == ATR_SORTBY_PRICE_ASC) then
		Atr_Col1_Heading_ButtonArrow:Show();
		Atr_Col1_Heading_ButtonArrow:SetTexCoord(0, 0.5625, 0, 1.0);
	elseif (self.sortHow == ATR_SORTBY_PRICE_DES) then
		Atr_Col1_Heading_ButtonArrow:Show();
		Atr_Col1_Heading_ButtonArrow:SetTexCoord(0, 0.5625, 1.0, 0);
	elseif (self.sortHow == ATR_SORTBY_NAME_ASC) then
		Atr_Col3_Heading_ButtonArrow:Show();
		Atr_Col3_Heading_ButtonArrow:SetTexCoord(0, 0.5625, 0, 1.0);
	elseif (self.sortHow == ATR_SORTBY_NAME_DES) then
		Atr_Col3_Heading_ButtonArrow:Show();
		Atr_Col3_Heading_ButtonArrow:SetTexCoord(0, 0.5625, 1.0, 0);
	end
end

-----------------------------------------

function Atr_ClearBrowseListings()
	
	local start = time();

	while (time() - start < 5) do
	
		if (CanSendAuctionQuery()) then
			QueryAuctionItems("xyzzy", 43, 43, 0, 7, 0);
			break;
		end
	end

end

-----------------------------------------

function Atr_SortAuctionData (x, y)

	return x.itemPrice < y.itemPrice;

end

-----------------------------------------

function AtrScan:CondenseAndSort ()

	----- Condense the scan data into a table that has only a single entry per stacksize/price combo

	self.sortedData	= {};

	local i,sd;
	local conddata = {};

	for i,sd in ipairs (self.scanData) do

		local ownerCode = "x";
		local dataType  = "n";		-- normal
		
		if (sd.owner == UnitName("player")) then
			ownerCode = "y";
--		elseif (Atr_IsMyToon (sd.owner)) then
--			ownerCode = sd.owner;
		elseif (sd.owner == "__wowEconG") then
			dataType = "eg";
		elseif (sd.owner == "__wowEconS") then
			dataType = "es";
		elseif (sd.owner == "__wowHead") then
			dataType = "h";
		elseif (sd.owner == "__allakhazam") then
			dataType = "k";
		elseif (sd.owner == "__atrLast") then
			dataType = "a";
		end

		local key = "_"..sd.stackSize.."_"..sd.buyoutPrice.."_"..ownerCode..dataType;

		if (conddata[key]) then
			conddata[key].count		= conddata[key].count + 1;
			conddata[key].minpage 	= zc.Min (conddata[key].minpage, sd.pagenum);
			conddata[key].maxpage 	= zc.Max (conddata[key].maxpage, sd.pagenum);
		else
			local data = {};

			data.stackSize 		= sd.stackSize;
			data.buyoutPrice	= sd.buyoutPrice;
			data.itemPrice		= sd.buyoutPrice / sd.stackSize;
			data.minpage		= sd.pagenum;
			data.maxpage		= sd.pagenum;
			data.count			= 1;
			data.type			= dataType;
			data.yours			= (ownerCode == "y");
			
			if (ownerCode ~= "x" and ownerCode ~= "y") then
				data.altname = ownerCode;
			end
			
			if (sd.volume) then
				data.volume = sd.volume;
			end
			
			conddata[key] = data;
		end

	end

	----- create a table of these entries

	local n = 1;

	local i, v;

	for i,v in pairs (conddata) do
		self.sortedData[n] = v;
		n = n + 1;
	end

	-- sort the table by itemPrice

	table.sort (self.sortedData, Atr_SortAuctionData);

	-- analyze and store some info about the data

	self:AnalyzeSortData ();

end

-----------------------------------------

function AtrScan:AnalyzeSortData ()

	self.absoluteBest			= nil;
	self.bestPrices				= {};		-- a table with one entry per stacksize that is the cheapest auction for that particular stacksize
	self.numMatches				= 0;
	self.numMatchesWithBuyout	= 0;
	self.hasStack				= false;
	self.yourBestPrice			= nil;
	self.yourWorstPrice			= nil;
	self.numYourSingletons		= 0;

	local j, sd;

	----- find the best price per stacksize and overall -----

	for j,sd in ipairs(self.sortedData) do

		if (sd.type == "n") then

			self.numMatches = self.numMatches + 1;

			if (sd.itemPrice > 0) then

				self.numMatchesWithBuyout = self.numMatchesWithBuyout + 1;

				if (self.bestPrices[sd.stackSize] == nil or self.bestPrices[sd.stackSize].itemPrice >= sd.itemPrice) then
					self.bestPrices[sd.stackSize] = sd;
				end

				if (self.absoluteBest == nil or self.absoluteBest.itemPrice > sd.itemPrice) then
					self.absoluteBest = sd;
				end
				
				if (sd.yours) then
					if (self.yourBestPrice == nil or self.yourBestPrice > sd.itemPrice) then
						self.yourBestPrice = sd.itemPrice;
					end
					
					if (self.yourWorstPrice == nil or self.yourWorstPrice < sd.itemPrice) then
						self.yourWorstPrice = sd.itemPrice;
					end
					
					if (sd.stackSize == 1) then
						self.numYourSingletons = self.numYourSingletons + sd.count;
					end
				end
			end

			if (sd.stackSize > 1) then
				self.hasStack = true;
			end
		end
	end
end

-----------------------------------------

function AtrScan:FindInSortedData (stackSize, buyoutPrice)
	local j = 1;
	for j = 1,#self.sortedData do
		sd = self.sortedData[j];
		if (sd.stackSize == stackSize and sd.buyoutPrice == buyoutPrice and sd.yours) then
			return j;
		end
	end
	
	return 0;
end


-----------------------------------------

function AtrScan:FindMatchByStackSize (stackSize)

	local index = nil;

	local basedata = self.absoluteBest;

	if (self.bestPrices[stackSize]) then
		basedata = self.bestPrices[stackSize];
	end

	local numrows = #self.sortedData;

	local n;

	for n = 1,numrows do

		local data = self.sortedData[n];

		if (basedata and data.itemPrice == basedata.itemPrice and data.stackSize == basedata.stackSize and data.yours == basedata.yours) then
			index = n;
			break;
		end
	end

	return index;
	
end

-----------------------------------------

function AtrScan:FindMatchByYours ()

	local index = nil;

	local j;
	for j = 1,#self.sortedData do
		sd = self.sortedData[j];
		if (sd.yours) then
			index = j;
			break;
		end
	end

	return index;

end

-----------------------------------------

function AtrScan:FindCheapest ()

	local index = nil;

	local j;
	for j = 1,#self.sortedData do
		sd = self.sortedData[j];
		if (sd.itemPrice > 0) then
			index = j;
			break;
		end
	end

	return index;

end


-----------------------------------------

function AtrScan:GetNumAvailable ()

	local num = 0;

	local j, data;
	for j = 1,#self.sortedData do

		data = self.sortedData[j];
		num = num + (data.count * data.stackSize);
	end
	
	return num;
end

-----------------------------------------

function AtrScan:IsNil ()

	if (self.itemName == nil or self.itemName == "" or self.itemName == "nil") then
		return true;
	end
	
	return false;
end

-----------------------------------------

ATR_FS_NULL			= 0;
ATR_FS_STARTED		= 1;
ATR_FS_ANALYZING	= 2;
ATR_FS_CLEANING_UP	= 3;

ATR_FSS_NULL		= 0;

gAtr_FullScanState		= ATR_FS_NULL;
gAtr_FullScanSubState	= ATR_FSS_NULL;

local gAtr_FullScanIsSlowScan;

local gAtr_SlowScanClass = nil;
local gAtr_SlowScanSubClass = nil;

local gAtr_FullScanStart;
local gAtr_FullScanDur;
-- Track timeout state and reason for stopping early
gAtr_FullScanTimedOut = false;
gAtr_FullScanStopReason = nil;

-----------------------------------------

function Atr_GetDBsize()

	local n = 0;
	local a,v;

	for a,v in pairs (gAtr_ScanDB) do
		n = n + 1;
	end
	
	return n;
end


-----------------------------------------

local gNumAdded, gNumUpdated;

-----------------------------------------
-- Targeted 2-Item Scanner implementation
-----------------------------------------

gAtr_TargetScan = {
	active           = false,
	queue            = {},
	currentIndex     = 0,
	waitingToSend    = false,
	waitingForUpdate = false,
	throttleTimer    = 0,
	timeout          = 0,
	results          = {},
};

function Atr_Trim(str)
	if (not str or type(str) ~= "string") then return ""; end
	return (str:gsub("^%s*(.-)%s*$", "%1"));
end

if (zc and not zc.Trim) then
	zc.Trim = Atr_Trim;
end

function Atr_ExtractItemName(text)
	if (not text) then return ""; end
	text = Atr_Trim(text);
	local name = text:match("%[(.-)%]");
	if (name and name ~= "") then
		return Atr_Trim(name);
	end
	return text;
end

function Atr_FormatMoneyOrNone(copper)
	if (not copper or copper <= 0) then
		return "|cff888888None|r";
	end
	return zc.priceToMoneyString(copper);
end

function Atr_PrintPriceComparison(item1, item2, res1, res2)
	local headerColor = "|cff00ff00";
	local item1Color  = "|cff00ffff";
	local item2Color  = "|cffffaa00";
	local subColor    = "|cffffff99";
	local grayColor   = "|cffaaaaaa";

	DEFAULT_CHAT_FRAME:AddMessage(headerColor .. "==================================================");
	DEFAULT_CHAT_FRAME:AddMessage(headerColor .. "[Auctionator] Targeted 2-Item Price Comparison:|r");
	DEFAULT_CHAT_FRAME:AddMessage(headerColor .. "--------------------------------------------------");

	-- Item 1
	DEFAULT_CHAT_FRAME:AddMessage(item1Color .. "[1] " .. (item1 or "Unknown") .. "|r");
	if (res1 and res1.totalAuctions and res1.totalAuctions > 0) then
		local buyoutStr = Atr_FormatMoneyOrNone(res1.lowestBuyout);
		local bidStr    = Atr_FormatMoneyOrNone(res1.lowestBid);
		DEFAULT_CHAT_FRAME:AddMessage(string.format("  " .. subColor .. "Lowest Buyout:|r %s (ea) | Stack of %d: %s", buyoutStr, res1.lowestBuyoutStack or 1, Atr_FormatMoneyOrNone(res1.lowestBuyoutTotal)));
		DEFAULT_CHAT_FRAME:AddMessage(string.format("  " .. subColor .. "Seller:|r %s | " .. subColor .. "Available (page 0):|r %d items (%d auctions)", res1.lowestBuyoutSeller or "Unknown", res1.totalQuantity or 0, res1.totalAuctions or 0));
		DEFAULT_CHAT_FRAME:AddMessage(string.format("  " .. subColor .. "Lowest Bid:|r %s (ea) | Seller: %s", bidStr, res1.lowestBidSeller or "Unknown"));
	else
		DEFAULT_CHAT_FRAME:AddMessage("  " .. grayColor .. "No active auctions found on page 0.|r");
	end

	DEFAULT_CHAT_FRAME:AddMessage(headerColor .. "--------------------------------------------------");

	-- Item 2
	DEFAULT_CHAT_FRAME:AddMessage(item2Color .. "[2] " .. (item2 or "Unknown") .. "|r");
	if (res2 and res2.totalAuctions and res2.totalAuctions > 0) then
		local buyoutStr = Atr_FormatMoneyOrNone(res2.lowestBuyout);
		local bidStr    = Atr_FormatMoneyOrNone(res2.lowestBid);
		DEFAULT_CHAT_FRAME:AddMessage(string.format("  " .. subColor .. "Lowest Buyout:|r %s (ea) | Stack of %d: %s", buyoutStr, res2.lowestBuyoutStack or 1, Atr_FormatMoneyOrNone(res2.lowestBuyoutTotal)));
		DEFAULT_CHAT_FRAME:AddMessage(string.format("  " .. subColor .. "Seller:|r %s | " .. subColor .. "Available (page 0):|r %d items (%d auctions)", res2.lowestBuyoutSeller or "Unknown", res2.totalQuantity or 0, res2.totalAuctions or 0));
		DEFAULT_CHAT_FRAME:AddMessage(string.format("  " .. subColor .. "Lowest Bid:|r %s (ea) | Seller: %s", bidStr, res2.lowestBidSeller or "Unknown"));
	else
		DEFAULT_CHAT_FRAME:AddMessage("  " .. grayColor .. "No active auctions found on page 0.|r");
	end

	-- Direct comparison summary if both have buyout
	if (res1 and res2 and res1.lowestBuyout and res2.lowestBuyout and res1.lowestBuyout > 0 and res2.lowestBuyout > 0) then
		DEFAULT_CHAT_FRAME:AddMessage(headerColor .. "--------------------------------------------------");
		DEFAULT_CHAT_FRAME:AddMessage(subColor .. "Comparison Summary:|r");
		local diff = math.abs(res1.lowestBuyout - res2.lowestBuyout);
		local diffStr = zc.priceToMoneyString(diff);
		if (res1.lowestBuyout < res2.lowestBuyout) then
			local ratio = (res2.lowestBuyout / res1.lowestBuyout);
			DEFAULT_CHAT_FRAME:AddMessage(string.format("  • " .. item1Color .. "%s|r is cheaper by %s (ea)", item1, diffStr));
			DEFAULT_CHAT_FRAME:AddMessage(string.format("  • Ratio: 1x " .. item2Color .. "%s|r = %.2fx " .. item1Color .. "%s|r", item2, ratio, item1));
		elseif (res2.lowestBuyout < res1.lowestBuyout) then
			local ratio = (res1.lowestBuyout / res2.lowestBuyout);
			DEFAULT_CHAT_FRAME:AddMessage(string.format("  • " .. item2Color .. "%s|r is cheaper by %s (ea)", item2, diffStr));
			DEFAULT_CHAT_FRAME:AddMessage(string.format("  • Ratio: 1x " .. item1Color .. "%s|r = %.2fx " .. item2Color .. "%s|r", item1, ratio, item2));
		else
			DEFAULT_CHAT_FRAME:AddMessage("  • Both items have identical lowest buyout (" .. Atr_FormatMoneyOrNone(res1.lowestBuyout) .. ")");
		end
	end

	DEFAULT_CHAT_FRAME:AddMessage(headerColor .. "==================================================");
end

function Atr_PrintSavedPriceComparison()
	if (not AUCTIONATOR_PRICE_COMPARISON_TARGETS or #AUCTIONATOR_PRICE_COMPARISON_TARGETS < 2) then
		zc.msg_atr("No targeted scan comparison data saved yet.");
		zc.msg_atr("Run a scan first using: /atr scanitem <Item1>;<Item2>");
		return;
	end
	local item1 = AUCTIONATOR_PRICE_COMPARISON_TARGETS[1];
	local item2 = AUCTIONATOR_PRICE_COMPARISON_TARGETS[2];
	local res1  = AUCTIONATOR_PRICE_COMPARISON and AUCTIONATOR_PRICE_COMPARISON[item1];
	local res2  = AUCTIONATOR_PRICE_COMPARISON and AUCTIONATOR_PRICE_COMPARISON[item2];
	Atr_PrintPriceComparison(item1, item2, res1, res2);
end

local function Atr_TargetedScan_SendQuery(index)
	if (not gAtr_TargetScan or not gAtr_TargetScan.active) then return; end
	if (index > #gAtr_TargetScan.queue) then
		Atr_TargetedScan_Complete();
		return;
	end

	gAtr_TargetScan.currentIndex = index;
	local itemName = gAtr_TargetScan.queue[index];

	local canQuery = CanSendAuctionQuery();
	if (not canQuery) then
		gAtr_TargetScan.waitingToSend = true;
		gAtr_TargetScan.throttleTimer = 0.2;
		if (Atr_FullScanStatus and Atr_FullScanFrame:IsShown()) then
			Atr_FullScanStatus:SetText(string.format("Waiting for query cooldown (%s)...", itemName));
		end
		return;
	end

	gAtr_TargetScan.waitingToSend = false;
	gAtr_TargetScan.waitingForUpdate = true;
	gAtr_TargetScan.timeout = time() + 8;

	if (Atr_FullScanStatus and Atr_FullScanFrame:IsShown()) then
		Atr_FullScanStatus:SetText(string.format("Scanning [%d/2]: %s...", index, itemName));
	end

	SortAuctionClearSort("list");
	QueryAuctionItems(itemName, 0, 0, 0, 0, 0, 0, 0, 0, false);
end

function Atr_StartTargetedScan(item1, item2)
	if (not AuctionFrame or not AuctionFrame:IsShown()) then
		zc.msg_atr("Auction House must be open to perform a targeted scan.");
		return;
	end

	item1 = Atr_ExtractItemName(item1);
	item2 = Atr_ExtractItemName(item2);

	if (not item1 or item1 == "" or not item2 or item2 == "") then
		zc.msg_atr("Targeted scanner requires two valid item names.");
		zc.msg_atr("Usage: /atr scanitem <Item1>;<Item2>");
		return;
	end

	if (AUCTIONATOR_PRICE_COMPARISON == nil) then
		AUCTIONATOR_PRICE_COMPARISON = {};
	end
	if (AUCTIONATOR_PRICE_COMPARISON_TARGETS == nil) then
		AUCTIONATOR_PRICE_COMPARISON_TARGETS = {};
	end

	AUCTIONATOR_PRICE_COMPARISON_TARGETS[1] = item1;
	AUCTIONATOR_PRICE_COMPARISON_TARGETS[2] = item2;

	if (Atr_TargetScan_Item1) then Atr_TargetScan_Item1:SetText(item1); end
	if (Atr_TargetScan_Item2) then Atr_TargetScan_Item2:SetText(item2); end

	gAtr_TargetScan.active           = true;
	gAtr_TargetScan.queue            = { item1, item2 };
	gAtr_TargetScan.currentIndex     = 1;
	gAtr_TargetScan.waitingToSend    = false;
	gAtr_TargetScan.waitingForUpdate = false;
	gAtr_TargetScan.throttleTimer    = 0;
	gAtr_TargetScan.results          = {};

	if (Atr_FullScanStartButton and Atr_FullScanFrame:IsShown()) then
		Atr_FullScanStartButton:Disable();
	end

	zc.msg_atr(string.format("Starting targeted scan: '|cff00ffff%s|r' vs '|cffffaa00%s|r'...", item1, item2));

	Atr_TargetedScan_SendQuery(1);
end

function Atr_TargetedScan_OnAuctionUpdate()
	if (not gAtr_TargetScan or not gAtr_TargetScan.active) then
		return false;
	end

	if (not gAtr_TargetScan.waitingForUpdate) then
		return false;
	end

	local index = gAtr_TargetScan.currentIndex;
	local targetItem = gAtr_TargetScan.queue[index];
	if (not targetItem) then
		return false;
	end

	gAtr_TargetScan.waitingForUpdate = false;

	local batchCount, totalCount = GetNumAuctionItems("list");
	batchCount = batchCount or 0;

	local lowestBuyoutPerItem = 0;
	local lowestBuyoutStack = 0;
	local lowestBuyoutTotal = 0;
	local lowestBuyoutSeller = nil;

	local lowestBidPerItem = 0;
	local lowestBidStack = 0;
	local lowestBidTotal = 0;
	local lowestBidSeller = nil;

	local totalAuctions = 0;
	local totalQuantity = 0;

	local targetLower = targetItem:lower();

	for i = 1, batchCount do
		local name, texture, count, quality, canUse, level, minBid, minIncrement, buyoutPrice, bidAmount, highBidder, owner = GetAuctionItemInfo("list", i);
		if (name and name:lower() == targetLower) then
			count = (count and count > 0) and count or 1;
			totalAuctions = totalAuctions + 1;
			totalQuantity = totalQuantity + count;

			if (buyoutPrice and buyoutPrice > 0) then
				local perItemBuyout = math.floor(buyoutPrice / count);
				if (lowestBuyoutPerItem == 0 or perItemBuyout < lowestBuyoutPerItem) then
					lowestBuyoutPerItem = perItemBuyout;
					lowestBuyoutStack = count;
					lowestBuyoutTotal = buyoutPrice;
					lowestBuyoutSeller = (owner and owner ~= "") and owner or "Unknown";
				end
			end

			if (minBid and minBid > 0) then
				local perItemBid = math.floor(minBid / count);
				if (lowestBidPerItem == 0 or perItemBid < lowestBidPerItem) then
					lowestBidPerItem = perItemBid;
					lowestBidStack = count;
					lowestBidTotal = minBid;
					lowestBidSeller = (owner and owner ~= "") and owner or "Unknown";
				end
			end
		end
	end

	local resultData = {
		itemName           = targetItem,
		scanTime           = time(),
		lowestBuyout       = lowestBuyoutPerItem,
		lowestBuyoutStack  = lowestBuyoutStack,
		lowestBuyoutTotal  = lowestBuyoutTotal,
		lowestBuyoutSeller = lowestBuyoutSeller or "N/A",
		lowestBid          = lowestBidPerItem,
		lowestBidStack     = lowestBidStack,
		lowestBidTotal     = lowestBidTotal,
		lowestBidSeller    = lowestBidSeller or "N/A",
		totalAuctions      = totalAuctions,
		totalQuantity      = totalQuantity,
	};

	if (AUCTIONATOR_PRICE_COMPARISON == nil) then
		AUCTIONATOR_PRICE_COMPARISON = {};
	end
	AUCTIONATOR_PRICE_COMPARISON[targetItem] = resultData;
	gAtr_TargetScan.results[index] = resultData;

	local nextIndex = index + 1;
	if (nextIndex <= #gAtr_TargetScan.queue) then
		gAtr_TargetScan.currentIndex = nextIndex;
		gAtr_TargetScan.waitingToSend = true;
		gAtr_TargetScan.throttleTimer = 1.0;
	else
		Atr_TargetedScan_Complete();
	end

	return true;
end

function Atr_TargetedScan_OnUpdate(elapsed)
	if (not gAtr_TargetScan or not gAtr_TargetScan.active) then
		return;
	end

	if (gAtr_TargetScan.waitingForUpdate and gAtr_TargetScan.timeout and time() > gAtr_TargetScan.timeout) then
		local index = gAtr_TargetScan.currentIndex;
		local targetItem = gAtr_TargetScan.queue[index];
		zc.msg_atr(string.format("Query timed out for '%s'. Proceeding...", targetItem or ""));
		gAtr_TargetScan.waitingForUpdate = false;

		local resultData = {
			itemName           = targetItem or "Unknown",
			scanTime           = time(),
			lowestBuyout       = 0,
			lowestBuyoutStack  = 0,
			lowestBuyoutTotal  = 0,
			lowestBuyoutSeller = "Timed Out",
			lowestBid          = 0,
			lowestBidStack     = 0,
			lowestBidTotal     = 0,
			lowestBidSeller    = "Timed Out",
			totalAuctions      = 0,
			totalQuantity      = 0,
			timedOut           = true,
		};
		if (AUCTIONATOR_PRICE_COMPARISON == nil) then AUCTIONATOR_PRICE_COMPARISON = {}; end
		AUCTIONATOR_PRICE_COMPARISON[targetItem] = resultData;
		gAtr_TargetScan.results[index] = resultData;

		local nextIndex = index + 1;
		if (nextIndex <= #gAtr_TargetScan.queue) then
			gAtr_TargetScan.currentIndex = nextIndex;
			gAtr_TargetScan.waitingToSend = true;
			gAtr_TargetScan.throttleTimer = 0.5;
		else
			Atr_TargetedScan_Complete();
		end
		return;
	end

	if (gAtr_TargetScan.waitingToSend) then
		if (gAtr_TargetScan.throttleTimer and gAtr_TargetScan.throttleTimer > 0) then
			gAtr_TargetScan.throttleTimer = gAtr_TargetScan.throttleTimer - elapsed;
			return;
		end

		local canQuery = CanSendAuctionQuery();
		if (canQuery) then
			Atr_TargetedScan_SendQuery(gAtr_TargetScan.currentIndex);
		end
	end
end

function Atr_TargetedScan_Complete()
	if (not gAtr_TargetScan or not gAtr_TargetScan.active) then
		return;
	end

	gAtr_TargetScan.active = false;
	gAtr_TargetScan.waitingToSend = false;
	gAtr_TargetScan.waitingForUpdate = false;

	local item1 = gAtr_TargetScan.queue[1];
	local item2 = gAtr_TargetScan.queue[2];
	local res1  = gAtr_TargetScan.results[1];
	local res2  = gAtr_TargetScan.results[2];

	if (Atr_FullScanFrame) then
		Atr_FullScanFrame:Show();
	end
	Atr_UpdateTargetScanDisplay(item1, item2, res1, res2);

	if (Atr_FullScanStatus and Atr_FullScanFrame:IsShown()) then
		Atr_FullScanStatus:SetText("|cff00ff00Scan complete! Results displayed below.|r");
		if (Atr_FullScanStartButton) then Atr_FullScanStartButton:Enable(); end
		if (Atr_FullScanDone) then Atr_FullScanDone:Enable(); end
	end

	PlaySound("AuctionWindowClose");
end

--------------------------------------------------------------------------------
-- Sell Tab Live Single-Item Page-0 Scanner & Pricing Verification
--------------------------------------------------------------------------------

gAtr_SellLiveScan = {
	active = false,
	itemName = nil,
	itemLink = nil,
	waitingToSend = false,
	waitingForUpdate = false,
	timeout = 0,
};

local gAtr_SellWarning_Text = nil;
local gAtr_SellControls_Warn = nil;

function Atr_EnsureSellWarningUI()
	if (gAtr_SellWarning_Text) then gAtr_SellWarning_Text:Hide(); end
	if (gAtr_SellControls_Warn) then gAtr_SellControls_Warn:Hide(); end
end

function Atr_SetSellWarning(msg, colorType)
	Atr_EnsureSellWarningUI();

	if (not Atr_Recommend_Basis_Text) then return; end

	if (not msg or msg == "") then
		return;
	end

	local r, g, b = 1.0, 0.25, 0.25; -- RED default
	if (colorType == "YELLOW") then
		r, g, b = 1.0, 0.82, 0.0;
	elseif (colorType == "GREEN") then
		r, g, b = 0.2, 1.0, 0.2;
	end

	Atr_Recommend_Basis_Text:SetTextColor(r, g, b);
	Atr_Recommend_Basis_Text:SetText(msg);
	Atr_Recommend_Basis_Text:Show();
end

function Atr_SellLiveScan_SendQuery()
	if (not gAtr_SellLiveScan.active or not gAtr_SellLiveScan.waitingToSend) then return; end

	if (CanSendAuctionQuery()) then
		local queryName = zc.UTF8_Truncate(gAtr_SellLiveScan.itemName, 63);
		QueryAuctionItems(queryName, nil, nil, 0, 0, 0, 0, 0, 0, false);
		gAtr_SellLiveScan.waitingToSend = false;
		gAtr_SellLiveScan.waitingForUpdate = true;
		gAtr_SellLiveScan.timeout = time() + 8;
	end
end

function Atr_StartSellLiveQuery(itemName, itemLink)
	if (not itemName or itemName == "") then return; end

	gAtr_SellLiveScan.active = true;
	gAtr_SellLiveScan.itemName = itemName;
	gAtr_SellLiveScan.itemLink = itemLink;
	gAtr_SellLiveScan.waitingToSend = true;
	gAtr_SellLiveScan.waitingForUpdate = false;
	gAtr_SellLiveScan.timeout = time() + 8;

	-- Fall back temporarily to historical price while scanning, displaying yellow scanning notice
	Atr_ApplyHistoricalFallbackPrice(itemName, itemLink);
	Atr_SetSellWarning("Scanning live page 0... (Using Historical until verified)", "YELLOW");

	if (CanSendAuctionQuery()) then
		Atr_SellLiveScan_SendQuery();
	end
end

function Atr_SellLiveScan_OnUpdate(elapsed)
	if (not gAtr_SellLiveScan or not gAtr_SellLiveScan.active) then
		return;
	end

	if (not AuctionFrame or not AuctionFrame:IsShown()) then
		gAtr_SellLiveScan.active = false;
		gAtr_SellLiveScan.waitingToSend = false;
		gAtr_SellLiveScan.waitingForUpdate = false;
		return;
	end

	if (gAtr_SellLiveScan.waitingToSend) then
		if (CanSendAuctionQuery()) then
			Atr_SellLiveScan_SendQuery();
		elseif (time() > gAtr_SellLiveScan.timeout) then
			gAtr_SellLiveScan.active = false;
			gAtr_SellLiveScan.waitingToSend = false;
			Atr_ApplyHistoricalFallbackPrice(gAtr_SellLiveScan.itemName, gAtr_SellLiveScan.itemLink);
			Atr_SetSellWarning("Warning: Live query timed out (using historical price)", "RED");
		end
		return;
	end

	if (gAtr_SellLiveScan.waitingForUpdate and time() > gAtr_SellLiveScan.timeout) then
		gAtr_SellLiveScan.active = false;
		gAtr_SellLiveScan.waitingForUpdate = false;
		Atr_ApplyHistoricalFallbackPrice(gAtr_SellLiveScan.itemName, gAtr_SellLiveScan.itemLink);
		Atr_SetSellWarning("Warning: Live query timed out (using historical price)", "RED");
	end
end

function Atr_SellLiveScan_OnAuctionUpdate()
	if (not gAtr_SellLiveScan or not gAtr_SellLiveScan.active or not gAtr_SellLiveScan.waitingForUpdate) then
		return false;
	end

	gAtr_SellLiveScan.waitingForUpdate = false;
	gAtr_SellLiveScan.active = false;

	local batchCount = GetNumAuctionItems("list") or 0;
	local targetItem = gAtr_SellLiveScan.itemName;
	local targetLower = targetItem:lower();

	local lowestBuyout = 0;
	local lowestBuyoutStack = 1;
	local lowestBuyoutSeller = nil;
	local lowestBid = 0;
	local lowestBidSeller = nil;
	local totalAuctions = 0;
	local totalQuantity = 0;
	local matchingAuctions = {};

	for i = 1, batchCount do
		local name, texture, count, quality, canUse, level, minBid, minIncrement, buyoutPrice, bidAmount, highBidder, owner = GetAuctionItemInfo("list", i);
		if (name and name:lower() == targetLower) then
			count = (count and count > 0) and count or 1;
			totalAuctions = totalAuctions + 1;
			totalQuantity = totalQuantity + count;

			if (buyoutPrice and buyoutPrice > 0) then
				local perItem = math.floor(buyoutPrice / count);
				if (lowestBuyout == 0 or perItem < lowestBuyout) then
					lowestBuyout = perItem;
					lowestBuyoutStack = count;
					lowestBuyoutSeller = owner or "Unknown";
				end
			end

			if (minBid and minBid > 0) then
				local perItemBid = math.floor(minBid / count);
				if (lowestBid == 0 or perItemBid < lowestBid) then
					lowestBid = perItemBid;
					lowestBidSeller = owner or "Unknown";
				end
			end

			tinsert(matchingAuctions, {
				name = name,
				count = count,
				buyoutPrice = buyoutPrice,
				minBid = minBid,
				owner = owner or "",
			});
		end
	end

	if (AUCTIONATOR_PRICE_COMPARISON == nil) then
		AUCTIONATOR_PRICE_COMPARISON = {};
	end
	AUCTIONATOR_PRICE_COMPARISON[targetItem] = {
		itemName           = targetItem,
		scanTime           = time(),
		lowestBuyout       = lowestBuyout,
		lowestBuyoutStack  = lowestBuyoutStack,
		lowestBuyoutSeller = lowestBuyoutSeller or "N/A",
		lowestBid          = lowestBid,
		lowestBidSeller    = lowestBidSeller or "N/A",
		totalAuctions      = totalAuctions,
		totalQuantity      = totalQuantity,
	};

	local curName, curCount, curLink = Atr_GetSellItemInfo();
	if (curName and curName:lower() == targetLower) then
		if (Atr_ApplyLiveLowestBuyoutPrice) then
			Atr_ApplyLiveLowestBuyoutPrice(curName, curLink, curCount, lowestBuyout, matchingAuctions);
		end
	end

	return true;
end

function Atr_HandleScanItemCommand(rest)
	if (not rest or rest == "") then
		if (AUCTIONATOR_PRICE_COMPARISON_TARGETS and #AUCTIONATOR_PRICE_COMPARISON_TARGETS >= 2) then
			Atr_StartTargetedScan(AUCTIONATOR_PRICE_COMPARISON_TARGETS[1], AUCTIONATOR_PRICE_COMPARISON_TARGETS[2]);
		else
			zc.msg_atr("Usage: /atr scanitem <Item1>;<Item2>");
			zc.msg_atr("Example: /atr scanitem Frostweave Cloth;Infinite Dust");
			if (Atr_ShowFullScanFrame) then Atr_ShowFullScanFrame(); end
		end
		return;
	end

	local item1, item2 = rest:match("^(.-);(.*)$");
	if (item1 and item2) then
		item1 = Atr_ExtractItemName(item1);
		item2 = Atr_ExtractItemName(item2);
		if (item1 ~= "" and item2 ~= "") then
			Atr_StartTargetedScan(item1, item2);
			return;
		end
	end

	zc.msg_atr("Invalid format. Please separate the two item names with a semicolon (;).");
	zc.msg_atr("Example: /atr scanitem Frostweave Cloth;Infinite Dust");
end

function Atr_UpdateTargetScanDisplay(item1, item2, res1, res2)
	Atr_EnsureTargetScanUI();

	if ((not item1 or item1 == "") and AUCTIONATOR_PRICE_COMPARISON_TARGETS) then
		item1 = AUCTIONATOR_PRICE_COMPARISON_TARGETS[1];
		item2 = AUCTIONATOR_PRICE_COMPARISON_TARGETS[2];
	end

	if (not res1 and item1 and AUCTIONATOR_PRICE_COMPARISON) then
		res1 = AUCTIONATOR_PRICE_COMPARISON[item1];
	end
	if (not res2 and item2 and AUCTIONATOR_PRICE_COMPARISON) then
		res2 = AUCTIONATOR_PRICE_COMPARISON[item2];
	end

	-- Card 1 Display
	if (item1 and item1 ~= "") then
		if (Atr_TS_Item1_Title) then Atr_TS_Item1_Title:SetText("|cff00ffff[1] " .. item1 .. "|r"); end
		if (res1 and res1.totalAuctions and res1.totalAuctions > 0) then
			local buyoutStr = Atr_FormatMoneyOrNone(res1.lowestBuyout);
			local stackStr  = (res1.lowestBuyoutStack and res1.lowestBuyoutStack > 1)
				and string.format("   |cffaaaaaa(Stack of %d: %s)|r", res1.lowestBuyoutStack, Atr_FormatMoneyOrNone(res1.lowestBuyoutTotal))
				or "";
			if (Atr_TS_Item1_Buyout) then Atr_TS_Item1_Buyout:SetText("|cffffff99Lowest Buyout:|r " .. buyoutStr .. stackStr); end

			local bidStr = Atr_FormatMoneyOrNone(res1.lowestBid);
			if (Atr_TS_Item1_Bid) then Atr_TS_Item1_Bid:SetText("|cffffff99Lowest Bid:|r " .. bidStr .. "   |cffaaaaaa[Seller: " .. (res1.lowestBidSeller or "Unknown") .. "]|r"); end

			if (Atr_TS_Item1_Info) then
				Atr_TS_Item1_Info:SetText(string.format("|cffffff99Seller:|r %s   |   |cffffff99Available:|r %d items (%d auctions on page 0)",
					res1.lowestBuyoutSeller or "Unknown", res1.totalQuantity or 0, res1.totalAuctions or 0));
			end
		elseif (res1 and res1.timedOut) then
			if (Atr_TS_Item1_Buyout) then Atr_TS_Item1_Buyout:SetText("|cffff5555Query timed out (>8s) on server.|r"); end
			if (Atr_TS_Item1_Bid) then Atr_TS_Item1_Bid:SetText(""); end
			if (Atr_TS_Item1_Info) then Atr_TS_Item1_Info:SetText(""); end
		else
			if (Atr_TS_Item1_Buyout) then Atr_TS_Item1_Buyout:SetText("|cff888888No active auctions found on page 0.|r"); end
			if (Atr_TS_Item1_Bid) then Atr_TS_Item1_Bid:SetText(""); end
			if (Atr_TS_Item1_Info) then Atr_TS_Item1_Info:SetText(""); end
		end
	else
		if (Atr_TS_Item1_Title) then Atr_TS_Item1_Title:SetText("|cff888888[1] (Enter Item 1 above)|r"); end
		if (Atr_TS_Item1_Buyout) then Atr_TS_Item1_Buyout:SetText(""); end
		if (Atr_TS_Item1_Bid) then Atr_TS_Item1_Bid:SetText(""); end
		if (Atr_TS_Item1_Info) then Atr_TS_Item1_Info:SetText(""); end
	end

	-- Card 2 Display
	if (item2 and item2 ~= "") then
		if (Atr_TS_Item2_Title) then Atr_TS_Item2_Title:SetText("|cffffaa00[2] " .. item2 .. "|r"); end
		if (res2 and res2.totalAuctions and res2.totalAuctions > 0) then
			local buyoutStr = Atr_FormatMoneyOrNone(res2.lowestBuyout);
			local stackStr  = (res2.lowestBuyoutStack and res2.lowestBuyoutStack > 1)
				and string.format("   |cffaaaaaa(Stack of %d: %s)|r", res2.lowestBuyoutStack, Atr_FormatMoneyOrNone(res2.lowestBuyoutTotal))
				or "";
			if (Atr_TS_Item2_Buyout) then Atr_TS_Item2_Buyout:SetText("|cffffff99Lowest Buyout:|r " .. buyoutStr .. stackStr); end

			local bidStr = Atr_FormatMoneyOrNone(res2.lowestBid);
			if (Atr_TS_Item2_Bid) then Atr_TS_Item2_Bid:SetText("|cffffff99Lowest Bid:|r " .. bidStr .. "   |cffaaaaaa[Seller: " .. (res2.lowestBidSeller or "Unknown") .. "]|r"); end

			if (Atr_TS_Item2_Info) then
				Atr_TS_Item2_Info:SetText(string.format("|cffffff99Seller:|r %s   |   |cffffff99Available:|r %d items (%d auctions on page 0)",
					res2.lowestBuyoutSeller or "Unknown", res2.totalQuantity or 0, res2.totalAuctions or 0));
			end
		elseif (res2 and res2.timedOut) then
			if (Atr_TS_Item2_Buyout) then Atr_TS_Item2_Buyout:SetText("|cffff5555Query timed out (>8s) on server.|r"); end
			if (Atr_TS_Item2_Bid) then Atr_TS_Item2_Bid:SetText(""); end
			if (Atr_TS_Item2_Info) then Atr_TS_Item2_Info:SetText(""); end
		else
			if (Atr_TS_Item2_Buyout) then Atr_TS_Item2_Buyout:SetText("|cff888888No active auctions found on page 0.|r"); end
			if (Atr_TS_Item2_Bid) then Atr_TS_Item2_Bid:SetText(""); end
			if (Atr_TS_Item2_Info) then Atr_TS_Item2_Info:SetText(""); end
		end
	else
		if (Atr_TS_Item2_Title) then Atr_TS_Item2_Title:SetText("|cff888888[2] (Enter Item 2 above)|r"); end
		if (Atr_TS_Item2_Buyout) then Atr_TS_Item2_Buyout:SetText(""); end
		if (Atr_TS_Item2_Bid) then Atr_TS_Item2_Bid:SetText(""); end
		if (Atr_TS_Item2_Info) then Atr_TS_Item2_Info:SetText(""); end
	end

	-- Summary Card Display
	if (res1 and res2 and res1.lowestBuyout and res2.lowestBuyout and res1.lowestBuyout > 0 and res2.lowestBuyout > 0) then
		local diff = math.abs(res1.lowestBuyout - res2.lowestBuyout);
		local diffStr = zc.priceToMoneyString(diff);
		if (res1.lowestBuyout < res2.lowestBuyout) then
			local ratio = (res2.lowestBuyout / res1.lowestBuyout);
			if (Atr_TS_Sum_Cheaper) then Atr_TS_Sum_Cheaper:SetText(string.format("• Cheaper per item: |cff00ffff%s|r by %s", item1, diffStr)); end
			if (Atr_TS_Sum_Ratio) then Atr_TS_Sum_Ratio:SetText(string.format("• Value Ratio: 1x |cffffaa00%s|r = %.2fx |cff00ffff%s|r", item2, ratio, item1)); end
		elseif (res2.lowestBuyout < res1.lowestBuyout) then
			local ratio = (res1.lowestBuyout / res2.lowestBuyout);
			if (Atr_TS_Sum_Cheaper) then Atr_TS_Sum_Cheaper:SetText(string.format("• Cheaper per item: |cffffaa00%s|r by %s", item2, diffStr)); end
			if (Atr_TS_Sum_Ratio) then Atr_TS_Sum_Ratio:SetText(string.format("• Value Ratio: 1x |cff00ffff%s|r = %.2fx |cffffaa00%s|r", item1, ratio, item2)); end
		else
			if (Atr_TS_Sum_Cheaper) then Atr_TS_Sum_Cheaper:SetText("• Both items have identical lowest buyout (" .. Atr_FormatMoneyOrNone(res1.lowestBuyout) .. ")"); end
			if (Atr_TS_Sum_Ratio) then Atr_TS_Sum_Ratio:SetText("• Value Ratio: 1:1"); end
		end
		local scanTime = res1.scanTime or res2.scanTime or time();
		if (Atr_TS_Sum_Time) then Atr_TS_Sum_Time:SetText("• Last Scanned: " .. date("%A, %b %d at %I:%M:%S %p", scanTime)); end
	else
		if (Atr_TS_Sum_Cheaper) then Atr_TS_Sum_Cheaper:SetText("|cff888888Scan both items with active buyouts to see live comparison.|r"); end
		if (Atr_TS_Sum_Ratio) then Atr_TS_Sum_Ratio:SetText(""); end
		if (Atr_TS_Sum_Time) then Atr_TS_Sum_Time:SetText(""); end
	end
end

function Atr_EnsureTargetScanUI()
	if (Atr_TargetScan_Item1) then
		if (AUCTIONATOR_PRICE_COMPARISON_TARGETS) then
			if (AUCTIONATOR_PRICE_COMPARISON_TARGETS[1] and Atr_TargetScan_Item1:GetText() == "") then
				Atr_TargetScan_Item1:SetText(AUCTIONATOR_PRICE_COMPARISON_TARGETS[1]);
			end
			if (AUCTIONATOR_PRICE_COMPARISON_TARGETS[2] and Atr_TargetScan_Item2 and Atr_TargetScan_Item2:GetText() == "") then
				Atr_TargetScan_Item2:SetText(AUCTIONATOR_PRICE_COMPARISON_TARGETS[2]);
			end
		end
		return;
	end

	if (not Atr_FullScanFrame) then return; end

	Atr_FullScanFrame:SetSize(520, 525);

	if (Atr_FullScanDBsizeLabel) then Atr_FullScanDBsizeLabel:Hide(); end
	if (Atr_FullScanDBsize) then Atr_FullScanDBsize:Hide(); end
	if (Atr_FullScanDBwhenLabel) then Atr_FullScanDBwhenLabel:Hide(); end
	if (Atr_FullScanDBwhen) then Atr_FullScanDBwhen:Hide(); end
	if (Atr_FullScanHTML) then Atr_FullScanHTML:Hide(); end
	if (Atr_FullScanNextLabel) then Atr_FullScanNextLabel:Hide(); end
	if (Atr_FullScanNext) then Atr_FullScanNext:Hide(); end

	if (Atr_FullScanStatus) then
		Atr_FullScanStatus:ClearAllPoints();
		Atr_FullScanStatus:SetPoint("TOPLEFT", Atr_FullScanFrame, "TOPLEFT", 25, -34);
		Atr_FullScanStatus:SetText("Query Status: Ready");
	end

	-- Input 1: Item 1
	local label1 = Atr_FullScanFrame:CreateFontString("Atr_TargetScan_Label1", "ARTWORK", "GameFontNormalSmall");
	label1:SetPoint("TOPLEFT", Atr_FullScanFrame, "TOPLEFT", 25, -56);
	label1:SetText("Target Item 1:");

	local eb1 = CreateFrame("EditBox", "Atr_TargetScan_Item1", Atr_FullScanFrame, "InputBoxTemplate");
	eb1:SetSize(345, 22);
	eb1:SetPoint("TOPLEFT", Atr_FullScanFrame, "TOPLEFT", 28, -74);
	eb1:SetAutoFocus(false);
	eb1:SetScript("OnEnterPressed", function(self)
		local text = Atr_Trim(self:GetText());
		self:SetText(text);
		if (AUCTIONATOR_PRICE_COMPARISON_TARGETS) then AUCTIONATOR_PRICE_COMPARISON_TARGETS[1] = text; end
		if (Atr_TargetScan_Item2) then
			Atr_TargetScan_Item2:SetFocus();
		else
			self:ClearFocus();
		end
	end);
	eb1:SetScript("OnEscapePressed", function(self) self:ClearFocus(); end);
	eb1:SetScript("OnEditFocusLost", function(self)
		local text = Atr_Trim(self:GetText());
		self:SetText(text);
		if (AUCTIONATOR_PRICE_COMPARISON_TARGETS) then AUCTIONATOR_PRICE_COMPARISON_TARGETS[1] = text; end
	end);
	eb1:SetScript("OnTextChanged", function(self)
		local text = self:GetText();
		-- Only strip bracketed name when pasting full item links, allowing normal spaces while typing!
		if (text and text:find("|Hitem:")) then
			local name = text:match("%[(.-)%]");
			if (name and name ~= "") then
				self:SetText(name);
				text = name;
			end
		end
		if (AUCTIONATOR_PRICE_COMPARISON_TARGETS == nil) then
			AUCTIONATOR_PRICE_COMPARISON_TARGETS = {};
		end
		AUCTIONATOR_PRICE_COMPARISON_TARGETS[1] = text;
	end);

	-- Input 2: Item 2
	local label2 = Atr_FullScanFrame:CreateFontString("Atr_TargetScan_Label2", "ARTWORK", "GameFontNormalSmall");
	label2:SetPoint("TOPLEFT", Atr_FullScanFrame, "TOPLEFT", 25, -102);
	label2:SetText("Target Item 2:");

	local eb2 = CreateFrame("EditBox", "Atr_TargetScan_Item2", Atr_FullScanFrame, "InputBoxTemplate");
	eb2:SetSize(345, 22);
	eb2:SetPoint("TOPLEFT", Atr_FullScanFrame, "TOPLEFT", 28, -120);
	eb2:SetAutoFocus(false);
	eb2:SetScript("OnEnterPressed", function(self)
		local text = Atr_Trim(self:GetText());
		self:SetText(text);
		if (AUCTIONATOR_PRICE_COMPARISON_TARGETS) then AUCTIONATOR_PRICE_COMPARISON_TARGETS[2] = text; end
		self:ClearFocus();
		Atr_FullScanStart();
	end);
	eb2:SetScript("OnEscapePressed", function(self) self:ClearFocus(); end);
	eb2:SetScript("OnEditFocusLost", function(self)
		local text = Atr_Trim(self:GetText());
		self:SetText(text);
		if (AUCTIONATOR_PRICE_COMPARISON_TARGETS) then AUCTIONATOR_PRICE_COMPARISON_TARGETS[2] = text; end
	end);
	eb2:SetScript("OnTextChanged", function(self)
		local text = self:GetText();
		if (text and text:find("|Hitem:")) then
			local name = text:match("%[(.-)%]");
			if (name and name ~= "") then
				self:SetText(name);
				text = name;
			end
		end
		if (AUCTIONATOR_PRICE_COMPARISON_TARGETS == nil) then
			AUCTIONATOR_PRICE_COMPARISON_TARGETS = {};
		end
		AUCTIONATOR_PRICE_COMPARISON_TARGETS[2] = text;
	end);

	-- Buttons
	if (Atr_FullScanStartButton) then
		Atr_FullScanStartButton:ClearAllPoints();
		Atr_FullScanStartButton:SetSize(100, 24);
		Atr_FullScanStartButton:SetPoint("TOPLEFT", Atr_FullScanFrame, "TOPLEFT", 390, -73);
		Atr_FullScanStartButton:SetText("Start Scan");
	end

	if (Atr_FullScanDone) then
		Atr_FullScanDone:ClearAllPoints();
		Atr_FullScanDone:SetSize(100, 24);
		Atr_FullScanDone:SetPoint("TOPLEFT", Atr_FullScanFrame, "TOPLEFT", 390, -119);
		Atr_FullScanDone:SetText("Close");
	end

	-- Card 1 (Item 1 Results Display)
	local card1 = CreateFrame("Frame", "Atr_TargetScan_Card1", Atr_FullScanFrame);
	card1:SetSize(475, 110);
	card1:SetPoint("TOPLEFT", Atr_FullScanFrame, "TOPLEFT", 22, -150);
	card1:SetBackdrop({
		bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true, tileSize = 16, edgeSize = 14,
		insets = { left = 3, right = 3, top = 3, bottom = 3 }
	});
	card1:SetBackdropColor(0, 0, 0, 0.75);
	card1:SetBackdropBorderColor(0.2, 0.6, 0.9, 0.8);

	local t1_title = card1:CreateFontString("Atr_TS_Item1_Title", "ARTWORK", "GameFontNormal");
	t1_title:SetPoint("TOPLEFT", card1, "TOPLEFT", 12, -10);
	t1_title:SetText("|cff00ffff[1] Target Item 1|r");

	local t1_buyout = card1:CreateFontString("Atr_TS_Item1_Buyout", "ARTWORK", "GameFontHighlight");
	t1_buyout:SetPoint("TOPLEFT", card1, "TOPLEFT", 12, -34);
	t1_buyout:SetText("|cffffff99Lowest Buyout:|r -");

	local t1_bid = card1:CreateFontString("Atr_TS_Item1_Bid", "ARTWORK", "GameFontHighlight");
	t1_bid:SetPoint("TOPLEFT", card1, "TOPLEFT", 12, -56);
	t1_bid:SetText("|cffffff99Lowest Bid:|r -");

	local t1_info = card1:CreateFontString("Atr_TS_Item1_Info", "ARTWORK", "GameFontHighlightSmall");
	t1_info:SetPoint("TOPLEFT", card1, "TOPLEFT", 12, -78);
	t1_info:SetText("|cffffff99Seller:|r -   |   |cffffff99Available:|r -");

	-- Card 2 (Item 2 Results Display)
	local card2 = CreateFrame("Frame", "Atr_TargetScan_Card2", Atr_FullScanFrame);
	card2:SetSize(475, 110);
	card2:SetPoint("TOPLEFT", Atr_FullScanFrame, "TOPLEFT", 22, -268);
	card2:SetBackdrop({
		bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true, tileSize = 16, edgeSize = 14,
		insets = { left = 3, right = 3, top = 3, bottom = 3 }
	});
	card2:SetBackdropColor(0, 0, 0, 0.75);
	card2:SetBackdropBorderColor(0.9, 0.6, 0.2, 0.8);

	local t2_title = card2:CreateFontString("Atr_TS_Item2_Title", "ARTWORK", "GameFontNormal");
	t2_title:SetPoint("TOPLEFT", card2, "TOPLEFT", 12, -10);
	t2_title:SetText("|cffffaa00[2] Target Item 2|r");

	local t2_buyout = card2:CreateFontString("Atr_TS_Item2_Buyout", "ARTWORK", "GameFontHighlight");
	t2_buyout:SetPoint("TOPLEFT", card2, "TOPLEFT", 12, -34);
	t2_buyout:SetText("|cffffff99Lowest Buyout:|r -");

	local t2_bid = card2:CreateFontString("Atr_TS_Item2_Bid", "ARTWORK", "GameFontHighlight");
	t2_bid:SetPoint("TOPLEFT", card2, "TOPLEFT", 12, -56);
	t2_bid:SetText("|cffffff99Lowest Bid:|r -");

	local t2_info = card2:CreateFontString("Atr_TS_Item2_Info", "ARTWORK", "GameFontHighlightSmall");
	t2_info:SetPoint("TOPLEFT", card2, "TOPLEFT", 12, -78);
	t2_info:SetText("|cffffff99Seller:|r -   |   |cffffff99Available:|r -");

	-- Card 3 (Comparison Summary Display)
	local card3 = CreateFrame("Frame", "Atr_TargetScan_CardSummary", Atr_FullScanFrame);
	card3:SetSize(475, 115);
	card3:SetPoint("TOPLEFT", Atr_FullScanFrame, "TOPLEFT", 22, -386);
	card3:SetBackdrop({
		bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true, tileSize = 16, edgeSize = 14,
		insets = { left = 3, right = 3, top = 3, bottom = 3 }
	});
	card3:SetBackdropColor(0, 0, 0, 0.75);
	card3:SetBackdropBorderColor(0.2, 0.9, 0.4, 0.8);

	local sum_title = card3:CreateFontString("Atr_TS_Sum_Title", "ARTWORK", "GameFontNormal");
	sum_title:SetPoint("TOPLEFT", card3, "TOPLEFT", 12, -10);
	sum_title:SetText("|cff00ff00Price Comparison Summary|r");

	local sum_cheaper = card3:CreateFontString("Atr_TS_Sum_Cheaper", "ARTWORK", "GameFontHighlight");
	sum_cheaper:SetPoint("TOPLEFT", card3, "TOPLEFT", 12, -34);
	sum_cheaper:SetText("|cff888888Scan both items with active buyouts to see live comparison.|r");

	local sum_ratio = card3:CreateFontString("Atr_TS_Sum_Ratio", "ARTWORK", "GameFontHighlight");
	sum_ratio:SetPoint("TOPLEFT", card3, "TOPLEFT", 12, -56);
	sum_ratio:SetText("");

	local sum_time = card3:CreateFontString("Atr_TS_Sum_Time", "ARTWORK", "GameFontDisableSmall");
	sum_time:SetPoint("TOPLEFT", card3, "TOPLEFT", 12, -80);
	sum_time:SetText("");

	if (AUCTIONATOR_PRICE_COMPARISON_TARGETS) then
		if (AUCTIONATOR_PRICE_COMPARISON_TARGETS[1]) then eb1:SetText(AUCTIONATOR_PRICE_COMPARISON_TARGETS[1]); end
		if (AUCTIONATOR_PRICE_COMPARISON_TARGETS[2]) then eb2:SetText(AUCTIONATOR_PRICE_COMPARISON_TARGETS[2]); end
	end

	if (ElvUI) then
		local E = ElvUI[1];
		local S = E and E:GetModule("Skins");
		if (S and S.HandleEditBox) then
			if (not eb1.isSkinned) then S:HandleEditBox(eb1); eb1:SetTextInsets(2, 2, -1, 1); end
			if (not eb2.isSkinned) then S:HandleEditBox(eb2); eb2:SetTextInsets(2, 2, -1, 1); end
		end
		if (card1 and not card1.isSkinned) then card1:StripTextures(); card1:SetTemplate("Default"); card1.isSkinned = true; end
		if (card2 and not card2.isSkinned) then card2:StripTextures(); card2:SetTemplate("Default"); card2.isSkinned = true; end
		if (card3 and not card3.isSkinned) then card3:StripTextures(); card3:SetTemplate("Default"); card3.isSkinned = true; end
	end
end

function Atr_FullScanStart()
	Atr_EnsureTargetScanUI();

	local item1 = Atr_Trim(Atr_TargetScan_Item1 and Atr_TargetScan_Item1:GetText() or "");
	local item2 = Atr_Trim(Atr_TargetScan_Item2 and Atr_TargetScan_Item2:GetText() or "");

	if (item1 == "" or item2 == "") then
		if (AUCTIONATOR_PRICE_COMPARISON_TARGETS and #AUCTIONATOR_PRICE_COMPARISON_TARGETS >= 2) then
			item1 = Atr_Trim(AUCTIONATOR_PRICE_COMPARISON_TARGETS[1] or "");
			item2 = Atr_Trim(AUCTIONATOR_PRICE_COMPARISON_TARGETS[2] or "");
		end
	end

	if (item1 == "" or item2 == "") then
		if (Atr_FullScanStatus) then
			Atr_FullScanStatus:SetText("|cffff5555Enter 2 items to compare first!|r");
		end
		zc.msg_atr("Enter two item names to compare (or run '/atr scanitem <Item1>;<Item2>').");
		return;
	end

	Atr_StartTargetedScan(item1, item2);
end

-----------------------------------------

function Atr_CalcNewDBprice (name, prices)
		
	if (prices[1] ~= BIGNUM) then
		return prices[1];
	end

	return 0;
	
end

-----------------------------------------

function Atr_AddToLowPrices (lowprices, itemPrice)
	
	if (itemPrice > 0) then
		if (itemPrice < lowprices[1]) then
			if (lowprices[1] < lowprices[2]) then
				lowprices[2] = lowprices[1];
			end
			lowprices[1] = itemPrice;
			return true;
		elseif (itemPrice < lowprices[2]) then
			lowprices[2] = itemPrice;
			return true;
		end
	end

	return false;
end




-----------------------------------------

local gScanDetails = {}

-----------------------------------------

function Atr_FullScanMoreDetails ()

	local minutes = math.floor (gAtr_FullScanDur/60);
	local seconds = gAtr_FullScanDur - (minutes * 60);

	zc.msg (" ");
	zc.msg_atr (string.format ("Scan complete (%d:%02d)", minutes, seconds));
	zc.msg_atr (ZT("Auctions scanned")..": |cffffffff", gScanDetails.numBatchAuctions, " |r("..gScanDetails.totalItems, "items)");
	zc.msg_atr ("|cffa335ee   "..ZT("Epic items")..": |r",		gScanDetails.numEachQual[5]);
	zc.msg_atr ("|cff0070dd   "..ZT("Rare items")..": |r",		gScanDetails.numEachQual[4]);
	zc.msg_atr ("|cff1eff00   "..ZT("Uncommon items")..": |r",	gScanDetails.numEachQual[3]);
	zc.msg_atr ("|cffffffff   "..ZT("Common items")..": |r",		gScanDetails.numEachQual[2]);
	zc.msg_atr ("|cff9d9d9d   "..ZT("Poor items")..": |r",		gScanDetails.numEachQual[1]);
	
	
	if (gScanDetails.numRemoved[4] > 0) then		zc.msg_atr (ZT("Rare items").." "..ZT("removed from database")..": |cffffffff",		gScanDetails.numRemoved[4]);		end
	if (gScanDetails.numRemoved[3] > 0) then		zc.msg_atr (ZT("Uncommon items").." "..ZT("removed from database")..": |cffffffff",	gScanDetails.numRemoved[3]);		end
	if (gScanDetails.numRemoved[2] > 0) then		zc.msg_atr (ZT("Common items").." "..ZT("removed from database")..": |cffffffff",	gScanDetails.numRemoved[2]);		end
	if (gScanDetails.numRemoved[1] > 0) then		zc.msg_atr (ZT("Poor items").." "..ZT("removed from database")..": |cffffffff",		gScanDetails.numRemoved[1]);		end
	
	zc.msg_atr (ZT("Items added to database")..": |cffffffff", gScanDetails.gNumAdded);
	zc.msg_atr (ZT("Items updated in database")..": |cffffffff", gScanDetails.gNumUpdated);
	zc.msg_atr (ZT("Items ignored")..": |cffffffff", gScanDetails.totalItems - (gScanDetails.gNumAdded + gScanDetails.gNumUpdated));
	zc.msg (" ");
end

-----------------------------------------

function Atr_FullScanAnalyze()

	gAtr_FullScanState = ATR_FS_ANALYZING;

	Atr_FullScanStatus:SetText (ZT("Processing"));
	
	local numBatchAuctions, totalAuctions = GetNumAuctionItems("list");

	zc.md ("FULL SCAN:"..numBatchAuctions.." out of  "..totalAuctions)

	local lowprices = {};
	local x;
	
	local qualities = {};
	
	if (numBatchAuctions > 0) then

		for x = 1, numBatchAuctions do

			local name, texture, count, quality, canUse, level, minBid, minIncrement, buyoutPrice = GetAuctionItemInfo("list", x);
			
			if (name ~= nil and buyoutPrice ~= nil) then
            
                if gAtr_MeanDB[name] == nil then
                    gAtr_MeanDB[name] = {};
                end
            	
                qualities[name] = quality;
			
				local itemPrice = math.floor (buyoutPrice / count);
			
				if (itemPrice > 0) then
					if (not lowprices[name]) then
						lowprices[name] = {BIGNUM,BIGNUM,BIGNUM};		-- one extra for later
					end
					
					Atr_AddToLowPrices (lowprices[name], itemPrice);
				end
			end

			if (x % 100 == 0) then
				Atr_FullScanStatus:SetText (ZT("Processing").." ("..x..")");
			end
		end
	end

	local numEachQual = {0, 0, 0, 0, 0, 0, 0, 0, 0};
	local totalItems = 0;
	local numRemoved = { 0, 0, 0, 0, 0, 0, 0, 0 };
	
	for name,prices in pairs (lowprices) do
		
		local newprice = Atr_CalcNewDBprice (name, prices);
		
		if (newprice > 0) then
		
			local qx = qualities[name] + 1;
			
			numEachQual[qx]	= numEachQual[qx] + 1;
			totalItems		= totalItems + 1;
			
			if (qx < AUCTIONATOR_SCAN_MINLEVEL and gAtr_ScanDB[name]) then
				numRemoved[qx] = numRemoved[qx] + 1;
				gAtr_ScanDB[name] = nil;
				zc.md ("removed: |cffbbbbbb", name, "   ("..qx..")");
			end
			
			if (qx >= AUCTIONATOR_SCAN_MINLEVEL) then

				if (gAtr_ScanDB[name] == nil) then
					gNumAdded = gNumAdded + 1;
				else
					gNumUpdated = gNumUpdated + 1;
				end

				gAtr_ScanDB[name] = newprice;
                if #gAtr_MeanDB[name] < 15 then
                    table.insert(gAtr_MeanDB[name], newprice)
                else
                    table.remove(gAtr_MeanDB[name], math.random(1, #gAtr_MeanDB[name]))
                    table.insert(gAtr_MeanDB[name], newprice)
                end
			end
		end
	end
    
    for name in pairs(gAtr_MeanDB) do
        table.sort(gAtr_MeanDB[name])
    end

	gScanDetails.numBatchAuctions		= numBatchAuctions;
	gScanDetails.totalItems				= totalItems;
	gScanDetails.numEachQual			= numEachQual;
	gScanDetails.numRemoved				= numRemoved;
	gScanDetails.gNumAdded				= gNumAdded;
	gScanDetails.gNumUpdated			= gNumUpdated;


	if (Atr_PrintBargains and Atr_CheckForBargain and numBatchAuctions > 0) then

		for x = 1, numBatchAuctions do
			Atr_CheckForBargain (x);
		end
		
		Atr_PrintBargains();
	end
	
	gAtr_FullScanState = ATR_FS_CLEANING_UP;

	Atr_FullScanMoreDetails();

	if (gAtr_FullScanTimedOut and gAtr_FullScanStopReason) then
		Atr_FullScanStatus:SetText (gAtr_FullScanStopReason);
	else
		Atr_FullScanStatus:SetText (ZT("Cleaning up"));
	end
	
	Atr_FullScanDone:Enable();
	-- Keep the stop reason visible; only clear status if not timed out
	if (not gAtr_FullScanTimedOut) then
		Atr_FullScanStatus:SetText ("");
	end
	
	Atr_FSR_scanned_count:SetText	(numBatchAuctions);
	Atr_FSR_added_count:SetText		(gNumAdded);
	Atr_FSR_updated_count:SetText	(gNumUpdated);
	Atr_FSR_ignored_count:SetText	(totalItems - (gNumAdded + gNumUpdated));
	
	Atr_FullScanHTML:Hide();
	Atr_FullScanResults:Show();
	
	Atr_FullScanResults:SetBackdropColor (0.3, 0.3, 0.4);
	
	AUCTIONATOR_LAST_SCAN_TIME = time();
	
	Atr_UpdateFullScanFrame ();

	-- Ensure Auctionator Buy search controls are enabled after a full scan completes
	if (Atr_Search_Button) then Atr_Search_Button:Enable(); end
	if (Atr_Adv_Search_Button) then Atr_Adv_Search_Button:Enable(); end

	-- If the Buy pane is active, refresh its UI so the list and buttons reflect current state
	if (Atr_IsModeBuy and Atr_IsModeBuy()) then
		if (Atr_Shop_UpdateUI) then Atr_Shop_UpdateUI(); end
	end

	Atr_ClearBrowseListings();
	
	lowprices = {};
	collectgarbage ("collect");
end

-----------------------------------------

function Atr_ShowFullScanFrame()

	Atr_EnsureTargetScanUI();

	Atr_FullScanFrame:Show();
	Atr_FullScanFrame:SetBackdropColor(0,0,0,100);

	Atr_UpdateFullScanFrame();
	if (Atr_FullScanStatus and not (gAtr_TargetScan and gAtr_TargetScan.active)) then
		Atr_FullScanStatus:SetText("");
	end

end

-----------------------------------------

function Atr_UpdateFullScanFrame()

	Atr_EnsureTargetScanUI();

	local canQuery = CanSendAuctionQuery();

	if (canQuery) then
		if (Atr_FullScanNext) then Atr_FullScanNext:SetText(ZT("Now") .. " (Normal Query)"); end
		if (Atr_FullScanStartButton and not (gAtr_TargetScan and gAtr_TargetScan.active)) then
			Atr_FullScanStartButton:Enable();
		end
	else
		if (Atr_FullScanNext) then Atr_FullScanNext:SetText("Query Cooldown (~1s)"); end
	end
end

-----------------------------------------

function Atr_FullScan_GetDurString()

	local minutes = math.floor (gAtr_FullScanDur/60);
	local seconds = gAtr_FullScanDur - (minutes * 60);

	return string.format ("%d:%02d", minutes, seconds);
end

-----------------------------------------

function Atr_FullScanFrameIdle()

    -- Superseded by Atr_TargetedScan_OnUpdate

end

-- =========================================================================
-- Auctionator FastDB: Ultra-Low-Memory Packed DB + Time-Sliced Coroutine Scan
-- WotLK 3.3.5a (Lua 5.1) - Target: < 10 MB RAM, 0 FPS freeze, O(1) tooltips
-- =========================================================================

local FAST_FRAME_BUDGET_MS = 4.0
local floor = math.floor
local format = string.format
local strmatch = string.match
local tonumber = tonumber

local fastState = {
	mode = "IDLE",       -- "IDLE", "WAIT_GETALL", "PROC_GETALL", "PAGE_SCAN"
	co = nil,
	startTime = 0,
	page = 0,
	totalPages = 0,
	waitingPage = false,
	pageTimeout = 0,
	nextPageTime = 0,
	totalAuctions = 0,
	totalItems = 0,
	batchMin = nil,
	batchPrices = nil,
	batchName = nil,
}

local function FastEnsureDB()
	if (not gAtr_FastDB) then
		Atr_InitScanDB()
	end
	return gAtr_FastDB
end

function Atr_FastDB_Unpack(itemID)
	local db = gAtr_FastDB
	if (not db or not itemID) then return nil end
	local packed = db[itemID]
	if (not packed) then return nil end
	local minP, avgP, seen, ts = strmatch(packed, "^(%d+):(%d+):(%d+):(%d+)$")
	if (not minP) then return nil end
	return tonumber(minP), tonumber(avgP), tonumber(seen), tonumber(ts)
end

local function FastCommitItem(db, itemID, minP, prices, itemName, nowTs)
	if (not minP or minP <= 0) then return end

	-- Outlier-filtered scan average (drops troll listings > 3x min buyout)
	local scanAvg = minP
	if (prices and #prices > 1) then
		local cap = minP * 3
		local sum = 0
		local cnt = 0
		for j = 1, #prices do
			local p = prices[j]
			if (p <= cap) then
				sum = sum + p
				cnt = cnt + 1
			end
		end
		if (cnt > 0) then
			scanAvg = floor((sum / cnt) + 0.5)
		end
	end

	local _, oldAvg, oldSeen = Atr_FastDB_Unpack(itemID)
	local emaAvg
	if (oldAvg and oldAvg > 0) then
		emaAvg = floor((oldAvg * 0.75) + (scanAvg * 0.25) + 0.5)
	else
		emaAvg = scanAvg
	end
	local seen = (oldSeen or 0) + 1

	db[itemID] = format("%d:%d:%d:%d", minP, emaAvg, seen, nowTs)

	if (itemName and gAtr_ScanDB) then
		gAtr_ScanDB[itemName] = minP
	end
end

local function FastUpdateButtonLabel(text)
	if (Atr_FastScanBtn) then
		Atr_FastScanBtn:SetText(text or "Fast Scan")
	end
end

function Atr_FastScan_Stop(reason)
	fastState.mode = "IDLE"
	fastState.co = nil
	fastState.waitingPage = false
	fastState.batchMin = nil
	fastState.batchPrices = nil
	fastState.batchName = nil
	FastUpdateButtonLabel("Fast Scan")
	if (reason) then
		zc.msg_atr("|cff00e5ff[FastDB]|r " .. reason)
	end
end

function Atr_FastScan_PrintStats()
	local db = FastEnsureDB()
	local count = 0
	if (db) then
		for _ in pairs(db) do
			count = count + 1
		end
	end
	UpdateAddOnMemoryUsage()
	local memKB = GetAddOnMemoryUsage("Auctionator") or 0
	zc.msg_atr(format("|cff00e5ff[FastDB]|r Indexed items: |cff00ff00%d|r  |  Auctionator RAM: |cffffff00%.2f MB|r (%.0f KB)", count, memKB / 1024, memKB))
end

local function FastProcessPageImmediate(numBatch, isPassive)
	local db = FastEnsureDB()
	if (not db or numBatch <= 0) then return 0 end

	local bMin = {}
	local bPrices = {}
	local bName = {}

	for i = 1, numBatch do
		local name, _, count, _, _, _, _, _, buyoutPrice = GetAuctionItemInfo("list", i)
		if (name and buyoutPrice and buyoutPrice > 0 and count and count > 0) then
			local link = GetAuctionItemLink("list", i)
			if (link) then
				local idStr = strmatch(link, "item:(%d+)")
				local itemID = idStr and tonumber(idStr)
				if (itemID) then
					local unitPrice = floor(buyoutPrice / count)
					if (unitPrice > 0) then
						local curMin = bMin[itemID]
						if (not curMin or unitPrice < curMin) then
							bMin[itemID] = unitPrice
						end
						local arr = bPrices[itemID]
						if (not arr) then
							bPrices[itemID] = { unitPrice }
						else
							arr[#arr + 1] = unitPrice
						end
						bName[itemID] = name
					end
				end
			end
		end
	end

	local nowTs = time()
	local uniqueCount = 0
	for itemID, minP in pairs(bMin) do
		FastCommitItem(db, itemID, minP, bPrices[itemID], bName[itemID], nowTs)
		uniqueCount = uniqueCount + 1
	end
	return uniqueCount
end

local function FastStartGetAllCoroutine(numBatch)
	fastState.mode = "PROC_GETALL"
	fastState.totalAuctions = numBatch

	fastState.co = coroutine.create(function()
		local db = FastEnsureDB()
		local bMin = {}
		local bPrices = {}
		local bName = {}
		local sliceStart = debugprofilestop()

		for i = 1, numBatch do
			local name, _, count, _, _, _, _, _, buyoutPrice = GetAuctionItemInfo("list", i)
			if (name and buyoutPrice and buyoutPrice > 0 and count and count > 0) then
				local link = GetAuctionItemLink("list", i)
				if (link) then
					local idStr = strmatch(link, "item:(%d+)")
					local itemID = idStr and tonumber(idStr)
					if (itemID) then
						local unitPrice = floor(buyoutPrice / count)
						if (unitPrice > 0) then
							local curMin = bMin[itemID]
							if (not curMin or unitPrice < curMin) then
								bMin[itemID] = unitPrice
							end
							local arr = bPrices[itemID]
							if (not arr) then
								bPrices[itemID] = { unitPrice }
							else
								arr[#arr + 1] = unitPrice
							end
							bName[itemID] = name
						end
					end
				end
			end

			if (i % 200 == 0 and (debugprofilestop() - sliceStart) >= FAST_FRAME_BUDGET_MS) then
				FastUpdateButtonLabel(format("Fast: %d%%", floor((i / numBatch) * 85)))
				coroutine.yield()
				sliceStart = debugprofilestop()
			end
		end

		local nowTs = time()
		local committed = 0
		sliceStart = debugprofilestop()
		for itemID, minP in pairs(bMin) do
			FastCommitItem(db, itemID, minP, bPrices[itemID], bName[itemID], nowTs)
			committed = committed + 1
			if (committed % 200 == 0 and (debugprofilestop() - sliceStart) >= FAST_FRAME_BUDGET_MS) then
				FastUpdateButtonLabel("Fast: 95%")
				coroutine.yield()
				sliceStart = debugprofilestop()
			end
		end

		AUCTIONATOR_LAST_SCAN_TIME = nowTs
		local elapsed = GetTime() - fastState.startTime
		UpdateAddOnMemoryUsage()
		local memMB = (GetAddOnMemoryUsage("Auctionator") or 0) / 1024
		Atr_FastScan_Stop(format("Done! %d auctions -> |cff00ff00%d items|r in %.1fs (RAM: %.2f MB)", numBatch, committed, elapsed, memMB))
	end)
end

function Atr_FastScan_Start(useGetAll)
	if (not AuctionFrame or not AuctionFrame:IsShown()) then
		zc.msg_atr("|cff00e5ff[FastDB]|r Open the Auction House first.")
		return
	end

	if (fastState.mode ~= "IDLE") then
		Atr_FastScan_Stop("Scan cancelled.")
		return
	end

	local canQuery, canQueryAll = CanSendAuctionQuery()

	if (useGetAll) then
		if (not canQueryAll) then
			zc.msg_atr("|cff00e5ff[FastDB]|r Server GetAll is on 15m cooldown -> running |cffffff00Warmane-Safe Page Scan|r instead.")
		else
			fastState.mode = "WAIT_GETALL"
			fastState.startTime = GetTime()
			FastUpdateButtonLabel("Fetching...")
			zc.msg_atr("|cff00e5ff[FastDB]|r Starting |cff00ff00GetAll|r bulk scan (warning: may DC on high-pop realms)...")
			QueryAuctionItems("", nil, nil, 0, 0, 0, 0, 0, 0, true)
			return
		end
	end

	zc.msg_atr("|cff00e5ff[FastDB]|r Starting |cff00ff00Warmane-Safe Page Scan|r (~0.85s/page, click button or /atr stopscan anytime).")
	fastState.mode = "PAGE_SCAN"
	fastState.startTime = GetTime()
	fastState.page = 0
	fastState.totalPages = 0
	fastState.totalItems = 0
	fastState.waitingPage = false
	fastState.pageTimeout = 0
	fastState.nextPageTime = 0
	FastUpdateButtonLabel("Page 1...")
end

local fastBagTip = CreateFrame("GameTooltip", "Atr_FastScanBagTip", nil, "GameTooltipTemplate")
fastBagTip:SetOwner(WorldFrame, "ANCHOR_NONE")

local function FastIsBagItemSoulbound(bag, slot)
	fastBagTip:ClearLines()
	fastBagTip:SetBagItem(bag, slot)
	local numLines = fastBagTip:NumLines() or 0
	local maxCheck = (numLines < 6) and numLines or 6
	for line = 2, maxCheck do
		local fs = _G["Atr_FastScanBagTipTextLeft" .. line]
		local txt = fs and fs:GetText()
		if (txt) then
			if (txt == ITEM_SOULBOUND or txt == ITEM_BIND_ON_PICKUP or txt == ITEM_BIND_QUEST or txt == ITEM_ACCOUNTBOUND) then
				return true
			end
		end
	end
	return false
end

local function FastCollectBagItems()
	local seen = {}
	local queue = {}
	for bag = 0, 4 do
		local numSlots = GetContainerNumSlots(bag) or 0
		for slot = 1, numSlots do
			local link = GetContainerItemLink(bag, slot)
			if (link) then
				local idStr = strmatch(link, "item:(%d+)")
				local itemID = idStr and tonumber(idStr)
				if (itemID and not seen[itemID]) then
					local name, _, quality = GetItemInfo(link)
					if (name and quality and quality >= 1 and not FastIsBagItemSoulbound(bag, slot)) then
						seen[itemID] = true
						queue[#queue + 1] = { id = itemID, name = name }
					end
				end
			end
		end
	end
	return queue
end

function Atr_FastScan_StartBagScan()
	if (not AuctionFrame or not AuctionFrame:IsShown()) then
		zc.msg_atr("|cff00e5ff[FastDB]|r Open the Auction House first.")
		return
	end

	if (fastState.mode ~= "IDLE") then
		Atr_FastScan_Stop("Scan cancelled.")
		return
	end

	local queue = FastCollectBagItems()
	if (#queue == 0) then
		zc.msg_atr("|cff00e5ff[FastDB]|r No tradeable (non-soulbound) items found in your bags.")
		return
	end

	fastState.mode = "BAG_SCAN"
	fastState.startTime = GetTime()
	fastState.bagQueue = queue
	fastState.bagIndex = 1
	fastState.bagPriced = 0
	fastState.waitingPage = false
	fastState.pageTimeout = 0
	fastState.nextPageTime = 0
	FastUpdateButtonLabel(format("Bag 1/%d", #queue))
	zc.msg_atr(format("|cff00e5ff[FastDB]|r Scanning |cff00ff00%d bag items|r on AH (Warmane-safe, ~0.85s each)...", #queue))
end

local function FastEnsureButton()
	if (Atr_FastScanBtn or not AuctionFrame) then return end

	local btn = CreateFrame("Button", "Atr_FastScanBtn", AuctionFrame, "UIPanelButtonTemplate")
	btn:SetSize(96, 22)
	btn:SetFrameLevel(AuctionFrame:GetFrameLevel() + 10)
	btn:SetPoint("TOPRIGHT", AuctionFrame, "TOPRIGHT", -34, -13)
	btn:SetText("Fast Scan")
	btn:SetScript("OnClick", function(_, mouseBtn)
		if (mouseBtn == "RightButton") then
			Atr_FastScan_StartBagScan()
		else
			Atr_FastScan_Start(false)
		end
	end)
	btn:SetScript("OnEnter", function(owner)
		GameTooltip:SetOwner(owner, "ANCHOR_TOP")
		GameTooltip:SetText("FastDB AH Scanner (Warmane-Safe)", 0, 0.9, 1)
		GameTooltip:AddLine("Left-Click: Scan whole AH (safe page scan)", 1, 1, 1)
		GameTooltip:AddLine("Right-Click: Scan ONLY tradeable items in your bags!", 0.25, 1, 0.45)
		GameTooltip:AddLine("Click again anytime to stop • /atr stats for RAM", 0.8, 0.8, 0.8)
		GameTooltip:Show()
	end)
	btn:SetScript("OnLeave", function() GameTooltip:Hide() end)

	if (ElvUI and ElvUI[1]) then
		local E = ElvUI[1]
		local S = E.GetModule and E:GetModule("Skins", true)
		if (S and S.HandleButton) then
			pcall(S.HandleButton, S, btn)
		end
	end
	btn:RegisterForClicks("AnyUp")
end

local fastDriver = CreateFrame("Frame")
fastDriver:RegisterEvent("AUCTION_HOUSE_SHOW")
fastDriver:RegisterEvent("AUCTION_HOUSE_CLOSED")
fastDriver:RegisterEvent("AUCTION_ITEM_LIST_UPDATE")

local function FastAdvanceBagScan()
	fastState.bagIndex = (fastState.bagIndex or 1) + 1
	local total = fastState.bagQueue and #fastState.bagQueue or 0
	if (fastState.bagIndex > total) then
		AUCTIONATOR_LAST_SCAN_TIME = time()
		UpdateAddOnMemoryUsage()
		local memMB = (GetAddOnMemoryUsage("Auctionator") or 0) / 1024
		local priced = fastState.bagPriced or 0
		fastState.bagQueue = nil
		Atr_FastScan_Stop(format("Bag scan done! Priced |cff00ff00%d/%d|r bag items in %.1fs (RAM: %.2f MB)", priced, total, GetTime() - fastState.startTime, memMB))
	else
		fastState.nextPageTime = GetTime() + 0.85
		FastUpdateButtonLabel(format("Bag %d/%d", fastState.bagIndex, total))
	end
end

fastDriver:SetScript("OnEvent", function(_, event)
	if (event == "AUCTION_HOUSE_SHOW") then
		FastEnsureButton()
		return
	elseif (event == "AUCTION_HOUSE_CLOSED") then
		if (fastState.mode ~= "IDLE") then
			fastState.bagQueue = nil
			Atr_FastScan_Stop("Auction House closed.")
		end
		return
	end

	-- AUCTION_ITEM_LIST_UPDATE
	local numBatch, totalAuctions = GetNumAuctionItems("list")
	if (not numBatch or numBatch <= 0) then
		if (fastState.mode == "PAGE_SCAN" and fastState.waitingPage) then
			Atr_FastScan_Stop(format("Page scan complete! Updated %d items in %.1fs.", fastState.totalItems, GetTime() - fastState.startTime))
		elseif (fastState.mode == "BAG_SCAN" and fastState.waitingPage) then
			fastState.waitingPage = false
			FastAdvanceBagScan()
		end
		return
	end

	if (fastState.mode == "WAIT_GETALL") then
		FastStartGetAllCoroutine(numBatch)
	elseif (fastState.mode == "BAG_SCAN" and fastState.waitingPage) then
		fastState.waitingPage = false
		local updated = FastProcessPageImmediate(numBatch, false)
		if (updated > 0) then
			fastState.bagPriced = (fastState.bagPriced or 0) + 1
		end
		FastAdvanceBagScan()
	elseif (fastState.mode == "PAGE_SCAN" and fastState.waitingPage) then
		fastState.waitingPage = false
		local updated = FastProcessPageImmediate(numBatch, false)
		fastState.totalItems = fastState.totalItems + updated
		fastState.totalPages = math.ceil((totalAuctions or numBatch) / 50)
		fastState.page = fastState.page + 1
		if (fastState.page >= fastState.totalPages or numBatch < 50) then
			AUCTIONATOR_LAST_SCAN_TIME = time()
			UpdateAddOnMemoryUsage()
			local memMB = (GetAddOnMemoryUsage("Auctionator") or 0) / 1024
			Atr_FastScan_Stop(format("Page scan done! %d pages, |cff00ff00%d items|r in %.1fs (RAM: %.2f MB)", fastState.page, fastState.totalItems, GetTime() - fastState.startTime, memMB))
		else
			fastState.nextPageTime = GetTime() + 0.85
			FastUpdateButtonLabel(format("P %d/%d", fastState.page + 1, fastState.totalPages))
		end
	elseif (fastState.mode == "IDLE" and numBatch <= 50) then
		-- Passive auto-capture (<0.2ms): every AH search/browse updates tooltips instantly!
		FastProcessPageImmediate(numBatch, true)
	end
end)

fastDriver:SetScript("OnUpdate", function()
	if (fastState.mode == "WAIT_GETALL") then
		if ((GetTime() - fastState.startTime) > 12) then
			zc.msg_atr("|cff00e5ff[FastDB]|r GetAll timed out on server -> switching to |cffffff00Fast Page Scan|r...")
			fastState.mode = "PAGE_SCAN"
			fastState.page = 0
			fastState.totalPages = 0
			fastState.totalItems = 0
			fastState.waitingPage = false
			fastState.pageTimeout = 0
			FastUpdateButtonLabel("Page 1...")
		end
	elseif (fastState.mode == "PROC_GETALL" and fastState.co) then
		if (coroutine.status(fastState.co) == "dead") then
			fastState.co = nil
			fastState.mode = "IDLE"
			FastUpdateButtonLabel("Fast Scan")
			return
		end
		local ok, err = coroutine.resume(fastState.co)
		if (not ok) then
			Atr_FastScan_Stop("Scan error: " .. tostring(err))
		end
	elseif (fastState.mode == "BAG_SCAN") then
		if (not fastState.waitingPage) then
			local item = fastState.bagQueue and fastState.bagQueue[fastState.bagIndex]
			if (not item) then
				FastAdvanceBagScan()
				return
			end
			if (GetTime() >= (fastState.nextPageTime or 0) and CanSendAuctionQuery()) then
				fastState.waitingPage = true
				fastState.pageTimeout = GetTime() + 8
				QueryAuctionItems(item.name, nil, nil, 0, 0, 0, 0, 0, 0, false)
			end
		elseif (GetTime() > fastState.pageTimeout) then
			fastState.waitingPage = false
			FastAdvanceBagScan()
		end
	elseif (fastState.mode == "PAGE_SCAN") then
		if (not fastState.waitingPage) then
			if (GetTime() >= (fastState.nextPageTime or 0) and CanSendAuctionQuery()) then
				fastState.waitingPage = true
				fastState.pageTimeout = GetTime() + 10
				QueryAuctionItems("", nil, nil, 0, 0, 0, fastState.page, 0, 0, false)
			end
		elseif (GetTime() > fastState.pageTimeout) then
			-- Retry page on server hiccup
			fastState.waitingPage = false
		end
	end
end)
