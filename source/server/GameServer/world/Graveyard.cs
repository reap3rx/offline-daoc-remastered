using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text.Json;
using DOL.Database;
using DOL.GS.Housing;
using DOL.GS.PacketHandler;

namespace DOL.GS;

/// <summary>
/// The Hardcore world's graveyards (owner 2026-11-30, laid out anew 2026-12-01): two housing neighbourhoods in each realm
/// are consecrated - the Field of the Fallen (deaths in the realm's own lands) and the Veterans' Ground (deaths in RvR):
///   Albion  Sherborne / Stoneleigh   Midgard  Nittedal / Stavgaard   Hibernia  Moycullen / Broughshane
/// Each has a memorial plaza where its marketplace stood (a fountain, benches, the walls of the fallen, the ossuary, the
/// Gravekeeper, four gates) and around it the burial sections, laid out offline over the zone's flat ground
/// (source/new-client/pipeline/grave_layout.py -> data/graveyard_layout.json): 24 x 20 m blocks on one grid, nearest the
/// plaza first, clear of trees, water, slopes and the zone's fixtures. A section is begun for gravestones and monuments
/// or for tombs and mausoleums, and fills row by row from the walk it faces (a timeline); the next is begun when it is
/// full. A ground with no section left to begin is extended into the next neighbourhood (Extensions - each realm keeps
/// its big first neighbourhood and two more for housing); with none left, the oldest plain bot gravestones are gathered
/// to the ossuary (their records kept, the place freed). Players' graves and anything grander are never moved.
/// Holy ground has no houses for sale on the Hardcore world; a Standard world's neighbourhoods are untouched.
/// Graves: the realm's own gravestone (models 145 / 636 / 637) for the ordinary level 10+ grave; the new client draws
/// the grander ones and the plaza's pieces from their model numbers (grave_objects.gd).
/// </summary>
public static class Graveyard
{
    // models (the client: grave_objects.gd)
    public const ushort MonumentBase = 32041, TombBase = 32051, MausoleumBase = 32061, WallBase = 32071, OssuaryBase = 32074, ArchModel = 32077,
        VeteransWallBase = 32078, PlazaBase = 32081, HallowMarker = 32084;
    public static ushort GravestoneOf(eRealm r) => r switch { eRealm.Midgard => 636, eRealm.Hibernia => 637, _ => 145 };

    public sealed class Plan
    {
        public ushort Region;
        public int[] Grounds;                 // [field, veterans]
        public int[] Extensions;              // the order further neighbourhoods are consecrated in
        public int HubX, HubY;                // the housing region's entrance
    }

    public static readonly Dictionary<eRealm, Plan> Plans = new()
    {
        [eRealm.Albion] = new Plan { Region = 2, Grounds = [261, 262], Extensions = [260, 64, 20, 18], HubX = 585071, HubY = 561548 },
        [eRealm.Midgard] = new Plan { Region = 102, Grounds = [267, 268], Extensions = [266, 122, 121, 119], HubX = 526303, HubY = 561704 },
        [eRealm.Hibernia] = new Plan { Region = 202, Grounds = [273, 274], Extensions = [272, 225, 219, 218], HubX = 555552, HubY = 526123 },
    };

    public static readonly string[] GroundNames = ["Field of the Fallen", "Veterans' Ground"];
    public static readonly string[] TierNames = ["plaque", "gravestone", "monument", "tomb", "mausoleum"];

    // ---------------------------------------------------------------- the ground plan

    public const double U = 40.0;                                 // units to the metre
    public const double SecW = 24, SecD = 20, ADx = 3, ADy = 4, BDx = 4, BDy = 5;
    public const int TombAt = 100, MausoleumAt = 500, NoPlace = short.MinValue;

    /// <summary>One burial section: its places (the gravestone grid "A" and the tomb grid "B"), as grave_layout.py
    /// wrote them - each place's height, or NoPlace where nothing may stand.</summary>
    public sealed class Section
    {
        public int Zone, Index, CX, CY, Z;
        public ushort H;
        public short[] A = [], B = [];
        public byte[] M = [];
        public bool[] UsedA = [], UsedB = [];
        public int Kind = -1;                  // -1 not begun, 0 gravestones and monuments, 1 tombs and mausoleums

        public bool CanMausoleum(int i) => (i >> 3) < M.Length && ((M[i >> 3] >> (i & 7)) & 1) == 1;
        public int Graves => UsedA.Count(u => u) + UsedB.Count(u => u);
    }

    public sealed class ZonePlan
    {
        public int Zone;
        public ushort Region;
        public int[] Plaza;                    // x, y, z, heading - or null (an extension: no plaza)
        public int[] Anchor;                   // where its marketplace stands (an extension's consecration marker)
        public readonly List<Section> Sections = [];
    }

    private static Dictionary<int, ZonePlan> _layout;

    /// <summary>The layout file: data/graveyard_layout.json beside the database (or the server's folder).</summary>
    public static string LayoutPath()
    {
        string b = AppContext.BaseDirectory;
        foreach (string p in new[] { Path.Combine(b, "graveyard_layout.json"), Path.Combine(b, "..", "data", "graveyard_layout.json"),
                     Path.Combine(b, "..", "..", "data", "graveyard_layout.json"), Path.Combine(b, "..", "..", "..", "data", "graveyard_layout.json"),
                     Path.Combine(Directory.GetCurrentDirectory(), "..", "data", "graveyard_layout.json") })
            if (File.Exists(p))
                return Path.GetFullPath(p);
        return null;
    }

    public static Dictionary<int, ZonePlan> ParseLayout(string json)
    {
        var all = new Dictionary<int, ZonePlan>();
        using JsonDocument doc = JsonDocument.Parse(json);
        foreach (JsonProperty z in doc.RootElement.EnumerateObject())
        {
            var zp = new ZonePlan { Zone = int.Parse(z.Name, CultureInfo.InvariantCulture) };
            JsonElement v = z.Value;
            if (v.TryGetProperty("region", out JsonElement reg))
                zp.Region = (ushort) reg.GetInt32();
            if (v.TryGetProperty("plaza", out JsonElement pl) && pl.ValueKind == JsonValueKind.Array)
                zp.Plaza = pl.EnumerateArray().Select(e => e.GetInt32()).ToArray();
            if (v.TryGetProperty("anchor", out JsonElement an) && an.ValueKind == JsonValueKind.Array)
                zp.Anchor = an.EnumerateArray().Select(e => e.GetInt32()).ToArray();
            int i = 0;
            foreach (JsonElement s in v.GetProperty("sections").EnumerateArray())
            {
                var c = s.GetProperty("c").EnumerateArray().Select(e => e.GetInt32()).ToArray();
                var sec = new Section
                {
                    Zone = zp.Zone, Index = i++, CX = c[0], CY = c[1], H = (ushort) s.GetProperty("h").GetInt32(), Z = s.GetProperty("z").GetInt32(),
                    A = Shorts(s.GetProperty("a").GetString()), B = Shorts(s.GetProperty("b").GetString()),
                    M = Convert.FromBase64String(s.GetProperty("m").GetString() ?? ""),
                };
                sec.UsedA = new bool[sec.A.Length];
                sec.UsedB = new bool[sec.B.Length];
                zp.Sections.Add(sec);
            }
            zp.Anchor ??= zp.Plaza ?? (zp.Sections.Count > 0 ? [zp.Sections[0].CX, zp.Sections[0].CY, zp.Sections[0].Z] : null);
            all[zp.Zone] = zp;
        }
        return all;
    }

