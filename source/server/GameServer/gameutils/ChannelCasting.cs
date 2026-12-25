using System;
using System.Collections.Generic;
using System.Linq;
using System.Runtime.CompilerServices;
using DOL.GS.Commands;
using DOL.GS.PacketHandler;
using DOL.GS.Spells;

namespace DOL.GS
{
    /// <summary>
    /// Channelled casting (owner 2026-11-19: "hold the spell button down to channel it ... Quick ... Normal ... Powered
    /// ... cast bar"). A spell with ranks in its family (SpellFamilies), held on its key, is channelled instead of cast:
    ///   - let go before the first mark: it fizzles (owner 2026-11-19: "if the spell button isn't being held down, the
    ///     spell fizzles out (unless you get to one of the charge levels)");
    ///   - let go between the quick mark and the cast time: the rank before it (Quick);
    ///   - let go between the cast time and the powered mark: the current rank (Normal);
    ///   - let go past the powered mark: the next rank - learned or not yet (Powered).
    /// Nothing goes off until the key is let go ("it doesn't cast until you let go of the button even if you get to the
    /// maximum charge"): the gathering holds. The quick mark is the cast time times 0.6, down to 0.4 with dexterity; the
    /// powered mark the cast time times PoweredTimes. No rank before: no quick mark; no rank after: no powered mark.
    /// Moving breaks the channel (after a short grace at its start: a kite's last steps still arriving); a blow knocks it
    /// back - 20% of what was gathered for a light one, up to 80% for a heavy one (owner 2026-12-08: "change the interrupt
    /// on getting hit into a knockback on the spell channel ... The bigger hits knock back more"); held past MaxHoldMs it
    /// fizzles. Each rank costs its own power; the one that goes off is cast with no cast time of its own (the channel was
    /// its cast). Heals with ranks are channelled too (owner 2026-12-08: "healer heal spells need to be incorporated").
    /// The client is told "#CH|back|gatheredMs|percent" for a knockback.
    ///
    /// The client: "/channel hold" just before its UseSpell (the key is down) and "/channel release" when the key comes
    /// up; told "#CH|start|quickMs|normalMs|poweredMs|prev|cur|next|damageType" and "#CH|end|name|how" (how: quick /
    /// normal / powered, or fizzle with no name).
    /// </summary>
    public static class ChannelCasting
    {
        public const double PoweredTimes = 1.6;
        public const int MinQuickMs = 300;
        const int HoldPendingMs = 1500;
        public const int MaxHoldMs = 30000;
        /// <summary>How long after the key goes down the caster may still be settling (owner 2026-12-08: "there are times
        /// where the hold-to-channel does not happen ... usually after I just get done moving (like I'm kiting)").</summary>
        public const int SettleMs = 600;

        sealed class State
        {
            public long HoldAt;                       // "/channel hold" came (its UseSpell next)
            public bool Active;
            public long Start;
            public int QuickMs, NormalMs, PoweredMs;
            public Spell Prev, Cur, Next;
            public SpellLine Line;
            public int X, Y;
            public int Serial;
            public long SeenHitAt;                    // the last blow already answered (GameLiving.LastInterruptedAt)
            public long BeganAt;                      // (Start moves on with a knockback; this doesn't)
            public int LastHealth;
            public bool Quick;                        // gathered under quickcast (claude 2026-12-11, bug doc: quickcast toggle)
        }

        static readonly ConditionalWeakTable<GamePlayer, State> _states = new();

        static State Of(GamePlayer p) => _states.GetValue(p, _ => new State());

        public static void Hold(GamePlayer p) => Of(p).HoldAt = GameLoop.GameLoopTime;

        public static bool IsChannelling(GamePlayer p) => p != null && _states.TryGetValue(p, out State s) && s.Active;

        /// <summary>The quick mark's share of the cast time: 0.6, less with dexterity (to 0.4 at 160).</summary>
        public static double QuickShare(int dex) => Math.Clamp(0.6 - (dex - 60) / 500.0, 0.4, 0.6);

