using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using DOL.GS.DynamicEvents;
using Newtonsoft.Json;
using NUnit.Framework;

namespace DOL.UnitTests
{
    /// <summary>The events quality pass (claude 2026-12-18): the new stage types, twists and variants are well formed in
    /// every zone file - a stage type the runtime knows, every next stage there, a mark stage with marks (and a rescue
    /// with its captive, a carry with somewhere safe), a seasonal chain with a season the calendar has.</summary>
    [TestFixture]
    public sealed class UT_EventVariety
    {
        static readonly string[] Known = { "cull", "defend", "boss", "escort", "occupy", "gather", "intercept", "clash", "wards",
            "rescue", "beacons", "carry", "track", "disrupt", "burn", "lead" };

        static IEnumerable<(string res, ZoneEventsDef z)> Zones()
        {
            var asm = typeof(ZoneSiege).Assembly;
            foreach (string res in asm.GetManifestResourceNames().Where(r => r.StartsWith("DynamicEvents.") && r.EndsWith(".json")))
            {
                using var rd = new StreamReader(asm.GetManifestResourceStream(res)!);
                yield return (res, JsonConvert.DeserializeObject<ZoneEventsDef>(rd.ReadToEnd()));
            }
        }

        [Test]
        public void EveryStage_IsAKnownType_AndEveryNextStageExists()
        {
            int n = 0;
            foreach (var (res, z) in Zones())
                foreach (ChainDef c in z.Chains)
                {
                    var ids = c.Stages.Select(s => s.Id).ToHashSet();
                    foreach (string st in c.StartAny)
                        Assert.That(ids.Contains(st), $"{res} {c.Id}: start_any '{st}'");
                    foreach (StageDef s in c.Stages)
                    {
                        n++;
                        Assert.That(Known, Does.Contain(s.Type), $"{res} {c.Id}/{s.Id}: type '{s.Type}'");
                        foreach (string nx in s.NextAny.Append(s.OnSuccess).Append(s.OnFail))
                            Assert.That(nx == "end" || ids.Contains(nx), $"{res} {c.Id}/{s.Id}: next '{nx}'");
                        if (StageRuntime.IsMarkType(s.Type))
                        {
                            Assert.That(s.Marks.Count, Is.GreaterThan(0), $"{res} {c.Id}/{s.Id}: a {s.Type} with no marks");
                            Assert.That(s.Marks.All(m => m.At != null && m.At.Length >= 2), $"{res} {c.Id}/{s.Id}: a mark with no place");
                        }
                        if (s.Type == "rescue")
                            Assert.That(s.Captive, Is.Not.Null, $"{res} {c.Id}/{s.Id}: a rescue with nobody caged");
                        if (s.Type is "rescue" or "carry")
                            Assert.That(s.Safe != null && s.Safe.Length >= 2, $"{res} {c.Id}/{s.Id}: nowhere safe");
                        if (s.Type == "disrupt")
                            Assert.That(s.Boss, Is.Not.Null, $"{res} {c.Id}/{s.Id}: a disrupt with no caster");
                        if (s.Drops != null)
                            Assert.That(s.Drops.Node, Is.Not.Null, $"{res} {c.Id}/{s.Id}: drops of nothing");
                        if (s.FleeAt > 0)
                            Assert.That(s.FleeTo != null && s.FleeTo.Length >= 2, $"{res} {c.Id}/{s.Id}: flees to nowhere");
                        if (s.HoldNeed > 0)
                            Assert.That(s.HoldNeed, Is.LessThanOrEqualTo(s.Wards.Count), $"{res} {c.Id}/{s.Id}: hold_need over its wards");
                    }
                    if (c.When != null)
                    {
                        foreach (string se in c.When.Seasons)
                            Assert.That(new[] { "spring", "summer", "autumn", "winter" }, Does.Contain(se), $"{res} {c.Id}: season '{se}'");
                        Assert.That(c.When.Months.All(m => m is >= 1 and <= 12), $"{res} {c.Id}: a month");
                    }
                }
            Assert.That(n, Is.GreaterThan(500));
        }

        [Test]
        public void MarkTypes_HaveTheirObjects()
        {
            foreach (string t in new[] { "rescue", "beacons", "burn" })
            {
                Assert.That(StageRuntime.ModelFor(t, false), Is.GreaterThan(0), t);
                Assert.That(StageRuntime.ModelFor(t, true), Is.Not.EqualTo(StageRuntime.ModelFor(t, false)), t + " done looks different");
            }
            Assert.That(StageRuntime.ModelFor("carry", false), Is.GreaterThan(0));
            Assert.That(StageRuntime.IsMarkType("cull"), Is.False);
        }

