using System;
using System.Collections.Generic;
using System.Text.Json;

namespace DOL.GS;

/// <summary>
/// The world's weather (owner 2026-11-29): the server's half of the client's game/weather_model.gd - the same table
/// (weather-climates.json beside the server), the same whole-number arithmetic, checked against the same reference
/// (claude-work/wx2/model.py) - so a bot standing in the rain sees the rain the player sees. The realm's weather is a
/// chain with memory (ten real minutes a step) whose kinds come out in each month's shares; severe weather's chance
/// starts at 1% after each one and grows every half hour it doesn't come; the systems drift east; each zone reads them
/// through its climate; summer afternoons raise isolated storm cells. The weather changes nothing in play - bots only
/// talk about it (AutonomousWorldTalk).
/// </summary>
public static class WeatherModel
{
    public enum Kind { Clear, Fair, Overcast, Mist, Drizzle, Showers, Rain, Thunder, Flurries, Snow, Blizzard, Gale, SevereStorm, StormGale }
    public enum Season { Spring, Summer, Autumn, Winter }

    public readonly record struct Weather(Kind Kind, Kind Next, Kind Prev, double F, Season Season, bool Severe, double Cell, bool CellThunder);

    public const string FileName = "weather-climates.json";
    private const int NS = 8;

    private sealed class Climate
    {
        public string Name = "temperate";
        public double[] Snow = new double[12];
    }

