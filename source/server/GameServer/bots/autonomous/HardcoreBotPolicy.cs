using System;

namespace DOL.GS;

/// <summary>How a mortal bot keeps itself alive in the Hardcore world (owner 2026-12-02: "find a way to make them not
/// die so much ... none have made it to level 10"). Pure rules, so they can be tested; the controller, WorldTalk and the
/// event manager apply them. Smarter behaviour only - no extra raises.</summary>
public static class HardcoreBotPolicy
{
    /// <summary>The hardest con a lone mortal bot plans a camp around: greens. Below level 5 the con table has few or no
    /// greens (at level 1 there are none), so a young bot hunts what is no higher than itself, then below itself.</summary>
    /// (claude 2026-12-20: with the fixed con tiers - MonsterTiers - there are greens at every level, so a mortal bot
    /// plans around greens from level 1; the level steps below are only for a world without tiers.)
    public static ConColor SoloCampCeiling(int level) => MonsterTiers.Enabled ? ConColor.GREEN : level switch
    {
        <= 1 => ConColor.YELLOW,
        <= 4 => ConColor.BLUE,
        _ => ConColor.GREEN,
    };

    /// <summary>May a lone mortal bot pull this one? Greens; a young bot (under 5) what is below it (its own level at 1);
    /// from level 10 a blue too, but only at full health and with nothing else near it to join in.</summary>
    /// (claude 2026-12-20: a tiered monster - nearly all of them - by its tier alone: its level is only where it was
    /// placed, and a young bot pulling "anything below its level" pulled named lieutenants and yellow wolves.)
    public static bool SoloMayPull(int botLevel, int targetLevel, ConColor con, int healthPercent, bool othersNear, bool tiered = false,
        int competence = 50)
    {
        if (tiered)
            return con == ConColor.GREEN ||
                con == ConColor.BLUE && botLevel >= 10 && healthPercent >= 95 && !othersNear && competence >= 40;
        if (botLevel <= 1)
            return targetLevel <= 1;
        if (botLevel <= 4)
            return targetLevel < botLevel;
        if (con <= ConColor.GREEN)
            return true;
        return botLevel >= 10 && con == ConColor.BLUE && healthPercent >= 95 && !othersNear;
    }

    public const int OthersNearRadius = 900;

    /// <summary>A lone mortal bot's choice about an aggressive monster on its road (claude 2026-12-21: "greens only" held at
    /// camps but not on the way - 2,100 blue to orange pulls in 13 hours, a third of all deaths). It takes on a single
    /// green, a single blue from level 10; anything else it goes round, or gives up this camp for another. It never
    /// walks into one it could fight on its own terms: with neither left, a single blue or a pair of greens is fought.
    /// (It is rested by now: RestBeforeTravel.)</summary>
    /// In the standard world (mortal: false; owner 2026-12-22: the better behaviour there too, "a bit more risky") it also
    /// takes on two greens, a single blue at any level and a single yellow from level 5; what it can't go round it
    /// judges as before (AutonomousRouteThreatPolicy.Decide: up to an orange, or a small pack).
    public static RouteThreatAction RoadChoice(int botLevel, ConColor con, int pack, bool bossLike, bool detour, int detours, bool mayRetarget,
        bool mortal = true)
    {
        if (con <= ConColor.GREY && !bossLike)
            return RouteThreatAction.Ignore;
        if (!mortal)
        {
            if (!bossLike && (con <= ConColor.GREEN && pack <= 2 || con <= ConColor.BLUE && pack <= 1 ||
                              con <= ConColor.YELLOW && pack <= 1 && botLevel >= 5))
                return RouteThreatAction.Pull;
            return detour && detours < AutonomousRouteThreatPolicy.MaxDetoursPerThreat
                ? RouteThreatAction.Detour
                : AutonomousRouteThreatPolicy.Decide(con, false, pack, bossLike, false, detours, mayRetarget);
        }
        if (!bossLike && pack <= 1 && (con <= ConColor.GREEN || con == ConColor.BLUE && botLevel >= 10))
            return RouteThreatAction.Pull;
        if (detour && detours < MaxRoadDetours)
            return RouteThreatAction.Detour;
        if (mayRetarget)
            return RouteThreatAction.Retarget;
        return !bossLike && (con <= ConColor.GREEN && pack <= 2 || con == ConColor.BLUE && pack <= 1)
            ? RouteThreatAction.Pull : RouteThreatAction.Ignore;
    }

