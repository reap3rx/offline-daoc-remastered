using System;
using System.Linq;
using System.Numerics;
using DOL.Database;
using DOL.GS.Keeps;
using DOL.GS.PacketHandler;

namespace DOL.GS
{
    /// <summary>
    /// (claude 2026-12-13, siege controls) Player-side siege helpers for the action-combat siege controls:
    /// which of the operator's targets a catapult / trebuchet aims at, the field repair kit for players, and
    /// deploying a siege kit at a point the client picked (/siegeplace) instead of at the caster's feet.
    /// The pure rules (AimChoice, PlacementInRange, KitKind) are unit tested (UT_PlayerSiegeControls).
    /// </summary>
    public static class PlayerSiegeControls
    {
        public const string GROUND_TARGET_TICK = "siege_controls_gt_tick";
        public const string TARGET_TICK = "siege_controls_target_tick";
        public const string PENDING_PLACEMENT = "siege_controls_place";

        /// <summary>A deploy kit may be set up at most this far from the player (20 m).</summary>
        public const int PLACE_RANGE = 800;
        /// <summary>... and this far above or below the player (a wall walk, a cliff edge).</summary>
        public const int PLACE_MAX_HEIGHT = 400;
        /// <summary>A /siegeplace point is honoured by the kit's spell for this long (cast time, latency).</summary>
        public const int PLACE_EXPIRE_MS = 20_000;

        public enum AimSource { None, Target, Ground }
        public enum KitKind { None, Catapult, Trebuchet, Ballista, Ram }

        // ------------------------------------------------------------------ aim target choice

        public static void NoteGroundTarget(GamePlayer player) =>
            player?.TempProperties.SetProperty(GROUND_TARGET_TICK, GameLoop.GameLoopTime);

        public static void NoteTargetChange(GamePlayer player) =>
            player?.TempProperties.SetProperty(TARGET_TICK, GameLoop.GameLoopTime);

        /// <summary>
        /// Which aim a catapult / trebuchet takes. Rule: whichever of the operator's ground target and target
        /// was chosen MOST RECENTLY wins (the ground-target and target packets stamp the time). The target only
        /// counts when it is a living / door the operator may attack - selecting a friend never steals the aim.
        /// Equal stamps (a player who never set either since login) keep the old order: ground first.
        /// </summary>
        public static AimSource ChooseArtilleryAim(bool groundValid, bool targetUsable, long groundTick, long targetTick)
        {
            if (groundValid && targetUsable)
                return targetTick > groundTick ? AimSource.Target : AimSource.Ground;
            if (groundValid) return AimSource.Ground;
            if (targetUsable) return AimSource.Target;
            return AimSource.None;
        }

        public static AimSource ChooseArtilleryAim(GameSiegeWeapon weapon)
        {
            GameLiving owner = weapon?.Owner;
            if (owner == null) return AimSource.None;
            bool ground = owner.GroundTarget != null && owner.GroundTarget.IsValid;
            bool target = owner.TargetObject is GameLiving living && living != weapon && living.IsAlive &&
                          GameServer.ServerRules.IsAllowedToAttack(owner, living, true);
            // a bot's controller picks its target itself (and never stamps either): its target comes first
            if (owner is not GamePlayer)
                return target ? AimSource.Target : ground ? AimSource.Ground : AimSource.None;
            long groundTick = owner.TempProperties.GetProperty<long>(GROUND_TARGET_TICK, 0L);
            long targetTick = owner.TempProperties.GetProperty<long>(TARGET_TICK, 0L);
            return ChooseArtilleryAim(ground, target, groundTick, targetTick);
        }

        // ------------------------------------------------------------------ field repair kit

        public static DbInventoryItem FindRepairKit(GamePlayer player) => player?.Inventory?.AllItems.FirstOrDefault(i =>
            i != null && i.Count > 0 && i.Id_nb == BotSiegeRuntime.RepairKit &&
            i.SlotPosition >= (int) eInventorySlot.FirstBackpack && i.SlotPosition <= (int) eInventorySlot.LastBackpack);

