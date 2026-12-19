local SmartHeal = {};
_G.PaladinSmartHeal = SmartHeal;

if not _G.SmartHealSafeBuffWrapped then
	_G.SmartHealSafeBuffWrapped = true;
	if type(_G.UnitBuff) == "function" then
		local origGlobalUnitBuff = _G.UnitBuff;
		_G.UnitBuff = function(unit, indexOrName, rank, filter)
			if unit == nil or indexOrName == nil then
				return nil;
			end
			return origGlobalUnitBuff(unit, indexOrName, rank, filter);
		end;
	end
	if type(_G.UnitDebuff) == "function" then
		local origGlobalUnitDebuff = _G.UnitDebuff;
		_G.UnitDebuff = function(unit, indexOrName, rank, filter)
			if unit == nil or indexOrName == nil then
				return nil;
			end
			return origGlobalUnitDebuff(unit, indexOrName, rank, filter);
		end;
	end
end

if not _G.SmartHealSafeHPWrapped then
	_G.SmartHealSafeHPWrapped = true;
	if ni and ni.unit and type(ni.unit.hp) == "function" then
		local origUnitHP = ni.unit.hp;
		ni.unit.hp = function(unit)
			if type(unit) ~= "string" or unit == "" then
				return 100;
			end
			return origUnitHP(unit);
		end;
	end
	if ni and ni.unit and type(ni.unit.hpraw) == "function" then
		local origUnitHPRaw = ni.unit.hpraw;
		ni.unit.hpraw = function(unit)
			if type(unit) ~= "string" or unit == "" then
				return 0, 0;
			end
			return origUnitHPRaw(unit);
		end;
	end
	if type(_G.UnitHealth) == "function" then
		local origGlobalUnitHealth = _G.UnitHealth;
		_G.UnitHealth = function(unit)
			if type(unit) ~= "string" or unit == "" then
				return 0;
			end
			return origGlobalUnitHealth(unit);
		end;
	end
end





-- Множители по режимам: меняются здесь без правки Holy_DarhangeR.lua
SmartHeal.Config = {
	party5 = {
		lightRatio = 0.72,      -- Свет небес, если польза (цель + Частицы) >= 72% базового хила
		noiseRatio = 0.65,      -- игнорируем царапины меньше 65% от Вспышки Света
		dangerHP = 8500,        -- абсолютный остаток ХП, ниже которого цель получает приоритет
		forceLightHP = 7000,    -- ниже этого остатка ХП Свет небес разрешён без порога оверхила
		ignoreIncoming = true,  -- в 5-ппл ты единственный хил
	},
	raid10 = {
		lightRatio = 0.82,
		noiseRatio = 0.75,
		dangerHP = 9500,
		forceLightHP = 7500,
		ignoreIncoming = false,
	},
	raid25 = {
		lightRatio = 0.95,
		noiseRatio = 0.85,
		dangerHP = 10500,
		forceLightHP = 8000,
		ignoreIncoming = false,
	},
	minIncomingFloor = 4500,    -- мелкий самохил ретрика/энха на ~3000 не вычитаем
	flashManaBonus = 900,       -- приоритет Вспышки, пока дыра меньше порога Света небес
	moveShockBonus = 5000,      -- приоритет Шока небес на бегу
};

-- Стартовая база (автоматически пересчитывается под любой сервер по COMBAT_LOG_EVENT_UNFILTERED)
SmartHeal.Stats = _G.SmartHealStats or {
	[48785] = 3800,  -- Вспышка Света
	[48821] = 4800,  -- Шок небес (кастомный ID)
	[48825] = 4800,  -- Шок небес (стандартный 3.3.5)
	[48782] = 11500, -- Свет небес
};
_G.SmartHealStats = SmartHeal.Stats;

function SmartHeal.InitTracker()
	if _G.SmartHealStatsFrame ~= nil then
		return;
	end
	local f = CreateFrame("Frame");
	f:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED");
	f:SetScript("OnEvent", function(_, _, _, subEvent, srcGUID, _, _, _, _, _, spellId, _, _, amount, _, _, critical)
		if subEvent == "SPELL_HEAL"
			and srcGUID == UnitGUID("player")
			and SmartHeal.Stats[spellId] ~= nil
			and amount ~= nil and amount > 1000 then
			local isCrit = (critical == 1 or critical == true);
			local base = isCrit and (amount / 1.5) or amount;
			local cur = SmartHeal.Stats[spellId];
			if base > cur * 1.45 or base < cur * 0.55 then
				SmartHeal.Stats[spellId] = base;
				else
				SmartHeal.Stats[spellId] = cur * 0.75 + base * 0.25;
			end
		end
	end);
	_G.SmartHealStatsFrame = f;
