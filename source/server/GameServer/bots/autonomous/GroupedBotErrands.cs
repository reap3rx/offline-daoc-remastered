using System;
using System.Collections.Generic;
using System.Linq;
using DOL.Database;
using DOL.Events;
using DOL.GS.PacketHandler;

namespace DOL.GS
{
    /// <summary>
    /// World bots in a player's group run their errands where the group stops (owner 2026-12-08: "I don't want the players
    /// to have to manage all of their group gear themselves"). Out of a group they train and shop between their own tasks
    /// (AutonomousObjectiveAssignments); in one they never could, so a bot that stayed with you fell behind on its spec
    /// points, spells and gear. Now, whenever the group is out of combat and a bot is within ErrandReach of its class
    /// trainer it trains there (spec points, new spells and styles, realm abilities), and near a merchant it sells what it
    /// doesn't need and buys what's better - a real trainer and real merchants, its own coin, as it would on its own.
    /// </summary>
    public static class GroupedBotErrands
    {
        public const int ErrandReach = 2000;               // 50 m: the trainer or merchant is in the same street
        const int TickMs = 15_000;

        [GameServerStartedEvent]
        public static void OnServerStarted(DOLEvent e, object sender, EventArgs args) =>
            _ = new ECSGameTimer(null, _ => { Safe(Tick); return TickMs; }, 30_000);

        static void Safe(Action a)
        {
            try { a(); }
            catch (Exception ex) { Console.WriteLine("[GroupedBotErrands] " + ex.Message); }
        }

        static void Tick()
        {
            var seen = new HashSet<Group>();
            foreach (GamePlayer p in ClientService.Instance.GetPlayers())
            {
                Group g = p?.Group;
                if (g == null || !seen.Add(g) || g.IsGroupInCombat())
                    continue;
                foreach (GameBot bot in g.GetMembersInTheGroup().OfType<GameBot>().ToList())
                    if (bot.IsAutonomousWorldBot && !bot.IsTemporaryGroupHelper && bot.IsAlive && !bot.InCombat &&
                        bot.ObjectState == GameObject.eObjectState.Active && !bot.IsOnStableMasterRoute)
                        Safe(() => Errands(bot, g));
            }
        }

        static void Errands(GameBot bot, Group g)
        {
            var near = bot.GetNPCsInRadius((ushort) ErrandReach);
            // the class trainer (spec points, new skills, realm abilities)
            if (bot.HasPendingAutonomousTraining || AutonomousBotRealmAbilities.HasPurchase(bot))
            {
                GameTrainer trainer = near.OfType<GameTrainer>()
                    .Where(t => t.TrainedClass == (eCharacterClass) bot.CharacterClass.ID)
                    .Concat(near.OfType<GameTrainer>().Where(t => t.TrainedClass == eCharacterClass.Unknown))
                    .FirstOrDefault();
                if (trainer != null && bot.TrainPendingSpecializations(trainer, ErrandReach))
                    Tell(g, $"{bot.Name} trains with {trainer.Name}.");
            }
            // the merchants: what it doesn't need sold, then anything better bought
            foreach (GameMerchant m in near.OfType<GameMerchant>())
            {
                for (int i = 0; i < 8; i++)
                {
                    DbInventoryItem trash = AutonomousBotEconomy.FindVendorTrashCandidate(bot);
                    if (trash == null || !AutonomousBotEconomy.TrySellToVendor(bot, m, trash, out _, ErrandReach))
                        break;
                }
                for (int i = 0; i < 4; i++)
                {
                    if (!AutonomousBotEconomy.TryBuyUsefulVendorUpgrade(bot, m, out DbInventoryItem bought, out _, ErrandReach) || bought == null)
                        break;
                    Tell(g, $"{bot.Name} buys {bought.Name} from {m.Name}.");
                }
            }
            // and anything it is carrying that's better than what it wears (a drop it took for later)
            for (int i = 0; i < 4 && AutonomousBotEconomy.TryEquipBestOwnedUpgrade(bot, out _); i++) { }
        }

        static void Tell(Group g, string text)
        {
            foreach (GamePlayer p in g.GetPlayersInTheGroup())
                p.Out.SendMessage(text, eChatType.CT_Group, eChatLoc.CL_SystemWindow);
        }
    }
}
