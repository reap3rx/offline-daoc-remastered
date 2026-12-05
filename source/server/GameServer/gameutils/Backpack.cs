using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Reflection;
using DOL.Database;
using DOL.Events;
using DOL.GS.DynamicEvents;
using DOL.GS.PacketHandler;
using DOL.Logging;

namespace DOL.GS
{
    /// <summary>
    /// Bag upgrades (owner 2026-12-04: "remove the encumbrance mechanic, and offer bag upgrades in the Marks of Valor
    /// merchant. Each time you buy a bag upgrade, you'll get one new inventory slot. Let's make it a maximum of 100 slot
    /// for now ... 50 marks of valor per slot"; per character). The backpack's first 40 places stay where they always were
    /// (eInventorySlot.FirstBackpack .. LastBackpack); the bought ones are FirstBackpackExtra .. (up to 60 of them), kept
    /// on the character (DOLCharactersXCustomParam "bag_slots"). Every "search the backpack" range walks them right after
    /// the 40th (GamePlayerInventory.RangeSlots); the InventoryUpdate packet sends their numbers as 0xFE + a short, and
    /// the new client hears how many there are as a "#BAG|n" line.
    /// </summary>
    public static class Backpack
    {
        private static readonly Logger log = LoggerManager.Create(MethodBase.GetCurrentMethod().DeclaringType);

        public const string Prefix = "#BAG|";
        public const string ItemId = "valor_bag_slot";
        public const int Base = 40;
        public const int MaxExtra = eInventorySlot.LastBackpackExtra - eInventorySlot.FirstBackpackExtra + 1;   // 60: 100 in all
        public const int Price = 50;                     // Marks of Valor a place
        private const string ParamKey = "bag_slots";

        private static readonly ConcurrentDictionary<string, int> _unlocked = new();

        public static bool IsExtra(eInventorySlot s) => s >= eInventorySlot.FirstBackpackExtra && s <= eInventorySlot.LastBackpackExtra;

        /// <summary>A backpack place by its number alone: the 40 or one of the bought ones (whether this player has it or not).</summary>
        public static bool IsBackpack(eInventorySlot s) => (s >= eInventorySlot.FirstBackpack && s <= eInventorySlot.LastBackpack) || IsExtra(s);

        public static bool IsBackpack(int s) => IsBackpack((eInventorySlot) s);

        /// <summary>One of this player's backpack places: the 40, or a bought one they have.</summary>
        public static bool IsSlot(GamePlayer p, eInventorySlot s) =>
            (s >= eInventorySlot.FirstBackpack && s <= eInventorySlot.LastBackpack) ||
            (IsExtra(s) && s - eInventorySlot.FirstBackpackExtra < Unlocked(p));

        public static bool IsSlot(GamePlayer p, int s) => IsSlot(p, (eInventorySlot) s);

        /// <summary>The bought places this character has (0 .. MaxExtra).</summary>
        public static int Unlocked(GamePlayer p)
        {
            if (p == null || p.DBCharacter == null)
                return 0;
            return _unlocked.GetOrAdd(p.ObjectId, _ =>
            {
                try
                {
                    return int.TryParse(Record(p)?.Value, out int n) ? Math.Clamp(n, 0, MaxExtra) : 0;
                }
                catch (Exception e)
                {
                    log.Error($"Backpack: could not read {p.Name}'s bag places", e);
                    return 0;
                }
            });
        }

        /// <summary>This player's backpack places in order: the 40, then the bought ones.</summary>
        public static IEnumerable<eInventorySlot> Slots(GamePlayer p)
        {
            for (eInventorySlot s = eInventorySlot.FirstBackpack; s <= eInventorySlot.LastBackpack; s++)
                yield return s;
            int extra = Unlocked(p);
            for (int i = 0; i < extra; i++)
                yield return eInventorySlot.FirstBackpackExtra + i;
        }

        public static int Size(GamePlayer p) => Base + Unlocked(p);

