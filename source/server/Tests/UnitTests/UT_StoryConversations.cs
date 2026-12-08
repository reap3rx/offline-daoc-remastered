using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Text;
using DOL.GS.StoryQuests;
using Newtonsoft.Json;
using NUnit.Framework;

namespace DOL.UnitTests;

/// <summary>Story quests told as conversations (owner 2026-12-04: your character's replies, every one doing something,
/// one conversation in one sitting): in every quest file, each conversation's replies lead somewhere that exists, every
/// line can be reached, an offer can be taken and a step can be finished, and no line is left without a reply.</summary>
[TestFixture]
public class UT_StoryConversations
{
    static IEnumerable<(string file, StoryFileDef f)> Files()
    {
        Assembly asm = typeof(StoryQuestManager).Assembly;
        foreach (string name in asm.GetManifestResourceNames().Where(n => n.StartsWith("StoryQuests.", StringComparison.Ordinal) &&
                     n.EndsWith(".json", StringComparison.OrdinalIgnoreCase)))
        {
            using var s = new StreamReader(asm.GetManifestResourceStream(name)!, Encoding.UTF8);
            yield return (name, JsonConvert.DeserializeObject<StoryFileDef>(s.ReadToEnd()));
        }
    }

    static void Check(string where, List<TalkNode> talk, Func<ReplyDef, bool> exit, string exitName, StoryQuestDef q)
    {
        var ids = talk.Select(n => n.Id).ToList();
        Assert.That(ids, Is.Unique, where + ": node ids");
        Assert.That(ids.All(i => !string.IsNullOrWhiteSpace(i)), where + ": every node has an id");
        var steps = q.Steps.Select(s => s.Id).ToHashSet(StringComparer.OrdinalIgnoreCase);
        foreach (TalkNode n in talk)
        {
            Assert.That(n.Say, Is.Not.Null.And.Not.Empty, $"{where}/{n.Id}: words");
            Assert.That(n.Say, Does.Not.Contain("["), $"{where}/{n.Id}: no [keywords] in a conversation - replies are the choices");
            Assert.That(n.Replies, Is.Not.Empty, $"{where}/{n.Id}: something to say back");
            foreach (ReplyDef r in n.Replies)
            {
                Assert.That(r.Text, Is.Not.Null.And.Not.Empty, $"{where}/{n.Id}: a reply's words");
                if (r.Go == "@more")                    // (the giver's next offer: StoryQuestManager.NextOffer)
                    Assert.That(where, Does.EndWith("offer"), $"{where}/{n.Id}: \"Any other news?\" only while offering");
                else if (!string.IsNullOrEmpty(r.Go))
                    Assert.That(ids, Does.Contain(r.Go), $"{where}/{n.Id}: \"{r.Text}\" leads to a line that exists");
                if (!string.IsNullOrEmpty(r.Next))
                    Assert.That(steps, Does.Contain(r.Next), $"{where}/{n.Id}: \"{r.Text}\" leads to a step that exists");
                if (!string.IsNullOrEmpty(r.Ending) && r.Ending != "default")
                    Assert.That(q.Endings.Keys, Does.Contain(r.Ending), $"{where}/{n.Id}: \"{r.Text}\" leads to an ending that exists");
            }
        }
        // every line reachable from the first, and a way out of the talk reachable
        var seen = new HashSet<string> { talk[0].Id };
        var todo = new Queue<TalkNode>(new[] { talk[0] });
        bool canExit = false;
        while (todo.Count > 0)
        {
            TalkNode n = todo.Dequeue();
            foreach (ReplyDef r in n.Replies)
            {
                if (exit(r))
                    canExit = true;
                if (!string.IsNullOrEmpty(r.Go) && r.Go != "@more" && seen.Add(r.Go))
                    todo.Enqueue(talk.First(x => x.Id == r.Go));
            }
        }
        Assert.That(ids.Where(i => !seen.Contains(i)), Is.Empty, where + ": lines no reply leads to");
        Assert.That(canExit, where + ": " + exitName);
    }

    [Test]
    public void EveryConversationHangsTogether()
    {
        int checkedTalks = 0;
        foreach (var (file, f) in Files())
            foreach (StoryQuestDef q in f.Quests)
            {
                if (q.Talk.Count > 0)
                {
                    Check($"{file} {q.Id} offer", q.Talk, r => r.Accept, "a reply that takes the quest", q);
                    checkedTalks++;
                }
                foreach (StepDef st in q.Steps.Where(s => s.Talk.Count > 0))
                {
                    Assert.That(st.Type, Is.EqualTo("talk").Or.EqualTo("choice"), $"{q.Id}/{st.Id}: only a talk or choice step talks");
                    Assert.That(st.Npc, Is.Not.Null.And.Not.Empty, $"{q.Id}/{st.Id}: someone to talk to");
                    Check($"{file} {q.Id}/{st.Id}", st.Talk, r => r.Done || !string.IsNullOrEmpty(r.Next) || !string.IsNullOrEmpty(r.Ending),
                        "a reply that finishes the step", q);
                    if (st.Type == "choice")
                        Assert.That(st.Talk.SelectMany(n => n.Replies).Count(r => r.Role == "choose"), Is.GreaterThanOrEqualTo(2),
                            $"{q.Id}/{st.Id}: a decision has at least two ways");
                    checkedTalks++;
                }
            }
        Assert.That(checkedTalks, Is.GreaterThan(0), "at least one quest told as a conversation");
    }