    private static readonly object Sync = new();
    private static bool _loaded;
    private static double _stepS = 600;
    private static int _block = 36, _back = 2;
    private static double[] _stay = [0.8, 0.7, 0.78, 0.62, 0.62, 0.78, 0.35, 0.45];
    private static double[][] _next;
    private static double[][] _month;
    private static double _sevStart = 0.01, _sevGrow0 = 0.004, _sevGrow1 = 0.012;
    private static int _sevCycle = 3;
    private static double[] _sevMonth = new double[12];
    private static int _taperAfter = 4, _drySteps = 3;
    private static double _taperChance = 0.45, _dryFloor = 0.2;
    // (owner 2026-12-03: "any weather type that lasts more than 2 cycles should start to diminish in how dominant it is ...
    // good weather is slightly weighted higher than bad weather, unless it's been a while that there has been bad weather")
    private static int _fadeAfter = 2, _thirstAfter = 18;
    private static double _fade = 0.8, _fadeGood = 0.92, _thirstGain = 0.06, _thirstMax = 3.0;
    private static double[] _clearing = [0.5, 0.35, 0.1, 0.05, 0, 0, 0, 0];
    private static double[] _cellMonths = new double[12];
    private static double _cellGrid = 40000, _cellSub = 300, _cellLife = 720, _cellSpeed = 150, _cellR0 = 22000, _cellR1 = 42000, _cellChance = 0.012;
    private static string _default = "temperate";
    private static readonly Dictionary<string, Climate> Climates = new();
    private static readonly Dictionary<int, string> Zones = new();
    private static readonly double[] Mids = new double[12];
    private static readonly int[] MonthDays = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];

    private static double[] Arr(JsonElement e)
    {
        var l = new List<double>();
        foreach (JsonElement v in e.EnumerateArray())
            l.Add(v.GetDouble());
        return l.ToArray();
    }

    private static void Load()
    {
        if (_loaded)
            return;
        lock (Sync)
        {
            if (_loaded)
                return;
            double acc = 0;
            for (int m = 0; m < 12; m++)
            {
                Mids[m] = acc + MonthDays[m] / 2.0;
                acc += MonthDays[m];
            }
            WorldCalendar.Load();
            try
            {
                JsonElement r = WorldCalendar.Table.RootElement;
                JsonElement ch = r.GetProperty("chain");
                _stepS = ch.GetProperty("step_s").GetDouble();
                _block = ch.GetProperty("block").GetInt32();
                _back = ch.GetProperty("back").GetInt32();
                _stay = Arr(ch.GetProperty("stay"));
                var nx = new List<double[]>();
                foreach (JsonElement row in ch.GetProperty("next").EnumerateArray())
                    nx.Add(Arr(row));
                _next = nx.ToArray();
                var mo = new List<double[]>();
                foreach (JsonElement row in ch.GetProperty("month").EnumerateArray())
                    mo.Add(Arr(row));
                _month = mo.ToArray();
                if (ch.TryGetProperty("taper", out JsonElement tp))
                {
                    _taperAfter = tp.GetProperty("after_wet_steps").GetInt32();
                    _taperChance = tp.GetProperty("chance").GetDouble();
                    _clearing = Arr(tp.GetProperty("clearing"));
                    _drySteps = tp.GetProperty("dry_steps").GetInt32();
                    _dryFloor = tp.GetProperty("dry_floor").GetDouble();
                    if (tp.TryGetProperty("fade_after", out JsonElement fa)) _fadeAfter = fa.GetInt32();
                    if (tp.TryGetProperty("fade", out JsonElement fd)) _fade = fd.GetDouble();
                    if (tp.TryGetProperty("fade_good", out JsonElement fg)) _fadeGood = fg.GetDouble();
                    if (tp.TryGetProperty("thirst_after", out JsonElement ta)) _thirstAfter = ta.GetInt32();
                    if (tp.TryGetProperty("thirst_gain", out JsonElement tg)) _thirstGain = tg.GetDouble();
                    if (tp.TryGetProperty("thirst_max", out JsonElement tm)) _thirstMax = tm.GetDouble();
                }
                JsonElement sv = r.GetProperty("severe");
                _sevStart = sv.GetProperty("start").GetDouble();
                double[] g = Arr(sv.GetProperty("grow"));
                _sevGrow0 = g[0];
                _sevGrow1 = g[1];
                _sevCycle = sv.GetProperty("cycle").GetInt32();
                _sevMonth = Arr(sv.GetProperty("month"));
                JsonElement ce = r.GetProperty("cells");
                _cellMonths = Arr(ce.GetProperty("months"));
                _cellGrid = ce.GetProperty("grid").GetDouble();
                _cellSub = ce.GetProperty("sub_s").GetDouble();
                _cellLife = ce.GetProperty("life_s").GetDouble();
                _cellSpeed = ce.GetProperty("speed").GetDouble();
                double[] rad = Arr(ce.GetProperty("radius"));
                _cellR0 = rad[0];
                _cellR1 = rad[1];
                _cellChance = ce.GetProperty("chance").GetDouble();
                _default = r.GetProperty("default").GetString() ?? "temperate";
                foreach (JsonProperty c in r.GetProperty("climates").EnumerateObject())
                    Climates[c.Name] = new Climate { Name = c.Name, Snow = Arr(c.Value.GetProperty("snow")) };
                foreach (JsonProperty z in r.GetProperty("zones").EnumerateObject())
                    Zones[int.Parse(z.Name)] = z.Value.GetString();
            }
            catch (Exception e)
            {
                DOL.Logging.LoggerManager.Create(typeof(WeatherModel)).Warn("weather-climates.json: " + e.Message);
                _next ??= new double[NS][];
                for (int i = 0; i < NS; i++)
                    _next[i] ??= [1, 1, 1, 1, 1, 1, 1, 1];
                _month ??= new double[12][];
                for (int i = 0; i < 12; i++)
                    _month[i] ??= [15, 20, 20, 10, 15, 15, 2, 3];
            }
            _loaded = true;
        }
    }

    // ------------------------------------------------------------ the shared arithmetic (weather_model.gd matches it)

    public static uint H32(uint x)
    {
        unchecked
        {
            x ^= x >> 16;
            x *= 0x7feb352d;
            x ^= x >> 15;
            x *= 0x846ca68b;
            x ^= x >> 16;
            return x;
        }
    }

    public static double U01(long a, long b, long c) =>
        H32((uint)(a & 0xFFFFFFFF) ^ H32((uint)(b & 0xFFFFFFFF) ^ H32((uint)(c & 0xFFFFFFFF)))) / 4294967296.0;

    public static int WeatherRegion(int zoneId) => zoneId < 100 ? 1 : zoneId < 180 ? 2 : zoneId < 250 ? 3 : 4;

    public static string ClimateName(int zoneId)
    {
        Load();
        return Zones.TryGetValue(zoneId, out string n) ? n : _default;
    }

    private static Climate ClimateOf(int zoneId) => Climates.TryGetValue(ClimateName(zoneId), out Climate c) ? c : new Climate();

    private static double[] MonthPi(double doyF)
    {
        int i = 11;
        for (int m = 0; m < 12; m++)
            if (doyF >= Mids[m])
                i = m;
        double a = Mids[i];
        if (doyF < Mids[0])
        {
            a = Mids[11] - 365.0;
            i = 11;
        }
        double b = Mids[(i + 1) % 12] + (i == 11 && doyF >= Mids[0] ? 365.0 : 0.0);
        double t = (doyF - a) / (b - a);
        int j = (i + 1) % 12;
        var o = new double[NS];
        for (int s = 0; s < NS; s++)
            o[s] = _month[i][s] * (1 - t) + _month[j][s] * t;
        return o;
    }

    private static double HourBias(int state, double hour, double warm)
    {
        if (state == 3)
            return hour >= 3 && hour < 10 ? 1.8 : 0.6;
        if (state is 4 or 6)
            return hour >= 12 && hour < 19 ? 1.0 + 0.9 * warm : 1.0 - 0.4 * warm;
        if (state == 0)
            return hour >= 20 || hour < 6 ? 1.2 : 1.0;
        return 1.0;
    }

    private static int Pick(double[] w, double u)
    {
        double acc = 0;
        for (int i = 0; i < w.Length; i++)
        {
            acc += w[i];
            if (u < acc)
                return i;
        }
        return w.Length - 1;
    }

    /// <summary>The rainy states (showery, front, stormy, gale).</summary>
    private static bool Wet(int s) => s is 4 or 5 or 6 or 7;

    private static int Step(int prev, double[] pi, double hour, double warm, double uStay, double uProp, double uAcc, int dry, int run)
    {
        // a spell wears out: past its second step, the weather holds a little less each step (clear and fair the slowest)
        double stay = _stay[prev] * Math.Pow(prev is 0 or 1 ? _fadeGood : _fade, Math.Max(0, run - _fadeAfter));
        if (uStay < stay)
            return prev;
        double[] q = _next[prev];
        double qs = 0;
        foreach (double v in q)
            qs += v;
        var qn = new double[NS];
        for (int i = 0; i < NS; i++)
            qn[i] = q[i] / qs;
        int j = Pick(qn, uProp);
        var tg = new double[NS];
        double tot = 0;
        for (int s = 0; s < NS; s++)
        {
            tg[s] = pi[s] * HourBias(s, hour, warm) * (1 - _stay[s]);
            tot += tg[s];
        }
        if (tot <= 0)
            tot = 1;
        for (int s = 0; s < NS; s++)
            tg[s] /= tot;
        double qjs = 0;
        foreach (double v in _next[j])
            qjs += v;
        double back = _next[j][prev] / qjs;
        double fwd = q[j] / qs;
        double acc = tg[j] * back / Math.Max(tg[prev] * fwd, 1e-12);
        if (Wet(j) && !Wet(prev))          // (owner 2026-11-30: rain comes back slowly after a dry spell)
        {
            acc *= Math.Min(1.0, _dryFloor + (1.0 - _dryFloor) * dry / _drySteps);
            if (dry > _thirstAfter)        // (owner 2026-12-03: ... and after a long one it is owed: rain grows likelier)
                acc *= Math.Min(_thirstMax, 1.0 + _thirstGain * (dry - _thirstAfter));
        }
        return uAcc < acc ? j : prev;
    }

    private static readonly double[] Aftermath = [0, 0.2, 0.1, 0.25, 0.3, 0.1, 0, 0.05];

    private static (long K0, int[] States) Run(int reg, long kTo)
    {
        long k0 = ((long)Math.Floor((double)kTo / _block) - _back) * _block;
        WorldCalendar.Date d = Cal(k0 * _stepS);
        double[] pi0 = MonthPi(d.Doy + d.Hour / 24.0);
        for (int i = 0; i < NS; i++)
            pi0[i] /= 100.0;
        int s = Pick(pi0, U01(reg, k0, 11));
        double pressure = _sevStart;
        int severeLeft = 0, wetRun = 0, dry = 99, run = 0, last = -1;
        var states = new int[kTo - k0 + 1];
        for (long k = k0; k <= kTo; k++)
        {
            d = Cal(k * _stepS);
            double doyF = d.Doy + d.Hour / 24.0;
            double[] pi = MonthPi(doyF);
            for (int i = 0; i < NS; i++)
                pi[i] /= 100.0;
            double warm = Math.Max(0.0, Math.Cos(2 * Math.PI * (doyF - 200.0) / 365.0));
            if ((d.DayNo >= WorldCalendar.FirstDay - 7 && d.DayNo <= WorldCalendar.FirstDay) || (d.DayNo == WorldCalendar.FirstDay + 1 && d.Hour < 3))
            {
                s = 0;                      // (owner 2026-11-30: a new world's first day is clear - and the days before it, which the far east of a realm still sees)
                severeLeft = 0;
                wetRun = 0;
                dry = 0;
            }
            else if (severeLeft > 0)
            {
                severeLeft--;
                s = severeLeft > 0 ? 8 : Pick(Aftermath, U01(reg, k, 12));
            }
            else if (s == 9)
                s = Pick(_clearing, U01(reg, k, 26));          // after the drizzle at a rain's end: it clears
            else if (Wet(s) && wetRun >= _taperAfter && U01(reg, k, 25) < _taperChance)
                s = 9;                                         // a long rain tapers off to drizzle (owner 2026-11-30: "it rains too much")
            else
            {
                s = Step(s, pi, d.Hour, warm, U01(reg, k, 13), U01(reg, k, 17), U01(reg, k, 18), dry, run);
                if (((k % _sevCycle) + _sevCycle) % _sevCycle == 0)
                {
                    if (U01(reg, k, 14) < pressure * _sevMonth[d.Month])
                    {
                        s = 8;
                        severeLeft = 1 + (U01(reg, k, 15) < 0.4 ? 1 : 0);
                        pressure = _sevStart;
                    }
                    else
                        pressure += _sevGrow0 + (_sevGrow1 - _sevGrow0) * U01(reg, k, 16);
                }
            }
            if (Wet(s))
            {
                wetRun++;
                dry = 0;
            }
            else
            {
                wetRun = 0;
                dry = s is 8 or 9 ? 0 : dry + 1;
            }
            run = s == last ? run + 1 : 1;     // (how many steps this kind has held)
            last = s;
            states[k - k0] = s;
        }
        return (k0, states);
    }

    /// <summary>The calendar at a time of the world's clock.</summary>
    private static WorldCalendar.Date Cal(double unix) => WorldCalendar.DateOf(unix);

    private static readonly Dictionary<(int, long), (long K0, int[] States)> Cache = new();

    public static int ChainAt(int reg, long k)
    {
        Load();
        long blk = (long)Math.Floor((double)k / _block);
        lock (Cache)
        {
            if (!Cache.TryGetValue((reg, blk), out var r))
            {
                if (Cache.Count > 64)
                    Cache.Clear();
                r = Run(reg, (blk + 1) * _block - 1);
                Cache[(reg, blk)] = r;
            }
            return r.States[k - r.K0];
        }
    }

    /// <summary>How warm the realm is at step k, 0..1 (owner 2026-11-30: snow or rain by the temperature, not by chance
    /// each step): a day-to-day swing eased across the days, and each day's warm afternoon and cold small hours. It snows
    /// where this is below the climate's share for the month.</summary>
    public static double Warmth(int reg, long k)
    {
        WorldCalendar.Date d = Cal(k * _stepS);
        double t = d.Hour / 24.0;
        t = t * t * (3 - 2 * t);
        double n0 = U01(reg, d.DayNo, 24) * 2 - 1, n1 = U01(reg, d.DayNo + 1, 24) * 2 - 1;
        return 0.5 + 0.30 * (n0 + (n1 - n0) * t) + 0.15 * Math.Cos(2 * Math.PI * (d.Hour - 15.0) / 24.0);
    }

    public static Kind LocalKind(int zoneId, long k)
    {
        Load();
        int reg = WeatherRegion(zoneId);
        int s = ChainAt(reg, k);
        string name = ClimateName(zoneId);
        string b = name.Replace("_north", "");
        WorldCalendar.Date d = Cal(k * _stepS);
        double share = ClimateOf(zoneId).Snow.Length == 12 ? ClimateOf(zoneId).Snow[d.Month] : 0;
        bool snowy = Warmth(reg, k) < share;
        bool wet = b is "bog" or "dark" or "moor";
        double hour = d.Hour;
        if (b == "volcanic")
            return (Kind)new[] { 0, 1, 2, 3, 1, 2, 7, 2, 7, 1 }[s];
        switch (s)
        {
            case 9: return snowy ? Kind.Flurries : Kind.Drizzle;
            case 0: return wet && hour >= 4 && hour < 9 ? Kind.Mist : Kind.Clear;
            case 1: return b == "dark" ? Kind.Mist : Kind.Fair;
            case 2: return wet && U01(reg, k, 22) < 0.5 ? Kind.Mist : Kind.Overcast;
            case 3: return Kind.Mist;
            case 4: return snowy ? Kind.Flurries : b == "dark" ? Kind.Drizzle : Kind.Showers;
            case 5:
                if (snowy)
                    return Kind.Snow;
                if (wet)
                    return Kind.Drizzle;
                return b == "coast" || U01(reg, k, 23) >= 0.35 ? Kind.Rain : Kind.Drizzle;
            case 6: return snowy ? Kind.Snow : b == "bog" ? Kind.Rain : Kind.Thunder;
            case 7:
                if (snowy)
                    return b is "highland" or "snow" ? Kind.Blizzard : Kind.Snow;
                return b is "forest" or "dark" ? Kind.Rain : Kind.Gale;
        }
        if (snowy && (b is "highland" or "snow" || share >= 0.5))
            return Kind.Blizzard;
        return d.Month >= 4 && d.Month <= 8 ? Kind.SevereStorm : Kind.StormGale;
    }

    public static bool IsSevere(int zoneId, long k) => ChainAt(WeatherRegion(zoneId), k) == 8;

    public static Season SeasonOf(int month) => (Season)new[] { 3, 3, 0, 0, 0, 1, 1, 1, 2, 2, 2, 3 }[Math.Clamp(month, 0, 11)];

    public readonly record struct Cell(double X, double Y, double Radius, double Strength, bool Thunder);

    /// <summary>The storm cells alive at this time within reach (game units) of (x, y).</summary>
    public static List<Cell> CellsNear(int zoneId, double x, double y, double unix, double reach)
    {
        Load();
        int reg = WeatherRegion(zoneId);
        var o = new List<Cell>();
        long nHi = (long)Math.Floor(unix / _cellSub);
        long nLo = (long)Math.Floor((unix - _cellLife) / _cellSub);
        double drift = _cellSpeed * _cellLife;
        long gx0 = (long)Math.Floor((x - reach - drift) / _cellGrid), gx1 = (long)Math.Floor((x + reach) / _cellGrid);
        long gy0 = (long)Math.Floor((y - reach - drift * 0.6) / _cellGrid), gy1 = (long)Math.Floor((y + reach + drift * 0.6) / _cellGrid);
        for (long n = nLo; n <= nHi; n++)
        {
            double born = n * _cellSub;
            double age = unix - born;
            if (age < 0 || age > _cellLife)
                continue;
            WorldCalendar.Date d = Cal(born);
            double mf = _cellMonths[d.Month];
            if (mf <= 0 || !(d.Hour >= 11 && d.Hour < 20))
                continue;
            for (long gx = gx0; gx <= gx1; gx++)
            for (long gy = gy0; gy <= gy1; gy++)
            {
                long key = ((gx * 73856093) ^ (gy * 19349663)) & 0xFFFFFFFF;
                if (U01(reg + 40, key, n) >= _cellChance * mf)
                    continue;
                double bx = (gx + U01(reg + 41, key, n)) * _cellGrid;
                double by = (gy + U01(reg + 42, key, n)) * _cellGrid;
                long kb = (long)Math.Floor((born - bx / WorldCalendar.FrontUnitsS) / _stepS);
                int cs = ChainAt(reg, kb);
                if (cs is not (0 or 1 or 4))
                    continue;
                double ang = (U01(reg + 43, key, n) - 0.5) * 1.0;
                double cx = bx + Math.Cos(ang) * _cellSpeed * age;
                double cy = by + Math.Sin(ang) * _cellSpeed * age;
                double r = _cellR0 + (_cellR1 - _cellR0) * U01(reg + 44, key, n);
                double strength = Math.Pow(Math.Sin(Math.PI * age / _cellLife), 0.7);
                bool thunder = U01(reg + 45, key, n) < 0.55;
                if ((cx - x) * (cx - x) + (cy - y) * (cy - y) <= (reach + r) * (reach + r))
                    o.Add(new Cell(cx, cy, r, strength, thunder));
            }
        }
        return o;
    }

    /// <summary>The weather at a place (region X, Y in game units) and real time (unix seconds).</summary>
    public static Weather At(int zoneId, double x, double y, double unix)
    {
        Load();
        double ft = unix - x / WorldCalendar.FrontUnitsS;
        long k = (long)Math.Floor(ft / _stepS);
        double cell = 0;
        bool thunder = false;
        foreach (Cell c in CellsNear(zoneId, x, y, unix, 0))
        {
            double dd = Math.Sqrt((c.X - x) * (c.X - x) + (c.Y - y) * (c.Y - y));
            double infl = Math.Clamp((c.Radius - dd) / (c.Radius * 0.6), 0, 1) * c.Strength;
            if (infl > cell)
            {
                cell = infl;
                thunder = c.Thunder;
            }
        }
        return new Weather(LocalKind(zoneId, k), LocalKind(zoneId, k + 1), LocalKind(zoneId, k - 1), ft / _stepS - k,
            SeasonOf(Cal(unix).Month), IsSevere(zoneId, k), cell, thunder);
    }

    /// <summary>The weather where something stands now (null indoors - a dungeon has none).</summary>
    public static Weather? Here(GameObject o)
    {
        if (o?.CurrentZone == null || o.CurrentZone.IsDungeon)
            return null;
        Weather w = At(o.CurrentZone.ID, o.X, o.Y, WorldCalendar.UnixNow);
        return w.F > 0.9 ? w with { Kind = w.Next } : w;   // (the front's last stretch: the next has arrived)
    }

    public static bool IsWet(Kind k) => k is Kind.Drizzle or Kind.Showers or Kind.Rain or Kind.Thunder or Kind.Gale or Kind.SevereStorm or Kind.StormGale;
    public static bool IsSnowy(Kind k) => k is Kind.Flurries or Kind.Snow or Kind.Blizzard;
}
