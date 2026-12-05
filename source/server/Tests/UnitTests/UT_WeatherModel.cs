using System;
using System.Collections.Generic;
using System.IO;
using NUnit.Framework;

namespace DOL.GS.Tests;

/// <summary>The world calendar and weather (WorldCalendar, WeatherModel - 2026-11-29) must match the client's
/// game/world_clock.gd and game/weather_model.gd exactly: the expected values come from the reference model
/// (claude-work/wx2/model.py; 2026-11-30 claude-work/bf/model.py: less rain, long rains taper off, snow by warmth, a new world's first day clear; 2026-12-03 claude-work/qa/wx: spells wear out, rain owed after a long dry spell) that the client is checked against too.</summary>
[TestFixture]
public class UT_WeatherModel
{
    public record Case(int Zone, double X, double Y, double Unix, int Year, int Doy, int Month, int Day, double Hour,
        double Rise, double Set, double Phase, WeatherModel.Kind Kind, WeatherModel.Kind Prev, WeatherModel.Kind Next,
        bool Severe, int Cells, double[] Cell0);

    public static IEnumerable<Case> Cases()
    {
        Case[] all =
        [
        new(200, 300000.0, 400000.0, 1796014800.0, 0, 333, 10, 30, 6.0, 8.09464, 15.90536, 0.448687, WeatherModel.Kind.Clear, WeatherModel.Kind.Clear, WeatherModel.Kind.Clear, false, 0, new double[] {  }),
        new(205, 1234567.0, 700000.0, 1796166640.0, 1, 15, 0, 16, 16.8, 7.926057, 16.073943, 0.055496, WeatherModel.Kind.Showers, WeatherModel.Kind.Mist, WeatherModel.Kind.Fair, false, 0, new double[] {  }),
        new(102, 50000.0, 30000.0, 1796598800.0, 1, 150, 4, 31, 18.0, 2.855756, 21.144244, 0.62872, WeatherModel.Kind.Mist, WeatherModel.Kind.Mist, WeatherModel.Kind.Fair, false, 2, new double[] { 35183.006, -216987.761, 32988.440, 0.830 }),
        new(12, 800000.0, 600000.0, 1796844080.0, 1, 227, 7, 16, 9.6, 4.782732, 19.217268, 0.224334, WeatherModel.Kind.Fair, WeatherModel.Kind.Fair, WeatherModel.Kind.Clear, false, 0, new double[] {  }),
        new(104, 10.0, 10.0, 1796400240.0, 1, 88, 2, 30, 16.8, 5.448415, 18.551585, 0.527509, WeatherModel.Kind.Fair, WeatherModel.Kind.Clear, WeatherModel.Kind.Thunder, false, 0, new double[] {  }),
        new(208, 640000.0, 540000.0, 1797066000.0, 1, 296, 9, 24, 18.0, 7.122509, 16.877491, 0.572746, WeatherModel.Kind.Clear, WeatherModel.Kind.Mist, WeatherModel.Kind.Clear, false, 0, new double[] {  }),
        new(0, 0.0, 0.0, 1796009800.0, 0, 331, 10, 28, 16.5, 7.944638, 16.055362, 0.395776, WeatherModel.Kind.Clear, WeatherModel.Kind.Clear, WeatherModel.Kind.Clear, false, 0, new double[] {  }),
        new(152, 99999.0, 88888.0, 1797650000.0, 2, 114, 3, 25, 6.0, 4.288353, 19.711647, 0.752779, WeatherModel.Kind.Flurries, WeatherModel.Kind.Flurries, WeatherModel.Kind.Fair, false, 0, new double[] {  }),
        new(107, 450000.0, 250000.0, 1796073200.0, 0, 351, 11, 18, 12.0, 9.065155, 14.934845, 0.066691, WeatherModel.Kind.Showers, WeatherModel.Kind.Fair, WeatherModel.Kind.Showers, false, 0, new double[] {  }),
        new(200, 320000.0, 410000.0, 1796742133.3333333, 1, 195, 6, 15, 13.0, 3.780964, 20.219036, 0.145509, WeatherModel.Kind.Fair, WeatherModel.Kind.Fair, WeatherModel.Kind.Fair, false, 1, new double[] { 429868.608, 484573.792, 35365.881, 0.658 }),
        new(200, 327000.0, 410000.0, 1796745533.3333333, 1, 196, 6, 16, 14.5, 3.804835, 20.195165, 0.181489, WeatherModel.Kind.Thunder, WeatherModel.Kind.Fair, WeatherModel.Kind.Thunder, false, 1, new double[] { 594934.997, 357237.609, 30321.575, 0.893 }),
        new(200, 334000.0, 410000.0, 1796748933.3333333, 1, 197, 6, 17, 16.0, 3.829419, 20.170581, 0.217468, WeatherModel.Kind.Clear, WeatherModel.Kind.Mist, WeatherModel.Kind.Clear, false, 4, new double[] { 164107.422, 504929.522, 22374.187, 0.498 }),
        new(200, 341000.0, 410000.0, 1796752293.3333333, 1, 198, 6, 18, 17.2, 3.854389, 20.145611, 0.253025, WeatherModel.Kind.Clear, WeatherModel.Kind.Fair, WeatherModel.Kind.Clear, false, 3, new double[] { 512557.880, 181532.952, 38844.308, 0.221 }),
        new(201, 200000.0, 300000.0, 1796034600.0, 0, 339, 11, 6, 10.5, 8.185067, 15.814933, 0.658216, WeatherModel.Kind.Blizzard, WeatherModel.Kind.Fair, WeatherModel.Kind.Snow, true, 0, new double[] {  }),
        new(201, 200000.0, 300000.0, 1796090400.0, 0, 356, 11, 23, 21.0, 8.259118, 15.740882, 0.248705, WeatherModel.Kind.Blizzard, WeatherModel.Kind.Mist, WeatherModel.Kind.Overcast, true, 0, new double[] {  }),
        new(201, 200000.0, 300000.0, 1796126400.0, 1, 3, 0, 4, 3.0, 8.158333, 15.841667, 0.629666, WeatherModel.Kind.Blizzard, WeatherModel.Kind.Overcast, WeatherModel.Kind.Blizzard, true, 0, new double[] {  }),
        // (a new world's first day, owner 2026-12-02: the first day of spring - WorldCalendar.FirstDay, 20 March, clear)
        new(200, 300000.0, 300000.0, 1795199600.0, 0, 78, 2, 20, 12.0, 5.924310, 18.075690, 0.822039, WeatherModel.Kind.Clear, WeatherModel.Kind.Clear, WeatherModel.Kind.Clear, false, 0, new double[] {  }),
        new(101, 300000.0, 300000.0, 1795199866.6666667, 0, 78, 2, 20, 14.0, 5.907804, 18.092196, 0.824861, WeatherModel.Kind.Clear, WeatherModel.Kind.Clear, WeatherModel.Kind.Clear, false, 0, new double[] {  }),
        new(12, 300000.0, 300000.0, 1795200666.6666667, 0, 78, 2, 20, 20.0, 5.915375, 18.084625, 0.833327, WeatherModel.Kind.Clear, WeatherModel.Kind.Clear, WeatherModel.Kind.Clear, false, 0, new double[] {  }),
        new(205, 300000.0, 300000.0, 1795200133.3333333, 0, 78, 2, 20, 16.0, 5.918418, 18.081582, 0.827683, WeatherModel.Kind.Clear, WeatherModel.Kind.Clear, WeatherModel.Kind.Clear, false, 0, new double[] {  }),
        ];
        return all;
    }