        /// <summary>The ranks around a spell in its line: the one before (learned) and the one after (any).</summary>
        public static (Spell prev, Spell next) Ranks(Spell spell, SpellLine line)
        {
            if (spell == null || line == null)
                return (null, null);
            List<Spell> list = SkillBase.GetSpellList(line.KeyName);
            Spell prev = SpellFamilies.PreviousRank(spell, list);
            object k = SpellFamilies.Key(spell);
            Spell next = list.Where(s => s.ID != spell.ID && (s.Level > spell.Level || s.Level == spell.Level && s.ID > spell.ID) && Equals(SpellFamilies.Key(s), k))
                .OrderBy(s => s.Level).ThenBy(s => s.ID).FirstOrDefault();
            return (prev, next);
        }

        // only spells against foes - damage and crowd control (owner 2026-11-19: "the spell charging has also affected
        // buffs. I don't think it should work for those, only for offensive and crowd control spells")
        static bool Channelable(Spell s) =>
            s != null && CastTimeOf(s) > 0 && !s.NeedInstrument && s is not Song && !s.IsPulsing &&
            (IsPlaced(s) || IsChannelledHeal(s) || Brands.IsBrand(s) || s.IsHarmful && !SpellFamilies.IsPet(s));

        /// <summary>A heal with a cast time (single, group, spread): channelled like a bolt (owner 2026-12-08). Not heals over
        /// time, regeneration, cures or resurrection.</summary>
        public static bool IsChannelledHeal(Spell s) =>
            s != null && s.SpellType is eSpellType.Heal or eSpellType.SpreadHeal or eSpellType.OmniHeal or eSpellType.MercHeal or eSpellType.PBAoEHeal;

        /// <summary>How much of a channel a blow knocks back: 20% for one that took 2% of your health or less, 80% for one that
        /// took 20% or more, in between by how much it took. A blow that took nothing (missed, absorbed) knocks nothing.</summary>
        public static double Knockback(int lost, int maxHealth)
        {
            if (lost <= 0 || maxHealth <= 0)
                return 0;
            double share = lost / (double) maxHealth;
            return 0.2 + 0.6 * Math.Clamp((share - 0.02) / 0.18, 0, 1);
        }

        // A Necromancer's spells (owner 2026-11-24: "make the upgrades and spell casting work like others (since you can
        // cast some spells as a shade) with the charging"): the shade issues a PetSpell and the servant casts what it
        // carries, so the cast time to channel is the servant's; the rank that goes off reaches the servant instant
        // (ChannelledByShade - PetSpellHandler), the channel having been its cast.
        static bool IsServantSpell(Spell s) => s != null && s.SpellType == eSpellType.PetSpell && s.SubSpellID > 0;

        static Spell Carried(Spell s) => IsServantSpell(s) ? SkillBase.GetSpellByID(s.SubSpellID) : null;

        static int CastTimeOf(Spell s) => Math.Max(s.CastTime, Carried(s)?.CastTime ?? 0);

        static readonly ConditionalWeakTable<Spell, object> _channelled = new();
        static readonly ConditionalWeakTable<Spell, object> _quickChannelled = new();

        /// <summary>SpellHandler.PowerCost: this spell went off from a channel gathered under quickcast - it costs double
        /// (claude 2026-12-11, bug doc: quickcast toggle; it has no cast time of its own to tell by).</summary>
        public static bool QuickChannelled(Spell s) => s != null && _quickChannelled.TryGetValue(s, out _);

        /// <summary>PetSpellHandler: this PetSpell was channelled by the shade - its servant casts it at once.</summary>
        public static bool ChannelledByShade(Spell s) => s != null && _channelled.TryGetValue(s, out _);

        /// <summary>A spell set down at your ground target (an Animist's turrets): channelled too, the client showing where it
        /// will go - wherever the reticle points, within range - and setting the ground target there as the key comes up
        /// (owner 2026-11-21: "as soon as you release it, it will release where the action combat reticle is pointed").</summary>
        public static bool IsPlaced(Spell s) => s != null && s.SpellType is eSpellType.SummonAnimistFnF or eSpellType.SummonAnimistFnFCustom or eSpellType.SummonAnimistPet
            or eSpellType.SummonAnimistAmbusher or eSpellType.SummonTheurgistPet;   // (a Theurgist's pets too - AlbionKits; every turret kind: claude 2026-12-11, bug doc: turret ground target)

