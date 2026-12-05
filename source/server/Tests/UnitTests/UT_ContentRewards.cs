using DOL.GS;
using DOL.GS.DynamicEvents;
using DOL.GS.StoryQuests;
using NUnit.Framework;

namespace DOL.UnitTests;

/// <summary>Quests and events (owner 2026-12-03): taken from their level, paying better than grinding, events paying gear.</summary>
[TestFixture]
public class UT_ContentRewards
{
    [Test]
    public void AQuestIsTakenFromItsLevel()
    {
        Assert.That(StoryQuestManager.Gate(new StoryQuestDef { Level = 5, MinLevel = 1 }), Is.EqualTo(5));
        Assert.That(StoryQuestManager.Gate(new StoryQuestDef { Level = 5, MinLevel = 8 }), Is.EqualTo(8));
        Assert.That(StoryQuestManager.Gate(new StoryQuestDef { Level = 58, MinLevel = 1 }), Is.EqualTo(50), "the post-50 stories open at 50");
        Assert.That(StoryQuestManager.Gate(new StoryQuestDef { Level = 0 }), Is.EqualTo(1));
    }

    [Test]
    public void EventsAndQuestsPayBetterThanGrindingAtEveryLevel()
    {
        for (int level = 1; level < 50; level++)
        {
            double perMinute = ContentXp.GrindPerHour(level) / 60.0;
            foreach (double pct in new[] { 8.0, 12, 20, 35 })
            {
                long stage = ContentXp.EventStage(level, pct);
                Assert.That(stage, Is.GreaterThanOrEqualTo(perMinute * pct * ContentXp.StageMinutesPerPct * 2 - 1), $"L{level} stage {pct}%");
                Assert.That(stage, Is.GreaterThanOrEqualTo(ContentXp.LevelXp(level) * pct / 100 - 1), $"L{level}: never less than before");
            }
            foreach (double pct in new[] { 50.0, 70, 100 })
            {
                long quest = ContentXp.Quest(level, pct);
                Assert.That(quest, Is.GreaterThanOrEqualTo(perMinute * pct * ContentXp.QuestMinutesPerPct * 1.5 - 1), $"L{level} quest {pct}%");
                Assert.That(quest, Is.GreaterThanOrEqualTo(ContentXp.LevelXp(level) * pct / 100 - 1), $"L{level}: never less than before");
            }
        }
        Assert.That(ContentXp.EventStage(50, 20), Is.EqualTo(0), "no experience at 50");
    }

    [Test]
    public void ALowLevelStageIsWorthMoreThanTwoMonsters()
    {
        // (the complaint: a level-4 cull stage paid 12% of a level, about two monsters)
        Assert.That(ContentXp.EventStage(4, 12) / (double) ContentXp.MonsterXp(4), Is.GreaterThan(10));
    }

    [Test]
    public void AnEventsChestPaysByMedal()
    {
        // (owner 2026-12-03: an event won sets out a chest - gear for everyone with a share, Fine at least, better for gold)
        var gold = TreasureChests.RewardRoll(30, 3);
        var silver = TreasureChests.RewardRoll(30, 2);
        var bronze = TreasureChests.RewardRoll(30, 1);
        foreach (var r in new[] { gold, silver, bronze })
        {
            Assert.That(r.Floor, Is.GreaterThanOrEqualTo(LootOverhaul.Tier.Fine), "never shoddy");
            Assert.That(r.CoinXp, Is.False, "the stage paid its coin and experience already");
            Assert.That(r.PotionPct, Is.GreaterThan(0));
        }
        Assert.That(gold.ExtraRolls, Is.GreaterThan(silver.ExtraRolls));
        Assert.That(silver.ExtraRolls, Is.GreaterThan(bronze.ExtraRolls));
        Assert.That(gold.SecondPct, Is.GreaterThan(0));
    }
}