    [OneTimeSetUp]
    public void FindTable()
    {
        // (the table ships beside the server: runtime/server/weather-climates.json - copied next to the tests)
        string dir = AppContext.BaseDirectory;
        for (int i = 0; i < 8 && dir != null; i++, dir = Path.GetDirectoryName(dir))
        {
            string p = Path.Combine(dir, "runtime", "server", WeatherModel.FileName);
            if (File.Exists(p))
            {
                File.Copy(p, Path.Combine(AppContext.BaseDirectory, WeatherModel.FileName), true);
                return;
            }
        }
        Assert.Fail("weather-climates.json not found above " + AppContext.BaseDirectory);
    }

    [Test]
    public void Hash_IsLowbias32()
    {
        Assert.That(WeatherModel.H32(1), Is.EqualTo(1753845952u));
        Assert.That(WeatherModel.H32(123456789), Is.EqualTo(2834422664u));
    }

    [TestCaseSource(nameof(Cases))]
    public void CalendarAndWeather_MatchTheClient(Case c)
    {
        WorldCalendar.Date d = WorldCalendar.DateOf(c.Unix);
        Assert.That((d.Year, d.Doy, d.Month, d.Day), Is.EqualTo((c.Year, c.Doy, c.Month, c.Day)));
        Assert.That(d.Hour, Is.EqualTo(c.Hour).Within(1e-4));
        double lat = WorldCalendar.Latitude(c.Zone);
        (double rise, double set) = WorldCalendar.Daylight(lat, d.Doy + d.Hour / 24.0);
        Assert.That(rise, Is.EqualTo(c.Rise).Within(1e-4));
        Assert.That(set, Is.EqualTo(c.Set).Within(1e-4));
        Assert.That(WorldCalendar.MoonPhase(c.Unix), Is.EqualTo(c.Phase).Within(1e-4));
        WeatherModel.Weather w = WeatherModel.At(c.Zone, c.X, c.Y, c.Unix);
        Assert.That((w.Kind, w.Prev, w.Next, w.Severe), Is.EqualTo((c.Kind, c.Prev, c.Next, c.Severe)));
        List<WeatherModel.Cell> cells = WeatherModel.CellsNear(c.Zone, c.X, c.Y, c.Unix, 260000.0);
        Assert.That(cells.Count, Is.EqualTo(c.Cells));
        if (c.Cell0.Length == 4)
        {
            Assert.That(cells[0].X, Is.EqualTo(c.Cell0[0]).Within(0.01));
            Assert.That(cells[0].Y, Is.EqualTo(c.Cell0[1]).Within(0.01));
            Assert.That(cells[0].Radius, Is.EqualTo(c.Cell0[2]).Within(0.01));
            Assert.That(cells[0].Strength, Is.EqualTo(c.Cell0[3]).Within(0.002));
        }
    }

