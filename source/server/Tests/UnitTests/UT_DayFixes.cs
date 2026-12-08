using System;
using System.Linq;
using DOL.Database;
using DOL.GS;
using DOL.GS.StoryQuests;
using NUnit.Framework;

namespace DOL.UnitTests;

/// <summary>The list from the 2026-12-08 playtest: every zone file loads (two had been skipped whole), props keep out of
/// what already stands there, and the rest of the day's fixes.</summary>
[TestFixture]
public class UT_DayFixes
{
    [Test]
    public void EveryZoneFileLoads()
    {
        // (a site written "13200.0" threw in GetInt32 and Lough Derg and Vale of Mularn were built from nothing - owner
        // 2026-12-08: "The cart actually didn't spawn when i got to that step")
        Assert.That(ZoneBuilds.Unreadable(), Is.Empty);
    }

    [Test]
    public void APieceKeepsOutOfWhatStandsThere()
    {
        ZoneProps.GroundAt flat = (x, y) => 100.0;
        // the spot itself is level, but a tent stands on it: the cart goes beside it, clear of the tent's room
        Func<double, double, bool> clear = (x, y) => x * x + y * y >= 360.0 * 360.0;
        var spot = ZoneProps.LevelSpot(flat, 0, 0, 100, 0.17, 480, 60, clear);
        Assert.That(spot, Is.Not.Null);
        Assert.That(Math.Sqrt(spot.Value.X * spot.Value.X + spot.Value.Y * spot.Value.Y), Is.GreaterThanOrEqualTo(360));
        Assert.That(Math.Sqrt(spot.Value.X * spot.Value.X + spot.Value.Y * spot.Value.Y), Is.LessThan(480), "the nearest clear ring");
        // nothing in the way: where the set put it
        Assert.That(ZoneProps.LevelSpot(flat, 10, 20, 100, 0.17, 480, 60, (x, y) => true), Is.EqualTo((10.0, 20.0)));
        Assert.That(ZoneProps.Big(ZoneProps.Cart) && ZoneProps.Big(ZoneProps.TentRound) && !ZoneProps.Big(ZoneProps.Sack), Is.True);
    }

    [Test]
    public void ABlowKnocksTheChannelBackByHowHardItWas()
    {
        Assert.That(ChannelCasting.Knockback(0, 1000), Is.EqualTo(0), "missed or absorbed: nothing lost");
        Assert.That(ChannelCasting.Knockback(10, 1000), Is.EqualTo(0.2).Within(1e-9), "a light blow: 20%");
        Assert.That(ChannelCasting.Knockback(20, 1000), Is.EqualTo(0.2).Within(1e-9));
        Assert.That(ChannelCasting.Knockback(110, 1000), Is.EqualTo(0.5).Within(1e-9), "half way between");
        Assert.That(ChannelCasting.Knockback(200, 1000), Is.EqualTo(0.8).Within(1e-9), "a heavy blow: 80%");
        Assert.That(ChannelCasting.Knockback(900, 1000), Is.EqualTo(0.8).Within(1e-9), "never more");
    }

    [Test]
    public void HealsAreChannelled_NotHotsOrCures()
    {
        Spell Of(string type) => new(new DbSpell { SpellID = 1, Name = type, Type = type, CastTime = 3, Target = "Realm" }, 1);
        Assert.That(ChannelCasting.IsChannelledHeal(Of("Heal")), Is.True);
        Assert.That(ChannelCasting.IsChannelledHeal(Of("SpreadHeal")), Is.True);
        Assert.That(ChannelCasting.IsChannelledHeal(Of("HealOverTime")), Is.False);
        Assert.That(ChannelCasting.IsChannelledHeal(Of("CurePoison")), Is.False);
    }

    [Test]
    public void TheStaffCounterSnareIsStrong_TheRootHoldsASecond()
    {
        Assert.That(CasterCounter.SnarePercent, Is.EqualTo(80));
        Assert.That(CasterCounter.DurationSeconds, Is.EqualTo(5));
        Assert.That(CasterCounter.RootHoldsMs, Is.EqualTo(1000));
    }

