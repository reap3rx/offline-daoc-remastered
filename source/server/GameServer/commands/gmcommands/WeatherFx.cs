using System.Linq;
using DOL.GS.PacketHandler;

namespace DOL.GS.Commands
{
    /// <summary>The weather's effects (WeatherEffects) held on you whatever the weather - to see the icons and test the
    /// sums - and the weather where you stand.</summary>
    [CmdAttribute("&wxfx", ePrivLevel.GM, "The weather's effects (test / preview)",
        "'/wxfx' the weather where you stand and its effects on you",
        "'/wxfx all' hold all ten on you (to see the icons)",
        "'/wxfx <0-9>' hold or drop one: 0 deep snow, 1 bitter cold, 2 heat, 3 downpour, 4 charged air, 5 fog, 6 gale, 7 fine, 8 still air, 9 gentle rain",
        "'/wxfx off' the weather's own again")]
    public class WeatherFxCommandHandler : AbstractCommandHandler, ICommandHandler
    {
        public void OnCommand(GameClient client, string[] args)
        {
            GamePlayer p = client?.Player;
            if (p == null)
                return;
            string a = args.Length > 1 ? args[1].ToLowerInvariant() : "";
            if (a == "all")
                WeatherEffects.Forced[p] = (1 << WeatherEffects.N) - 1;
            else if (a == "off")
                WeatherEffects.Forced.TryRemove(p, out _);
            else if (int.TryParse(a, out int i) && i >= 0 && i < WeatherEffects.N)
                WeatherEffects.Forced[p] = (WeatherEffects.Forced.TryGetValue(p, out int m) ? m : 0) ^ (1 << i);
            else if (a != "")
            {
                DisplaySyntax(client);
                return;
            }
            WeatherEffects.Invalidate(p);
            if (WeatherModel.Here(p) is { } w)
                DisplayMessage(client, $"Weather here: {w.Kind} ({WeatherModel.Types[w.Type]}), {w.Temp:0.0} C, rain {w.Rain:0.00}, snow {w.Snow:0.00}, wind {w.Wind:0.0}, fog {w.Fog:0.00}, snow lying {w.SnowDepth:0.00}; next {w.Next}, before {w.Prev}");
            WeatherEffects.State s = WeatherEffects.Of(p);
            var on = Enumerable.Range(0, WeatherEffects.N).Where(k => (s.Mask & (1 << k)) != 0).Select(k => WeatherEffects.Names[k] + ": " + s.Lines[k]).ToList();
            DisplayMessage(client, on.Count == 0 ? "No weather effects on you." : string.Join("\n", on));
        }
    }
}