        [Test]
        public void SupplyRun_PutsTheNextRaidOff_UpToTheCap_AndStocksTheCamp()
        {
            var d = new SiegeDef { SupplyH = 0.5, SupplyCapH = 1.2, HoldH = 3 };
            var st = new SiegeState();
            var now = new System.DateTime(2026, 12, 18, 12, 0, 0, System.DateTimeKind.Utc);
            Assert.That(st.Supplied(d), Is.EqualTo(0), "nothing to supply before it's held");
            st.Captured(now, d);
            System.DateTime first = st.NextRaidUtc;
            double tough = st.RaidToughness;
            Assert.That(st.Supplied(d), Is.EqualTo(0.5).Within(1e-9));
            Assert.That(st.Supplied(d), Is.EqualTo(0.5).Within(1e-9));
            Assert.That(st.Supplied(d), Is.EqualTo(0.2).Within(1e-9), "the cap");
            Assert.That(st.Supplied(d), Is.EqualTo(0));
            Assert.That((st.NextRaidUtc - first).TotalHours, Is.EqualTo(1.2).Within(1e-6));
            Assert.That(st.RaidToughness, Is.LessThan(tough), "a stocked camp meets a weaker raid");
            st.RaidHeld(now, d);
            Assert.That(st.Stocked, Is.False, "the raid used the stores up");
        }

