using DOL.GS.DynamicEvents;
using NUnit.Framework;

namespace DOL.GS.Tests;

/// <summary>Hardcore bots staying alive, and event adds as a challenge rather than a flood (owner 2026-12-02).</summary>
[TestFixture]
public class UT_HardcoreBots
{
    [Test]
    public void EventAdds_OnePerPersonPastFour_CappedAtThree()
    {
        int[] want = { 0, 0, 0, 0, 0, 1, 2, 3, 3, 3, 3 };
        for (int people = 0; people < want.Length; people++)
            Assert.That(StageRuntime.AddsFor(people), Is.EqualTo(want[people]), $"{people} engaged");
        Assert.That(StageRuntime.AddsFor(40), Is.EqualTo(3));
    }

    [Test]
    public void SoloPulls_GreenOnly_BlueFromTenWhenRestedAndAlone()
    {
        Assert.That(HardcoreBotPolicy.SoloMayPull(1, 1, ConColor.YELLOW, 100, false), Is.True, "level 1: its own level (no greens exist)");
        Assert.That(HardcoreBotPolicy.SoloMayPull(1, 2, ConColor.ORANGE, 100, false), Is.False);
        Assert.That(HardcoreBotPolicy.SoloMayPull(3, 2, ConColor.BLUE, 100, false), Is.True, "young: below itself");
        Assert.That(HardcoreBotPolicy.SoloMayPull(3, 3, ConColor.YELLOW, 100, false), Is.False);
        Assert.That(HardcoreBotPolicy.SoloMayPull(7, 5, ConColor.GREEN, 50, true), Is.True, "a green, always");
        Assert.That(HardcoreBotPolicy.SoloMayPull(7, 6, ConColor.BLUE, 100, false), Is.False, "no blue under 10");
        Assert.That(HardcoreBotPolicy.SoloMayPull(12, 11, ConColor.BLUE, 100, false), Is.True);
        Assert.That(HardcoreBotPolicy.SoloMayPull(12, 11, ConColor.BLUE, 80, false), Is.False, "not rested");
        Assert.That(HardcoreBotPolicy.SoloMayPull(12, 11, ConColor.BLUE, 100, true), Is.False, "something else near");
        Assert.That(HardcoreBotPolicy.SoloMayPull(12, 12, ConColor.YELLOW, 100, false), Is.False);
        bool was = MonsterTiers.Enabled;
        try
        {
            MonsterTiers.Enabled = false;                 // (a world without con tiers: by level, as before)
            Assert.That(HardcoreBotPolicy.SoloCampCeiling(1), Is.EqualTo(ConColor.YELLOW));
            Assert.That(HardcoreBotPolicy.SoloCampCeiling(4), Is.EqualTo(ConColor.BLUE));
            Assert.That(HardcoreBotPolicy.SoloCampCeiling(20), Is.EqualTo(ConColor.GREEN));
            MonsterTiers.Enabled = true;                  // with tiers there are greens at every level
            Assert.That(HardcoreBotPolicy.SoloCampCeiling(1), Is.EqualTo(ConColor.GREEN));
            Assert.That(HardcoreBotPolicy.SoloCampCeiling(20), Is.EqualTo(ConColor.GREEN));
        }
        finally { MonsterTiers.Enabled = was; }
    }

    /// <summary>A tiered monster by its tier alone (claude 2026-12-20): a low-level named lieutenant is an orange, never
    /// "below the bot's level".</summary>
    [Test]
    public void SoloPulls_Tiered_ByTierNotLevel()
    {
        Assert.That(HardcoreBotPolicy.SoloMayPull(1, 1, ConColor.GREEN, 60, true, tiered: true), Is.True);
        Assert.That(HardcoreBotPolicy.SoloMayPull(4, 2, ConColor.ORANGE, 100, false, tiered: true), Is.False, "a lieutenant placed low");
        Assert.That(HardcoreBotPolicy.SoloMayPull(3, 1, ConColor.YELLOW, 100, false, tiered: true), Is.False);
        Assert.That(HardcoreBotPolicy.SoloMayPull(5, 1, ConColor.BLUE, 100, false, tiered: true), Is.False, "no blue under 10");
        Assert.That(HardcoreBotPolicy.SoloMayPull(12, 30, ConColor.BLUE, 100, false, tiered: true), Is.True, "its level is only where it was placed");
        Assert.That(HardcoreBotPolicy.SoloMayPull(12, 30, ConColor.BLUE, 90, false, tiered: true), Is.False);
    }

