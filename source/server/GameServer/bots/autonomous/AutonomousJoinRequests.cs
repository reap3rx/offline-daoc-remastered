using System;
using System.Collections.Concurrent;
using System.Linq;
using DOL.GS.PacketHandler;

namespace DOL.GS;

/// <summary>
/// "Can I join?" said aloud near an autonomous bot party with room: its leader
/// answers and sends you an invitation. Accepting puts you in their group. Mixed
/// parties are led by the human (the bots' party AI follows a player leader), so
/// the leader hands you the lead as you join.
/// </summary>
public static class AutonomousJoinRequests
{
    private static readonly ConcurrentDictionary<string, long> LastAsk = new(StringComparer.OrdinalIgnoreCase);
    private const long AskCooldownMs = 20_000;

    public static bool IsJoinRequest(string text)
    {
        if (string.IsNullOrWhiteSpace(text)) return false;
        string t = " " + text.ToLowerInvariant().Replace("?", " ").Replace("!", " ").Replace(",", " ").Replace(".", " ") + " ";
        if (t.Contains(" join me ") || t.Contains(" join us ") || t.Contains(" join my "))
            return false;
        return t.Contains(" join ") || t.Contains(" lfg ") || t.Contains(" inv me ") || t.Contains(" invite me ") ||
               t.Contains(" room for ") || t.Contains(" can i group ") || t.Contains(" group me ");
    }

    /// <summary>True when the words were a join request that a nearby party answered.</summary>
    public static bool OnPlayerSaid(GamePlayer player, string text)
    {
        if (player?.CurrentRegion == null || !IsJoinRequest(text))
            return false;
        long now = GameLoop.GameLoopTime;
        if (LastAsk.TryGetValue(player.Name, out long last) && now - last < AskCooldownMs)
            return false;

        GameBot speaker = AutonomousBotRegistry.Snapshot()
            .Where(bot => bot.CurrentRegion == player.CurrentRegion && bot.IsWithinRadius(player, WorldMgr.SAY_DISTANCE) &&
                          Joinable(player, bot))
            .OrderBy(bot => bot.GetDistanceTo(player))
            .FirstOrDefault();
        if (speaker == null)
            return false;
        LastAsk[player.Name] = now;
        Group group = speaker.Group;
        GameBot leader = group.LivingLeader as GameBot ?? speaker;

        if (player.Group != null && player.Group.MemberCount > 1)
        {
            AutonomousHelpCalls.Later(speaker, 900, () => speaker.Say($"You're already with a group, {player.Name}. Leave it and ask again."));
            return true;
        }
        AutonomousHelpCalls.Later(leader, 900, () => leader.Say(Pick(
            $"Sure, {player.Name}. Sending you an invite.",
            $"Always room for one more. Inviting you now, {player.Name}.",
            $"Come along, {player.Name}!")));
        AutonomousHelpCalls.Later(leader, 2_200, () => SendInvite(player, leader, group));
        return true;
    }

    private static bool Joinable(GamePlayer player, GameBot bot) =>
        bot.IsAlive && bot.IsAutonomousWorldBot && !bot.IsTemporaryGroupHelper && !bot.IsPlayerLedGroup &&
        bot.Realm == player.Realm && bot.Group is { } group && group != player.Group &&
        group.MemberCount < ServerProperties.Properties.GROUP_MAX_MEMBER &&
        group.LivingLeader is GameBot && !group.GetMembersInTheGroup().Any(member => member is GamePlayer);

    private static void SendInvite(GamePlayer player, GameBot leader, Group group)
    {
        if (player.ObjectState != GameObject.eObjectState.Active || !leader.IsAlive || leader.Group != group)
            return;
        player.Out.SendCustomDialog($"{leader.Name} invites you to join their group. Do you accept?", (p, response) =>
        {
            if (response != 0x01)
                return;
            if (!Joinable(p, leader) || leader.Group != group)
            {
                ChatUtil.SendSystemMessage(p, "That group is no longer available.");
                return;
            }
            if (p.Group != null)
            {
                if (p.Group.MemberCount > 1)
                {
                    ChatUtil.SendSystemMessage(p, "You are already in a group.");
                    return;
                }
                p.Group.RemoveMember(p);
            }
            AutonomousBotGroupCoordinator.ReleaseSessionForPlayer(group);
            if (!group.AddMember(p))
                return;
            group.MakeLeader(p);
            foreach (GameBot bot in group.GetMembersInTheGroup().OfType<GameBot>())
                bot.EnterPlayerLedGroup(p);
            ChatUtil.SendSystemMessage(p, $"You join {leader.Name}'s group. They follow your lead now.");
            if (leader.IsAlive)
                AutonomousHelpCalls.Later(leader, 1_200, () => leader.Say($"Lead the way, {p.Name}."));
        });
    }

    private static string Pick(params string[] lines) => lines[Random.Shared.Next(lines.Length)];
}