        /// <summary>The slots a min..max inventory search walks for someone with this many bought places: min to max,
        /// with the bought places right after the 40th when the range takes in the whole backpack.</summary>
        public static IEnumerable<eInventorySlot> Range(eInventorySlot minSlot, eInventorySlot maxSlot, int extra)
        {
            if (extra <= 0 || minSlot > eInventorySlot.FirstBackpack || maxSlot < eInventorySlot.LastBackpack)
            {
                for (eInventorySlot i = minSlot; i <= maxSlot; i++)
                    yield return i;
                yield break;
            }
            for (eInventorySlot i = minSlot; i <= eInventorySlot.LastBackpack; i++)
                yield return i;
            for (int k = 0; k < Math.Min(extra, MaxExtra); k++)
                yield return eInventorySlot.FirstBackpackExtra + k;
            for (eInventorySlot i = eInventorySlot.LastBackpack + 1; i <= maxSlot; i++)
                yield return i;
        }

        private static DbCoreCharacterXCustomParam Record(GamePlayer p) =>
            DOLDB<DbCoreCharacterXCustomParam>.SelectObject(
                DB.Column("DOLCharactersObjectId").IsEqualTo(p.ObjectId).And(DB.Column("KeyName").IsEqualTo(ParamKey)));

        /// <summary>Adds places (up to the most there can be); the number actually added.</summary>
        public static int Unlock(GamePlayer p, int count)
        {
            if (p == null || count <= 0)
                return 0;
            int now = Unlocked(p);
            int add = Math.Min(count, MaxExtra - now);
            if (add <= 0)
                return 0;
            int value = now + add;
            try
            {
                DbCoreCharacterXCustomParam rec = Record(p);
                if (rec == null)
                    GameServer.Database.AddObject(new DbCoreCharacterXCustomParam(p.ObjectId, ParamKey, value.ToString()));
                else
                {
                    rec.Value = value.ToString();
                    GameServer.Database.SaveObject(rec);
                }
            }
            catch (Exception e)
            {
                log.Error($"Backpack: could not save {p.Name}'s bag places", e);
                return 0;
            }
            _unlocked[p.ObjectId] = value;
            Send(p);
            return add;
        }

        /// <summary>The Valor Quartermaster's "Bag upgrade": number places at Price Marks each, as many as can be had.</summary>
        public static void Buy(GamePlayer p, int number, GameObject from)
        {
            int left = MaxExtra - Unlocked(p);
            if (left <= 0)
            {
                p.Out.SendMessage($"Your backpack already has all {Base + MaxExtra} places.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                return;
            }
            number = Math.Clamp(number, 1, left);
            long cost = (long) Price * number;
            if (PlayerWallet.Total(p, EventTokenMerchant.MarkId) < cost)
            {
                p.Out.SendMessage($"That's {cost} Marks of Valor - you haven't enough.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                return;
            }
            if (!PlayerWallet.Pay(p, EventTokenMerchant.MarkId, cost, from))
                return;
            int got = Unlock(p, number);
            p.Out.SendMessage($"Your backpack grows by {got} place{(got > 1 ? "s" : "")}: {Size(p)} of {Base + MaxExtra}.",
                eChatType.CT_Merchant, eChatLoc.CL_SystemWindow);
        }

        public static void Send(GamePlayer p)
        {
            if (p?.Out != null)
                NewClient.Send(p, Prefix + Unlocked(p));
        }

        [GameServerStartedEvent]
        public static void OnServerStart(DOLEvent e, object sender, EventArgs args)
        {
            GameEventMgr.AddHandler(GamePlayerEvent.GameEntered, new DOLEventHandler(PlayerEntered));
            GameEventMgr.AddHandler(GamePlayerEvent.Quit, new DOLEventHandler(PlayerQuit));
        }

        [GameServerStoppedEvent]
        public static void OnServerStopped(DOLEvent e, object sender, EventArgs args)
        {
            GameEventMgr.RemoveHandler(GamePlayerEvent.GameEntered, new DOLEventHandler(PlayerEntered));
            GameEventMgr.RemoveHandler(GamePlayerEvent.Quit, new DOLEventHandler(PlayerQuit));
        }

        private static void PlayerEntered(DOLEvent e, object sender, EventArgs args)
        {
            if (sender is GamePlayer p)
                Send(p);
        }

        private static void PlayerQuit(DOLEvent e, object sender, EventArgs args)
        {
            if (sender is GamePlayer p)
                _unlocked.TryRemove(p.ObjectId, out _);
        }
    }
}
