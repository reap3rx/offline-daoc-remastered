using System;
using System.Collections.Concurrent;
using System.Linq;
using DOL.AI.Brain;
using DOL.GS.PacketHandler;

namespace DOL.GS.DynamicEvents
{
    /// <summary>(claude 2026-12-11, bug doc: captured towns) The realm's people in a place an event's monsters hold
    /// (an "occupy" stage) are their captives until it is taken back (owner: "All town NPCs should be gone or at least
    /// become hostages ... sitting down and have a &lt;captured&gt; title. If the town is rescued through completion of
    /// the event, they become normal again. This needs to be the case for all captured towns and areas by events."):
    /// the townsfolk sit, wear "Captured" under their name and won't talk, trade, train or give quests; the guards,
    /// who lost the fight, are driven off (ChainRuntime.Displace's list). All of it is undone when the chain ends.</summary>
    public static class Hostages
    {
        public const string Title = "Captured";
        const long PoseEveryMs = 5000;               // the client draws a person afresh when it comes back into view

        class Captive
        {
            public ChainRuntime By;
            public string Guild;
            public int Roam;
        }

        static readonly ConcurrentDictionary<GameNPC, Captive> _held = new();

        public static bool IsHeld(GameNPC n) => n != null && _held.ContainsKey(n);

        public static int Count(ChainRuntime by) => _held.Count(kv => kv.Value.By == by);

        /// <summary>A guard: one who would fight the occupiers - driven off rather than kept.</summary>
        public static bool IsGuard(GameNPC n) => n is GameGuard || n.Brain is GuardBrain;

        /// <summary>The realm's own people only: not an event's, a bot, a pet, a monster, a merchant of the events, or
        /// the untargetable dressing (ambient pixies).</summary>
        public static bool Takeable(GameNPC n) =>
            n != null && n is not EventNpc && n is not GameBot && n is not EventTokenMerchant && n is not GameMovingObject &&
            n is not DOL.GS.StoryQuests.StoryMob && n.Realm != eRealm.None && n.IsAlive &&
            n.ObjectState == GameObject.eObjectState.Active && n.Brain is not IControlledBrain &&
            (n.Flags & GameNPC.eFlags.CANTTARGET) == 0 && n.HouseNumber == 0;

        /// <summary>The place is taken: its people within r units of the spot are captives (its guards driven off).</summary>
        public static void Take(ChainRuntime by, Point3D at, double units)
        {
            if (by == null || by.Private || by.Region == null)
                return;
            foreach (GameNPC n in by.Region.GetNPCsInRadius(at, (ushort) Math.Min(65000, units)).ToList())
            {
                if (!Takeable(n) || _held.ContainsKey(n) || by.Displaced.Contains(n))
                    continue;
                if (IsGuard(n))
                {
                    if (n.InCombat)
                        continue;                    // (still fighting: taken on the next look)
                    n.RemoveFromWorld();
                    by.Displaced.Add(n);
                    continue;
                }
                var c = new Captive { By = by, Guild = n.GuildName, Roam = n.RoamingRange };
                if (!_held.TryAdd(n, c))
                    continue;
                n.StopAttack();
                n.StopMoving();
                n.RoamingRange = 0;
                n.GuildName = Title;                 // (GameNPC.GuildName: sent afresh to those who see them)
                Pose(n, "sit");
            }
        }

        /// <summary>The place is free again (or the chain is over): its people stand up and are themselves.</summary>
        public static void Release(ChainRuntime by)
        {
            foreach (var (n, c) in _held.Where(kv => kv.Value.By == by).ToList())
            {
                if (!_held.TryRemove(n, out _))
                    continue;
                n.RoamingRange = c.Roam;
                n.GuildName = c.Guild;
                if (n.ObjectState == GameObject.eObjectState.Active)
                    Pose(n, "");
            }
        }

        /// <summary>The captives' seat again for those about them, now and then (the client forgets a pose when a person
        /// leaves its view and comes back).</summary>
        static long _nextPose;
        public static void Refresh(long now)
        {
            if (now < _nextPose || _held.IsEmpty)
                return;
            _nextPose = now + PoseEveryMs;
            foreach (GameNPC n in _held.Keys)
                if (n.ObjectState == GameObject.eObjectState.Active)
                {
                    if (n.IsMoving)
                        n.StopMoving();
                    Pose(n, "sit");
                }
        }

        static void Pose(GameNPC n, string pose)
        {
            foreach (GamePlayer p in n.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                NewClient.Send(p, $"#POSE|{n.ObjectID}|{pose}");
        }

        /// <summary>GameNPC.Interact / WhisperReceive: a captive doesn't serve anyone.</summary>
        public static bool Refuses(GameNPC n, GamePlayer player)
        {
            if (player == null || !_held.TryGetValue(n, out Captive c))
                return false;
            string what = c.By.Stage?.Def.Type == "occupy" && !string.IsNullOrEmpty(c.By.Stage.Def.Objective)
                ? c.By.Stage.Def.Objective.ToLowerInvariant() : "drive the enemy out";
            player.Out.SendMessage($"{n.GetName(0, true)} is a captive and can't help you - {what} first.",
                eChatType.CT_System, eChatLoc.CL_SystemWindow);
            return true;
        }
    }
}
