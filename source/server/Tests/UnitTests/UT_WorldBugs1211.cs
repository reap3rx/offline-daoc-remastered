using System;
using System.IO;
using System.Linq;
using System.Reflection;
using DOL.GS;
using DOL.GS.DynamicEvents;
using DOL.GS.StoryQuests;
using Newtonsoft.Json;
using NUnit.Framework;

namespace DOL.UnitTests;

/// <summary>(claude 2026-12-11, bug doc) Captured towns, the place's monsters after an event, breadcrumb quests' XP.</summary>
[TestFixture]
public class UT_WorldBugs1211
{
    static Assembly Asm => typeof(ZoneSiege).Assembly;

    static string Text(string name)
    {
        using Stream s = Asm.GetManifestResourceStream(name);
        Assert.That(s, Is.Not.Null, name);
        using var r = new StreamReader(s);
        return r.ReadToEnd();
    }

    [Test]
    public void TheSiabraHoldBasarItselfNotTheRiver()
    {
        var events = JsonConvert.DeserializeObject<ZoneEventsDef>(Text("DynamicEvents.zone207_connacht.json"));
        StageDef hold = events.Chains.Single(c => c.Id == "connacht_river_siabra").Stages.Single(s => s.Type == "occupy");
        // Basar's middle (its merchants and guard tower) is about (1297, 671); the river runs at x 1195-1230
        double d = Math.Sqrt(Math.Pow(hold.Center[0] - 1297, 2) + Math.Pow(hold.Center[1] - 671, 2));
        Assert.That(d, Is.LessThan(15), "the hold is in the town");
        Assert.That(hold.Center[0] - hold.Radius * 0.8, Is.GreaterThan(1235), "the garrison's posts stay out of the river");
        Assert.That(hold.Boss.Pos[0], Is.GreaterThan(1235));
    }

    [Test]
    public void APlacesMonstersWaitForTheGroundToBeLeft()
    {
        Assert.That(ChainRuntime.ReturnUnits(60 * 40), Is.EqualTo((60 + 40) * 40));
        Assert.That(ChainRuntime.ReturnQuietMs, Is.GreaterThanOrEqualTo(10_000));
    }

    [Test]
    public void BreadcrumbQuestsPayNextToNothing()
    {
        Assert.That(ContentXp.IsBreadcrumb(new[] { "talk" }), Is.True);
        Assert.That(ContentXp.IsBreadcrumb(new[] { "reach", "talk" }), Is.True);
        Assert.That(ContentXp.IsBreadcrumb(new[] { "talk", "kill", "talk" }), Is.False);
        Assert.That(ContentXp.IsBreadcrumb(new[] { "talk", "encounter" }), Is.False);
        Assert.That(ContentXp.IsBreadcrumb(Array.Empty<string>()), Is.False);
        for (int level = 1; level < 50; level++)
        {
            long crumb = ContentXp.StoryQuest(level, 60, new[] { "talk", "talk" });
            Assert.That(crumb, Is.LessThanOrEqualTo(ContentXp.MonsterXp(level)), $"L{level}: a monster's worth at most");
            Assert.That(ContentXp.StoryQuest(level, 60, new[] { "talk", "kill" }), Is.EqualTo(ContentXp.Quest(level, 60)), $"L{level}: a real quest pays as before");
        }
        Assert.That(ContentXp.StoryQuest(50, 60, new[] { "talk" }), Is.EqualTo(0));
    }

    [Test]
    public void TheCriersWordIsABreadcrumb()
    {
        var file = JsonConvert.DeserializeObject<StoryFileDef>(Text("StoryQuests.hib_lough_derg.json"));
        var words = file.Quests.Where(q => q.Id.StartsWith("word_")).ToList();
        Assert.That(words, Is.Not.Empty);
        foreach (StoryQuestDef q in words)
            Assert.That(ContentXp.IsBreadcrumb(q.Steps.Select(s => s.Type)), Is.True, q.Id);
    }
}
