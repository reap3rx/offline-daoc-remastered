using System;
using System.Collections.Generic;
using System.IO;
using System.Text.Json;

namespace DOL.GS;

/// <summary>
/// The world's weather, version 4 (owner 2026-12-18): the server's half of the client's weather_model.gd - the same table
/// (weather-climates.json beside the server), the same arithmetic, checked against the same reference
/// (claude-work/wx4/model.py) - so a bot standing in the rain sees the rain the player sees. Everything runs on the GAME
/// clock: each realm's weather is a run of weather systems (a high, a warm front, its warm sector, the cold front, the
/// showery air behind it, a grey spell, a deep low, a thundery spell, a cold snap), lasting hours to days, following one
/// another at the realm's season's odds and drifting across the land from the west; the hour of the day on top (fog on
/// still clear nights, afternoon showers); a real temperature (month, the system's air, hour, cloud, place, height); rain
/// or snow by it; snow lying and melting. Zones' climates blend near their edges. The weather has small effects in play
/// (WeatherEffects) and the bots talk about it (AutonomousWorldTalk).
/// </summary>
public static class WeatherModel
{
    public enum Kind { Clear, Fair, Overcast, Mist, Drizzle, Showers, Rain, Thunder, Flurries, Snow, Blizzard, Gale, SevereStorm, StormGale }
    public enum Season { Spring, Summer, Autumn, Winter }

    /// <summary>The weather at a place. Kind/Next/Prev name it (Next: six game hours on, Prev: the last different
    /// weather within a day); the rest are the continuous values the effects use (Temp in C, the others 0..1 except Wind
    /// ~0.3..4 and SnowDepth, the snow lying).</summary>
    public readonly record struct Weather(Kind Kind, Kind Next, Kind Prev, double F, Season Season, bool Severe, double Cell, bool CellThunder,
        double Temp, double Rain, double Snow, double Wind, double Fog, double Cover, double Bolt, int Type, double SnowDepth, double Wet, bool Day);

    public sealed class Sample
    {
        public double Cover, Rain, Snow, Wind, Mist, Fog, Valley, Sea, Deck, Base, Cap, Bolt, Temp, Cell, Thunder, Severe, Storm, Conv;
        public int Type;
        public double Inten, Hour, Rise, Set;
        public int Doy;
        public Kind Kind;
    }

    public const string FileName = "weather-climates.json";
    private const int NT = 10;
    private const double FirstH = 80 * 24.0;
    public static readonly string[] Types = ["high", "fair", "warm front", "warm sector", "cold front", "showery", "grey", "deep low", "thundery", "cold snap"];

    // the profile of each system through its life: keys at phase 0, .25, .5, .75, 1 (model.py PROF)
    // order: cover, rain, conv, fog, wind, t, base, bolt
    private static readonly double[][][] Prof =
    [
        [[.22, .12, .08, .10, .18], F5(0), F5(.15), F5(0), [.7, .5, .4, .5, .6], [.5, 1, 1.2, 1, .5], F5(1), F5(0)],
        [[.35, .4, .42, .4, .45], F5(0), F5(.35), F5(0), [1, 1, 1, 1, 1.05], F5(0), F5(.9), F5(0)],
        [[.4, .68, .9, 1, 1], [0, 0, .25, .55, .6], F5(0), [0, 0, .15, .35, .45], [.9, 1.1, 1.3, 1.4, 1.3], [0, 0, .5, 1, 1.5], [1, .8, .5, .3, .25], F5(0)],
        [[.95, .9, .85, .88, .95], [.14, .08, .05, .08, .14], F5(.1), [.6, .5, .45, .5, .6], F5(1.1), F5(2.5), F5(.2), F5(0)],
        [[.95, 1, 1, .8, .45], [.35, .8, .9, .4, .05], [.2, .3, .3, .4, .5], [.1, .1, .1, .05, 0], [1.3, 1.6, 1.9, 1.5, 1.3], [2, 1, 0, -1.5, -2.5], F5(.4), [0, .3, .4, .1, 0]],
        [F5(.5), F5(0), [.7, .75, .7, .6, .5], F5(0), [1.6, 1.5, 1.3, 1.1, 1.0], F5(-2.5), F5(.6), F5(0)],
        [F5(.95), F5(.035), F5(0), [.45, .55, .55, .55, .45], F5(.4), F5(0), F5(.35), F5(0)],
        [F5(1), [.6, .9, .95, .8, .6], F5(.2), F5(.1), [2, 3, 3.6, 3.2, 2.4], F5(0), F5(.3), [0, .15, .25, .15, 0]],
        [[.3, .35, .45, .6, .75], F5(0), [.6, .75, .9, 1, .9], [.2, .1, .1, .1, .15], F5(.6), F5(4), F5(.8), F5(0)],
        [F5(.15), F5(0), F5(.15), F5(.05), [1.2, .8, .5, .5, .6], F5(-7), F5(1), F5(0)],
    ];
    private const int PCover = 0, PRain = 1, PConv = 2, PFog = 3, PWind = 4, PT = 5, PBase = 6, PBolt = 7, NP = 8;

    private static double[] F5(double v) => [v, v, v, v, v];

    private sealed class Realm
    {
        public double Lat;
        public double[][] W;
        public double[] T, Dr;
    }

    private sealed class Climate
    {
        public double T, Mar, Wet = 1, Fog = 1, Wind = 1, Conv = 1, Snowless;
    }

