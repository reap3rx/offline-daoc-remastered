using System;
using System.Collections.Concurrent;
using System.Linq;
using System.Numerics;
using System.Reflection;
using DOL.Events;
using DOL.GS.Keeps;
using DOL.Logging;

namespace DOL.GS
{
    /// <summary>
    /// A monster or NPC put on the ground as it spawns (owner 2026-12-03: "if they do spawn in, can we have them do a check
    /// to see if they're on the ground? Maybe that'll fix bad placements where they end up in the air"): the walkable
    /// surface (the zone's navmesh - terrain, floors, bridges, decks) straight under or over the spawn spot, within 30 m
    /// up or down and under a metre to the side; more than 1.2 m off it, and the spawn moves onto it. With no floor under
    /// it at all and ground well below it within 8 m to the side, it steps onto that ground (a spawn left hanging over
    /// water or off a cliff edge). Left alone: flyers
    /// and swimmers, anything in the water, keep guards (on walls the navmesh may not reach), houses, boats and siege,
    /// and a zone with no navmesh.
    /// </summary>
    public static class GroundSnap
    {
        private static readonly Logger log = LoggerManager.Create(MethodBase.GetCurrentMethod().DeclaringType);

        public const float Tolerance = 48f;          // 1.2 m: closer than this is on the ground already
        public const float Side = 32f;               // 0.8 m: it stays where it was put
        public const float Reach = 1200f;            // 30 m up or down
        public const float Wide = 320f;              // 8 m: how far to the side a hanging spawn looks for ground

        private static readonly ConcurrentDictionary<ushort, int> ByZone = new();
        private static int _total;

        /// <summary>Whether a spawn at z belongs on a floor found at (fx, fy, fz): far enough off it, the floor right under
        /// or over it, and not a creature of the water (spawned at or below the water with the floor further down).</summary>
        public static bool Belongs(float x, float y, float z, Vector3 floor, int waterlevel)
        {
            if (Math.Abs(floor.Z - z) <= Tolerance)
                return false;
            if (Math.Abs(floor.X - x) > Side || Math.Abs(floor.Y - y) > Side)
                return false;
            if (waterlevel > 0 && z <= waterlevel + Tolerance && floor.Z < waterlevel)
                return false;                         // (in the water: a fish, a water monster, someone swimming)
            return true;
        }

        /// <summary>Whether a spawn with no floor right under it (owner 2026-12-03: event marksmen "spawned in the air and
        /// not coming down" - over the lake off the Dergan Island beach) is hanging in the air over the ground found a few
        /// steps to the side: that ground well below it. A creature of the water at the surface by a shore, or a spawn level
        /// with a ledge beside it, is not.</summary>
        public static bool Hanging(float x, float y, float z, Vector3 near, int waterlevel)
        {
            if (near.Z >= z - Tolerance)
                return false;
            if (Math.Abs(near.X - x) > Wide || Math.Abs(near.Y - y) > Wide)
                return false;
            if (waterlevel > 0 && z <= waterlevel + Tolerance)
                return false;                         // (at or in the water)
            return true;
        }

        /// <summary>Where a spawn goes when the floor nearest it is over it (owner 2026-12-03: the curmudgeons in the air
        /// over their camp - the nearest floor to a spawn by a lean-to was its roof): under the ground with nothing walkable
        /// beneath it, it comes up onto that floor; with walkable ground beneath, that ground is its place (and if it is on
        /// it already, it stays). A floor under or level with it is the floor.</summary>
        public static Vector3? Landing(float z, Vector3 floor, Vector3? beneath)
        {
            if (floor.Z <= z + Tolerance || beneath == null)
                return floor;
            return z - beneath.Value.Z <= Tolerance ? null : beneath;
        }

        /// <summary>How much higher or lower than you a thing may stand and still be struck when it is within reach on
        /// the flat (owner 2026-12-04: beside a monster, in place for a backstab, and "out of range" - the game draws a
        /// monster on its ground whenever the server has it within 4 m of that, while a blow's reach was measured through
        /// the air: 3.2 m for a player, so a metre or two of height the screen never showed put it out of reach).</summary>
        public const int ReachHeight = 128;

