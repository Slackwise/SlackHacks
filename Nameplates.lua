setfenv(1, _G.SlackHacks)

local module = Self:NewModule("Nameplates", "AceEvent-3.0")
Self.Nameplates = module

local nameplateCastLift = 30
local lastNameplateLevel = 0

-- Blizzard re-sorts nameplate levels, so desired levels are reapplied while casting.
local activeCasters = {}
local castLiftTicker = nil
local castLiftTickerInterval = 0.2
local castStartEvents = {
	"UNIT_SPELLCAST_START", "UNIT_SPELLCAST_CHANNEL_START",
	"UNIT_SPELLCAST_EMPOWER_START", "UNIT_SPELLCAST_INTERRUPTIBLE",
}
local castStopEvents = {
	"UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED",
	"UNIT_SPELLCAST_CHANNEL_STOP", "UNIT_SPELLCAST_EMPOWER_STOP",
}

--- Cancel the level-reapplication ticker if one is running.
---@return nil
local function stopCastLiftTicker()
	if castLiftTicker then
		castLiftTicker:Cancel()
		castLiftTicker = nil
	end
end

--- Whether a unit token identifies an attackable enemy that can have a nameplate.
--- Some otherwise valid unit tokens are unsuitable for C_NamePlate.GetNamePlateForUnit and can throw.
---@param unitTarget any - Unit token supplied by a unit spellcast event.
---@return boolean isEnemy - True when the token is safe to query and attackable by the player.
local function isEnemyUnit(unitTarget)
	if type(unitTarget) ~= "string" then
		return false
	end

	-- Turns out that the target frame is special and you can't mess with it? Throws if you try.
	if unitTarget ~= "target" and unitTarget:lower():match("target$") then
		return false
	end

	-- bossN/raidN/partyN/raidpetN/partypetN unit tokens aren't valid for GetNamePlateForUnit and throw if used.
	if unitTarget:lower():match("^boss%d+$") or unitTarget:lower():match("^raid%d+$")
		or unitTarget:lower():match("^party%d+$") or unitTarget:lower():match("^raidpet%d+$")
		or unitTarget:lower():match("^partypet%d+$") then
		return false
	end

	return UnitCanAttack("player", unitTarget)
end

--- Return a usable frame for a nameplate, preferring its unit frame when available.
--- Forbidden frames cannot be inspected or changed by addon code, so return nil for those.
---@param nameplate Frame? - Nameplate returned by the C_NamePlate API, if any.
---@return Frame? frame - The usable unit frame or nameplate, or nil when unavailable/forbidden.
local function getSafeNameplateFrame(nameplate)
	if not nameplate then
		return nil
	end

	if nameplate.UnitFrame and not nameplate.UnitFrame:IsForbidden() then
		return nameplate.UnitFrame
	end

	if not nameplate:IsForbidden() then
		return nameplate
	end

	return nil
end

--- Restore a tracked frame only if it still has the level assigned by this module.
---@param unit string Nameplate unit token.
---@param caster table Tracked caster state.
local function restoreCasterLevel(unit, caster)
	local plate = C_NamePlate.GetNamePlateForUnit(unit)
	local frame = getSafeNameplateFrame(plate)
	if plate ~= caster.plate or frame ~= caster.frame or not caster.lastApplied then return end
	if frame:GetFrameLevel() ~= caster.lastApplied then return end
	local success, errorMessage = pcall(frame.SetFrameLevel, frame, caster.originalLevel)
	if not success then
		log("unit=" .. tostring(unit) .. " failed to restore frame level: " .. tostring(errorMessage))
	end
end