end

function SmartHeal.GetModeProfile()
	local raidCount = GetNumRaidMembers() or 0;
	if raidCount >= 18 then
		return SmartHeal.Config.raid25;
		elseif raidCount > 5 then
		return SmartHeal.Config.raid10;
	end
	return SmartHeal.Config.party5;
end

SmartHeal.Blacklist = {};
SmartHeal.LastHP = {};

function SmartHeal.MarkFailed(unit, ttl)
	if not unit then
		return;
	end
	local guid = UnitGUID(unit);
	if guid then
		SmartHeal.Blacklist[guid] = GetTime() + (ttl or 1.5);
	end
end

function SmartHeal.IsBlocked(unit)
	local guid = unit and UnitGUID(unit) or nil;
	if not guid then
		return false;
	end
	local exp = SmartHeal.Blacklist[guid];
	if exp and exp > GetTime() then
		return true;
	end
	SmartHeal.Blacklist[guid] = nil;
	return false;
end

function SmartHeal.GetPredictedExtra(unit, hpNow, flashPower, isTank)
	local now = GetTime();
	local guid = UnitGUID(unit);
	local extra = 0;
	
	-- 1) Упреждение по срыву агро на не-танке
	if not isTank then
		local threat = UnitThreatSituation(unit) or 0;
		if threat >= 2 then
			extra = extra + (flashPower * 0.85);
		end
	end
	
	-- 2) Прогноз по недавнему падению ХП между тиками (окно 1.5 сек)
	if guid then
		local prev = SmartHeal.LastHP[guid];
		if prev then
			local dt = now - prev.t;
			if dt >= 0.15 and dt <= 1.5 then
				local lost = prev.hp - hpNow;
				if lost > 0 then
					local perSec = lost / dt;
					extra = extra + math.min(perSec * 0.8, flashPower * 1.2);
				end
			end
			if dt >= 0.25 then
				prev.hp = hpNow;
				prev.t = now;
			end
			else
			SmartHeal.LastHP[guid] = { hp = hpNow, t = now };
		end
	end
	
	return extra;
end