        [Test]
        public void NewFields_Parse()
        {
            const string json = @"{""zone"":0,""chains"":[{""id"":""t"",""title"":""T"",""start_any"":[""a"",""b""],
              ""when"":{""seasons"":[""winter""],""weather"":[""snowy""],""hint"":""Snow on the pass...""},
              ""stages"":[{""id"":""a"",""type"":""carry"",""marks"":[{""at"":[1,2],""name"":""grain sack""}],""safe"":[3,4],""need"":2,
                ""next_any"":[""b"",""end""]},
                {""id"":""b"",""type"":""cull"",""drops"":{""node"":{""name"":""stolen sheaf""},""chance"":40},""need"":3},
                {""id"":""c"",""type"":""boss"",""flee_at"":50,""flee_to"":[9,9]},
                {""id"":""d"",""type"":""wards"",""hold_need"":2}]}]}";
            var z = JsonConvert.DeserializeObject<ZoneEventsDef>(json);
            ChainDef c = z.Chains[0];
            Assert.That(c.StartAny, Is.EqualTo(new[] { "a", "b" }));
            Assert.That(c.When.Seasons[0], Is.EqualTo("winter"));
            Assert.That(c.When.Hint, Is.EqualTo("Snow on the pass..."));
            Assert.That(c.Stages[0].Marks[0].Name, Is.EqualTo("grain sack"));
            Assert.That(c.Stages[0].Safe[1], Is.EqualTo(4));
            Assert.That(c.Stages[0].NextAny, Is.EqualTo(new[] { "b", "end" }));
            Assert.That(c.Stages[1].Drops.Chance, Is.EqualTo(40));
            Assert.That(c.Stages[2].FleeAt, Is.EqualTo(50));
            Assert.That(c.Stages[3].HoldNeed, Is.EqualTo(2));
        }

        /// <summary>Round 2 (owner 2026-12-19, the Camelot Hills playtest): stages that follow from each other, a world that
        /// tells the story, and somewhere to go shown for every stage that sends you somewhere.</summary>
        [Test]
        public void CamelotHills_Round2()
        {
            var (_, z) = Zones().Single(x => x.res.Contains("zone000_camelot_hills"));
            ChainDef Ch(string id) => z.Chains.Single(c => c.Id == id);
            StageDef St(string c, string s) => Ch(c).Stages.Single(x => x.Id == s);
            // who carries goes somewhere with a name, and what follows a carry happens there, not back at the camp
            foreach (StageDef s in z.Chains.SelectMany(c => c.Stages).Where(s => s.Type is "carry" or "lead"))
                Assert.That(s.GoalName, Is.Not.Empty, $"{s.Id}: where it goes, in words");
            StageDef a3 = St("camelot_hills_bandit_hollow", "a3"), a4 = St("camelot_hills_bandit_hollow", a3.OnSuccess);
            Assert.That(Math.Sqrt(Math.Pow(a4.Center[0] - a3.Safe[0], 2) + Math.Pow(a4.Center[1] - a3.Safe[1], 2)), Is.LessThan(90),
                "Ranulf comes to the tower the chests went to");
            StageDef g2 = St("camelot_hills_orchard_spriggarn", "g2"), g3 = St("camelot_hills_orchard_spriggarn", g2.OnSuccess);
            Assert.That(Math.Sqrt(Math.Pow(g3.Center[0] - g2.Safe[0], 2) + Math.Pow(g3.Center[1] - g2.Safe[1], 2)), Is.LessThan(60),
                "Old Knotbark comes to the farm the sheaves went to");
            // the cages: people in them, keybearers, then the road home
            StageDef t1 = St("ch_taken_travellers", "t1"), t2 = St("ch_taken_travellers", t1.OnSuccess);
            Assert.That(t1.Keys && t1.HandOn && t1.Keeper != null, Is.True);
            Assert.That(t1.Marks.All(m => !string.IsNullOrEmpty(m.Who)), "everyone caged has a name");
            Assert.That(t2.Type, Is.EqualTo("lead"));
            Assert.That(t2.Safe, Is.Not.Null);
            Assert.That(t2.Path.Count, Is.GreaterThanOrEqualTo(2), "the road down, not a straight line");
            // the roadblocks: standing while the gang holds the road, sawn up one by one, then the toll-keeper
            StageDef o1 = St("camelot_hills_bandit_hollow", "o1"), o2 = St("camelot_hills_bandit_hollow", o1.OnSuccess);
            StageDef o3 = St("camelot_hills_bandit_hollow", o2.OnSuccess);
            Assert.That(o1.Props.Count, Is.EqualTo(3));
            Assert.That(o2.Repairs.Count, Is.EqualTo(o1.Props.Count));
            for (int i = 0; i < o2.Repairs.Count; i++)
                Assert.That(o2.Repairs[i][0], Is.EqualTo(o1.Props[i].At[0]), "sawn where they stood");
            Assert.That(o2.RepairModel, Is.EqualTo(o1.Props[0].Model));
            Assert.That(o2.HandOn, Is.True, "the sawyer goes on into the toll-keeper's attack");
            Assert.That(o3.Type == "defend" && o3.Boss != null, Is.True);
            // every holding-on-to-something stage has the thing to see (no "taking down roadblocks" with nothing there)
            foreach (StageDef s in z.Chains.SelectMany(c => c.Stages).Where(s => s.Type == "defend" && s.Id.StartsWith("o")))
                Assert.That(s.Repairs.Count > 0 || s.Boss != null, $"{s.Id} {s.Objective}: nothing to see being done");
        }

        [Test]
        public void Round2Fields_Parse()
        {
            const string json = @"{""zone"":0,""chains"":[{""id"":""t"",""title"":""T"",""stages"":[
                {""id"":""a"",""type"":""rescue"",""keys"":true,""hand_on"":true,""keeper"":{""name"":""jailer""},
                 ""marks"":[{""at"":[1,2],""who"":""Gwen""}],""captive"":{""name"":""x""},""safe"":[3,4],""goal_name"":""the tower""},
                {""id"":""b"",""type"":""lead"",""follow_m"":20,""path"":[[1,1],[2,2]],""safe"":[3,4]},
                {""id"":""c"",""type"":""defend"",""props"":[{""at"":[5,6,7,100],""model"":32100}],""repair_guards"":2,""repair_wave"":3,
                 ""boss"":{""name"":""Hob""},""boss_after_s"":4}]}]}";
            var c = JsonConvert.DeserializeObject<ZoneEventsDef>(json).Chains[0];
            Assert.That(c.Stages[0].Keys && c.Stages[0].HandOn, Is.True);
            Assert.That(c.Stages[0].Keeper.Name, Is.EqualTo("jailer"));
            Assert.That(c.Stages[0].Marks[0].Who, Is.EqualTo("Gwen"));
            Assert.That(c.Stages[0].GoalName, Is.EqualTo("the tower"));
            Assert.That(c.Stages[1].FollowM, Is.EqualTo(20));
            Assert.That(c.Stages[1].Path.Count, Is.EqualTo(2));
            Assert.That(c.Stages[2].Props[0].Model, Is.EqualTo(32100));
            Assert.That(c.Stages[2].Props[0].At[3], Is.EqualTo(100));
            Assert.That(c.Stages[2].RepairGuards, Is.EqualTo(2));
            Assert.That(c.Stages[2].RepairWave, Is.EqualTo(3));
            Assert.That(c.Stages[2].BossAfterS, Is.EqualTo(4));
        }
    }
}