    private static short[] Shorts(string b64)
    {
        byte[] raw = Convert.FromBase64String(b64 ?? "");
        var s = new short[raw.Length / 2];
        for (int i = 0; i < s.Length; i++)
            s[i] = (short) (raw[2 * i] | (raw[2 * i + 1] << 8));
        return s;
    }

    private static Dictionary<int, ZonePlan> Layout()
    {
        if (_layout != null)
            return _layout;
        string path = LayoutPath();
        try
        {
            _layout = path == null ? new() : ParseLayout(File.ReadAllText(path));
        }
        catch (Exception ex)
        {
            Log.Warn($"graveyard layout {path}: {ex.Message}");
            _layout = new();
        }
        if (_layout.Count == 0)
            Log.Warn("GRAVEYARD: no graveyard_layout.json - the graveyards have no ground");
        return _layout;
    }

    /// <summary>The way a section's graves face (DAoC heading: 0 faces south, +y), and its rows' direction.</summary>
    public static (int Fx, int Fy, int Ax, int Ay) Facing(ushort h) => h switch
    {
        2048 => (0, -1, 1, 0),
        1024 => (-1, 0, 0, 1),
        3072 => (1, 0, 0, 1),
        _ => (0, 1, 1, 0),
    };

    /// <summary>A grid's columns, rows and spacing (metres): the gravestones' (A) or the tombs' (B).</summary>
    public static (int Cols, int Rows, double Dx, double Dy) Grid(ushort h, bool tomb)
    {
        var (fx, _, _, _) = Facing(h);
        double dx = tomb ? BDx : ADx, dy = tomb ? BDy : ADy;
        double across = fx == 0 ? SecW : SecD, back = fx == 0 ? SecD : SecW;
        return ((int) Math.Floor(across / dx + 1e-9), (int) Math.Floor(back / dy + 1e-9), dx, dy);
    }

    /// <summary>Where place i of a section's grid stands (grave_layout.section_places: row 0 nearest the faced walk).</summary>
    public static (int X, int Y) PlacePos(Section s, bool tomb, int i)
    {
        var (fx, fy, ax, ay) = Facing(s.H);
        var (cols, rows, dx, dy) = Grid(s.H, tomb);
        int r = i / cols, c = i % cols;
        double a = -(cols - 1) * dx / 2 + c * dx;
        double b = (rows - 1) * dy / 2 - r * dy;
        return ((int) Math.Round(s.CX + (ax * a + fx * b) * U), (int) Math.Round(s.CY + (ay * a + fy * b) * U));
    }

    /// <summary>A plot (within its section: a gravestone place, TombAt + a tomb place, MausoleumAt + a mausoleum's first
    /// place) -> where it stands and its height.</summary>
    public static (int X, int Y, int Z) PlotPos(Section s, int plot)
    {
        if (plot >= MausoleumAt)
        {
            int i = plot - MausoleumAt, cols = Grid(s.H, true).Cols;
            int[] four = [i, i + 1, i + cols, i + cols + 1];
            var ps = four.Select(k => PlacePos(s, true, k)).ToArray();
            int z = (int) Math.Round(four.Average(k => (double) Height(s.B, k, s.Z)));
            return ((int) Math.Round(ps.Average(p => (double) p.X)), (int) Math.Round(ps.Average(p => (double) p.Y)), z);
        }
        bool tomb = plot >= TombAt;
        int j = tomb ? plot - TombAt : plot;
        var (x, y) = PlacePos(s, tomb, j);
        return (x, y, Height(tomb ? s.B : s.A, j, s.Z));
    }

    private static int Height(short[] g, int i, int baseZ) => i >= 0 && i < g.Length && g[i] != NoPlace ? baseZ + g[i] : baseZ;

    private static int[] Cells(Section s, int plot)
    {
        if (plot >= MausoleumAt)
        {
            int i = plot - MausoleumAt, cols = Grid(s.H, true).Cols;
            return [i, i + 1, i + cols, i + cols + 1];
        }
        return [plot >= TombAt ? plot - TombAt : plot];
    }

    private static void Mark(Section s, int plot, bool used)
    {
        bool tomb = plot >= TombAt;
        bool[] u = tomb ? s.UsedB : s.UsedA;
        foreach (int c in Cells(s, plot))
            if (c >= 0 && c < u.Length)
                u[c] = used;
        if (used)
            s.Kind = tomb ? 1 : 0;
    }

    /// <summary>A free plot in this section for a grave of this tier (-1: none).</summary>
    public static int FreePlot(Section s, int tier)
    {
        if (tier <= 2)
        {
            for (int i = 0; i < s.A.Length; i++)
                if (s.A[i] != NoPlace && !s.UsedA[i])
                    return i;
            return -1;
        }
        if (tier == 3)
        {
            for (int i = 0; i < s.B.Length; i++)
                if (s.B[i] != NoPlace && !s.UsedB[i])
                    return TombAt + i;
            return -1;
        }
        int cols = Grid(s.H, true).Cols;
        for (int i = 0; i < s.B.Length; i++)
        {
            if (!s.CanMausoleum(i))
                continue;
            int[] four = [i, i + 1, i + cols, i + cols + 1];
            if (four.All(k => k < s.B.Length && s.B[k] != NoPlace && !s.UsedB[k]))
                return MausoleumAt + i;
        }
        return -1;
    }

    // ---------------------------------------------------------------- the grounds

    public sealed class Ground
    {
        public eRealm Realm;
        public int Kind;
        public ushort Region;
        public readonly List<int> Zones = [];
        public readonly List<Section> Sections = [];
        public ZonePlan Home;                  // the first zone: its plaza
        public string Name => GroundNames[Kind];
    }

    private static readonly Dictionary<(eRealm, int), Ground> Grounds = new();
    private static readonly ConcurrentDictionary<long, GameStaticItem> Stones = new();
    private static readonly object Sync = new();
    private static readonly DOL.Logging.Logger Log = DOL.Logging.LoggerManager.Create(typeof(Graveyard));

    // ---------------------------------------------------------------- which lots are holy ground (read early: LotMarker)

    private static int _hardcore = -1;
    private static HashSet<(int Region, int Zone)> _holy;

    private static bool HardcoreWorld()
    {
        if (_hardcore < 0)
        {
            try
            {
                string v = DOLDB<DbServerProperty>.SelectObject(DB.Column("Key").IsEqualTo(Hardcore.Key))?.Value;
                _hardcore = bool.TryParse(v?.Trim(), out bool b) && b ? 1 : 0;
            }
            catch
            {
                _hardcore = 0;
            }
        }
        return _hardcore == 1;
    }