    [Test]
    public void SpellsGetALiftMostAtTheLowLevels()
    {
        Assert.That(MonsterTiers.SpellLift.Length, Is.EqualTo(MonsterTiers.CurveLevels.Length));
        Assert.That(MonsterTiers.SpellLift[0], Is.EqualTo(1.30));
        Assert.That(MonsterTiers.SpellLift.All(v => v >= 1.10 && v <= 1.30), Is.True, "at least 10%, never the 2026-11-19 overshoot");
        for (int i = 1; i < MonsterTiers.SpellLift.Length; i++)
            Assert.That(MonsterTiers.SpellLift[i], Is.LessThanOrEqualTo(MonsterTiers.SpellLift[i - 1]), "most at the low levels");
    }

    [Test]
    public void NoStyleIsFromTheFrontButTheStealthOpener()
    {
        // (owner 2026-12-08: Havoc from the side, Dual Shadows from behind, Frontal Assault an anytime sweep, Brace after
        // a parry - "as a polearm you cannot block since it's a two handed weapon")
        Assert.That(StyleRework.FrontMoves.Values.Any(m => m.Open == 2 && m.Value == 2), Is.False);
        Assert.That(StyleRework.FrontMoves[((int) eCharacterClass.Warrior, 186)], Is.EqualTo((2, 1, 0)), "Havoc: from the side");
        Assert.That(StyleRework.FrontMoves[((int) eCharacterClass.Infiltrator, 130)], Is.EqualTo((2, 0, 0)), "Dual Shadows: from behind");
        Assert.That(StyleRework.FrontMoves[((int) eCharacterClass.Hero, 298)], Is.EqualTo((0, 0, 0)), "Frontal Assault: anytime");
        Assert.That(StyleRework.FrontMoves[((int) eCharacterClass.Armsman, 88)], Is.EqualTo((1, 0, 3)), "Brace: after a parry");
        Assert.That(StyleRework.FrontMoves.Keys.Count(k => k.Id == 186), Is.EqualTo(6), "every Axe class");
    }

    [Test]
    public void GroupFormationsGoFourDeep_SpreadStaysBehind()
    {
        // (owner 2026-12-08) column: members 2-4 behind you, the 5th at your left, 6-8 behind them
        var F = PlayerPartyOrders.Formation.Column;
        Assert.That(PlayerPartyOrders.Place(F, 0), Is.EqualTo((110.0, 0.0)), "2nd: behind you");
        Assert.That(PlayerPartyOrders.Place(F, 2), Is.EqualTo((330.0, 0.0)), "4th: three back");
        Assert.That(PlayerPartyOrders.Place(F, 3), Is.EqualTo((0.0, 100.0)), "5th: at your left");
        Assert.That(PlayerPartyOrders.Place(F, 6), Is.EqualTo((330.0, 100.0)), "8th: behind the 5th");
        // line: the 2nd at your left, the 5th behind you, 6-8 to its left
        F = PlayerPartyOrders.Formation.Line;
        Assert.That(PlayerPartyOrders.Place(F, 0), Is.EqualTo((0.0, 100.0)), "2nd: at your left");
        Assert.That(PlayerPartyOrders.Place(F, 3), Is.EqualTo((110.0, 0.0)), "5th: behind you");
        Assert.That(PlayerPartyOrders.Place(F, 6), Is.EqualTo((110.0, 300.0)), "8th: left of the 5th");
        // spread: everyone behind you (never round you), no two on top of each other
        var spots = Enumerable.Range(0, 7).Select(i => PlayerPartyOrders.Place(PlayerPartyOrders.Formation.Spread, i)).ToList();
        Assert.That(spots.All(s => s.Back > 60), Is.True, "behind the player");
        for (int a = 0; a < spots.Count; a++)
            for (int b = a + 1; b < spots.Count; b++)
                Assert.That(Math.Sqrt(Math.Pow(spots[a].Back - spots[b].Back, 2) + Math.Pow(spots[a].Left - spots[b].Left, 2)),
                    Is.GreaterThan(70), $"{a} and {b} apart");
    }

    [Test]
    public void TheGrainStoreLockNamesItsStory()
    {
        var l = BuildLocks.All.Single(x => x.Quest == "short_measures");
        Assert.That(l.Zone, Is.EqualTo(200));
        Assert.That(l.Words, Does.Not.Contain("|").And.Not.Contain(";"));
    }
}
