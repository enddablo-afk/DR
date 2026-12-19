local data = ni.utils.require("DarhangeR");
local popup_shown = false;
local enemies = { };
local build = select(4, GetBuildInfo());
local level = UnitLevel("player");
local _mOk, _mTmp = pcall(ni.utils.require, "Paladin_BossDB");
bossDB = (_mOk and type(_mTmp) == "table") and _mTmp or {};
if _mOk and type(_mTmp) == "table" then
	print("|cff00ff00[OK]|r Paladin_BossDB успешно загружен!");
	else
	print("|cffff0000[ОШИБКА]|r Paladin_BossDB НЕ загружен: " .. tostring(_mTmp));
end
_G.PaladinBossDB = bossDB;
bossHelper = PaladinBossHelper or {};
if type(ni.utils.require) == "function" then
	local r1 = ni.utils.require("Paladin_BossHelper");
	if type(r1) == "table" then bossHelper = r1; end
end
raidControl = RaidControlHelper or {};
if type(ni.utils.require) == "function" then
	local r2 = ni.utils.require("RaidControl_Helper");
	if type(r2) == "table" then raidControl = r2; end
end
smartHeal = _G.PaladinSmartHeal;
if type(ni.utils.require) == "function" then
	local _shOk, r3 = pcall(ni.utils.require, "Paladin_SmartHeal");
	if _shOk and type(r3) == "table" then
		smartHeal = r3;
		_G.PaladinSmartHeal = r3;
		print("|cff00ff00[OK]|r Paladin_SmartHeal успешно загружен!");
		else
		print("|cffff0000[ОШИБКА]|r Paladin_SmartHeal НЕ загружен: " .. tostring(r3));
	end
end
_mOk, _mTmp = nil, nil;

auraBySpell = bossDB.auraBySpell or {};
massSaveCasts = bossDB.massSaveCasts or {};
forceInterruptCasts = bossDB.forceInterruptCasts or {};
webRootDebuffs = bossDB.webRootDebuffs or {};
noDispelDebuffs = bossDB.noDispelDebuffs or {};
noHealDebuffs = bossDB.noHealDebuffs or {};
overhealDebuffs = bossDB.overhealDebuffs or {};

print("|cff00ffff[DIAG]|r DB=" .. tostring(type(bossDB))
    .. " Helper=" .. tostring(type(bossHelper))
    .. " GetRaidTanks=" .. tostring(bossHelper and bossHelper.GetRaidTanks ~= nil)
    .. " IsTankOverhealBoss=" .. tostring(bossHelper and bossHelper.IsTankOverhealBoss ~= nil)
.. " RC=" .. tostring(type(raidControl)));


local heavyHitTime = 0;
local lastTankGUID = nil;
local tankHistTime = 0;
local unitDmgHist = { };
local tankHistHP = 0;

-- ===== Interrupt whitelist (EDIT THIS LIST) ==============================
-- Only enemy casts/channels listed here are interrupted (Rebuke -> HoJ).
-- Add spell names exactly as shown on the enemy cast bar (ru/en) or spell IDs.
-- Empty / spell not listed => no interrupt at all.
local InterruptWhitelist = {
	["Чародейская стрела"] = true,
	-- [12345] = true,
};

local REBUKE_SPELL = 160417; -- Укор (melee, off-GCD interrupt)
local HOJ_SPELL = 10308;     -- Молот правосудия (10y, uses the GCD)
local interruptLastTry = 0;
local interruptLastGUID = nil;
local interruptLastSpell = nil;
local interruptLastAt = 0;
-- local tankUnit, focusUnit, beaconTank, tDtps, tMissing, tCur, tankHP, tankCritical, tankHeavy, tankHealReduced;
-- =========================================================================