    private static List<int> ZonesOf(eRealm r, int kind)
    {
        var list = new List<int> { Plans[r].Grounds[kind] };
        try
        {
            string v = DOLDB<DbServerProperty>.SelectObject(DB.Column("Key").IsEqualTo($"hc_ground_{(int) r}_{kind}"))?.Value;
            foreach (string s in (v ?? "").Split(',', StringSplitOptions.RemoveEmptyEntries))
                if (int.TryParse(s, out int z) && !list.Contains(z))
                    list.Add(z);
        }
        catch
        {
            // (none yet)
        }
        return list;
    }

    private static HashSet<(int, int)> Holy()
    {
        if (_holy != null)
            return _holy;
        var h = new HashSet<(int, int)>();
        if (HardcoreWorld())
            foreach (var (r, plan) in Plans)
                for (int k = 0; k < 2; k++)
                    foreach (int z in ZonesOf(r, k))
                        h.Add((plan.Region, z));
        return _holy = h;
    }

    /// <summary>LotMarker.SpawnLotMarker: no lot for sale on holy ground.</summary>
    public static bool IsHolyLot(DbHouse house)
    {
        if (house == null || !HardcoreWorld())
            return false;
        Zone z = WorldMgr.GetRegion(house.RegionID)?.GetZone(house.X, house.Y);
        return z != null && Holy().Contains((house.RegionID, z.ID));
    }

    // ---------------------------------------------------------------- start

    public const string LayoutVersionKey = "hc_graveyard_layout";

    public static void Start()
    {
        _hardcore = 1;
        var layout = Layout();
        bool migrate = Property(LayoutVersionKey) != "2";
        if (migrate)                                             // (the lot-based graves of 2026-11-30: laid out anew)
            foreach (var (r, _) in Plans)
                for (int k = 0; k < 2; k++)
                    SetProperty($"hc_ground_{(int) r}_{k}", "", "The Hardcore world's graveyard: the neighbourhoods added to this ground.");
        foreach (var (realm, plan) in Plans)
        {
            for (int k = 0; k < 2; k++)
            {
                var g = new Ground { Realm = realm, Kind = k, Region = plan.Region };
                Grounds[(realm, k)] = g;
                foreach (int z in ZonesOf(realm, k))
                    AddZone(g, z, layout);
                if (g.Home == null)
                {
                    Log.Warn($"graveyard: no layout for zone {plan.Grounds[k]}");
                    continue;
                }
                PlacePlaza(g);
            }
        }
        var all = DOLDB<DbHardcoreFallen>.SelectAllObjects().Where(r => !r.Undone && !r.Ossuary && r.Tier > 0).OrderBy(r => r.Died).ToList();
        int n = 0, moved = 0;
        foreach (DbHardcoreFallen rec in all)
        {
            Ground g = GroundOf(rec);
            if (g == null)
                continue;
            if (migrate)
            {
                rec.Plot = -1;
                lock (Sync)
                    if (!Place(g, rec))
                        rec.Tier = 0;
                rec.Dirty = true;
                GameServer.Database.SaveObject(rec);
                moved++;
            }
            Section s = SectionOf(g, rec);
            if (s == null)
                continue;
            Mark(s, rec.Plot % 1000, true);
            Spawn(g, s, rec);
            n++;
        }
        if (migrate)
            SetProperty(LayoutVersionKey, "2", "The Hardcore world's graveyard layout the graves were placed by (2: graveyard_layout.json).");
        RemoveHolyLotMarkers();
        Log.Info($"GRAVEYARD: {n} graves raised in {Grounds.Count} grounds{(migrate ? $" ({moved} moved to the new ground plan)" : "")}");
    }

    private static string Property(string key)
    {
        try
        {
            return DOLDB<DbServerProperty>.SelectObject(DB.Column("Key").IsEqualTo(key))?.Value;
        }
        catch
        {
            return null;
        }
    }

    private static void SetProperty(string key, string value, string description)
    {
        try
        {
            DbServerProperty row = DOLDB<DbServerProperty>.SelectObject(DB.Column("Key").IsEqualTo(key));
            if (row == null)
                GameServer.Database.AddObject(new DbServerProperty { Category = "world", Key = key, DefaultValue = "", Value = value, Description = description });
            else if (row.Value != value)
            {
                row.Value = value;
                GameServer.Database.SaveObject(row);
            }
        }
        catch (Exception ex)
        {
            Log.Warn($"graveyard: {key} not saved: {ex.Message}");
        }
    }

    /// <summary>A zone joins a ground: its sections (less the places by a house someone owns) - and, without a plaza of
    /// its own, the marker that tells the client this neighbourhood is holy ground now.</summary>
    private static void AddZone(Ground g, int zone, Dictionary<int, ZonePlan> layout)
    {
        if (!layout.TryGetValue(zone, out ZonePlan zp) || g.Zones.Contains(zone))
            return;
        g.Zones.Add(zone);
        g.Home ??= zp;
        Region region = WorldMgr.GetRegion(g.Region);
        var owned = DOLDB<DbHouse>.SelectObjects(DB.Column("RegionID").IsEqualTo(g.Region))
            .Where(h => !string.IsNullOrEmpty(h.OwnerID) && region?.GetZone(h.X, h.Y)?.ID == zone).Select(h => (h.X, h.Y)).ToList();
        foreach (Section s in zp.Sections)
        {
            foreach (var (hx, hy) in owned)
            {
                for (int i = 0; i < s.A.Length; i++)
                    if (s.A[i] != NoPlace && Near(PlacePos(s, false, i), hx, hy))
                        s.UsedA[i] = true;
                for (int i = 0; i < s.B.Length; i++)
                    if (s.B[i] != NoPlace && Near(PlacePos(s, true, i), hx, hy))
                        s.UsedB[i] = true;
            }
            g.Sections.Add(s);
        }
        if (zp.Plaza == null && zp.Anchor != null)
        {
            var marker = new GameStaticItem
            {
                Model = HallowMarker, Name = "Holy ground", X = zp.Anchor[0], Y = zp.Anchor[1], Z = zp.Anchor.Length > 2 ? zp.Anchor[2] : 0,
                CurrentRegionID = g.Region, LoadedFromScript = true,
            };
            if (marker.AddToWorld())
                PlazaThings.Add(marker);
        }
    }

    private static bool Near((int X, int Y) p, int x, int y) => Dist(p.X, p.Y, x, y) < 18 * U;

    private static double Dist(int x1, int y1, int x2, int y2) => Math.Sqrt((double) (x1 - x2) * (x1 - x2) + (double) (y1 - y2) * (y1 - y2));

    private static void RemoveHolyLotMarkers()
    {
        foreach (Ground g in Grounds.Values)
        {
            Region region = WorldMgr.GetRegion(g.Region);
            if (region?.Objects == null)
                continue;
            foreach (GameLotMarker m in region.Objects.OfType<GameLotMarker>().ToArray())
                if (m != null && g.Zones.Contains(region.GetZone(m.X, m.Y)?.ID ?? -1))
                    m.RemoveFromWorld();
        }
    }

    private static Section SectionOf(Ground g, DbHardcoreFallen rec)
    {
        if (g == null || rec.Plot < 0)
            return null;
        int idx = rec.Plot / 1000;
        return g.Sections.FirstOrDefault(s => s.Zone == rec.Zone && s.Index == idx);
    }

