"""weather-climates.json: the one table the client (game/weather_model.gd) and the server (WeatherModel.cs) both read
(owner 2026-11-29). Weights are per season (spring, summer, autumn, winter) over the eight base kinds; where a
season is cold, part of the falling weather comes down as snow instead (snow_share)."""
import json, sys

BASE = ["clear", "fair", "overcast", "mist", "drizzle", "showers", "rain", "thunder"]
C = {
  # mild: the country round the capitals and the first towns
  "mild":      {"cold": [0, 0, 0, 1], "snow_share": 0.45, "w": [
      [20, 30, 15, 5, 8, 15, 5, 2], [35, 35, 8, 2, 3, 10, 3, 4], [15, 25, 20, 8, 10, 10, 10, 2], [15, 20, 30, 8, 10, 5, 10, 2]]},
  "temperate": {"cold": [0, 0, 0, 1], "snow_share": 0.55, "w": [
      [15, 25, 15, 5, 10, 15, 10, 5], [30, 30, 10, 2, 5, 12, 5, 6], [10, 20, 20, 10, 12, 10, 13, 5], [10, 15, 28, 10, 10, 5, 17, 5]]},
  "forest":    {"cold": [0, 0, 0, 1], "snow_share": 0.55, "w": [
      [12, 22, 15, 10, 10, 14, 12, 5], [25, 28, 12, 6, 6, 12, 6, 5], [8, 16, 20, 16, 12, 10, 13, 5], [8, 14, 26, 14, 10, 5, 18, 5]]},
  # bogs and swamps: never snow - drizzle and fog in the cold months
  "bog":       {"cold": [0, 0, 0, 0], "snow_share": 0.0, "w": [
      [5, 12, 20, 25, 20, 8, 8, 2], [12, 20, 18, 18, 12, 10, 6, 4], [4, 8, 20, 30, 22, 6, 8, 2], [3, 6, 22, 35, 26, 2, 6, 0]]},
  "coast":     {"cold": [0, 0, 0, 0], "snow_share": 0.0, "w": [
      [15, 25, 12, 5, 8, 18, 12, 5], [30, 30, 8, 5, 5, 12, 5, 5], [10, 18, 18, 6, 10, 15, 15, 8], [8, 14, 24, 6, 14, 12, 16, 6]]},
  "highland":  {"cold": [0, 0, 1, 1], "snow_share": 0.8, "w": [
      [15, 22, 18, 10, 8, 12, 10, 5], [25, 28, 12, 6, 5, 12, 6, 6], [10, 15, 22, 12, 10, 10, 15, 6], [10, 12, 25, 10, 8, 8, 20, 7]]},
  "moor":      {"cold": [0, 0, 0, 1], "snow_share": 0.5, "w": [
      [8, 15, 20, 25, 12, 10, 8, 2], [18, 22, 15, 18, 8, 10, 6, 3], [5, 10, 22, 30, 15, 8, 8, 2], [5, 8, 25, 30, 12, 5, 13, 2]]},
  # snowfields: snow all year, a summer of mostly clear days and flurries
  "snow":      {"cold": [1, 1, 1, 1], "snow_share": 1.0, "w": [
      [20, 25, 20, 5, 0, 10, 15, 5], [35, 30, 15, 5, 0, 10, 5, 0], [15, 20, 25, 5, 0, 10, 20, 5], [10, 15, 25, 5, 0, 10, 25, 10]]},
  # the Cursed Forest: heavy fog whatever the season
  "dark":      {"cold": [0, 0, 0, 0], "snow_share": 0.0, "w": [
      [2, 6, 22, 45, 12, 5, 6, 2], [4, 10, 22, 40, 10, 6, 5, 3], [2, 5, 22, 48, 12, 4, 5, 2], [2, 4, 25, 50, 12, 2, 5, 0]]},
  # fire and ash: no snow, little rain, a haze
  "volcanic":  {"cold": [0, 0, 0, 0], "snow_share": 0.0, "w": [
      [20, 25, 25, 26, 0, 2, 0, 2], [22, 25, 25, 24, 0, 2, 0, 2], [20, 25, 25, 26, 0, 2, 0, 2], [20, 25, 25, 26, 0, 2, 0, 2]]},
}
Z = {
  # Albion
  0: "mild", 1: "mild", 2: "highland", 3: "highland", 4: "moor", 6: "coast", 7: "forest", 8: "forest", 9: "bog",
  10: "temperate", 11: "forest", 12: "snow", 13: "temperate", 14: "highland", 15: "highland", 16: "mild", 17: "temperate",
  18: "temperate", 20: "temperate", 26: "mild", 50: "coast", 51: "coast", 52: "coast", 53: "temperate", 54: "coast",
  55: "coast", 56: "temperate", 57: "coast", 64: "temperate",
  # Midgard
  100: "mild", 101: "mild", 102: "snow", 103: "temperate", 104: "volcanic", 105: "forest", 106: "highland", 107: "bog",
  108: "snow", 111: "snow", 112: "snow", 113: "snow", 114: "highland", 115: "snow", 116: "highland", 117: "temperate",
  118: "temperate", 119: "temperate", 120: "mild", 121: "temperate", 122: "coast",
  151: "coast", 152: "snow", 153: "volcanic", 154: "highland", 155: "coast", 156: "forest", 158: "forest",
  # Hibernia
  181: "forest", 182: "forest", 183: "temperate", 184: "highland", 185: "coast", 186: "coast", 187: "forest",
  200: "mild", 201: "highland", 202: "coast", 203: "coast", 204: "forest", 205: "bog", 206: "temperate", 207: "mild",
  208: "dark", 209: "mild", 210: "highland", 211: "highland", 212: "temperate", 213: "temperate", 214: "highland",
  215: "temperate", 216: "highland", 217: "temperate", 218: "temperate", 219: "temperate", 225: "temperate",
  # battlegrounds and housing
  250: "highland", 251: "temperate", 252: "temperate", 253: "temperate", 260: "mild", 261: "mild", 262: "mild",
  266: "temperate", 267: "temperate", 268: "temperate", 272: "mild", 273: "mild", 274: "mild",
}
for c in C.values():
    for row in c["w"]:
        assert len(row) == 8 and sum(row) == 100, row
out = {
  "_about": "Offline DAoC Remastered weather (2026-11-29): read by game/weather_model.gd and the server's WeatherModel.cs. "
            "Weeks start Sunday 00:00 US Eastern; the week from season_epoch is season_at_epoch (0 spring .. 3 winter).",
  "season_epoch": 1795928400, "season_at_epoch": 2, "week_s": 604800,
  "slot_s": 1800, "front_units_s": 60, "default": "temperate",
  "base_kinds": BASE, "climates": C, "zones": {str(k): v for k, v in Z.items()},
}
json.dump(out, open(sys.argv[1], "w"), indent=1)
print("climates:", len(C), "zones:", len(Z))