    public const int MaxRoadDetours = 3;
    /// <summary>A mortal bot may give up a camp for a blocked road this often (others: every ten minutes).</summary>
    public const long RoadRetargetCooldownMs = 2 * 60_000;
    /// <summary>Resting on the road never holds it longer than this, nor again before the pause is over.</summary>
    public const long RoadRestLimitMs = 3 * 60_000, RoadRestPauseMs = 60_000;

    /// <summary>A mortal party this small plans its camps as a careful soloer does, one con up (claude 2026-12-21: pairs
    /// were sent to camps three levels over their heads like a full group, and died as often as soloers).</summary>
    public const int SmallParty = 3;
    /// <summary>(the standard world: up to yellow)</summary>
    public static ConColor SmallPartyCeiling(bool mortal) => mortal ? ConColor.BLUE : ConColor.YELLOW;

    /// <summary>A lone mortal bot losing a fight breaks off: very low, low with a second foe or anything yellow or
    /// worse on it, or three on it at all.</summary>
    /// (claude 2026-12-20: a little sooner - at 35% alone with one, 65% with a second or a yellow - since a bot runs
    /// at its own speed with the thing still hitting its back for the first few seconds.)
    /// (claude 2026-12-21: and by its competence - AutonomousBotCompetence: a green hand panics late, a seasoned one
    /// knows a lost fight a little sooner; up to 5% either way.)
    /// (owner 2026-12-22: the standard world's bots too, but bolder - they fight on far longer, since a death there only
    /// costs time.)
    public static bool ShouldRun(int healthPercent, int foesNow, int hardestCon, int competence = 50, bool mortal = true)
    {
        if (foesNow <= 0)
            return false;
        int read = Math.Clamp((competence - 50) / 5, -5, 5);
        if (!mortal)
            return healthPercent < 15 + read ||
                healthPercent < 35 + read && (foesNow >= 2 || hardestCon >= (int)ConColor.ORANGE) ||
                foesNow >= 3 && healthPercent < 50;
        if (healthPercent < 35 + read)
            return true;
        if (healthPercent < 65 + read && (foesNow >= 2 || hardestCon >= (int)ConColor.YELLOW))
            return true;
        if (hardestCon >= (int)ConColor.ORANGE && healthPercent < 85)
            return true;
        return foesNow >= 3 && healthPercent < 85;
    }

    /// <summary>One foe, nearly beaten - worse off than the bot by half: finishing it is safer than turning its back.</summary>
    public static bool NearlyWon(int healthPercent, int foesNow, int foeHealthPercent) =>
        foesNow == 1 && foeHealthPercent > 0 && foeHealthPercent * 2 <= healthPercent;

    /// <summary>A mortal bot joins an event only with company: grouped, or with this many others already at it or on
    /// their way (claude 2026-12-20: a quarter of the Hardcore bots' event visits ended in their death - mostly a
    /// level 1-5 bot alone against a stage's waves).</summary>
    public const int EventCompanyOthers = 2;

    public static bool EventCompanyOk(bool hardcore, int groupSize, int othersThere) =>
        !hardcore || groupSize >= 2 || othersThere >= EventCompanyOthers;

    /// <summary>How far it looks for guards to run to, and how long it runs.</summary>
    public const int GuardSearchRadius = 7_000;
    public const int RunMs = 20_000;
    public const int RunAwayDistance = 2_400;
    public const int RerunAfterMs = 15_000;

    /// <summary>A mortal bot stays out of a boss fight until it has this many others with it.</summary>
    public const int BossCrewOthers = 3;
    public const int BossWaitMs = 120_000;

    /// <summary>The level a mortal bot needs to join an event: the event's own lowest (not two under, as elsewhere).</summary>
    public static bool EventLevelOk(int botLevel, int eventLow, bool hardcore) => botLevel >= (hardcore ? eventLow : eventLow - 2);
}