function SmartHeal.Pick(opts)
	SmartHeal.InitTracker();
	if not opts or not ni or not ni.members then
		return nil, nil;
	end
	
	local cfg = SmartHeal.GetModeProfile();
	local stats = SmartHeal.Stats;
	local shockId = opts.shockSpellId or 48825;
	local movingNow = opts.movingNow == true;
	local shockReady = opts.shockReady == true;
	local flashOn = opts.flashOn == true;
	local lightOn = opts.lightOn == true;
	local incomingFn = opts.incomingFn;
	
	local flashPower = stats[48785] or 3800;
	local shockPower = stats[shockId] or stats[48825] or 4800;
	local lightPower = stats[48782] or 11500;
	
	local function ValidIncoming(u)
		if cfg.ignoreIncoming or not incomingFn then
			return 0;
		end
		local inc = incomingFn(u) or 0;
		if inc < SmartHeal.Config.minIncomingFloor then
			return 0;
		end
		return inc;
	end
	
	-- Собираем реальный дефицит на целях с нашими Частицами (53563 и 160428)
	local beaconName = GetSpellInfo(53563);
	local faithName = GetSpellInfo(160428);
	local beaconDeficitTotal = 0;
	local beaconGuids = {};
	
	for i = 1, #ni.members do
		local m = ni.members[i];
		if m and m.unit and ni.unit.exists(m.unit)
			and UnitIsDeadOrGhost(m.unit) ~= 1
			and UnitIsPlayer(m.unit) == 1 then
			local hasB = (beaconName ~= nil and ni.unit.buff(m.unit, beaconName, "player") ~= nil)
			or (faithName ~= nil and ni.unit.buff(m.unit, faithName, "player") ~= nil);
			if hasB then
				local miss = (UnitHealthMax(m.unit) or 0) - (UnitHealth(m.unit) or 0) - ValidIncoming(m.unit);
				if miss > 0 then
					beaconDeficitTotal = beaconDeficitTotal + miss;
				end
				local g = UnitGUID(m.unit);
				if g then
					beaconGuids[g] = true;
				end
			end
		end
	end
	
	local iolName1 = GetSpellInfo(54149);
	local iolName2 = GetSpellInfo(53672);
	local instantFlashProc = (ni.player.buff(54149) ~= nil)
	or (ni.player.buff(53672) ~= nil)
	or (iolName1 ~= nil and ni.player.buff(iolName1) ~= nil)
	or (iolName2 ~= nil and ni.player.buff(iolName2) ~= nil);
	
	-- Ищем живого игрока без Частиц с любой потерей ХП в радиусе 8 ярдов (сплэш Символа Света небес) от носителя Частицы
	local function HasSplashCandidateNear(anchorUnit)
		for i = 1, #ni.members do
			local c = ni.members[i];
			if c and c.unit and c.range
				and ni.unit.exists(c.unit)
				and UnitIsDeadOrGhost(c.unit) ~= 1
				and UnitIsPlayer(c.unit) == 1
				and (not SmartHeal.IsBlocked(c.unit)) then
				local cg = UnitGUID(c.unit);
				if not (cg and beaconGuids[cg])
					and (ni.unit.distance(anchorUnit, c.unit) or 99) <= 8 then
					local cMiss = (UnitHealthMax(c.unit) or 0) - (UnitHealth(c.unit) or 0) - ValidIncoming(c.unit);
					if cMiss > 0 then
						return true;
					end
				end
			end
		end
		return false;
	end
	
	local bestSpell, bestUnit, bestScore = nil, nil, 0;
	local lightGate = lightPower * cfg.lightRatio;
	
	for i = 1, #ni.members do
		local m = ni.members[i];
		if m and m.unit and m.range
			and ni.unit.exists(m.unit)
			and UnitIsDeadOrGhost(m.unit) ~= 1
			and UnitIsPlayer(m.unit) == 1
			and (not SmartHeal.IsBlocked(m.unit)) then
			local hpNow = UnitHealth(m.unit) or 0;
			local hpMax = UnitHealthMax(m.unit) or 1;
			local rawNeed = hpMax - hpNow - ValidIncoming(m.unit);
			local g = UnitGUID(m.unit);
			local skipBeaconDirect = (g and beaconGuids[g])
			and (opts.tankCritical ~= true)
			and HasSplashCandidateNear(m.unit);
			
			if rawNeed > 0 and (not skipBeaconDirect) then
				local isTankUnit = (opts.tankUnit ~= nil and UnitIsUnit(m.unit, opts.tankUnit) == 1)
				or (opts.offTankUnit ~= nil and UnitIsUnit(m.unit, opts.offTankUnit) == 1);
				local need = rawNeed + SmartHeal.GetPredictedExtra(m.unit, hpNow, flashPower, isTankUnit);
				local spillNeed = (g and beaconGuids[g]) and 0 or beaconDeficitTotal;
				local totalNeed = need + spillNeed;
				
				
				if lightOn and (not movingNow)
					and ni.spell.valid(m.unit, 48782, false, true, true) then
					local glyphBonus = 0;
					local glyphHits = 0;
					for k = 1, #ni.members do
						local s = ni.members[k];
						if s and s.unit and ni.unit.exists(s.unit)
							and UnitIsDeadOrGhost(s.unit) ~= 1
							and UnitIsPlayer(s.unit) == 1
							and (not UnitIsUnit(s.unit, m.unit))
							and (ni.unit.distance(m.unit, s.unit) or 99) <= 8 then
							local sMiss = (UnitHealthMax(s.unit) or 0) - (UnitHealth(s.unit) or 0) - ValidIncoming(s.unit);
							if sMiss > 0 and glyphHits < 5 then
								glyphHits = glyphHits + 1;
								glyphBonus = glyphBonus + math.min(sMiss, lightPower * 0.10);
							end
						end
					end
					local effLight = math.min(need, lightPower) + math.min(spillNeed, lightPower) + glyphBonus;
					if totalNeed >= lightGate then
						local score = effLight;
						if score > bestScore then
							bestScore = score;
							bestSpell = 48782;
							bestUnit = m.unit;
						end
					end
					
					
					if flashOn and ((not movingNow) or instantFlashProc)
						and ni.spell.valid(m.unit, 48785, false, true, true) then
						local effFlash = math.min(need, flashPower) + math.min(spillNeed, flashPower);
						local manaBonus = (totalNeed < lightGate) and SmartHeal.Config.flashManaBonus or 0;
						local moveProcBonus = (movingNow and instantFlashProc) and (SmartHeal.Config.moveShockBonus - 500) or 0;
						local score = effFlash + manaBonus + moveProcBonus;
						if score > bestScore then
							bestScore = score;
							bestSpell = 48785;
							bestUnit = m.unit;
						end
					end
					
				end
				
				if flashOn and ((not movingNow) or instantFlashProc)
					and ni.spell.valid(m.unit, 48785, false, true, true) then
					local effFlash = math.min(need, flashPower) + math.min(spillNeed, flashPower);
					local manaBonus = (need + spillNeed < lightGate) and SmartHeal.Config.flashManaBonus or 0;
					local moveProcBonus = (movingNow and instantFlashProc) and (SmartHeal.Config.moveShockBonus - 500) or 0;
					local score = effFlash + manaBonus + moveProcBonus;
					if score > bestScore then
						bestScore = score;
						bestSpell = 48785;
						bestUnit = m.unit;
					end
				end
				
				
				if shockReady
					and ni.spell.valid(m.unit, shockId, false, true, true) then
					local aoeShockBonus = 0;
					local aoeInjured = 0;
					for j = 1, #ni.members do
						local a = ni.members[j];
						if a and a.unit and ni.unit.exists(a.unit)
							and UnitIsDeadOrGhost(a.unit) ~= 1
							and UnitIsPlayer(a.unit) == 1
							and (not UnitIsUnit(a.unit, m.unit))
							and (ni.unit.distance(m.unit, a.unit) or 99) <= 15 then
							local aMiss = (UnitHealthMax(a.unit) or 0) - (UnitHealth(a.unit) or 0) - ValidIncoming(a.unit);
							if aMiss >= (shockPower * 0.30) and aoeInjured < 5 then
								aoeInjured = aoeInjured + 1;
								aoeShockBonus = aoeShockBonus + math.min(aMiss, shockPower * 0.50);
							end
						end
					end
					local chargesNow = opts.shockCharges or 2;
					local keepLastCharge = (chargesNow <= 1) and (not movingNow)
					and (need < shockPower * 0.70) and (aoeInjured < 2);
					if not keepLastCharge then
						local effShock = math.min(need, shockPower) + math.min(spillNeed, shockPower) + aoeShockBonus;
						local moveBonus = movingNow and SmartHeal.Config.moveShockBonus or 0;
						local score = effShock + moveBonus;
						if score > bestScore then
							bestScore = score;
							bestSpell = shockId;
							bestUnit = m.unit;
						end
					end
				end
			end
		end
	end
	
	return bestSpell, bestUnit;