    private readonly record struct Rect(double X, double Y, double W, double H, int Reg);

    private readonly record struct Seg(double Start, int Type, long Seed);

    public readonly record struct Sys(int Type, double Start, double End, int Prev, int Next, long Seed, double Phase, double PrevStart);

    private static readonly object Sync = new();
    private static bool _loaded;
    private static double _slotH = 4, _force = 0.06, _speed = 18, _dx = 1, _dy, _lapse = 2.5, _refH = 60, _blendU = 16000, _groundBackH = 480;
    private static int _block = 72, _warm = 60;
    private static double[] _stay = new double[NT];
    private static double[][] _next = new double[NT][];
    private static double[] _bias = [1, 1, 1, 1, 1, 1, 1, 1, 1, 1];
    private static double _cellGrid = 30000, _cellSub = 0.5, _cellLife = 2.5, _cellR0 = 12000, _cellR1 = 30000, _cellChance = 0.3;
    private static string _default = "temperate";
    private static readonly Dictionary<int, Realm> Realms = new();
    private static readonly Dictionary<string, Climate> Climates = new();
    private static readonly Dictionary<int, string> Zones = new();
    private static readonly Dictionary<int, Rect> ZoneR = new();
    private static readonly Dictionary<int, double[]> ZoneH = new();
    private static readonly Dictionary<(int, long), List<Seg>> Blocks = new();
    private static readonly Dictionary<int, List<(int Id, Rect R)>> Nb = new();
    private static readonly Dictionary<(int, int), double[]> GroundC = new();
    private static readonly double[] Mids = new double[12];
    private static readonly int[] MonthDays = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];

    private static double[] Arr(JsonElement e)
    {
        var l = new List<double>();
        foreach (JsonElement v in e.EnumerateArray())
            l.Add(v.GetDouble());
        return l.ToArray();
    }

    private static double Num(JsonElement o, string k, double d) => o.TryGetProperty(k, out JsonElement v) ? v.GetDouble() : d;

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
            for (int i = 0; i < NT; i++)
                _next[i] = [1, 1, 1, 1, 1, 1, 1, 1, 1, 1];
            WorldCalendar.Load();
            try
            {
                string path = Path.Combine(AppContext.BaseDirectory, FileName);
                if (!File.Exists(path))
                    path = Path.Combine(Environment.CurrentDirectory, FileName);
                if (File.Exists(path))
                    Parse(File.ReadAllText(path));
            }
            catch (Exception)
            {
                // (a broken table: the defaults - fair, mild weather everywhere is better than no server)
            }
            if (Realms.Count == 0)
                for (int r = 1; r <= 4; r++)
                    Realms[r] = new Realm { Lat = 53, W = Fill12(1), T = new double[12].Fill(10), Dr = new double[12].Fill(7) };
            if (!Climates.ContainsKey(_default))
                Climates[_default] = new Climate();
            _loaded = true;
        }
    }

    private static double[][] Fill12(double v)
    {
        var a = new double[12][];
        for (int i = 0; i < 12; i++)
            a[i] = new double[NT].Fill(v);
        return a;
    }

    private static double[] Fill(this double[] a, double v)
    {
        Array.Fill(a, v);
        return a;
    }

    /// <summary>Reads the table (tests call it with their own).</summary>
    public static void Parse(string json)
    {
        using JsonDocument doc = JsonDocument.Parse(json);
        JsonElement w = doc.RootElement.GetProperty("wx");
        _slotH = w.GetProperty("slot_h").GetDouble();
        _block = w.GetProperty("block_slots").GetInt32();
        _warm = w.GetProperty("warm_slots").GetInt32();
        _force = w.GetProperty("force").GetDouble();
        _stay = Arr(w.GetProperty("stay"));
        int i = 0;
        foreach (JsonElement r in w.GetProperty("next").EnumerateArray())
            _next[i++] = Arr(r);
        if (w.TryGetProperty("bias", out JsonElement b))
            _bias = Arr(b);
        JsonElement dr = w.GetProperty("drift");
        _speed = dr.GetProperty("speed").GetDouble();
        double a = dr.GetProperty("angle").GetDouble() * Math.PI / 180.0;
        _dx = Math.Cos(a);
        _dy = -Math.Sin(a);
        Realms.Clear();
        foreach (JsonProperty p in w.GetProperty("realms").EnumerateObject())
        {
            var rl = new Realm { Lat = p.Value.GetProperty("lat").GetDouble(), T = Arr(p.Value.GetProperty("t")), Dr = Arr(p.Value.GetProperty("dr")) };
            var rows = new List<double[]>();
            foreach (JsonElement r in p.Value.GetProperty("w").EnumerateArray())
                rows.Add(Arr(r));
            rl.W = rows.ToArray();
            Realms[int.Parse(p.Name)] = rl;
        }
        Climates.Clear();
        foreach (JsonProperty p in w.GetProperty("climates").EnumerateObject())
        {
            JsonElement c = p.Value;
            Climates[p.Name] = new Climate
            {
                T = Num(c, "t", 0), Mar = Num(c, "mar", 0), Wet = Num(c, "wet", 1), Fog = Num(c, "fog", 1), Wind = Num(c, "wind", 1),
                Conv = Num(c, "conv", 1), Snowless = Num(c, "snowless", 0)
            };
        }
        _default = w.GetProperty("default").GetString();
        Zones.Clear();
        foreach (JsonProperty p in w.GetProperty("zones").EnumerateObject())
            Zones[int.Parse(p.Name)] = p.Value.GetString();
        ZoneR.Clear();
        if (w.TryGetProperty("zone_r", out JsonElement zr))
            foreach (JsonProperty p in zr.EnumerateObject())
            {
                double[] v = Arr(p.Value);
                ZoneR[int.Parse(p.Name)] = new Rect(v[0], v[1], v[2], v[3], (int)v[4]);
            }
        ZoneH.Clear();
        if (w.TryGetProperty("zone_h", out JsonElement zh))
            foreach (JsonProperty p in zh.EnumerateObject())
                ZoneH[int.Parse(p.Name)] = Arr(p.Value);
        JsonElement ce = w.GetProperty("cells");
        _cellGrid = ce.GetProperty("grid").GetDouble();
        _cellSub = ce.GetProperty("sub_h").GetDouble();
        _cellLife = ce.GetProperty("life_h").GetDouble();
        double[] rr = Arr(ce.GetProperty("radius"));
        _cellR0 = rr[0];
        _cellR1 = rr[1];
        _cellChance = ce.GetProperty("chance").GetDouble();
        _lapse = w.GetProperty("lapse").GetDouble();
        _refH = w.GetProperty("ref_h").GetDouble();
        _blendU = w.GetProperty("blend_u").GetDouble();
        _groundBackH = Num(w, "ground_back_h", 480);
        lock (Blocks)
            Blocks.Clear();
        lock (Nb)
            Nb.Clear();
        lock (GroundC)
            GroundC.Clear();
        _loaded = true;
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

    private static double Clamp(double x, double a, double b) => x < a ? a : x > b ? b : x;
    private static double Lerp(double a, double b, double t) => a + (b - a) * t;

    private static double Smooth(double e0, double e1, double x)
    {
        double t = Clamp((x - e0) / (e1 - e0), 0, 1);
        return t * t * (3 - 2 * t);
    }

    public static int WeatherRegion(int zoneId) => zoneId < 100 ? 1 : zoneId < 180 ? 2 : zoneId < 250 ? 3 : 4;

    public static string ClimateName(int zoneId)
    {
        Load();
        return Zones.TryGetValue(zoneId, out string n) ? n : _default;
    }

    public static double GameS(double unix) => WorldCalendar.GameS(unix);

    private static long DoyOfH(double hours)
    {
        long day = (long)Math.Floor(hours / 24.0);
        return day - (long)Math.Floor(day / 365.0) * 365;
    }

    private static (int I, int J, double T) MonthIJ(double doyF)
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
        int j = (i + 1) % 12;
        double b = Mids[j] + (i == 11 && doyF >= Mids[0] ? 365.0 : 0.0);
        return (i, j, (doyF - a) / (b - a));
    }

    private static double MonthVal(double doyF, double[] arr)
    {
        (int i, int j, double t) = MonthIJ(doyF);
        return arr[i] * (1 - t) + arr[j] * t;
    }

    private static double[] MonthRow(double doyF, double[][] arr)
    {
        (int i, int j, double t) = MonthIJ(doyF);
        var o = new double[arr[i].Length];
        for (int k = 0; k < o.Length; k++)
            o[k] = arr[i][k] * (1 - t) + arr[j][k] * t;
        return o;
    }

    private static Realm RealmOf(int reg) => Realms.TryGetValue(reg, out Realm r) ? r : Realms[1];

    // ------------------------------------------------------------ the systems

    private static int Pick(double[] w, double u)
    {
        double tot = 0;
        foreach (double v in w)
            tot += v;
        double acc = 0;
        for (int i = 0; i < w.Length; i++)
        {
            acc += w[i] / tot;
            if (u < acc)
                return i;
        }
        return w.Length - 1;
    }

    private static double[] ClimW(int reg, double hours) =>
        MonthRow(DoyOfH(hours) + (hours - Math.Floor(hours / 24.0) * 24.0) / 24.0, RealmOf(reg).W);

    private static List<Seg> BlockOf(int reg, long b)
    {
        lock (Blocks)
        {
            if (Blocks.TryGetValue((reg, b), out List<Seg> got))
                return got;
            double sh = _slotH;
            long j0 = b * _block - _warm, j1 = (b + 1) * _block;
            int t = Pick(ClimW(reg, j0 * sh), U01(reg, j0, 32));
            if (j0 * sh < FirstH)
                t = 0;   // (a new world's first day is fine, owner 2026-12-02: model.py FIRST_H)
            var segs = new List<Seg> { new(j0 * sh, t, j0) };
            for (long j = j0; j < j1; j++)
            {
                double at = (j + 0.15 + 0.7 * U01(reg, j, 31)) * sh;
                double[] cw = ClimW(reg, at);
                int nw = -1;
                for (int k = 0; k < NT; k++)
                    cw[k] = cw[k] * _bias[k] * (1.0 - _stay[k]);
                if (U01(reg, j, 33) < _force)
                    nw = Pick(cw, U01(reg, j, 34));
                else if (U01(reg, j, 35) >= _stay[t])
                {
                    var ws = new double[NT];
                    for (int k = 0; k < NT; k++)
                        ws[k] = _next[t][k] * cw[k];
                    nw = Pick(ws, U01(reg, j, 34));
                }
                if (at < FirstH)
                    nw = -1;
                if (nw >= 0 && nw != t)
                {
                    t = nw;
                    segs.Add(new Seg(at, t, j));
                }
            }
            double start = b * _block * sh;
            var outl = new List<Seg>();
            for (int i = 0; i < segs.Count; i++)
            {
                double end = i + 1 < segs.Count ? segs[i + 1].Start : 1e18;
                if (end > start)
                    outl.Add(segs[i]);
            }
            if (Blocks.Count > 64)
                Blocks.Clear();
            Blocks[(reg, b)] = outl;
            return outl;
        }
    }

    /// <summary>The system over system-hour h.</summary>
    public static Sys SystemAt(int reg, double h)
    {
        Load();
        double bh = _block * _slotH;
        long b = (long)Math.Floor(h / bh);
        List<Seg> segs = BlockOf(reg, b);
        int i = 0;
        for (int k = 0; k < segs.Count; k++)
            if (segs[k].Start <= h)
                i = k;
        Seg s = segs[i];
        Seg? nx = null;
        if (i + 1 < segs.Count)
            nx = segs[i + 1];
        else
        {
            List<Seg> nb = BlockOf(reg, b + 1);
            foreach (Seg q in nb)
                if (q.Start > h && q.Type != s.Type)
                {
                    nx = q;
                    break;
                }
            nx ??= new Seg(s.Start + 48.0, s.Type, s.Seed + 1);
        }
        Seg? pv = null;
        if (i > 0)
            pv = segs[i - 1];
        else
        {
            List<Seg> pb = BlockOf(reg, b - 1);
            foreach (Seg q in pb)
                if (q.Start < s.Start && q.Type != s.Type)
                    pv = q;
            pv ??= new Seg(s.Start - 24.0, s.Type, s.Seed - 1);
        }
        double dur = Math.Max(nx.Value.Start - s.Start, 0.5);
        return new Sys(s.Type, s.Start, nx.Value.Start, pv.Value.Type, nx.Value.Type, s.Seed, Clamp((h - s.Start) / dur, 0, 1), pv.Value.Start);
    }

    private static double ProfV(int typ, double phase, int key)
    {
        double[] k = Prof[typ][key];
        double x = phase * 4.0;
        int i = Math.Min((int)Math.Floor(x), 3);
        return Lerp(k[i], k[i + 1], x - i);
    }

    private sealed class Air
    {
        public double[] V = new double[NP];
        public double Severe, Inten;
        public int Type;
        public Sys S;
    }

    private static Air AirAt(int reg, double h)
    {
        Sys s = SystemAt(reg, h);
        var o = new Air { S = s, Type = s.Type, Inten = U01(reg, s.Seed, 36) };
        for (int k = 0; k < NP; k++)
            o.V[k] = ProfV(s.Type, s.Phase, k);
        const double e = 2.0;
        if (h - s.Start < e)
        {
            double w = 0.5 - 0.5 * (h - s.Start) / e;
            for (int k = 0; k < NP; k++)
                o.V[k] = Lerp(o.V[k], ProfV(s.Prev, 1.0, k), w);
        }
        if (s.End - h < e)
        {
            double w = 0.5 - 0.5 * (s.End - h) / e;
            for (int k = 0; k < NP; k++)
                o.V[k] = Lerp(o.V[k], ProfV(s.Next, 0.0, k), w);
        }
        int typ = s.Type;
        double inten = o.Inten;
        if (typ == 0)
        {
            double doyF = DoyOfH(h) + (h - Math.Floor(h / 24.0) * 24.0) / 24.0;
            double coldK = Clamp((10.0 - MonthVal(doyF, RealmOf(reg).T)) / 8.0, 0, 1);
            o.V[PCover] += 0.45 * coldK * (0.4 + 0.6 * U01(reg, s.Seed, 38));
        }
        if (typ is 2 or 3 or 4 or 7)
            o.V[PRain] *= 0.7 + 0.6 * inten;
        if (typ is 4 or 7 or 5)
            o.V[PWind] *= 0.8 + 0.5 * inten;
        if (typ is 5 or 8)
            o.V[PConv] *= 0.75 + 0.5 * inten;
        if (typ is 3 or 6 or 2)
            o.V[PFog] *= 0.6 + 0.8 * inten;
        if (typ == 4)
            o.V[PBolt] *= Smooth(0.45, 0.85, inten);
        o.Severe = (typ == 7 && inten > 0.82) || (typ == 8 && inten > 0.86) ? 1.0 : 0.0;
        return o;
    }

    // ------------------------------------------------------------ noise, places

    private static double VNoise(int reg, double x, double y, double scale, int salt)
    {
        double gx = x / scale, gy = y / scale;
        long ix = (long)Math.Floor(gx), iy = (long)Math.Floor(gy);
        double fx = gx - ix, fy = gy - iy;
        fx = fx * fx * (3 - 2 * fx);
        fy = fy * fy * (3 - 2 * fy);
        double a = U01(reg + salt, ix * 73856093, iy * 19349663);
        double b = U01(reg + salt, (ix + 1) * 73856093, iy * 19349663);
        double c = U01(reg + salt, ix * 73856093, (iy + 1) * 19349663);
        double d = U01(reg + salt, (ix + 1) * 73856093, (iy + 1) * 19349663);
        return Lerp(Lerp(a, b, fx), Lerp(c, d, fx), fy);
    }

    private static List<(int Id, Rect R)> Neighbours(int zid)
    {
        lock (Nb)
        {
            if (Nb.TryGetValue(zid, out var c))
                return c;
            var o = new List<(int, Rect)>();
            if (ZoneR.TryGetValue(zid, out Rect r))
            {
                double bu = _blendU;
                foreach ((int k, Rect z) in ZoneR)
                {
                    if (k == zid || z.Reg != r.Reg)
                        continue;
                    if (z.X - bu < r.X + r.W && z.X + z.W + bu > r.X && z.Y - bu < r.Y + r.H && z.Y + z.H + bu > r.Y)
                        o.Add((k, z));
                }
                // (model.py walks the table in its file order; sort the same way for the same blend)
                o.Sort((p, q) => p.Item1.CompareTo(q.Item1));
            }
            Nb[zid] = o;
            return o;
        }
    }

    private static List<(string Name, double W)> ClimateMix(int zid, double x, double y)
    {
        var names = new List<string> { ClimateName(zid) };
        var ws = new List<double> { 1.0 };
        double bu = _blendU;
        foreach ((int id, Rect nb) in Neighbours(zid))
        {
            double ddx = Math.Max(Math.Max(nb.X - x, 0.0), x - (nb.X + nb.W));
            double ddy = Math.Max(Math.Max(nb.Y - y, 0.0), y - (nb.Y + nb.H));
            double dist = Math.Sqrt(ddx * ddx + ddy * ddy);
            if (dist < bu)
            {
                double w = 1.0 - Smooth(0.0, bu, dist);
                string n = ClimateName(id);
                int i = names.IndexOf(n);
                if (i < 0)
                {
                    names.Add(n);
                    ws.Add(w);
                }
                else if (i > 0 && w > ws[i])
                    ws[i] = w;
            }
        }
        double tot = 0;
        foreach (double v in ws)
            tot += v;
        var o = new List<(string, double)>();
        for (int i = 0; i < names.Count; i++)
            o.Add((names[i], ws[i] / tot));
        return o;
    }

    private static Climate Clim(List<(string Name, double W)> mix)
    {
        var o = new Climate { T = 0, Mar = 0, Wet = 0, Fog = 0, Wind = 0, Conv = 0, Snowless = 0 };
        foreach ((string n, double w) in mix)
        {
            Climate c = Climates.TryGetValue(n, out Climate cc) ? cc : Climates[_default];
            o.T += c.T * w;
            o.Mar += c.Mar * w;
            o.Wet += c.Wet * w;
            o.Fog += c.Fog * w;
            o.Wind += c.Wind * w;
            o.Conv += c.Conv * w;
            o.Snowless += c.Snowless * w;
        }
        return o;
    }

    private static (double Rise, double Set) SunHours(int reg, double doyF)
    {
        double phi = RealmOf(reg).Lat * Math.PI / 180.0;
        double dec = Math.Asin(Math.Sin(0.40910517666747087) * Math.Sin(2 * Math.PI * (doyF - 79.0) / 365.0));
        double c = (Math.Sin(-0.833 * Math.PI / 180.0) - Math.Sin(phi) * Math.Sin(dec)) / (Math.Cos(phi) * Math.Cos(dec));
        double h0 = Math.Acos(Clamp(c, -1, 1)) * 180.0 / Math.PI / 15.0;
        return (12.0 - h0, 12.0 + h0);
    }

    private static double LocalH(double gs, double x, double y) => (gs - (x * _dx + y * _dy) / _speed) / 3600.0;

    private static double ConvNow(Air a, double hour, double rise, double set, double warm)
    {
        double day = Smooth(rise + 2.0, rise + 6.0, hour) * (1.0 - Smooth(set - 2.5, set + 1.0, hour));
        double heat = 0.35 + 0.65 * day * (0.45 + 0.55 * warm);
        if (a.Type == 8)
            heat = 0.15 + 0.85 * day;
        return a.V[PConv] * heat;
    }

    public readonly record struct Cell(double X, double Y, double Radius, double Strength, bool Thunder);

    private static List<Cell> CellsAt(int reg, double x, double y, double gs, double reach, Climate cl, double rise, double set, double warm)
    {
        double g = _cellGrid, sub = _cellSub * 3600.0, life = _cellLife * 3600.0, v = _speed;
        var o = new List<Cell>();
        if (gs / 3600.0 < FirstH)
            return o;   // (a new world's first day: no showers either)
        long nHi = (long)Math.Floor(gs / sub), nLo = (long)Math.Floor((gs - life) / sub);
        double drift = v * life;
        long gx0 = (long)Math.Floor((x - reach - drift - g) / g), gx1 = (long)Math.Floor((x + reach + g) / g);
        long gy0 = (long)Math.Floor((y - reach - drift * 0.6 - g) / g), gy1 = (long)Math.Floor((y + reach + drift * 0.6 + g) / g);
        double baseAng = Math.Atan2(_dy, _dx);
        for (long n = nLo; n <= nHi; n++)
        {
            double born = n * sub, age = gs - born;
            if (age < 0.0 || age > life)
                continue;
            for (long gx = gx0; gx <= gx1; gx++)
                for (long gy = gy0; gy <= gy1; gy++)
                {
                    long key = ((gx * 73856093) ^ (gy * 19349663)) & 0xFFFFFFFF;
                    double u = U01(reg + 40, key, n);
                    if (u >= _cellChance)
                        continue;
                    double bx = (gx + U01(reg + 41, key, n)) * g, by = (gy + U01(reg + 42, key, n)) * g;
                    Air b = AirAt(reg, LocalH(born, bx, by));
                    double hb = born / 3600.0;
                    hb -= Math.Floor(hb / 24.0) * 24.0;
                    double cv = Clamp(ConvNow(b, hb, rise, set, warm) * cl.Conv, 0, 1);
                    if (u >= _cellChance * cv)
                        continue;
                    double ang = (U01(reg + 43, key, n) - 0.5) * 0.9 + baseAng;
                    double cx = bx + Math.Cos(ang) * v * age, cy = by + Math.Sin(ang) * v * age;
                    double r = _cellR0 + (_cellR1 - _cellR0) * U01(reg + 44, key, n);
                    double strength = Math.Pow(Math.Sin(Math.PI * age / life), 0.7) * (0.55 + 0.45 * cv);
                    bool thunder = U01(reg + 45, key, n) < (cv - 0.45) * 1.3;
                    if ((cx - x) * (cx - x) + (cy - y) * (cy - y) <= (reach + r) * (reach + r))
                        o.Add(new Cell(cx, cy, r, strength, thunder));
                }
        }
        return o;
    }

    /// <summary>The shower and storm cells within reach of a place now.</summary>
    public static List<Cell> CellsNear(int zoneId, double x, double y, double unix, double reach)
    {
        Load();
        int reg = WeatherRegion(zoneId);
        double gs = GameS(unix), hours = gs / 3600.0, day = Math.Floor(hours / 24.0), hour = hours - day * 24.0;
        double doyF = DoyOfH(hours) + hour / 24.0;
        (double rise, double set) = SunHours(reg, doyF);
        double warm = Clamp((MonthVal(doyF, RealmOf(reg).T) - 4.0) / 12.0, 0, 1);
        return CellsAt(reg, x, y, gs, reach, Clim(ClimateMix(zoneId, x, y)), rise, set, warm);
    }

    // ------------------------------------------------------------ the weather at a place and a moment

    /// <summary>The weather at a place (x, y region game units, zM height in metres) at real time unix.</summary>
    public static Sample AtRaw(int zoneId, double x, double y, double zM, double unix, bool cells = true)
    {
        Load();
        return AtGs(zoneId, WeatherRegion(zoneId), x, y, zM, GameS(unix), cells, null);
    }

    public static Sample AtGs(int zoneId, int reg, double x, double y, double zM, double gs, bool cells, List<(string, double)> mix)
    {
        double hours = gs / 3600.0, day = Math.Floor(hours / 24.0), hour = hours - day * 24.0;
        long doy = (long)(day - Math.Floor(day / 365.0) * 365);
        double doyF = doy + hour / 24.0;
        double sh = LocalH(gs, x, y);
        Air a = AirAt(reg, sh);
        Realm rm = RealmOf(reg);
        Climate cl = Clim(mix ?? ClimateMix(zoneId, x, y));
        (double rise, double set) = SunHours(reg, doyF);
        double tMean = MonthVal(doyF, rm.T), tRange = MonthVal(doyF, rm.Dr);
        double warm = Clamp((tMean - 4.0) / 12.0, 0, 1);
        double cover = a.V[PCover];
        double conv = ConvNow(a, hour, rise, set, warm) * cl.Conv;
        cover = Clamp(cover + 0.35 * conv * (1.0 - cover), 0, 1);
        double rng = tRange * (1.0 - 0.6 * cover) * (1.0 - 0.45 * cl.Mar);
        double diurnal = 0.5 * rng * Math.Cos(2.0 * Math.PI * (hour - 15.0) / 24.0);
        double night = hour < rise || hour >= set ? 1.0 : 0.0;
        double tAir = a.V[PT];
        if (a.Type == 9)
            tAir *= 0.4 + 0.6 * (1.0 - warm);
        if (a.Type == 8)
            tAir *= 0.3 + 0.7 * warm;
        double temp = tMean + tAir + cl.T + diurnal - _lapse * (zM - _refH) / 100.0;
        temp -= night * (1.0 - cover) * Clamp(1.2 - a.V[PWind] * 0.6, 0, 1) * 2.5;
        double patch = VNoise(reg, x - _dx * _speed * gs * 1.0, y - _dy * _speed * gs, 26000.0, 7);
        double rain = a.V[PRain] * cl.Wet;
        if (a.Type is 3 or 6)
            rain *= Smooth(0.35, 0.75, patch) * 1.6;
        else
            rain *= 0.8 + 0.4 * patch;
        double cell = 0, thunder = 0;
        if (cells)
            foreach (Cell cc in CellsAt(reg, x, y, gs, 0.0, cl, rise, set, warm))
            {
                double dd = Math.Sqrt((cc.X - x) * (cc.X - x) + (cc.Y - y) * (cc.Y - y));
                double infl = Clamp((cc.Radius - dd) / (cc.Radius * 0.6), 0, 1) * cc.Strength;
                if (infl > cell)
                {
                    cell = infl;
                    thunder = cc.Thunder ? infl : 0.0;
                }
            }
        rain = Math.Max(rain, cell * (0.55 + 0.45 * conv));
        cover = Math.Max(cover, cell * 0.95);
        double bolt = Math.Max(a.V[PBolt] * warm * 1.4, thunder * (warm > 0.3 ? 1.0 : 0.3));
        double snowf = 1.0 - Smooth(0.0, 2.5, temp);
        snowf *= 1.0 - cl.Snowless;
        double snow = rain * snowf;
        rain *= 1.0 - snowf;
        double wind = a.V[PWind] * cl.Wind * (1.0 + Clamp((zM - _refH) / 400.0, -0.2, 0.6));
        double fog = a.V[PFog] * cl.Fog * (0.55 + 0.9 * VNoise(reg, x, y, 18000.0, 9));
        double dayk = Smooth(rise + 1.0, rise + 5.0, hour) * (1.0 - Smooth(set - 3.0, set, hour));
        fog *= 1.0 - 0.6 * dayk * (0.35 + 0.65 * warm) * (1.0 - 0.5 * cl.Mar);
        double moist = Clamp(0.35 + 0.4 * (1.0 - warm) + 0.5 * rain, 0, 1);
        double calm = Clamp(1.3 - a.V[PWind], 0, 1);
        double clear = Clamp(1.0 - a.V[PCover] * 1.2, 0, 1);
        double nightLen = 24.0 - (set - rise);
        double sinceSet = hour - set;
        if (sinceSet < 0.0)
            sinceSet += 24.0;
        double ftime = 0;
        if (hour >= set || hour < rise)
            ftime = Smooth(1.5, nightLen - 0.5, sinceSet);
        else if (hour < rise + 3.0)
            ftime = 1.0 - Smooth(rise + 0.5, rise + 3.0, hour);
        double nightK = U01(reg, (long)Math.Floor((hours - 12.0) / 24.0), 37);
        double valley = calm * clear * ftime * moist * cl.Fog * (0.4 + 0.9 * nightK);
        if (a.Type == 9)
            valley *= 1.3;
        valley = Clamp(valley, 0, 1);
        double sea = cl.Mar * Clamp(a.V[PFog] * 1.6 + (a.Type is 3 or 6 ? 0.5 : 0.0) * warm + valley * 0.6, 0, 1);
        double deck = Clamp((1.0 - a.V[PBase]) * a.V[PCover] * 1.1 + fog * 0.4, 0, 1) * (0.6 + 0.4 * cl.Fog);
        double cap = Clamp((rain + snow) * 0.7 + (wind > 2.0 ? 0.25 : 0.0), 0, 1) * (a.V[PCover] > 0.6 ? 1.0 : 0.4);
        double mist = Clamp(fog + 0.35 * rain * (1.0 - snowf) * (a.Type is 3 or 6 ? 1.0 : 0.3) + 0.5 * snow * Smooth(1.5, 3.0, wind), 0, 1);
        double severe = a.Severe;
        if (a.Type == 8)
            severe *= cell;
        double storm = Clamp(cover * 0.45 + rain * 0.35 + snow * 0.25 + bolt * 0.3 + (wind - 1.5) * 0.12, 0, 1);
        var w = new Sample
        {
            Cover = cover, Rain = rain, Snow = snow, Wind = wind, Mist = mist, Fog = fog, Valley = valley, Sea = sea, Deck = deck,
            Base = a.V[PBase], Cap = cap, Bolt = bolt, Temp = temp, Cell = cell, Thunder = thunder, Severe = severe, Storm = storm,
            Conv = conv, Type = a.Type, Inten = a.Inten, Hour = hour, Rise = rise, Set = set, Doy = (int)doy
        };
        w.Kind = KindOf(w);
        return w;
    }

    public static Kind KindOf(Sample w)
    {
        if (w.Severe > 0.5)
            return w.Wind > 2.8 && w.Bolt < 0.3 ? Kind.StormGale : Kind.SevereStorm;
        if (w.Snow > 0.05 && w.Snow >= w.Rain)
        {
            if (w.Snow > 0.6 && w.Wind > 2.3)
                return Kind.Blizzard;
            return w.Snow > 0.3 ? Kind.Snow : Kind.Flurries;
        }
        if (w.Rain > 0.07)
        {
            if (w.Bolt > 0.25 || w.Thunder > 0.3)
                return Kind.Thunder;
            if (w.Wind > 2.6)
                return Kind.Gale;
            if (w.Cell > 0.25)
                return Kind.Showers;
            return w.Rain > 0.35 ? Kind.Rain : Kind.Drizzle;
        }
        if (w.Wind > 2.8)
            return Kind.Gale;
        if (Math.Max(w.Mist, w.Valley) > 0.5)
            return Kind.Mist;
        if (w.Cover > 0.72)
            return Kind.Overcast;
        return w.Cover > 0.3 ? Kind.Fair : Kind.Clear;
    }

    // ------------------------------------------------------------ the ground: snow lying, wet

    /// <summary>(snow lying 0..1, wetness 0..1) at a zone's middle and a height (metres).</summary>
    public static (double Snow, double Wet) Ground(int zoneId, double zM, double unix)
    {
        Load();
        int reg = WeatherRegion(zoneId);
        double gs = GameS(unix);
        long hb = (long)Math.Floor(gs / 7200.0);
        int band = (int)Math.Floor(zM / 25.0);
        double[] lo = GroundBand(zoneId, reg, band, hb), hi = GroundBand(zoneId, reg, band + 1, hb);
        double f = (zM - band * 25.0) / 25.0;
        return (Lerp(lo[0], hi[0], f), Lerp(lo[1], hi[1], f));
    }

    private static double[] GroundBand(int zoneId, int reg, int band, long hb)
    {
        lock (GroundC)
        {
            GroundC.TryGetValue((zoneId, band), out double[] c);
            long back = (long)(_groundBackH / 2.0);
            double cx = 0, cy = 0;
            if (ZoneR.TryGetValue(zoneId, out Rect r))
            {
                cx = r.X + r.W * 0.5;
                cy = r.Y + r.H * 0.5;
            }
            if (c == null || hb < (long)c[0] || hb - (long)c[0] > back)
                c = [hb - back, 0.0, 0.0];
            if ((long)c[0] < hb)
            {
                var mix = ClimateMix(zoneId, cx, cy);
                while ((long)c[0] < hb)
                {
                    c[0] += 1;
                    Sample w = AtGs(zoneId, reg, cx, cy, band * 25.0, c[0] * 7200.0 + 3600.0, false, mix);
                    double snow = c[1], wet = c[2];
                    double fall = w.Snow + w.Conv * 0.25 * (w.Temp < 1.0 ? 1.0 : 0.0);
                    snow += fall * 0.1;
                    if (w.Temp > 0.0)
                    {
                        double sun = (1.0 - w.Cover) * (w.Hour > w.Rise && w.Hour < w.Set ? 1.0 : 0.0);
                        snow -= 0.012 * w.Temp + 0.06 * w.Rain + 0.008 * sun;
                    }
                    snow = Clamp(snow, 0, 1);
                    wet += w.Rain * 0.6 + w.Mist * 0.04;
                    double dry = 0.07 * (1.0 + Math.Max(w.Temp, 0.0) / 12.0) * (1.0 + (1.0 - w.Cover) * 0.8) * (0.6 + 0.2 * w.Wind);
                    wet = Clamp(wet - dry, 0, 1);
                    c[1] = snow;
                    c[2] = wet;
                }
            }
            if (GroundC.Count > 256)
                GroundC.Clear();
            GroundC[(zoneId, band)] = c;
            return [c[1], c[2]];
        }
    }

    // ------------------------------------------------------------ what the game uses

    public static Season SeasonOf(int month) => (Season)new[] { 3, 3, 0, 0, 0, 1, 1, 1, 2, 2, 2, 3 }[Math.Clamp(month, 0, 11)];

    private static int MonthOfDoy(int doy)
    {
        int m = 0, dd = doy;
        while (m < 11 && dd >= MonthDays[m])
        {
            dd -= MonthDays[m];
            m++;
        }
        return m;
    }

    /// <summary>The weather at a place and time, with what's next and what came before.</summary>
    public static Weather At(int zoneId, double x, double y, double zM, double unix)
    {
        Load();
        int reg = WeatherRegion(zoneId);
        double gs = GameS(unix);
        var mix = ClimateMix(zoneId, x, y);
        Sample w = AtGs(zoneId, reg, x, y, zM, gs, true, mix);
        Kind next = AtGs(zoneId, reg, x, y, zM, gs + 6 * 3600.0, false, mix).Kind;
        Kind prev = w.Kind;
        for (double t = 1; t <= 24; t++)
        {
            Kind k = AtGs(zoneId, reg, x, y, zM, gs - t * 3600.0, false, mix).Kind;
            if (k != w.Kind)
            {
                prev = k;
                break;
            }
        }
        (double sd, double wet) = Ground(zoneId, zM, unix);
        bool day = w.Hour >= w.Rise && w.Hour < w.Set;
        return new Weather(w.Kind, next, prev, 0.5, SeasonOf(MonthOfDoy(w.Doy)), w.Severe > 0.5, w.Cell, w.Thunder > 0.3,
            w.Temp, w.Rain, w.Snow, w.Wind, Math.Max(w.Mist, w.Valley), w.Cover, w.Bolt, w.Type, sd, wet, day);
    }

    /// <summary>The weather where something stands now (null indoors - a dungeon has none).</summary>
    public static Weather? Here(GameObject o)
    {
        if (o?.CurrentZone == null || o.CurrentZone.IsDungeon)
            return null;
        Zone z = o.CurrentZone;
        // (region units; heights in metres = units * 0.025, as the client draws them)
        return At(z.ID, o.X, o.Y, o.Z * 0.025, WorldCalendar.UnixNow);
    }

    /// <summary>The coming hours' weather at a place: (game hours ahead, kind, temperature) every step hours.</summary>
    public static List<(double Ahead, Kind Kind, double Temp)> Forecast(int zoneId, double x, double y, double zM, double unix, double hours = 27, double step = 3)
    {
        Load();
        int reg = WeatherRegion(zoneId);
        double gs = GameS(unix);
        var mix = ClimateMix(zoneId, x, y);
        var o = new List<(double, Kind, double)>();
        for (double t = 0; t <= hours; t += step)
        {
            Sample w = AtGs(zoneId, reg, x, y, zM, gs + t * 3600.0, false, mix);
            o.Add((t, w.Kind, w.Temp));
        }
        return o;
    }

    public static bool IsWet(Kind k) => k is Kind.Drizzle or Kind.Showers or Kind.Rain or Kind.Thunder or Kind.Gale or Kind.SevereStorm or Kind.StormGale;
    public static bool IsSnowy(Kind k) => k is Kind.Flurries or Kind.Snow or Kind.Blizzard;
}