        /// <summary>UseSpellHandler: a held key's spell. True when it is channelled (the cast is the channel's).</summary>
        public static bool TryBegin(GamePlayer p, Spell spell, SpellLine line)
        {
            State st = Of(p);
            bool held = st.HoldAt > 0 && GameLoop.GameLoopTime - st.HoldAt <= HoldPendingMs;
            st.HoldAt = 0;
            if (st.Active)
                Cancel(p, st, null);                    // (another spell asked for: the channel gives way)
            if (!held || st.Active || !Channelable(spell) || line == null || !p.IsAlive)
                return false;
            // (not IsMoving: the strafe bit in the key's own UseSpell, or a kite's last step, made it an ordinary cast - the
            // channel's first SettleMs follows you instead, and only then does moving break it)
            if (p.IsCasting || p.IsStunned || p.IsMezzed || p.IsSilenced || ManaShield.IsWarding(p))
                return false;                          // (the ordinary cast says why not)
            if (p.GetSkillDisabledDuration(spell) > 0)
                return false;
            if (IsServantSpell(spell) && (p.ControlledBrain?.Body is not GameNPC servant || !servant.IsAlive))
                return false;                          // (no servant: PetSpellHandler says so)
            var (prev, next) = Ranks(spell, line);
            if (prev == null && next == null)
                return false;
            int normal;
            try
            {
                Spell timed = spell.CastTime > 0 ? spell : Carried(spell);
                normal = ScriptMgr.CreateSpellHandler(p, timed, line) is SpellHandler sh ? p.CalculateCastingTime(sh) : timed.CastTime;
            }
            catch (Exception)
            {
                normal = CastTimeOf(spell);
            }
            // (claude 2026-12-11, bug doc: quickcast toggle) quickcast on: the channel gathers 1.5x faster (all three marks),
            // and the rank it lets go costs double power (QuickChannelled - SpellHandler.PowerCost)
            bool quick = QuickCastECSGameEffect.IsOn(p);
            if (quick)
                normal = QuickCastECSGameEffect.Faster(normal);
            normal = Math.Max(500, normal);
            int dex = p.GetModified(eProperty.Dexterity);
            st.Active = true;
            st.Start = GameLoop.GameLoopTime;
            st.BeganAt = st.Start;
            st.NormalMs = normal;
            st.QuickMs = prev != null ? Math.Max(MinQuickMs, (int) (normal * QuickShare(dex))) : 0;
            st.PoweredMs = next != null ? (int) (normal * PoweredTimes) : 0;
            st.Prev = prev;
            st.Cur = spell;
            st.Next = next;
            st.Line = line;
            st.Quick = quick;
            st.X = p.X;
            st.Y = p.Y;
            st.SeenHitAt = p.LastInterruptedAt;
            st.LastHealth = p.Health;
            int serial = ++st.Serial;
            p.Out.SendMessage($"You begin channelling {spell.Name}.", eChatType.CT_Spell, eChatLoc.CL_SystemWindow);
            // the gathering, held until the key comes up (its time: the longest a hold may last)
            foreach (GamePlayer v in p.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                v.Out.SendSpellCastAnimation(p, spell.ClientEffect, (ushort) (MaxHoldMs / 100));
            NewClient.Send(p, $"#CH|start|{st.QuickMs}|{st.NormalMs}|{st.PoweredMs}|{Label(prev)}|{Label(spell)}|{Label(next)}|{(int) spell.DamageType}|{(IsPlaced(spell) ? spell.Range : 0)}");
            new ECSGameTimer(p, _ => Tick(p, st, serial), 100);
            return true;
        }

        /// <summary>(A Caliburn's brand: its ranks share a name, and differ in how many blows the blade will hold it.)</summary>
        static string Label(Spell s) => Brands.IsBrand(s) ? $"{Clean(s.Name)}: {Brands.Read(s).Blows} blows" : Clean(s?.Name);

        static string Clean(string s) => (s ?? "").Replace("|", "/");

        static int Tick(GamePlayer p, State st, int serial)
        {
            if (!st.Active || st.Serial != serial)
                return 0;
            if (!p.IsAlive || p.ObjectState != GameObject.eObjectState.Active)
            {
                Cancel(p, st, null);
                return 0;
            }
            long now = GameLoop.GameLoopTime;
            if (now - st.BeganAt < SettleMs)
            {
                st.X = p.X;                             // (settling: a kite's last steps still coming in)
                st.Y = p.Y;
            }
            long dx = p.X - st.X, dy = p.Y - st.Y;
            if (IsServantSpell(st.Cur) && (p.ControlledBrain?.Body is not GameNPC servant || !servant.IsAlive))
            {
                Cancel(p, st, "Your servant is gone and your channel breaks!");
                return 0;
            }
            if (p.IsStunned || p.IsMezzed || p.IsSilenced)
            {
                Cancel(p, st, "Your channel breaks!");
                return 0;
            }
            if (dx * dx + dy * dy > 24 * 24)
            {
                Cancel(p, st, "You move and your channel breaks!");
                return 0;
            }
            if (p.LastInterruptedAt > st.SeenHitAt && p.LastInterrupter != p)
            {
                // a blow: the channel is knocked back by how hard it was (the health it took since the last look)
                st.SeenHitAt = p.LastInterruptedAt;
                double k = Knockback(st.LastHealth - p.Health, p.MaxHealth);
                if (k > 0)
                {
                    long gathered = Math.Max(0, now - st.Start);
                    long kept = (long) (gathered * (1 - k));
                    st.Start = now - kept;
                    NewClient.Send(p, $"#CH|back|{kept}|{(int) Math.Round(k * 100)}");
                    p.Out.SendMessage($"{p.LastInterrupter?.GetName(0, true) ?? "A blow"} knocks your channel back {(int) Math.Round(k * 100)}%!",
                        eChatType.CT_SpellResisted, eChatLoc.CL_SystemWindow);
                }
            }
            st.LastHealth = p.Health;
            if (GameLoop.GameLoopTime - st.BeganAt > MaxHoldMs)
            {
                Cancel(p, st, "You hold the spell too long and it fizzles out.");
                return 0;
            }
            return 100;
        }

        /// <summary>"/channel release": the key came up.</summary>
        public static void Release(GamePlayer p)
        {
            if (!_states.TryGetValue(p, out State st) || !st.Active)
                return;
            long el = GameLoop.GameLoopTime - st.Start;
            if (st.QuickMs > 0 ? el < st.QuickMs : el < st.NormalMs)
                Cancel(p, st, "Your spell fizzles out - hold it longer.");
            else if (el < st.NormalMs)
                Fire(p, st, st.Prev, "quick");
            else if (st.PoweredMs <= 0 || el < st.PoweredMs)
                Fire(p, st, st.Cur, "normal");
            else
                Fire(p, st, st.Next, "powered");
        }

        public static void Cancel(GamePlayer p)
        {
            if (_states.TryGetValue(p, out State st) && st.Active)
                Cancel(p, st, "You stop channelling.");
        }

        static void Cancel(GamePlayer p, State st, string why)
        {
            st.Active = false;
            st.Serial++;
            foreach (GamePlayer v in p.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                v.Out.SendInterruptAnimation(p);
            NewClient.Send(p, "#CH|end||fizzle");
            if (why != null)
                p.Out.SendMessage(why, eChatType.CT_SpellResisted, eChatLoc.CL_SystemWindow);
        }

        static void Fire(GamePlayer p, State st, Spell rank, string how)
        {
            st.Active = false;
            st.Serial++;
            rank ??= st.Cur;
            Spell instant = rank.Copy();
            instant.CastTime = 0;                       // (the channel was its cast)
            if (IsServantSpell(instant))
                _channelled.AddOrUpdate(instant, true);  // (and its servant's: PetSpellHandler)
            if (st.Quick)
                _quickChannelled.AddOrUpdate(instant, true);   // (claude 2026-12-11, bug doc: quickcast toggle - double power)
            if (IsPlaced(rank))
                p.GroundTargetInView = true;            // (the client placed it on what the reticle sees)
            NewClient.Send(p, $"#CH|end|{Clean(rank.Name)}|{how}");
            if (!p.CastSpell(instant, st.Line))
            {
                foreach (GamePlayer v in p.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                    v.Out.SendInterruptAnimation(p);
            }
        }
    }
}

namespace DOL.GS.Commands
{
    [CmdAttribute("&channel", ePrivLevel.Player, "Channelled casting (the client's held spell keys)", "/channel hold | release | cancel")]
    public class ChannelCommandHandler : AbstractCommandHandler, ICommandHandler
    {
        public void OnCommand(GameClient client, string[] args)
        {
            GamePlayer p = client?.Player;
            if (p == null || args.Length < 2)
                return;
            switch (args[1].ToLowerInvariant())
            {
                case "hold": ChannelCasting.Hold(p); break;
                case "release": ChannelCasting.Release(p); break;
                case "cancel": ChannelCasting.Cancel(p); break;
            }
        }
    }
}