    /// <summary>Where a grave goes: the section of its kind begun last, else the next section not yet begun, else any
    /// room left in the older ones of its kind (a place freed).</summary>
    private static bool Place(Ground g, DbHardcoreFallen rec)
    {
        int kind = rec.Tier >= 3 ? 1 : 0;
        Section cur = g.Sections.LastOrDefault(s => s.Kind == kind);
        if (cur != null && Take(cur, rec))
            return true;
        foreach (Section s in g.Sections)
        {
            if (s.Kind != -1)
                continue;
            if (Take(s, rec))
                return true;
        }
        foreach (Section s in g.Sections)
            if (s.Kind == kind && s != cur && Take(s, rec))
                return true;
        return false;
    }

    private static bool Take(Section s, DbHardcoreFallen rec)
    {
        int plot = FreePlot(s, rec.Tier);
        if (plot < 0)
            return false;
        rec.Plot = s.Index * 1000 + plot;
        rec.Zone = s.Zone;
        Mark(s, plot, true);
        return true;
    }

    // ---------------------------------------------------------------- burying

    /// <summary>How grand a grave: under level 10 a plaque; then by level and what they achieved (a player's achievement
    /// points, a bot's realm rank).</summary>
    public static int TierFor(DbHardcoreFallen rec)
    {
        if (rec.Level < 10)
            return 0;
        int score = rec.Level + (rec.IsPlayer ? rec.AchPoints / 10 : Math.Max(0, rec.RealmRank - 1) * 3);
        return score >= 75 ? 4 : score >= 60 ? 3 : score >= 42 ? 2 : 1;
    }

    public static void Bury(DbHardcoreFallen rec)
    {
        rec.Ground = rec.Rvr ? 1 : 0;
        rec.Tier = TierFor(rec);
        rec.Plot = -1;
        Ground g = Grounds.TryGetValue(((eRealm) rec.Realm, rec.Ground), out Ground gg) ? gg : null;
        Section sec = null;
        lock (Sync)
        {
            if (g != null && rec.Tier > 0)
            {
                bool placed = Place(g, rec);
                if (!placed && Extend(g))
                    placed = Place(g, rec);
                if (!placed && GatherOldest(g))
                    placed = Place(g, rec);
                if (!placed && rec.Tier > 1)
                {
                    rec.Tier = 1;                            // (a grander grave with no room: a gravestone where one fits)
                    placed = Place(g, rec);
                }
                if (placed)
                    sec = SectionOf(g, rec);
                else
                    rec.Tier = 0;                            // (no room anywhere: the wall remembers them)
            }
        }
        GameServer.Database.AddObject(rec);
        if (g != null && sec != null)
            Spawn(g, sec, rec);
        lock (Sync)
            if (g != null && !g.Sections.Any(s => s.Kind == -1))
                Extend(g);                                   // (the last section begun: the next neighbourhood ready)
        Log.Info($"GRAVEYARD {rec.Name} (level {rec.Level} {rec.ClassName}{(rec.IsPlayer ? ", player" : "")}): " +
                 $"{(rec.Tier == 0 ? "the wall" : TierNames[rec.Tier])} in the {GroundNames[rec.Ground]} of {RealmName(rec.Realm)}" +
                 (sec != null ? $", section {sec.Index + 1} of zone {sec.Zone}" : ""));
    }

    public static string RealmName(int realm) => realm switch { 1 => "Albion", 2 => "Midgard", 3 => "Hibernia", _ => "?" };

    /// <summary>/bs death: the grave taken away (the record kept, marked undone).</summary>
    public static void Unbury(DbHardcoreFallen rec)
    {
        if (Stones.TryRemove(rec.FallenId, out GameStaticItem stone))
            stone.Delete();
        Section s = SectionOf(GroundOf(rec), rec);
        if (s != null)
            lock (Sync)
                Mark(s, rec.Plot % 1000, false);
        rec.Undone = true;
        rec.Dirty = true;
        GameServer.Database.SaveObject(rec);
    }

    /// <summary>The next neighbourhood consecrated for this ground (false: none left).</summary>
    private static bool Extend(Ground g)
    {
        Plan plan = Plans[g.Realm];
        var taken = Grounds.Values.Where(x => x.Realm == g.Realm).SelectMany(x => x.Zones).ToHashSet();
        var layout = Layout();
        int next = plan.Extensions.FirstOrDefault(z => !taken.Contains(z) && layout.ContainsKey(z));
        if (next == 0)
            return false;
        AddZone(g, next, layout);
        SetProperty($"hc_ground_{(int) g.Realm}_{g.Kind}", string.Join(",", g.Zones.Skip(1)),
            "The Hardcore world's graveyard: the neighbourhoods added to this ground.");
        _holy = null;
        RemoveHolyLotMarkers();
        Log.Info($"GRAVEYARD the {g.Name} of {RealmName((int) g.Realm)} grows into zone {next}");
        foreach (GamePlayer p in ClientService.Instance.GetPlayers())
            if (p.Realm == g.Realm)
                p.Out.SendMessage($"The {g.Name} has grown full; new ground is consecrated beside it.", eChatType.CT_Important, eChatLoc.CL_SystemWindow);
        return true;
    }

    /// <summary>No room and no new ground: the oldest plain bot gravestone is gathered to the ossuary.</summary>
    private static bool GatherOldest(Ground g)
    {
        DbHardcoreFallen old = DOLDB<DbHardcoreFallen>.SelectObjects(DB.Column("Realm").IsEqualTo((int) g.Realm)
                .And(DB.Column("Ground").IsEqualTo(g.Kind)).And(DB.Column("Tier").IsEqualTo(1)).And(DB.Column("IsPlayer").IsEqualTo(false))
                .And(DB.Column("Ossuary").IsEqualTo(false)).And(DB.Column("Undone").IsEqualTo(false)))
            .Where(r => r.Plot >= 0).OrderBy(r => r.Died).FirstOrDefault();
        if (old == null)
            return false;
        if (Stones.TryRemove(old.FallenId, out GameStaticItem stone))
            stone.Delete();
        Section s = SectionOf(g, old);
        if (s != null)
            Mark(s, old.Plot % 1000, false);
        old.Ossuary = true;
        old.Dirty = true;
        GameServer.Database.SaveObject(old);
        return true;
    }

    private static Ground GroundOf(DbHardcoreFallen rec) =>
        Grounds.TryGetValue(((eRealm) rec.Realm, rec.Ground), out Ground g) ? g : null;

    public static string GroundName(DbHardcoreFallen rec) => GroundNames[Math.Clamp(rec.Ground, 0, 1)];

    /// <summary>"Sherborne, section 12" - where a grave lies, for the books.</summary>
    public static string Where(DbHardcoreFallen rec)
    {
        if (rec.Ossuary)
            return "the ossuary";
        if (rec.Tier <= 0 || rec.Plot < 0)
            return "the wall";
        string zone = WorldMgr.GetZone((ushort) rec.Zone)?.Description ?? $"zone {rec.Zone}";
        return $"{zone}, section {rec.Plot / 1000 + 1}";
    }

    // ---------------------------------------------------------------- the stones