    /// <summary>The pilot (owner 2026-12-04): The Roane Wife told the new way end to end - every talk a conversation,
    /// every place you reach or fight shown as a moment of the story, and a decision only Muirne makes.</summary>
    [Test]
    public void TheRoaneWifeIsToldThroughout()
    {
        var f = Files().Single(x => x.file.EndsWith("hib_lough_derg.json", StringComparison.OrdinalIgnoreCase)).f;
        StoryQuestDef q = f.Quests.Single(x => x.Id == "roane");
        Assert.That(q.Talk, Is.Not.Empty, "the offer");
        var people = f.Npcs.ToDictionary(n => n.Id, StringComparer.OrdinalIgnoreCase);
        Assert.That(q.Waiting, Is.Not.Null.And.Not.Empty, "Fergal, while you're out");
        foreach (StepDef st in q.Steps)
        {
            if (st.Type is "talk" or "choice")
                Assert.That(st.Talk.Count > 0 || st.Script.Count > 0, $"{st.Id}: a conversation, or a moment to watch");
            else if (q.Steps.SkipWhile(x => x != st).Skip(1).FirstOrDefault()?.Type != "scene")   // (a scene page next says it)
                Assert.That(st.Scene, Is.Not.Null.And.Not.Empty, $"{st.Id}: what you find there");
            if (st.Type == "scene")
                Assert.That(st.Button, Is.Not.Null.And.Not.Empty, $"{st.Id}: a scene page's button");
            foreach (ScriptLine l in st.Script)
                Assert.That(people.Keys, Does.Contain(l.Npc), $"{st.Id}: {l.Npc} in the script stands in the file");
        }
        foreach (StepDef st in q.Steps.Where(s => s.Npc != null))
        {
            Assert.That(people.Keys, Does.Contain(st.Npc), st.Id);
            var d = people[st.Npc];
            if (d.During.Count > 0)
                Assert.That(d.During, Does.Contain("roane/" + st.Id), $"{st.Npc} is there for {st.Id}");
        }
        Assert.That(q.Steps.Single(s => s.Type == "choice").Talk.SelectMany(n => n.Replies).Where(r => r.Role == "choose")
            .Select(r => r.Next).Distinct(), Is.EquivalentTo(new[] { "s12a", "s12b" }));
        // (owner 2026-12-04) the bodies on the shore are bodies; the skin you take is the skin you give
        foreach (StepDef st in q.Steps.Where(s => s.Type == "search" && s.Npc != null))
            Assert.That(people[st.Npc].Pose, Is.EqualTo("dead"), $"{st.Id}: {st.Npc} lies dead");
        Assert.That(q.Steps.Single(s => s.Id == "s10").Give?.Name, Is.EqualTo("Muirne's sealskin"));
        Assert.That(q.Steps.Where(s => s.Take == "Muirne's sealskin").Select(s => s.Id), Is.EquivalentTo(new[] { "s12a", "s12b" }));
    }

    /// <summary>Owner 2026-12-04: "Muirne should only appear once the correct quest completion flags have been met" - the
    /// island assault is led by another roane, and Muirne stands with her only for those who gave her back her skin; the
    /// endings leave their mark (Fergal alone on the dock, Muirne spellbound at home) only for whoever chose them.</summary>
    [Test]
    public void MuirneOnlyWhereYourStoryPutHer()
    {
        var f = Files().Single(x => x.file.EndsWith("hib_lough_derg.json", StringComparison.OrdinalIgnoreCase)).f;
        var people = f.Npcs.ToDictionary(n => n.Id, StringComparer.OrdinalIgnoreCase);
        foreach (StoryNpcDef n in f.Npcs.Where(n => n.Name != null && n.Name.StartsWith("Muirne")))
            Assert.That(n.During.Count > 0 || n.ShownIf != null, $"{n.Id}: Muirne is never simply there");
        Assert.That(people["muirne_war"].ShownIf, Is.EqualTo("roane:sea"));
        Assert.That(people["muirne_home"].ShownIf, Does.Contain("roane:home"));
        Assert.That(people["fergal_dock"].ShownIf, Is.EqualTo("roane:sea"));
        Assert.That(people["fergal"].HiddenIf, Is.EqualTo("roane:sea"));
        Assert.That(people["aoibhe"].HiddenIf, Does.Contain("roane"));
        using var s = typeof(StoryQuestManager).Assembly.GetManifestResourceNames().Where(r => r.EndsWith("zone200_lough_derg.json"))
            .Select(r => typeof(StoryQuestManager).Assembly.GetManifestResourceStream(r)).FirstOrDefault();
        if (s != null)
            Assert.That(new StreamReader(s).ReadToEnd(), Does.Not.Contain("Muirne"), "the island assault isn't hers until she's free");
        foreach (StoryNpcDef n in f.Npcs.Where(n => n.Ferry != null))
            Assert.That(n.Ferry.To, Is.Not.Null.And.Length.GreaterThanOrEqualTo(2), $"{n.Id}: where the ferry goes");
    }

    [Test]
    public void AReplySaysWhatItDoes()
    {
        Assert.Multiple(() =>
        {
            Assert.That(new ReplyDef { Go = "x" }.Role, Is.EqualTo("go"));
            Assert.That(new ReplyDef { Done = true }.Role, Is.EqualTo("done"));
            Assert.That(new ReplyDef { Next = "s8" }.Role, Is.EqualTo("choose"));
            Assert.That(new ReplyDef { Ending = "sea" }.Role, Is.EqualTo("choose"));
            Assert.That(new ReplyDef { Accept = true }.Role, Is.EqualTo("accept"));
            Assert.That(new ReplyDef { Leave = true }.Role, Is.EqualTo("leave"));
            Assert.That(new ReplyDef().Role, Is.EqualTo("leave"), "a reply that does nothing else ends the talk");
        });
    }
}
