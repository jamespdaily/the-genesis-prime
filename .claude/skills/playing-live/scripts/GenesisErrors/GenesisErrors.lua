-- Records the add-on errors a person meets in a hand sitting, for the playing-live skill: each
-- error's add-on name and text, counted once per add-on and text. It changes nothing about how the
-- client plays: no reload, no poll timer, one one-shot timer.
--
-- Fact 0x1400ea7b0: the client raises LuaError once per error, with (tAddon, strError, bCanIgnore),
-- for Carbine's add-ons too, and again on each repeat, so this add-on counts the repeats itself.
-- Errors raised before this add-on registered are read once, knSweepSeconds after load, from
-- Apollo.GetAddonInfo(name).arErrors for each name in GenesisErrorsAddons (written by report.sh
-- install --errors-only, facts 0x14013c8b0, 0x140137120). A LuaError raised while another is
-- dispatching is dropped (fact 0x1400ea7b0), so the handler is short and cannot fail.
--
-- The client writes the saved table to AddonSaveData\GenesisErrors_0_Acct.xml only when it runs
-- OnSave (facts 0x140539640, 0x1400446d0): on /reloadui and when the world is torn down. OnSave
-- always returns a table with nSavedAt, so a saved file with no errors means "saved, none met".
-- OnRestore merges the earlier entries, so a reload mid-sitting loses nothing.
--
-- Gaps: what the client does with an add-on past 10 errors (fact 0x140137120), errors in a Lua
-- file's first run (fact 0x140137860), and Lua errors that belong to no add-on (logged only, no
-- event) are not recorded or not known to be.

require "Apollo"
require "GameLib"

local GenesisErrors =
{
	arErrors = {},
	tIndex = {},
	nDropped = 0,
}

local knSaveVersion = 1
local knSweepSeconds = 5.0
local knMaxEntries = 200
local knMaxTextLength = 2000

function GenesisErrors:Init()
	Apollo.RegisterAddon(self)
end

local function Key(strAddon, strError)
	return strAddon .. "\n" .. strError
end

-- Adds nCount sightings of one error between nFirstAt and nLastAt, to its entry when it has one.
function GenesisErrors:Add(strAddon, strError, bCarbine, nCount, nFirstAt, nLastAt)
	local strKey = Key(strAddon, strError)
	local tEntry = self.tIndex[strKey]
	if tEntry ~= nil then
		tEntry.nCount = tEntry.nCount + nCount
		tEntry.nFirstAt = math.min(tEntry.nFirstAt, nFirstAt)
		tEntry.nLastAt = math.max(tEntry.nLastAt, nLastAt)
		tEntry.bCarbine = tEntry.bCarbine or bCarbine
		return
	end
	if #self.arErrors >= knMaxEntries then
		self.nDropped = self.nDropped + nCount
		return
	end
	tEntry =
	{
		strAddon = strAddon,
		strError = strError,
		bCarbine = bCarbine,
		nCount = nCount,
		nFirstAt = nFirstAt,
		nLastAt = nLastAt,
	}
	table.insert(self.arErrors, tEntry)
	self.tIndex[strKey] = tEntry
end

function GenesisErrors:OnLuaError(tAddon, strError)
	local strAddon = ""
	local bCarbine = false
	if type(tAddon) == "table" then
		strAddon = tostring(tAddon.strName)
		bCarbine = tAddon.bCarbine == true
	end
	local nNow = os.time()
	self:Add(strAddon, string.sub(tostring(strError), 1, knMaxTextLength), bCarbine, 1, nNow, nNow)
end

function GenesisErrors:OnLoad()
	Apollo.RegisterEventHandler("LuaError", "OnLuaError", self)
	self.timerSweep = ApolloTimer.Create(knSweepSeconds, false, "OnSweep", self)
end

-- Adds each text in an add-on's own error list that no entry has yet.
function GenesisErrors:OnSweep()
	local arNames = GenesisErrorsAddons
	if type(arNames) ~= "table" then
		return
	end
	local nNow = os.time()
	for _, strName in ipairs(arNames) do
		local tInfo = Apollo.GetAddonInfo(strName)
		if type(tInfo) == "table" and type(tInfo.arErrors) == "table" then
			for _, strText in ipairs(tInfo.arErrors) do
				local strError = string.sub(tostring(strText), 1, knMaxTextLength)
				if self.tIndex[Key(strName, strError)] == nil then
					self:Add(strName, strError, tInfo.bCarbine == true, 1, nNow, nNow)
				end
			end
		end
	end
end

-- Fact 0x140185f30: the client asks for each level; only the Account level is saved.
function GenesisErrors:OnSave(eLevel)
	if eLevel ~= GameLib.CodeEnumAddonSaveLevel.Account then
		return nil
	end
	return
	{
		nSaveVersion = knSaveVersion,
		nSavedAt = os.time(),
		arErrors = self.arErrors,
		nDropped = self.nDropped,
	}
end

function GenesisErrors:OnRestore(eLevel, tData)
	if eLevel ~= GameLib.CodeEnumAddonSaveLevel.Account then
		return
	end
	if type(tData) ~= "table" or tData.nSaveVersion ~= knSaveVersion or type(tData.arErrors) ~= "table" then
		return
	end
	for _, tEntry in ipairs(tData.arErrors) do
		if type(tEntry) == "table" and type(tEntry.strAddon) == "string" and type(tEntry.strError) == "string"
			and type(tEntry.nCount) == "number" and type(tEntry.nFirstAt) == "number"
			and type(tEntry.nLastAt) == "number" then
			self:Add(tEntry.strAddon, tEntry.strError, tEntry.bCarbine == true, tEntry.nCount, tEntry.nFirstAt, tEntry.nLastAt)
		end
	end
	if type(tData.nDropped) == "number" then
		self.nDropped = self.nDropped + tData.nDropped
	end
end

GenesisErrors:Init()