--- Keep tracked casters above every non-casting nameplate and discard missing plates.
--- The game continually re-sorts nameplate levels; shifting all tracked levels together when a
--- non-caster catches up preserves their relative order and keeps the newest caster on top.
---@return nil
local function reconcileCasterLevels()
	if next(activeCasters) == nil then
		stopCastLiftTicker()
		return
	end

	local casterFrames = {}
	local lowestCasterLevel
	for unitTarget, caster in pairs(activeCasters) do
		local nameplate = C_NamePlate.GetNamePlateForUnit(unitTarget)
		local targetFrame = getSafeNameplateFrame(nameplate)
		if targetFrame and targetFrame == caster.frame and nameplate == caster.plate then
			casterFrames[targetFrame] = true
			if not lowestCasterLevel or caster.level < lowestCasterLevel then
				lowestCasterLevel = caster.level
			end
		else
			activeCasters[unitTarget] = nil
		end
	end

	if not lowestCasterLevel then
		stopCastLiftTicker()
		return
	end

	local highestOtherLevel = nil
	for _, nameplate in ipairs(C_NamePlate.GetNamePlates()) do
		local targetFrame = getSafeNameplateFrame(nameplate)
		if targetFrame and not casterFrames[targetFrame] then
			local frameLevel = targetFrame:GetFrameLevel()
			if not highestOtherLevel or frameLevel > highestOtherLevel then
				highestOtherLevel = frameLevel
			end
		end
	end

	if highestOtherLevel and highestOtherLevel >= lowestCasterLevel then
		local levelIncrease = highestOtherLevel - lowestCasterLevel + 1
		local adjusted = {}
		for _, caster in pairs(activeCasters) do
			if not adjusted[caster] then
				caster.level = caster.level + levelIncrease
				adjusted[caster] = true
			end
		end
		lastNameplateLevel = lastNameplateLevel + levelIncrease
	end
end

--- Reconcile desired levels, then apply them to the currently available caster frames.
--- SetFrameLevel is protected by pcall because frame availability/protection can change between
--- lookup and mutation; a single rejected update should not break event handling or the ticker.
---@return nil
local function applyCasterLevels()
	reconcileCasterLevels()

	for unitTarget, caster in pairs(activeCasters) do
		local nameplate = C_NamePlate.GetNamePlateForUnit(unitTarget)
		local targetFrame = getSafeNameplateFrame(nameplate)
		if targetFrame and targetFrame == caster.frame and nameplate == caster.plate then
			local currentLevel = targetFrame:GetFrameLevel()
			if currentLevel ~= caster.lastApplied then caster.originalLevel = currentLevel end
			local success, errorMessage = pcall(function()
				targetFrame:SetFrameLevel(caster.level)
			end)
			if success then
				caster.lastApplied = caster.level
			else
				log("unit=" .. tostring(unitTarget) .. " failed to set frame level: " .. tostring(errorMessage))
			end
		else
			if nameplate and nameplate:IsForbidden() then
				log("unit=" .. tostring(unitTarget) .. " nameplate is protected; skipping frame-level change")
			end
			-- Nameplate went away (unit died/left range) without a cast-stop event; stop tracking it.
			activeCasters[unitTarget] = nil
		end
	end

	if next(activeCasters) == nil then
		stopCastLiftTicker()
	end
end

--- Start the periodic reapplication ticker once, avoiding duplicate tickers.
---@return nil
local function startCastLiftTicker()
	if not castLiftTicker then
		castLiftTicker = C_Timer.NewTicker(castLiftTickerInterval, applyCasterLevels)
	end
end

--- Restore tracked levels and clear all cast-lift state.
function module:ResetCastLift()
	for unit, caster in pairs(activeCasters) do restoreCasterLevel(unit, caster) end
	lastNameplateLevel = 0
	activeCasters = {}
	stopCastLiftTicker()
end

--- Subscribe to the cast events owned by the enabled module.
function module:RegisterCastEvents()
	for _, event in ipairs(castStartEvents) do self:RegisterEvent(event, "OnCastStart") end
	for _, event in ipairs(castStopEvents) do self:RegisterEvent(event, "OnCastStop") end
	self:RegisterEvent("PLAYER_REGEN_ENABLED", "ResetCastLift")
end