        /// <summary>Within a blow's reach: by the straight distance, or within it on the flat with no more than
        /// ReachHeight between the two heights.</summary>
        public static bool InReach(int dx, int dy, int dz, int reach)
        {
            if (reach < 0)
                return false;
            long flat = (long) dx * dx + (long) dy * dy;
            long r = (long) reach * reach;
            if (flat > r)
                return false;
            return flat + (long) dz * dz <= r || Math.Abs(dz) <= ReachHeight;
        }

        public static bool InReach(GameObject a, GameObject b, int reach) =>
            a != null && b != null && a.CurrentRegionID == b.CurrentRegionID && InReach(a.X - b.X, a.Y - b.Y, a.Z - b.Z, reach);

        /// <summary>Whether the rule is for this one at all: not a flyer or a swimmer, a keep's guard or piece, a boat or
        /// siege engine, anything in a house; not a bot or a pet (they follow people onto places the navmesh hasn't got,
        /// and have their own footing); and of the ones a script made (not from the world's own list), only monsters -
        /// a script's townsfolk stand where it put them (an upper floor the navmesh hasn't got).</summary>
        public static bool Covers(GameNPC npc)
        {
            if (npc == null || npc.CurrentRegion == null || npc.CurrentRegion.IsHousing || npc.HouseNumber > 0 || npc.KeepsPlacedHeight)
                return false;
            if ((npc.Flags & (GameNPC.eFlags.FLYING | GameNPC.eFlags.SWIMMING)) != 0)
                return false;
            if (npc is GameKeepGuard || npc is IKeepItem || npc is GameMovingObject || npc is GameBot)
                return false;
            if (npc.Brain is DOL.AI.Brain.IControlledBrain)
                return false;
            if (string.IsNullOrEmpty(npc.InternalID) && npc.Realm != eRealm.None)
                return false;
            return true;
        }

        /// <summary>THE rule (owner 2026-12-04: "if the navmesh is above, move up to it. If it's below, move down to it. If
        /// on, good to go"): where one standing at this spot belongs - the walkable floor in its own column when it is
        /// more than Tolerance off it (not a roof over ground it already stands on; not a creature of the water), or the
        /// ground a few steps aside when it hangs over nothing. Null: it is where it should be, or there is no floor to
        /// put it on.</summary>
        public static Vector3? Place(GameNPC npc, Vector3 at)
        {
            if (!Covers(npc))
                return null;
            IPathfindingMgr nav = PathfindingProvider.Instance;
            if (nav == null || !nav.IsAvailable)
                return null;
            Zone zone = npc.CurrentRegion.GetZone((int) at.X, (int) at.Y);
            if (zone == null || !nav.HasNavmesh(zone))
                return null;
            Vector3? floor = nav.GetClosestPoint(zone, at, Side, Side, Reach, nav.DefaultFilters);
            if (floor == null)
            {
                // nothing walkable right under it: off a cliff's edge or out over open water. Hanging in the air over
                // ground a few steps away, it goes onto that ground; anything else is left where it was put
                Vector3? near = nav.GetClosestPoint(zone, at, Wide, Wide, Reach, nav.DefaultFilters);
                if (near == null || !Hanging(at.X, at.Y, at.Z, near.Value, zone.Waterlevel))
                    return null;
                return near;
            }
            if (floor.Value.Z > at.Z + Tolerance)
                floor = Landing(at.Z, floor.Value, nav.GetFloorBeneath(zone, at, Reach, nav.DefaultFilters));
            if (floor == null || !Belongs(at.X, at.Y, at.Z, floor.Value, zone.Waterlevel))
                return null;
            return new Vector3(at.X, at.Y, floor.Value.Z);
        }

        /// <summary>As it spawns or is moved somewhere (GameNPC.AddToWorld, once the place it was given is the place it
        /// reads: until 2026-12-04 this ran first and read the place it had LAST stood - nowhere for a script's new
        /// monster, so it did nothing; where it died for one coming back, so a monster that died off the floor came back
        /// at its spawn with the height of the ground where it died, in the air or under the grass, and kept that).</summary>
        public static bool Apply(GameNPC npc)
        {
            try
            {
                if (npc == null || npc is GamePlayer)
                    return false;
                var at = new Vector3(npc.RealX, npc.RealY, npc.RealZ);
                if (Place(npc, at) is not Vector3 to)
                    return false;
                npc.X = (int) Math.Round(to.X);
                npc.Y = (int) Math.Round(to.Y);
                npc.Z = (int) Math.Round(to.Z);
                Count(npc, at, to, "spawn");
                return true;
            }
            catch (Exception e)
            {
                log.Debug($"GroundSnap {npc?.Name}: {e.Message}");
                return false;
            }
        }

