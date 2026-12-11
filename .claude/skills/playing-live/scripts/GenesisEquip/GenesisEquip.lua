-- Asks the client's own Lua the equip question for every Item2 id, for the playing-live skill. The
-- answers read the logged-in character's own state, so one sitting gives one character's answers.
--
-- Item.GetDataFromId(id) (0x140416000) gives the item's data for an id, or nil; its IsEquippable()
-- (0x140417f60) and CanEquip() (0x140417fc0) are the questions the client's own UI asks (a red
-- "can't equip" is IsEquippable() and not CanEquip(): UI/CommDisplay/CommDisplay.lua line 512).
--
-- GenesisEquipOptions.lua, written by report.sh install --equip, holds GenesisEquipInstalledAt,
-- GenesisEquipSweepLastId, the last id of the sweep, and GenesisEquipItem2Build, the build of the
-- client's archive index (Patch\ClientData.index) the Item2 table comes from, which the sweep saves
-- as nItem2Build so a verdict compares only answers of the build whose tables the server loads.
--
-- Once the character is loaded and its model is in (as GenesisReport waits, plus knReadySeconds), one
-- poll asks both questions of every id from 1 to GenesisEquipSweepLastId in one loop (a probe on the
-- client ran 93,022 ids in about 0.15 s of CPU time, with no stall), builds one answer character per id,
-- saves the string with the player's own facts and asks for a reload (RequestReloadUI: a user addon has
-- no ReloadUI, fact 0x1400447f0) so the client writes the file (OnSave, fact 0x140185f30). The
-- character for an id is 0 to 3 for 2 * IsEquippable + CanEquip, and x where Item.GetDataFromId gives
-- nil. A reload makes a fresh Lua state: OnRestore takes the finished sweep back, so the save made when
-- the world is torn down holds it again and nothing is asked twice.
--
-- The saved table holds only tables, numbers, strings and booleans (fact 0x140185f30).

require "Apollo"
require "GameLib"
require "Item"
require "Unit"

local GenesisEquip =
{
	tSweepSaved = nil,
}

local knPollSeconds = 1.0
local knReadySeconds = 10

function GenesisEquip:Init()
	Apollo.RegisterAddon(self)
end

local function NumberOrNil(value)
	if type(value) == "number" then
		return value
	end
	return nil
end

local nInstalledAt = NumberOrNil(GenesisEquipInstalledAt)
local nItem2Build = NumberOrNil(GenesisEquipItem2Build)

function GenesisEquip:OnLoad()
	self.timerPoll = ApolloTimer.Create(knPollSeconds, true, "OnPoll", self)
end

-- The player's own facts, as the client reports them: name, race, class, faction, level, gender
-- (Unit:GetName, GetRaceId, GetClassId, GetFaction, GetLevel, GetGender). A value the client answers
-- with nil is left out. Returns the table and whether the unit's model is loaded
-- (GetOverheadAnchor is nil until it is, fact 0x140659ce0).
function GenesisEquip:ReadProfile()
	local unitPlayer = GameLib.GetPlayerUnit()
	if unitPlayer == nil then
		return {}, false
	end
	local tProfile =
	{
		strName = tostring(unitPlayer:GetName()),
		nRaceId = NumberOrNil(unitPlayer:GetRaceId()),
		nClassId = NumberOrNil(unitPlayer:GetClassId()),
		nFactionId = NumberOrNil(unitPlayer:GetFaction()),
		nLevel = NumberOrNil(unitPlayer:GetLevel()),
		nGender = NumberOrNil(unitPlayer:GetGender()),
	}
	return tProfile, unitPlayer:GetOverheadAnchor() ~= nil
end

-- The sweep: every id from 1 to GenesisEquipSweepLastId, then the save and the reload. The answer
-- character of an id is "x" where the client has no item data.
function GenesisEquip:OnSweep(tProfile)
	local fnItemData = Item.GetDataFromId
	local arAnswers = {}
	for nId = 1, GenesisEquipSweepLastId do
		local itemData = fnItemData(nId)
		if itemData == nil then
			arAnswers[nId] = "x"
		else
			-- The answer digit is 2 * IsEquippable + CanEquip.
			local nAnswer = 0
			if itemData:IsEquippable() then
				nAnswer = nAnswer + 2
			end
			if itemData:CanEquip() then
				nAnswer = nAnswer + 1
			end
			arAnswers[nId] = tostring(nAnswer)
		end
	end
	self.tSweepSaved =
	{
		bSweep = true,
		bReported = true,
		nReportedAt = os.time(),
		nInstalledAt = nInstalledAt,
		nItem2Build = nItem2Build,
		nFirstId = 1,
		nLastId = GenesisEquipSweepLastId,
		strAnswers = table.concat(arAnswers),
		tProfile = tProfile,
	}
	RequestReloadUI()
end

-- Fact 0x1406f6800: IsCharacterLoaded is true once every world-loading stage has passed.
function GenesisEquip:OnPoll()
	if self.tSweepSaved ~= nil then
		self.timerPoll:Stop()
		return
	end
	local nNow = os.time()
	local tProfile, bModelLoaded = self:ReadProfile()
	if not (GameLib.IsCharacterLoaded() and bModelLoaded) then
		return
	end
	if self.nReadySince == nil then
		self.nReadySince = nNow
	end
	if nNow - self.nReadySince >= knReadySeconds then
		self:OnSweep(tProfile)
	end
end

-- Fact 0x140185f30: the client asks for each level; only the Account level is saved. Until the sweep
-- has run the save says so (bReported is false), so collect refuses it.
function GenesisEquip:OnSave(eLevel)
	if eLevel ~= GameLib.CodeEnumAddonSaveLevel.Account then
		return nil
	end
	return self.tSweepSaved or
	{
		bSweep = true,
		bReported = false,
		nInstalledAt = nInstalledAt,
	}
end

-- Takes back the finished sweep of the same install.
function GenesisEquip:OnRestore(eLevel, tData)
	if eLevel ~= GameLib.CodeEnumAddonSaveLevel.Account then
		return
	end
	if type(tData) == "table" and tData.bSweep == true and tData.bReported == true
		and NumberOrNil(tData.nInstalledAt) == nInstalledAt then
		self.tSweepSaved = tData
	end
end

GenesisEquip:Init()
