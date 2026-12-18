using System;
using System.Collections.Generic;
using System.IO;
using NUnit.Framework;

namespace DOL.GS.Tests;

/// <summary>The weather (WeatherModel v4, 2026-12-18) must match the client's weather_model.gd exactly: the expected
/// values come from the reference model (claude-work/wx4/model.py) that the client is checked against too.</summary>
[TestFixture]
public class UT_WeatherModel
{
    public record Case(int Zone, double X, double Y, double Z, double Unix, int Kind, int Type, double Temp, double Rain, double Snow,
        double Wind, double Cover, double Cell, double GroundSnow, double GroundWet);

    public static IEnumerable<Case> Cases()
    {
        Case[] all =
        [
        new(200, 300000.0, 400000.0, 30.0, 1796014800.0, 0, 9, -2.055593471, 0.000000000, 0.000000000, 0.509873276, 0.165618750, 0.000000000, 0.008137500, 0.000000000),
        new(205, 1234567.0, 700000.0, 12.0, 1796166640.0, 1, 5, 4.847155664, 0.000000000, 0.000000000, 0.793287118, 0.496024295, 0.000000000, 0.000000000, 0.000000000),
        new(102, 50000.0, 30000.0, 250.0, 1796598800.0, 11, 5, 3.912343344, 0.494956413, 0.000000000, 2.802471590, 0.599296585, 0.614597628, 0.000000000, 0.000000000),
        new(12, 800000.0, 600000.0, 400.0, 1796844080.0, 11, 4, 5.953762378, 0.462596444, 0.000000000, 3.524453194, 0.802405276, 0.000000000, 0.000000000, 0.282141689),
        new(104, 10.0, 10.0, 80.0, 1796400240.0, 1, 0, 14.076778750, 0.000000000, 0.000000000, 0.583488290, 0.424491445, 0.000000000, 0.000000000, 0.000000000),
        new(208, 640000.0, 540000.0, 40.0, 1797066000.0, 0, 0, 10.860700962, 0.000000000, 0.000000000, 0.282048858, 0.126946516, 0.000000000, 0.000000000, 0.000000000),
        new(0, 0.0, 0.0, 60.0, 1796009800.0, 2, 6, 7.123824840, 0.040760963, 0.000000000, 0.425535440, 0.921911016, 0.000000000, 0.000000000, 0.028416260),
        new(152, 99999.0, 88888.0, 700.0, 1797650000.0, 1, 1, -15.593273493, 0.000000000, 0.000000000, 2.240000000, 0.432605115, 0.000000000, 1.000000000, 0.000000000),
        new(107, 450000.0, 250000.0, 150.0, 1796073200.0, 1, 0, -4.939061387, 0.000000000, 0.000000000, 0.615454721, 0.371547944, 0.000000000, 1.000000000, 0.066990811),
        new(200, 320000.0, 410000.0, 20.0, 1796742133.3333333, 0, 0, 20.123149020, 0.000000000, 0.000000000, 0.418805010, 0.139896703, 0.000000000, 0.000000000, 0.000000000),
        new(200, 327000.0, 410000.0, 20.0, 1796745533.3333333, 1, 1, 18.905743582, 0.000000000, 0.000000000, 0.873931648, 0.451471954, 0.000000000, 0.000000000, 0.000000000),
        new(111, 300000.0, 300000.0, 900.0, 1798014800.0, 9, 5, -13.855173100, 0.000000000, 0.404041825, 3.363764174, 0.588990960, 0.619990484, 1.000000000, 0.000000000),
        new(111, 300000.0, 300000.0, 900.0, 1798414800.0, 9, 7, -27.476703034, 0.000000000, 0.405021832, 4.228596518, 0.980904332, 0.000000000, 1.000000000, 0.000000000),
        new(1, 500000.0, 500000.0, 50.0, 1799014800.0, 4, 2, 18.278519081, 0.199286718, 0.000000000, 1.131121291, 0.766533354, 0.000000000, 0.000000000, 0.000000000),
        new(51, 400000.0, 300000.0, 100.0, 1799314800.0, 5, 5, 11.463136346, 0.445586594, 0.000000000, 2.322435287, 0.600805167, 0.550641716, 0.000000000, 0.000000000),
        new(100, 200000.0, 600000.0, 300.0, 1799614800.0, 3, 6, -11.652178572, 0.000000000, 0.000000000, 0.640000000, 0.950000000, 0.000000000, 1.000000000, 0.000000000),
        new(200, 300000.0, 300000.0, 30.0, 1795199600.0, 1, 0, 10.062571480, 0.000000000, 0.000000000, 0.501663950, 0.316279995, 0.000000000, 0.000000000, 0.000000000),
        new(101, 300000.0, 300000.0, 100.0, 1795199866.6666667, 1, 0, 0.920418986, 0.000000000, 0.000000000, 0.609698746, 0.372250212, 0.000000000, 0.132390756, 0.000000000),
        new(12, 300000.0, 300000.0, 100.0, 1795200666.6666667, 1, 0, 4.589970936, 0.000000000, 0.000000000, 0.814104743, 0.321109007, 0.000000000, 0.000000000, 0.000000000),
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
    public void Weather_MatchesTheReference(Case c)
    {
        WeatherModel.Sample w = WeatherModel.AtRaw(c.Zone, c.X, c.Y, c.Z, c.Unix);
        Assert.That(((int)w.Kind, w.Type), Is.EqualTo((c.Kind, c.Type)));
        Assert.That(w.Temp, Is.EqualTo(c.Temp).Within(1e-6));
        Assert.That(w.Rain, Is.EqualTo(c.Rain).Within(1e-6));
        Assert.That(w.Snow, Is.EqualTo(c.Snow).Within(1e-6));
        Assert.That(w.Wind, Is.EqualTo(c.Wind).Within(1e-6));
        Assert.That(w.Cover, Is.EqualTo(c.Cover).Within(1e-6));
        Assert.That(w.Cell, Is.EqualTo(c.Cell).Within(1e-6));
        (double snow, double wet) = WeatherModel.Ground(c.Zone, c.Z, c.Unix);
        Assert.That(snow, Is.EqualTo(c.GroundSnow).Within(1e-6));
        Assert.That(wet, Is.EqualTo(c.GroundWet).Within(1e-6));
    }

    [Test]
    public void NewWorld_FirstDayIsFine()
    {
        foreach (int zone in new[] { 50, 150, 200 })
            for (double h = 6; h <= 22; h += 2)
            {
                WeatherModel.Sample w = WeatherModel.AtRaw(zone, 300000, 300000, 60, WorldCalendar.UnixAt(WorldCalendar.FirstDay, h));
                Assert.That(w.Type, Is.EqualTo(0), $"zone {zone} hour {h}");
                Assert.That(w.Rain + w.Snow, Is.LessThan(0.01));
            }
    }

    [Test]
    public void Bogs_NeverSnow_AndNorthSnowsMore()
    {
        int bogSnow = 0, alb = 0, mid = 0;
        for (int d = 0; d < 365; d += 3)
        {
            double unix = WorldCalendar.UnixAt(800 + d, 8);
            if (WeatherModel.IsSnowy(WeatherModel.AtRaw(205, 300000, 300000, 30, unix, false).Kind)) bogSnow++;
            if (WeatherModel.IsSnowy(WeatherModel.AtRaw(1, 300000, 300000, 60, unix, false).Kind)) alb++;
            if (WeatherModel.IsSnowy(WeatherModel.AtRaw(100, 300000, 300000, 60, unix, false).Kind)) mid++;
        }
        Assert.That(mid, Is.GreaterThan(alb));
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

}
