using System;
using System.Collections;
using System.Collections.Generic;
using System.Linq;
using System.Reflection;
using DOL.Database;
using DOL.Events;
using DOL.Logging;

namespace DOL.GS
{
    /// <summary>
    /// Dye merchants sell plain dyes (owner 2026-12-03: "dye merchants still sell cloth leather and enamel dyes. They should
    /// all only sell 'dyes' and those can be used on any item"): once the world is up, every merchant whose wares hold the
    /// old cloth, leather or enamel dyes gets the same wares with each of those swapped for that colour's plain dye
    /// ("&lt;Colour&gt; Dye", a charge of the colour on the Style page) - one of each colour, in the order they stood.
    /// The database's lists stay as they are; nothing is written.
    /// </summary>
    public static class DyeMerchants
    {
        private static readonly Logger log = LoggerManager.Create(MethodBase.GetCurrentMethod().DeclaringType);

        public static bool IsOldDye(DbItemTemplate t) =>
            LootOverhaul.IsDye(t) && !(t.Id_nb ?? "").StartsWith("style_dye_", StringComparison.Ordinal);

        /// <summary>The wares with the old dyes swapped for plain ones (null when there were none to swap).</summary>
        public static List<DbItemTemplate> Swapped(IEnumerable<DbItemTemplate> wares, IReadOnlyDictionary<int, DbItemTemplate> plainByColor)
        {
            var list = wares.ToList();
            if (!list.Any(IsOldDye))
                return null;
            var outList = new List<DbItemTemplate>();
            var colors = new HashSet<int>();
            foreach (var t in list)
            {
                if (!IsOldDye(t))
                {
                    outList.Add(t);
                    continue;
                }
                if (plainByColor.TryGetValue(t.Color, out var plain) && colors.Add(t.Color))
                    outList.Add(plain);
            }
            return outList;
        }

        [GameServerStartedEvent]
        public static void OnServerStarted(DOLEvent e, object sender, EventArgs args)
        {
            _ = new ECSGameTimer(null, _ =>
            {
                try
                {
                    log.Info($"DYE MERCHANTS: {Swap()} merchants sell plain dyes");
                }
                catch (Exception ex)
                {
                    log.Error("Dye merchants", ex);
                }
                return 0;
            }, 20_000);
        }

        static int Swap()
        {
            var plain = LootOverhaul.Dyes().GroupBy(d => d.Color).ToDictionary(g => g.Key, g => g.First());
            var made = new Dictionary<string, MerchantTradeItems>();
            int n = 0;
            foreach (Region region in WorldMgr.GetAllRegions())
            {
                if (region?.Zones == null)
                    continue;
                foreach (Zone zone in region.Zones)
                    foreach (eRealm realm in new[] { eRealm.None, eRealm.Albion, eRealm.Midgard, eRealm.Hibernia })
                        foreach (GameMerchant m in zone.GetNPCsOfZone(realm).OfType<GameMerchant>())
                        {
                            MerchantTradeItems items = m.TradeItems;
                            if (items == null)
                                continue;
                            string id = items.ItemsListID ?? "";
                            if (!made.TryGetValue(id, out MerchantTradeItems swapped))
                            {
                                swapped = null;
                                IDictionary all = items.GetAllItems();
                                var wares = all.Keys.Cast<int>().OrderBy(k => k).Select(k => (DbItemTemplate) all[k]).Where(t => t != null);
                                var list = Swapped(wares, plain);
                                if (list != null)
                                {
                                    swapped = new MerchantTradeItems("plain_dyes:" + id);
                                    for (int i = 0; i < list.Count; i++)
                                        swapped.AddTradeItem(i / MerchantTradeItems.MAX_ITEM_IN_TRADEWINDOWS,
                                            (eMerchantWindowSlot) (i % MerchantTradeItems.MAX_ITEM_IN_TRADEWINDOWS), list[i]);
                                }
                                made[id] = swapped;
                            }
                            if (swapped != null)
                            {
                                m.TradeItems = swapped;
                                n++;
                            }
                        }
            }
            return n;
        }
    }
}
