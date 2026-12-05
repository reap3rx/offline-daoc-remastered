using System;
using System.Globalization;
using System.Numerics;
using DOL.GS.PacketHandler;

namespace DOL.GS.Commands
{
    /// <summary>
    /// /groundcheck [radius] (GM; 2026-12-04, the floating / out-of-reach monsters): where the server has you and every
    /// monster and NPC round you, against the walkable floor under each - one "GC|" line apiece:
    ///   GC|me|x|y|z|floor under|floor above
    ///   GC|oid|name|x|y|z|floor nearest in its column|speed|fighting (0/1)|flat distance to you|3D distance|your reach|its heading
    /// The floor is the navmesh's (blank: none in the column within 30 m). A monster whose z is well off its floor is in
    /// the air or under the ground on the server, whatever the game draws.
    /// </summary>
    [Cmd("&groundcheck", ePrivLevel.GM, "Where the server has you and the monsters round you, against the floor under each", "/groundcheck [radius]")]
    public class GroundCheckCommandHandler : AbstractCommandHandler, ICommandHandler
    {
        static string F(float f) => f.ToString("0", CultureInfo.InvariantCulture);

        public void OnCommand(GameClient client, string[] args)
        {
            GamePlayer p = client?.Player;
            if (p == null)
                return;
            // /groundcheck lift <oid> <dz>: a test's lever - that monster's height changed where it stands (the ground rule
            // should put it back within a few seconds; a blow at it meanwhile shows the reach rule)
            if (args.Length > 3 && args[1] == "lift" && ushort.TryParse(args[2], out ushort oid) && int.TryParse(args[3], out int dz))
            {
                if (p.CurrentRegion.GetObject(oid) is GameNPC lifted)
                {
                    lifted.movementComponent.PlaceAt(new Vector3(lifted.X, lifted.Y, lifted.Z + dz));
                    p.Out.SendMessage($"GC|lifted|{lifted.ObjectID}|{lifted.Name}|{lifted.X}|{lifted.Y}|{lifted.Z}", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                }
                return;
            }
            int radius = args.Length > 1 && int.TryParse(args[1], out int r) ? Math.Clamp(r, 100, 6000) : 2500;
            IPathfindingMgr nav = PathfindingProvider.Instance;
            Zone zone = p.CurrentZone;
            bool mesh = nav != null && nav.IsAvailable && zone != null && nav.HasNavmesh(zone);
            string Floor(Vector3 at, float up, float down)
            {
                if (!mesh)
                    return "";
                Vector3? f = nav.GetClosestPointInBounds(zone, at, new Vector3(-8, -8, -down), new Vector3(8, 8, up), nav.DefaultFilters);
                return f.HasValue ? F(f.Value.Z) : "";
            }
            var me = new Vector3(p.X, p.Y, p.Z);
            p.Out.SendMessage($"GC|me|{p.X}|{p.Y}|{p.Z}|{Floor(me, 48, 1200)}|{Floor(me + new Vector3(0, 0, 49), 1200, 0)}",
                eChatType.CT_System, eChatLoc.CL_SystemWindow);
            int reach = p.attackComponent?.AttackRange ?? 0;
            foreach (GameNPC npc in p.GetNPCsInRadius((ushort) radius))
            {
                var at = new Vector3(npc.X, npc.Y, npc.Z);
                string floor = "";
                if (mesh)
                {
                    Vector3? f = nav.GetClosestPoint(zone, at, 8, 8, 1200, nav.DefaultFilters);
                    floor = f.HasValue ? F(f.Value.Z) : "";
                }
                float flat = Vector2.Distance(new Vector2(p.X, p.Y), new Vector2(npc.X, npc.Y));
                p.Out.SendMessage($"GC|{npc.ObjectID}|{npc.Name}|{npc.X}|{npc.Y}|{npc.Z}|{floor}|{npc.CurrentSpeed}|{(npc.InCombat ? 1 : 0)}|{F(flat)}|{p.GetDistanceTo(npc)}|{reach}|{npc.Heading}",
                    eChatType.CT_System, eChatLoc.CL_SystemWindow);
            }
        }
    }
}