    [Test]
    public void Bogs_NeverSnow()
    {
        for (long k = 3_000_000; k < 3_003_000; k++)
            Assert.That(WeatherModel.IsSnowy(WeatherModel.LocalKind(205, k)), Is.False);
    }

    [Test]
    public void Night_FollowsTheSun()
    {
        // midwinter in Hibernia: dark by five in the afternoon; midsummer: still light at eight in the evening (noon is 12:00 by the sun)
        double year = 365 * 86400 / WorldCalendar.Rate;
        double Unix(int doy, double hour) => WorldCalendar.EpochUnix + ((2 * 365 + doy) * 86400.0 + hour * 3600 - WorldCalendar.EpochGameS) / WorldCalendar.Rate;
        Assert.That(WorldCalendar.IsNight(200, Unix(355, 17)), Is.True);
        Assert.That(WorldCalendar.IsNight(200, Unix(172, 20)), Is.False);
        Assert.That(WorldCalendar.IsNight(200, Unix(172, 23.5)), Is.True);
        Assert.That(year, Is.GreaterThan(0));
    }

    [Test]
    public void Rest_GoesToTheNextOne()
    {
        // (owner 2026-11-29: "If you are before noon, and choose dusk, it'll skip time to the next dusk time")
        double now = WorldCalendar.UnixAt(2 * 365 + 100, 9.0);       // 9 AM on day 100
        double lat = WorldCalendar.Latitude(200);
        (double rise, double set) = WorldCalendar.Daylight(lat, 100.5);
        Assert.That(WorldRest.NextHour(now, lat, "noon", out double toNoon), Is.EqualTo(12.0));
        Assert.That(toNoon, Is.EqualTo(3 * 3600 / WorldCalendar.Rate).Within(0.01));
        Assert.That(WorldRest.NextHour(now, lat, "dusk", out double toDusk), Is.EqualTo(set).Within(1e-9));
        Assert.That(WorldCalendar.DateOf(now + toDusk).Doy, Is.EqualTo(100));
        WorldRest.NextHour(now, lat, "dawn", out double toDawn);
        Assert.That(WorldCalendar.DateOf(now + toDawn).Doy, Is.EqualTo(101));
        Assert.That(WorldCalendar.DateOf(now + toDawn).Hour, Is.LessThan(rise + 0.1).And.GreaterThan(rise - 0.1));
        WorldRest.NextHour(now, lat, "midnight", out double toMidnight);
        Assert.That(toMidnight, Is.EqualTo(15 * 3600 / WorldCalendar.Rate).Within(0.01));
        Assert.That(WorldCalendar.DateOf(WorldCalendar.UnixAt(777, 13.25)).Hour, Is.EqualTo(13.25).Within(1e-6));
    }