end

SmartHeal.NeverDispel = {
	[30108] = true, -- Нестабильное колдовство
	[47843] = true, -- Нестабильное колдовство (макс. ранг 3.3.5)
	[48160] = true, -- Прикосновение вампира
};

-- Максимальный приоритет (+20): корни, страхи и срочные дебаффы (из ROOT_SPELLS)
_G.SmartHolyRootSpells = {
	[339] = true, [1062] = true, [5195] = true, [5196] = true,
	[9852] = true, [9853] = true, [26989] = true, [53308] = true,
	[122] = true, [865] = true, [6131] = true, [10230] = true,
	[27088] = true, [42917] = true, [33395] = true, [50245] = true,
	[53544] = true, [53545] = true, [53546] = true, [53547] = true,
	[53548] = true, [87324] = true, [190248] = true, [59085] = true,
};

-- Высокий приоритет (+15): аффиксы и опасные ДоТы
_G.SmartHolyAffixSpells = {
	[83610] = true, -- Мучительный
};

function SmartHeal.RunFastCleanse(fcSpell, mtU, tU, otU, bDB)
	local roots = _G.SmartHolyRootSpells;
	local affixes = _G.SmartHolyAffixSpells;
	local fastId = fcSpell or 190610;
	local fastName = GetSpellInfo(fastId) or "Быстрое очищение";
	local inCombat = (UnitAffectingCombat("player") == 1 or UnitAffectingCombat("player") == true);
	if not inCombat then
		return false;
	end
	local start, dur = GetSpellCooldown(fastName);
	if start == nil then
		start, dur = GetSpellCooldown(fastId);
	end
	if start ~= nil and start > 0 and dur ~= nil and dur > 1.5 then
		return false;
	end
	local usable, noMana = IsUsableSpell(fastName);
	if noMana then
		return false;
	end
	
	local _, instTypeClean = IsInInstance();
	local allowCurse = (instTypeClean ~= "arena");
	local bestU, bestS = nil, 0;
	for i = 1, #ni.members do
		local cm = ni.members[i];
		local u = cm and cm.range and cm.unit or nil;
		if u ~= nil and ni.unit.exists(u)
			and UnitIsDeadOrGhost(u) ~= 1
			and UnitIsPlayer(u) == 1
			and (ni.spell.valid(u, 4987, false, true, true) or ni.spell.valid(u, fastId, false, true, true)) then
			local blocked, score = false, 0;
			for d = 1, 40 do
				local dName, _, _, dType, _, _, _, _, _, _, dId = UnitDebuff(u, d);
				if not dName then break; end
				if dId ~= nil and (SmartHeal.NeverDispel[dId] or (bDB and bDB.noDispelDebuffs and bDB.noDispelDebuffs[dId])) then
					blocked = true;
					break;
				end
				if dType == "Magic" or dType == "Poison" or dType == "Disease" or (allowCurse and dType == "Curse") then
					score = score + 1;
					local preCleanseHit = false;
					if dId ~= nil and bDB and bDB.preCleanseBeforeCast then
						for _, dMap in pairs(bDB.preCleanseBeforeCast) do
							if type(dMap) == "table" and dMap[dId] then
								preCleanseHit = true;
								break;
							end
						end
					end
					if preCleanseHit then
						score = score + 25;
						elseif dId ~= nil and ((roots and roots[dId]) or (bDB and bDB.webRootDebuffs and bDB.webRootDebuffs[dId])) then
						score = score + 20;
						elseif dId ~= nil and affixes and affixes[dId] then
						score = score + 15;
					end
				end
			end
			if (not blocked) and score > 0 then
				if (mtU ~= nil and UnitIsUnit(u, mtU) == 1)
					or (tU ~= nil and UnitIsUnit(u, tU) == 1)
					or (otU ~= nil and UnitIsUnit(u, otU) == 1) then
					score = score + 10;
					elseif UnitIsUnit(u, "player") == 1 then
					score = score + 5;
				end
				if score > bestS then
					bestS = score;
					bestU = u;
				end
			end
		end
	end
	if bestU ~= nil then
		if ni and ni.spell and ni.spell.cast then
			ni.spell.cast(fastId, bestU);
		end
		if CastSpellByName then
			CastSpellByName(fastName, bestU);
		end
		return true;
	end
	
	return false;
