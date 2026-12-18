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

/// <summary>The story quests' dialogue pass (claude 2026-12-01, tools/claude-version/story_pass.py): every quest tells
/// the journal what you did, every person a quest or step names stands in its file, every chain has a name, and no two
/// people of a realm share a name across files unless they're the same person travelling.</summary>
[TestFixture]
public class UT_StoryPass
{
    static readonly HashSet<string> Travellers = new() { "Sveck", "Druid Ceallach",   // (Lough Gur, then Sheeroe)
        // the realm threads' recurring people (round 3: they walk from zone to zone, shown in one at a time)
        "Tiernan", "Seeress Ingrith", "Asny", "Sir Bedwyr", "Lady Enid", "Besje", "Lady Nimue", "Kethrek the Scale-Purse", "Kethrek, the Scale-Purse", "Kethrek", "Emmerick Averrson", "Ottar", "Ottar Averrson",
        // (round 6: Salisbury Plains' giant thread walks on into Cornwall; Shannon's fili and Azure man into Lough Gur)
        "Outrider Ebrel", "Ebrel's horse", "Bolster, Herald of Golestandt", "Ceallach the Fili", "Brother Aonghus",
        // (round 7: the Unseelie envoy, never named, and his frightened stand-in walk from Lough Gur to the Cliffs)
        "a pale man in grey court clothes", "a thin young man in grey court clothes",
        // (round 9: the Fimbulwinter's people met again in Raumarik)
        "Vargfostra, the Wolf-Fed", "the Moonbinder", "Warden-Captain Steinunn", "Ranger-Captain Jodur", "the white wolf", "Hrodny", "Torvard",
        // (round 9: Malmohus - Groa comes south; the pens' freed walk home)
        "Volva Groa", "Hauk", "Jofrid", "Hamund", "Ishvra the Hatch-Warden",
        // (round 9: Sheeroe - Ennis and the Voice end there; Dartmoor - the bearers carry the head across the moor)
        "Brother Ennis of the Azure", "the Voice of the Azure", "a bearer of the king's head",
        // (round 9: cast shared on purpose - Llyn Barfog with Salisbury; Cursed Forest with Bri Leith, Connacht, Lough Derg)
        "the Abbess of Amesbury", "Celain", "Accolon of Gaul", "Overman Gortan", "Cucugar", "Champion Fiachra", "Seer Clodagh",
        "Sadhbh the Lorewoman", "Gormla" };

    static List<StoryFileDef> Files()
    {
        Assembly asm = typeof(StoryQuestManager).Assembly;
        var all = new List<StoryFileDef>();
        foreach (string res in asm.GetManifestResourceNames().Where(n => n.StartsWith("StoryQuests.") && n.EndsWith(".json")))
        {
            using var s = new StreamReader(asm.GetManifestResourceStream(res)!, Encoding.UTF8);
            var f = JsonConvert.DeserializeObject<StoryFileDef>(s.ReadToEnd())!;
            f.Name ??= res;
            all.Add(f);
        }
        return all;
    }

    [Test]
    public void EveryQuestHasARecap()
    {
        var files = Files();
        Assert.That(files.Count, Is.GreaterThanOrEqualTo(32));
        foreach (var f in files)
            foreach (var q in f.Quests)
                Assert.That(!string.IsNullOrEmpty(q.Recap) || (q.Endings.Count > 0 && q.Endings.Values.All(e => !string.IsNullOrEmpty(e.Recap))),
                    $"{f.Name}/{q.Id}: no recap");
    }

    [Test]
    public void EveryoneNamedStandsInTheFile()
    {
        foreach (var f in Files())
        {
            var ids = f.Npcs.Select(n => n.Id).ToHashSet();
            foreach (var q in f.Quests)
            {
                if (!string.IsNullOrEmpty(q.Giver))
                    Assert.That(ids, Does.Contain(q.Giver), $"{f.Name}/{q.Id}");
                foreach (var st in q.Steps.Where(st => !string.IsNullOrEmpty(st.Npc)))
                    Assert.That(ids, Does.Contain(st.Npc), $"{f.Name}/{q.Id}/{st.Id}");
            }
        }
    }

    [Test]
    public void ChainsOfMoreThanOneQuestAreNamed()
    {
        foreach (var f in Files())
        {
            var heads = f.Quests.Where(q => string.IsNullOrEmpty(q.Requires)).ToList();
            foreach (var h in heads.Where(h => f.Quests.Any(q => q.Requires == h.Id)))
                Assert.That(h.Chain, Is.Not.Null.And.Not.Empty, $"{f.Name}/{h.Id}: a chain with no name");
        }
    }

    [Test]
    public void NoTwoPeopleOfARealmShareAName()
    {
        var seen = new Dictionary<(int, string), string>();
        foreach (var f in Files())
            foreach (var n in f.Npcs.Where(n => n.Realm > 0 && !Travellers.Contains(n.Name)).GroupBy(n => (n.Realm, n.Name)).Select(g => g.First()))
            {
                if (seen.TryGetValue((n.Realm, n.Name), out string other) && other != f.Name)
                    Assert.Fail($"{n.Name} in {other} and {f.Name}");
                seen[(n.Realm, n.Name)] = f.Name;
            }
    }
}
