using System.Collections.Generic;
using DOL.Database;

namespace DOL.GS
{
    /// <summary>
    /// A dropped potion (owner 2026-12-03: "anywhere potions are dropped, it can be any of the potion types"): monsters
    /// (LootOverhaul.ForKill), treasure chests and event reward chests (TreasureChests) all draw from here. The useful
    /// ones - the Quartermaster of Valor's draughts and tonics, the Draught of Swiftness and the Draught of Restoration -
    /// come twice as often as the novelty brews, and the Restoration (a death's constitution, Hardcore's sickness)
    /// twice as often again.
    /// </summary>
    public static class PotionDrops
    {
        public static List<(string Id, int Weight)> Pool()
        {
            var pool = new List<(string, int)>();
            foreach (var v in ValorPotions.Kinds)
                pool.Add((v.Id, 2));
            pool.Add((ValorPotions.SwiftnessId, 2));
            pool.Add((LootUses.RestorationId, 4));
            foreach (var k in NoveltyPotions.Kinds)
                pool.Add((k.Id, 1));
            pool.Add((NoveltyPotions.FlaskId, 1));
            return pool;
        }

        /// <summary>A potion's template, or null when none could be had.</summary>
        public static DbItemTemplate Random()
        {
            List<(string Id, int Weight)> pool = Pool();
            int total = 0;
            foreach (var p in pool)
                total += p.Weight;
            for (int tries = 0; tries < 4; tries++)
            {
                int r = Util.Random(0, total - 1);
                foreach (var (id, w) in pool)
                {
                    if (r < w)
                    {
                        if (GameServer.Database.FindObjectByKey<DbItemTemplate>(id) is DbItemTemplate t)
                            return t;
                        break;
                    }
                    r -= w;
                }
            }
            return null;
        }
    }
}