    /// <summary>A world bot's competence (claude 2026-12-21): its Skill, what it has learnt, a little from its level.</summary>
    [Test]
    public void Competence_GrowsWithFights()
    {
        int fresh = AutonomousBotCompetence.Of(50, 0, 1);
        int seasoned = AutonomousBotCompetence.Of(50, 300, 20);
        Assert.That(fresh, Is.InRange(20, 30));
        Assert.That(seasoned, Is.GreaterThan(fresh + 30));
        Assert.That(AutonomousBotCompetence.Of(100, 100000, 50), Is.LessThanOrEqualTo(100));
        Assert.That(AutonomousBotCompetence.Of(90, 0, 1), Is.GreaterThan(AutonomousBotCompetence.Of(10, 0, 1)), "a natural feel for it");
        // a seasoned bot knows a lost fight sooner, a green hand later
        Assert.That(HardcoreBotPolicy.ShouldRun(37, 1, (int)ConColor.GREEN, 75), Is.True);
        Assert.That(HardcoreBotPolicy.ShouldRun(33, 1, (int)ConColor.GREEN, 20), Is.False);
        Assert.That(HardcoreBotPolicy.SoloMayPull(12, 30, ConColor.BLUE, 100, false, tiered: true, competence: 30), Is.False, "not yet");
    }

    [Test]
    public void Mortal_MostSoloGoesToGroups()
    {
        bool was = Hardcore.On;
        try
        {
            Hardcore.On = false;
            Assert.That(AutonomousObjectiveAssignments.MortalShare(0.6, 0.4), Is.EqualTo((0.6, 0.4)));
            Hardcore.On = true;
            (double solo, double group) = AutonomousObjectiveAssignments.MortalShare(0.6, 0.4);
            Assert.That(solo, Is.EqualTo(0.6 * AutonomousObjectiveAssignments.MortalSoloKept).Within(1e-9));
            Assert.That(solo + group, Is.EqualTo(1.0).Within(1e-9));
        }
        finally { Hardcore.On = was; }
    }

    [Test]
    public void Ghost_DoesNothingButWalk()
    {
        bool was = Hardcore.On;
        var p = (GamePlayer) System.Runtime.CompilerServices.RuntimeHelpers.GetUninitializedObject(typeof(GamePlayer));
        var ghosts = (System.Collections.IDictionary) typeof(Hardcore).GetField("Ghosts", System.Reflection.BindingFlags.NonPublic | System.Reflection.BindingFlags.Static).GetValue(null);
        try
        {
            Hardcore.On = true;
            Assert.That(Hardcore.GhostStops(p, tell: false), Is.False, "the living do as they like");
            ghosts[p] = null;
            Assert.That(Hardcore.GhostStops(p, tell: false), Is.True);
            Assert.That(Hardcore.GhostStops(null), Is.False);
            Hardcore.On = false;
            Assert.That(Hardcore.GhostStops(p, tell: false), Is.False, "the Standard world has no ghosts");
        }
        finally
        {
            ghosts.Remove(p);
            Hardcore.On = was;
        }
    }