end


SmartHeal.DispelSeen = SmartHeal.DispelSeen or {};

function SmartHeal.PickSplitDispel(useFast, useNormal, bDB)
	local fStart, fDur = GetSpellCooldown(190610);
	if fStart == nil then
		local fName = GetSpellInfo(190610);
		if fName ~= nil then
			fStart, fDur = GetSpellCooldown(fName);
		end
	end
	local fastReadyNow = (useFast == true) or (fStart ~= nil and (fStart == 0 or (fDur or 0) <= 1.5));
	useFast = fastReadyNow;
	if not (useFast or useNormal) then
		return false;
	end
	local db = bDB or _G.PaladinBossDB;
	local dispelUnit, dispelSpell = nil, nil;
	if BossHelper and BossHelper.GetPreCleanseTarget then
		dispelUnit = BossHelper.GetPreCleanseTarget();
		if dispelUnit ~= nil then
			dispelSpell = useFast and 190610 or (useNormal and 4987 or nil);
		end
	end
	for i = 1, #ni.members do
		local m = ni.members[i];
		if dispelUnit == nil and m and m.unit and m.range
			and ni.unit.exists(m.unit) and UnitIsDeadOrGhost(m.unit) ~= 1
			and UnitIsPlayer(m.unit) == 1
			and ni.spell.valid(m.unit, 4987, false, true, true) then
			local blocked, hasFastType, hasCurse = false, false, false;
			for d = 1, 40 do
				local dName, _, _, _, dType, _, _, _, _, _, dId = UnitDebuff(m.unit, d);
				if not dName then break; end
				if dId ~= nil and ((SmartHeal.NeverDispel and SmartHeal.NeverDispel[dId]) or (db and db.noDispelDebuffs and db.noDispelDebuffs[dId])) then
					blocked = true;
					break;
				end
				if dType == "Magic" or dType == "Poison" or dType == "Disease" then
					hasFastType = true;
					elseif dType == "Curse" then
					hasCurse = true;
				end
			end
			if not blocked then
				if hasFastType and useFast then
					dispelUnit = m.unit;
					dispelSpell = 190610;
					elseif (hasFastType or hasCurse) and useNormal then
					dispelUnit = m.unit;
					dispelSpell = 4987;
				end
			end
		end
	end
	if dispelUnit ~= nil and dispelSpell ~= nil then
		local now = GetTime();
		local guid = UnitGUID(dispelUnit);
		if guid ~= nil then
			local rec = SmartHeal.DispelSeen[guid];
			if type(rec) ~= "table" or (now - rec.t) > 30 then
				SmartHeal.DispelSeen[guid] = {
					t = now,
					delay = 0.25 + (math.random() * 0.40),
				};
				return false;
			end
			if (now - rec.t) < rec.delay then
				return false;
			end
			SmartHeal.DispelSeen[guid] = nil;
		end
		ni.spell.cast(dispelSpell, dispelUnit);
		return true;
	end
	return false;
	
