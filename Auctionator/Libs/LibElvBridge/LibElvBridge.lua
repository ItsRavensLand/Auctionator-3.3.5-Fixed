--[[ LibElvBridge: dual-behavior skinning layer for ElvUI / Vanilla.
     When ElvUI is present, skinned frames, buttons, editboxes, scrollbars,
     tabs and dropdowns use ElvUI's dark/1px styling. When ElvUI is absent,
     the layer is a no-op and Auctionator retains its native Blizzard art.
     Registered via LibStub as LibElvBridge-1.0 and also exposed globally as
     _G.LibElvBridge for late callers. ]]
local MAJOR, MINOR = "LibElvBridge-1.0", 1.1
local LibElvBridge = LibStub and LibStub:NewLibrary(MAJOR, MINOR) or {}
if not LibStub then LibElvBridge = {} end
_G.LibElvBridge = LibElvBridge

local function EnsureE()
	if not ElvUI then return nil end
	local ok, E = pcall(unpack, ElvUI or {})
	if not ok or type(E) ~= "table" then return nil end
	return E
end

local function GetSkinsModule()
	local E = EnsureE()
	if not E or type(E.GetModule) ~= "function" then return nil end
	local ok, S = pcall(E.GetModule, E, "Skins")
	if ok and type(S) == "table" then return S end
	return nil
end

function LibElvBridge:SkinFrame(frame, template)
	if not frame then return end
	local E = EnsureE()
	if E then
		if frame.CreateBackdrop and not frame.backdrop then
			local ok = pcall(function() frame:CreateBackdrop(template or "Transparent") end)
			if not ok and frame.SetBackdrop then
				frame:SetBackdrop({
					bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
					edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
					tile = false, edgeSize = 16,
					insets = { left = 4, right = 4, top = 4, bottom = 4 }
				})
			end
		end
	else
		if frame.SetBackdrop then
			frame:SetBackdrop({
				bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
				edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
				tile = false, edgeSize = 16,
				insets = { left = 4, right = 4, top = 4, bottom = 4 }
			})
		end
	end
end

function LibElvBridge:SkinButton(button, strip)
	if not button then return end
	local S = GetSkinsModule()
	if S and S.HandleButton then
		pcall(S.HandleButton, S, button, strip == nil and true or strip)
	end
end

function LibElvBridge:SkinTab(tab)
	if not tab then return end
	local S = GetSkinsModule()
	if S and S.HandleTab then
		pcall(S.HandleTab, S, tab)
	end
end

function LibElvBridge:SkinEditBox(editbox)
	if not editbox then return end
	local S = GetSkinsModule()
	if S and S.HandleEditBox then
		pcall(S.HandleEditBox, S, editbox)
	end
end

function LibElvBridge:SkinScrollBar(scrollbar)
	if not scrollbar then return end
	local S = GetSkinsModule()
	if S and S.HandleScrollBar then
		pcall(S.HandleScrollBar, S, scrollbar)
	end
end

function LibElvBridge:SkinDropDown(dropdown, width)
	if not dropdown then return end
	local S = GetSkinsModule()
	if S and S.HandleDropDownBox then
		pcall(S.HandleDropDownBox, S, dropdown, width or 155)
	end
end

function LibElvBridge:SkinCheckBox(checkbox)
	if not checkbox then return end
	local S = GetSkinsModule()
	if S and S.HandleCheckBox then
		pcall(S.HandleCheckBox, S, checkbox)
	end
end

function LibElvBridge:SkinItemButton(itemButton)
	if not itemButton then return end
	local S = GetSkinsModule()
	if S and S.HandleItemButton then
		pcall(S.HandleItemButton, S, itemButton, true)
	end
end

function LibElvBridge:SkinMoneyFrame(moneyFrame)
	if not moneyFrame then return end
	local name = moneyFrame.GetName and moneyFrame:GetName()
	if not name then return end
	local gold = _G[name .. "Gold"]
	local silver = _G[name .. "Silver"]
	local copper = _G[name .. "Copper"]
	if gold then self:SkinEditBox(gold) end
	if silver then self:SkinEditBox(silver) end
	if copper then self:SkinEditBox(copper) end
end

function LibElvBridge:RegisterMover(frame, moverName, titleText)
	if not frame then return end
	local E = EnsureE()
	if E and type(E.CreateMover) == "function" then
		local ok = pcall(E.CreateMover, E, frame, moverName, titleText, nil, nil, nil, "ALL,GENERAL")
		if not ok then
			if not frame:IsMovable() then frame:EnableMousing(true) end
			frame:SetMovable(true)
			frame:RegisterForDrag("LeftButton")
			frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
			frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
		end
	else
		if not frame:IsMovable() then frame:EnableMousing(true) end
		frame:SetMovable(true)
		frame:RegisterForDrag("LeftButton")
		frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
		frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
	end
end

if LibStub and LibStub.RegisterLibrary then
	LibStub:RegisterLibrary(MAJOR, MINOR, LibElvBridge)
end
return LibElvBridge
