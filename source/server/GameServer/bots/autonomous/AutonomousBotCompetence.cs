using System;
using System.Collections.Concurrent;
using OfflineDaoc.Population;

namespace DOL.GS;

/// <summary>
/// How good a world bot has become at playing its class (owner 2026-12-21: "be better at their classes quicker" - and
/// the Hardcore world's bots "really struggling to survive"). Before this a world bot's play came from its level alone;
/// its persona's Skill (rolled 0-100 for every bot, "makes mistakes .. clean play") was never used. Now:
///   competence = its Skill (a natural feel for it) + what it has learnt (fights come through, more from close calls)
///                + a little from its level,  0-100 - like a companion's competence, but for every bot
/// It reads monsters' wind-ups better (MonsterMoves.ReadChance), breaks off a losing fight at a better moment
/// (HardcoreBotPolicy.ShouldRun), and takes on harder pulls only once it can (HardcoreBotPolicy.SoloMayPull).
/// A close call also makes a mortal bot wary: it gives up its solo goal and looks for a group (AutonomousObjectiveAssignments).
/// </summary>
public static class AutonomousBotCompetence
{
    public const long WaryMs = 30 * 60_000;                  // a close call makes it look for company this long
    public const long StandardWaryMs = 10 * 60_000;          // (outside the Hardcore world: a closer one, and not for long)
    private static readonly ConcurrentDictionary<long, long> CloseCallAt = new();

    /// <summary>0-100: about 20-30 for a fresh bot of average Skill, 50s after a few hundred fights, high 70s at best.</summary>
    public static int Of(GameBot bot)
    {
        if (bot?.PersistentRecord == null)
            return 50;
        BotPersona p = AutonomousPopulationController.PersonaOf(bot.PersistentRecord);
        return Of(p?.Skill ?? 50, p?.Fights ?? 0, bot.Level);
    }

    public static int Of(int skill, int fights, int level) =>
        (int)Math.Round(Math.Clamp(Math.Clamp(skill, 0, 100) * 0.45 + 45 * (1 - Math.Exp(-Math.Max(0, fights) / 120.0)) +
            Math.Min(10, Math.Max(0, level) / 5.0), 0, 100));

    /// <summary>A fight come through: a lesson learnt (two from a close one), and a mortal bot that nearly died is wary.</summary>
    public static void FightSurvived(GameBot bot, int minHealthPercent, long now)
    {
        if (bot?.PersistentRecord == null || !bot.IsAlive)
            return;
        BotPersona p = AutonomousPopulationController.PersonaOf(bot.PersistentRecord);
        if (p == null)
            return;
        p.Fights += minHealthPercent < 50 ? 2 : 1;
        bot.PersistentRecord.PersonaJson = p.ToJson();         // (saved with its record at the next save)
        if (minHealthPercent < (Hardcore.On ? 40 : 20))
            CloseCallAt[bot.DatabaseID] = now;
    }

    /// <summary>Nearly died not long ago (a mortal bot then looks for a group rather than going out alone again).</summary>
    public static bool Wary(GameBot bot, long now) =>
        bot != null && CloseCallAt.TryGetValue(bot.DatabaseID, out long at) && now - at < (Hardcore.On ? WaryMs : StandardWaryMs);

    public static void Forget(long botId) => CloseCallAt.TryRemove(botId, out _);
}