        private sealed class Stamp { public long Next; public int Fixes; }
        private static readonly System.Runtime.CompilerServices.ConditionalWeakTable<GameNPC, Stamp> Watched = new();
        public const int WatchEveryMs = 2500;

        /// <summary>While it stands (its brain's think, every WatchEveryMs): the same rule. A monster that stopped or was
        /// put somewhere off the floor - by anything, known or not - is on it within a few seconds, and what was found is
        /// in the log (GROUND_FIX) with where and how it stood, so the cause can be read afterwards.</summary>
        public static bool Watch(GameNPC npc)
        {
            try
            {
                if (npc == null || !npc.IsAlive || npc.ObjectState is not GameObject.eObjectState.Active || npc.IsMoving)
                    return false;
                Stamp st = Watched.GetOrCreateValue(npc);
                long now = GameLoop.GameLoopTime;
                if (now < st.Next)
                    return false;
                st.Next = now + WatchEveryMs + npc.ObjectID % 400;
                var at = new Vector3(npc.X, npc.Y, npc.Z);
                if (Place(npc, at) is not Vector3 to)
                    return false;
                bool atSpawn = npc.SpawnPoint != null && Math.Abs(npc.SpawnPoint.X - at.X) <= 25 && Math.Abs(npc.SpawnPoint.Y - at.Y) <= 25;
                npc.movementComponent.PlaceAt(to);
                if (atSpawn)                                 // (its spawn point had the bad height: it would come back to it)
                    npc.SpawnPoint = new Point3D((int) Math.Round(to.X), (int) Math.Round(to.Y), (int) Math.Round(to.Z));
                st.Fixes++;
                Count(npc, at, to, atSpawn ? "standing at its spawn" : "standing");
                return true;
            }
            catch (Exception e)
            {
                log.Debug($"GroundSnap watch {npc?.Name}: {e.Message}");
                return false;
            }
        }

        private static int _logged;

        static void Count(GameNPC npc, Vector3 at, Vector3 to, string when)
        {
            Zone zone = npc.CurrentRegion?.GetZone((int) to.X, (int) to.Y);
            if (zone != null)
                ByZone.AddOrUpdate(zone.ID, 1, (_, n) => n + 1);
            System.Threading.Interlocked.Increment(ref _total);
            // each one in the log once the world is up (the first few thousand: a flood would say so by itself)
            if (GameServer.Instance?.ServerStatus == EGameServerStatus.GSS_Open && System.Threading.Interlocked.Increment(ref _logged) <= 5000)
                log.Info($"GROUND_FIX {when} name=\"{npc.Name}\" oid={npc.ObjectID} class={npc.GetType().Name} brain={npc.Brain?.GetType().Name} " +
                    $"zone={zone?.ID} from={at.X:0},{at.Y:0},{at.Z:0} to={to.X:0},{to.Y:0},{to.Z:0} dz={to.Z - at.Z:0} " +
                    $"fight={(npc.InCombat ? 1 : 0)} script={(string.IsNullOrEmpty(npc.InternalID) ? 1 : 0)} " +
                    $"spawn={npc.SpawnPoint?.X},{npc.SpawnPoint?.Y},{npc.SpawnPoint?.Z}");
        }

        [GameServerStartedEvent]
        public static void OnServerStarted(DOLEvent e, object sender, EventArgs args)
        {
            // what the first spawns needed: a line for the log (and the zone audits - a zone with many is placing badly)
            log.Info($"GROUND SNAP: {_total} spawns put on the ground" + (ByZone.IsEmpty ? "" : " - most in zones " +
                string.Join(", ", ByZone.OrderByDescending(k => k.Value).Take(8).Select(k => $"{k.Key} ({k.Value})"))));
        }
    }
}
