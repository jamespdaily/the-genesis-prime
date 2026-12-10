-- Asks the client's own Lua the equip question for every Item2 id, for the playing-live skill. The
-- answers read the logged-in character's own state, so one sitting gives one character's answers.
--
-- Item.GetDataFromId(id) (0x140416000) gives the item's data for an id, or nil; its IsEquippable()
-- (0x140417f60) and CanEquip() (0x140417fc0) are the questions the client's own UI asks (a red
-- "can't equip" is IsEquippable() and not CanEquip(): UI/CommDisplay/CommDisplay.lua line 512).
--
-- GenesisEquipOptions.lua, written by report.sh install --equip-probe or --equip, holds the mode and
-- its numbers: GenesisEquipSweepLastId makes the sweep, GenesisEquipProbeRanges the probe.
--
-- Sweep mode. Once the character is loaded and its model is in (as GenesisReport waits, plus
-- knReadySeconds), one poll asks both questions of every id from 1 to GenesisEquipSweepLastId in one
-- loop (the probe's run of 93,022 ids took about 0.15 s, with no stall), builds one answer character per
-- id, saves the string with the player's own facts and asks for a reload so the client writes it. The
-- character for an id is 0 to 3 for 2 * IsEquippable + CanEquip, and x where Item.GetDataFromId gives
-- nil. A reload makes a fresh Lua state: OnRestore takes the finished sweep back, so the save made when
-- the world is torn down holds it again and nothing is asked twice.
--
-- Probe mode. GenesisEquipProbeRanges lists id ranges {first, last}; once the character is loaded and
-- its model is in (as GenesisReport waits, plus knReadySeconds), the first pass runs one range per
-- poll, then asks for a reload (RequestReloadUI: a user addon has no ReloadUI, fact 0x1400447f0),
-- and the second pass runs the same ranges again. The client's item data is built the first time
-- an id is asked for and kept in a game object, so the first pass is cold and the second warm. A run is
-- timed by GameLib.GetTickCount() (milliseconds, the clock the client's own UI uses for a time
-- slice: UI/GalacticArchive) and by os.clock() (the Lua state's CPU seconds), and the Lua heap is
-- read by collectgarbage("count") where the client's Lua has that function. The file is written when
-- the client runs OnSave (fact 0x140185f30): on a reload, and when the world is torn down.
--
-- The saved table holds only tables, numbers, strings and booleans (fact 0x140185f30).

require "Apollo"
require "GameLib"
require "Item"
require "Unit"

local GenesisEquip =
{
	nPolls = 0,
	nPass = 1,
	nNextRange = 1,
	arRuns = {},
	bFinished = false,
	bReloadAsked = false,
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

-- Whether the client's Lua can read its heap.
local function HeapKilobytes()
	if type(collectgarbage) == "function" then
		return NumberOrNil(collectgarbage("count"))
	end
	return nil
end

-----------------------------------------------------------------------------------------------
-- Sweep
-----------------------------------------------------------------------------------------------

-- The answer character of one id: "x" where the client has no item data, else 2 * IsEquippable +
-- CanEquip as a digit.
local function AnswerOf(nId)
	local itemData = Item.GetDataFromId(nId)
	if itemData == nil then
		return "x"
	end
	local nAnswer = 0
	if itemData:IsEquippable() then
		nAnswer = nAnswer + 2
	end
	if itemData:CanEquip() then
		nAnswer = nAnswer + 1
	end
	return tostring(nAnswer)
end

-- The sweep: every id from 1 to GenesisEquipSweepLastId, then the save and the reload.
function GenesisEquip:OnSweepPoll(tProfile)
	if self.bReloadAsked then
		return
	end
	local arAnswers = {}
	for nId = 1, GenesisEquipSweepLastId do
		arAnswers[nId] = AnswerOf(nId)
	end
	self.bReloadAsked = true
	self.tSweepSaved =
	{
		bSweep = true,
		bReported = true,
		nReportedAt = os.time(),
		nInstalledAt = NumberOrNil(GenesisEquipInstalledAt),
		nFirstId = 1,
		nLastId = GenesisEquipSweepLastId,
		strAnswers = table.concat(arAnswers),
		tProfile = tProfile,
	}
	self.bFinished = true
	RequestReloadUI()
end

-----------------------------------------------------------------------------------------------
-- Probe
-----------------------------------------------------------------------------------------------

-- Runs both questions on every id of the range and returns the run's record: the pass, the range, the
-- wall time in milliseconds (GameLib.GetTickCount) and the CPU time (os.clock, in milliseconds), the
-- ids that have item data, the answers' counts and the heap before and after, in kilobytes.
function GenesisEquip:RunRange(nFirstId, nLastId)
	local nHeapBefore = HeapKilobytes()
	local nTickBefore = GameLib.GetTickCount()
	local nClockBefore = os.clock()
	local nFound = 0
	local nEquippable = 0
	local nCanEquip = 0
	for nId = nFirstId, nLastId do
		local itemData = Item.GetDataFromId(nId)
		if itemData ~= nil then
			nFound = nFound + 1
			if itemData:IsEquippable() then
				nEquippable = nEquippable + 1
			end
			if itemData:CanEquip() then
				nCanEquip = nCanEquip + 1
			end
		end
	end
	local nClockAfter = os.clock()
	local nTickAfter = GameLib.GetTickCount()
	return
	{
		nPass = self.nPass,
		nFirstId = nFirstId,
		nLastId = nLastId,
		nIds = nLastId - nFirstId + 1,
		nWallMs = nTickAfter - nTickBefore,
		nCpuMs = math.floor((nClockAfter - nClockBefore) * 1000 + 0.5),
		nFound = nFound,
		nEquippable = nEquippable,
		nCanEquip = nCanEquip,
		nHeapBeforeKb = nHeapBefore,
		nHeapAfterKb = HeapKilobytes(),
	}
end

-- One poll of the probe: the next range of this pass, or the end of the pass.
function GenesisEquip:OnProbePoll()
	local arRanges = GenesisEquipProbeRanges
	if self.nNextRange <= #arRanges then
		local arRange = arRanges[self.nNextRange]
		table.insert(self.arRuns, self:RunRange(arRange[1], arRange[2]))
		self.nNextRange = self.nNextRange + 1
		return
	end
	if self.bReloadAsked then
		return
	end
	self.bReloadAsked = true
	if self.nPass == 1 then
		self.nPass = 2
		self.nNextRange = 1
	else
		self.bFinished = true
	end
	self.nReportedAt = os.time()
	RequestReloadUI()
end

-- Fact 0x1406f6800: IsCharacterLoaded is true once every world-loading stage has passed.
function GenesisEquip:OnPoll()
	if self.bFinished then
		self.timerPoll:Stop()
		return
	end
	self.nPolls = self.nPolls + 1
	local nNow = os.time()
	local tProfile, bModelLoaded = self:ReadProfile()
	self.tProfile = tProfile
	if not (GameLib.IsCharacterLoaded() and bModelLoaded) then
		return
	end
	if self.nReadySince == nil then
		self.nReadySince = nNow
	end
	if nNow - self.nReadySince >= knReadySeconds then
		if GenesisEquipSweepLastId ~= nil then
			self:OnSweepPoll(tProfile)
		else
			self:OnProbePoll()
		end
	end
end

-- Fact 0x140185f30: the client asks for each level; only the Account level is saved.
function GenesisEquip:OnSave(eLevel)
	if eLevel ~= GameLib.CodeEnumAddonSaveLevel.Account then
		return nil
	end
	if GenesisEquipSweepLastId ~= nil then
		-- Until the sweep has run the save says so (bReported is false), so collect refuses it.
		return self.tSweepSaved or
		{
			bSweep = true,
			bReported = false,
			nInstalledAt = NumberOrNil(GenesisEquipInstalledAt),
		}
	end
	return
	{
		bProbe = true,
		bReported = self.bFinished,
		nReportedAt = self.nReportedAt,
		nInstalledAt = NumberOrNil(GenesisEquipInstalledAt),
		nPass = self.nPass,
		bHasCollectGarbage = type(collectgarbage) == "function",
		tProfile = self.tProfile,
		arRuns = self.arRuns,
	}
end

-- Takes back the runs of the same install, so the second pass adds to the first pass's.
function GenesisEquip:OnRestore(eLevel, tData)
	if eLevel ~= GameLib.CodeEnumAddonSaveLevel.Account then
		return
	end
	if GenesisEquipSweepLastId ~= nil then
		if type(tData) == "table" and tData.bSweep == true and tData.bReported == true
			and NumberOrNil(tData.nInstalledAt) == NumberOrNil(GenesisEquipInstalledAt) then
			self.tSweepSaved = tData
			self.bFinished = true
		end
		return
	end
	if type(tData) == "table" and tData.bProbe == true and type(tData.arRuns) == "table"
		and NumberOrNil(tData.nInstalledAt) == NumberOrNil(GenesisEquipInstalledAt) then
		self.arRuns = tData.arRuns
		self.nPass = NumberOrNil(tData.nPass) or 1
		self.bFinished = tData.bReported == true
	end
end

GenesisEquip:Init()
