using System;
using System.Collections.Concurrent;
using System.Numerics;
using System.Reflection;
using DOL.GS.PacketHandler;
using DOL.Logging;

namespace DOL.GS
{
    /// <summary>
    /// A player's melee blow refused as out of range or not in view (2026-12-04, owner: "sometimes it seems the mobs are
    /// bugged and I can't attack them (as if they're out of reach)" - beside the monster, in place for a backstab): the
    /// whole of what the server judged it on, one MELEE_REFUSED line in the log (and to a GM in the chat) - where it has
    /// the two of them and the walkable floor under each, the flat and the true distance against the reach, which way
    /// each faces, and the two halves of the view test. At most two lines a second for a player.
    /// </summary>
    public static class MeleeRefusalLog
    {
        private static readonly Logger log = LoggerManager.Create(MethodBase.GetCurrentMethod().DeclaringType);
        private static readonly ConcurrentDictionary<string, long> _last = new();

        public static void Note(GameLiving owner, GameObject target, int attackRange, string result)
        {
            try
            {
                if (owner is not GamePlayer p || target == null)
                    return;
                long now = GameLoop.GameLoopTime;
                if (_last.TryGetValue(p.ObjectId, out long at) && now - at < 500)
                    return;
                _last[p.ObjectId] = now;
                IPathfindingMgr nav = PathfindingProvider.Instance;
                Zone zone = p.CurrentZone;
                bool mesh = nav != null && nav.IsAvailable && zone != null && nav.HasNavmesh(zone);
                string Floor(GameObject o)
                {
                    if (!mesh)
                        return "?";
                    Vector3? f = nav.GetClosestPoint(zone, new Vector3(o.X, o.Y, o.Z), 8, 8, 1200, nav.DefaultFilters);
                    return f.HasValue ? ((int) f.Value.Z).ToString() : "none";
                }
                double flat = Math.Sqrt(Math.Pow(p.X - target.X, 2) + Math.Pow(p.Y - target.Y, 2));
                string line = $"MELEE_REFUSED {result} player={p.Name} at={p.X},{p.Y},{p.Z} floor={Floor(p)} heading={p.Heading} " +
                    $"target=\"{target.Name}\" oid={target.ObjectID} at={target.X},{target.Y},{target.Z} floor={Floor(target)} heading={target.Heading} " +
                    $"speed={(target as GameLiving)?.CurrentSpeed ?? 0} flat={flat:0} dist3d={p.GetDistanceTo(target)} dz={target.Z - p.Z} reach={attackRange} " +
                    $"inFront120={p.IsObjectInFront(target, 120)} targetInView={p.TargetInView} region={p.CurrentRegionID}";
                log.Info(line);
                if (p.Client?.Account?.PrivLevel > 1)
                    p.Out.SendMessage(line, eChatType.CT_System, eChatLoc.CL_SystemWindow);
            }
            catch (Exception e)
            {
                log.Debug($"MeleeRefusalLog: {e.Message}");
            }
        }
    }
}
