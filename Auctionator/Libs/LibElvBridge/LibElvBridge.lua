--[[ LibElvBridge: dual-behavior skinning layer for ElvUI / Vanilla.
     When ElvUI is present, skinned frames, buttons, editboxes, scrollbars and
     dropdowns use ElvUI's dark/1px styling. When ElvUI is absent, the layer is
     a no-op and Auctionator retains its native Blizzard art.
     Registered via LibStub as LibElvBridge-1.0 and also exposed globally as
     _G.LibElvBridge for late callers. ]]
local MAJOR, MINOR = "LibElvBridge-1.0", 1.0
local LibElvBridge = LibStub and LibStub:NewLibrary(MAJOR, MINOR) or {}
if not LibStub then LibElvBridge = {} end
_G.LibElvBridge = LibElvBridge

local function EnsureE()
	if not ElvUI then return nil end
	local ok, E = pcall(unpack, ElvUI or {})
	if not ok or type(E) ~= "table" then return nil end
	return E
end
local E = EnsureE()

function LibElvBridge:SkinFrame(frame, template)
	if not frame then return end
	if E then
		local ok = pcall(function() frame:CreateBackdrop(template or "Transparent") end)
		if not ok then
			if frame.SetBackdrop then
				frame:SetBackdrop({
					bgFile = "Interface\Tooltips\UI-Tooltip-Background",
					edgeFile = "Interface\Tooltips\UI-Tooltip-Border",
					tile = false, edgeSize = 16,
					insets = { left = 4, right = 4, top = 4, bottom = 4 }
				})
			end
		end
	else
		if frame.SetBackdrop then
			frame:SetBackdrop({
				bgFile = "Interface\Tooltips\UI-Tooltip-Background",
				edgeFile = "Interface\Tooltips\UI-Tooltip-Border",
				tile = false, edgeSize = 16,
				insets = { left = 4, right = 4, top = 4, bottom = 4 }
			})
		end
	end
end

function LibElvBridge:SkinButton(button)
	if not button then return end
	if E then
		local S = E:GetModule("Skins")
		if S and S.HandleButton then
			pcall(S.HandleButton, button)
		end
	else
	end
end

function LibElvBridge:SkinEditBox(editbox)
	if not editbox then return end
	if E then
		local S = E:GetModule("Skins")
		if S and S.HandleEditBox then
			pcall(S.HandleEditBox, editbox)
		end
	else
	end
end

function LibElvBridge:SkinScrollBar(scrollbar)
	if not scrollbar then return end
	if E then
		local S = E:GetModule("Skins")
		if S and S.HandleScrollBar then
			pcall(S.HandleScrollBar, scrollbar)
		end
	else
	end
end

function LibElvBridge:SkinDropDown(dropdown, width)
	if not dropdown then return end
	if E then
		local S = E:GetModule("Skins")
		if S and S.HandleDropDownBox then
			pcall(S.HandleDropDownBox, dropdown, width or 1)
		end
	else
	end
end

function LibElvBridge:RegisterMover(frame, moverName, titleText)
	if not frame then return end
	if E then
		local ok = pcall(E.CreateMover, E, frame, moverName, titleText, nil, nil, nil, "ALL,GENERAL")
		if not ok then
			if not frame:IsMovable() then frame:EnableMousing("always") end
			if not frame:IsScriptRegistered("OnMouseDown") then
				frame:SetScript("OnMouseDown", function()
					if not IsDragging() then frame:StartMoving() end
				end)
			end
			if not frame:IsScriptRegistered("OnMouseUp") then
				frame:SetScript("OnMouseUp", function()
					if IsDragging() then frame:StopMovingOrSizing() end
				end)
			end
		end
	else
		if not frame:IsMovable() then frame:EnableMousing("always") end
		if not frame:IsScriptRegistered("OnMouseDown") then
			frame:SetScript("OnMouseDown", function()
				if not IsDragging() then frame:StartMoving() end
			end)
		end
		if not frame:IsScriptRegistered("OnMouseUp") then
			frame:SetScript("OnMouseUp", function()
				if IsDragging() then frame:StopMovingOrSizing() end
			end)
		end
	end
end

if LibStub then
	if LibStub.RegisterLibrary then LibStub:RegisterLibrary(MAJOR, MINOR, LibElvBridge) end
end
return LibElvBridge
