using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Text;
using System.Text.RegularExpressions;
using DOL.GS.StoryQuests;
using Newtonsoft.Json;
using NUnit.Framework;

namespace DOL.UnitTests;

/// <summary>The quest rework (owner 2026-12-05: Lough Derg, Camelot Hills and Vale of Mularn first, every quest to The
/// Roane Wife's standard): each reworked zone's quests are told as conversations, every place you go to shows you what
/// happened there, the people a step needs are there on it, and the replies only some characters get (a class, a race, a
/// realm, an earlier choice) name things that exist.</summary>
[TestFixture]
public class UT_StoryRework
{
    static readonly string[] Reworked = { "mid_mularn.json", "alb_camelot_hills.json", "hib_lough_derg.json" };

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

    static readonly HashSet<string> Classes = new(StringComparer.OrdinalIgnoreCase)
    {
        "Armsman", "Cabalist", "Cleric", "Friar", "Heretic", "Infiltrator", "Mauler", "Mercenary", "Minstrel", "Necromancer",
        "Paladin", "Reaver", "Scout", "Sorcerer", "Theurgist", "Wizard",
        "Berserker", "Bonedancer", "Healer", "Hunter", "Runemaster", "Savage", "Shadowblade", "Shaman", "Skald",
        "Spiritmaster", "Thane", "Valkyrie", "Warlock", "Warrior",
        "Animist", "Bainshee", "Bard", "Blademaster", "Champion", "Druid", "Eldritch", "Enchanter", "Hero", "Mentalist",
        "Nightshade", "Ranger", "Valewalker", "Vampiir",
    };
    static readonly HashSet<string> Races = new(StringComparer.OrdinalIgnoreCase)
    {
        "Briton", "Avalonian", "Highlander", "Saracen", "Inconnu", "Half Ogre", "Minotaur", "Norseman", "Troll", "Dwarf",
        "Kobold", "Valkyn", "Frostalf", "Celt", "Firbolg", "Elf", "Lurikeen", "Sylvan", "Shar",
    };