    private static void Spawn(Ground g, Section s, DbHardcoreFallen rec)
    {
        var (x, y, z) = PlotPos(s, rec.Plot % 1000);
        int ri = Math.Clamp(rec.Realm - 1, 0, 2);
        int v = rec.Ground == 1 ? 3 : 0;                    // (the Veterans' Ground's: the emblem in the realm's colour)
        ushort model = rec.Tier switch
        {
            1 => GravestoneOf((eRealm) rec.Realm),
            2 => (ushort) (MonumentBase + v + ri),
            3 => (ushort) (TombBase + v + ri),
            _ => (ushort) (MausoleumBase + v + ri),
        };
        var stone = new GraveStone
        {
            FallenId = rec.FallenId, Model = model, Name = rec.Name, X = x, Y = y, Z = z, Heading = s.H,
            CurrentRegionID = g.Region, LoadedFromScript = true,
        };
        if (stone.AddToWorld())
            Stones[rec.FallenId] = stone;
    }

    private static readonly List<GameObject> PlazaThings = [];

    /// <summary>A point in the plaza (metres east, south of its middle) in the world.</summary>
    public static (int X, int Y) PlazaAt(int[] plaza, double east, double south) =>
        ((int) Math.Round(plaza[0] + east * U), (int) Math.Round(plaza[1] + south * U));

    /// <summary>The heading that faces from (east, south) toward the plaza's middle.</summary>
    public static ushort FacingMiddle(double east, double south)
    {
        double a = Math.Atan2(east, -south);                 // forward (-sin a, cos a) = toward (-east, -south)
        return (ushort) (((int) Math.Round(a * 4096 / (Math.PI * 2)) % 4096 + 4096) % 4096);
    }

    /// <summary>The plaza (where the neighbourhood's marketplace stood): the client draws its paving, fountain, benches,
    /// hedges and four gates from the plaza model; here the walls of the fallen (three, in an arc to the north, each
    /// reading this ground's book), the ossuary (south-west), the Gravekeeper by the south gate.</summary>
    private static void PlacePlaza(Ground g)
    {
        int[] p = g.Home.Plaza;
        if (p == null)
            return;
        int ri = Math.Clamp((int) g.Realm - 1, 0, 2);
        var things = new List<GameStaticItem>
        {
            new() { Model = (ushort) (PlazaBase + ri), Name = $"The {g.Name}", X = p[0], Y = p[1], Z = p[2], Heading = 0, CurrentRegionID = g.Region, LoadedFromScript = true },
        };
        foreach (var (e, s) in new[] { (0.0, -17.0), (-12.5, -12.5), (12.5, -12.5) })
        {
            var (x, y) = PlazaAt(p, e, s);
            things.Add(new MemorialWall
            {
                Realm = g.Realm, Ground = g.Kind, Model = (ushort) ((g.Kind == 1 ? VeteransWallBase : WallBase) + ri),
                Name = $"The Wall of the Fallen ({g.Name})", X = x, Y = y, Z = p[2], Heading = FacingMiddle(e, s), CurrentRegionID = g.Region, LoadedFromScript = true,
            });
        }
        var (ox, oy) = PlazaAt(p, -17, 15);
        things.Add(new MemorialWall
        {
            Realm = g.Realm, Ground = g.Kind, IsOssuary = true, Model = (ushort) (OssuaryBase + ri), Name = "The Ossuary - the Book of the Fallen",
            X = ox, Y = oy, Z = p[2], Heading = FacingMiddle(-17, 15), CurrentRegionID = g.Region, LoadedFromScript = true,
        });
        foreach (GameStaticItem o in things)
            if (o.AddToWorld())
                PlazaThings.Add(o);
        var (kx, ky) = PlazaAt(p, 0, -10);                 // (owner 2026-12-01: between the fountain and the walls, facing the fountain)
        Gravekeeper k = Gravekeeper.Make(g.Realm, g.Region, kx, ky, p[2], 0, true);
        if (k != null)
            PlazaThings.Add(k);
    }

    /// <summary>A realm's ground's plaza (kind 0 field, 1 veterans), for the realm teleporters; null if not open.</summary>
    public static (ushort Region, int X, int Y, int Z, ushort Heading)? ArrivalFor(eRealm realm, int kind) =>
        Grounds.TryGetValue((realm, kind), out Ground g) && g.Home?.Plaza != null ? Arrival(g) : null;

    /// <summary>Where a living visitor arrives: inside the plaza's south gate, facing the fountain.</summary>
    public static (ushort Region, int X, int Y, int Z, ushort Heading) Arrival(Ground g)
    {
        var (x, y) = PlazaAt(g.Home.Plaza, 0, 24);
        return (g.Region, x, y, g.Home.Plaza[2], 2048);
    }

    /// <summary>Where a ghost rises: on the walk before their own grave, facing it; the wall's ghosts before the wall.</summary>
    public static (ushort Region, int X, int Y, int Z, ushort Heading) GhostSpot(DbHardcoreFallen rec)
    {
        Ground g = GroundOf(rec);
        if (g?.Home?.Plaza == null)
        {
            Plan plan = Plans.TryGetValue((eRealm) rec.Realm, out Plan pl) ? pl : Plans[eRealm.Albion];
            return (plan.Region, plan.HubX, plan.HubY, 3600, 0);
        }
        Section s = !rec.Ossuary ? SectionOf(g, rec) : null;
        if (s == null)
        {
            var (wx, wy) = PlazaAt(g.Home.Plaza, 0, -13.5);
            return (g.Region, wx, wy, g.Home.Plaza[2], 2048);
        }
        int plot = rec.Plot % 1000;
        var (x, y, z) = PlotPos(s, plot);
        var (fx, fy, _, _) = Facing(s.H);
        double d = plot >= MausoleumAt ? 6.5 : plot >= TombAt ? 2.4 : 1.6;
        return (g.Region, (int) Math.Round(x + fx * d * U), (int) Math.Round(y + fy * d * U), z, (ushort) ((s.H + 2048) % 4096));
    }

    /// <summary>A ghost is held to its own ground (all its neighbourhoods).</summary>
    public static bool Within(DbHardcoreFallen rec, GameLiving who)
    {
        Ground g = GroundOf(rec);
        if (g == null)
            return true;
        if (who.CurrentRegionID != g.Region)
            return false;
        Zone z = who.CurrentZone;
        return z != null && g.Zones.Contains(z.ID);
    }

    // ---------------------------------------------------------------- reading

    public static void Read(GamePlayer p, long id)
    {
        DbHardcoreFallen rec = DOLDB<DbHardcoreFallen>.SelectObject(DB.Column("FallenId").IsEqualTo(id));
        if (rec == null || rec.Undone)
        {
            p.Out.SendMessage("The stone is blank.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
            return;
        }
        string span = Span(rec.Died - rec.Created);
        string line = string.Join("|", "#EPITAPH", rec.FallenId, C(rec.Name), C(rec.RaceName), C(rec.ClassName), rec.Level,
            rec.Realm, rec.IsPlayer ? 1 : 0, rec.Created.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture),
            rec.Died.ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture), C(span), C(rec.Title), rec.AchPoints, rec.AchCount,
            C(rec.Cause), C(rec.Place), C(GroundName(rec)), rec.Tier, C(rec.Owner), rec.Ossuary ? 1 : 0, rec.RealmRank, C(Where(rec)),
            Unix(rec.Created), Unix(rec.Died), Spot(rec));
        if (NewClient.Is(p))
            NewClient.Send(p, line);
        else
            p.Out.SendMessage($"Here lies {rec.Name}, the {Ordinal(rec.Level)} level {rec.RaceName} {rec.ClassName}. {Fate(rec.Cause)} in {rec.Place}, " +
                $"{rec.Died:yyyy-MM-dd}. Lived {span}.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
        Achievements.Mark(p, "hcgrave", rec.FallenId.ToString());
    }

