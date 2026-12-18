using System;
using System.Collections.Generic;
using System.Linq;

namespace DOL.GS
{
    /// <summary>
    /// (owner 2026-12-13) Lands closed until their zones are built for the new client: the Shrouded Isles (client
    /// expansion 2 in disabled_expansions) and the Underground Forest. The regions themselves are shut by Region.IsDisabled
    /// (GamePlayer.MoveTo, zone lines, teleporters); this keeps the teleporters from offering them.
    /// </summary>
    public static class ClosedLands
    {
        public const string Line = "The Shrouded Isles are closed to travellers for now.";

        // the teleporters' Shrouded Isles choices: the isles themselves and their towns in each realm
        private static readonly HashSet<string> SiChoices = new(StringComparer.OrdinalIgnoreCase)
        {
            "shrouded isles", "gothwaite", "gothwaite harbor", "wearyall village", "wearyall", "gwyntell", "fort gwyntell",
            "caer diogel", "aegirhamn", "bjarken", "hagall", "knarr", "domnann", "droighaid", "aalid feie", "necht",
        };

        public static bool ShroudedIslesClosed => AutonomousCapnBryGoalCatalog.ShroudedIslesClosed;

        public static bool IsClosedChoice(string text)
        {
            string t = (text ?? "").Trim();
            if (t.Equals("underground forest", StringComparison.OrdinalIgnoreCase))
                return true;
            return ShroudedIslesClosed && SiChoices.Contains(t);
        }

        /// <summary>A teleporter's menu without its Shrouded Isles line while the isles are closed.</summary>
        public static string StripMenu(string message)
        {
            if (!ShroudedIslesClosed || string.IsNullOrEmpty(message))
                return message;
            var lines = message.Split('\n').Where(l => l.IndexOf("[Shrouded Isles]", StringComparison.OrdinalIgnoreCase) < 0);
            return string.Join("\n", lines);
        }
    }
}
