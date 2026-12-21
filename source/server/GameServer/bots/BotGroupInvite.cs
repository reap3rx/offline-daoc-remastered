namespace DOL.GS;

public static class BotGroupInvite
{
    public static bool TryInvite(GamePlayer player, GameBot bot)
    {
        if (player == null || bot == null || player.Realm != bot.Realm)
        {
            if (player != null)
                ChatUtil.SendSystemMessage(player, "Only a bot of your realm will accept the invitation.");
            return false;
        }

        if (player.Group != null && player.Group.Leader != player)
        {
            ChatUtil.SendSystemMessage(player, "You are not the leader of your group.");
            return false;
        }

        if (player.Group != null && player.Group.MemberCount >= ServerProperties.Properties.GROUP_MAX_MEMBER)
        {
            ChatUtil.SendSystemMessage(player, "The group is full.");
            return false;
        }

        if (bot.Group != null)
        {
            bool autonomousGroup = bot.PlayerGroupLeader == null;
            if (!autonomousGroup)
            {
                ChatUtil.SendSystemMessage(player, $"{bot.Name} is already following another player-led group.");
                return false;
            }

            // As in DAoC: a grouped character can't be invited. Ask their party
            // aloud instead ("can I join?") and their leader invites you.
            ChatUtil.SendSystemMessage(player, $"{bot.Name} is already in a group.");
            return false;
        }

        // its persona answers (plan step 3): a soloer may turn you down, in character
        if (bot.PlayerGroupLeader != player && !AutonomousPersonaPlay.AnswerInvite(player, bot))
            return false;

        if (player.Group == null)
        {
            var group = new Group(player);
            GroupMgr.AddGroup(group);
            group.AddMember(player);
        }

        if (!player.Group.AddMember(bot) || !bot.EnterPlayerLedGroup(player))
            return false;

        bot.PathTo(player, bot.MaxSpeed);
        ChatUtil.SendSystemMessage(player, $"{bot.Name} joins your group and starts moving to you.");
        return true;
    }
}