    public static long Unix(DateTime t) => (long) (DateTime.SpecifyKind(t, DateTimeKind.Utc) - DateTime.UnixEpoch).TotalSeconds;

    /// <summary>Where the grave stands, for the client's map: "zone|x|y" in the zone's own units ("0|0|0": no grave).</summary>
    public static string Spot(DbHardcoreFallen rec)
    {
        Section s = rec.Tier > 0 && !rec.Ossuary ? SectionOf(GroundOf(rec), rec) : null;
        Zone z = s != null ? WorldMgr.GetZone((ushort) s.Zone) : null;
        if (s == null || z == null)
            return "0|0|0";
        var (x, y, _) = PlotPos(s, rec.Plot % 1000);
        return $"{s.Zone}|{x - z.XOffset}|{y - z.YOffset}";
    }

    public static string Span(TimeSpan t)
    {
        if (t.TotalMinutes < 1)
            return "less than a minute";
        if (t.TotalHours < 1)
            return $"{(int) t.TotalMinutes} minute{((int) t.TotalMinutes == 1 ? "" : "s")}";
        if (t.TotalDays < 1)
            return $"{(int) t.TotalHours} hour{((int) t.TotalHours == 1 ? "" : "s")}, {t.Minutes} min";
        return $"{(int) t.TotalDays} day{((int) t.TotalDays == 1 ? "" : "s")}, {t.Hours} hour{(t.Hours == 1 ? "" : "s")}";
    }

    public static string Ordinal(int n) => n + ((n % 100) is 11 or 12 or 13 ? "th" : (n % 10) switch { 1 => "st", 2 => "nd", 3 => "rd", _ => "th" });

    /// <summary>How they fell, in words (Hardcore.Capture's causes: a killer's name, or @fall / @self / @drown / @lava).</summary>
    public static string Fate(string cause) => cause switch
    {
        "@fall" or "@self" => "Felled by their own hands",
        "@drown" => "Lost to the dark waters",
        "@lava" => "Consumed by fire",
        null or "" or "unknown causes" => "Taken by fate",
        _ => "Defeated by " + cause,
    };

    private static string C(string s) => Hardcore.Clean(s);

    private static string E(string s) => C(s).Replace("~", "-").Replace(";", ",");

    public const int PageSize = 8;

    /// <summary>The memorial wall (everyone this ground remembers) or the ossuary's book (the gathered): an index of the
    /// days they fell on, then a page of them. args: realm ground [period: yyyy, yyyy-MM, yyyy-MM-dd or - for all] [page];
    /// with no period the index goes too (the window opening).</summary>
    public static void SendBook(GamePlayer p, string[] args, bool ossuary)
    {
        int realm = args.Length > 0 && int.TryParse(args[0], out int r) ? r : (int) p.Realm;
        int ground = args.Length > 1 && int.TryParse(args[1], out int gr) ? Math.Clamp(gr, 0, 1) : 0;
        string period = args.Length > 2 ? args[2] : null;
        int page = args.Length > 3 && int.TryParse(args[3], out int pg) ? Math.Max(0, pg) : 0;
        var where = DB.Column("Realm").IsEqualTo(realm).And(DB.Column("Ground").IsEqualTo(ground)).And(DB.Column("Undone").IsEqualTo(false));
        if (ossuary)
            where = where.And(DB.Column("Ossuary").IsEqualTo(true));
        var all = DOLDB<DbHardcoreFallen>.SelectObjects(where).OrderByDescending(x => x.Died).ToList();
        string kind = ossuary ? "book" : "wall";
        string title = ossuary ? "The Book of the Fallen" : $"The Wall of the Fallen";
        string sub = $"{RealmName(realm)} - {GroundNames[ground]}";
        string a = $"{realm} {ground}";
        if (period == null)
            SendIndex(p, kind, title, sub, a, all);
        SendList(p, kind, period ?? "-", page, all, a);
    }

    /// <summary>/hc find text: everyone by that name, in any ground; /hc findp period page text: a page of them.</summary>
    public static void Find(GamePlayer p, string text, string period = null, int page = 0)
    {
        text = (text ?? "").Trim();
        if (text.Length < 2)
        {
            p.Out.SendMessage("Find whom? /hc find <a name or part of one>", eChatType.CT_System, eChatLoc.CL_SystemWindow);
            return;
        }
        var found = DOLDB<DbHardcoreFallen>.SelectObjects(DB.Column("Name").IsLike("%" + text.Replace("%", "") + "%").And(DB.Column("Undone").IsEqualTo(false)))
            .OrderByDescending(x => x.Died).Take(2000).ToList();
        if (found.Count == 0)
        {
            p.Out.SendMessage($"No one called \"{text}\" is remembered in any graveyard.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
            return;
        }
        if (period == null)
            SendIndex(p, "find", "The Fallen", $"named \"{C(text)}\"", C(text), found);
        SendList(p, "find", period ?? "-", page, found, C(text));
    }

    private static void SendIndex(GamePlayer p, string kind, string title, string sub, string args, List<DbHardcoreFallen> all)
    {
        if (!NewClient.Is(p))
            return;
        string days = string.Join(",", all.GroupBy(x => x.Died.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture))
            .OrderByDescending(g => g.Key).Select(g => $"{g.Key}:{g.Count()}"));
        NewClient.Send(p, $"#MEMIDX|{kind}|{C(title)}|{C(sub)}|{args}|{days}");
    }

