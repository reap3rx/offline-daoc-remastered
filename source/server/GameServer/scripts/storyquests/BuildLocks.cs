using System;
using System.Collections.Concurrent;
using System.Globalization;
using System.Linq;
using DOL.Events;

namespace DOL.GS.StoryQuests
{
    /// <summary>
    /// Doors of buildings placed with the new client's build tool (they have no server door: the client opens them) that
    /// stay shut until a story has started (owner 2026-12-08: "the grain store being closed until the quest is accepted
    /// will be a nice touch"). "#BLOCK|zone|x|y|r|words;..." (zone metres; words: why it won't open) lists the locks
    /// still shut for you - sent when you come into the world and whenever your stories change; "#BLOCK|" none.
    /// </summary>
    public static class BuildLocks
    {
        public const string Prefix = "#BLOCK|";

        public readonly record struct Lock(int Zone, double X, double Y, double R, string Quest, string Words);

        /// <summary>Each lock opens for good once its story is taken (and stays open after it is done).</summary>
        public static readonly Lock[] All =
        {
            // Ryan's grain store in Mag Mell (the build tool's "Grain Store", Short Measures)
            new(200, 720.53, 207.99, 6.0, "short_measures", "The grain store is locked. Reeve Cathbad keeps the key."),
        };

        static readonly ConcurrentDictionary<GamePlayer, string> _sent = new();

        [GameServerStartedEvent]
        public static void OnServerStarted(DOLEvent e, object sender, EventArgs args)
        {
            GameEventMgr.AddHandler(GamePlayerEvent.GameEntered, OnEntered);
            GameEventMgr.AddHandler(GamePlayerEvent.Quit, OnQuit);
        }

        static void OnEntered(DOLEvent e, object sender, EventArgs args)
        {
            if (sender is GamePlayer p)
            {
                _sent.TryRemove(p, out _);
                Tell(p);
            }
        }

        static void OnQuit(DOLEvent e, object sender, EventArgs args)
        {
            if (sender is GamePlayer p)
                _sent.TryRemove(p, out _);
        }

        public static bool Shut(GamePlayer p, Lock l) => StoryQuestManager.Doing(p, l.Quest) == null && !StoryQuestManager.Done(p, l.Quest);

        public static string Line(GamePlayer p)
        {
            var ci = CultureInfo.InvariantCulture;
            return Prefix + string.Join(";", All.Where(l => Shut(p, l)).Select(l =>
                $"{l.Zone}|{l.X.ToString("0.##", ci)}|{l.Y.ToString("0.##", ci)}|{l.R.ToString("0.##", ci)}|{l.Words}"));
        }

        /// <summary>Sends your locks when they changed (cheap to call on every story change).</summary>
        public static void Tell(GamePlayer p)
        {
            if (p?.Client == null)
                return;
            try
            {
                string line = Line(p);
                if (_sent.TryGetValue(p, out string was) && was == line)
                    return;
                _sent[p] = line;
                NewClient.Send(p, line);
            }
            catch (Exception)
            {
                // (a shut door is never worth a failed log-in)
            }
        }
    }
}
