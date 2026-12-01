using System.Collections.Generic;
using System.Linq;
using DOL.GS.StoryQuests;
using NUnit.Framework;

namespace DOL.GS.Tests;

/// <summary>The Quest Journal's book (JournalBook.cs, 2026-12-01): which tab a story quest goes under, the order of a
/// chain and its name, the leads' wording.</summary>
[TestFixture]
public class UT_JournalBook
{
    private static StoryQuestDef Q(string id, string requires = null, StoryFileDef file = null, string chain = null) =>
        new() { Id = id, Title = "T " + id, Requires = requires, File = file, Chain = chain };

    [Test]
    public void Categories()
    {
        var zone = new StoryFileDef { Name = "hib_lough_derg.json" };
        var comp = new StoryFileDef { Name = "companion_story.json" };
        Assert.That(JournalBook.CategoryOf(Q("a", file: zone)), Is.EqualTo("zone"));
        Assert.That(JournalBook.CategoryOf(Q("b", file: comp)), Is.EqualTo("companion"));
        var epic = Q("c", file: zone);
        epic.Kind = "epic";
        Assert.That(JournalBook.CategoryOf(epic), Is.EqualTo("epic"));
        var cls = Q("d", file: zone);
        cls.Classes = new List<int> { 3 };
        Assert.That(JournalBook.CategoryOf(cls), Is.EqualTo("class"));
    }

    [Test]
    public void Chain_FromItsFirstQuest_InOrder()
    {
        var f = new StoryFileDef { Name = "x.json" };
        var other = new StoryFileDef { Name = "y.json" };
        var all = new List<StoryQuestDef>
        {
            Q("gang3", "gang2", f), Q("gang1", null, f, "The Red Hand"), Q("gang2", "gang1", f), Q("alone", null, f),
            Q("gang4", "gang3", f), Q("elsewhere", "gang1", other),
        };
        var chain = JournalBook.ChainOf(all, all.First(q => q.Id == "gang3"));
        Assert.That(chain.Select(q => q.Id), Is.EqualTo(new[] { "gang1", "gang2", "gang3", "gang4" }), "another file's quest isn't in it");
        Assert.That(JournalBook.ChainName(chain), Is.EqualTo("The Red Hand"));
        var one = JournalBook.ChainOf(all, all.First(q => q.Id == "alone"));
        Assert.That(one.Count, Is.EqualTo(1));
        Assert.That(JournalBook.ChainName(one), Is.EqualTo("T alone"), "unnamed: its first quest's title");
    }

    [Test]
    public void Chain_ABranchFollowsItsParent_ACycleEnds()
    {
        var f = new StoryFileDef { Name = "x.json" };
        var all = new List<StoryQuestDef> { Q("a", null, f), Q("b", "a", f), Q("c", "a", f), Q("d", "b", f) };
        Assert.That(JournalBook.ChainOf(all, all[3]).Select(q => q.Id), Is.EqualTo(new[] { "a", "b", "c", "d" }));
        var loop = new List<StoryQuestDef> { Q("p", "q", f), Q("q", "p", f) };
        Assert.That(JournalBook.ChainOf(loop, loop[0]).Count, Is.EqualTo(2), "a loop in the data doesn't hang it");
    }

    [Test]
    public void Recaps_ByEnding()
    {
        var q = Q("a");
        q.Recap = "what you did";
        q.Endings["default"] = new EndingDef { Text = "x" };
        q.Endings["sad"] = new EndingDef { Text = "y", Recap = "the sad one" };
        Assert.That(JournalBook.RecapFor(null, q), Is.EqualTo("what you did"), "the quest's own, when the ending has none");
        var r = Q("b");
        r.Endings["default"] = new EndingDef { Text = "x", Recap = "the default ending's" };
        Assert.That(JournalBook.RecapFor(null, r), Is.EqualTo("the default ending's"));
        Assert.That(JournalBook.RecapFor(null, Q("c")), Is.EqualTo(""), "none written yet");
    }

    [Test]
    public void Plurals()
    {
        Assert.That(JournalBook.Plural("Armsman"), Is.EqualTo("Armsmen"));
        Assert.That(JournalBook.Plural("Druid"), Is.EqualTo("Druids"));
        Assert.That(JournalBook.Plural("Mentalist"), Is.EqualTo("Mentalists"));
        Assert.That(JournalBook.Plural(""), Is.EqualTo("adventurers"));
    }
}