    private static void SendList(GamePlayer p, string kind, string period, int page, List<DbHardcoreFallen> all, string args)
    {
        var list = period is "-" or "" ? all : all.Where(x => x.Died.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture).StartsWith(period)).ToList();
        int pages = Math.Max(1, (list.Count + PageSize - 1) / PageSize);
        page = Math.Min(page, pages - 1);
        var shown = list.Skip(page * PageSize).Take(PageSize).ToList();
        if (NewClient.Is(p))
        {
            string entries = string.Join(";", shown.Select(x => string.Join("~", x.FallenId, E(x.Name), E(x.RaceName), E(x.ClassName), x.Level,
                x.IsPlayer ? 1 : 0, x.Created.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture), x.Died.ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture),
                E(x.Cause), E(x.Place), x.Tier, x.Realm, x.Ground, x.Ossuary ? 1 : 0, E(x.Title), E(x.Owner), E(Where(x)), x.AchPoints, x.RealmRank,
                Unix(x.Created), Unix(x.Died))));
            NewClient.Send(p, $"#MEMLIST|{kind}|{period}|{page}|{pages}|{list.Count}|{args}|{entries}");
        }
        else
            foreach (DbHardcoreFallen x in shown)
                p.Out.SendMessage($"{x.Died:yyyy-MM-dd} {x.Name}, the {Ordinal(x.Level)} level {x.RaceName} {x.ClassName}. {Fate(x.Cause)}.",
                    eChatType.CT_System, eChatLoc.CL_SystemWindow);
    }

    public const int RegistryPage = 20;

    /// <summary>The Graveyard Registry (owner 2026-12-01: the Gravekeeper's ledger of the realm's dead - newest first, a
    /// day picked off a calendar, a name searched, graves only). /hc registry opens it (the calendar's days and their
    /// counts, then the first page); /hc reg ground(-1 both) graves(0/1) day(- or yyyy-MM-dd) page [name] a page.</summary>
    public static void SendRegistry(GamePlayer p, string[] args)
    {
        if (!NewClient.Is(p))
        {
            p.Out.SendMessage("The registry needs the new client. /hc find <name> searches the graves.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
            return;
        }
        bool open = args.Length == 0;
        int ground = args.Length > 0 && int.TryParse(args[0], out int gr) ? Math.Clamp(gr, -1, 1) : -1;
        bool graves = args.Length > 1 && args[1] == "1";
        string day = args.Length > 2 ? args[2] : "-";
        int page = args.Length > 3 && int.TryParse(args[3], out int pg) ? Math.Max(0, pg) : 0;
        string name = args.Length > 4 ? string.Join(" ", args.Skip(4)).Trim() : "";
        var where = DB.Column("Realm").IsEqualTo((int) p.Realm).And(DB.Column("Undone").IsEqualTo(false));
        var all = DOLDB<DbHardcoreFallen>.SelectObjects(where).OrderByDescending(x => x.Died).ToList();
        if (open)
        {
            string days = string.Join(",", all.GroupBy(x => x.Died.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture))
                .OrderByDescending(g => g.Key).Select(g => $"{g.Key}:{g.Count()}:{g.Count(x => x.Tier > 0 && !x.Ossuary)}"));
            NewClient.Send(p, $"#REGIDX|{RealmName((int) p.Realm)}|{all.Count}|{days}");
        }
        var list = all.Where(x => (ground < 0 || x.Ground == ground) && (!graves || (x.Tier > 0 && !x.Ossuary))
                && (day is "-" or "" || x.Died.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture).StartsWith(day))
                && (name.Length == 0 || (x.Name ?? "").Contains(name, StringComparison.OrdinalIgnoreCase))).ToList();
        int pages = Math.Max(1, (list.Count + RegistryPage - 1) / RegistryPage);
        page = Math.Min(page, pages - 1);
        string entries = string.Join(";", list.Skip(page * RegistryPage).Take(RegistryPage).Select(x => string.Join("~", x.FallenId, E(x.Name), E(x.RaceName),
            E(x.ClassName), x.Level, x.IsPlayer ? 1 : 0, x.Created.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture),
            x.Died.ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture), E(x.Cause), E(x.Place), x.Tier, x.Realm, x.Ground, x.Ossuary ? 1 : 0,
            E(x.Title), E(x.Owner), E(Where(x)), x.AchPoints, x.RealmRank, Unix(x.Created), Unix(x.Died))));
        NewClient.Send(p, $"#REGLIST|{ground}|{(graves ? 1 : 0)}|{(day == "" ? "-" : day)}|{page}|{pages}|{list.Count}|{C(name).Replace("|", "")}|{entries}");
    }

    // ---------------------------------------------------------------- visiting

    /// <summary>Where the realm teleporters set you down in each capital (the Teleport table's Camelot / Jordheim /
    /// Tir na Nog): on the ground.</summary>
    public static readonly Dictionary<eRealm, (ushort Region, int X, int Y, int Z, ushort Heading)> CapitalArrival = new()
    {
        [eRealm.Albion] = (10, 36230, 29846, 7970, 11),
        [eRealm.Midgard] = (101, 31986, 27564, 8800, 2048),
        [eRealm.Hibernia] = (201, 30000, 33100, 7921, 3060),
    };

    public static string Visit(GamePlayer p, string where)
    {
        if (where is "home" or "back" or "capital")
        {
            // (owner 2026-12-01: "I fell through the ground in Tir na Nog" - the capital keeper's spot isn't a safe
            // landing; the realm teleporters' own arrival in the capital is)
            if (!CapitalArrival.TryGetValue(p.Realm, out var home))
                return "There is no way back from here.";
            p.MoveTo(home.Region, home.X, home.Y, home.Z, home.Heading);
            return null;
        }
        int kind = where is "vets" or "veterans" or "rvr" or "1" ? 1 : 0;
        if (!Grounds.TryGetValue((p.Realm, kind), out Ground g) || g.Home?.Plaza == null)
            return "That graveyard isn't open.";
        var a = Arrival(g);
        p.MoveTo(a.Region, a.X, a.Y, a.Z, a.Heading);
        p.Out.SendMessage($"You stand in the memorial plaza of the {g.Name}. Speak softly.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
        return null;
    }

    /// <summary>GM: /hc bury [count] [level] [rvr]: test graves (stand-ins) in your realm's grounds.</summary>
    public static string TestBury(GamePlayer p, string[] args)
    {
        int count = args.Length > 0 && int.TryParse(args[0], out int c) ? Math.Clamp(c, 1, 500) : 1;
        int level = args.Length > 1 && int.TryParse(args[1], out int l) ? Math.Clamp(l, 1, 50) : 0;
        bool rvr = args.Any(a => a.Equals("rvr", StringComparison.OrdinalIgnoreCase));
        var rng = new Random();
        string[] causes = ["the small hill cat", "Grubb Bigfist", "the villainous youth", "@fall", "@drown", "unknown causes"];
        for (int i = 0; i < count; i++)
        {
            int lv = level > 0 ? level : rng.Next(1, 51);
            DateTime died = DateTime.UtcNow.AddDays(-rng.Next(0, 400)).AddMinutes(-rng.Next(0, 1440));
            var rec = new DbHardcoreFallen
            {
                Name = $"Testgrave{rng.Next(100000, 999999)}", RaceName = "Briton", ClassName = "Armsman", Level = lv, Realm = (int) p.Realm,
                IsPlayer = rng.Next(5) == 0, Owner = "", Created = died.AddDays(-rng.Next(1, 90)), Died = died,
                Title = "", AchPoints = rng.Next(0, 300), RealmRank = rng.Next(1, 8), Cause = causes[rng.Next(causes.Length)], Place = "the test",
                Rvr = rvr, DeathRegion = p.CurrentRegionID, DeathX = p.X, DeathY = p.Y, DeathZ = p.Z,
            };
            Bury(rec);
        }
        return $"{count} test grave{(count == 1 ? "" : "s")} raised.";
    }
}

/// <summary>A grave: its stone, and who lies under it (interact: the epitaph).</summary>
public class GraveStone : GameStaticItem
{
    public long FallenId;

    public override bool Interact(GamePlayer player)
    {
        if (!base.Interact(player))
            return false;
        Graveyard.Read(player, FallenId);
        return true;
    }

    public override void SaveIntoDatabase()
    {
    }
}