if build == 30300 and level == 80 and data then
	local items = {
		settingsfile = "DarhangeR_HolyPaladin.xml",
		{ type = "title", text = "Holy Paladin by |c0000CED1DarhangeR" },
		{ type = "separator" },
		{ type = "title", text = "Data File v. |cff00C957"..data.version() },
		{ type = "separator" },
		{ type = "title", text = "|cffFFFF00Main Settings" },
		{ type = "separator" },	
		{ type = "title", text = "|cffFFFF00Group Mode (Healing thresholds)|r", tooltip = "Auto: raid set inside a raid instance or raid group, party set in a 5-man dungeon / party. Party and Raid force one set. Party values are edited on the page 'Healing settings (Party / 5-man)' and saved under separate keys." },
		{ type = "dropdown", menu = {
			{ selected = true, value = "auto", text = "Auto (detect)" },
			{ selected = false, value = "party", text = "Party / 5-man (keys)" },
			{ selected = false, value = "raid", text = "Raid (10-25)" },
		}, key = "groupmode" },
		{ type = "separator" },
		{ type = "entry", text = "\124T"..data.paladin.pleaIcon()..":26:26\124t Divine Plea", tooltip = "Use spell when player mana < %", enabled = true, value = 85, key = "plea" },
		{ type = "entry", text = "\124T"..data.paladin.illumIcon()..":26:26\124t Divine Illumination", tooltip = "Use spell when player mana < %", enabled = true, value = 35, key = "illumination" },	
		{ type = "entry", text = "\124T"..data.paladin.aveWrathIcon()..":26:26\124t Avenging Wrath", tooltip = "Use spell when enabled", enabled = true, key = "aven" },		
		{ type = "entry", text = "\124T"..data.debugIcon()..":26:26\124t Debug Printing", tooltip = "Enable for debug if you have problems", enabled = false, key = "Debug" },	
		{ type = "separator" },
		{ type = "page", number = 1, text = "|cff00C957Defensive Settings" },
		{ type = "separator" },
		{ type = "entry", text = "\124T"..data.paladin.divinePrIcon()..":26:26\124t Divine Protection", tooltip = "Use spell when player HP < %", enabled = true, value = 35, key = "divprot" },
		{ type = "entry", text = "\124T"..data.paladin.divinePrIcon()..":26:26\124t Divine Shield (642)", tooltip = "Smart bubble: cast when death is likely (Lay on Hands on cooldown / Forbearance and HP < 35, or HP < 45 under heavy damage while the tank or two allies are critical). Off the GCD, healing continues the same tick.", enabled = true, key = "divshield" },
		{ type = "entry", text = "\124T"..data.stoneIcon()..":26:26\124t Healthstone", tooltip = "Use Warlock Healthstone (if you have) when player HP < %", enabled = true, value = 35, key = "healthstoneuse" },
		{ type = "entry", text = "\124T"..data.hpotionIcon()..":26:26\124t Heal Potion", tooltip = "Use Heal Potions (if you have) when player HP < %",  enabled = true, value = 30, key = "healpotionuse" },
		{ type = "entry", text = "\124T"..data.mpotionIcon()..":26:26\124t Mana Potion", tooltip = "Use Mana Potions (if you have) when player mana < %", enabled = true, value = 25, key = "manapotionuse" },
		{ type = "separator" },
		{ type = "page", number = 2, text = "|cff95f900CD's and important spells" },
		{ type = "separator" },
		{ type = "entry", text = "\124T"..data.paladin.exorIcon()..":26:26\124t Exorcism", tooltip = "Use spell when player mana > 75%", enabled = false, key = "exorc" },
		{ type = "entry", text = "\124T"..data.paladin.hamWraIcon()..":26:26\124t Hammer of Wrath", tooltip = "Auto check ''execute'' target in this spell range and use it.", enabled = false, key = "masswrath" },		
		{ type = "entry", text = "\124T"..data.paladin.masteryIcon()..":26:26\124t Aura Mastery", tooltip = "Enable spell", enabled = true, key = "auramastery" },
		{ type = "entry", text = "Aura Mastery (Members HP)", tooltip = "Use spell when member HP < %", value = 30, key = "auramasteryhp" },
		{ type = "entry", text = "Aura Mastery (Members Count)", tooltip = "Use spell when member count in Party/Raid have low hp", value = 4, key = "auramasterycount" },
		{ type = "entry", text = "\124T"..data.paladin.handSacrIcon()..":26:26\124t Hand of Sacrifice (Member)", tooltip = "Use spell when member HP < %", enabled = true, value = 25, key = "handsacrifice" },
		{ type = "entry", text = "\124T"..data.paladin.handSalIcon()..":26:26\124t Hand of Salvation (Member)", tooltip = "Auto check member agro and use spell", enabled = true, key = "salva" },
		{ type = "entry", text = "\124T"..data.paladin.handProIcon()..":26:26\124t Hand of Protection (Member)", tooltip = "Use spell when member HP < %. Work only on caster clases", enabled = true, value = 20, key = "handofprot" },
		{ type = "entry", text = "\124T"..data.paladin.turnIcon()..":26:26\124t Turn Evil (Auto Use)", tooltip = "Auto check and use spell on proper enemies", enabled = false, key = "turn" },	
		{ type = "entry", text = "\124T"..data.controlIcon()..":26:26\124t Auto Control (Member)", tooltip = "Auto check and control member if he mindcontrolled or etc.", enabled = true, key = "control" },		
		{ type = "separator" },
		{ type = "title", text = "Dispel" },
		{ type = "separator" },
		{ type = "entry", text = "\124T"..data.paladin.cleanIcon()..":26:26\124t Cleanse (Member)", tooltip = "Auto dispel debuffs from members", enabled = true, key = "cleans" },
		{ type = "entry", text = "\124T"..data.paladin.handFreeIcon()..":26:26\124t Hand of Freedom (Member)", tooltip = "Auto cast on member when he have criteria for spell", enabled = true, key = "freedom" },
		{ type = "separator" },
		{ type = "page", number = 3, text = "|cff95f900Healing settings (Raid 10-25)" },
		{ type = "separator" },
	};
	-- Healing thresholds: two saved sets. Base keys = raid (10-25), "<key>_p" = party / 5-man.
	-- The "groupmode" dropdown (Auto by default) decides which set GetSetting() resolves.
	local healDefs = {
		{ key = "noncombatheal", text = "Non Combat Healing", tooltip = "Heal members after fight when HP < %", enabled = true, value = 95, pvalue = 95 },
		{ key = "layhands", text = "\124T"..data.paladin.layIcon()..":26:26\124t Lay on Hands", tooltip = "Emergency heal when member HP < %", enabled = true, value = 20, pvalue = 20 },
		{ key = "shock", text = "\124T"..data.paladin.hsockIcon()..":26:26\124t Holy Shock", tooltip = "Use spell when member HP < % / AoE healing", enabled = true, value = 90, pvalue = 90 },
		{ key = "flash", text = "\124T"..data.paladin.flashIcon()..":26:26\124t Flash of Light", tooltip = "Use spell when member HP < %", enabled = true, value = 85, pvalue = 90 },
		{ key = "light", text = "\124T"..data.paladin.lightIcon()..":26:26\124t Holy Light", tooltip = "Use spell when member HP < %", enabled = true, value = 65, pvalue = 80 },
		{ key = "judgement", text = "\124T"..select(3, GetSpellInfo(20271))..":26:26\124t Judgement of Light", tooltip = "Keep the debuff up when player mana < %", enabled = true, value = 90, pvalue = 90 },
		{ key = "overheal", text = "\124T"..data.paladin.lightIcon()..":26:26\124t Anti-Overheal", tooltip = "Stop casting Holy Light when target HP > %", enabled = true, value = 90, pvalue = 95 },
		{ key = "overlook", text = "\124T"..data.paladin.lightIcon()..":26:26\124t Anti-Overheal (Cancel Window)", tooltip = "Cancel Holy Light only in the last N seconds and subtract incoming DTPS * N from the prediction (precast window is doubled)", value = 0.3, pvalue = 0.3 },
		{ key = "beaconpct", text = "\124T"..data.paladin.lightIcon()..":26:26\124t Beacon Safe HP %", tooltip = "Do not redirect Holy Light through Beacon when tank HP < %", value = 35, pvalue = 45 },
		{ key = "beaconredir", text = "Beacon Redirect (Member HP %)", tooltip = "Redirect Holy Light through Beacon only to members below this HP %", value = 95, pvalue = 90 },
		{ key = "beaconcluster", text = "Beacon Redirect (Cluster Weight)", tooltip = "Score weight for each wounded member stacked around the redirect target", value = 1400, pvalue = 1400 },
		{ key = "beacondtps", text = "Beacon Redirect (DTPS Weight)", tooltip = "Score weight for incoming damage per second on the redirect target", value = 0.5, pvalue = 0.5 },
		{ key = "clusterradius", text = "Cluster Radius", tooltip = "Radius used to find clustered wounded members for redirect", value = 8, pvalue = 8 },
		{ key = "shockmin", text = "\124T"..data.paladin.hsockIcon()..":26:26\124t Shock Min Targets", tooltip = "Minimum wounded targets for clustered Holy Shock", value = 3, pvalue = 2 },
		{ key = "shockradius", text = "\124T"..data.paladin.hsockIcon()..":26:26\124t Shock Radius", tooltip = "Holy Shock rune radius", value = 15, pvalue = 15 },
		{ key = "shockdump", text = "\124T"..data.paladin.hsockIcon()..":26:26\124t Shock 2nd Charge HP %", tooltip = "Dump the extra Holy Shock charge when member HP < % (Flash of Light still has priority; never above the Holy Shock %)", value = 90, pvalue = 88 },
		{ key = "tankhp", text = "\124T"..data.paladin.lightIcon()..":26:26\124t Tank Force Light (HP %)", tooltip = "Tank HP below this % always forces Holy Light (Flash of Light on the tank is disabled)", value = 78, pvalue = 82 },
		{ key = "tankmiss", text = "Tank Force Light (Missing HP)", tooltip = "Tank missing HP above this value always forces Holy Light instead of Flash of Light", value = 4000, pvalue = 5000 },
		{ key = "tankdtps", text = "Tank Force Light (DTPS)", tooltip = "Tank incoming damage per second above this value always forces Holy Light", value = 2500, pvalue = 2500 },
		{ key = "tankmobs", text = "Tank Heavy (Enemies in Melee)", tooltip = "Number of enemies in melee range of the tank that predicts heavy damage (0 = disabled)", value = 3, pvalue = 3 },
		{ key = "manasafe", text = "Tank Heavy (Mana Safety %)", tooltip = "Below this mana only real danger forces Holy Light (missing HP / enemy count prediction is ignored to save mana)", value = 30, pvalue = 30 },
	};
	local function AddHealEntries(suffix, useParty)
		for i = 1, #healDefs do
			local d = healDefs[i];
			local v = d.value;
			if useParty and d.pvalue ~= nil then
				v = d.pvalue;
			end
			table.insert(items, {
				type = "entry",
				text = d.text,
				tooltip = d.tooltip,
				enabled = d.enabled,
				value = v,
				key = d.key..suffix,
			});
		end
	end;
	AddHealEntries("", false);
	table.insert(items, { type = "page", number = 4, text = "|cff95f900Healing settings (Party / 5-man)" });
	table.insert(items, { type = "separator" });
	AddHealEntries("_p", true);
	local itemIndex = { };
	for i = 1, #items do
		local v = items[i];
		if type(v) == "table" and v.key ~= nil then
			itemIndex[v.key] = v;
		end
	end
	local healKeySet = { };
	for i = 1, #healDefs do
		healKeySet[healDefs[i].key] = true;
	end
	local groupModeValue, groupModeTime = nil, 0;
	local function GroupMode()
		if groupModeValue ~= nil and (GetTime() - groupModeTime) < 2 then
			return groupModeValue;
		end
		local mode = "raid";
		local item = itemIndex["groupmode"];
		local sel = nil;
		if item ~= nil and item.menu ~= nil then
			for k, v in pairs(item.menu) do
				if v.selected then
					sel = tostring(v.value);
					break;
				end
			end
		end
		if sel == "party" then
			mode = "party";
			elseif sel == "raid" then
			mode = "raid";
			elseif data.youInRaid() or (GetNumRaidMembers ~= nil and GetNumRaidMembers() > 0) then
			mode = "raid";
			else
			mode = "party";
		end
		groupModeValue = mode;
		groupModeTime = GetTime();
		return mode;
	end;
	local function GetSetting(name)
		local v = itemIndex[name];
		if v == nil then
			return nil;
		end
		if v.type == "dropdown" then
			if v.menu ~= nil then
				for k2, v2 in pairs(v.menu) do
					if v2.selected then
						return v2.value, v2.text;
					end
				end
			end
			return nil;
		end
		if healKeySet[name] and GroupMode() == "party" then
			local partyItem = itemIndex[name.."_p"];
			if partyItem ~= nil then
				v = partyItem;
			end
		end
		return v.value, v.enabled;
	end;
	-----------------------------------
	
	local unitDmgHist = { };
	
	-- Smart Holy Rotation helpers: one scan, one decision per tick
	local tinsert, tremove = table.insert, table.remove;
	local SPELL = {
		light   = 48782,
		flash   = 48785,
		shock   = 48825,
		judge   = 20271,
		jdebuff = 20185,
		beacon  = 53563,
		sacred  = 53601,
		plea    = 54428,
		lay     = 48788,
		favor   = 20216,
		prot    = 498,
		iol     = 54149,
		forb    = 25771,
		fastCleanse = 190610,
	};
	local SHOCK_CD = 6;
	local SHOCK_RADIUS = 15;
	-- Roots that should be cleansed instantly (Cleanse covers Magic, so roots included).
	local ROOT_SPELLS = { 339, 1062, 5195, 5196, 9852, 9853, 26989, 53308, 122, 865, 6131,
		10230, 27088, 42917, 33395, 50245, 53544, 53545, 53546, 53547,
	53548, 87324, 190248, 59085 };
	local HEAL_AFFIX_SPELLS = {
		-- Числовой ID дебаффа аффикса = целевой порог ХП %, выше которого нужно выхилить цель:
		[83610] = 91, -- Мучительный
	};
	
	-- Returns the highest heal threshold required by an affix debuff on the
	-- unit, or nil when the unit carries none of HEAL_AFFIX_SPELLS.
	local function GetHealAffixTargetHP(unit)
		local best = nil;
		for id, targetHP in pairs(HEAL_AFFIX_SPELLS) do
			local name = GetSpellInfo(id);
			if name and ni.unit.debuff(unit, name) then
				if best == nil or targetHP > best then
					best = targetHP;
				end
			end
		end
		return best;
	end;
	-- Incoming-healing reductions: a tank under one of these debuffs (or under
	-- Divine Plea, which also cuts healing by 50%) receives only part of every
	-- heal, so the rotation has to switch to Holy Light earlier.
	local HEAL_REDUCE_DEBUFFS = {
		[12294] = true, -- Mortal Strike (Warrior)
		[27580] = true, -- Mortal Strike (Warrior, rank 8)
		[16856] = true, -- Mortal Strike (NPC)
		[19434] = true, -- Aimed Shot (Hunter)
		[49050] = true, -- Aimed Shot (Hunter, rank 9)
		[13218] = true, -- Wound Poison (Rogue)
		[13222] = true, -- Wound Poison (Rogue, rank)
		-- Add custom server healing-reduction IDs here.
	};
	
	-- True when the unit heals for less: Divine Plea (-50%) or a debuff from
	-- HEAL_REDUCE_DEBUFFS (Mortal Strike / Wound Poison / custom IDs).
	local function IsHealReduced(unit)
		if unit == nil then
			return false;
		end
		if ni.unit.buff(unit, SPELL.plea) ~= nil then
			return true;
		end
		for id in pairs(HEAL_REDUCE_DEBUFFS) do
			if ni.unit.debuff(unit, id) ~= nil then
				return true;
			end
		end
		return false;
	end;
	
	-- Minor Rune of Full Cleansing (185034): Cleanse (4987) also removes Curses.
	-- Cleanse normally covers Magic / Poison / Disease only, so Curse has to be
	-- detected separately. The rune is socketed in PvE; arena disables it.
	local CLEANSE_RUNE = 185034;
	local DISPELLABLE_TYPES = { "Curse", "Magic", "Poison", "Disease" };
	local function CanPaladinDispel(unit)
		if unit == nil or not ni.unit.exists(unit) then
			return false;
		end
		if bossHelper.IsDispelForbidden and bossHelper.IsDispelForbidden(unit) then
			return false;
		end
		
		-- Запрет авто-диспела для опасных дебаффов из Paladin_BossDB (снимаешь вручную)
		for spellId, _ in pairs(noDispelDebuffs) do
			local dName = GetSpellInfo(spellId);
			if dName and ni.unit.debuff(unit, dName) ~= nil then
				return false;
			end
		end
		
		if ni.healing.candispel(unit) then
			return true;
		end
		-- Arena: the rune does not work there, keep the default Cleanse behaviour.
		local inArena = (IsActiveBattlefieldArena ~= nil) and IsActiveBattlefieldArena() or false;
		if inArena then
			return false;
		end
		-- Rune check: it is always socketed for PvE (arena filtered above), so it is
		-- intentionally treated as active; the explicit calls stay to show the source.
		local cleanseRuneName = GetSpellInfo(CLEANSE_RUNE);
		local runeOn = (IsPlayerSpell ~= nil and IsPlayerSpell(CLEANSE_RUNE))
		or (cleanseRuneName ~= nil and ni.unit.buff("player", cleanseRuneName) ~= nil)
		or true;
		if not runeOn then
			return false;
		end
		-- Shared dispel blacklist (Unstable Affliction style debuffs) stays respected.
		if ni.healing.dontdispel(unit) then
			return false;
		end
		for i = 1, 40 do
			local name, _, _, _, debuffType = UnitDebuff(unit, i);
			if name == nil then
				break;
			end
			for t = 1, #DISPELLABLE_TYPES do
				if debuffType == DISPELLABLE_TYPES[t] then
					return true;
				end
			end
		end
		return false;
	end;
	
	-- Human factor for Cleanse (4987): a real player never dispels on the exact
	-- tick a debuff lands. Each freshly seen dispellable debuff gets a random
	-- 0.15-0.40 s reaction delay, and the pause between two Cleanse casts is
	-- randomised too (0.32-0.70 s), so dispels look human and still land fast.
	local DISPEL_SEEN = { };
	local DISPEL_GAP = 0.30;
	
	local function DispReadyToCleanse(unit, now)
		if unit == nil then
			return false;
		end
		local g = UnitGUID(unit);
		if g == nil then
			return false;
		end
		if not CanPaladinDispel(unit) then
			DISPEL_SEEN[g] = nil;
			return false;
		end
		local rec = DISPEL_SEEN[g];
		if type(rec) ~= "table" or (now - rec.t) > 30 then
			rec = { t = now, delay = 0.15 + (math.random() * 0.25) };
			DISPEL_SEEN[g] = rec;
		end
		return (now - rec.t) >= rec.delay;
	end
	local shockRecharge = { };
	local lastCastSpell = nil;
	local lastCastTarget = nil;
	local tankCritLatch = false;
	local tankHeavyHold = 0;
	local tankCritHold = 0;
	-- Anti-Overheal cancel window (GUI: "overlook"), also used as the DTPS look-ahead.
	local overLookWindow = 0.3;
	
	local function IncomingHeals(unit)
		if unit == nil then
			return 0;
		end
		local ih = UnitGetIncomingHeals and UnitGetIncomingHeals(unit) or 0;
		if ih < 0 then
			ih = 0;
		end
		return ih;
	end
	
	-- Real missing health: heals already on the way are subtracted, so the
	-- same HP is never paid for twice (no wasted mana / overheal).
	local function EffMissing(unit)
		if unit == nil or not ni.unit.exists(unit) then
			return 0;
		end
		local max = UnitHealthMax(unit) or 1;
		if max <= 0 then
			max = 1;
		end
		local cur = UnitHealth(unit) or max;
		local missing = max - cur;
		if missing < 0 then
			missing = 0;
		end
		local eff = missing - IncomingHeals(unit);
		if eff < 0 then
			eff = 0;
		end
		return eff;
	end
	
	local function CastRemaining()
		local _, _, _, _, _, endTime = UnitCastingInfo("player");
		if not endTime then
			return 0;
		end
		local rem = (endTime / 1000) - GetTime();
		if rem < 0 then
			rem = 0;
		end
		return rem;
	end
	
	-- ---- Boss pre-cast base -------------------------------------------------
	-- While a hostile boss is winding up a slow cast (>= 1.5s) or channeling a
	-- dangerous ability, start Holy Light so it lands right after the boss
	-- cast/channel ends (damage already landed, no overheal-before-hit). Timing is
	-- dynamic: the real Holy Light cast time (measured on our own cast bar, with a
	-- haste-rating fallback) plus the boss cast bar
	-- (UnitCastingInfo/UnitChannelInfo), no per-boss spell list needed.
	-- Such a cast is exempt from the anti-overheal cancel (victim is still full).
	local PRECAST_MINCAST = 1.5;   -- catch short dangerous casts (e.g. Soul Reaper 1.5s)
	local BlacklistSpells = {    -- non-dangerous casts/channels to ignore (spellID or name)
		-- [12345] = true, ["Spell Name"] = true,
	};
	
	local function InterruptListed(spellName, spellId)
		if spellName == nil and spellId == nil then
			return false;
		end
		-- Exact name from the cast bar.
		if spellName ~= nil and InterruptWhitelist[spellName] then
			return true;
		end
		if spellId ~= nil and InterruptWhitelist[spellId] then
			return true;
		end
		if spellName ~= nil then
			-- This client's GetSpellInfo does not expose the spell ID (its 7th value
			-- is the cast time, see Core\spell.lua), so numeric whitelist entries
			-- are matched by resolving each ID back to its localized name instead.
			for k, v in pairs(InterruptWhitelist) do
				if v and type(k) == "number" then
					local n = GetSpellInfo(k);
					if n ~= nil and n == spellName then
						return true;
					end
				end
			end
		end
		return false;
	end
	
	-- Cache of real unit tokens: nearby enemies come from ni.unit.enemiesinrange as
	-- GUID strings, while Blizzard functions (UnitCastingInfo, UnitCanAttack,
	-- CheckInteractDistance) only accept tokens on 3.3.5. Map a GUID back to the
	-- first token that carries it.
	local INTERRUPT_TOKENS = { "target", "focus", "mouseover", "pet" };
	for i = 1, 4 do
		INTERRUPT_TOKENS[#INTERRUPT_TOKENS + 1] = "boss" .. i;
	end
	for i = 1, 4 do
		INTERRUPT_TOKENS[#INTERRUPT_TOKENS + 1] = "party" .. i;
	end
	for i = 1, 40 do
		INTERRUPT_TOKENS[#INTERRUPT_TOKENS + 1] = "raid" .. i;
	end
	
	local function InterruptResolveUnit(u)
		if u == nil then
			return nil;
		end
		if type(u) ~= "string" then
			return u;
		end
		-- A token is accepted by Blizzard API (UnitGUID returns non-nil).
		if UnitGUID(u) ~= nil then
			return u;
		end
		-- Raw GUID from enemiesinrange: map it back to a token, because
		-- UnitCastingInfo/UnitCanAttack/CheckInteractDistance require tokens.
		for i = 1, #INTERRUPT_TOKENS do
			local tok = INTERRUPT_TOKENS[i];
			if UnitExists(tok) and UnitGUID(tok) == u then
				return tok;
			end
		end
		return nil;
	end
	
	local function InterruptUnitCandidate(u)
		-- Nearby units are passed as GUID strings; resolve to a token first so the
		-- Blizzard cast/attack/range calls below work on this client.
		u = InterruptResolveUnit(u);
		if u == nil or not ni.unit.exists(u) then
			return nil;
		end
		if (not UnitCanAttack("player", u)) or UnitIsDeadOrGhost(u) then
			return nil;
		end
		local info = { UnitCastingInfo(u) };
		local isChannel = false;
		if info[1] == nil then
			info = { UnitChannelInfo(u) };
			isChannel = (info[1] ~= nil);
		end
		if info[1] == nil then
			return nil;
		end
		local spellName = info[1];
		-- Field order of this client (matches Core\spell.lua spell.shouldinterrupt):
		-- cast    = name, rank, icon, start, end, isTradeSkill, _, _, notInterruptible(9)
		-- channel = name, rank, icon, start, end, isTradeSkill, _, notInterruptible(8)
		local flag = nil;
		if isChannel then
			flag = info[8];
			else
			flag = info[9];
		end
		local notInterruptible = (flag ~= nil and flag ~= false and flag ~= 0);
		-- Extra safety for builds that shuffle the fields: the only boolean besides
		-- isTradeSkill (false for enemy casts) is the same flag.
		if not notInterruptible then
			for i = 1, #info do
				if info[i] == true then
					notInterruptible = true;
					break;
				end
			end
		end
		if notInterruptible then
			return nil;
		end
		-- This client returns start/end at 5/6 (see CastRemaining above); other
		-- builds shuffle the fields, so fall back to picking the two plausible
		-- timestamps around GetTime() * 1000 instead of trusting the position.
		local nowMs = GetTime() * 1000;
		local startTime, endTime = tonumber(info[5]), tonumber(info[6]);
		if startTime == nil or endTime == nil or endTime <= startTime
			or endTime < (nowMs - 2000) or endTime > (nowMs + 300000) then
			startTime, endTime = nil, nil;
			for i = 1, #info do
				local v = info[i];
				if type(v) == "number" and v > (nowMs - 600000) and v < (nowMs + 600000) then
					if startTime == nil then
						startTime, endTime = v, v;
						elseif v < startTime then
						startTime = v;
						elseif v > endTime then
						endTime = v;
					end
				end
			end
		end
		if startTime == nil or endTime == nil or endTime <= startTime then
			return nil;
		end
		local startSec = startTime / 1000;
		local endSec = endTime / 1000;
		local now = GetTime();
		local elapsed = now - startSec;
		local remain = endSec - now;
		if remain <= 0 then
			return nil;
		end
		if isChannel then
			if remain < 0.3 then
				return nil;
			end
			else
			if elapsed < 0.25 or remain < 0.15 then
				return nil;
			end
		end
		-- Name from the cast bar is the only reliable identity here, so match the
		-- whitelist by name (numeric entries are resolved to names inside).
		if not InterruptListed(spellName, nil) then
			return nil;
		end
		return u, spellName, remain, isChannel;
	end
	
	-- Custom "Укор" (160417) is an off-GCD interrupt on this server, so its own
	-- game cooldown is the only real gate. ni.spell.available() also looks at the
	-- GCD and would hide the kick right after a heal, which is exactly when the
	-- mob gets to finish its cast.
	local function RebukeReadyNow()
		if ni.player.iscasting() or ni.player.ischanneling() then
			return false;
		end
		local start, duration = GetSpellCooldown(160417);
		if start ~= nil and duration ~= nil and duration > 0 then
			if ((start + duration) - GetTime()) > 0.3 then
				return false;
			end
		end
		local usable = IsUsableSpell(160417);
		if usable == 0 or usable == false then
			return false;
		end
		return true;
	end
	
	local function TryInterrupt(tankCritical, aoeSurge)
		-- Quick exit: nothing to do if whitelist is empty.
		local hasEntry = false;
		for _ in pairs(InterruptWhitelist) do
			hasEntry = true;
			break;
		end
		if not hasEntry then
			return false;
		end
		if UnitAffectingCombat("player") ~= 1 then
			return false;
		end
		local now = GetTime();
		if (now - interruptLastTry) < 0.1 then
			return false;
		end
		interruptLastTry = now;
		
		local seen = {};
		local units = { "target", "focus", "boss1", "boss2", "boss3", "boss4" };
		-- Nearby enemies within 10 yards. ni.enemies() does not exist in this
		-- framework: the object manager exposes ni.unit.enemiesinrange(guid, yards)
		-- as a list of { guid = ..., name = ..., distance = ... }.
		local okList, enemyList = pcall(ni.unit.enemiesinrange, "player", 10);
		if okList and type(enemyList) == "table" then
			for i = 1, #enemyList do
				local e = enemyList[i];
				if e ~= nil then
					local eu = e.guid or e.unit;
					if eu ~= nil then
						units[#units + 1] = eu;
					end
				end
			end
		end
		
		-- Rebuke is off the GCD, so its own cooldown (not the GCD) is what matters:
		-- ni.spell.available() would block it during a GCD left from a heal.
		local canCast = (not ni.player.iscasting()) and (not ni.player.ischanneling());
		local rebukeReady = RebukeReadyNow();
		
		local hojReady = canCast and (not tankCritical) and (not aoeSurge)
		and (not ni.spell.gcd()) and ni.spell.available(HOJ_SPELL);
		
		for i = 1, #units do
			local u = units[i];
			if u ~= nil then
				local guid = UnitGUID(u) or tostring(u);
				if not seen[guid] then
					seen[guid] = true;
					local cu, spellName = InterruptUnitCandidate(u);
					if cu ~= nil then
						local d = ni.unit.distance("player", cu);
						local facing = ni.player.isfacing(cu);
						-- Do not hammer the same unit+cast more than once a second
						-- (a failed cast would otherwise be retried every tick).
						local sameTry = (guid == interruptLastGUID)
						and (spellName == interruptLastSpell)
						and ((now - interruptLastAt) < 1.0);
						-- 1) Rebuke (melee, off-GCD, do not interrupt own heal cast)
						if (not sameTry) and rebukeReady and facing then
							local inMelee = (d ~= nil and d <= 5) or (CheckInteractDistance(cu, 3) == 1);
							if inMelee then
								ni.spell.cast(REBUKE_SPELL, cu);
								interruptLastGUID = guid;
								interruptLastSpell = spellName;
								interruptLastAt = now;
								-- Off-GCD: do not return true, let healing continue same tick.
								return false;
							end
						end
						-- 2) Hammer of Justice (10y, uses GCD, only when safe)
						if (not sameTry) and hojReady and facing and d ~= nil and d <= 10 then
							local lvl = UnitLevel(cu);
							local alreadyStunned = raidControl and raidControl.IsStunned and raidControl.IsStunned(cu) or false;
							if lvl ~= -1 and not alreadyStunned then
								ni.spell.cast(HOJ_SPELL, cu);
								interruptLastGUID = guid;
								interruptLastSpell = spellName;
								interruptLastAt = now;
								return true;
							end
						end
					end
				end
			end
		end
		
		if hojReady and raidControl and raidControl.GetMindControlledTarget then
			local mcTarget = raidControl.GetMindControlledTarget(HOJ_SPELL);
			if mcTarget then
				ni.spell.cast(HOJ_SPELL, mcTarget);
				return true;
			end
		end
		return false;
	end
	
	
	local preCastUntil = 0;        -- anti-overheal exemption window
	local preCastHandled = nil;    -- boss cast end time already served
	local preCastStart = 0;        -- GetTime() when the pre-cast Holy Light started
	local DEBUG_PRECAST = false;   -- true -> print the pre-cast timing into chat
	local precastSoonActive = false; -- GCD reserve: pre-cast window opens within 1.5s
	local tankCriticalState = false;
	local tankUnitRef = nil;
	local HL_CAST_BASE = 2.5;      -- Holy Light base cast time (s) at 0% haste
	local HL_HASTE_PER_PCT = 32.79; -- level 80: spell haste rating per 1%
	local hlCastMeasured = nil;    -- real Holy Light cast time read from our cast bar
	local hlMeasurePending = false; -- a Holy Light cast started, read its bar next tick
	
	local function HolyLightCastTime()
		local _, _, _, castMs = GetSpellInfo(48782);
		local base = (tonumber(castMs) or 0) / 1000;
		if base < 0.5 or base > 6 then
			base = HL_CAST_BASE;
		end
		-- 1) A measured cast is exact: it already includes haste, talents
		--    (Light's Grace) and buffs, so it is preferred over any formula.
		if hlCastMeasured ~= nil then
			local m = hlCastMeasured;
			if m < 0.9 then
				m = 0.9;
			end
			if m > base then
				m = base;
			end
			return m;
		end
		-- 2) Fallback: spell haste from gear (GetCombatRating, 20 = spell haste)
		--    plus Judgements of the Pure (53657, +15% cast speed).
		local rating = 0;
		if GetCombatRating ~= nil then
			rating = tonumber(GetCombatRating(20)) or 0;
		end
		local hastePct = rating / HL_HASTE_PER_PCT;
		if ni.player.buff(53657) ~= nil then
			hastePct = hastePct + 15;
		end
		local t = base / (1 + (hastePct / 100));
		-- A fully hasted Holy Light sits around 1.2-1.7s. Never return the raw
		-- 2.5s base (that starts the pre-cast far too early), clamp to 1.0-1.8.
		if t < 1.0 then
			t = 1.0;
		end
		if t > 1.8 then
			t = 1.8;
		end
		return t;
	end
	
	local function CastWindow(unit)
		if not UnitExists(unit) then
			return nil;
		end
		local info = { UnitCastingInfo(unit) };
		local isChannel = false;
		if info[1] == nil then
			info = { UnitChannelInfo(unit) };
			isChannel = (info[1] ~= nil);
		end
		if info[1] == nil then
			return nil;
		end
		local spellName = info[1];
		local spellId = nil;
		if spellName ~= nil then
			local _, _, _, _, _, _, sid = GetSpellInfo(spellName);
			spellId = sid;
		end
		-- Client builds differ in the return order, so pick the two timestamps out
		-- by their value (start/end are in ms and sit around GetTime() * 1000)
		-- instead of trusting a fixed position.
		local nowMs = GetTime() * 1000;
		local startTime, endTime = nil, nil;
		for i = 1, #info do
			local v = info[i];
			if type(v) == "number" and v > (nowMs - 600000) and v < (nowMs + 600000) then
				if startTime == nil then
					startTime, endTime = v, v;
					elseif v < startTime then
					startTime = v;
					elseif v > endTime then
					endTime = v;
				end
			end
		end
		if startTime == nil or endTime == nil or endTime <= startTime then
			return nil;
		end
		return (endTime - startTime) / 1000, (endTime / 1000) - GetTime(), endTime, spellName, spellId, isChannel;
	end
	
	local function InMyGroup(unit)
		for i = 1, #ni.members do
			local m = ni.members[i];
			if m and m.unit and UnitIsUnit(m.unit, unit) then
				return true;
			end
		end
		return false;
	end
	
	local function IsTankByUnit(unit, tankUnit)
		if unit == nil then
			return false;
		end
		if tankUnit ~= nil and UnitIsUnit(unit, tankUnit) then
			return true;
		end
		for i = 1, #ni.members do
			local m = ni.members[i];
			if m and m.unit and UnitIsUnit(m.unit, unit) and m.istank then
				return true;
			end
		end
		return false;
	end
	
	local function PrecastTargetForSource(pSrc, tankUnit)
		local pTgt = pSrc .. "target";
		local faithOnMe = HasMyBeacon("player") and (ni.unit.buff("player", 160428) ~= nil or ni.unit.buff("player", GetSpellInfo(160428) or 160428) ~= nil);
		local anchored = SmartHeal and SmartHeal.PickBeaconAnchorTarget and SmartHeal.PickBeaconAnchorTarget(tankUnit, 48782, {
			clusterR = (GetSetting and GetSetting("clusterradius")) or 8,
			playerHasFaith = faithOnMe == true,
			allowTankDirect = true,
			preferMostDamaged = true,
		});
		if anchored ~= nil then
			return anchored;
		end
		if UnitExists(pTgt) and (not UnitCanAttack("player", pTgt))
			and UnitIsDeadOrGhost(pTgt) ~= 1 and (InMyGroup(pTgt) or UnitIsPlayer(pTgt)) then
			return pTgt;
		end
		-- AOE/no friendly target: heal the most damaged group/raid member (or player)
		-- so Beacon + Glyph of Holy Light splash covers tank and raid on impact.
		local best, bestHP = nil, 101;
		for i = 1, #ni.members do
			local m = ni.members[i];
			if m and m.unit and m.range and ni.unit.exists(m.unit)
				and UnitIsDeadOrGhost(m.unit) ~= 1 then
				local hp = ni.unit.hp(m.unit) or 100;
				if hp < bestHP then
					best, bestHP = m.unit, hp;
				end
			end
		end
		if best ~= nil then
			return best;
		end
		if tankUnit ~= nil and UnitExists(tankUnit) and UnitIsDeadOrGhost(tankUnit) ~= 1 then
			return tankUnit;
		end
		return "player";
	end
	
	-- Earliest suitable boss wind-up: returns
	--   unit, castEndTime, remain, windowMax, inWindow
	-- where windowMax is the largest "remaining" value that still starts Holy
	-- Light late enough to land right AFTER the boss cast/channel ends.
	local function BossPrecastScan()
		local list = { "boss1", "boss2", "boss3", "boss4", "target", "focus" };
		local myCast = HolyLightCastTime();
		local leadMax = myCast + 0.05; -- land ~0.05s after the boss cast ends
		-- Lower bound is intentionally tiny: if we stopped moving late (e.g. plague
		-- delivery), still start Holy Light instead of skipping it or flashing.
		-- Upper bound keeps the normal "start mid-cast, land right after the hit"
		-- timing when standing still.
		local leadMin = 0.10;
		local bestU, bestEnd, bestRem, bestMax, bestInside = nil, nil, nil, nil, false;
		for i = 1, #list do
			local u = list[i];
			if UnitExists(u) then
				if UnitCanAttack("player", u) and UnitIsDeadOrGhost(u) ~= 1 then
					local dur, rem, endTime, spellName, spellId, isChannel = CastWindow(u);
					if dur ~= nil and rem ~= nil and endTime ~= nil
						and dur >= PRECAST_MINCAST
						and (not BlacklistSpells[spellId])
						and (spellName == nil or not BlacklistSpells[spellName]) then
						-- A window wider than the boss cast itself can never open
						-- (e.g. boss cast 1.5s, Holy Light 1.6s): cap it.
						local effMax = dur - 0.05;
						if leadMax < effMax then
							effMax = leadMax;
						end
						local minRemain = leadMin;
						if isChannel and minRemain < 0.8 then
							minRemain = 0.8;
						end
						local inside = (rem <= effMax and rem >= minRemain);
						-- Prefer a cast that is INSIDE the window; otherwise the one
						-- that ends soonest (long casts must not hide a 2s wind-up).
						local take = false;
						if bestU == nil then
							take = true;
							elseif inside and (not bestInside) then
							take = true;
							elseif inside == bestInside and rem < bestRem then
							take = true;
						end
						if take then
							bestU, bestEnd, bestRem, bestMax, bestInside = u, endTime, rem, effMax, inside;
						end
					end
				end
			end
		end
		if bestU == nil then
			return nil;
		end
		return bestU, bestEnd, bestRem, bestMax, bestInside;
	end
	
	local function BossPrecastWindow()
		local u, endTime, rem, effMax, inside = BossPrecastScan();
		if u ~= nil and inside then
			return u, endTime, rem;
		end
		return nil;
	end
	
	-- The pre-cast window opens within `horizon` seconds: keep the GCD free for
	-- the 1.5s Holy Light (no Judgement / shield / beacon / filler shock / cleanse).
	local function BossPrecastIncoming(horizon)
		local u, endTime, rem, effMax, inside = BossPrecastScan();
		if u == nil then
			return false;
		end
		if inside then
			return true;
		end
		horizon = tonumber(horizon) or 1.5;
		if (rem - effMax) <= horizon then
			return true;
		end
		return false;
	end
	
	-- Movement helper: running and falling/jumping both count as "moving", so the
	-- rotation never starts a cast the client would interrupt a moment later.
	-- IsFalling() may return true or 1 depending on the build, so accept both.
	local function PlayerMovingNow()
		local f = IsFalling();
		return (ni.player.ismoving() or (f ~= nil and f ~= false and f ~= 0));
	end
	
	-- Boss-fight detection for "boss only" cooldowns (Aura Mastery 31821): a real
	-- boss unit, or an elite (-1 level) target/focus, counts as a boss fight.
	local function IsBossFightNow()
		if UnitExists("boss1") == 1 then
			return true;
		end
		if UnitExists("target") == 1 and UnitLevel("target") == -1 then
			return true;
		end
		if UnitExists("focus") == 1 and UnitLevel("focus") == -1 then
			return true;
		end
		return false;
	end
	
	local function HasMyBeacon(u)
		if not u or not ni.unit.exists(u) then return false; end
		local b1 = GetSpellInfo(53563);
		if b1 and ni.unit.buff(u, b1, "player") ~= nil then return true; end
		local b2 = GetSpellInfo(160428) or "Частица веры";
		if b2 and ni.unit.buff(u, b2, "player") ~= nil then return true; end
		for i = 1, 40 do
			local name, _, _, _, _, _, _, caster, _, _, id = UnitBuff(u, i);
			if not name then break; end
			if (caster == "player") and (id == 53563 or id == 160428 or name == b1 or name == b2) then
				return true;
			end
		end
		return false;
	end
	
	local function RootedUnit(u)
		if not u or not ni.unit.exists(u) then return false; end
		for spellId, _ in pairs(webRootDebuffs) do
			local dName = GetSpellInfo(spellId);
			if dName and ni.unit.debuff(u, dName) ~= nil then
				return true;
			end
		end
		for i = 1, 40 do
			local name, _, _, _, _, _, _, _, _, _, id = UnitDebuff(u, i);
			if not name then break; end
			if id and webRootDebuffs[id] then
				return true;
			end
		end
		return false;
	end
	
	local function IsSlowedOrRooted(u)
		if not u or not ni.unit.exists(u) then return false; end
		if RootedUnit(u) then return true; end
		local curSpeed = GetUnitSpeed(u);
		if curSpeed and curSpeed > 0 and curSpeed < 4.2 then
			return true;
		end
		
		for i = 1, 40 do
			local name, _, _, _, debuffType = UnitDebuff(u, i);
			if not name then break; end
			if debuffType == "Snare" or debuffType == "Root" then
				return true;
			end
		end
		return false;
	end
	
	local SPIRIT_OF_REDEMPTION_NAME = GetSpellInfo(27827) or "Дух воздаяния";
	
	local function IsSpiritOfRedemption(u)
		if not u or not ni.unit.exists(u) then return false; end
		if SPIRIT_OF_REDEMPTION_NAME and ni.unit.buff(u, SPIRIT_OF_REDEMPTION_NAME) ~= nil then
			return true;
		end
		for i = 1, 40 do
			local name, _, _, _, _, _, _, _, _, _, id = UnitBuff(u, i);
			if not name then break; end
			if id == 27827 or name == SPIRIT_OF_REDEMPTION_NAME then
				return true;
			end
		end
		return false;
	end
	
	
	local function DirectHealAllowed(u)
		if IsSpiritOfRedemption(u) then return false; end
		if (GetNumRaidMembers() or 0) <= 5 then return true; end
		if not u or not ni.unit.exists(u) then return false; end
		if not HasMyBeacon(u) then return true; end
		local hp = ni.unit.hp(u) or 100;
		return hp <= 55;
	end
	
	
	local function GcdReady()
		return not ni.spell.gcd();
	end
	
	local function ShockCharges()
		local now = GetTime();
		for i = #shockRecharge, 1, -1 do
			if now - shockRecharge[i] >= SHOCK_CD then
				tremove(shockRecharge, i);
			end
		end
		local charges = 2 - #shockRecharge;
		local left = ni.spell.cd(SPELL.shock);
		if left > 0 and left <= SHOCK_CD and #shockRecharge == 0 then
			tinsert(shockRecharge, now - (SHOCK_CD - left));
			charges = charges - 1;
		end
		if charges < 0 then
			charges = 0;
		end
		return charges;
	end
	
	local function NoHealBlocked(spell, unit)
		if bossHelper and bossHelper.IsNoHealBlocked then
			return bossHelper.IsNoHealBlocked(unit, spell);
		end
		return false;
	end
	
	local function CastHeal(spell, unit, instant)
		if unit == nil or not GcdReady() then
			return false;
		end
		-- Hard movement guard: a normal Holy Light / Flash of Light must never
		-- start while moving (running or falling); only instant casts (IoL
		-- Flash, Holy Shock) may. While moving the rotation hands over to the
		-- instant section (Holy Shock) instead of breaking the cast.
		if not instant and PlayerMovingNow() then
			return false;
		end
		if not ni.spell.available(spell) then
			return false;
		end
		if (spell == SPELL.light or spell == SPELL.flash) and not DirectHealAllowed(unit) then
			return false;
		end
		if NoHealBlocked(spell, unit) then
			return false;
		end
		if not ni.spell.valid(unit, spell, false, true, true) then
			return false;
		end
		ni.spell.cast(spell, unit);
		lastCastSpell = spell;
		lastCastTarget = unit;
		-- Measure the REAL Holy Light cast time (haste, talents, Light's Grace)
		-- from our own cast bar. The bar is not up yet on the very same frame,
		-- so mark it pending and read it on the next tick.
		if spell == SPELL.light then
			hlMeasurePending = true;
		end
		return true;
	end
	
	local function UseShock(unit)
		if unit == nil or not GcdReady() then
			return false;
		end
		if ShockCharges() < 1 then
			return false;
		end
		if not DirectHealAllowed(unit) then
			return false;
		end
		if NoHealBlocked(SPELL.shock, unit) then
			return false;
		end
		if not ni.spell.valid(unit, SPELL.shock, false, true, true) then
			return false;
		end
		tinsert(shockRecharge, GetTime());
		ni.spell.cast(SPELL.shock, unit);
		return true;
	end
	
	local function AntiOverheal(limit, enabled, allowPrecast, dtps, surge)
		if not ni.player.iscasting() then
			lastCastSpell = nil;
			lastCastTarget = nil;
			return false;
		end
		
		-- A deliberate boss pre-cast has to be allowed to land: the damage it is timed for arrives exactly when the cast completes.
		if lastCastSpell == SPELL.light and GetTime() < preCastUntil then
			return false;
		end
		-- AoE surge: never cancel a Holy Light that is already being cast,
		-- not even at 100% HP - it has to land under the next AoE pulse.
		if surge then
			return false;
		end
		if not enabled or limit == nil or lastCastSpell ~= SPELL.light then
			return false;
		end
		if lastCastTarget == nil or not UnitExists(lastCastTarget) then
			ni.spell.stopcasting();
			lastCastSpell = nil;
			lastCastTarget = nil;
			return true;
		end
		
		-- Dynamic cancel-cast: the window and the prediction use the same horizon.
		-- Incoming damage (DTPS * window) is subtracted from the projection, so a
		-- precast is cancelled only if it would still land as overheal. The old
		-- "never cancel" bypass on precast is gone.
		local lookAhead = overLookWindow or 0;
		if lookAhead <= 0 then
			lookAhead = 0.3;
		end
		if allowPrecast then
			lookAhead = lookAhead * 2;
		end
		dtps = tonumber(dtps) or 0;
		if dtps < 0 then
			dtps = 0;
		end
		local cancelLimit = limit;
		
		local rem = CastRemaining();
		if rem > lookAhead then
			return false;
		end
		
		-- Если на танке висит Частица и танку всё ещё нужен хил — не отменяем каст в союзника
		local beaconTank = nil;
		if ni.unit.exists("focus") and UnitIsDeadOrGhost("focus") ~= 1 then
			beaconTank = UnitIsUnit("focus", "player") and "player" or "focus";
			else
			local t1 = (ni.tanks and ni.tanks()) or nil;
			if type(t1) == "string" then beaconTank = t1; end
		end
		if beaconTank ~= nil and ni.unit.exists(beaconTank)
			and (ni.unit.buff(beaconTank, SPELL.beacon, "player") ~= nil or ni.unit.buff(beaconTank, 160430, "player") ~= nil) then
			local tMax = UnitHealthMax(beaconTank) or 1;
			if tMax <= 0 then tMax = 1; end
			local tCur = UnitHealth(beaconTank) or tMax;
			local tIh = IncomingHeals(beaconTank);
			local tDtps = GetUnitThreat(beaconTank);
			tDtps = tonumber(tDtps) or 0;
			local tProj = tCur + tIh - (tDtps * lookAhead);
			if tProj < 0 then
				tProj = 0;
			end
			if tProj > tMax then
				tProj = tMax;
			end
			local tPred = (tProj / tMax) * 100;
			if tPred <= cancelLimit then
				return false;
			end
		end
		
		local max = UnitHealthMax(lastCastTarget) or 1;
		if max <= 0 then
			max = 1;
		end
		local cur = UnitHealth(lastCastTarget) or max;
		local ih = IncomingHeals(lastCastTarget);
		local projected = cur + ih - (dtps * lookAhead);
		if projected < 0 then
			projected = 0;
		end
		if projected > max then
			projected = max;
		end
		local predicted = (projected / max) * 100;
		if predicted > 100 then
			predicted = 100;
		end
		
		if predicted > cancelLimit then
			ni.spell.stopcasting();
			lastCastSpell = nil;
			lastCastTarget = nil;
			return true;
		end
		return false;
	end
	
	-- A dead/despawned enemy kept in the current target must NOT pause a healer:
	-- the shared data.UniPause() aborts the whole rotation on UnitIsDeadOrGhost("target").
	-- Heals are cast on raid members, so the current target is irrelevant for them.
	local castStuckSince = 0;
	local function ClearStuckCasting()
		if ni.vars.combat.casting == true
			and UnitCastingInfo("player") == nil
			and UnitChannelInfo("player") == nil then
			local now = GetTime();
			if castStuckSince == 0 then
				castStuckSince = now;
				elseif now - castStuckSince > 1.0 then
				-- Sent but never started/finished (e.g. rejected on a corpse target).
				ni.vars.combat.casting = false;
				castStuckSince = 0;
			end
			else
			castStuckSince = 0;
		end
	end
	
	local function HolyPause()
		ClearStuckCasting();
		if IsMounted()
			or UnitInVehicle("player")
			or UnitIsDeadOrGhost("player")
			or UnitChannelInfo("player") ~= nil
			or UnitCastingInfo("player") ~= nil
			or ni.vars.combat.casting == true
			or ni.player.islooting()
			or data.PlayerBuffs("player")
			or (not UnitAffectingCombat("player") and ni.vars.followEnabled) then
			return true;
		end
		return false;
	end
	
	-- Filled by the single ScanAllies() pass: the member with the largest real
	-- missing HP (effMissing), so the heal selector never loops members again.
	-- Filled by the single ScanAllies() pass: the member with the largest real
	-- missing HP (effMissing), so the heal selector never loops members again.
	local scanEffUnit, scanEffBest, scanEffHP = nil, 0, 100;
	local isTankOnly = false;
	local raidMT, raidOT, raidBothTanksSafe = nil, nil, true;
	local function ScanAllies()
		local HasNoHealDebuff = bossHelper.HasNoHealDebuff or function() return false end;
		local NoHealWindowBlocked = function(u)
			if bossHelper and bossHelper.IsNoHealBlocked then
				-- block only when even HL pre-cast is not allowed yet
				local rem = bossHelper.GetNoHealDebuffRemaining and bossHelper.GetNoHealDebuffRemaining(u) or 0;
				local window = bossHelper.GetHolyLightPrecastWindow and select(1, bossHelper.GetHolyLightPrecastWindow()) or 1.8;
				return rem > window;
			end
			return HasNoHealDebuff(u);
		end;
		local lowest, lowestHP = nil, 101;
		scanEffUnit, scanEffBest, scanEffHP = nil, 0, 100;
		for i = 1, #ni.members do
			local m = ni.members[i];
			local isMT = inRaid and (raidMT ~= nil) and m and m.unit and (UnitIsUnit(m.unit, raidMT) == 1);
			local isOT = inRaid and (raidOT ~= nil) and m and m.unit and (UnitIsUnit(m.unit, raidOT) == 1);
			local skipNonTank = false;
			if inRaid then
				if not raidBothTanksSafe then
					skipNonTank = not (isMT or isOT or (UnitIsUnit(m.unit, "player") == 1 and (ni.unit.hp(m.unit) or 100) <= 65));
				end
				else
				skipNonTank = isTankOnly and m and m.unit and (UnitIsUnit(m.unit, "player") ~= 1) and (not HasAnyBeacon(m.unit))
				and not ((tankUnit ~= nil) and ni.unit.exists(tankUnit) and ((ni.unit.hp(tankUnit) or 100) >= 88));
			end
			if not skipNonTank and m and m.range and m.unit and ni.unit.exists(m.unit)
				and UnitIsDeadOrGhost(m.unit) ~= 1
				and not IsSpiritOfRedemption(m.unit)
				and not NoHealWindowBlocked(m.unit) then
				local hp = ni.unit.hp(m.unit);
				if hp ~= nil and hp < 100 then
					if hp < lowestHP then
						lowest, lowestHP = m.unit, hp;
					end
					local em = EffMissing(m.unit);
					local allowDirect = true;
					if inRaid then
						if not raidBothTanksSafe then
							-- one tank below 58%: only MT direct; OT emergency <=40%; self emergency <=65%
							allowDirect = isMT or (isOT and hp <= 40) or (UnitIsUnit(m.unit, "player") == 1 and hp <= 65);
							else	
							-- both tanks safe: help raid dipped <82%; if full raid is fine, keep MT
							if isMT or isOT then
								allowDirect = (not HasMyBeacon(m.unit)) or hp <= 40;
								else
								allowDirect = (hp < 82);
							end
						end
						else
						allowDirect = (not HasMyBeacon(m.unit)) or hp <= 40;
					end
					if allowDirect and em > scanEffBest then
						scanEffUnit, scanEffBest, scanEffHP = m.unit, em, hp;
						elseif allowDirect and em == scanEffBest and scanEffUnit ~= nil and hp < scanEffHP then
						scanEffUnit, scanEffHP = m.unit, hp;
					end
				end
			end
		end
		if UnitIsDeadOrGhost("player") ~= 1 and not NoHealWindowBlocked("player") then
			local php = ni.player.hp();
			if php ~= nil and php < 100 then
				if php < lowestHP then
					lowest, lowestHP = "player", php;
				end
				local em = EffMissing("player");
				local allowDirectSelf = true;
				if inRaid then
					allowDirectSelf = raidBothTanksSafe and php < 82;
					else
					allowDirectSelf = (not HasMyBeacon("player")) or php <= 40;
				end
				if allowDirectSelf and em > scanEffBest then
					scanEffUnit, scanEffBest, scanEffHP = "player", em, php;
				end
			end
		end
		if lowest == nil then
			lowest, lowestHP = "player", ni.player.hp();
		end
		return lowest, lowestHP;
	end
	local function FreedomTarget(tankUnit)
		local function canFreedom(unit)
			if unit == nil or not UnitExists(unit) or UnitIsDeadOrGhost(unit) == 1 then
				return false;
			end
			if not IsSlowedOrRooted(unit) then
				return false;
			end
			if data.paladin.HandActive(unit) then
				return false;
			end
			if not ni.spell.valid(unit, 1044, false, true, true) then
				return false;
			end
			return true;
		end
		
		if canFreedom("player") then
			return "player";
		end
		if tankUnit ~= nil and canFreedom(tankUnit) then
			return tankUnit;
		end
		for i = 1, #ni.members do
			local m = ni.members[i];
			if m and m.unit and (tankUnit == nil or not UnitIsUnit(m.unit, tankUnit))
				and not UnitIsUnit(m.unit, "player") and canFreedom(m.unit) then
				return m.unit;
			end
		end
		return nil;
	end
	
	local function CountAround(unit, radius, hpLimit)
		local list = ni.members.inrangebelow(unit, radius, hpLimit);
		local count = 0;
		if list ~= nil then
			count = #list;
		end
		if unit ~= "player" and GetNumRaidMembers() > 0 then
			local php = ni.player.hp();
			if php ~= nil and php < hpLimit then
				local dist = ni.unit.distance("player", unit);
				if dist ~= nil and dist <= radius then
					count = count + 1;
				end
			end
		end
		return count;
	end
	
	local function EnemiesNearTank(tank, radius)
		if tank == nil or not ni.unit.exists(tank) then
			return 0;
		end
		local now = GetTime();
		local cache = _G.SmartTankMobCache;
		if not cache then
			cache = { time = 0, guid = nil, count = 0, radius = 0 };
			_G.SmartTankMobCache = cache;
		end
		local guid = UnitGUID(tank);
		if cache.guid == guid and cache.radius == radius and (now - cache.time) < 0.5 then
			return cache.count;
		end
		local count = 0;
		if ni.objects ~= nil and ni.unit.enemiesinrange ~= nil then
			local list = ni.unit.enemiesinrange(tank, radius);
			if list ~= nil then
				count = #list;
			end
		end
		cache.guid = guid;
		cache.time = now;
		cache.count = count;
		cache.radius = radius;
		return count;
	end
	
	
	-- Short-lived cache for "enemies in range" scans: the object list is rebuilt on
	-- every call, and both Turn Evil and Hammer of Wrath run on the same tick.
	local function CachedEnemiesInRange(unit, radius)
		local now = GetTime();
		local cache = _G.SmartEnemiesCache;
		if not cache then
			cache = { time = 0, key = nil, radius = 0, list = { } };
			_G.SmartEnemiesCache = cache;
		end
		local key = tostring(unit);
		if unit ~= "player" then
			local guid = UnitGUID(unit);
			key = key.."|"..tostring(guid);
		end
		if cache.key == key and cache.radius == radius and (now - cache.time) < 0.25 then
			return cache.list;
		end
		local list = nil;
		if ni.unit.enemiesinrange ~= nil then
			list = ni.unit.enemiesinrange(unit, radius);
		end
		if list == nil then
			list = { };
		end
		cache.key = key;
		cache.time = now;
		cache.radius = radius;
		cache.list = list;
		return list;
	end
	
	local function OnLoad()
		ni.GUI.AddFrame("Holy_DarhangeR", items);
	end
	local function OnUnLoad()  
		ni.GUI.DestroyFrame("Holy_DarhangeR");
	end
	
	local queue = {
		"Window",
		"Universal pause",
		"Seal of Wisdom/Light",
		"Cancel Righteous Fury",
		"Non Combat Healing",
		"Auto Track Undeads",
		"Combat specific Pause",
		"Healthstone (Use)",
		"Heal Potions (Use)",
		"Mana Potions (Use)",
		"Racial Stuff",
		"Exorcism",
		"Aura Mastery",
		"Hand of Sacrifice (Member)",
		"Hand of Salvation (Member)",
		"Valithria Heal",
		"Smart Holy Rotation",
		"Hammer of Wrath (Auto Target)",
		"Turn Evil (Auto Use)",
		"Control (Member)",
		"Hand of Freedom (Member)",
	}
	local abilities = {
		-----------------------------------
		["Universal pause"] = function()
			if (HolyPause()
			or data.PlayerDebuffs("player")) then
			return true
			end
			ni.vars.debug = select(2, GetSetting("Debug"));
		end,
		-----------------------------------
		["Auto Track Undeads"] = function()
			if ni.player.hasglyph(57947) then
				if not UnitAffectingCombat("player") 
					and GetTime() - data.paladin.LastTrack > 8 then
					SetTracking(nil);	
				end
				-- Undead --				
				if UnitAffectingCombat("player")
					and ni.unit.exists("target")
					and ni.unit.creaturetype("target") == 6
					and ni.spell.available(5502) 
					and GetTime() - data.paladin.LastTrack > 8 then 
					data.paladin.LastTrack = GetTime()		  
					ni.spell.cast(5502)
				end				
			end
		end,
		-----------------------------------
		["Seal of Wisdom/Light"] = function()
			-- Deterministic seal choice when both seal glyphs are inscribed:
			-- Wisdom below 65% mana, Light above it (no GCD flip-flop).
			if ni.spell.available(20166)
				and ni.player.hasglyph(54940)
				and not ni.player.buff(20166)
				and ((ni.player.power() or 100) < 65
				or not ni.player.hasglyph(54943)) then 
				ni.spell.cast(20166)
				return true
			end
			-- Below 65% mana Seal of Wisdom takes over (auto-maintained by the
			-- Smart Holy Rotation block); without this guard the profile would
			-- flip-flop Light <-> Wisdom every GCD.
			if ni.spell.available(20165)
				and ni.player.hasglyph(54943)
				and not ni.player.buff(20165)
				and (ni.player.power() or 100) >= 65 then 
				ni.spell.cast(20165)
				return true
				else
				if not ni.player.hasglyph(54943)
					and not ni.player.hasglyph(54940)
					and not ni.player.buff(20166) then
					ni.spell.cast(20166)
					return true
				end
			end
		end,
		-----------------------------------
		["Cancel Righteous Fury"] = function()
			local p="player" for i = 1,40 
			do local _,_,_,_,_,_,_,u,_,_,s=UnitBuff(p,i)
				if u==p and s==25780 then
					CancelUnitBuff(p,i) 
					break;
				end
			end 
		end,
		-----------------------------------
		["Non Combat Healing"] = function()
			local value, enabled = GetSetting("noncombatheal");
			-- Out of combat the affix debuff still ticks: keep the group above
			-- the affix threshold (+1) even between pulls.
			local healCap = tonumber(value) or 95;
			local affixState = _G.SmartHolyAffixState;
			local affixHP = 0;
			if affixState ~= nil and affixState.targetHP ~= nil then
				if GetTime() < (affixState.untilTime or 0) and affixState.targetHP > 0 then
					affixHP = affixState.targetHP;
				end
			end
			for i = 1, #ni.members do
				local affixNowHP = GetHealAffixTargetHP(ni.members[i].unit);
				if affixNowHP ~= nil and affixNowHP > affixHP then
					affixHP = affixNowHP;
				end
			end
			if affixHP > 0 and (affixHP + 1) > healCap then
				healCap = affixHP + 1;
			end
			-- Mana guard: between pulls is the only real regeneration window, so
			-- do not spend Flash of Light (and reset the 5-second rule) on a
			-- nearly full member when mana is low. A real emergency (HP < 45)
			-- still overrides the guard.
			local ncManaOK = (ni.player.power() > 55) or ((ni.members[1].hp or 100) < 45);
			if enabled and ncManaOK
				and not UnitAffectingCombat("player")
				and ni.spell.available(48785) then
				if ni.members[1].hp < healCap
					and not PlayerMovingNow()
					and ni.spell.valid(ni.members[1].unit, 48785, false, true, true) then
					ni.spell.cast(48785, ni.members[1].unit)
					return true
				end
			end
		end,
		-----------------------------------
		["Combat specific Pause"] = function()
			if UnitAffectingCombat("player") then
				return false
			end
			for i = 1, #ni.members do
				if UnitAffectingCombat(ni.members[i].unit) then
					return false
				end
			end
			
			-- Предварительная Частица Света (53563), Священный щит (53601) и Правосудие света (20271) только когда танк в бою
			if GcdReady()
				and (GetTime() - (_G.SmartHolyPreBuffAt or 0)) >= 1.2
				and not ni.player.iscasting()
				and not ni.player.ischanneling()
				and not IsMounted()
				and ni.unit.buff("player", 430) == nil
				and ni.unit.buff("player", 433) == nil then
				
				local function IsValidTankPlayer(u)
					return type(u) == "string"
					and UnitExists(u) == 1
					and UnitIsDeadOrGhost(u) ~= 1
					and UnitIsPlayer(u) == 1
					and UnitCanAssist("player", u) == 1;
				end
				
				local focusTank = IsValidTankPlayer("focus") and "focus" or nil;
				local t1 = (ni.tanks and ni.tanks()) or nil;
				local mtUnit = (IsValidTankPlayer(t1)
					and UnitIsUnit(t1, "player") ~= 1
				and (focusTank == nil or UnitIsUnit(t1, focusTank) ~= 1)) and t1 or nil;
				local primaryTank = focusTank or mtUnit;
				
				
				-- 1. Вешаем Частицу Света (53563) на фокус (или на танка в 5-ппл без фокуса)
				local beaconUnit = focusTank or mtUnit;
				if beaconUnit ~= nil then
					local beaconName1 = GetSpellInfo(53563);
					local beaconName2 = GetSpellInfo(160428);
					local hasBeacon = (beaconName1 ~= nil and ni.unit.buff(beaconUnit, beaconName1) ~= nil)
					or (beaconName2 ~= nil and ni.unit.buff(beaconUnit, beaconName2) ~= nil);
					if not hasBeacon and ni.spell.available(53563, true)
						and ni.spell.valid(beaconUnit, 53563, false, true, true) then
						_G.SmartHolyPreBuffAt = GetTime();
						ni.spell.cast(53563, beaconUnit);
						return true;
					end
				end
				
				-- 2. Вешаем Священный щит (53601) на живого игрока-танка (работает и без фокуса в 5-ппл)
				local sacredName = GetSpellInfo(53601);
				if sacredName ~= nil and primaryTank ~= nil then
					local mtMySacred = (mtUnit ~= nil) and (ni.unit.buff(mtUnit, sacredName, "player") ~= nil) or false;
					local focusMySacred = (focusTank ~= nil) and (ni.unit.buff(focusTank, sacredName, "player") ~= nil) or false;
					if not mtMySacred and not focusMySacred then
						local sacredTarget = primaryTank;
						if mtUnit ~= nil and ni.unit.buff(mtUnit, sacredName) ~= nil and focusTank ~= nil then
							sacredTarget = focusTank;
						end
						if ni.unit.buff(sacredTarget, sacredName) == nil
							and ni.spell.available(53601, true)
							and ni.spell.valid(sacredTarget, 53601, false, true, true) then
							_G.SmartHolyPreBuffAt = GetTime();
							ni.spell.cast(53601, sacredTarget);
							return true;
						end
					end
				end
				
				-- 3. Правосудие света (20271) по цели танка строго после входа танка и моба в бой
				if primaryTank ~= nil and UnitAffectingCombat(primaryTank) == 1 then
					local tankEnemy = primaryTank .. "target";
					if UnitExists(tankEnemy) == 1
						and UnitCanAttack("player", tankEnemy) == 1
						and UnitIsDeadOrGhost(tankEnemy) ~= 1
						and UnitAffectingCombat(tankEnemy) == 1
						and not ni.unit.isconfused(tankEnemy)
						and not ni.unit.isfleeing(tankEnemy)
						and ni.spell.available(20271, true)
						and ni.spell.valid(tankEnemy, 20271, true, true) then
						_G.SmartHolyPreBuffAt = GetTime();
						ni.spell.cast(20271, tankEnemy);
						return true;
					end
				end
			end
		end,
		
		-----------------------------------
		["Healthstone (Use)"] = function()
			local value, enabled = GetSetting("healthstoneuse");
			local hstones = { 36894, 36893, 36892 }
			for i = 1, #hstones do
				if enabled
					and ni.player.hp() < value
					and ni.player.hasitem(hstones[i]) 
					and ni.player.itemcd(hstones[i]) == 0 then
					ni.player.useitem(hstones[i])
					return true
				end
			end	
		end,
		-----------------------------------
		["Heal Potions (Use)"] = function()
			local value, enabled = GetSetting("healpotionuse");
			local hpot = { 43569, 40087, 41166, 33447 }
			for i = 1, #hpot do
				if enabled
					and ni.player.hp() < value
					and ni.player.hasitem(hpot[i])
					and ni.player.itemcd(hpot[i]) == 0 then
					ni.player.useitem(hpot[i])
					return true
				end
			end
		end,
		-----------------------------------
		["Mana Potions (Use)"] = function()
			local value, enabled = GetSetting("manapotionuse");
			local mpot = { 43570, 40087, 42545, 33448 }
			for i = 1, #mpot do
				if enabled
					and ni.player.power() < value
					and ni.player.hasitem(mpot[i])
					and ni.player.itemcd(mpot[i]) == 0 then
					ni.player.useitem(mpot[i])
					return true
				end
			end
		end,
		-----------------------------------
		["Racial Stuff"] = function()
			local hracial = { 33697, 20572, 33702, 26297 }
			local bloodelf = { 25046, 28730, 50613 }
			local alracial = { 20594, 28880 }
			--- Undead
			if data.forsaken("player")
				and IsSpellKnown(7744)
				and ni.spell.available(7744) then
				ni.spell.cast(7744)
				return true
			end
			--- Horde race
			for i = 1, #hracial do
				if ni.members.averageof(7) < 40
					and IsSpellKnown(hracial[i])
					and ni.spell.available(hracial[i])
					and ni.spell.valid("target", 20271) then 
					ni.spell.cast(hracial[i])
					return true
				end
			end
			--- Blood Elf
			for i = 1, #bloodelf do
				if ni.player.power() < 70 
					and IsSpellKnown(bloodelf[i])
					and ni.spell.available(bloodelf[i])
					and ni.spell.valid("target", 20271) then 
					ni.spell.cast(bloodelf[i])
					return true
				end
			end
			--- Ally race
			for i = 1, #alracial do
				if ni.spell.valid("target", 20271)
					and ni.player.hp() < 20
					and IsSpellKnown(alracial[i])
					and ni.spell.available(alracial[i]) then 
					ni.spell.cast(alracial[i])
					return true
				end
			end
		end,
		-----------------------------------
		["Exorcism"] = function()
			local _, enabled = GetSetting("exorc");
			if enabled
				and ni.members[1].hp > 75
				and ni.player.power() > 75
				and ni.spell.available(48801)
				and not PlayerMovingNow() 
				and ni.spell.valid("target", 48801, true, true) then
				ni.spell.cast(48801, "target")
				return true
			end
		end,
		-----------------------------------
		["Aura Mastery"] = function()
			local _, enabled = GetSetting("auramastery");
			local valueHp = GetSetting("auramasteryhp");
			local valueCount = GetSetting("auramasterycount");
			-- Master of Auras is a long cooldown, so it is kept for boss fights only;
			-- trash pulls get the resistance aura swap instead (see the reactive block).
			if enabled and IsBossFightNow()
				and ni.members.averageof(valueCount) < valueHp	
				and ni.spell.available(31821) then
				ni.spell.cast(31821)
				return true
			end
		end,
		-----------------------------------
		["Hand of Sacrifice (Member)"] = function()
			local value, enabled = GetSetting("handsacrifice");
			if enabled
				and #ni.members > 1	
				and ni.spell.available(6940) then
				if ni.members[1].range
					and ni.members[1].hp < value
					and ni.player.hp() >= 65
					and not ni.members[1].istank
					and not data.paladin.HandActive(ni.members[1].unit)
					and ni.spell.valid(ni.members[1].unit, 6940, false, true, true) then
					ni.spell.cast(6940, ni.members[1].unit)
					return true
				end
			end
		end,
		-----------------------------------
		["Hand of Salvation (Member)"] = function()
			local _, enabled = GetSetting("salva")
			if enabled
				and GcdReady()
				and #ni.members > 1
				and (not tankCriticalState)
				and ni.spell.available(1038)
				and data.CombatStart(10) then
				for i = 1, #ni.members do
					local m = ni.members[i];
					if m and m.unit and m.range
						and ni.unit.exists(m.unit) and UnitIsDeadOrGhost(m.unit) ~= 1
						and (not IsTankByUnit(m.unit, tankUnitRef))
						and (not data.paladin.HandActive(m.unit)) then
						local hp = ni.unit.hp(m.unit) or 100;
						local threat = tonumber(m.threat) or 0;
						if threat >= 2 and hp < 85
							and ni.spell.valid(m.unit, 1038, false, true, true) then
							ni.spell.cast(1038, m.unit)
							return true
						end
					end
				end
			end
		end,
		-----------------------------------
		["Valithria Heal"] = function()
			local t1 = (ni.tanks and ni.tanks()) or nil
			local tank = (type(t1) == "string") and t1 or "focus"
			if ni.unit.exists("boss1") then
				if ni.unit.id("boss1") == 36789 
					and ni.unit.hp("boss1") < 100 then
					local BofLBoss, _, _, _, _, _, BofLBoss_time = ni.unit.buff("boss1", 53563, "player")
					local SCBoss, _, _, _, _, _, SCBoss_time = ni.unit.buff("boss1", 53601, "player")
					local SCtank, _, _, _, _, _, SCtank_time = ni.unit.buff(tank, 53601, "player")
					local SelfSCtank = ni.unit.buff(tank, 53601)		
					local SelfSCBoss = ni.unit.buff("boss1", 53601)
					-- Put Beacon on Boss --         
					if (not BofLBoss
					or (BofLBoss_time ~= nil and BofLBoss_time > 0 and BofLBoss_time - GetTime() < 2))
					and ni.spell.available(53563)
					and ni.spell.valid("boss1", 53563, false, true, true) then
					ni.spell.cast(53563, "boss1")
					return true
					end
					-- Put Sacred on Boss --
					if (not SelfSCBoss
					or (SCBoss_time ~= nil and SCBoss_time > 0 and SCBoss_time - GetTime() < 2))
					and ni.spell.available(53601)
					and ni.spell.valid("boss1", 53601, false, true, true) then
					ni.spell.cast(53601, "boss1")
					return true
					end
					if SelfSCBoss
						and ni.unit.exists(tank)
						and (not SelfSCtank
						or (SCtank_time ~= nil and SCtank_time > 0 and SCtank_time - GetTime() < 2))
						and ni.spell.available(53601)
						and ni.spell.valid(tank, 53601, false, true, true) then
						ni.spell.cast(53601, tank)
						return true
					end         
					-- Heal Boss with Holy Light --
					if not PlayerMovingNow()
						and ni.members[1].hp > 80        
						and ni.spell.available(48782)
						and GetTime() - data.paladin.LastHoly > 6
						and ni.spell.valid("boss1", 48782, false, true, true) then
						ni.spell.cast(48782, "boss1")
						data.paladin.LastHoly = GetTime()        
						return true
					end
					-- Heal Boss with Flash of Light --    
					if not PlayerMovingNow()
						and ni.members[1].hp > 80        
						and ni.spell.available(48785)
						and ni.unit.buffremaining("boss1", 66922, "player") < ni.spell.casttime(48785)
						and ni.spell.valid("boss1", 48785, false, true, true) then
						ni.spell.cast(48785, "boss1")    
						return true
					end
				end
			end
		end,
		-----------------------------------
		["Smart Holy Rotation"] = function()
			local hist = _G.SmartHolyHist;
			if not hist then
				hist = {};
				_G.SmartHolyHist = hist;
			end
			
			-- Auto-cancel Divine Sacrifice (64205): the damage redirected onto the
			-- paladin must never become lethal. Cancel early while our own HP is
			-- low, once the 1.5s redirect window has passed, or immediately if
			-- Hand of Sacrifice is also active on us.
			local dsName = GetSpellInfo(64205);
			if dsName ~= nil and ni.unit.buff("player", 64205) ~= nil then
				local dsNow = GetTime();
				local dsAt = _G.SmartHolySacrificeAt or 0;
				local dsHP = ni.player.hp() or 100;
				local dsHand = (ni.unit.buff("player", 6940) ~= nil);
				if dsHP < 60
					or (dsNow - dsAt) >= 1.5
					or dsHand then
					CancelUnitBuff("player", dsName);
				end
			end
			
			-- Self roots (Keristrasza 192557 and any root in ROOT_SPELLS): free
			-- the paladin first so the heal cycle is not stuck behind a root.
			-- Hand of Freedom goes on ourselves; the instant section below still
			-- uses Holy Shock for the actual heal while we are moving.
			if GcdReady() and ni.spell.available(1044, true)
				and not data.paladin.HandActive("player") then
				local _, freedomOn = GetSetting("freedom");
				if freedomOn then
					local keriRoot = GetSpellInfo(192557);
					local hasRoot = (keriRoot and ni.unit.debuff("player", keriRoot) ~= nil);
					if not hasRoot then
						for spellId, _ in pairs(webRootDebuffs) do
							local rootName = GetSpellInfo(spellId);
							if rootName and ni.player.debuff(rootName) then
								hasRoot = true;
								break;
							end
						end
					end
					if hasRoot then
						ni.spell.cast(1044, "player");
						return true;
					end
				end
			end
			
			function _G.PlayerHasForbearance()
				if (_G.SmartHolyForbUntil or 0) > GetTime() then
					return true;
				end
				local fName = GetSpellInfo(25771);
				if (fName ~= nil and ni.unit.debuff("player", fName) ~= nil)
					or ni.unit.debuff("player", "Воздержанность") ~= nil
					or ni.unit.debuff("player", "Forbearance") ~= nil then
					return true;
				end
				for d = 1, 40 do
					local dName, _, _, _, _, _, _, _, _, _, dId = UnitDebuff("player", d);
					if not dName then break; end
					if dId == 25771
						or dName == fName
						or dName == "Воздержанность"
						or dName == "Forbearance" then
						return true;
					end
				end
				return false;
			end
			
			-- Aura switching is DB-driven only: Paladin_BossDB.auraBySpell.
			-- No hard-coded spell->aura map here; see bossHelper.GetRaidCastAura / GetRaidDebuffAura.
			if UnitAffectingCombat("player") == 1 then
				-- Divine Protection stays here: it is a defensive, not aura routing.
				local bossUnits = { "boss1", "boss2", "boss3", "boss4", "target", "focustarget" };
				for i = 1, #bossUnits do
					local bu = bossUnits[i];
					if UnitExists(bu) == 1 and UnitIsDeadOrGhost(bu) ~= 1 then
						local cName = UnitCastingInfo(bu) or UnitChannelInfo(bu);
						if cName == GetSpellInfo(61463) or cName == GetSpellInfo(191400) then
							if (not PlayerHasForbearance()) and ni.unit.buff("player", 642) == nil
								and ((GetTime() - (_G.SmartHolyDPTry or 0)) >= 0.8)
								and ni.spell.available(498, true) then
								_G.SmartHolyDPTry = GetTime();
								ni.spell.cast(498);
							end
						end
					end
				end
				local needAura = nil;
				if bossHelper.GetRaidCastAura then
					needAura = bossHelper.GetRaidCastAura();
				end
				if needAura == nil and bossHelper.GetRaidDebuffAura then
					needAura = bossHelper.GetRaidDebuffAura();
				end
				if needAura ~= nil then
					if ni.unit.buff("player", needAura, "player") == nil then
						if GcdReady() and ni.spell.available(needAura) then
							ni.spell.cast(needAura);
							return true;
						end
					elseif IsBossFightNow() and ni.spell.available(31821) then
						-- Aura already up: keep Master of Auras for bosses only.
						ni.spell.cast(31821);
					end
				end
			end
			
			-- Preventive Illumination on boss dangerous cast (massSaveCasts); 64205 fires only on real group drop
			if bossHelper.ShouldBurstOnBossCast and bossHelper.ShouldBurstOnBossCast() then
				local diName = GetSpellInfo(31842);
				if diName ~= nil and ni.unit.buff("player", diName) == nil
					and ni.spell.available(31842, true) then
					ni.spell.cast(31842);
				end
			end
			
			
			
			-- 25+ Keys Utility (5-man only; in raids handled safely at the bottom of rotation):
			if UnitAffectingCombat("player") == 1 and (not inRaid) and GcdReady()
				and ni.player.buffremaining(53657) < 3
				and not tankCritical and scanEffHP > 50 then
				local jTarget = (UnitExists("target") == 1 and UnitCanAttack("player", "target") == 1 and UnitIsDeadOrGhost("target") ~= 1) and "target"
				or ((UnitExists("focustarget") == 1 and UnitCanAttack("player", "focustarget") == 1 and UnitIsDeadOrGhost("focustarget") ~= 1) and "focustarget" or nil);
				if jTarget ~= nil and ni.spell.available(20271, true)
					and ni.spell.valid(jTarget, 20271, false, true, true) then
					ni.spell.cast(20271, jTarget);
					return true;
				end
			end
			
			-- B) Emergency interrupt/stun on casting mobs & bosses (160417 Rebuke / 48817 / 10308)
			if UnitAffectingCombat("player") == 1
				and not tankCritical and scanEffHP > 60 then
				local stunUnits = { "target", "focus" };
				for i = 1, #stunUnits do
					local su = stunUnits[i];
					if UnitExists(su) == 1 and UnitCanAttack("player", su) == 1
						and UnitIsDeadOrGhost(su) ~= 1 then
						local cName, _, _, _, cStart, cEnd, _, _, notInterruptible = UnitCastingInfo(su);
						local isChannel = false;
						if cName == nil then
							cName, _, _, _, cStart, cEnd, _, notInterruptible = UnitChannelInfo(su);
							isChannel = true;
						end
						local kickReadyTime = false;
						if cName ~= nil and not notInterruptible and cStart ~= nil and cEnd ~= nil then
							local nowMs = GetTime() * 1000;
							local totalMs = cEnd - cStart;
							local elapsedMs = nowMs - cStart;
							local remMs = cEnd - nowMs;
							if isChannel then
								kickReadyTime = (elapsedMs >= 350);
								else
								kickReadyTime = (totalMs > 0 and (elapsedMs / totalMs) >= 0.45) or (remMs <= 750);
							end
						end
						if kickReadyTime then
							if RebukeReadyNow()
								and (ni.unit.distance("player", su) or 99) <= 5 then
								ni.spell.cast(160417, su);
							end
							if GcdReady() and UnitLevel(su) ~= -1 then
								local cType = UnitCreatureType(su);
								if (cType == "Нежить" or cType == "Демон" or cType == "Undead" or cType == "Demon")
									and ni.spell.available(48817, true)
									and (ni.unit.distance("player", su) or 99) <= 9 then
									ni.spell.cast(48817);
									return true;
								end
								if ni.spell.available(10308, true)
									and ni.spell.valid(su, 10308, false, true, true) then
									ni.spell.cast(10308, su);
									return true;
								end
							end
						end
					end
				end
			end
			
			
			
			
			-- C) Hand of Freedom (1044) on rooted/snared ally ONLY when endangered (HP < 65%)
			if UnitAffectingCombat("player") == 1 and GcdReady()
				and ni.spell.available(1044, true) then
				local _, freedomOn = GetSetting("freedom");
				if freedomOn then
					for i = 1, #ni.members do
						local fm = ni.members[i];
						if fm and fm.unit and fm.range and fm.unit ~= "player"
							and ni.unit.exists(fm.unit) and UnitIsDeadOrGhost(fm.unit) ~= 1
							and (ni.unit.hp(fm.unit) or 100) < 65
							and RootedUnit(fm.unit)
							and not data.paladin.HandActive(fm.unit)
							and ni.spell.valid(fm.unit, 1044, false, true, true) then
							ni.spell.cast(1044, fm.unit);
							return true;
						end
					end
				end
			end
			
			-- Melee weaving (Seal of Wisdom mana regen): sits at the very top of
			
			
			-- Melee weaving (Seal of Wisdom mana regen): sits at the very top of
			
			
			-- Melee weaving (Seal of Wisdom mana regen): sits at the very top of
			-- the combat cycle so auto-attack runs in the micro-windows between
			-- heals. Never returns true, never delays a heal. If the current
			-- target is dead / out of melee it picks the closest hostile mob
			-- within 5 yards. Casting and channelling are never interrupted.
			-- Окно автоатаки (Melee weaving) для регена маны через Печать мудрости:
			-- срабатывает, когда мана < 92%, мы не кастуем и в радиусе 5 ярдов есть цель в бою.
			if UnitAffectingCombat("player") == 1
				and (ni.player.power() or 100) < 92
				and GetTime() - (_G.SmartHolyMeleeAt or 0) >= 0.25 then
				_G.SmartHolyMeleeAt = GetTime();
				local meleeUnit = nil;
				local meleeName = nil;
				local meleeSwitched = false;
				local hasFriendlyTarget = (UnitExists("target") == 1 and UnitCanAssist("player", "target") == 1 and UnitIsDeadOrGhost("target") ~= 1);
				
				if UnitExists("target") == 1
					and UnitCanAttack("player", "target") == 1
					and UnitIsDeadOrGhost("target") ~= 1
					and (ni.unit.distance("player", "target") or 99) <= 5 then
					meleeUnit = UnitGUID("target");
					elseif not hasFriendlyTarget then
					-- Сначала проверяем босса или цель танка в 5 ярдах, чтобы не бить случайный контроль
					local prioEnemies = { "boss1", "focustarget", "targettarget" };
					for p = 1, #prioEnemies do
						local pu = prioEnemies[p];
						if UnitExists(pu) == 1 and UnitCanAttack("player", pu) == 1
							and UnitIsDeadOrGhost(pu) ~= 1
							and (ni.unit.distance("player", pu) or 99) <= 5 then
							meleeUnit = UnitGUID(pu);
							meleeName = UnitName(pu);
							break;
						end
					end
					if meleeUnit == nil then
						local enemies = ni.unit.enemiesinrange("player", 5);
						local bestDist = 99;
						for i = 1, #enemies do
							local e = enemies[i];
							if e ~= nil and e.guid ~= nil and (e.distance or 99) <= 5 then
								local d = e.distance or 99;
								if d < bestDist
									and UnitAffectingCombat(e.guid) ~= nil
									and not ni.unit.isstunned(e.guid)
									and not ni.unit.isconfused(e.guid)
									and not ni.unit.isfleeing(e.guid) then
									meleeUnit = e.guid;
									meleeName = e.name;
									bestDist = d;
								end
							end
						end
					end
					if meleeUnit ~= nil then
						meleeSwitched = true;
						ni.player.target(meleeUnit);
						if UnitGUID("target") ~= meleeUnit and meleeName ~= nil then
							TargetUnit(meleeName);
						end
					end
				end
				
				if meleeUnit ~= nil then
					if meleeSwitched or not IsCurrentSpell(6603) then
						ni.player.runtext("/startattack");
					end
					local mNow = GetTime();
					local atkSpeed = UnitAttackSpeed("player") or 2.0;
					local lastSwing = _G.SmartHolyLastSwingAt or 0;
					if (not ni.player.iscasting()) and (not ni.player.ischanneling())
						and (ni.player.power() or 100) < 82
						and (not tankCritical) and (not tankHeavy)
						and (scanEffHP or 100) >= 75 and (tankHP or 100) >= 75
						and (mNow - lastSwing) >= atkSpeed then
						_G.SmartHolyLastSwingAt = mNow;
						_G.SmartHolySwingHoldUntil = mNow + 0.15;
					end
				end
			end
			
			if (_G.SmartHolySwingHoldUntil or 0) > GetTime()
				and (not tankCritical) and (scanEffHP or 100) >= 72 and (tankHP or 100) >= 72 then
				return false;
			end
			
			
			
			local plea, pleaOn = GetSetting("plea");
			local shockT, shockOn = GetSetting("shock");
			local flashT, flashOn = GetSetting("flash");
			local lightT, lightOn = GetSetting("light");
			local overT, overOn = GetSetting("overheal");
			local judgeT, judgeOn = GetSetting("judgement");
			local layT, layOn = GetSetting("layhands");
			local protT, protOn = GetSetting("divprot");
			local _, divShieldOn = GetSetting("divshield");
			local hopT, hopOn = GetSetting("handofprot");
			plea = plea or 85;
			shockT = shockT or 90;
			flashT = flashT or 85;
			lightT = lightT or 65;
			overT = overT or 90;
			judgeT = judgeT or 90;
			layT = layT or 20;
			protT = protT or 35;
			hopT = tonumber(hopT) or 20;
			local beaconHP = GetSetting("beaconpct");
			local clusterR = GetSetting("clusterradius");
			local shockMin = GetSetting("shockmin");
			local shockR = GetSetting("shockradius");
			local shockDump = GetSetting("shockdump");
			beaconHP = tonumber(beaconHP) or 35;
			clusterR = tonumber(clusterR) or 8;
			shockMin = tonumber(shockMin) or 3;
			local shockFloor = (data.youInRaid() and 3) or 2;
			if shockMin < shockFloor then shockMin = shockFloor; end
			shockR = tonumber(shockR) or SHOCK_RADIUS;
			shockDump = tonumber(shockDump) or 90;
			if shockDump > shockT then shockDump = shockT; end
			
			-- Heal-affix support: while any member carries a debuff listed in
			-- HEAL_AFFIX_SPELLS (e.g. 83610 "Мучительный"), the healing core must
			-- hold members above the affix threshold instead of the normal ones.
			-- The member scan is throttled to one pass per 0.35s.
			local affixState = _G.SmartHolyAffixState;
			if affixState == nil then
				affixState = { untilTime = 0, targetHP = 0, lastScan = 0, bossOverheal = false };
				_G.SmartHolyAffixState = affixState;
			end
			local affixNow = GetTime();
			if (affixNow - (affixState.lastScan or 0)) >= 0.35 then
				affixState.lastScan = affixNow;
				affixState.bossOverheal = false;
				for i = 1, #ni.members do
					local am = ni.members[i];
					if am and am.unit and am.range
						and ni.unit.exists(am.unit) and UnitIsDeadOrGhost(am.unit) ~= 1 then
						-- 1) Проверка аффиксов ключей (Мучительный и др.)
						local affixHPNow = GetHealAffixTargetHP(am.unit);
						if affixHPNow ~= nil then
							affixState.untilTime = affixNow + 5;
							if affixHPNow > (affixState.targetHP or 0) then
								affixState.targetHP = affixHPNow;
							end
						end
						-- 2) Проверка рейдовых дебаффов из Paladin_BossDB под заливку на 100%
						for spellId, _ in pairs(overhealDebuffs) do
							local dName = GetSpellInfo(spellId);
							if dName and ni.unit.debuff(am.unit, dName) ~= nil then
								affixState.bossOverheal = true;
								break;
							end
						end
					end
				end
			end
			
			-- Боссы из tankOverhealBosses (Лоскутик, Разувий, Сартарион, Алгалон, Тухлопуз):
			-- непрерывный оверхил танка Светом небес на 100% ХП, AntiOverheal не обрывает каст.
			local bossTankOverheal = (bossHelper.IsTankOverhealBoss and bossHelper.IsTankOverhealBoss()) or false;
			isTankOnly = ((GetNumRaidMembers() or 0) <= 5) and (bossHelper and bossHelper.IsTankOnlyBoss and bossHelper.IsTankOnlyBoss()) or false;
			
			if affixState.bossOverheal or bossTankOverheal or isTankOnly then
				
				-- Заливаем цель в 100% столб (и Световым шоком, и Светом небес)
				if flashT < 100 then flashT = 100; end
				if shockDump < 99 then shockDump = 99; end
				if overT < 101 then overT = 101; end
				elseif affixNow < (affixState.untilTime or 0) and (affixState.targetHP or 0) > 0 then
				local affixTarget = affixState.targetHP;
				if flashT < affixTarget then
					flashT = affixTarget;
				end
				local affixShock = affixTarget - 1;
				if shockDump < affixShock then
					shockDump = affixShock;
				end
				local affixOver = affixTarget + 4;
				if overT < affixOver then
					overT = affixOver;
				end
			end
			
			local beaconRedirT = tonumber(GetSetting("beaconredir")) or 95;
			local beaconClusterW = tonumber(GetSetting("beaconcluster")) or 1400;
			local beaconDtpsW = tonumber(GetSetting("beacondtps")) or 0.5;
			-- Пре-каст Света небес (48782) перед спадом Мертвой ауры / noHealDebuffs
			if bossHelper.TryPrecastHolyLight and bossHelper.TryPrecastHolyLight(PlayerMovingNow()) then
				return true;
			end
			-- Непрерывный оверхил танков на боссах с ваншот-механикой (Лоскутик и др.)
			if bossHelper.TryBossTankOverheal and bossHelper.TryBossTankOverheal(PlayerMovingNow()) then
				return true;
			end
			-- Приоритетный прохил опасных меток (Ледяной взрыв Кел'Тузада, кокон Мексны, Рок Лотхиба)
			local markUnit = bossHelper.GetRaidOverhealTarget and bossHelper.GetRaidOverhealTarget() or nil;
			if markUnit ~= nil then
				if ni.spell.available(48825) and not NoHealBlocked(SPELL.shock, markUnit) and ni.spell.valid(markUnit, 48825, false, true, true) then
					ni.spell.cast(48825, markUnit);
					return true;
				end
				if not PlayerMovingNow()
					and not UnitCastingInfo("player")
					and not UnitChannelInfo("player")
					and ni.spell.available(48782)
					and not NoHealBlocked(SPELL.light, markUnit)
					and ni.spell.valid(markUnit, 48782, false, true, true) then
					ni.spell.cast(48782, markUnit);
					return true;
				end
			end
			
			
			if beaconRedirT < beaconHP then beaconRedirT = beaconHP; end
			overLookWindow = tonumber(GetSetting("overlook")) or 0.3;
			if overLookWindow < 0 then overLookWindow = 0; end
			local tankHPt = GetSetting("tankhp");
			local tankMissT = GetSetting("tankmiss");
			local tankDtpsT = GetSetting("tankdtps");
			local tankMobsT = GetSetting("tankmobs");
			local manaSafe = GetSetting("manasafe");
			tankHPt = tonumber(tankHPt) or 80;
			local t1, t2 = (ni.tanks and ni.tanks()) or nil;
			local tUnit = (type(t1) == "string" and t1)
			or (UnitExists("focus") == 1 and UnitCanAssist("player", "focus") == 1 and "focus") or nil;
			-- On tankOverheal/tankOnly prefer tank with my Beacon when role is unknown.
			if (bossTankOverheal or isTankOnly) then
				local tuList = { t1, t2, "focus" };
				for i = 1, #tuList do
					local tu = tuList[i];
					if type(tu) == "string" and ni.unit.exists(tu)
						and (ni.unit.buff(tu, SPELL.beacon, "player") ~= nil
						or ni.unit.buff(tu, 160430, "player") ~= nil) then
						tUnit = tu;
						break;
					end
				end
			end
			local tMax = (tUnit and UnitHealthMax(tUnit)) or 30000;
			if tMax <= 0 then tMax = 30000; end
			tankMissT = math.floor(tMax * 0.16);
			if tankMissT < 2800 then tankMissT = 2800; end
			if tankMissT > 7500 then tankMissT = 7500; end
			tankDtpsT = math.floor(tMax * 0.09);
			if tankDtpsT < 1500 then tankDtpsT = 1500; end
			if tankDtpsT > 4200 then tankDtpsT = 4200; end
			tankMobsT = tonumber(tankMobsT) or 3;
			manaSafe = tonumber(manaSafe) or 30;
			if tankMobsT < 0 then tankMobsT = 0; end
			
			local inRaid = (GetNumRaidMembers() or 0) > 5;
			local function HasAnyBeacon(u)
				if not u or not ni.unit.exists(u) then return false; end
				local b1 = GetSpellInfo(53563); -- Частица света
				if b1 and ni.unit.buff(u, b1) ~= nil then return true; end
				local b2 = GetSpellInfo(160428) or "Частица веры";
				if b2 and ni.unit.buff(u, b2) ~= nil then return true; end
				for i = 1, 40 do
					local name, _, _, _, _, _, _, _, _, _, id = UnitBuff(u, i);
					if not name then break; end
					if id == 53563 or id == 160428 then
						return true;
					end
				end
				return false;
			end
			
			
			local function PickHealTarget(primary)
				if DirectHealAllowed(primary) then return primary; end
				if tankUnit ~= nil and DirectHealAllowed(tankUnit) then return tankUnit; end
				return nil;
			end
			
			
			
			local now = GetTime();
			-- Read the REAL Holy Light cast time from our own cast bar one tick
			-- after a cast started (haste, Light's Grace and buffs included).
			if hlMeasurePending then
				local mDur, _, _, mName = CastWindow("player");
				if mDur ~= nil and mName ~= nil then
					local _, _, _, _, _, _, mId = GetSpellInfo(mName);
					if mId == SPELL.light and mDur >= 0.8 and mDur <= HL_CAST_BASE then
						hlCastMeasured = mDur;
					end
					hlMeasurePending = false;
					elseif (not ni.player.iscasting()) and (not ni.player.ischanneling()) then
					hlMeasurePending = false;
				end
			end
			-- GCD reserve for the boss pre-cast: when a suitable boss wind-up is
			-- within 1.5s of the window, non-urgent GCD spells are skipped so the
			-- 1.5s Holy Light can start exactly on time.
			local pScanU, pScanEnd, pScanRem, pScanMax, pScanInside = BossPrecastScan();
			if pScanU == nil then
				preCastHandled = nil;
				preCastStart = 0;
				precastSoonActive = false;
				else
				if pScanInside then
					precastSoonActive = true;
					else
					precastSoonActive = ((pScanRem - pScanMax) <= 1.5);
				end
				-- Reset handled marker when boss switched to a different cast end.
				if preCastHandled ~= nil and pScanEnd ~= nil then
					if math.abs((preCastHandled or 0) - pScanEnd) > 0.1 then
						preCastHandled = nil;
						preCastStart = 0;
					end
				end
			end
			local function GetUnitThreat(unit)
				if unit == nil or not ni.unit.exists(unit) then
					return 0, 0, 0, 100;
				end
				local key = tostring(unit);
				if UnitIsUnit(unit, "player") then
					key = "player";
				end
				
				local hpPct = ni.unit.hp(unit) or 100;
				local max = UnitHealthMax(unit) or 1;
				if max <= 0 then
					max = 1;
				end
				local cur = UnitHealth(unit) or max;
				local missing = max - cur;
				if missing < 0 then
					missing = 0;
				end
				
				local st = hist[key];
				if st == nil then
					st = { time = now, hp = cur, dtps = 0, holdUntil = 0 };
					hist[key] = st;
				end
				
				local dt = now - st.time;
				local drop = st.hp - cur;
				
				if UnitAffectingCombat("player") then
					if drop > 0 and (drop >= 4500 or (drop / max) >= 0.14) then
						local safeDt = (dt > 1.0) and dt or 1.0;
						local spikeRate = drop / safeDt;
						if spikeRate > st.dtps then
							st.dtps = spikeRate;
						end
						st.holdUntil = now + 4.5;
					end
					
					if dt >= 1.0 then
						local instantDtps = (drop > 0) and (drop / dt) or 0;
						st.dtps = (st.dtps * 0.4) + (instantDtps * 0.6);
						if st.dtps >= 2800 then
							st.holdUntil = now + 4.5;
						end
						st.time = now;
						st.hp = cur;
						elseif cur > st.hp then
						st.hp = cur;
					end
					else
					st.dtps = 0;
					st.holdUntil = 0;
					st.time = now;
					st.hp = cur;
				end
				
				local activeDtps = (now <= st.holdUntil) and st.dtps or 0;
				return activeDtps, missing, cur, hpPct;
			end
			
			local function BestBeaconRedirect(primary, threshold, spell)
				if primary == nil or not HasAnyBeacon(primary) then
					return primary;
				end
				local hasLight = (ni.unit.buff(primary, 53563, "player") ~= nil) or (GetSpellInfo(53563) and ni.unit.buff(primary, GetSpellInfo(53563), "player") ~= nil);
				if (not hasLight) then
					for i = 1, 40 do
						local n, _, _, _, _, _, _, caster, _, _, id = UnitBuff(primary, i);
						if not n then break; end
						if caster == "player" and id == 53563 then hasLight = true; break; end
					end
				end
				if hasLight and SmartHeal and SmartHeal.PickBeaconAnchorTarget then
					local faithOnMe = (ni.unit.buff("player", 160428) ~= nil) or ((GetSpellInfo(160428) and ni.unit.buff("player", GetSpellInfo(160428), "player") ~= nil));
					local anchored = SmartHeal.PickBeaconAnchorTarget(primary, spell, {
						clusterR = clusterR,
						playerHasFaith = faithOnMe == true,
						allowTankDirect = (inRaid ~= true),
						preferMostDamaged = true,
					});
					if anchored ~= nil then return anchored; end
					if inRaid ~= true then return primary; end
				end
				local best, bestScore = nil, 0;
				local tankMissing = select(2, GetUnitThreat(primary));
				tankMissing = tonumber(tankMissing) or 0;
				local clusterW = beaconClusterW or 1400;
				local dtpsW = beaconDtpsW or 0.5;
				for i = 1, #ni.members do
					local m = ni.members[i];
					if m and m.unit and m.range and ni.unit.exists(m.unit)
						and not UnitIsUnit(m.unit, primary)
						and not HasAnyBeacon(m.unit)
						and ni.unit.hp(m.unit) < threshold
						and ni.spell.valid(m.unit, spell, false, true, true) then
						local aDtps, aMissing, _, hp = GetUnitThreat(m.unit);
						local ih = IncomingHeals(m.unit);
						local effMissing = aMissing - ih;
						if effMissing < 0 then
							effMissing = 0;
						end
						local cluster = CountAround(m.unit, clusterR, threshold);
						-- Effective heal = what this heal restores on the member plus what
						-- the same heal restores to the beacon tank (Beacon transfers it).
						local tankGain = effMissing;
						if tankGain > tankMissing then
							tankGain = tankMissing;
						end
						local score = effMissing + tankGain + (cluster * clusterW) + (aDtps * dtpsW) + ((100 - (hp or 100)) * 100);
						if score > bestScore then
							best, bestScore = m.unit, score;
						end
					end
				end
				if best == nil and UnitAffectingCombat("player") then
					local bestMelee, bestMeleeScore = nil, -9999;
					for i = 1, #ni.members do
						local m = ni.members[i];
						if m and m.unit and m.range and ni.unit.exists(m.unit)
							and UnitIsDeadOrGhost(m.unit) ~= 1
							and not UnitIsUnit(m.unit, primary)
							and ni.spell.valid(m.unit, spell, false, true, true) then
							local d = ni.unit.distance(m.unit, primary) or ni.unit.distance(m.unit, "player") or 10;
							local mScore = 100 - d;
							if m.class == "ROGUE" or m.class == "WARRIOR"
								or m.class == "DEATHKNIGHT" or m.class == "DRUID"
								or m.class == "PALADIN" or m.class == "SHAMAN" then
								mScore = mScore + 80;
							end
							local cluster = CountAround(m.unit, clusterR, 101);
							mScore = mScore + (cluster * 50);
							if mScore > bestMeleeScore then
								bestMelee, bestMeleeScore = m.unit, mScore;
							end
						end
					end
					if bestMelee ~= nil then
						best = bestMelee;
					end
				end
				-- Raid: never direct-heal OT/focus carrying my Beacon (>40%); heal MT/no-Beacon instead.
				if inRaid and not DirectHealAllowed(primary) then
					if tankUnit ~= nil and not UnitIsUnit(tankUnit, primary) and DirectHealAllowed(tankUnit)
						and ni.spell.valid(tankUnit, spell, false, true, true) then
						return tankUnit;
					end
					local fallback, fallbackHP = nil, 101;
					for i = 1, #ni.members do
						local m = ni.members[i];
						if m and m.unit and m.range and ni.unit.exists(m.unit)
							and DirectHealAllowed(m.unit)
							and ni.spell.valid(m.unit, spell, false, true, true) then
							local hp = ni.unit.hp(m.unit) or 100;
							if hp < fallbackHP then
								fallbackHP = hp;
								fallback = m.unit;
							end
						end
					end
					if fallback ~= nil then
						return fallback;
					end
				end
				return best or primary;
				
				
			end
			
			local function BestShockCenter(hpLimit, minTargets, radius)
				local best, bestCount, bestScore = nil, 0, 0;
				for i = 1, #ni.members do
					local m = ni.members[i];
					if m and m.unit and m.range and ni.unit.exists(m.unit)
						and ni.unit.hp(m.unit) < hpLimit
						and ni.spell.valid(m.unit, SPELL.shock, false, true, true) then
						local count = CountAround(m.unit, radius, hpLimit) + 1;
						local aDtps, aMissing, _, hp = GetUnitThreat(m.unit);
						local score = (count * 10000) + ((100 - (hp or 100)) * 100) + aDtps + aMissing;
						if count >= minTargets and (best == nil or score > bestScore) then
							best, bestCount, bestScore = m.unit, count, score;
						end
					end
				end
				return best, bestCount;
			end
			
			tankUnit = nil;
			focusUnit = nil;
			if ni.unit.exists("focus") and UnitIsDeadOrGhost("focus") ~= 1 then
				if UnitIsUnit("focus", "player") then
					focusUnit = "player";
					else
					focusUnit = "focus";
				end
			end
			offTankUnit = nil;
			raidMT, raidOT, raidBothTanksSafe = nil, nil, true;
			if not inRaid then
				if focusUnit ~= nil then
					tankUnit = focusUnit;
					else
					local t1 = (ni.tanks and ni.tanks()) or nil;
					if type(t1) == "string" and ni.unit.exists(t1) and UnitIsDeadOrGhost(t1) ~= 1 then
						tankUnit = t1;
					end
				end
				else
				if bossHelper and bossHelper.GetRaidTanks then
					raidMT, raidOT = bossHelper.GetRaidTanks();
				end
				if raidMT == nil then
					local t1 = (ni.tanks and ni.tanks()) or nil;
					if type(t1) == "string" and ni.unit.exists(t1) and UnitIsDeadOrGhost(t1) ~= 1 then
						raidMT = t1;
						elseif focusUnit ~= nil then
						raidMT = focusUnit;
					end
				end
				if raidOT == nil and focusUnit ~= nil and not (raidMT ~= nil and UnitIsUnit(focusUnit, raidMT)) then
					raidOT = focusUnit;
				end
				tankUnit = raidMT;
				offTankUnit = raidOT;
				local isStrictTankBoss = (bossHelper and bossHelper.IsTankOnlyBoss and bossHelper.IsTankOnlyBoss()) or false;
				local safeTankGate = isStrictTankBoss and 101 or 58;
				raidBothTanksSafe = (tankUnit == nil or ((ni.unit.exists(tankUnit) and (ni.unit.hp(tankUnit) or 100) or 100) >= safeTankGate))
				and (offTankUnit == nil or ((ni.unit.exists(offTankUnit) and (ni.unit.hp(offTankUnit) or 100) or 100) >= safeTankGate));
			end
			beaconTank = nil;
			for i = 1, #ni.members do
				local m = ni.members[i];
				if m and m.istank and m.unit and ni.unit.exists(m.unit) and UnitIsDeadOrGhost(m.unit) ~= 1
					and HasMyBeacon(m.unit) then
					beaconTank = m.unit;
					break;
				end
			end
			if beaconTank == nil and focusUnit ~= nil and HasMyBeacon(focusUnit) then
				beaconTank = focusUnit;
			end
			if beaconTank == nil and inRaid and offTankUnit ~= nil then
				beaconTank = offTankUnit;
			end
			if inRaid and tankUnit == nil and beaconTank ~= nil then
				tankUnit = beaconTank;
			end
			
			tDtps, tMissing, tCur, tankHP = 0, 0, 0, 100;
			tankCritical = false;
			tankHeavy = false;
			tankHealReduced = false;
			tankUnitRef = tankUnit;
			tankCriticalState = false;
			if tankUnit ~= nil then
				tDtps, tMissing, tCur, tankHP = GetUnitThreat(tankUnit);
				-- -50% healing on the tank (Divine Plea on him or Mortal Strike style
				-- debuffs): inflate the real deficit so Holy Light is forced earlier
				-- instead of trying to out-heal it with weak Flash of Light casts.
				if IsHealReduced(tankUnit) then
					tankHealReduced = true;
					tMissing = tMissing * 1.5;
				end
				if UnitAffectingCombat("player") then
					if tankHP >= 92 then
						tankCritLatch = false;
						tankCritHold = 0;
						tankHeavyHold = 0;
						else
						if (tankHP < 55 or tDtps >= 4500) then
							tankCritHold = now + 2.0;
						end
						if (tDtps >= 5000 or tankHP < 50) then
							tankCritLatch = true;
							elseif (tankHP >= 65 and now >= tankCritHold) then
							tankCritLatch = false;
						end
					end
					else
					tankCritLatch = false;
					tankCritHold = 0;
					tankHeavyHold = 0;
				end
				tankCritical = tankCritLatch;
				if UnitAffectingCombat("player") then
					local mana = ni.player.power() or 100;
					local mobs = 0;
					if tankMobsT > 0 then
						mobs = EnemiesNearTank(tankUnit, 10);
					end
					local heavyLight = tankCritical or tankHP < tankHPt or (tankHP < 92 and tDtps >= tankDtpsT);
					local heavyMild = (tMissing >= tankMissT) or (tankMobsT > 0 and mobs >= tankMobsT);
					local heavyNow = heavyLight or (heavyMild and mana >= manaSafe);
					if heavyNow and tankHP < 92 then
						tankHeavyHold = now + 1.2;
					end
					tankHeavy = heavyNow or (tankHP < 92 and now < tankHeavyHold);
					
				end
				else
				tankCritLatch = false;
				tankHeavyHold = 0;
				tankCritHold = 0;
			end
			
			-- ===== AoE / tank spike detector =====
			-- Trigger: 1) tank <= 70% HP (or spike >= 20% in 1 sec),
			--          2) 3+ party members (5+ in raid) <= 75% HP.
			-- Hold: 2.2 sec (enough for 1-2 controlled precasts, no mana dump).
			local AOE_HOLD = 2.2;
			local aoeInjuredCount = 0;
			if UnitAffectingCombat("player") == 1 then
				for i = 1, #ni.members do
					local m = ni.members[i];
					if m and m.unit and m.range and ni.unit.exists(m.unit)
						and UnitIsDeadOrGhost(m.unit) ~= 1 then
						if (ni.unit.hp(m.unit) or 100) <= 75 then
							aoeInjuredCount = aoeInjuredCount + 1;
						end
					end
				end
			end
			
			-- Tank spike check (>= 20% HP lost in 1 sec)
			local tankSpiked = false;
			if tankUnit ~= nil and UnitAffectingCombat("player") == 1 then
				local tMaxNow = UnitHealthMax(tankUnit) or 1;
				local tCurNow = UnitHealth(tankUnit) or tMaxNow;
				local tSp = _G.SmartHolyTankSpike;
				if tSp == nil or tSp.guid ~= UnitGUID(tankUnit) then
					tSp = { guid = UnitGUID(tankUnit), t = now, hp = tCurNow };
					_G.SmartHolyTankSpike = tSp;
				end
				if (now - tSp.t) > 1.0 or tCurNow > tSp.hp then
					tSp.t = now;
					tSp.hp = tCurNow;
					elseif ((tSp.hp - tCurNow) / tMaxNow) >= 0.20 then
					tankSpiked = true;
					tSp.t = now;
					tSp.hp = tCurNow;
				end
			end
			
			local aoeGroupNeed = (GetNumRaidMembers() > 0) and 5 or 3;
			local tankBroken = (tankUnit ~= nil) and (tankCritical or tankHP <= 70 or tankSpiked);
			local groupBroken = (aoeInjuredCount >= aoeGroupNeed);
			
			if UnitAffectingCombat("player") == 1 and (tankBroken or groupBroken) then
				_G.SmartHolyAoeUntil = now + AOE_HOLD;
			end
			tankCriticalState = tankCritical;
			tankUnitRef = tankUnit;
			local aoeSurge = (UnitAffectingCombat("player") == 1)
			and ((_G.SmartHolyAoeUntil or 0) > now);
			local heavyAlly = nil;
			local heavyAllyScore = 0;
			for i = 1, #ni.members do
				local m = ni.members[i];
				if m and m.unit and m.range and ni.unit.exists(m.unit) then
					local isTank = (tankUnit ~= nil and UnitIsUnit(m.unit, tankUnit));
					if not isTank then
						local aDtps, aMissing, _, hp = GetUnitThreat(m.unit);
						if (aDtps >= 2800 or aMissing >= 5000 or hp < lightT) and hp < flashT then
							local score = aDtps + aMissing;
							if score > heavyAllyScore then
								heavyAlly = m.unit;
								heavyAllyScore = score;
							end
						end
					end
				end
			end
			
			-- ===== Whitelisted interrupt (Rebuke -> Hammer of Justice) =====
			-- Runs right after the danger flags are known: Rebuke is off the GCD and
			-- does not stop the healing tick; Hammer of Justice uses the GCD and is
			-- only fired when the group is safe (returned true stops the tick).
			if TryInterrupt(tankCritical or tankHeavy, aoeSurge) then
				return true;
			end
			
			-- Авто-контроль союзников в МК (Цепи Кел'Тузада / Господство над разумом) через RaidControl_Helper.lua
			local rc = _G.RaidControl or RaidControl;
			if rc and rc.GetMindControlledTarget
				and UnitAffectingCombat("player") == 1
				and GcdReady()
				and (not tankCritical) and (not tankHeavy) and (not aoeSurge)
				and (not precastSoonActive)
				and (scanEffHP or 100) >= 65
				and ni.spell.available(10308, true) then
				local mcUnit = rc.GetMindControlledTarget(10308);
				if mcUnit ~= nil and ni.unit.exists(mcUnit)
					and UnitIsDeadOrGhost(mcUnit) ~= 1
					and UnitCanAttack("player", mcUnit) == 1
					and ni.spell.valid(mcUnit, 10308, false, true, true) then
					ni.spell.cast(10308, mcUnit);
					return true;
				end
			end
			
			local tankMaxHP = (tankUnit ~= nil) and (UnitHealthMax(tankUnit) or 1) or 1;
			
			local dynTankThresh = (tankMaxHP * 0.22 < 5500) and (tankMaxHP * 0.22) or 5500;
			-- Effective tank deficit; x1.5 while his incoming healing is reduced,
			-- so the same HP needs more raw healing and Holy Light wins sooner.
			local tankHealMiss = 0;
			if tankUnit ~= nil then
				tankHealMiss = EffMissing(tankUnit);
				if tankHealReduced and tankHealMiss > 0 then
					tankHealMiss = tankHealMiss * 1.5;
				end
			end
			local tankNeedsHeal = (tankUnit ~= nil and HasAnyBeacon(tankUnit)
			and (tankCritical or tankHP < tankHPt or tankHealMiss >= dynTankThresh));
			local allowPrecast = (tankHeavy and tankHP < 94) or (heavyAlly ~= nil) or tankNeedsHeal;
			local overDtps = 0;
			if lastCastTarget ~= nil and ni.unit.exists(lastCastTarget) then
				overDtps = GetUnitThreat(lastCastTarget);
			end
			-- На боссах из tankOverhealBosses (Лоскутик, Разувий, Сартарион, Алгалон, Тухлопуз)
			-- AntiOverheal не обрывает Свет небес при 100% ХП танка.
			local surgeForOverheal = aoeSurge and (groupBroken or tankBroken or heavyAlly ~= nil);
			if bossTankOverheal then
				surgeForOverheal = true;
			end
			if AntiOverheal(overT, overOn, allowPrecast, overDtps, surgeForOverheal) then
				return true;
			end
			
			local cVal, cEn = GetSetting("cleans");
			local dispelOn = (cEn ~= nil) and cEn or cVal;
			local lastDispel = _G.SmartHolyLastDispel or 0;
			local fastName = GetSpellInfo(SPELL.fastCleanse);
			local fastCleanseReady = false;
			if fastName and IsUsableSpell(fastName) then
				if GetSpellCharges then
					local ch = GetSpellCharges(fastName);
					if ch ~= nil then
						fastCleanseReady = (ch >= 1);
					end
				end
				if not fastCleanseReady then
					local st, dur = GetSpellCooldown(fastName);
					if st ~= nil and (st == 0 or (dur or 0) <= 1.5) then
						fastCleanseReady = true;
					end
				end
			end
			
			local rootSeen = _G.SmartHolyRootSeen or {};
			_G.SmartHolyRootSeen = rootSeen;
			local function RootReadyToDispel(u)
				local g = UnitGUID(u);
				if not g then
					return false;
				end
				if RootedUnit(u) then
					if not rootSeen[g] then
						rootSeen[g] = now;
					end
					return (now - rootSeen[g]) >= 0.50;
					else
					rootSeen[g] = nil;
					return false;
				end
			end
			
			-- Off-GCD Fast Cleanse (190610) even mid-cast, or normal Cleanse (4987) when not casting:
			if dispelOn and (now - lastDispel) > DISPEL_GAP then
				if _G.PaladinSmartHeal and _G.PaladinSmartHeal.PickSplitDispel
					and _G.PaladinSmartHeal.PickSplitDispel(fastCleanseReady, (not (ni.player.iscasting() or ni.player.ischanneling())) and (not tankCritical) and (not precastSoonActive) and GcdReady() and ni.spell.available(4987, true), bossDB) then
					_G.SmartHolyLastDispel = now;
					DISPEL_GAP = 0.32 + (math.random() * 0.30);
					return true;
				end
			end
			
			
			
			if _G.SmartHolyHLTracker == nil then
				local f = CreateFrame("Frame");
				f:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED");
				f:SetScript("OnEvent", function(_, _, _, subEvent, srcGUID, _, _, _, _, _, spellId, _, _, amount, _, _, critical)
					if subEvent == "SPELL_HEAL"
						and srcGUID == UnitGUID("player")
						and spellId == 48782
						and amount ~= nil and amount > 4000 then
						local isCrit = (critical == 1 or critical == true);
						local baseHit = isCrit and (amount / 1.5) or amount;
						-- Если разница с текущей базой > 45% (перешли на другой сервер / сменили гир), перестраиваемся сразу
						if _G.SmartHolyHLAvg == nil
							or baseHit > (_G.SmartHolyHLAvg * 1.45)
							or baseHit < (_G.SmartHolyHLAvg * 0.55) then
							_G.SmartHolyHLAvg = baseHit;
							else
							_G.SmartHolyHLAvg = (_G.SmartHolyHLAvg * 0.75) + (baseHit * 0.25);
						end
					end
				end);
				_G.SmartHolyHLTracker = f;
			end
			
			local myHPNow = ni.player.hp() or 100;
			local mortalWoundName = GetSpellInfo(28467);
			local hasMortalOnMe = (mortalWoundName ~= nil and ni.unit.debuff("player", mortalWoundName) ~= nil);
			if UnitAffectingCombat("player") == 1
				and (myHPNow <= 35 or (hasMortalOnMe and myHPNow <= 50)) then
				local forbName = GetSpellInfo(25771);
				local hasForbMe = (ni.unit.debuff("player", 25771) ~= nil)
				or (forbName ~= nil and ni.unit.debuff("player", forbName) ~= nil);
				if (not hasForbMe)
					and ni.unit.buff("player", 642) == nil
					and ni.spell.available(642, true) then
					ni.spell.cast(642);
					return true;
				end
				if myHPNow <= 25 and (not hasForbMe)
					and ni.spell.available(48788, true) then
					ni.spell.cast(48788, "player");
					return true;
				end
				if (ni.player.buff(54149) ~= nil or ni.player.buff(53672) ~= nil)
					and GcdReady()
					and ni.spell.available(48785, true) then
					if ni.player.iscasting() then
						ni.spell.stopcasting();
					end
					ni.spell.cast(48785, "player");
					return true;
				end
			end
			
			local bossFrenzyActive = false;
			
			
			if bossDB and bossDB.frenzyBuffs and UnitAffectingCombat("player") == 1 then
				local fUnits = { "boss1", "boss2", "target", "focustarget" };
				for fu = 1, #fUnits do
					local u = fUnits[fu];
					if UnitExists(u) == 1 and UnitCanAttack("player", u) == 1
						and UnitIsDeadOrGhost(u) ~= 1 then
						for b = 1, 40 do
							local bName, _, _, _, _, _, _, _, _, _, bId = UnitBuff(u, b);
							if not bName then break; end
							if bId ~= nil and bossDB.frenzyBuffs[bId] then
								bossFrenzyActive = true;
								break;
							end
						end
						if not bossFrenzyActive then
							for fId in pairs(bossDB.frenzyBuffs) do
								local fName = GetSpellInfo(fId);
								if fName ~= nil and ni.unit.buff(u, fName) ~= nil then
									bossFrenzyActive = true;
									break;
								end
							end
						end
					end
					if bossFrenzyActive then break; end
				end
			end
			
			local bossIdNow = (ni.unit.exists("boss1") and ni.unit.id("boss1")) or 0;
			if bossIdNow == 15952 and UnitAffectingCombat("player") == 1 then
				if _G.SmartHolyMaexxnaPull == nil then
					_G.SmartHolyMaexxnaPull = GetTime();
				end
				local mElapsed = (GetTime() - _G.SmartHolyMaexxnaPull) % 40;
				if mElapsed >= 37.5 and mElapsed <= 39.8
					and (ni.player.hp() or 100) >= 75
					and ni.unit.buff("player", 64205) == nil
					and ni.spell.available(64205) then
					ni.spell.cast(64205);
				end
				else
				_G.SmartHolyMaexxnaPull = nil;
			end
			
			if bossFrenzyActive and lightOn
				and (not ni.player.iscasting()) and (not ni.player.ischanneling())
				and (not PlayerMovingNow()) then
				local frenzyTank = nil;
				local fCands = { raidMT, tankUnit, offTankUnit, focusUnit };
				for fc = 1, #fCands do
					local cand = fCands[fc];
					if cand ~= nil and cand ~= "player"
						and ni.unit.exists(cand)
						and UnitIsDeadOrGhost(cand) ~= 1
						and UnitIsPlayer(cand) == 1
						and ni.spell.valid(cand, SPELL.light, false, true, true) then
						frenzyTank = cand;
						break;
					end
				end
				
				if frenzyTank ~= nil and CastHeal(SPELL.light, frenzyTank) then
					return true;
				end
			end
			
			-- Beacon-proxy healing: when the beacon tank takes a hit but the raid
			-- is basically full, spend Holy Light on a nearby (even full-HP) ally
			-- so Beacon transfers it to the tank. Prefer a target inside Glyph of
			-- Holy Light radius (8y), otherwise any nearby in-range ally.
			-- Critical tank (<40%) stays on direct Holy Light below.
			if lightOn and not PlayerMovingNow() and not ni.player.iscasting()
				and not ni.player.ischanneling() and GcdReady()
				and _G.PaladinSmartHeal and _G.PaladinSmartHeal.CastBeaconSplashProxy then
				if tankHP >= 40 and (tankHP < beaconRedirT or tankHealMiss >= dynTankThresh or tankHeavy)
					and ((beaconTank ~= nil and HasAnyBeacon(beaconTank))
						or (tankUnit ~= nil and HasAnyBeacon(tankUnit))) then
					if _G.PaladinSmartHeal.CastBeaconSplashProxy(
						((beaconTank ~= nil and HasAnyBeacon(beaconTank)) and beaconTank or tankUnit),
						SPELL.light, {
							glyphRadius = clusterR,
							nearbyRadius = 40,
							castFn = CastHeal,
						}) then
						return true;
					end
				end
				if (ni.unit.hp("player") or 100) >= 40 and (ni.unit.hp("player") or 100) < beaconRedirT
					and HasMyBeacon("player") then
					if _G.PaladinSmartHeal.CastBeaconSplashProxy(
						"player",
						SPELL.light, {
							glyphRadius = clusterR,
							nearbyRadius = 40,
							castFn = CastHeal,
						}) then
						return true;
					end
				end
			end
			
			-- Spare Holy Shock dump: two charges must never sit idle while the
			-- tank is critical or a melee is below 50%. Spend ONE spare charge
			-- BEFORE smart-pick / slow Holy Light chooses its target. The last
			-- charge stays reserved by the normal rotation gates.
			if shockOn and ShockCharges() >= 2 and GcdReady()
				and not ni.player.iscasting() and not ni.player.ischanneling()
				and (tankUnit == nil or (tankHP or 100) >= 32)
				and ((ni.unit.hp("target") or 100) >= 20)
				and (tankCritical or (scanEffUnit ~= nil and (scanEffHP or 100) < 50))
				and ((scanEffUnit ~= nil and UseShock(scanEffUnit))
					 or (tankUnit ~= nil and UseShock(tankUnit))) then
				return true;
			end
			
			local sh = _G.PaladinSmartHeal;
			if sh and sh.Pick and GcdReady()
				and (not ni.player.iscasting()) and (not ni.player.ischanneling()) then
				local isStrictTank = (bossHelper and bossHelper.IsTankOnlyBoss and bossHelper.IsTankOnlyBoss()) or false;
				if (not bossFrenzyActive) and (not isStrictTank) then
					local pickSpell, pickUnit = sh.Pick({
						shockSpellId = SPELL.shock,
						movingNow = PlayerMovingNow(),
						shockCharges = ShockCharges(),
						tankUnit = raidMT or tankUnit,
						offTankUnit = raidOT or offTankUnit,
						tankCritical = tankCritical,
						shockReady = shockOn and (ShockCharges() >= 1) and ni.spell.available(SPELL.shock, true),
						flashOn = flashOn and ni.spell.available(SPELL.flash, true),
						lightOn = lightOn and ni.spell.available(SPELL.light, true),
						incomingFn = IncomingHeals,
					});
					if pickSpell ~= nil and pickUnit ~= nil then
						if pickSpell == SPELL.shock then
							tinsert(shockRecharge, GetTime());
							ni.spell.cast(SPELL.shock, pickUnit);
							return true;
							elseif CastHeal(pickSpell, pickUnit) then
							return true;
							elseif sh.MarkFailed then
							sh.MarkFailed(pickUnit, 1.5);
						end
					end
				end
			end
			
			if sh and sh.RunFastCleanse then sh.RunFastCleanse(SPELL.fastCleanse, raidMT, tankUnit, raidOT, bossDB); end
			
			
			if ni.player.iscasting() then
				
				
				-- Emergency: a 2.5s Holy Light cast must never delay Lay on Hands.
				-- On Loatheb/Necrotic Aura LoH is blocked until aura fades.
				local eTank = (tankUnit ~= nil and tankHP < 20);
				local eTarget, eHP = ScanAllies();
				local eMember = (eTarget ~= nil and eHP < layT);
				if layOn and (eTank or eMember) then
					local saveUnit = eTank and tankUnit or eTarget;
					if not NoHealBlocked(SPELL.lay, saveUnit)
						and not ni.unit.debuff(saveUnit, SPELL.forb)
						and ni.spell.available(SPELL.lay, true)
						and ni.spell.valid(saveUnit, SPELL.lay, false, true, true) then
						ni.spell.stopcasting();
						lastCastSpell = nil;
						lastCastTarget = nil;
						ni.spell.cast(SPELL.lay, saveUnit);
						return true;
					end
				end
				-- Interrupt-to-Shock: a long Holy Light must not tick out while a
				-- member without Beacon sits at critical health. Only a cast with
				-- > 0.65s left is worth interrupting, a tank in crisis is never
				-- abandoned, and every check runs BEFORE stopcasting.
				if shockOn and lastCastSpell == SPELL.light and CastRemaining() > 0.65
					and GcdReady()
					and not (tankUnit ~= nil and lastCastTarget ~= nil
						and UnitIsUnit(lastCastTarget, tankUnit)
					and (tankCritical or tankHP < tankHPt)) then
					local rescue = nil;
					for i = 1, #ni.members do
						local m = ni.members[i];
						if rescue == nil and m and m.unit and m.range
							and ni.unit.exists(m.unit) and UnitIsDeadOrGhost(m.unit) ~= 1
							and ni.unit.hp(m.unit) < 35
							and not HasAnyBeacon(m.unit)
							and (lastCastTarget == nil or not UnitIsUnit(m.unit, lastCastTarget)) then
							rescue = m.unit;
						end
					end
					
					if rescue ~= nil and ShockCharges() >= 1
						and ni.spell.available(SPELL.shock, true)
						and ni.spell.valid(rescue, SPELL.shock, false, true, true) then
						ni.spell.stopcasting();
						lastCastSpell = nil;
						lastCastTarget = nil;
						tinsert(shockRecharge, GetTime());
						ni.spell.cast(SPELL.shock, rescue);
						return true;
					end
				end
				
				-- Emergency HL Retarget (как в Byster): если кастуем Свет небес в стабильную цель (> 65% ХП),
				-- до конца каста > 0.75с, а в рейде кого-то резко пробили < 42% ХП — отменяем и переводим HL в него.
				if lightOn and lastCastSpell == SPELL.light and CastRemaining() > 0.75
					and not PlayerMovingNow()
					and not (tankUnit ~= nil and lastCastTarget ~= nil
						and UnitIsUnit(lastCastTarget, tankUnit)
					and (tankCritical or tankHP < 65)) then
					local curTargetHP = (lastCastTarget ~= nil and ni.unit.exists(lastCastTarget))
					and (ni.unit.hp(lastCastTarget) or 100) or 100;
					if curTargetHP > 65 then
						local urgentUnit, urgentHP = nil, 45;
						for i = 1, #ni.members do
							local m = ni.members[i];
							if m and m.unit and m.range
								and ni.unit.exists(m.unit) and UnitIsDeadOrGhost(m.unit) ~= 1
								and (lastCastTarget == nil or not UnitIsUnit(m.unit, lastCastTarget)) then
								local mHP = ni.unit.hp(m.unit) or 100;
								local mThreat = tonumber(m.threat) or UnitThreatSituation(m.unit) or 0;
								local isAggroVictim = (not IsTankByUnit(m.unit, tankUnit)) and (mThreat >= 2) and (mHP < 62);
								if (mHP < urgentHP or isAggroVictim) and ni.spell.valid(m.unit, SPELL.light, false, true, true) then
									if isAggroVictim and mHP >= urgentHP then
										urgentHP = mHP;
										else
										urgentHP = mHP;
									end
									urgentUnit = m.unit;
								end
							end
						end
						
						if urgentUnit ~= nil then
							ni.spell.stopcasting();
							lastCastSpell = nil;
							lastCastTarget = nil;
							if CastHeal(SPELL.light, urgentUnit) then
								return true;
							end
						end
					end
				end
				
				
				-- Interrupt-to-Stun: cancel Holy Light to stun a casting trash mob (48817 / 10308)
				
				
				
				-- Interrupt-to-Stun: cancel Holy Light to stun a casting trash mob (48817 / 10308)
				-- when nobody in the group is below 50% HP and tank is not in crisis.
				if lastCastSpell == SPELL.light and GcdReady()
					and not tankCritical and (tankUnit == nil or tankHP >= 50)
					and (eTarget == nil or eHP >= 50) then
					local stunUnits = { "target", "focus" };
					for i = 1, #stunUnits do
						local su = stunUnits[i];
						if UnitExists(su) == 1 and UnitCanAttack("player", su) == 1
							and UnitIsDeadOrGhost(su) ~= 1 then
							local cName, _, _, _, cStart, cEnd, _, _, notInterruptible = UnitCastingInfo(su);
							local isChannel = false;
							if cName == nil then
								cName, _, _, _, cStart, cEnd, _, notInterruptible = UnitChannelInfo(su);
								isChannel = true;
							end
							local kickReadyTime = false;
							if cName ~= nil and not notInterruptible and cStart ~= nil and cEnd ~= nil then
								local nowMs = GetTime() * 1000;
								local totalMs = cEnd - cStart;
								local elapsedMs = nowMs - cStart;
								local remMs = cEnd - nowMs;
								if isChannel then
									kickReadyTime = (elapsedMs >= 350);
									else
									kickReadyTime = (totalMs > 0 and (elapsedMs / totalMs) >= 0.45) or (remMs <= 750);
								end
							end
							if kickReadyTime then
								if RebukeReadyNow()
									and (ni.unit.distance("player", su) or 99) <= 5 then
									ni.spell.stopcasting();
									lastCastSpell = nil;
									lastCastTarget = nil;
									ni.spell.cast(160417, su);
									return true;
								end
								
								local cType = UnitCreatureType(su);
								local stunAllowed = (UnitLevel(su) ~= -1);
								if stunAllowed
									and (cType == "Нежить" or cType == "Демон" or cType == "Undead" or cType == "Demon")
									and ni.spell.available(48817, true)
									and (ni.unit.distance("player", su) or 99) <= 9 then
									ni.spell.stopcasting();
									lastCastSpell = nil;
									lastCastTarget = nil;
									ni.spell.cast(48817);
									return true;
								end
								if stunAllowed and ni.spell.available(10308, true)
									and ni.spell.valid(su, 10308, false, true, true) then
									ni.spell.stopcasting();
									lastCastSpell = nil;
									lastCastTarget = nil;
									ni.spell.cast(10308, su);
									return true;
								end
							end
						end
					end
				end
				
				return false;
			end
			
			
			
			
			
			-- Boosted burst package: Avenging Wrath + Divine Illumination.
			-- Casts are off the global cooldown and deliberately do NOT return:
			-- the very same tick must continue into the healing core.
			local injured68, injured65, injured70 = 0, 0, 0;
			local burstActive = (ni.player.buff(31884) ~= nil);
			if UnitAffectingCombat("player") == 1 then
				for i = 1, #ni.members do
					local m = ni.members[i];
					if m and m.unit and m.range
						and ni.unit.exists(m.unit) and UnitIsDeadOrGhost(m.unit) ~= 1
						and UnitIsPlayer(m.unit) == 1 then
						local mHP = ni.unit.hp(m.unit) or 100;
						if mHP < 68 then
							injured68 = injured68 + 1;
						end
						if mHP < 65 then
							injured65 = injured65 + 1;
						end
						if mHP < 70 then
							injured70 = injured70 + 1;
						end
					end
				end
				
				local _, avenOn = GetSetting("aven");
				local illumV, illumOn = GetSetting("illumination");
				illumV = tonumber(illumV) or 35;
				local raidCount = GetNumRaidMembers() or 0;
				local burstThresh = (raidCount > 12) and 7 or ((raidCount > 5) and 4 or 3);
				local waveNeed = (injured65 >= burstThresh) or (tankCritical and tankHP < 42);
				local panicWipe = (injured65 >= (burstThresh + 1)) or (tankCritical and tankHP < 35);
				local hasIllum = (ni.unit.buff("player", 31842) ~= nil);
				local hasForb = (ni.unit.debuff("player", 25771) ~= nil);
				local diCast = false;
				
				local manaIllumGate = (illumV > 55) and illumV or 55;
				-- Echelon 1: Divine Illumination (31842) first on big wave or mana <= 55%.
				if illumOn and not hasIllum and ni.spell.available(31842, true)
					and (waveNeed or panicWipe or (ni.player.power() or 100) <= manaIllumGate) then
					ni.spell.cast(31842);
					hasIllum = true;
					diCast = true;
				end
				
				
				
				-- Echelon 2: Avenging Wrath (31884) when Illumination is unavailable on wave,
				-- or together with Illumination on true wipe emergency (panicWipe).
				if avenOn and not burstActive and not hasForb and ni.spell.available(31884, true)
					and (panicWipe or (waveNeed and not hasIllum and not diCast)) then
					ni.spell.cast(31884);
					burstActive = true;
				end
				
				
				-- Echelon 2: wings are on cooldown (or disabled), but a second
				-- AoE wave is landing: use cheap Holy Light spam under illumination.
				if illumOn and not awUsable and waveNeed
					and not diCast and ni.spell.available(31842) then
					ni.spell.cast(31842);
					diCast = true;
				end
				
				-- Echelon 3: mana save, use illumination at the configured mana %.
				if illumOn and not diCast and ni.spell.available(31842)
					and (ni.player.power() or 100) <= illumV then
					ni.spell.cast(31842);
					diCast = true;
				end
			end
			
			-- Self-aggro protection (OS 10 + raids):
			-- At threat >= 2 and HP < 65%, pop Divine Protection (498) + Hand of Salvation (1038) on self.
			local selfThreat = ni.unit.threat("player") or 0;
			local selfHPNow = ni.player.hp() or 100;
			local selfAggroDanger = (UnitAffectingCombat("player") == 1 and selfThreat >= 2 and selfHPNow < 80);
			
			local hasForbNow = PlayerHasForbearance();
			local canTryDP = (not hasForbNow) and (ni.unit.buff("player", 642) == nil)
			and ((now - (_G.SmartHolyDPTry or 0)) >= 0.8)
			and ni.spell.available(498, true);
			if selfAggroDanger and selfHPNow < 65 then
				if canTryDP then
					_G.SmartHolyDPTry = now;
					ni.spell.cast(498);
				end
				if GcdReady() and ni.spell.available(1038, true)
					and not data.paladin.HandActive("player") then
					ni.spell.cast(1038, "player");
					return true;
				end
			end
			
			if protOn and selfHPNow < protT and canTryDP and GcdReady() then
				_G.SmartHolyDPTry = now;
				ni.spell.cast(498);
			end
			
			
			local target, targetHP = ScanAllies();
			-- В рейде не сливаем ману на не-танков >= 80% ХП, если в них уже кастует хил другой лекарь (или это пет)
			local needRescan = false;
			if scanEffUnit ~= nil and (not IsTankByUnit(scanEffUnit, tankUnit)) then
				if UnitIsPlayer(scanEffUnit) ~= 1 then
					needRescan = true;
					elseif inRaid then
					local sHP = ni.unit.hp(scanEffUnit) or 100;
					local sInc = IncomingHeals(scanEffUnit) or 0;
					if sHP >= 80 and sInc >= 4500 then
						needRescan = true;
					end
				end
			end
			
			if needRescan then
				local altUnit, altHP, altMiss = nil, 101, 0;
				for i = 1, #ni.members do
					local m = ni.members[i];
					if m and m.unit and m.range and ni.unit.exists(m.unit)
						and UnitIsDeadOrGhost(m.unit) ~= 1
						and UnitIsPlayer(m.unit) == 1 then
						local mHP = ni.unit.hp(m.unit) or 100;
						local mAllowed = true;
						if inRaid and (not IsTankByUnit(m.unit, tankUnit)) then
							local mInc = IncomingHeals(m.unit) or 0;
							if mHP >= 80 and mInc >= 4500 then
								mAllowed = false;
							end
						end
						if mAllowed then
							local mMiss = EffMissing(m.unit) or 0;
							if mMiss > altMiss and ni.spell.valid(m.unit, SPELL.light, false, true, true) then
								altUnit = m.unit;
								altHP = mHP;
								altMiss = mMiss;
							end
						end
					end
				end
				scanEffUnit = altUnit;
				scanEffHP = altUnit and altHP or 100;
				scanEffBest = altUnit and altMiss or 0;
				target = altUnit;
				targetHP = scanEffHP;
			end
			
			-- Спасение тонких ДД и целей с агро (не-танков): приоритет при < 48% ХП или при агро < 72% ХП
			if UnitAffectingCombat("player") == 1 and (not tankCritical) and (scanEffHP or 100) > 55 then
				local lowPctUnit, lowPctVal = nil, 48;
				for i = 1, #ni.members do
					local m = ni.members[i];
					if m and m.unit and m.range and ni.unit.exists(m.unit) and UnitIsDeadOrGhost(m.unit) ~= 1 then
						local mHP = ni.unit.hp(m.unit) or 100;
						local mThreat = tonumber(m.threat) or UnitThreatSituation(m.unit) or 0;
						local hasAggro = (not IsTankByUnit(m.unit, tankUnit)) and (mThreat >= 2) and (mHP < 72);
						local effCheckHP = hasAggro and (mHP - 25) or mHP;
						if (mHP < lowPctVal or hasAggro) and effCheckHP < lowPctVal
							and ni.spell.valid(m.unit, SPELL.light, false, true, true) then
							lowPctVal = effCheckHP;
							lowPctUnit = m.unit;
						end
					end
				end
				
				if lowPctUnit ~= nil then
					scanEffUnit = lowPctUnit;
					scanEffHP = lowPctVal;
					scanEffBest = EffMissing(lowPctUnit);
					target = lowPctUnit;
					targetHP = lowPctVal;
				end
			end
			-- Raid tank rule: if tanks unsafe, force direct HL target to MT (OT healed via Beacon).
			-- Raid tank rule: if tanks unsafe, force direct HL target to MT (OT healed via Beacon).
			-- If both tanks safe and raid is full, keep pumping MT.
			if inRaid then
				if scanEffUnit == nil then
					if raidMT ~= nil and ni.unit.exists(raidMT) and UnitIsDeadOrGhost(raidMT) ~= 1 then
						scanEffUnit = raidMT;
						scanEffHP = ni.unit.hp(raidMT) or 100;
						scanEffBest = EffMissing(raidMT);
						elseif raidOT ~= nil and ni.unit.exists(raidOT) and UnitIsDeadOrGhost(raidOT) ~= 1
						and ((ni.unit.hp(raidOT) or 100) <= 40 or not HasMyBeacon(raidOT)) then
						scanEffUnit = raidOT;
						scanEffHP = ni.unit.hp(raidOT) or 100;
						scanEffBest = EffMissing(raidOT);
					end
				end
				if (not raidBothTanksSafe) and ((ni.player.hp() or 100) > 65) and raidMT ~= nil and ni.unit.exists(raidMT) and UnitIsDeadOrGhost(raidMT) ~= 1 then
					scanEffUnit = raidMT;
					scanEffHP = ni.unit.hp(raidMT) or 100;
					scanEffBest = EffMissing(raidMT);
				end
			end
			if selfAggroDanger and (tankUnit == nil or tankHP >= 45) then
				target = "player";
				targetHP = selfHPNow;
			end
			local urgentAlly = (target ~= nil and targetHP < layT);
			local urgentTank = (tankUnit ~= nil and tankHeavy and tankHP < 32);
			local urgent = urgentAlly or urgentTank;
			
			if layOn and urgent then
				local saveTarget = urgentTank and tankUnit or target;
				if not NoHealBlocked(SPELL.lay, saveTarget)
					and not ni.unit.debuff(saveTarget, SPELL.forb)
					and ni.spell.available(SPELL.lay, true)
					and ni.spell.valid(saveTarget, SPELL.lay, false, true, true) then
					ni.spell.cast(SPELL.lay, saveTarget);
					return true;
				end
				if shockOn and ShockCharges() >= 1
					and ni.spell.valid(saveTarget, SPELL.shock, false, true, true) then
					tinsert(shockRecharge, GetTime());
					if not ni.player.buff(SPELL.favor)
						and ni.spell.available(SPELL.favor, true) then
						ni.spell.castspells("20216|48825", saveTarget);
						else
						ni.spell.cast(SPELL.shock, saveTarget);
					end
					return true;
				end
			end
			
			-- Auto-maintain Seal of Wisdom in quiet combat windows (melee weaving
			-- mana regen). Fires only when the group is stable, the GCD is free
			-- and the tank is not in crisis, so it never steals a heal window.
			if UnitAffectingCombat("player") == 1 and GcdReady()
				and not tankCritical and not tankHeavy and scanEffHP >= 85 then
				local hasSoW = ni.player.buff(20166);
				local hasAnySeal = hasSoW or ni.player.buff(20165)
				or ni.player.buff(20164) or ni.player.buff(21084);
				local mana = ni.player.power() or 100;
				if ((not hasSoW) and mana < 88) or (not hasAnySeal) then
					if ni.spell.available(20166) then
						ni.spell.cast(20166);
						return true;
					end
				end
			end
			
			
			-- Hand of Protection: emergency physical-damage save for a NON-TANK
			-- ally (DD/heal) who pulled aggro and is about to die to physical burst.
			-- Never on tank roles and never on a Forbearance target (25771).
			if hopOn and not tankCritical
				and GcdReady() and ni.spell.available(10278, true) then
				local hopUnit = nil;
				for i = 1, #ni.members do
					local m = ni.members[i];
					if hopUnit == nil and m and m.unit and m.range
						and ni.unit.exists(m.unit) and UnitIsDeadOrGhost(m.unit) ~= 1
						and (not IsTankByUnit(m.unit, tankUnit))
						and not ni.unit.debuff(m.unit, 25771) then
						local hopHP = ni.unit.hp(m.unit) or 100;
						local hopThreat = tonumber(m.threat) or 0;
						if hopHP < 35 and hopThreat >= 2
							and not data.paladin.HandActive(m.unit)
							and ni.spell.valid(m.unit, 10278, false, true, true) then
							hopUnit = m.unit;
						end
					end
				end
				if hopUnit ~= nil then
					if ni.player.iscasting() or ni.player.ischanneling() then
						ni.spell.stopcasting();
					end
					ni.spell.cast(10278, hopUnit);
					return true;
				end
			end
			
			-- Emergency external saves: the bubble + sac combo (Divine Shield 642
			-- then Hand of Sacrifice 6940) and Divine Sacrifice when three or more
			-- allies are already below 65%. Divine Protection (498) is not part of
			-- the combo any more: it shares Forbearance with the bubble, so it only
			-- blocked the real save.
			
			
			if UnitAffectingCombat("player") == 1 then
				
				-- Smart Divine Shield (642): 12s of immunity without spending GCDs
				-- on ourselves, so the whole party keeps being healed. Fires when
				-- death is likely: HP < 35% and Lay on Hands is not available
				-- (cooldown / disabled / Forbearance), or HP < 45% while our own
				-- damage taken is heavy and the tank or two allies are critical.
				-- Off the GCD and deliberately no return: the same tick heals.
				local selfDtps = select(1, GetUnitThreat("player"));
				local layCD = ni.spell.cd(SPELL.lay) or 0;
				local layDown = (not layOn) or (layCD > 0)
				or (ni.unit.debuff("player", SPELL.forb) ~= nil);
				local dsSelfHP = ni.player.hp() or 100;
				local dsDanger = (dsSelfHP < 35 and layDown)
				or (dsSelfHP < 45 and selfDtps >= 3500
				and (tankCritical or injured68 >= 2));
				local bubbleUp = (ni.unit.buff("player", 642) ~= nil);
				local hasForbBubble = (ni.unit.debuff("player", 25771) ~= nil) or (ni.unit.debuff("player", SPELL.forb) ~= nil);
				if divShieldOn and dsDanger and not bubbleUp and not hasForbBubble
					and ((now - (_G.SmartHolyBubbleTry or 0)) >= 0.8)
					and ni.spell.available(642, true) then
					_G.SmartHolyBubbleTry = now;
					ni.spell.cast(642);
				end
				
				local extHP = ni.player.hp() or 100;
				-- Hand of Sacrifice must be REALLY reachable before the bubble is
				-- spent. On this client ni.spell.available(6940) reports "ready"
				-- even when the tank is behind a wall or further than 30 yards, so
				-- the old combo burned Divine Shield into its cooldown and never
				-- cast the hand. Triple check: spell range, distance <= 28 (2 yd
				-- margin so the tank cannot leave the 30 yd radius mid-cast) and
				-- the full spell.valid (range + LOS + mana + friendly).
				local sacDist = nil;
				local sacInRange = false;
				if tankUnit ~= nil and UnitExists(tankUnit) == 1
					and UnitIsDeadOrGhost(tankUnit) ~= 1
					and IsSpellInRange(GetSpellInfo(6940), tankUnit) == 1 then
					sacDist = ni.unit.distance("player", tankUnit);
					sacInRange = (sacDist ~= nil and sacDist <= 28
					and ni.spell.valid(tankUnit, 6940, false, true, true));
				end
				local sacReady = (tankUnit ~= nil) and sacInRange
				and ni.unit.buff(tankUnit, 6940) == nil
				and ni.spell.available(6940, true);
				-- Step 1: the bubble is spent only when the hand can follow it.
				-- Strict gates: the tank is really low (below 50%), we are safe
				-- ourselves (>= 75%), the hand is off cooldown and in reach, and
				-- Forbearance (25771) is not on the paladin.
				if tankUnit ~= nil
					and UnitAffectingCombat(tankUnit) == 1
					and tankHP < 50
					and extHP >= 75
					and not bubbleUp and sacReady and divShieldOn
					and ni.unit.debuff("player", SPELL.forb) == nil
					and ni.spell.available(642, true) then
					ni.spell.cast(642);
					bubbleUp = true;
					_G.SmartHolyBubbleSacAt = now;
				end
				-- Step 2: on the very next frame the bubble is on the paladin and
				-- the tank is still in reach, so the hand goes out immediately -
				-- even if the tank was healed above 50% meanwhile, because the
				-- bubble has already been spent and must not be wasted. A bubble
				-- that came from our own self-save also pairs with the hand while
				-- the tank is still below 50%. Same tick as the bubble is skipped
				-- on purpose: the hand follows on the next frame.
				local pairReady = (_G.SmartHolyBubbleSacAt ~= nil)
				and (now > _G.SmartHolyBubbleSacAt);
				local pairWait = (_G.SmartHolyBubbleSacAt ~= nil) and (not pairReady);
				local tankStillDying = (tankUnit ~= nil)
				and UnitAffectingCombat(tankUnit) == 1 and tankHP < 50;
				if (not pairWait) and bubbleUp and sacReady and GcdReady()
					and (pairReady or tankStillDying) then
					_G.SmartHolyBubbleSacAt = nil;
					ni.spell.cast(6940, tankUnit);
				end
				-- Never keep a stale pairing alive: drop it when the bubble never
				-- appeared, when it is gone, or after the 12s bubble duration.
				if _G.SmartHolyBubbleSacAt ~= nil
					and (((not bubbleUp) and (now - _G.SmartHolyBubbleSacAt) > 1)
					or (now - _G.SmartHolyBubbleSacAt) > 12) then
					_G.SmartHolyBubbleSacAt = nil;
				end
				local sacPlayersLow = 0;
				for i = 1, #ni.members do
					local sm = ni.members[i];
					if sm and sm.unit and sm.range
						and ni.unit.exists(sm.unit)
						and UnitIsDeadOrGhost(sm.unit) ~= 1
						and UnitIsPlayer(sm.unit) == 1
						and (ni.unit.hp(sm.unit) or 100) < 52 then
						sacPlayersLow = sacPlayersLow + 1;
					end
				end
				local rcSac = GetNumRaidMembers() or 0;
				local sacNeedCount = (rcSac >= 18) and 8 or ((rcSac > 5) and 5 or 4);
				if extHP >= 82
					and sacPlayersLow >= sacNeedCount
					and (now - (_G.SmartHolySacTry or 0)) >= 0.6
					and ni.unit.buff("player", 64205) == nil
					and ni.spell.available(64205) then
					_G.SmartHolySacTry = now;
					_G.SmartHolySacrificeAt = now;
					-- Off the GCD: no return, the heal core keeps working.
					ni.spell.cast(64205);
				end
			end
			
			if not urgent then
				-- A low ally gets the GCD first: Divine Plea (-50% healing for 15s)
				-- and Sacred Shield upkeep must never delay a heal on a wounded
				-- member (e.g. a melee at 30-60% while the tank has Sacred up).
				local moveUrgent = PlayerMovingNow() and shockOn and (ShockCharges() >= 1)
				and ((tankUnit ~= nil and tankHP < 75) or (target ~= nil and targetHP < 75));
				local allyLow   = (target ~= nil and targetHP < lightT);
				local allyHurt  = (target ~= nil and targetHP < flashT);
				local tankNeeds = tankCritical or (tankHeavy and tankHP < tankHPt);
				local raidNotFull = inRaid and (((scanEffHP or 100) < 85) or (tankUnit ~= nil and tankHP < 80) or aoeSurge or ((injured68 or 0) >= 1));
				local healBusy  = moveUrgent or allyLow or tankNeeds or raidNotFull;
				-- Divine Plea does not reduce healing on this server, so it may be
				-- used much earlier: only tankCritical or an ally below 60% HP
				-- holds it back. The mana threshold stays on the GUI value (plea).
				local pleaSafe = not tankCritical;
				if pleaSafe and pleaOn and (ni.player.power() or 100) < plea
					and not ni.player.buff(SPELL.plea) and not precastSoonActive and GcdReady() then
					local _, instType = IsInInstance();
					local isPvPZone = (instType == "pvp" or instType == "arena");
					local runeName = GetSpellInfo(189007);
					local hasNoPenaltyRune = (not isPvPZone) and (
						(runeName ~= nil and ni.player.buff(runeName) ~= nil)
						or (IsPlayerSpell and IsPlayerSpell(189007) == true)
					);
					
					if not hasNoPenaltyRune then
						local curManaPct = ni.player.power() or 100;
						local gateHP = (curManaPct < 25) and 55 or (inRaid and 78 or ((curManaPct < 45) and 70 or 78));
						for i = 1, #ni.members do
							local pm = ni.members[i];
							if pm and pm.unit and pm.range
								and ni.unit.exists(pm.unit) and UnitIsDeadOrGhost(pm.unit) ~= 1
								and UnitIsPlayer(pm.unit) == 1
								and (ni.unit.hp(pm.unit) or 100) < gateHP then
								pleaSafe = false;
								break;
							end
						end
					end
				end
				
				
				
				
				if pleaOn and pleaSafe and not precastSoonActive and not ni.player.buff(SPELL.plea)
					and ni.player.power() < plea
					and GcdReady() and ni.spell.available(SPELL.plea, true) then
					ni.spell.cast(SPELL.plea);
					return true;
				end
				
				local bossIsValithria = ni.unit.exists("boss1") and ni.unit.id("boss1") == 36789;
				local validFocusAlly = (focusUnit ~= nil and focusUnit ~= "player"
					and ni.unit.exists(focusUnit) and UnitIsDeadOrGhost(focusUnit) ~= 1
				and UnitCanAssist("player", focusUnit) == 1) and focusUnit or nil;
				
				if not bossIsValithria and (tankUnit ~= nil or validFocusAlly ~= nil) and not precastSoonActive then
					-- 1) Частица Света: живой фокус (ОТ) -> если ОТ мёртв/нет, живой МТ (никогда не на "player")
					local liveMT = (raidMT ~= nil and raidMT ~= "player" and ni.unit.exists(raidMT)
					and UnitIsDeadOrGhost(raidMT) ~= 1 and not UnitIsUnit(raidMT, "player")) and raidMT
					or ((tankUnit ~= nil and tankUnit ~= "player" and ni.unit.exists(tankUnit)
					and UnitIsDeadOrGhost(tankUnit) ~= 1 and not UnitIsUnit(tankUnit, "player")) and tankUnit or nil);
					local liveBeaconTank = (beaconTank ~= nil and beaconTank ~= "player" and ni.unit.exists(beaconTank)
					and UnitIsDeadOrGhost(beaconTank) ~= 1 and not UnitIsUnit(beaconTank, "player")) and beaconTank or nil;
					local beaconHolder = validFocusAlly or liveMT or liveBeaconTank;
					local needBeaconSwitch = (beaconHolder ~= nil) and (not HasAnyBeacon(beaconHolder));
					local blockBeaconNow = tankCritical
					or ((not needBeaconSwitch) and ((target ~= nil and targetHP < 65) or ((scanEffHP or 100) < 65) or ((injured68 or 0) >= 1)));
					if (not blockBeaconNow) and needBeaconSwitch
						and GcdReady() and ni.spell.available(SPELL.beacon, true)
						and ni.spell.valid(beaconHolder, SPELL.beacon, false, true, true) then
						ni.spell.cast(SPELL.beacon, beaconHolder);
						return true;
					end
					
					
					
					-- 2) Священный щит: строго по названию заклинания, только на живого игрока (МТ или фокус) и с замком 25с
					local sacredSpellName = GetSpellInfo(53601);
					local function SacredState(u)
						if not u or not sacredSpellName or not ni.unit.exists(u) then
							return false, false, 0;
						end
						local hasAny = (ni.unit.buff(u, sacredSpellName) ~= nil);
						local hasMine = (ni.unit.buff(u, sacredSpellName, "player") ~= nil);
						local remMine = hasMine and (ni.unit.buffremaining(u, sacredSpellName, "player") or 0) or 0;
						return hasAny, hasMine, remMine;
					end
					local function IsRealPlayerTarget(u)
						return u ~= nil and u ~= "player"
						and ni.unit.exists(u)
						and UnitIsDeadOrGhost(u) ~= 1
						and UnitIsPlayer(u) == 1
						and UnitCanAssist("player", u) == 1;
					end
					
					local sNow = GetTime();
					local lockActive = (_G.SmartHolySacredAt ~= nil) and ((sNow - _G.SmartHolySacredAt) < 25);
					local sacredTarget = nil;
					
					if (not lockActive) and sacredSpellName ~= nil then
						local mtCand = IsRealPlayerTarget(raidMT) and raidMT or nil;
						local focusCand = IsRealPlayerTarget(validFocusAlly) and validFocusAlly or nil;
						
						if mtCand ~= nil then
							local mtAny, mtMine, mtRem = SacredState(mtCand);
							if (not mtAny) or (mtMine and mtRem > 0 and mtRem < 2) then
								sacredTarget = mtCand;
								elseif mtAny and (not mtMine) and focusCand ~= nil and not UnitIsUnit(focusCand, mtCand) then
								local fAny, fMine, fRem = SacredState(focusCand);
								if (not fAny) or (fMine and fRem > 0 and fRem < 2) then
									sacredTarget = focusCand;
								end
							end
							elseif focusCand ~= nil then
							local fAny, fMine, fRem = SacredState(focusCand);
							if (not fAny) or (fMine and fRem > 0 and fRem < 2) then
								sacredTarget = focusCand;
							end
						end
					end
					
					if not healBusy and sacredTarget ~= nil
						and GcdReady() and ni.spell.available(SPELL.sacred, true)
						and ni.spell.valid(sacredTarget, SPELL.sacred, false, true, true) then
						_G.SmartHolySacredAt = sNow;
						ni.spell.cast(SPELL.sacred, sacredTarget);
						return true;
					end
				end	
			end
			
			local movingNow = PlayerMovingNow();
			local charges = ShockCharges();
			local iol = ni.player.buff(SPELL.iol) ~= nil;
			local function TankFlashAllowed(unit)
				if unit == nil or tankUnit == nil or not UnitIsUnit(unit, tankUnit) then
					return true;
				end
				if not UnitAffectingCombat("player") then
					return true;
				end
				-- Healing reduced on the tank: Flash cannot keep up, always Light.
				if tankHealReduced then
					return false;
				end
				if not (tankHeavy or tankCritical) then
					return true;
				end
				-- Only instant Flash of Light (Infusion of Light) while moving.
				if iol and PlayerMovingNow() then
					return true;
				end
				return false;
			end
			local function UseIolHeal(unit)
				if not iol or unit == nil then
					return false;
				end
				if not DirectHealAllowed(unit) then
					return false;
				end
				if not TankFlashAllowed(unit) then
					if lightOn and ni.spell.valid(unit, SPELL.light, false, true, true) then
						return CastHeal(SPELL.light, unit);
					end
					return false;
				end
				if tankCritical and not PlayerMovingNow() and lightOn
					and ni.spell.valid(unit, SPELL.light, false, true, true) then
					return CastHeal(SPELL.light, unit);
				end
				if flashOn then
					return CastHeal(SPELL.flash, unit, true);
				end
				return false;
			end
			
			if tankUnit ~= nil and tankCritical then
				if (tankHP < 35 or (PlayerMovingNow() and tankHP < 70))
					and shockOn and charges >= 1
					and ni.spell.valid(tankUnit, SPELL.shock, false, true, true) then
					tinsert(shockRecharge, GetTime());
					if not ni.player.buff(SPELL.favor) and ni.spell.available(SPELL.favor, true) then
						ni.spell.castspells("20216|48825", tankUnit);
						else
						ni.spell.cast(SPELL.shock, tankUnit);
					end
					return true;
				end
				
				-- Beacon returns 100% of the heal to the tank: heal the most
				-- damaged clustered ally to save both, unless the tank is critically low.
				local lightTarget = tankUnit;
				if inRaid and (not raidBothTanksSafe) and ((ni.player.hp() or 100) > 65) then
					lightTarget = tankUnit;
					else
					if tankUnit ~= nil and not DirectHealAllowed(tankUnit) then
						lightTarget = BestBeaconRedirect(tankUnit, beaconRedirT, SPELL.light);
						if lightTarget == tankUnit and scanEffUnit ~= nil and DirectHealAllowed(scanEffUnit) then
							lightTarget = scanEffUnit;
						end
						elseif tankHP >= beaconHP and HasAnyBeacon(tankUnit) then
						lightTarget = BestBeaconRedirect(tankUnit, beaconRedirT, SPELL.light);
					end
				end
				
				
				if lightOn and ni.spell.valid(lightTarget, SPELL.light, false, true, true) then
					if CastHeal(SPELL.light, lightTarget) then
						return true;
					end
					if UseIolHeal(lightTarget) then
						return true;
					end
				end
			end
			
			-- ===== Selection by real missing HP (effMissing) =====
			-- Base heals of this profile: Flash of Light ~3910, Holy Shock ~4456
			-- (5 targets in 15m), Holy Light ~13780. Incoming heals are subtracted
			-- in EffMissing(), so the same HP is never healed twice.
			-- scanEffUnit / scanEffBest / scanEffHP come from the single ScanAllies
			-- pass of this tick - no second loop over ni.members here.
			-- movingNow declared earlier (includes IsFalling)
			-- Tank under pressure: 5500 deficit threshold on level 80 (scales to
			-- 22% MaxHP on low-level groups) or HP below tankhp (80%).
			local tankEffMiss = tankHealMiss;
			local allyPriorityHP = inRaid and 75 or 45;
			local tankSafeToWaitHP = inRaid and 72 or 78;
			local allyNeedsHealFirst = (scanEffUnit ~= nil) and ((scanEffHP or 100) < allyPriorityHP) and ((tankHP or 100) >= tankSafeToWaitHP);
			local pressGateHP = inRaid and 84 or 94;
			if tankUnit ~= nil and (not allyNeedsHealFirst)
				and ((tankHeavy and tankHP < pressGateHP) or tankHP < tankHPt or tankEffMiss >= dynTankThresh)
				and not tankCritical and lightOn then
				local lightTarget = tankUnit;
				if inRaid and not raidBothTanksSafe then
					lightTarget = tankUnit;
					else
					if tankUnit ~= nil and not DirectHealAllowed(tankUnit) then
						lightTarget = BestBeaconRedirect(tankUnit, beaconRedirT, SPELL.light);
						if lightTarget == tankUnit and scanEffUnit ~= nil and DirectHealAllowed(scanEffUnit) then
							lightTarget = scanEffUnit;
						end
						elseif tankHP >= beaconHP and HasAnyBeacon(tankUnit) then
						lightTarget = BestBeaconRedirect(tankUnit, beaconRedirT, SPELL.light);
					end
				end
				local ltMax = (lightTarget ~= nil) and (UnitHealthMax(lightTarget) or 1) or 1;
				local dynLtThresh = (ltMax * 0.22 < 5500) and (ltMax * 0.22) or 5500;
				local tankNeedReal = inRaid and 7500 or dynTankThresh;
				local ltNeedReal = inRaid and 6500 or dynLtThresh;
				if (tankHP < tankHPt or tankEffMiss >= tankNeedReal or (lightTarget ~= nil and EffMissing(lightTarget) >= ltNeedReal))
					and not movingNow
					and ni.spell.valid(lightTarget, SPELL.light, false, true, true) then
					if CastHeal(SPELL.light, lightTarget) then
						return true;
					end
					if UseIolHeal(lightTarget) then
						return true;
					end
				end
				if shockOn and charges >= 1 and (not precastSoonActive or tankCritical) and UseShock(lightTarget) then
					return true;
				end
			end
			
			-- 2b) AoE surge precast. In a hard AoE phase the whole group sits
			-- at 95-100% and no regular heal rule fires, so Holy Light would
			-- idle. Start a fresh precast on the beacon tank / melee camp as
			-- soon as the previous cast finished: the 2.1s heal lands right
			-- under the next AoE pulse.
			if (not inRaid) and aoeSurge and UnitAffectingCombat("player") and lightOn and not movingNow
				and (scanEffUnit == nil or scanEffHP >= 95) then
				local surgeUnit = tankUnit;
				local strictTankNow = (bossHelper and bossHelper.IsTankOnlyBoss and bossHelper.IsTankOnlyBoss()) or false;
				if inRaid and (not raidBothTanksSafe) and (strictTankNow or ((ni.player.hp() or 100) > 65)) then
					surgeUnit = tankUnit;
					elseif (not strictTankNow) and ((ni.player.hp() or 100) <= 65) then
					surgeUnit = "player";
					else
					if surgeUnit ~= nil and tankHP >= beaconHP and HasAnyBeacon(tankUnit) then
						surgeUnit = BestBeaconRedirect(tankUnit, beaconRedirT, SPELL.light);
					end
					if surgeUnit == nil then
						surgeUnit = scanEffUnit or "player";
					end
				end
				if surgeUnit == nil then
					surgeUnit = tankUnit or scanEffUnit or "player";
				end
				if ni.spell.valid(surgeUnit, SPELL.light, false, true, true) then
					if CastHeal(SPELL.light, surgeUnit) then
						return true;
					end
				end
			end
			
			-- 2c) Boss pre-cast base: a slow/channeled boss cast (>= 1.5s) is a wind-up.
			-- Start Holy Light dynamically (real hasted cast time) so the heal lands
			-- right AFTER the boss cast/channel ends (damage already hit). The upper
			-- bound keeps the "start mid-cast, land after the hit" timing while
			-- standing still; the lower bound (0.10s) lets a late stop (plague
			-- delivery, running away and back) still start Holy Light instead of
			-- skipping the cast or falling back to a weak Flash of Light.
			-- This block runs BEFORE the filler/flash/shock selectors and BEFORE the
			-- "no wounded ally" early exit: while running away the group can be out of
			-- range and scanEffUnit is nil, yet the pre-cast still has to fire once
			-- the player stops at the end of the boss cast.
			-- AOE/no friendly target -> most damaged group member (or player) so Beacon
			-- + Glyph of Holy Light splash covers tank and raid. Friendly target -> heal it.
			-- Exempt from anti-overheal cancel until the cast completes (preCastUntil).
			-- NOTE: HP gates are intentionally loose (75/80): after the 1st hit the raid
			-- often sits at 85-94%, and tight 90/95 blocked every 2nd cast in a row.
			if lightOn and (not tankCritical) and (not tankHeavy)
				and heavyAlly == nil and (not aoeSurge)
				and scanEffHP >= 75
				and (tankUnit == nil or tankHP >= 80)
				and GcdReady() and (not PlayerMovingNow())
				and (not ni.player.iscasting()) and (not ni.player.ischanneling()) then
				local pSrc, pEnd, pRem = BossPrecastWindow();
				-- Our pre-cast Holy Light can be interrupted (a step forward while
				-- the plague is delivered, a jump, a cancel). If the boss cast is
				-- still running and the bar is clearly not finished, forget the
				-- "already served" mark so the late stop starts Holy Light again
				-- instead of skipping the whole boss cast.
				if pSrc ~= nil and pEnd ~= nil and pEnd == preCastHandled
					and preCastStart > 0
					and (not ni.player.iscasting()) and (not ni.player.ischanneling())
					and GetTime() > (preCastStart + 0.35)
					and GetTime() < (preCastStart + HolyLightCastTime() - 0.4) then
					preCastHandled = nil;
					preCastStart = 0;
				end
				if pSrc ~= nil and pEnd ~= nil and pEnd ~= preCastHandled then
					local pUnit = PrecastTargetForSource(pSrc, tankUnit);
					if pUnit ~= nil and UnitIsDeadOrGhost(pUnit) ~= 1
						and CastHeal(SPELL.light, pUnit) then
						preCastHandled = pEnd;
						preCastStart = GetTime();
						preCastUntil = GetTime() + HolyLightCastTime() + 0.5;
						if DEBUG_PRECAST then
							print(string.format("[PRECAST] t=%.2f boss=%s remain=%.2f hl=%.2f target=%s",
							GetTime(), tostring(pSrc), tonumber(pRem) or -1, HolyLightCastTime(), tostring(pUnit)));
						end
						return true;
					end
				end
			end
			
			if selfAggroDanger and (tankUnit == nil or tankHP >= 45) then
				scanEffUnit = "player";
				scanEffHP = selfHPNow;
				scanEffBest = EffMissing("player");
				if scanEffBest <= 0 then
					scanEffBest = (UnitHealthMax("player") or 25000) - (UnitHealth("player") or 25000);
				end
			end
			
			if scanEffUnit == nil then
				if dispelOn and not tankCritical and not tankHeavy
					and not precastSoonActive
					and (tankUnit == nil or tankHP >= 85)
					and heavyAlly == nil
					and (now - lastDispel) > DISPEL_GAP then
					if _G.PaladinSmartHeal and _G.PaladinSmartHeal.PickSplitDispel
						and _G.PaladinSmartHeal.PickSplitDispel(false, GcdReady() and ni.spell.available(4987, true), _G.PaladinBossDB) then
						_G.SmartHolyLastDispel = now;
						DISPEL_GAP = 0.32 + (math.random() * 0.38);
						return true;
					end
				end
				-- No direct-heal target selected: don't run heal body below (it expects scanEffUnit).
				return false;
			end
				
				
				
				
				-- Dynamic thresholds: 8500 cap on high-HP targets, scales down to
				-- 35% MaxHP on low-level groups (e.g. 2450 on a 7k HP player).
				local scanMaxHP = (scanEffUnit and UnitHealthMax(scanEffUnit)) or 25000;
				if scanMaxHP <= 0 then scanMaxHP = 25000; end
				local dynLightT = (scanMaxHP * 0.25 < 6000) and (scanMaxHP * 0.25) or 6000;
				local dynShockT = (scanMaxHP * 0.18 < 4500) and (scanMaxHP * 0.18) or 4500;
				local dynFlashT = (scanMaxHP * 0.08 < 2200) and (scanMaxHP * 0.08) or 2200;
				
				
				
				
				-- Predicted deficit with incoming DTPS so we never start a 2.1s Holy Light
				-- when incoming heals already cover the gap and DTPS is near zero.
				local scanDtps = GetUnitThreat(scanEffUnit) or 0;
				local predDeficit = scanEffBest + (scanDtps * 1.4);
				
				-- Emergency instant buffer: cast instant Holy Shock or instant
				-- IoL Flash of Light BEFORE starting a slow 2.1s Holy Light so melee DPS
				-- do not die mid-cast. On a bursty fight (DTPS >= 4000) the buffer is
				-- raised to 60%: a 3-7k hit sequence kills a member before 45%.
				local rawScanHP = ni.unit.hp(scanEffUnit) or 100;
				local burstBuffer = (scanEffHP < 45 or rawScanHP < 45)
				or (scanDtps >= 4000 and (scanEffHP < 60 or rawScanHP < 60));
				if not tankCritical and burstBuffer then
					if shockOn and charges >= 1 and UseShock(scanEffUnit) then
						return true;
					end
					if iol and flashOn and TankFlashAllowed(scanEffUnit)
						and CastHeal(SPELL.flash, scanEffUnit, true) then
						return true;
					end
				end
				
				-- 1a) Moving / mid-jump instant heal (highest priority before the long
				--     2.1s Holy Light cast): a cast is cancelled the moment the player
				--     keeps running or lands from a jump, so spend one instant GCD.
				--     Holy Shock first, then the free Infusion of Light Flash of Light.
				if movingNow and GcdReady() and scanEffUnit ~= nil and scanEffHP < 92 then
					if shockOn and charges >= 1 then
						if UseShock(scanEffUnit) then
							return true;
						end
					end
					if flashOn and iol and TankFlashAllowed(scanEffUnit)
						and CastHeal(SPELL.flash, scanEffUnit, true) then
						return true;
					end
				end
				
				-- 1) Moving: spend free 2nd shock / IoL instant Flash without standing
				--    AoE-cluster requirement. Shock is always higher priority than Flash.
				if movingNow and not precastSoonActive and scanEffUnit ~= nil and scanEffBest > 0 then
					local movingShockUnit = (tankCritical and tankUnit ~= nil) and tankUnit or scanEffUnit;
					-- keep existing redirect: don't shock a healthy beaconed tank
					if movingShockUnit ~= nil and tankUnit ~= nil and beaconUnit ~= nil
						and UnitIsUnit(movingShockUnit, tankUnit) and UnitIsUnit(tankUnit, beaconUnit)
						and tankHP >= beaconHP and not UnitIsUnit(scanEffUnit, tankUnit) then
						local redirected = BestBeaconRedirect(scanEffUnit, beaconRedirT, SPELL.shock);
						if redirected ~= nil then
							movingShockUnit = redirected;
						end
					end
					
					if shockOn and GcdReady() then
						-- free 2nd charge: single shock on real deficit <= 90% (no shockMin cluster rule)
						if charges >= 2 and scanEffHP <= 90 then
							if UseShock(movingShockUnit) then
								return true;
							end
							-- last charge: keep existing hard gate (save it for real danger)
							elseif charges == 1 and (tankCritical or scanEffBest >= dynShockT or scanEffHP < 82) then
							if UseShock(movingShockUnit) then
								return true;
							end
						end
					end
					
					-- IoL instant Flash after shock priority (shock is stronger / rune / heal)
					if flashOn and iol and GcdReady() and scanEffHP <= 92
						and TankFlashAllowed(scanEffUnit)
						and CastHeal(SPELL.flash, scanEffUnit, true) then
						return true;
					end
				end
				
				-- 1b) AoE Holy Shock: shockMin wounded members with real damage in the
				--    rune radius (~88% bar, dynFlashT), so 2-3 wounded members
				if (not movingNow) and shockOn and charges >= 1 and tankHP >= 35 and scanEffBest >= dynFlashT
					and not precastSoonActive then
					local shockCenter, shockCount = BestShockCenter(shockT, shockMin, shockR);
					if shockCenter ~= nil and shockCount >= shockMin
						and UseShock(shockCenter) then
						return true;
					end
				end
				
				-- 2) Holy Light: dynLightT (8500 / 35% MaxHP) with predictive overheal
				--    guard and 60% HP safety net.
				-- The burst shortcut must stay near the Holy Light threshold. Dropping
				-- the bar to dynFlashT turned every mid-damage heal into a 2.1s Holy
				-- Light, so the rotation visibly lagged and the Flash heal was lost.
				local burstLight = burstActive and injured70 >= 3
				and scanEffBest >= (dynLightT * 0.7);
				local holdLightForShock = shockOn and charges >= 1 and not tankCritical
				and scanEffBest < dynLightT and scanEffHP >= 50 and movingNow;
				local activeBeaconUnit = (beaconTank ~= nil and HasAnyBeacon(beaconTank)) and beaconTank
				or ((tankUnit ~= nil and HasAnyBeacon(tankUnit)) and tankUnit or nil);
				local tankDef = (activeBeaconUnit ~= nil and not UnitIsUnit(scanEffUnit, activeBeaconUnit))
				and (EffMissing(activeBeaconUnit) or 0) or 0;
				local totalBeaconHeal = scanEffBest + tankDef;
				
				
				-- 2.0) Tank emergency: instant Holy Shock before a long Holy Light.
				--      On LoS/range fail do NOT return: fall through to Holy Light.
				if (tankCritical or tankSpiked) and tankUnit ~= nil
					and shockOn and charges >= 1 and GcdReady() then
					if UseShock(tankUnit) then
						return true;
					end
				end
				
				-- Proactive throughput cooldowns for 25+ keys (off-GCD):
				
				
				local inRaidNow = (GetNumRaidMembers() > 0);
				local bMissNow = 0;
				local beaconTankHurt = false;
				if activeBeaconUnit ~= nil and ni.unit.exists(activeBeaconUnit)
					and UnitIsDeadOrGhost(activeBeaconUnit) ~= 1
					and ni.spell.valid(activeBeaconUnit, SPELL.light, false, true, true) then
					bMissNow = EffMissing(activeBeaconUnit) or 0;
					if bMissNow >= 7000 then
						beaconTankHurt = true;
					end
				end
				local raidBeaconLight = inRaidNow and (activeBeaconUnit ~= nil or tankUnit ~= nil)
				and tankHP > 58
				and ((scanEffHP or 100) < 80 or (IncomingHeals(scanEffUnit) or 0) < 4500)
				and (scanEffBest >= 6500);
				if inRaid and (not raidBothTanksSafe) and ((ni.player.hp() or 100) > 65) and (scanEffBest < 7500) then
					raidBeaconLight = false;
				end
				local forceMTLight = inRaid and (not raidBothTanksSafe) and ((ni.player.hp() or 100) > 65)
				and (tankHealMiss >= 7500) and tankUnit ~= nil and lightOn and not movingNow;
				local keyTankBase = (tankMaxHP and tankMaxHP > 0) and tankMaxHP or 25000;
				local keyLightGate = keyTankBase * 0.28;
				if keyLightGate < 4500 then keyLightGate = 4500; end
				if keyLightGate > 9500 then keyLightGate = 9500; end
				local keyBeaconGate = keyTankBase * 0.30;
				if keyBeaconGate < 5000 then keyBeaconGate = 5000; end
				if keyBeaconGate > 10500 then keyBeaconGate = 10500; end
				local hlAvg = _G.SmartHolyHLAvg or 12000;
				if hlAvg < 8000 then hlAvg = 8000; end
				if hlAvg > 30000 then hlAvg = 30000; end
				local bigRaid = ((GetNumRaidMembers() or 0) >= 18);
				local lightMissGate = bigRaid and (hlAvg * 1.00) or (inRaid and (hlAvg * 0.62) or keyLightGate);
				local beaconSumGate = bigRaid and (hlAvg * 1.25) or (inRaid and (hlAvg * 0.72) or keyBeaconGate);
				local minTargetForBeacon = bigRaid and (hlAvg * 0.65) or (inRaid and (hlAvg * 0.38) or 3000);
				if (lightOn and not movingNow and not holdLightForShock
					and ((scanEffBest >= lightMissGate)
						or (scanEffBest >= minTargetForBeacon and totalBeaconHeal >= beaconSumGate)
						or raidBeaconLight
						or beaconTankHurt
						or (burstLight and scanEffBest >= dynFlashT)
					or scanEffHP <= 35 or rawScanHP <= 35 or tankCritical)) or forceMTLight then
					local lightUnit = scanEffUnit;
					local faithName = GetSpellInfo(160428);
					local playerHasFaith = (faithName ~= nil and ni.unit.buff("player", faithName) ~= nil);
					if playerHasFaith
						and lightUnit ~= nil
						and UnitIsUnit(lightUnit, "player")
						and (not tankCritical)
						and (ni.player.hp() or 100) >= 60 then
						local dualTarget, dualScore = nil, -1;
						for i = 1, #ni.members do
							local m = ni.members[i];
							if m and m.unit and m.range
								and ni.unit.exists(m.unit)
								and UnitIsDeadOrGhost(m.unit) ~= 1
								and UnitIsPlayer(m.unit) == 1
								and (not UnitIsUnit(m.unit, "player"))
								and (not HasAnyBeacon(m.unit))
								and ni.spell.valid(m.unit, SPELL.light, false, true, true) then
								local mHP = ni.unit.hp(m.unit) or 100;
								if mHP < 95 then
									local mMiss = EffMissing(m.unit) or 0;
									local d = (tankUnit ~= nil and (ni.unit.distance(m.unit, tankUnit) or 99))
									or (ni.unit.distance("player", m.unit) or 99);
									local meleeBonus = (d <= 10) and 2500 or 0;
									local score = mMiss + meleeBonus;
									if score > dualScore then
										dualScore = score;
										dualTarget = m.unit;
									end
								end
							end
						end
						if dualTarget ~= nil then
							lightUnit = dualTarget;
						end
					end
					
					local raidHealthy = ((scanEffUnit == nil) or ((scanEffBest or 0) < 3500)) and ((injured68 or 0) == 0);
					local hasDyingAlly = (scanEffUnit ~= nil) and ((scanEffHP or 100) < 55) and ((tankHP or 100) >= 38);
					if beaconTankHurt and raidHealthy then
						-- Рейд фуловый, а танк под Частицей просел: бьём в живого МТ без Частицы
						-- или в ближайшего союзника рядом с целью Частицы (сплэш глифа + 100% перелив в Частицу)
						local splashUnit = nil;
						if tankUnit ~= nil and not UnitIsUnit(tankUnit, activeBeaconUnit)
							and ni.unit.exists(tankUnit) and UnitIsDeadOrGhost(tankUnit) ~= 1
							and ni.spell.valid(tankUnit, SPELL.light, false, true, true) then
							splashUnit = tankUnit;
							else
							local bestDist = 99;
							for i = 1, #ni.members do
								local m = ni.members[i];
								if m and m.unit and m.range and ni.unit.exists(m.unit)
									and UnitIsDeadOrGhost(m.unit) ~= 1
									and not UnitIsUnit(m.unit, activeBeaconUnit)
									and ni.spell.valid(m.unit, SPELL.light, false, true, true) then
									local d = ni.unit.distance(m.unit, activeBeaconUnit) or 99;
									if d <= (clusterR or 8) and d < bestDist then
										bestDist = d;
										splashUnit = m.unit;
									end
								end
							end
						end
						lightUnit = splashUnit or activeBeaconUnit;
					end
					
					
					
					if ni.spell.valid(lightUnit, SPELL.light, false, true, true) then
						if (tankCritical or injured68 >= 3)
							and not ni.player.buff(SPELL.favor)
							and ni.spell.available(SPELL.favor, true) then
							ni.spell.cast(SPELL.favor);
						end
						if CastHeal(SPELL.light, lightUnit) then
							return true;
						end
					end
				end
				
				-- 3) Single Holy Shock: real damage while moving (even when tankCritical!)
				--    or while the tank is under heavy pressure. The soft bar (~88%,
				--    dynFlashT) fires only with a spare charge; the last charge is
				--    reserved for a real drop (tankCritical / dynShockT).
				local shockHard = tankCritical or scanEffBest >= dynShockT or (movingNow and scanEffHP < 82);
				local shockSoft = charges >= 2 and scanEffBest >= 3500 and scanEffHP < 82 and ni.player.power() > 35;
				if shockOn and charges >= 1
					and (not precastSoonActive or tankCritical)
					and ((movingNow and (shockHard or shockSoft))
						or (holdLightForShock and scanEffHP < 85)
						or (tankUnit ~= nil and tankHP < 70)
					or (not tankCritical and tankHeavy and (shockHard or shockSoft))) then
					local shockUnit = (movingNow and tankCritical and tankUnit ~= nil) and tankUnit or scanEffUnit;
					if inRaid and tankUnit ~= nil and not DirectHealAllowed(tankUnit) then
						if shockUnit == nil or not DirectHealAllowed(shockUnit) then
							shockUnit = BestBeaconRedirect(tankUnit, beaconRedirT, SPELL.shock);
							if (shockUnit == nil or not DirectHealAllowed(shockUnit)) and scanEffUnit ~= nil and DirectHealAllowed(scanEffUnit) then
								shockUnit = scanEffUnit;
							end
						end
						elseif tankUnit ~= nil and UnitIsUnit(shockUnit, tankUnit) and tankHP >= beaconHP
						and HasAnyBeacon(tankUnit) then
						shockUnit = BestBeaconRedirect(tankUnit, beaconRedirT, SPELL.shock);
					end
					if UseShock(shockUnit) then
						return true;
					end
				end
				
				-- 4) Flash of Light: small-to-mid real damage (dynFlashT..dynLightT),
				--    blocked on group during tankHeavy in 80-lvl keys (tankMaxHP >= 15000)
				--    so tank never gets one-shot during a 1.4s Flash GCD.
				if (not inRaid) and shockOn and PlayerMovingNow()
					and (not tankCritical)
					and (scanEffHP or 100) >= 85
					and ((ni.player.hp() or 100) <= 82 or (EffMissing("player") or 0) >= 3200)
					and GcdReady() and (ShockCharges() >= 1)
					and ni.spell.available(SPELL.shock, true)
					and ni.spell.valid("player", SPELL.shock, false, true, true) then
					tinsert(shockRecharge, GetTime());
					ni.spell.cast(SPELL.shock, "player");
					return true;
				end
				
				local flashMinMiss = inRaid and 3500 or dynFlashT;
				local blockGroupFlash = tankCritical or (tankHeavy and tankMaxHP >= 15000);
				if flashOn and scanEffBest >= flashMinMiss and scanEffBest < dynLightT
					and not blockGroupFlash then
					local flashUnit = scanEffUnit;
					if inRaid and tankUnit ~= nil and not DirectHealAllowed(tankUnit) then
						if flashUnit == nil or not DirectHealAllowed(flashUnit) then
							flashUnit = BestBeaconRedirect(tankUnit, beaconRedirT, SPELL.flash);
							if (flashUnit == nil or not DirectHealAllowed(flashUnit)) and scanEffUnit ~= nil and DirectHealAllowed(scanEffUnit) then
								flashUnit = scanEffUnit;
							end
						end
						elseif tankUnit ~= nil and UnitIsUnit(flashUnit, tankUnit) and tankHP >= beaconHP
						and HasAnyBeacon(tankUnit) then
						flashUnit = BestBeaconRedirect(tankUnit, beaconRedirT, SPELL.flash);
					end
					if iol and scanEffBest >= flashMinMiss
						and CastHeal(SPELL.flash, flashUnit, true) then
						return true;
					end
					
					if TankFlashAllowed(flashUnit) and not movingNow then
						if CastHeal(SPELL.flash, flashUnit) then
							return true;
						end
						elseif lightOn and (scanEffBest >= 7500 or (scanEffBest >= 3200 and totalBeaconHeal >= 6800))
						and ni.spell.valid(flashUnit, SPELL.light, false, true, true) then
						if CastHeal(SPELL.light, flashUnit) then
							return true;
						end
						
						if UseIolHeal(flashUnit) then
							return true;
						end
					end
				end
				
				-- 5) Second Holy Shock charge: dump it on real damage so the recharge
				--    never idles; the first charge stays reserved for AoE / crisis.
				local dumpHpGate = inRaidNow and 88 or (shockDump < 82 and 82 or shockDump);
				local dumpManaGate = inRaidNow and 50 or 40;
				local dumpMissGate = inRaidNow and 3000 or dynFlashT;
				if shockOn and charges >= 2 and not tankCritical and not precastSoonActive
					and scanEffBest >= dumpMissGate and ni.player.power() > dumpManaGate
					and scanEffHP < dumpHpGate and UseShock(scanEffUnit) then
					return true;
				end
				
				
				
				
				
				
				-- 6) Low-mana fallback: if Holy Light cannot be cast (out of mana),
				--    never stand idle — immediately spend Holy Shock or Flash of Light.
				if not lightOn and (scanEffBest >= 2500 or tankCritical) then
					local oomUnit = (tankCritical and tankUnit ~= nil) and tankUnit or scanEffUnit;
					if shockOn and charges >= 1 and UseShock(oomUnit) then
						return true;
					end
					if flashOn and not movingNow and TankFlashAllowed(oomUnit) then
						if CastHeal(SPELL.flash, oomUnit) then
							return true;
						end
					end
				end
				
				-- 7) Safe window dispel: cleanses any remaining magic/poison/disease ONLY
				--    when all healing priorities are satisfied and everyone is healthy (>= 88%).
				if dispelOn and not tankCritical and not tankHeavy
					and not precastSoonActive
					and (tankUnit == nil or tankHP >= 85)
					and heavyAlly == nil
					and scanEffHP >= 88
					and (now - lastDispel) > DISPEL_GAP then
					if _G.PaladinSmartHeal and _G.PaladinSmartHeal.PickSplitDispel
						and _G.PaladinSmartHeal.PickSplitDispel(false, GcdReady() and ni.spell.available(4987, true), _G.PaladinBossDB) then
						_G.SmartHolyLastDispel = now;
						DISPEL_GAP = 0.32 + (math.random() * 0.38);
						return true;
					end
				end
			
			
			-- 8) Judgement of Light: SAFE FILLER at the very bottom of the rotation.
			--    It can never delay a heal, a shock or a dispel. Two tiers:
			--      L1 critical: refresh Judgements of the Pure (53657, +15% cast
			--         speed) when < 2.5s left, only while the group/tank are stable
			--         (>= 85% / >= 88%).
			--      L2 planned: refresh 53657 when < 8s left, or maintain the
			--         Judgement of Light debuff (20185) on a boss/fat target, only
			--         in a very quiet window (>= 90% / >= 95%, DTPS <= 3500,
			--         <= 3 tank mobs or a boss target). A foreign 20185 debuff is
			--         never overwritten.
			if judgeOn and not tankCritical and not tankHeavy
				and type(tankUnit) == "string" and UnitExists(tankUnit) == 1
				and UnitExists(tankUnit .. "target") == 1
				and (_G.PaladinSmartHeal and _G.PaladinSmartHeal.CanJudgeEnemy and _G.PaladinSmartHeal.CanJudgeEnemy(tankUnit .. "target", tankUnit))
				and not precastSoonActive
				and GcdReady() then
				local pureRem = ni.player.buffremaining(53657) or 0;
				local mana = ni.player.power() or 0;
				local needPureCritical = pureRem < 2.5;
				local needPurePlanned = pureRem < 8;
				local minRaidHPForJudge = inRaid and 90 or 85;
				local minTankHPForJudge = inRaid and 92 or 88;
				local safeL1 = scanEffHP >= minRaidHPForJudge and (tankUnit == nil or tankHP >= minTankHPForJudge)
				and ((injured68 or 0) == 0);
				local safeL2Base = scanEffHP >= 92 and (tankUnit == nil or tankHP >= 95)
				and ((injured68 or 0) == 0) and tDtps <= 3500;
				local judgeMobs = 0;
				if tankUnit ~= nil and tankMobsT > 0 then
					judgeMobs = EnemiesNearTank(tankUnit, 10);
				end
				
				local function CanJudgeTarget(u)
					return u ~= nil and ni.unit.exists(u)
					and UnitIsDeadOrGhost(u) ~= 1
					and UnitCanAttack("player", u) == 1;
				end
				
				local function PickJudgeTarget(spellID)
					local cands = { "target", "focus" };
					if tankUnit ~= nil then
						tinsert(cands, tankUnit .. "target");
					end
					tinsert(cands, "targettarget");
					for i = 1, #cands do
						local u = cands[i];
						if CanJudgeTarget(u) and ni.spell.valid(u, spellID, false, true, false) then
							return u;
						end
					end
					return nil;
				end
				
				-- Level 1: critical 53657 refresh (any judgement by mana rule)
				if needPureCritical and safeL1 then
					local spellID = (mana >= 50) and 20271 or 53408;
					local jt = PickJudgeTarget(spellID);
					if jt ~= nil and ni.spell.available(spellID, true) then
						ni.spell.cast(spellID, jt);
						return true;
					end
				end
				
				-- Level 2: planned 53657 refresh OR boss/fat JoL (20185) upkeep
				if safeL2Base then
					local jolTarget, needJoLDebuff = nil, false;
					if mana >= 35 then
						local debuffCands = { "target", "targettarget", "boss1" };
						if tankUnit ~= nil then
							tinsert(debuffCands, tankUnit .. "target");
						end
						for i = 1, #debuffCands do
							local u = debuffCands[i];
							if CanJudgeTarget(u) then
								local bossOrFat = (UnitLevel(u) == -1)
								or ((UnitHealthMax(u) or 0) >= 60000);
								if bossOrFat
									and (judgeMobs <= 3 or UnitLevel(u) == -1)
									and ni.spell.valid(u, 20271, false, true, false) then
									local anyJoL = ni.unit.debuff(u, 20185) ~= nil;
									local myJoL = ni.unit.debuffremaining(u, 20185, "player") or 0;
									if (not anyJoL) or (myJoL > 0 and myJoL < 3) then
										jolTarget = u;
										needJoLDebuff = true;
									end
								end
							end
							if needJoLDebuff then
								break;
							end
						end
					end
					if needJoLDebuff and jolTarget ~= nil
						and ni.spell.available(20271, true) then
						ni.spell.cast(20271, jolTarget);
						return true;
					end
					if needPurePlanned and judgeMobs <= 3 then
						local spellID = (mana >= 50) and 20271 or 53408;
						local jt = PickJudgeTarget(spellID);
						if jt ~= nil and ni.spell.available(spellID, true) then
							ni.spell.cast(spellID, jt);
							return true;
						end
					end
				end
			end
			return false;
		end,
		-----------------------------------
		-- ["Cleanse (Member)"] = function()
		-- local _, enabled = GetSetting("cleans")
		-- if enabled		
		-- and ni.spell.available(4987) then
		-- for i = 1, #ni.members do
		-- if ni.unit.debufftype(ni.members[i].unit, "Magic|Disease|Poison")
		-- and ni.healing.candispel(ni.members[i].unit)
		-- and GetTime() - data.LastDispel > 1.2
		-- and ni.spell.valid(ni.members[i].unit, 4987, false, true, true) then
		-- ni.spell.cast(4987, ni.members[i].unit)
		-- data.LastDispel = GetTime()
		-- return true
		-- end
		-- end
		-- end
		-- end,
		-----------------------------------
		["Hand of Freedom (Member)"] = function()
			local _, enabled = GetSetting("freedom")
			if enabled and GcdReady() and ni.spell.available(1044) then
				local ally = FreedomTarget(tankUnitRef);
				if ally ~= nil then
					local now = GetTime();
					local guid = UnitGUID(ally);
					if freedomWaitTarget ~= guid or (now - freedomWaitAt) > 2.5 then
						freedomWaitTarget = guid;
						freedomWaitAt = now + 0.40 + math.random() * 0.45;
						return false;
					end
					if now >= freedomWaitAt then
						freedomWaitTarget = nil;
						ni.spell.cast(1044, ally)
						return true
					end
					else
					freedomWaitTarget = nil;
				end
			end
		end,
		-----------------------------------
		["Turn Evil (Auto Use)"] = function()        
			local _, enabled = GetSetting("turn")
			if enabled 
				and ni.unit.exists("target")
				and ni.spell.available(10326)
				and UnitCanAttack("player", "target") then
				enemies = CachedEnemiesInRange("player", 25)
				local dontTurn = false
				for i = 1, #enemies do
					local tar = enemies[i].guid; 
					if (ni.unit.creaturetype(enemies[i].guid) == 3
						or ni.unit.creaturetype(enemies[i].guid) == 6
					or ni.unit.aura(enemies[i].guid, 49039))
					and ni.unit.debuff(tar, 10326, "player") then
					dontTurn = true
					break
					end
				end
				if not dontTurn then
					for i = 1, #enemies do
						local tar = enemies[i].guid; 
						if (ni.unit.creaturetype(enemies[i].guid) == 3
							or ni.unit.creaturetype(enemies[i].guid) == 6
						or ni.unit.aura(enemies[i].guid, 49039))
						and not ni.unit.isboss(tar)
						and not ni.unit.debuffs(tar, "23920||35399||69056", "EXACT")
						and not ni.unit.debuff(tar, 10326, "player")
						and ni.spell.valid(enemies[i].guid, 10326, false, true, true)
						and GetTime() - data.paladin.LastTurn > 1.5 then
						ni.spell.cast(10326, tar)
						data.paladin.LastTurn = GetTime()
						return true
						end
					end
				end
			end
		end,
		-----------------------------------
		["Hammer of Wrath (Auto Target)"] = function()
			local _, enabled = GetSetting("masswrath")
			if enabled
				and ni.player.power() > 60
				and ni.spell.available(48806)
				and UnitCanAttack("player", "target") then
				enemies = CachedEnemiesInRange("player", 29)
				for i = 1, #enemies do
					local executetar = enemies[i].guid;
					if ni.unit.hp(executetar) < 20
						and ni.spell.valid(executetar, 48806, true, true) then
						ni.spell.cast(48806, executetar)
						return true
					end
				end					
			end
		end,
		-----------------------------------
		["Control (Member)"] = function()
			local _, enabled = GetSetting("control")
			if enabled
				and ni.spell.available(10308) then
				for i = 1, #ni.members do
					local ally = ni.members[i].unit
					if data.ControlMember(ally)
						and not data.UnderControlMember(ally)
						and ni.spell.valid(ally, 10308, false, true, true) then
						ni.spell.cast(10308, ally)
						return true
					end
				end
			end
		end,
		-----------------------------------
		["Window"] = function()
			if not popup_shown then
				ni.debug.popup("Holy Paladin by DarhangeR for 3.3.5a", 
				"Welcome to Holy Paladin Profile! Support and more in Discord > https://discord.gg/TEQEJYS.\n\n--Profile Function--\n-For enable priority healing Main Tank put tank name to Tank Overrides and press Enable Main")	
				popup_shown = true;
			end 
		end,
	}
	
	ni.bootstrap.profile("Holy_DarhangeR", queue, abilities, OnLoad, OnUnLoad);
	else
	local queue = {
		"Error",
	}
	local abilities = {
		["Error"] = function()
			ni.vars.profiles.enabled = false;
			if build > 30300 then
				ni.frames.floatingtext:message("This profile is meant for WotLK 3.3.5a! Sorry!")
				elseif level < 80 then
				ni.frames.floatingtext:message("This profile is meant for level 80! Sorry!")
				elseif data == nil then
				ni.frames.floatingtext:message("Data file is missing or corrupted!");
			end
		end,
	}
	ni.bootstrap.profile("Holy_DarhangeR", queue, abilities);
end										