    // ---- 2026-11-30 (owner: "it rains too much", rain then drizzle then clearing, snow vs rain by temperature, a new world starts clear)

    private static long StepAt(long dayNo, double hour) => (long)Math.Floor(WorldCalendar.UnixAt(dayNo, hour) / 600.0);

    [Test]
    public void NewWorld_FirstDayIsClear()
    {
        for (int reg = 1; reg <= 3; reg++)
            for (long k = StepAt(WorldCalendar.FirstDay, 6); k <= StepAt(WorldCalendar.FirstDay, 23); k++)
                Assert.That(WeatherModel.ChainAt(reg, k), Is.EqualTo(0), $"realm {reg} step {k}");
    }

    [Test]
    public void ClearIsCommonest_AndRainsEndInDrizzleThenClear()
    {
        long k0 = StepAt(400, 0), k1 = StepAt(400 + 365, 0);
        for (int reg = 1; reg <= 3; reg++)
        {
            var n = new int[10];
            int wet = 0, run = 0, longest = 0;
            for (long k = k0; k < k1; k++)
            {
                int s = WeatherModel.ChainAt(reg, k);
                n[s]++;
                if (s is >= 4 and <= 7) { run++; longest = Math.Max(longest, run); wet++; } else run = 0;
                if (s == 9)
                    Assert.That(WeatherModel.ChainAt(reg, k + 1), Is.Not.InRange(4, 7), "a clearing is followed by drier weather");
            }
            for (int i = 1; i < 10; i++)
                Assert.That(n[0], Is.GreaterThan(n[i]), $"realm {reg}: clear the commonest (state {i})");
            Assert.That(wet, Is.LessThan((k1 - k0) * 0.3), $"realm {reg}: wet steps");
            Assert.That(longest, Is.LessThan(16), $"realm {reg}: longest rain");
        }
    }

    [Test]
    public void Snow_GoesByWarmth_ColderAtNight()
    {
        double night = 0, afternoon = 0;
        for (long day = 500; day < 600; day++)
        {
            night += WeatherModel.Warmth(1, StepAt(day, 3.5));
            afternoon += WeatherModel.Warmth(1, StepAt(day, 15.5));
        }
        Assert.That(afternoon / 100, Is.GreaterThan(night / 100 + 0.15));
        // the day's swing is eased: neighbouring steps differ little
        for (long k = StepAt(500, 0); k < StepAt(530, 0); k++)
            Assert.That(Math.Abs(WeatherModel.Warmth(1, k + 1) - WeatherModel.Warmth(1, k)), Is.LessThan(0.35));
    }
}
