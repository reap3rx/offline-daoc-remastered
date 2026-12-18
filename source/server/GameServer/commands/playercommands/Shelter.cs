namespace DOL.GS.Commands
{
    /// <summary>The client says whether there's a roof over the player (owner 2026-12-18: shelter from the weather -
    /// WeatherEffects leaves out the rain's, the wind's and the deep snow's effects under cover). Sent by the client
    /// itself as it changes; says nothing back.</summary>
    [CmdAttribute("&shelter", ePrivLevel.Player, "(the client: a roof over you or not)", "/shelter <0|1>")]
    public class ShelterCommandHandler : AbstractCommandHandler, ICommandHandler
    {
        public void OnCommand(GameClient client, string[] args)
        {
            GamePlayer p = client?.Player;
            if (p == null || args.Length < 2)
                return;
            if (args[1] == "1")
                WeatherEffects.Sheltered[p] = true;
            else
                WeatherEffects.Sheltered.TryRemove(p, out _);
            WeatherEffects.Invalidate(p);
        }
    }
}