        /// <summary>
        /// The bots' field repair (AutonomousWorldBotController.Siege: 15% of the weapon's health for one kit,
        /// at most four repairs in its life), for players: instant, the kit is used up only if the repair happens.
        /// </summary>
        public static bool RepairWithKit(GamePlayer player, GameSiegeWeapon weapon, DbInventoryItem kit)
        {
            if (player == null || weapon == null || kit == null) return false;
            if (weapon.Health >= weapon.MaxHealth)
            {
                player.Out.SendMessage("The " + weapon.Name + " doesn't need repairs.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                return false;
            }
            if (weapon.IsMoving)
            {
                player.Out.SendMessage("You can't repair the " + weapon.Name + " while it is moving.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                return false;
            }
            bool done = weapon.Repair(weapon.MaxHealth * 15 / 100, () =>
            {
                lock (player.Inventory.Lock)
                    return kit.Count > 0 && player.Inventory.RemoveCountFromStack(kit, 1);
            });
            if (done)
                player.Out.SendMessage("You use a field siege repair kit: the " + weapon.Name + " is repaired by 15%! (" +
                                       Math.Max(0, 4 - weapon.TimesRepaired) + " repairs left)",
                    eChatType.CT_Important, eChatLoc.CL_SystemWindow);
            else
                player.Out.SendMessage("The " + weapon.Name + " can't be repaired any more.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
            return done;
        }

        // ------------------------------------------------------------------ placement

        public static KitKind KindOfKit(string idNb)
        {
            if (string.IsNullOrEmpty(idNb)) return KitKind.None;
            string id = idNb.ToLowerInvariant();
            if (!id.StartsWith("deploy_") || !id.Contains("siege")) return KitKind.None;
            if (id.Contains("catapult")) return KitKind.Catapult;
            if (id.Contains("trebuchet")) return KitKind.Trebuchet;
            if (id.Contains("ballista")) return KitKind.Ballista;
            if (id.Contains("_ram")) return KitKind.Ram;
            return KitKind.None;
        }

        /// <summary>Only the artillery is placed: a ram is set by its door (SummonSiegeRam's own distance rules).</summary>
        public static bool IsPlaceable(KitKind kind) => kind is KitKind.Catapult or KitKind.Trebuchet or KitKind.Ballista;

        /// <summary>Within PLACE_RANGE across the ground and PLACE_MAX_HEIGHT up or down.</summary>
        public static bool PlacementInRange(int fromX, int fromY, int fromZ, int toX, int toY, int toZ)
        {
            long dx = toX - fromX, dy = toY - fromY;
            return dx * dx + dy * dy <= (long) PLACE_RANGE * PLACE_RANGE && Math.Abs(toZ - fromZ) <= PLACE_MAX_HEIGHT;
        }

        private sealed class PendingPlacement
        {
            public int X, Y, Z;
            public long Tick;
        }

        public static void SetPending(GamePlayer player, int x, int y, int z) =>
            player.TempProperties.SetProperty(PENDING_PLACEMENT, new PendingPlacement { X = x, Y = y, Z = z, Tick = GameLoop.GameLoopTime });

        public static void ClearPending(GameLiving caster) => caster?.TempProperties.RemoveProperty(PENDING_PLACEMENT);

        /// <summary>
        /// Where a summoned catapult / trebuchet / ballista goes. No /siegeplace point (classic use): at the caster's
        /// feet, as always (true). A point: taken (used once) and checked - in range, in the frontier, not in a portal
        /// keep, on the navmesh and in sight of the caster where the navmesh is loaded. False with the reason otherwise.
        /// </summary>
        public static bool TryTakePlacement(GameLiving caster, out Point3D spot, out string error)
        {
            spot = new Point3D(caster.X, caster.Y, caster.Z);
            error = null;
            var pending = caster.TempProperties.GetProperty<PendingPlacement>(PENDING_PLACEMENT);
            if (pending == null) return true;
            caster.TempProperties.RemoveProperty(PENDING_PLACEMENT);
            if (GameLoop.GameLoopTime - pending.Tick > PLACE_EXPIRE_MS) return true;   // stale: a classic use

            if (!PlacementInRange(caster.X, caster.Y, caster.Z, pending.X, pending.Y, pending.Z))
            {
                error = "That spot is too far away to set up siege equipment (20 m at most).";
                return false;
            }
            Region region = caster.CurrentRegion;
            Zone zone = region?.GetZone(pending.X, pending.Y);
            if (zone == null || !zone.IsOF || region.IsDungeon)
            {
                error = "You cannot use siege weapons there!";
                return false;
            }
            var at = new Point3D(pending.X, pending.Y, pending.Z);
            if (region.GetAreasOfSpot(at).OfType<KeepArea>().Any(a => a.Keep != null && a.Keep.IsPortalKeep))
            {
                error = "You cannot use siege weapons there (PK)!";
                return false;
            }
            var nav = PathfindingProvider.Instance;
            if (nav.IsAvailable && nav.HasNavmesh(zone))
            {
                var position = new Vector3(pending.X, pending.Y, pending.Z);
                if (!nav.TrySnapToMesh(zone, ref position, 96))
                {
                    error = "The siege equipment can't stand there.";
                    return false;
                }
                if (Math.Abs(position.Z - pending.Z) > 96 || !nav.HasLineOfSight(zone, new(caster.X, caster.Y, caster.Z + 48),
                        new(position.X, position.Y, position.Z + 48), nav.DefaultFilters))
                {
                    error = "You can't see that spot from here.";
                    return false;
                }
                at = new Point3D((int) Math.Round(position.X), (int) Math.Round(position.Y), (int) Math.Round(position.Z));
            }
            spot = at;
            return true;
        }

        /// <summary>The way a placed engine faces: away from the caster (towards where they were looking).</summary>
        public static ushort PlacedHeading(GameLiving caster, Point3D spot) =>
            caster.GetDistanceTo(spot) < 50 ? caster.Heading : caster.GetHeading(spot);

        /// <summary>
        /// Takes control of a freshly placed engine only when the caster stands close enough to operate it;
        /// otherwise it waits for them (interact with it).
        /// </summary>
        public static void ControlIfNear(GameSiegeWeapon weapon, GameLiving caster)
        {
            if (caster is not GamePlayer player) return;
            if (player.IsWithinRadius(weapon, weapon.SIEGE_WEAPON_CONTROLE_DISTANCE))
                weapon.TakeControl(player);
            else
                player.Out.SendMessage("The " + weapon.Name + " is set up. Walk to it and use it to take control.",
                    eChatType.CT_System, eChatLoc.CL_SystemWindow);
        }
    }
}
