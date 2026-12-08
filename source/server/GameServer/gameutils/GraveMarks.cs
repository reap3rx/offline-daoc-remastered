using System;
using System.Globalization;
using DOL.Events;

namespace DOL.GS;

/// <summary>
/// Your gravestone on the new client's map and minimap (owner 2026-12-07, Bugs and Fixes: "Graves on standard server:
/// When you die, have a grave marker placed on your map/minimap to show where it is"): "#GRAVE|zone|x|y" (the zone's id,
/// its metres) when a grave is raised and when you come into the world with one standing; "#GRAVE|" when you have prayed
/// it away or have none. The Hardcore graveyards' own marks are the client's (hc_ui.gd).
/// </summary>
public static class GraveMarks
{
    [GameServerStartedEvent]
    public static void OnServerStarted(DOLEvent e, object sender, EventArgs args) =>
        GameEventMgr.AddHandler(GamePlayerEvent.GameEntered, OnEntered);

    private static void OnEntered(DOLEvent e, object sender, EventArgs args)
    {
        if (sender is not GamePlayer p)
            return;
        try
        {
            GameGravestone g = p.DBCharacter is { HasGravestone: true } c
                ? WorldMgr.GetRegion((ushort) c.GravestoneRegion)?.FindGraveStone(p) : null;
            if (g != null && g.ObjectState == GameObject.eObjectState.Active)
                Tell(p, g);
            else
                Clear(p);
        }
        catch (Exception)
        {
            // (a mark on the map is never worth a failed log-in)
        }
    }

    public static void Tell(GamePlayer p, GameGravestone g)
    {
        Zone z = g?.CurrentZone;
        if (p == null || z == null)
            return;
        var ci = CultureInfo.InvariantCulture;
        NewClient.Send(p, $"#GRAVE|{z.ID}|{((g.X - z.XOffset) / 40.0).ToString("0.0", ci)}|{((g.Y - z.YOffset) / 40.0).ToString("0.0", ci)}");
    }

    public static void Clear(GamePlayer p)
    {
        if (p != null)
            NewClient.Send(p, "#GRAVE|");
    }
}