--- Assign a high frame level to an enemy's nameplate while it is casting.
--- The first caster gets a large lift over its current level; later casters get consecutive levels,
--- making the most recently observed caster the topmost one without unnecessarily lifting all plates.
---@param unitTarget string - Unit token for the casting unit.
---@return nil
local function raiseCastingNameplate(unitTarget)
	if not isEnemyUnit(unitTarget) then
		return
	end

	local nameplate = C_NamePlate.GetNamePlateForUnit(unitTarget)
	local targetFrame = getSafeNameplateFrame(nameplate)
	if targetFrame then
		local currentLevel = targetFrame:GetFrameLevel()
		local caster = activeCasters[unitTarget]
		if caster and (caster.plate ~= nameplate or caster.frame ~= targetFrame) then caster = nil end
		-- Cast events can identify the same plate by multiple unit tokens.
		if not caster then
			for _, tracked in pairs(activeCasters) do
				if tracked.plate == nameplate and tracked.frame == targetFrame then
					caster = tracked
					break
				end
			end
		end
		if not caster then
			caster = { plate = nameplate, frame = targetFrame, originalLevel = currentLevel }
		end
		activeCasters[unitTarget] = caster
		if lastNameplateLevel == 0 then
			-- Starting off, we want to bump the first caster by a big amount so they're at the top:
			lastNameplateLevel = currentLevel + nameplateCastLift
		else
			-- But for every other, we 'll just take the last nameplate's level, and bump THAT so the newest is always highest:
			lastNameplateLevel = lastNameplateLevel + 1
		end

		log("unit=" .. tostring(unitTarget) .. " level=" .. tostring(lastNameplateLevel) .. " base=" .. tostring(nameplateCastLift))
		caster.level = lastNameplateLevel
		startCastLiftTicker()
		applyCasterLevels()
	else
		if nameplate and nameplate:IsForbidden() then
			log("unit=" .. tostring(unitTarget) .. " nameplate is protected; skipping raise")
		else
			log("unit=" .. tostring(unitTarget) .. " no nameplate")
		end
	end
end

--- Stop tracking a caster after its cast ends, fails, or is interrupted.
---@param unitTarget string - Unit token for the unit whose cast ended.
---@return nil
function module:StopTrackingCast(unitTarget)
	local caster = activeCasters[unitTarget]
	if caster then
		activeCasters[unitTarget] = nil
		local stillTracked = false
		for unit, other in pairs(activeCasters) do
			if other == caster then
				if C_NamePlate.GetNamePlateForUnit(unit) == caster.plate then
					stillTracked = true
				else
					activeCasters[unit] = nil
				end
			end
		end
		if not stillTracked then restoreCasterLevel(unitTarget, caster) end
		if next(activeCasters) == nil then
			stopCastLiftTicker()
		end
	end
end

--- Reconcile tracked caster levels when another nameplate becomes available.
---@param unitTarget string - Unit token whose nameplate was added.
---@return nil
function module:OnCastPlateAdded(unitTarget)
	if not db.profile.nameplates.raiseCastingNameplates or next(activeCasters) == nil then
		return
	end

	local nameplate = C_NamePlate.GetNamePlateForUnit(unitTarget)
	local targetFrame = getSafeNameplateFrame(nameplate)
	if not targetFrame then
		return
	end

	applyCasterLevels()
end

--- Handle a cast-start/update event and raise the enemy caster's nameplate.
--- The shared event handler filters non-enemies because the registered spellcast events include
--- friendly units as well as hostile ones.
---@param eventName string - Spellcast event name.
---@param unitTarget string - Unit token that started or updated a cast.
---@return nil
function module:OnCastStart(eventName, unitTarget)
	if not self:IsEnabled() or not db.profile.nameplates.raiseCastingNameplates then
		return
	end

	if not isEnemyUnit(unitTarget) then
		return
	end

	raiseCastingNameplate(unitTarget)
end

--- Handle cast-stop events by removing the unit from the active caster set.
---@param eventName string - Spellcast stop/failure/interruption event name.
---@param unitTarget string - Unit token whose cast stopped.
---@return nil
function module:OnCastStop(eventName, unitTarget)
	self:StopTrackingCast(unitTarget)
end