    /// <summary>Every term of a reply's If / Unless (and a TalkNode's Says) is one the server understands, naming a quest,
    /// step, ending, class or race that exists.</summary>
    static void Terms(string where, string terms, Dictionary<string, StoryQuestDef> quests)
    {
        if (string.IsNullOrWhiteSpace(terms))
            return;
        foreach (string alt in terms.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
            foreach (string part0 in alt.Split('&', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
            {
                string t = part0.TrimStart('!').Trim();
                if (t.Contains('='))
                {
                    string k = t[..t.IndexOf('=')].Trim().ToLowerInvariant(), v = t[(t.IndexOf('=') + 1)..].Trim();
                    if (k == "class")
                        Assert.That(Classes, Does.Contain(v), $"{where}: class '{v}'");
                    else if (k == "race")
                        Assert.That(Races, Does.Contain(v), $"{where}: race '{v}'");
                    else if (k == "realm")
                        Assert.That(v, Is.EqualTo("1").Or.EqualTo("2").Or.EqualTo("3"), $"{where}: realm '{v}'");
                    else if (k == "level")
                        Assert.That(int.TryParse(v, out _), $"{where}: level '{v}'");
                    else
                        Assert.Fail($"{where}: unknown term '{t}'");
                    continue;
                }
                string q = Regex.Split(t, "[/:#]")[0];
                Assert.That(quests.Keys, Does.Contain(q), $"{where}: quest '{q}' in '{t}'");
                if (t.Contains('/') && !t.EndsWith("/*"))
                    Assert.That(quests[q].Steps.Select(s => s.Id), Does.Contain(t[(t.IndexOf('/') + 1)..]), $"{where}: step in '{t}'");
                if (t.Contains(':'))
                    Assert.That(quests[q].Endings.Keys, Does.Contain(t[(t.IndexOf(':') + 1)..]), $"{where}: ending in '{t}'");
                if (t.Contains('#'))
                {
                    string mark = t[(t.IndexOf('#') + 1)..];
                    bool marked = quests[q].Talk.Concat(quests[q].Steps.SelectMany(s => s.Talk)).SelectMany(n => n.Replies)
                        .Any(r => string.Equals(r.Mark, mark, StringComparison.OrdinalIgnoreCase));
                    Assert.That(marked, $"{where}: some reply of {q} marks '{mark}'");
                }
            }
    }

    [Test]
    public void ReplyConditionsNameThingsThatExist()
    {
        var all = Files().ToList();
        var quests = all.SelectMany(x => x.f.Quests).GroupBy(q => q.Id, StringComparer.OrdinalIgnoreCase)
            .ToDictionary(g => g.Key, g => g.First(), StringComparer.OrdinalIgnoreCase);
        int conditional = 0;
        foreach (var (file, f) in all)
        {
            foreach (StoryQuestDef q in f.Quests)
                foreach (var (where, talk) in new[] { ("offer", q.Talk) }.Concat(q.Steps.Select(s => (s.Id, s.Talk))))
                    foreach (TalkNode n in talk)
                    {
                        foreach (AltSay a in n.Says)
                        {
                            Terms($"{file} {q.Id}/{where}/{n.Id} says", a.If, quests);
                            Assert.That(a.Say, Is.Not.Null.And.Not.Empty);
                        }
                        foreach (ReplyDef r in n.Replies)
                        {
                            Terms($"{file} {q.Id}/{where}/{n.Id} \"{r.Text}\"", r.If, quests);
                            Terms($"{file} {q.Id}/{where}/{n.Id} \"{r.Text}\" unless", r.Unless, quests);
                            if (r.If != null || r.Unless != null)
                                conditional++;
                        }
                        // a conditional reply is never the only way on - unless its twin is there for everyone else
                        // (the same terms as If on one and Unless on the other: "I'll go" to Granny, "I'll go" to Lilib)
                        var on = n.Replies.Where(r => r.Role != "leave").ToList();
                        if (on.Count > 0)
                            Assert.That(on.Any(r => r.If == null && r.Unless == null)
                                        || on.Any(a => a.If != null && a.Unless == null && on.Any(b => b.If == null && b.Unless == a.If)),
                                $"{file} {q.Id}/{where}/{n.Id}: a way on for everyone");
                    }
            foreach (StoryNpcDef d in f.Npcs)
            {
                Terms($"{file} {d.Id} shown_if", d.ShownIf, quests);
                Terms($"{file} {d.Id} hidden_if", d.HiddenIf, quests);
                foreach (AltSay a in d.Idles ?? new List<AltSay>())
                {
                    Terms($"{file} {d.Id} idles", a.If, quests);
                    Assert.That(a.Say, Is.Not.Null.And.Not.Empty, $"{file} {d.Id}: an afterwards line");
                }
            }
        }
        Assert.That(conditional, Is.GreaterThan(0), "some replies only for some characters");
    }

    [Test]
    public void ReworkedZonesAreToldThroughout()
    {
        foreach (var (file, f) in Files().Where(x => Reworked.Any(r => x.file.EndsWith(r, StringComparison.OrdinalIgnoreCase))))
        {
            var people = f.Npcs.ToDictionary(n => n.Id, StringComparer.OrdinalIgnoreCase);
            foreach (StoryQuestDef q in f.Quests)
            {
                Assert.That(q.Talk, Is.Not.Empty, $"{file} {q.Id}: the offer is a conversation");
                Assert.That(q.Waiting, Is.Not.Null.And.Not.Empty, $"{file} {q.Id}: what the giver says while you're out");
                Assert.That(q.Summary, Is.Not.Null.And.Not.Empty, $"{file} {q.Id}: the journal's line");
                foreach (StepDef st in q.Steps)
                {
                    Assert.That(st.Goal, Is.Not.Null.And.Not.Empty, $"{q.Id}/{st.Id}: a goal");
                    if (st.Type is "talk" or "choice")
                        Assert.That(st.Talk.Count > 0 || st.Script.Count > 0, $"{q.Id}/{st.Id}: a conversation, or a moment to watch");
                    else if (st.Type == "scene")
                        Assert.That(st.Button, Is.Not.Null.And.Not.Empty, $"{q.Id}/{st.Id}: a scene page's button");
                    else if (q.Steps.SkipWhile(x => x != st).Skip(1).FirstOrDefault()?.Type != "scene")
                        Assert.That(st.Scene, Is.Not.Null.And.Not.Empty, $"{q.Id}/{st.Id}: what you find there");
                    if (st.Npc != null)
                    {
                        Assert.That(people.Keys, Does.Contain(st.Npc), $"{q.Id}/{st.Id}: {st.Npc}");
                        var d = people[st.Npc];
                        if (d.During.Count > 0)
                            Assert.That(d.During, Does.Contain(q.Id + "/" + st.Id), $"{st.Npc} is there for {q.Id}/{st.Id}");
                    }
                }
                foreach (var e in q.Endings)
                    Assert.That(e.Value.Recap, Is.Not.Null.And.Not.Empty, $"{q.Id}: the journal's recap for '{e.Key}'");
            }
        }
    }

    /// <summary>The 1.65 classics retold in the story system (2026-12-05) are turned off as [keyword] quests, so a giver
    /// never offers both the old and the new telling.</summary>
    [Test]
    public void RetoldClassicsAreTurnedOff()
    {
        foreach (int id in new[] { 20022, 20207, 20208, 20209, 20211, 20216, 20515, 20516, 21330, 21331,
                                   20096, 20097, 20102, 20103, 20117, 20118, 20367, 20371, 21146, 21464, 20069, 21397 })
            Assert.That(DOL.GS.Quests.QuestCleanup.BuiltIn, Does.Contain(id), id.ToString());
    }

    /// <summary>A speech bubble is only what they say (owner 2026-12-05): no stage directions in it.</summary>
    /// <summary>Mag Mell's crier (owner 2026-12-05: "a town crier NPC that gives breadcrumb quests that just lead to the
    /// real quest"): each word of his is offered only until you've found that trouble yourself (Unless names the real
    /// quest, taken or done), ends with the person it names, and "Any other news?" is there to reach the rest.</summary>
    [Test]
    public void CrierWordsGoOnceFound()
    {
        var all = Files().ToList();
        var quests = all.SelectMany(x => x.f.Quests).GroupBy(q => q.Id, StringComparer.OrdinalIgnoreCase)
            .ToDictionary(g => g.Key, g => g.First(), StringComparer.OrdinalIgnoreCase);
        var words = quests.Values.Where(q => q.Giver == "crier").ToList();
        Assert.That(words.Count, Is.GreaterThanOrEqualTo(5), "the crier has word of several people");
        foreach (StoryQuestDef w in words)
        {
            Assert.That(w.Unless, Is.Not.Null.And.Not.Empty, w.Id + ": unless");
            Terms(w.Id + " unless", w.Unless, quests);
            string real = w.Unless.Split(',')[0];
            Assert.That(w.Unless, Does.Contain(real + "/*"), w.Id + ": not while the real one's under way");
            Assert.That(w.Steps.Last().Npc, Is.EqualTo(quests[real].Giver), w.Id + ": ends with the one who gives " + real);
            Assert.That(w.Level, Is.EqualTo(quests[real].Level), w.Id + ": offered from the real one's level");
            Assert.That(w.Talk[0].Replies.Any(r => r.Go == "@more"), w.Id + ": any other news");
        }
        // (round 3: a story quest may have its own unless - not offered while another quest is under way - so this
        // only checks the crier's words above)
    }

    [Test]
    public void BubblesAreOnlySpeech()
    {
        Assert.That(DOL.GS.StoryQuests.StoryDialog.Bubble("(Eithne, standing at her door with a bundle.)\n\nThat isn't my baby."),
            Is.EqualTo("That isn't my baby."));
        Assert.That(DOL.GS.StoryQuests.StoryDialog.Bubble("(The huldu outside his tent, slate wiped clean.)"), Is.EqualTo(""));
        Assert.That(DOL.GS.StoryQuests.StoryDialog.Bubble("Carr watch road. (He yawns.) Carr sleep with eyes open."),
            Is.EqualTo("Carr watch road. Carr sleep with eyes open."));
        Assert.That(DOL.GS.StoryQuests.StoryDialog.Bubble("Ask about the [ferry]."), Is.EqualTo("Ask about the ferry."));
    }
}
