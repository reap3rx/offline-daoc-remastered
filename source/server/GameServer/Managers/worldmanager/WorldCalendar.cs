using System;
using System.IO;
using System.Text.Json;
using DOL.Database;
using DOL.Events;

namespace DOL.GS;

/// <summary>
/// The world's calendar and clock (owner 2026-11-29: a true 365-day year, real day lengths): the server's half of the
/// client's game/world_clock.gd - worked out alike from the real clock and the same table (weather-climates.json), so
/// the date and the hour are the same everywhere and carry on across restarts. A game day is 53 min 20 s of real time
/// (27 times as fast); the sun rises and sets as it does at the realm's latitude through the year.
/// </summary>
public static class WorldCalendar
{
    private static readonly object Sync = new();
    private static bool _loaded;
    public static double EpochUnix = 1796014800;
    public static double EpochGameS = 28792800;
    public static double Rate = 27;
    public static double FrontUnitsS = 60;
    public static double Synodic = 29.530588;
    public static double NewMoonDay = 320;
    private static double _latAlb = 52, _latMid = 60, _latHib = 53.5, _latOther = 53;
    private static readonly int[] MonthDays = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
    private const double Obl = 0.40910517666747087;

    /// <summary>How far the world's clock runs ahead of the real one, in real seconds (owner 2026-11-29: resting at a
    /// campfire "would fade out the screen to black for about 5 seconds, and then adjust the time"; a GM's /time). The
    /// whole world moves together - the date, the sun and moon, the weather and its storms - on the server and in the
    /// client alike (sent as "#WCLK|seconds"). Kept in the database (ServerProperty world_clock_offset), so it goes with
    /// the cloud save and carries on across restarts.</summary>
    public static double OffsetS;
    private const string OffsetKey = "world_clock_offset";
    private const string FreshKey = "world_fresh";

    /// <summary>The day a brand new world begins (owner 2026-12-02: "when they're reset (or a brand new install) I'd like
    /// them to start an early Spring month in game ... a good first impression, and winter isn't that"): the first day of
    /// spring, the equinox (world_clock.gd SEASON_DAYS), 21 March of Year 1. The weather keeps that day and the week
    /// before it clear (WeatherModel / weather_model.gd).</summary>
    public const int FirstDay = 78;

    public readonly record struct Date(int Year, int Doy, int Month, int Day, double Hour, long DayNo, int Weekday);

    internal static JsonDocument Table { get; private set; }

    internal static void Load()
    {
        if (_loaded)
            return;
        lock (Sync)
        {
            if (_loaded)
                return;
            try
            {
                string path = Path.Combine(AppContext.BaseDirectory, WeatherModel.FileName);
                if (!File.Exists(path))
                    path = Path.Combine(Environment.CurrentDirectory, WeatherModel.FileName);
                if (File.Exists(path))
                {
                    Table = JsonDocument.Parse(File.ReadAllText(path));
                    JsonElement c = Table.RootElement.GetProperty("clock");
                    EpochUnix = c.GetProperty("epoch_unix").GetDouble();
                    EpochGameS = c.GetProperty("epoch_game_s").GetDouble();
                    Rate = c.GetProperty("rate").GetDouble();
                    FrontUnitsS = c.GetProperty("front_units_s").GetDouble();
                    Synodic = c.GetProperty("synodic").GetDouble();
                    NewMoonDay = c.GetProperty("new_moon_day").GetDouble();
                    JsonElement l = c.GetProperty("lat");
                    _latAlb = l.GetProperty("alb").GetDouble();
                    _latMid = l.GetProperty("mid").GetDouble();
                    _latHib = l.GetProperty("hib").GetDouble();
                    _latOther = l.GetProperty("other").GetDouble();
                }
            }
            catch (Exception e)
            {
                DOL.Logging.LoggerManager.Create(typeof(WorldCalendar)).Warn("weather-climates.json: " + e.Message);
            }
            _loaded = true;
        }
    }

    /// <summary>The real clock, in Unix seconds.</summary>
    public static double RealNow => (DateTime.UtcNow - DateTime.UnixEpoch).TotalSeconds;

    /// <summary>The world's clock (the real one plus <see cref="OffsetS"/>): what the calendar, the sky and the weather run on.</summary>
    public static double UnixNow => RealNow + OffsetS;

    public static double GameS(double unix)
    {
        Load();
        return EpochGameS + (unix - EpochUnix) * Rate;
    }

    /// <summary>The world's Unix time at an hour of a day of the calendar (the inverse of <see cref="DateOf"/>).</summary>
    public static double UnixAt(long dayNo, double hour) => EpochUnix + (dayNo * 86400.0 + hour * 3600.0 - EpochGameS) / Rate;

    // ---------------------------------------------------------------- moving the clock (resting, a GM's /time)