    [Test]
    public void Events_HardcoreNeedsCompany()
    {
        Assert.That(HardcoreBotPolicy.EventCompanyOk(false, 1, 0), Is.True, "the Standard world: as before");
        Assert.That(HardcoreBotPolicy.EventCompanyOk(true, 1, 0), Is.False);
        Assert.That(HardcoreBotPolicy.EventCompanyOk(true, 1, 1), Is.False);
        Assert.That(HardcoreBotPolicy.EventCompanyOk(true, 1, 2), Is.True);
        Assert.That(HardcoreBotPolicy.EventCompanyOk(true, 3, 0), Is.True, "grouped");
    }

    [Test]
    public void Running_WhenLosing()
    {
        Assert.That(HardcoreBotPolicy.ShouldRun(90, 1, (int)ConColor.GREEN), Is.False);
        Assert.That(HardcoreBotPolicy.ShouldRun(25, 1, (int)ConColor.GREEN), Is.True, "very low");
        Assert.That(HardcoreBotPolicy.ShouldRun(50, 1, (int)ConColor.BLUE), Is.False, "one easy foe at half: fight on");
        Assert.That(HardcoreBotPolicy.ShouldRun(33, 1, (int)ConColor.GREEN), Is.True, "a third left: go");
        Assert.That(HardcoreBotPolicy.ShouldRun(80, 1, (int)ConColor.ORANGE), Is.True, "an orange on it at all");
        Assert.That(HardcoreBotPolicy.ShouldRun(50, 2, (int)ConColor.GREEN), Is.True, "an add joined");
        Assert.That(HardcoreBotPolicy.ShouldRun(55, 1, (int)ConColor.YELLOW), Is.True, "a hard one");
        Assert.That(HardcoreBotPolicy.ShouldRun(80, 3, (int)ConColor.GREEN), Is.True, "three on it");
        Assert.That(HardcoreBotPolicy.ShouldRun(10, 0, (int)ConColor.GREEN), Is.False, "nothing on it");
    }

    [Test]
    public void EventLevels_HardcoreNeedsTheEventsOwnLowest()
    {
        Assert.That(HardcoreBotPolicy.EventLevelOk(1, 3, false), Is.True);
        Assert.That(HardcoreBotPolicy.EventLevelOk(1, 3, true), Is.False);
        Assert.That(HardcoreBotPolicy.EventLevelOk(3, 3, true), Is.True);
    }

    [Test]
    public void Grouping_IsNotPicky_AndPartiesMerge()
    {
        var none = new System.Collections.Generic.List<BotPveGroupRole>();
        Assert.That(AutonomousBotGroupCoordinator.FlexibleRole(eCharacterClass.Warrior, none), Is.EqualTo(BotPveGroupRole.Tank));
        var tanked = new System.Collections.Generic.List<BotPveGroupRole> { BotPveGroupRole.Tank };
        Assert.That(AutonomousBotGroupCoordinator.FlexibleRole(eCharacterClass.Warrior, tanked), Is.Not.EqualTo(BotPveGroupRole.Healer));
        Assert.That(AutonomousBotGroupCoordinator.CanMergePveParties(3, 2, 4, 8), Is.True);
        Assert.That(AutonomousBotGroupCoordinator.CanMergePveParties(5, 4, 4, 8), Is.False);
        Assert.That(AutonomousBotGroupCoordinator.CanMergePveParties(3, 2, 2, 9), Is.False);
        Assert.That(AutonomousJoinRequests.IsJoinRequest("can I join?"), Is.True);
        Assert.That(AutonomousJoinRequests.IsJoinRequest("Room for one more?"), Is.True);
        Assert.That(AutonomousJoinRequests.IsJoinRequest("want to join me?"), Is.False);
        Assert.That(AutonomousJoinRequests.IsJoinRequest("nice weather"), Is.False);
    }

