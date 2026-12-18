--!nonstrict
-- Resets a manually chosen theme mode ([theme] mode = "light"/"dark") back to "auto" at the
-- next sunrise or sunset, so a manual toggle only lasts until auto's next scheduled change.
--
-- Plugins get no live day/night phase from Noctalia (the night-light snapshot only refreshes
-- while night light is enabled), so this ports computeSolarTimes from Noctalia's
-- src/system/day_night_schedule.cpp to flip at the same minute as theme auto.
-- shortcut: coordinates come only from Noctalia's resolved-location cache; add [location]
-- custom_schedule and manual latitude/longitude if either gets used.

-- Sunrise and sunset in minutes after local midnight.
local function solarTimes(lat, lon, dayOfYear, tzOffsetMin)
  local y = 2 * math.pi / 365 * (dayOfYear - 1)
  local equationOfTime = 229.18
    * (0.000075 + 0.001868 * math.cos(y) - 0.032077 * math.sin(y) - 0.014615 * math.cos(2 * y) - 0.040849 * math.sin(2 * y))
  local declination = 0.006918
    - 0.399912 * math.cos(y)
    + 0.070257 * math.sin(y)
    - 0.006758 * math.cos(2 * y)
    + 0.000907 * math.sin(2 * y)
    - 0.002697 * math.cos(3 * y)
    + 0.00148 * math.sin(3 * y)
  local latRad = math.rad(lat)
  local hourAngleArg = math.cos(math.rad(90.833)) / (math.cos(latRad) * math.cos(declination))
    - math.tan(latRad) * math.tan(declination)
  if hourAngleArg > 1 then
    return 0, 0 -- polar night
  elseif hourAngleArg < -1 then
    return 0, 1440 -- polar day
  end
  local hourAngleDeg = math.deg(math.acos(hourAngleArg))
  local solarNoon = 720 - 4 * lon - equationOfTime + tzOffsetMin
  return math.round(solarNoon - hourAngleDeg * 4) % 1440, math.round(solarNoon + hourAngleDeg * 4) % 1440
end

-- Self-check: Berlin on 21 June (CEST) has sunrise 04:43 and sunset 21:33.
do
  local sunrise, sunset = solarTimes(52.52, 13.405, 172, 120)
  assert(sunrise == 283 and sunset == 1293, `solarTimes self-check failed: {sunrise} {sunset}`)
end

local locationFile = (noctalia.getenv("XDG_CACHE_HOME") or "~/.cache") .. "/noctalia/location.json"
local phaseFile = noctalia.pluginDataDir() .. "/phase"

-- "day", "night", or nil while Noctalia has not resolved a location yet.
local function currentPhase()
  local location = noctalia.json.decode(noctalia.readFile(locationFile) or "")
  if type(location) ~= "table" or type(location.latitude) ~= "number" or type(location.longitude) ~= "number" then
    return nil
  end
  local now = os.date("*t")
  local sign, hours, minutes = os.date("%z"):match("([+-])(%d%d)(%d%d)")
  local tzOffsetMin = (tonumber(hours) * 60 + tonumber(minutes)) * (sign == "-" and -1 or 1)
  local sunrise, sunset = solarTimes(location.latitude, location.longitude, now.yday, tzOffsetMin)
  local nowMin = now.hour * 60 + now.min
  local night
  if sunrise == 0 and sunset == 0 then
    night = true
  elseif sunset > sunrise then
    night = nowMin >= sunset or nowMin < sunrise
  else
    night = nowMin >= sunset and nowMin < sunrise
  end
  return night and "night" or "day"
end

local function check()
  local phase = currentPhase()
  local last = noctalia.readFile(phaseFile)
  if phase == nil or phase == last then
    return
  end
  noctalia.writeFile(phaseFile, phase)
  -- No reset on the very first run, and none when auto is already active (it would only
  -- rewrite settings.toml).
  if last ~= nil and noctalia.getSetting("theme.mode") ~= "auto" then
    noctalia.log(`{last} -> {phase}: resetting theme mode to auto`)
    noctalia.runAsync({ "noctalia", "msg", "theme-mode-set", "auto" })
  end
end

noctalia.setUpdateInterval(60000)

function update()
  check()
end

-- A boundary may have passed during suspend.
function onResume()
  check()
end

-- Defined so a [theme] mode change does not reload this script.
function onConfigChanged() end

check()
