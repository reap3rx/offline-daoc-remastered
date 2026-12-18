using System;
using System.Collections.Generic;
using System.Linq;

namespace DOL.GS
{
    /// <summary>
    /// What quests and events pay in experience (owner 2026-12-03: "We also want to make sure events and quests reward much
    /// better than simply grinding mobs EXP wise. We want the time spent doing events to reward you better than the time
    /// spent grinding mobs"). A share of a level (the files' xp_pct) pays hugely at high levels and next to nothing at low
    /// ones - a level-4 event stage paid about two monsters - because a monster's worth falls from a twentieth of a level
    /// at level 4 to a four-hundredth at 40. So each reward is also measured in time: the files' xp_pct stands for the
    /// minutes the content takes, and those minutes pay better than the same minutes of grinding at your level would. The
    /// reward is whichever is more - the share of a level or the time - so nothing pays less than it did.
    /// </summary>
    public static class ContentXp
    {
        /// <summary>A steady solo pace of even-con kills an hour, travel and rest included: quick at the low levels,
        /// slower as monsters get tougher.</summary>
        public static double KillsPerHour(int level) =>
            level <= 10 ? 80 : level <= 20 ? 80 - (level - 10) * 2.0 : level <= 35 ? 60 - (level - 20) : 45;

        /// <summary>The bonuses a grinder usually has on top (camp bonus, a zone's rate on average).</summary>
        public const double GrindBonuses = 1.15;

        /// <summary>Minutes of play each point of xp_pct stands for: a median quest (70) about 14 minutes, a cull stage
        /// (12) about 5, a boss stage (20) about 8.</summary>
        public const double QuestMinutesPerPct = 0.2, StageMinutesPerPct = 0.4;

        /// <summary>How much better than grinding those minutes pay: quests half again, events twice.</summary>
        public const double QuestBonus = 1.5, EventBonus = 2.0;

        /// <summary>Experience a monster of this level is worth (GameLiving.XPForLiving, the server rules' table).</summary>
        public static long MonsterXp(int level) => GameLiving.XPForLiving[Math.Clamp(level, 0, GameLiving.XPForLiving.Length - 1)];

        /// <summary>One level's experience at this level (0 at 50).</summary>
        public static long LevelXp(int level) =>
            level >= 1 && level < 50 ? GamePlayer.GetExperienceAmountForLevel(level) - GamePlayer.GetExperienceAmountForLevel(level - 1) : 0;

        /// <summary>What an hour of grinding pays at this level.</summary>
        public static double GrindPerHour(int level) => KillsPerHour(level) * MonsterXp(level) * GrindBonuses;

        /// <summary>A quest's experience at your level (before the server's xp rate).</summary>
        public static long Quest(int level, double pct) => Pay(level, pct, QuestMinutesPerPct, QuestBonus);

        /// <summary>An event stage's experience at your level (before the server's xp rate and the contribution medal).</summary>
        public static long EventStage(int level, double pct) => Pay(level, pct, StageMinutesPerPct, EventBonus);

        /// <summary>(claude 2026-12-11, bug doc: breadcrumb XP) "Breadcrumb or crier quests give way too much experience.
        /// Should be none or very minimal." A quest that is only walking and talking - every step a talk or a reach (no
        /// kill, search, encounter, choice, scene or companion), which takes in a town crier's "Word for ..." - pays one
        /// even-con monster's worth at your level, whatever its file says.</summary>
        public static bool IsBreadcrumb(IEnumerable<string> stepTypes)
        {
            var types = stepTypes?.Select(t => (t ?? "").ToLowerInvariant()).ToList();
            return types != null && types.Count > 0 && types.All(t => t is "talk" or "reach");
        }

        /// <summary>A breadcrumb's experience at your level (before the server's xp rate): one even-con monster.</summary>
        public static long Breadcrumb(int level, double pct) => level < 1 || level >= 50 || pct <= 0 ? 0 : MonsterXp(level);

        /// <summary>A story quest's experience at your level (before the server's xp rate): a breadcrumb's, or a quest's.</summary>
        public static long StoryQuest(int level, double pct, IEnumerable<string> stepTypes) =>
            IsBreadcrumb(stepTypes) ? Math.Min(Breadcrumb(level, pct), Quest(level, pct)) : Quest(level, pct);

        static long Pay(int level, double pct, double minutesPerPct, double bonus)
        {
            if (level < 1 || level >= 50 || pct <= 0)
                return 0;
            double share = LevelXp(level) * pct / 100.0;
            double time = GrindPerHour(level) * pct * minutesPerPct / 60.0 * bonus;
            return (long) Math.Max(share, time);
        }

        /// <summary>The server's experience rate (the launcher's XP rate): quests and events keep pace with monsters.</summary>
        public static double Rate => Math.Max(0, ServerProperties.Properties.XP_RATE);
    }
}
