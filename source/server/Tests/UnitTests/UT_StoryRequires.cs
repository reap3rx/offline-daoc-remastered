using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using DOL.GS.DynamicEvents;
using Newtonsoft.Json.Linq;
using NUnit.Framework;

namespace DOL.UnitTests
{
    /// <summary>(claude 2026-12-09, round 3) A story's "requires" is a condition, not one id: "a&amp;b" both, "a,b" either,
    /// "!a" not, "a:ending", "a/step", "a#mark" - and a realm thread's quest may require another zone's quest. Every quest
    /// it names must exist, in this file or another story file.</summary>
    public static class StoryRequires
    {
        static HashSet<string> _all;

        public static HashSet<string> AllQuestIds
        {
            get
            {
                if (_all != null)
                    return _all;
                var asm = typeof(ZoneSiege).Assembly;
                var all = new HashSet<string>();
                foreach (string res in asm.GetManifestResourceNames().Where(n => n.StartsWith("StoryQuests.") && n.EndsWith(".json")))
                {
                    using var r = new StreamReader(asm.GetManifestResourceStream(res)!);
                    foreach (JToken q in JToken.Parse(r.ReadToEnd())["quests"] ?? new JArray())
                        all.Add((string) q["id"]);
                }
                return _all = all;
            }
        }

        public static IEnumerable<string> Ids(string req) =>
            req.Split(',', '&').Select(t => Regex.Split(t.Trim().TrimStart('!'), "[/:#]")[0].Trim()).Where(t => t.Length > 0 && !t.StartsWith("level="));

        public static void Check(ICollection<string> own, string req, string where)
        {
            foreach (string id in Ids(req))
                Assert.That(own.Contains(id) || AllQuestIds.Contains(id), Is.True, $"{where}: requires {id}, which no story file has");
        }
    }
}