    [GameServerStartedEvent]
    public static void OnServerStarted(DOLEvent e, object sender, EventArgs args)
    {
        try
        {
            string v = DOLDB<DbServerProperty>.SelectObject(DB.Column("Key").IsEqualTo(OffsetKey))?.Value;
            if (double.TryParse(v, System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out double off))
                OffsetS = off;
            // a brand new world (the launcher's RESET SERVER, a new Hardcore world, a new install): its first start is noon
            // on the first day of spring, Year 1, and the weather model keeps that first day clear (owner 2026-11-30, 2026-12-02)
            DbServerProperty fresh = DOLDB<DbServerProperty>.SelectObject(DB.Column("Key").IsEqualTo(FreshKey));
            if (fresh != null && fresh.Value == "1")
            {
                OffsetS = UnixAt(FirstDay, 12.0) - RealNow;
                Save();
                fresh.Value = "0";
                GameServer.Database.SaveObject(fresh);
            }
        }
        catch (Exception exception)
        {
            DOL.Logging.LoggerManager.Create(typeof(WorldCalendar)).Warn("world clock offset: " + exception.Message);
        }
        GameEventMgr.AddHandler(GamePlayerEvent.GameEntered, OnEntered);
    }

    private static void OnEntered(DOLEvent e, object sender, EventArgs args)
    {
        if (sender is GamePlayer p)
            SendClock(p);
    }

    public static void SendClock(GamePlayer p) =>
        NewClient.Send(p, "#WCLK|" + OffsetS.ToString("R", System.Globalization.CultureInfo.InvariantCulture));

    /// <summary>The world's clock moved on (or back) by <paramref name="realSeconds"/>: saved, and every player's client
    /// told - unless <paramref name="tellClients"/> is false (resting tells its own client with the fade).</summary>
    public static void Advance(double realSeconds, bool tellClients = true)
    {
        OffsetS += realSeconds;
        Save();
        if (!tellClients)
            return;
        foreach (GamePlayer p in ClientService.Instance.GetPlayers<object>(Everyone))
            SendClock(p);

        static bool Everyone(GamePlayer player, object unused) => true;
    }

    /// <summary>A GM's /time: the clock moved to that time of day (a fraction of the day), today.</summary>
    public static void SetTimeOfDay(double dayFraction)
    {
        Date d = DateOf(UnixNow);
        double target = UnixAt(d.DayNo, Math.Clamp(dayFraction, 0.0, 1.0) * 24.0);
        Advance(target - UnixNow);
    }

    private static void Save()
    {
        try
        {
            string v = OffsetS.ToString("R", System.Globalization.CultureInfo.InvariantCulture);
            DbServerProperty row = DOLDB<DbServerProperty>.SelectObject(DB.Column("Key").IsEqualTo(OffsetKey));
            if (row == null)
            {
                row = new DbServerProperty
                {
                    Category = "world", Key = OffsetKey, DefaultValue = "0", Value = v,
                    Description = "How far the world's clock runs ahead of the real one, in real seconds (resting at a campfire, a GM's /time).",
                };
                GameServer.Database.AddObject(row);
            }
            else
            {
                row.Value = v;
                GameServer.Database.SaveObject(row);
            }
        }
        catch (Exception exception)
        {
            DOL.Logging.LoggerManager.Create(typeof(WorldCalendar)).Warn("world clock offset not saved: " + exception.Message);
        }
    }

    public static Date DateOf(double unix)
    {
        double g = GameS(unix);
        long day = (long)Math.Floor(g / 86400.0);
        long year = (long)Math.Floor(day / 365.0);
        int doy = (int)(day - year * 365);
        int m = 0, d = doy;
        while (d >= MonthDays[m])
        {
            d -= MonthDays[m];
            m++;
        }
        return new Date((int)year, doy, m, d + 1, (g - day * 86400.0) / 3600.0, day, (int)(((day % 7) + 7) % 7));
    }

    /// <summary>Milliseconds into the game day (WorldMgr.GetCurrentGameTime).</summary>
    public static uint TimeOfDayMs(double unix)
    {
        double g = GameS(unix);
        double tod = g - Math.Floor(g / 86400.0) * 86400.0;
        return (uint)Math.Min(86_399_999.0, tod * 1000.0);
    }

    /// <summary>The latitude of a region or zone's realm: Albion below 100, Midgard to 179, Hibernia to 249.</summary>
    public static double Latitude(int id)
    {
        Load();
        return id < 100 ? _latAlb : id < 180 ? _latMid : id < 250 ? _latHib : _latOther;
    }

    public static double Declination(double doyF) => Math.Asin(Math.Sin(Obl) * Math.Sin(2 * Math.PI * (doyF - 79.0) / 365.0));

    /// <summary>Sunrise and sunset clock hours at a latitude on a day.</summary>
    public static (double Rise, double Set) Daylight(double latDeg, double doyF)
    {
        double phi = latDeg * Math.PI / 180.0;
        double dec = Declination(doyF);
        double c = (Math.Sin(-0.833 * Math.PI / 180.0) - Math.Sin(phi) * Math.Sin(dec)) / (Math.Cos(phi) * Math.Cos(dec));
        double h0 = Math.Acos(Math.Clamp(c, -1.0, 1.0)) * 180.0 / Math.PI / 15.0;
        return (12.0 - h0, 12.0 + h0);
    }

    /// <summary>Night: the sun below the horizon where this region is (its realm's latitude), today.</summary>
    public static bool IsNight(int regionId, double unix)
    {
        Date d = DateOf(unix);
        (double rise, double set) = Daylight(Latitude(regionId), d.Doy + d.Hour / 24.0);
        return d.Hour < rise || d.Hour >= set;
    }

    public static double MoonPhase(double unix)
    {
        double x = (GameS(unix) / 86400.0 - NewMoonDay) / Synodic;
        return x - Math.Floor(x);
    }
}