    [TestCase(3, ConColor.GREEN, 1, false, true, 0, true, ExpectedResult = RouteThreatAction.Pull, TestName = "Mortal road: a lone green is fought")]
    [TestCase(3, ConColor.GREEN, 2, false, true, 0, true, ExpectedResult = RouteThreatAction.Detour, TestName = "Mortal road: two greens are gone round")]
    [TestCase(3, ConColor.BLUE, 1, false, true, 0, true, ExpectedResult = RouteThreatAction.Detour, TestName = "Mortal road: a young bot goes round a blue")]
    [TestCase(12, ConColor.BLUE, 1, false, true, 0, true, ExpectedResult = RouteThreatAction.Pull, TestName = "Mortal road: a blue from level 10")]
    [TestCase(12, ConColor.YELLOW, 1, false, false, 0, true, ExpectedResult = RouteThreatAction.Retarget, TestName = "Mortal road: a yellow with no way round ends the camp")]
    [TestCase(12, ConColor.YELLOW, 1, false, false, 0, false, ExpectedResult = RouteThreatAction.Ignore, TestName = "Mortal road: a yellow is never pulled")]
    [TestCase(3, ConColor.GREEN, 2, false, true, 3, false, ExpectedResult = RouteThreatAction.Pull, TestName = "Mortal road: out of choices, a pair of greens is fought")]
    [TestCase(3, ConColor.GREEN, 1, true, false, 0, true, ExpectedResult = RouteThreatAction.Retarget, TestName = "Mortal road: never a boss")]
    [TestCase(30, ConColor.GREY, 5, false, true, 0, true, ExpectedResult = RouteThreatAction.Ignore, TestName = "Mortal road: greys are no threat")]
    public RouteThreatAction MortalRoad(int level, ConColor con, int pack, bool boss, bool detour, int detours, bool mayRetarget) =>
        HardcoreBotPolicy.RoadChoice(level, con, pack, boss, detour, detours, mayRetarget);

    [TestCase(3, ConColor.GREEN, 2, true, ExpectedResult = RouteThreatAction.Pull, TestName = "Standard road: a pair of greens is fought")]
    [TestCase(3, ConColor.BLUE, 1, true, ExpectedResult = RouteThreatAction.Pull, TestName = "Standard road: a blue at any level")]
    [TestCase(3, ConColor.YELLOW, 1, true, ExpectedResult = RouteThreatAction.Detour, TestName = "Standard road: a young bot goes round a yellow")]
    [TestCase(12, ConColor.YELLOW, 1, true, ExpectedResult = RouteThreatAction.Pull, TestName = "Standard road: a yellow from level 5")]
    [TestCase(12, ConColor.BLUE, 3, true, ExpectedResult = RouteThreatAction.Detour, TestName = "Standard road: a pack of blues is gone round")]
    [TestCase(12, ConColor.ORANGE, 1, false, ExpectedResult = RouteThreatAction.Pull, TestName = "Standard road: no way round, an orange is fought")]
    public RouteThreatAction StandardRoad(int level, ConColor con, int pack, bool detour) =>
        HardcoreBotPolicy.RoadChoice(level, con, pack, false, detour, 0, true, mortal: false);

    [Test]
    public void Standard_BreaksOffLater_AndNobodyRunsFromANearlyWonFight()
    {
        for (int health = 5; health <= 100; health += 5)
            for (int foes = 1; foes <= 4; foes++)
                for (int con = (int)ConColor.GREEN; con <= (int)ConColor.PURPLE; con++)
                    if (HardcoreBotPolicy.ShouldRun(health, foes, con, 50, mortal: false))
                        Assert.That(HardcoreBotPolicy.ShouldRun(health, foes, con, 50), Is.True, $"{health}% {foes} foes con {con}");
        Assert.That(HardcoreBotPolicy.ShouldRun(30, 1, (int)ConColor.GREEN, 50, mortal: false), Is.False);
        Assert.That(HardcoreBotPolicy.ShouldRun(10, 1, (int)ConColor.GREEN, 50, mortal: false), Is.True);
        Assert.That(HardcoreBotPolicy.NearlyWon(30, 1, 10), Is.True);
        Assert.That(HardcoreBotPolicy.NearlyWon(30, 2, 10), Is.False);
        Assert.That(HardcoreBotPolicy.NearlyWon(30, 1, 60), Is.False);
    }
}
