using System.Runtime.CompilerServices;
using DOL.Database;

namespace DOL.GS
{
    /// <summary>
    /// A group's random gear drops go to whoever they were rolled for (owner 2026-12-08: "I don't want the players to have
    /// to manage all of their group gear themselves"). The loot generator rolls a drop for each player and world bot in
    /// the group and makes it for that member's class (ROGMobGenerator); a drop made for a world bot is marked here, and
    /// when it falls (AbstractServerRules.DropLootAt) that bot takes it - wearing it if it is an upgrade, keeping it to sell
    /// if not - instead of it going into the player's bags. A player's own drops go the usual way.
    /// </summary>
    public static class GroupLoot
    {
        static readonly ConditionalWeakTable<DbItemTemplate, GameBot> _for = new();

        public static void Intend(DbItemTemplate item, GameLiving member)
        {
            if (item != null && member is GameBot { IsAutonomousWorldBot: true, IsTemporaryGroupHelper: false } bot)
                _for.AddOrUpdate(item, bot);
        }

        /// <summary>The world bot a drop was made for, if any (the tests).</summary>
        public static GameBot IntendedFor(DbItemTemplate item) => item != null && _for.TryGetValue(item, out GameBot bot) ? bot : null;

        /// <summary>The world bot a drop was made for, while it can still take it (alive, here, near the kill).</summary>
        public static GameBot IntendedBot(DbItemTemplate item, GameObject near)
        {
            if (item == null || !_for.TryGetValue(item, out GameBot bot))
                return null;
            if (!bot.IsAlive || bot.ObjectState != GameObject.eObjectState.Active || near == null ||
                bot.CurrentRegion != near.CurrentRegion || !bot.IsWithinRadius(near, WorldMgr.VISIBILITY_DISTANCE))
                return null;
            return bot;
        }
    }
}