/// <summary>The memorial wall (the fallen under level 10) or the ossuary (the gathered): a book to read.</summary>
public class MemorialWall : GameStaticItem
{
    public eRealm Realm;
    public int Ground;
    public bool IsOssuary;

    public override bool Interact(GamePlayer player)
    {
        if (!base.Interact(player))
            return false;
        Graveyard.SendBook(player, [((int) Realm).ToString(), Ground.ToString()], IsOssuary);
        return true;
    }

    public override void SaveIntoDatabase()
    {
    }
}

/// <summary>A Gravekeeper: in each capital (to the graveyards) and at each graveyard's gate (the other ground, home).</summary>
public class Gravekeeper : GameNPC
{
    public bool AtGate;
    private static readonly List<Gravekeeper> All = [];

    // by each capital's registrar, across from the Oracle (a GM's /hc keeper moves one and keeps it)
    private static readonly Dictionary<eRealm, (ushort Region, int X, int Y, int Z, ushort Heading)> Defaults = new()
    {
        [eRealm.Albion] = (10, 33174, 22370, 8480, 1024),
        [eRealm.Midgard] = (101, 32176, 28138, 8776, 2048),
        [eRealm.Hibernia] = (201, 32652, 31682, 8000, 2048),
    };

    public static (ushort Region, int X, int Y, int Z, ushort Heading) Home(eRealm r)
    {
        var at = Defaults.TryGetValue(r, out var d) ? d : default;
        try
        {
            string saved = DOLDB<DbServerProperty>.SelectObject(DB.Column("Key").IsEqualTo("gravekeeper_" + r))?.Value;
            if (!string.IsNullOrEmpty(saved))
            {
                int[] v = saved.Split(',').Select(s => int.Parse(s, CultureInfo.InvariantCulture)).ToArray();
                if (v.Length == 5)
                    at = ((ushort) v[0], v[1], v[2], v[3], (ushort) v[4]);
            }
        }
        catch
        {
            // (the default)
        }
        return at;
    }

    public static void PlaceAll()
    {
        foreach (eRealm r in Defaults.Keys)
        {
            var at = Home(r);
            Make(r, at.Region, at.X, at.Y, at.Z, at.Heading, false);
        }
    }

    public static Gravekeeper Make(eRealm r, ushort region, int x, int y, int z, ushort heading, bool atGate)
    {
        try
        {
            Region reg = WorldMgr.GetRegion(region);
            if (reg == null)
                return null;
            // dressed as one of the realm's own: a keeper of some kind if the capital has one, else a healer
            GameNPC like = WorldMgr.GetRegion(Home(r).Region)?.Objects?.OfType<GameNPC>()
                .Where(n => n != null && n is not Gravekeeper && n.Realm == r)
                .OrderBy(n => (n.GuildName ?? "").Contains("Keeper") ? 0 : (n.GuildName ?? "").Contains("Healer") ? 1 : 2).FirstOrDefault();
            var k = new Gravekeeper
            {
                Name = "Gravekeeper", GuildName = atGate ? "Keeper of the Dead" : "Keeper of the Graveyards", Realm = r, Level = 50,
                Model = like?.Model ?? 7, Size = like?.Size ?? (byte) 50, CurrentRegionID = region, X = x, Y = y, Z = z, Heading = heading,
                Flags = eFlags.PEACE, LoadedFromScript = true, AtGate = atGate,
            };
            if (like != null && !string.IsNullOrEmpty(like.EquipmentTemplateID))
                k.LoadEquipmentTemplateFromDatabase(like.EquipmentTemplateID);
            if (!k.AddToWorld())
                return null;
            lock (All)
                All.Add(k);
            return k;
        }
        catch (Exception ex)
        {
            DOL.Logging.LoggerManager.Create(typeof(Gravekeeper)).Warn("gravekeeper: " + ex.Message);
            return null;
        }
    }

    public static bool Near(GamePlayer p)
    {
        lock (All)
            return All.Any(k => k.ObjectState == eObjectState.Active && k.CurrentRegionID == p.CurrentRegionID && k.IsWithinRadius(p, 600));
    }

    public static string MoveHere(GamePlayer p)
    {
        Gravekeeper k;
        lock (All)
            k = All.FirstOrDefault(x => !x.AtGate && x.Realm == p.Realm);
        if (k == null)
            return "Your realm has no Gravekeeper in its capital.";
        k.MoveTo(p.CurrentRegionID, p.X, p.Y, p.Z, p.Heading);
        string v = string.Join(",", p.CurrentRegionID, p.X, p.Y, p.Z, p.Heading);
        DbServerProperty row = DOLDB<DbServerProperty>.SelectObject(DB.Column("Key").IsEqualTo("gravekeeper_" + p.Realm));
        if (row == null)
            GameServer.Database.AddObject(new DbServerProperty { Category = "world", Key = "gravekeeper_" + p.Realm, DefaultValue = "", Value = v,
                Description = "Where the realm's Gravekeeper stands in its capital: region,x,y,z,heading." });
        else
        {
            row.Value = v;
            GameServer.Database.SaveObject(row);
        }
        return "The Gravekeeper stands here now.";
    }

    public override bool Interact(GamePlayer player)
    {
        if (!base.Interact(player))
            return false;
        if (Hardcore.IsGhost(player))
        {
            player.Out.SendMessage("The dead can only read the graves.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
            return true;
        }
        if (!Hardcore.On)
        {
            SayTo(player, "The dead here rest easy. There are no graves to keep in this world.");
            return true;
        }
        SayTo(player, AtGate
            ? "Walk softly. Every name here was someone. Read them, if you will, or look in the [registry] - or I can take you [home]."
            : "The fallen of the realm lie in two grounds: the [Field of the Fallen], for those the wilds took, and the [Veterans' Ground], " +
              "for those who fell in the frontiers. I can take you to either. (/hc find <name> searches the graves.)");
        if (NewClient.Is(player))
            NewClient.Send(player, AtGate
                ? "#SMENU|Gravekeeper|The Graveyard Registry=/hc registry|Back to the capital=/hc visit home|To the Field of the Fallen=/hc visit field|To the Veterans' Ground=/hc visit vets|Stay a while="
                : "#SMENU|Gravekeeper|The Graveyard Registry=/hc registry|The Field of the Fallen=/hc visit field|The Veterans' Ground=/hc visit vets|Not now=");
        return true;
    }

    public override bool WhisperReceive(GameLiving source, string str)
    {
        if (!base.WhisperReceive(source, str) || source is not GamePlayer p)
            return false;
        string w = str.ToLowerInvariant();
        if (w.Contains("registry"))
        {
            Graveyard.SendRegistry(p, []);
            return true;
        }
        string said = w.Contains("veteran") ? Hardcore.Command(p, ["hc", "visit", "vets"])
            : w.Contains("field") ? Hardcore.Command(p, ["hc", "visit", "field"])
            : w.Contains("home") ? Hardcore.Command(p, ["hc", "visit", "home"]) : null;
        if (!string.IsNullOrEmpty(said))
            p.Out.SendMessage(said, eChatType.CT_System, eChatLoc.CL_SystemWindow);
        return true;
    }
}