end

function SmartHeal.PickBeaconAnchorTarget(anchorTank, spell, opts)
	opts = opts or {};
	local clusterR = tonumber(opts.clusterR) or 8;
	local playerHasFaith = opts.playerHasFaith == true;
	local allowTankDirect = opts.allowTankDirect == true;
	local preferMostDamaged = opts.preferMostDamaged == true;
	local lightName = GetSpellInfo(53563);
	local faithName = GetSpellInfo(160428) or "Частица Веры";
	local function hasMyBuff(u, id, name)
		if not u or not ni.unit.exists(u) then return false; end
		if name and ni.unit.buff(u, name, "player") ~= nil then return true; end
		for i = 1, 40 do
			local n, _, _, _, _, _, _, caster, _, _, bid = UnitBuff(u, i);
			if not n then break; end
			if caster == "player" and (bid == id or (name and n == name)) then return true; end
		end
		return false;
	end
	local function hasMyBeaconAny(u)
		return hasMyBuff(u, 53563, lightName) or hasMyBuff(u, 160428, faithName);
	end
	if not anchorTank or not ni.unit.exists(anchorTank) then return nil; end
	if not hasMyBuff(anchorTank, 53563, lightName) then return nil; end
	local best, bestScore = nil, -1;
	for i = 1, #ni.members do
		local m = ni.members[i];
		if m and m.unit and m.range and ni.unit.exists(m.unit)
			and UnitIsDeadOrGhost(m.unit) ~= 1
			and not UnitIsUnit(m.unit, anchorTank)
			and not hasMyBeaconAny(m.unit)
			and (ni.unit.distance(anchorTank, m.unit) or 99) <= clusterR
			and (spell == nil or ni.spell.valid(m.unit, spell, false, true, true)) then
			local hp = (ni.unit.hp(m.unit) or 100);
			local miss = (UnitHealthMax(m.unit) or 0) - (UnitHealth(m.unit) or 0);
			local score = miss;
			if preferMostDamaged then score = (100 - hp) * 1000 + miss; end
			if score > bestScore then
				bestScore = score;
				best = m.unit;
			end
		end
	end
	if best ~= nil then return best; end
	if not playerHasFaith and ni.unit.exists("player")
		and (spell == nil or ni.spell.valid("player", spell, false, true, true)) then
		return "player";
	end
	if allowTankDirect and (spell == nil or ni.spell.valid(anchorTank, spell, false, true, true)) then
		return anchorTank;
	end
	return nil;
