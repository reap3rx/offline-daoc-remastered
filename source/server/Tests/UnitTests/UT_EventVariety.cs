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
            "rescue", "beacons", "carry", "track", "disrupt", "burn" };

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
    }
}
