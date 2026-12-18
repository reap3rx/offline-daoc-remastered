using DOL.Database;
using DOL.GS.PacketHandler;

namespace DOL.GS.Commands
{
    /// <summary>
    /// (claude 2026-12-13, siege controls) The new client's siege placement: a catapult / trebuchet / ballista deploy
    /// kit set up at a point the player picked (its placement preview) instead of at their feet.
    /// /siegeplace &lt;backpack slot&gt; &lt;x&gt; &lt;y&gt; &lt;z&gt; - region units. The point is checked again by the kit's summon spell
    /// (PlayerSiegeControls.TryTakePlacement: within 20 m, frontier, not a portal keep, on the navmesh, in sight).
    /// A ram kit, or any other item, is used as always (a ram is set by its door's own distance rules).
    /// </summary>
    [CmdAttribute(
        "&siegeplace",
        ePrivLevel.Player,
        "Sets up a siege deploy kit at a chosen spot within 20 m",
        "/siegeplace <slot> <x> <y> <z>")]
    public class SiegePlaceCommandHandler : AbstractCommandHandler, ICommandHandler
    {
        public void OnCommand(GameClient client, string[] args)
        {
            GamePlayer player = client?.Player;
            if (player == null)
                return;
            if (IsSpammingCommand(player, "siegeplace", 500))
                return;
            if (args.Length < 5 || !int.TryParse(args[1], out int slot) || !int.TryParse(args[2], out int x) ||
                !int.TryParse(args[3], out int y) || !int.TryParse(args[4], out int z))
            {
                DisplaySyntax(client);
                return;
            }
            if (slot < (int) eInventorySlot.FirstBackpack || slot > (int) eInventorySlot.LastBackpack)
            {
                player.Out.SendMessage("That is not a backpack slot.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                return;
            }
            DbInventoryItem item = player.Inventory.GetItem((eInventorySlot) slot);
            PlayerSiegeControls.KitKind kind = PlayerSiegeControls.KindOfKit(item?.Id_nb);
            PlayerSiegeControls.ClearPending(player);
            // (anything that isn't a catapult / trebuchet / ballista kit - the client guesses kits by name - is simply
            // used, as its own use would)
            if (PlayerSiegeControls.IsPlaceable(kind))
            {
                if (!PlayerSiegeControls.PlacementInRange(player.X, player.Y, player.Z, x, y, z))
                {
                    player.Out.SendMessage("That spot is too far away to set up siege equipment (20 m at most).", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                    return;
                }
                PlayerSiegeControls.SetPending(player, x, y, z);
            }
            player.UseSlot(slot, 1);       // (as the client's own use: the kit's summon spell takes the point)
        }
    }
}
