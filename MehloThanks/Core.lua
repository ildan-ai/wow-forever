local _, ns = ...

-- A paladin reblesses every five minutes; one thank you per caster per window keeps chat quiet.
ns.WINDOW = 15 * 60

local lastThanked = {}

-- Aura data is secret to addons while auras are restricted; a secret value cannot be compared or
-- tested, so this check always comes first.
local function secret(value)
  return issecretvalue ~= nil and issecretvalue(value)
end

-- A stranger has no unit token, so the caster is read by GUID. A group member's GUID that is
-- hidden counts as a match: better to skip a stranger than to emote at a groupmate every pull.
local function inGroup(guid)
  for i = 1, 40 do
    for _, unit in ipairs({ "party" .. i, "raid" .. i }) do
      local member = UnitGUID(unit)
      if secret(member) or member == guid then return true end
    end
  end
  return false
end

-- When surnames are in use, UnitNameFromGUID's second return is the surname, joined as the
-- game's own name code does; otherwise the second return is a realm and is never used.
local function targetName(guid)
  local name, surname = UnitNameFromGUID(guid)
  if secret(name) or type(name) ~= "string" or name == "" then return nil end
  if (not RegionalUniqueNamesEnabled or not RegionalUniqueNamesEnabled()) then return name end
  if secret(surname) or type(surname) ~= "string" or surname == "" then return name end
  local separator = Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR
  if name:find(separator, 1, true) then return name end
  return name .. separator .. surname
end

-- Returns the caster's name when this aura is a buff from a player outside the group
-- who has not been thanked within the window.
function ns.CasterToThank(aura, now)
  if secret(aura) or not aura or secret(aura.isHelpful) or not aura.isHelpful then return nil end
  local id = aura.auraInstanceID
  if secret(id) then return nil end
  -- The aura can be gone by the time it is read, and the call errors on a stale instance.
  local ok, guid = pcall(C_UnitAuras.GetAuraCasterGUID, "player", id)
  if not ok or secret(guid) then return nil end
  if type(guid) ~= "string" or not guid:match("^Player%-") then return nil end
  -- A hidden own GUID cannot be compared, and then the buff could be my own, so nobody is thanked.
  local me = UnitGUID("player")
  if secret(me) or guid == me then return nil end
  if inGroup(guid) then return nil end
  local last = lastThanked[guid]
  if last and now - last < ns.WINDOW then return nil end
  local name = targetName(guid)
  if not name then return nil end
  lastThanked[guid] = now
  return name
end

local function thank(aura)
  local name = ns.CasterToThank(aura, GetTime())
  if name then C_ChatInfo.PerformEmote("THANK", name, true) end
end

-- A full update replays every buff already on the character, so it thanks no one.
function ns.OnAura(info)
  if secret(info) or not info or secret(info.isFullUpdate) or info.isFullUpdate then return end
  -- In combat the lists themselves can be hidden, and reading a hidden list errors.
  if secret(info.addedAuras) or secret(info.updatedAuraInstanceIDs) then return end
  for _, aura in ipairs(info.addedAuras or {}) do thank(aura) end
  -- A rebuff of a buff already on the character arrives as an update, not an addition.
  for _, id in ipairs(info.updatedAuraInstanceIDs or {}) do
    if not secret(id) then thank(C_UnitAuras.GetAuraDataByAuraInstanceID("player", id)) end
  end
end

local frame = CreateFrame("Frame")
frame:RegisterUnitEvent("UNIT_AURA", "player")
frame:SetScript("OnEvent", function(_, _, _, info)
  ns.OnAura(info)
end)