end

function SmartHeal.CastBeaconSplashProxy(anchorTank, spell, opts)
	opts = opts or {};
	local glyphRadius = tonumber(opts.glyphRadius) or 8;
	local nearbyRadius = tonumber(opts.nearbyRadius) or 40;
	local spellName = GetSpellInfo(53563);
	local faithName = GetSpellInfo(160428) or "Частица веры";
	local function hasBeacon(u)
		if not u or not ni.unit.exists(u) then return false; end
		if spellName and ni.unit.buff(u, spellName, "player") ~= nil then return true; end
		if faithName and ni.unit.buff(u, faithName, "player") ~= nil then return true; end
		for i = 1, 40 do
			local n, _, _, _, _, _, _, caster, _, _, id = UnitBuff(u, i);
			if not n then break; end
			if caster == "player" and (id == 53563 or id == 160428 or n == spellName or n == faithName) then return true; end
		end
		return false;
	end
	if not anchorTank or not ni.unit.exists(anchorTank) or UnitIsDeadOrGhost(anchorTank) == 1 then
		return nil;
	end
	if hasBeacon(anchorTank) ~= true then return nil; end
	local glyphOn = ni.player.hasglyph and ni.player.hasglyph(57947) and true or false;
	local best, bestScore = nil, -1;
	for i = 1, #ni.members do
		local m = ni.members[i];
		if m and m.unit and m.range and ni.unit.exists(m.unit)
			and UnitIsDeadOrGhost(m.unit) ~= 1
			and UnitIsPlayer(m.unit) == 1
			and not UnitIsUnit(m.unit, anchorTank)
			and not hasBeacon(m.unit)
			and ni.spell.valid(m.unit, spell, false, true, true) then
			local dTank = ni.unit.distance(anchorTank, m.unit) or 99;
			local dMe = ni.unit.distance("player", m.unit) or 99;
			if dTank <= glyphRadius or dMe <= nearbyRadius then
				local score = 100 - dTank;
				if dTank > glyphRadius then score = score - 100; end
				if m.class == "ROGUE" or m.class == "WARRIOR" or m.class == "DEATHKNIGHT"
					or m.class == "DRUID" or m.class == "PALADIN" or m.class == "SHAMAN" then
					score = score + 80;
				end
				if glyphOn and dTank <= glyphRadius then score = score + 250; end
				if score > bestScore then
					best, bestScore = m.unit, score;
				end
			end
		end
	end
	local castFn = opts.castFn;
	local target = best;
	if target == nil and ni.unit.exists("player") and not hasBeacon("player")
		and not UnitIsUnit("player", anchorTank)
		and ni.spell.valid("player", spell, false, true, true) then
		target = "player";
	end
	if target == nil then return false; end
	if castFn ~= nil then
		if castFn(spell, target) then return true; end
		return false;
	end
	ni.spell.cast(spell, target);
	return true;
end

function SmartHeal.CanJudgeEnemy(enemyUnit, tankU)
	if type(enemyUnit) ~= "string" or enemyUnit == ""
		or UnitExists(enemyUnit) ~= 1
		or UnitCanAttack("player", enemyUnit) ~= 1
		or UnitIsDeadOrGhost(enemyUnit) == 1 then
		return false;
	end

	local enemyInCombat = (UnitAffectingCombat(enemyUnit) == 1 or UnitAffectingCombat(enemyUnit) == true);
	if not enemyInCombat then
		return false;
	end
	if tankU ~= nil and UnitExists(tankU) == 1 then
		local tankInCombat = (UnitAffectingCombat(tankU) == 1 or UnitAffectingCombat(tankU) == true);
		if not tankInCombat then
			return false;
		end
		if UnitDetailedThreatSituation then
			local isTanking, status, threatPct = UnitDetailedThreatSituation(tankU, enemyUnit);
			local hasTankThreat = (isTanking == 1 or isTanking == true)
				or ((status or 0) >= 1)
				or ((threatPct or 0) > 0);
			if not hasTankThreat then
				return false;
			end
		end
	end
	return true;
end

return SmartHeal;

