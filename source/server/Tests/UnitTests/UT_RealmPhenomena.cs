using System.Linq;
using NUnit.Framework;

namespace DOL.GS.Tests;

/// <summary>Realm phenomena (RealmPhenomena.cs - 2026-11-30): the calendar's wonders come now and then, on the right
/// days (an eclipse only on a new moon, a blood moon on a full one, the northern lights only in the dark half of the
/// year), and every wonder has a Wonders achievement for its realm.</summary>
[TestFixture]
public class UT_RealmPhenomena
{
    private const long Day0 = 1000;                       // (game day numbers: year 2 onward)

    [Test]
    public void Eclipses_OnlyOnNewMoons_AFewAYear()
    {
        var days = Enumerable.Range(0, 730).Select(i => Day0 + i).Where(RealmPhenomena.EclipseDay).ToList();
        Assert.That(days.Count, Is.InRange(3, 16), "eclipses in two years");
        foreach (long d in days)
        {
            double ph = WorldCalendar.MoonPhase(WorldCalendar.UnixAt(d, 12.0));
            Assert.That(System.Math.Min(ph, 1 - ph), Is.LessThan(0.02), $"day {d} is no new moon");
        }
    }

    [Test]
    public void BloodMoons_OnlyOnFullMoons_AFewAYear()
    {
        var nights = Enumerable.Range(0, 730).Select(i => Day0 + i).Where(RealmPhenomena.BloodMoon).ToList();
        Assert.That(nights.Count, Is.InRange(3, 16), "blood moons in two years");
        foreach (long n in nights)
            Assert.That(System.Math.Abs(WorldCalendar.MoonPhase(WorldCalendar.UnixAt(n + 1, 0.0)) - 0.5), Is.LessThan(0.02));
        int full = Enumerable.Range(0, 730).Count(i => RealmPhenomena.FullNight(Day0 + i));
        Assert.That(full, Is.InRange(22, 27), "one full-moon night a month");
    }

    [Test]
    public void NorthernLights_WinterNightsOnly()
    {
        int winter = 0;
        for (long n = Day0; n < Day0 + 730; n++)
        {
            int doy = (int)(n % 365);
            double a = RealmPhenomena.Aurora(n);
            if (doy is >= 120 and < 212)                   // May to July: none
                Assert.That(a, Is.EqualTo(0), $"night {n} (doy {doy})");
            if (a > 0)
            {
                Assert.That(a, Is.InRange(0.55, 1.0));
                if (doy < 59 || doy >= 334)
                    winter++;
            }
        }
        Assert.That(winter, Is.InRange(25, 110), "midwinter aurora nights in two years");
    }

    [Test]
    public void MeteorShowers_MatchTheClient()
    {
        Assert.That(RealmPhenomena.ShowerAt(223), Is.EqualTo(1.0).Within(1e-9), "the Perseids' peak");
        Assert.That(RealmPhenomena.ShowerAt(347), Is.EqualTo(1.1).Within(1e-9), "the Geminids' peak");
        Assert.That(RealmPhenomena.ShowerAt(180), Is.LessThan(0.01));
    }

    [Test]
    public void EveryWonder_HasItsAchievement()
    {
        foreach (var d in RealmPhenomena.All)
        {
            var a = Achievements.All.FirstOrDefault(x => x.Id == "wonder_" + d.Id);
            Assert.That(a, Is.Not.Null, d.Id);
            Assert.That(a.Realm, Is.EqualTo(d.Realm), d.Id);
            Assert.That(a.Cat, Is.EqualTo("Wonders"));
        }
        foreach (int realm in new[] { 1, 2, 3 })
            Assert.That(RealmPhenomena.All.Count(d => d.Realm == realm || d.Realm == 0), Is.EqualTo(7),
                $"realm {realm}: Wonderstruck asks for seven");
    }
}
