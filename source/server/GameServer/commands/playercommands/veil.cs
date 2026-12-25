/*
 * /veil - the Veilblade's echoes, PROTOTYPE (gameobjects/ActionCombat/Echoes.cs). test builds only: never installed as it is.
 */
using System.Linq;
using DOL.AI.Brain;
using DOL.GS.PacketHandler;

namespace DOL.GS.Commands
{
    [CmdAttribute("&veil", ePrivLevel.Player, "The Veilblade's echoes (prototype)",
        "/veil add | step | shatter | bewilder | vanish | tally",
        "/veil foe <-2 green .. 3 purple> [level] - something to try them on")]
    public class VeilCommandHandler : AbstractCommandHandler, ICommandHandler
    {
        private static GameBot _bot;

        public void OnCommand(GameClient client, string[] args)
        {
            GamePlayer p = client?.Player;
            if (p == null)
                return;
            if (!System.IO.File.Exists("veil-log"))
                return;
            string sub = args.Length > 1 ? args[1].ToLowerInvariant() : "";
            switch (sub)
            {
                case "add":
                    Echoes.Leave(p, p.TargetObject as GameLiving, null, "command");
                    return;
                case "step":
                    Say(p, Echoes.Step(p) ? "Mist-step." : "There's no room to step.");
                    return;
                case "shatter":
                    Say(p, $"Shatter: {Echoes.Shatter(p)}.");
                    return;
                case "bewilder":
                    Say(p, $"Bewilder: {Echoes.Bewilder(p)} fooled.");
                    return;
                case "vanish":
                    Say(p, Echoes.Vanish(p) ? "Feth Fiada." : "You have no echoes to spend.");
                    return;
                case "tally":
                    Say(p, "Veil tally: " + Echoes.Tally(p));
                    return;
                case "kit":                            // a blade the loot tables make for the class, and trained lines
                {
                    int spec = args.Length > 2 && int.TryParse(args[2], out int sp) ? sp : p.Level;
                    bool geis = Geasa.IsOn(p), cal = Brands.IsOn(p), two = geis || cal;
                    foreach (string line in cal ? new[] { Specs.Two_Handed, Brands.Spec, Specs.Parry } : geis ? new[] { Specs.Celtic_Spear, Geasa.Spec, Specs.Parry } : new[] { Specs.Piercing, Echoes.Spec })
                        if (p.GetSpecializationByName(line) is Specialization known)
                            known.Level = line == Specs.Parry ? 5 : line == Specs.Two_Handed ? spec * 6 / 7 : spec;   // (more than its points allow is untrained again)
                        else
                            Say(p, "No line " + line);
                    p.RefreshSpecDependantSkills(false);
                    var u = new GeneratedUniqueItem(false, cal ? eRealm.Albion : eRealm.Hibernia, cal ? eCharacterClass.Caliburn : geis ? eCharacterClass.Geisbound : eCharacterClass.Veilblade, p.Level, cal ? eObjectType.TwoHandedWeapon : geis ? eObjectType.CelticSpear : eObjectType.Piercing,
                        two ? eInventorySlot.TwoHandWeapon : eInventorySlot.RightHandWeapon, cal ? eDamageType.Slash : eDamageType.Thrust);
                    u.AllowAdd = true;
                    GameServer.Database.AddObject(u);
                    foreach (eInventorySlot slot in new[] { eInventorySlot.RightHandWeapon, eInventorySlot.LeftHandWeapon, eInventorySlot.TwoHandWeapon })
                        if (p.Inventory.GetItem(slot) is DOL.Database.DbInventoryItem old)
                            p.Inventory.RemoveItem(old);
                    Say(p, $"Veil kit: {u.Name}, in hand {p.Inventory.AddItem(two ? eInventorySlot.TwoHandWeapon : eInventorySlot.RightHandWeapon, GameInventoryItem.Create(u))}, lines at {spec}, echoes {Echoes.EchoesFor(spec)}");
                    p.SwitchWeapon(two ? eActiveWeaponSlot.TwoHanded : eActiveWeaponSlot.Standard);
                    p.Out.SendUpdatePlayerSkills(true);
                    return;
                }
                case "cast":                           // as its button does
                {
                    var spell = SkillBase.GetSpellByID(args.Length > 2 && int.TryParse(args[2], out int id) ? id : 0);
                    Say(p, $"Veil cast {spell?.Name}: {spell != null && p.CastSpell(spell, SkillBase.GetSpellLine(Brands.IsOn(p) ? Brands.Spec : Geasa.IsOn(p) ? Geasa.Spec : Echoes.Spec))}, left {(spell == null ? 0 : p.GetSkillDisabledDuration(spell))}");
                    return;
                }
                case "about":
                    Say(p, $"Veil about: {p.CharacterClass.Name}, title {p.CharacterClass.GetTitle(p, p.Level)}, health {p.MaxHealth}, evade {p.GetAbilityLevel(Abilities.Evade)}, "
                        + $"lines {string.Join("/", p.GetSpecList().Select(x => $"{x.KeyName} {x.Level}"))}, points {p.SkillSpecialtyPoints}, "
                        + $"spells {string.Join("/", SkillBase.GetSpellList(Brands.IsOn(p) ? Brands.Spec : Geasa.IsOn(p) ? Geasa.Spec : Echoes.Spec).Select(x => $"{x.Name} {x.Level}"))}, "
                        + $"styles {string.Join("/", SkillBase.GetStyleList(Brands.IsOn(p) ? Specs.Two_Handed : Geasa.IsOn(p) ? Specs.Celtic_Spear : Specs.Piercing, p.CharacterClass.ID).Select(x => x.Name))}");
                    return;
                case "at":
                {
                    GameNPC to = WorldMgr.GetNPCsByName(args.Length > 2 ? args[2] : "", p.Realm).FirstOrDefault(x => x is Trainer.CaliburnTrainer or Trainer.VeilbladeTrainer or Trainer.GeisboundTrainer);
                    if (to != null)
                    {
                        Point2D by = to.GetPointFromHeading(to.Heading, 180);
                        p.MoveTo(to.CurrentRegionID, by.X, by.Y, to.Z, (ushort) ((to.Heading + 2048) % 4096));
                    }
                    Say(p, $"Veil at: {to?.Name} {to?.GuildName}");
                    return;
                }
                case "bot":                            // a Veilblade bot at your side, on your foe
                {
                    _bot?.Group?.RemoveMember(_bot);
                    _bot?.Delete();
                    byte cls = args.Length > 2 && byte.TryParse(args[2], out byte c) ? c : (byte) eCharacterClass.Veilblade;   // (or another, to compare)
                    var b = new GameBot(p, cls, "Veilbot", (byte) (p.Realm == eRealm.Albion ? eRace.Briton : eRace.Elf), (byte) eGender.Female, temporaryGroupHelper: true, equipmentLevel: p.Level, botLevel: p.Level);
                    Point2D by = p.GetPointFromHeading((ushort) ((p.Heading + 1024) % 4096), 120);
                    b.X = by.X; b.Y = by.Y; b.Z = p.Z; b.Heading = p.Heading; b.CurrentRegion = p.CurrentRegion;
                    bool ok = b.AddToWorld();
                    if (p.Group == null)
                        new Group(p).AddMember(p);
                    p.Group.AddMember(b);
                    string specs = string.Join(", ", new[] { Specs.Piercing, Specs.Celtic_Spear, Specs.Two_Handed, Echoes.Spec, Geasa.Spec, Brands.Spec, Specs.Parry }.Select(x => $"{x} {b.GetModifiedSpecLevel(x)}"));
                    Say(p, $"Veil bot: {ok}, level {b.Level}, {specs}, weapon {b.ActiveWeapon?.Name}, styles {b.Styles?.Count}");
                    _bot = b;
                    return;
                }
                case "mark":                           // what the wolf loses from here on is the bot's doing
                    _wolf = p.TargetObject as TrainingWolf ?? _wolf;
                    _from = _wolf?.Health ?? 0;
                    _at = GameLoop.GameLoopTime;
                    return;
                case "dps":
                    Say(p, $"Veil dps: {_bot?.CharacterClass.Name} {(_wolf == null ? 0 : (_from - _wolf.Health) * 1000.0 / System.Math.Max(1, GameLoop.GameLoopTime - _at)):0} a second, bot health {_bot?.HealthPercent}%, wolf {_wolf?.HealthPercent}%, on {_wolf?.TargetObject?.Name}");
                    return;
                case "hop":                            // so far that way (to leave a ford)
                {
                    Point2D hop = p.GetPointFromHeading(p.Heading, args.Length > 2 && int.TryParse(args[2], out int far) ? far : 500);
                    p.MoveTo(p.CurrentRegionID, hop.X, hop.Y, p.Z, p.Heading);
                    return;
                }
                case "brand":
                    Say(p, "Brand: " + Brands.Tally(p));
                    return;
                case "geis":
                    Say(p, "Geis: " + Geasa.Tally(p));
                    return;
                case "bottally":
                    Say(p, "Veil bot tally: " + (Brands.IsOn(_bot) ? Brands.Tally(_bot) : Geasa.IsOn(_bot) ? Geasa.Tally(_bot) : Echoes.Tally(_bot)) + $", health {_bot?.HealthPercent}");
                    return;
                case "image":                          // an Enchanter's Mirror Image, to see monsters strike it
                    Spells.ClassKitSpellHelp.Sub(p, 97003, p);
                    return;
                case "bare":                           // a blade with nothing on it, and nothing to wait for
                    Brands.Bare(p);
                    p.Mana = p.MaxMana;
                    foreach (Spell x in SkillBase.GetSpellList(Brands.Spec).Concat(SkillBase.GetSpellList(Geasa.Spec)).Concat(SkillBase.GetSpellList(Echoes.Spec)))
                        if (p.GetSkillDisabledDuration(x) > 0)
                            p.DisableSkill(x, 0);
                    return;
                case "strokes":
                    Geasa.Test(p, args.Length > 2 && int.TryParse(args[2], out int st) ? st : 5);
                    return;
                case "heal":
                    p.Health = p.MaxHealth;
                    p.Endurance = p.MaxEndurance;
                    return;
                case "clear":
                    foreach (GameNPC w in p.GetNPCsInRadius(3000))
                        if (w.Name == "training wolf")
                            w.Delete();
                    p.Health = p.MaxHealth;
                    p.Endurance = p.MaxEndurance;
                    return;
                case "foe":
                {
                    sbyte tier = args.Length > 2 && sbyte.TryParse(args[2], out sbyte t) ? t : MonsterTiers.Blue;
                    byte level = args.Length > 3 && byte.TryParse(args[3], out byte lv) ? lv : p.Level;
                    Point2D at = p.GetPointFromHeading(p.Heading, 110);
                    var n = new TrainingWolf
                    {
                        Times = args.Length > 4 && int.TryParse(args[4], out int times) ? times : 6,
                        Name = "training wolf", Model = 459, Size = 50, Level = level, Realm = eRealm.None, X = at.X, Y = at.Y, Z = p.Z,
                        Heading = (ushort) ((p.Heading + 2048) % 4096), CurrentRegion = p.CurrentRegion, LoadedFromScript = true, RespawnInterval = -1,
                        MaxSpeedBase = 200,
                    };
                    n.SetOwnBrain(new StandardMobBrain { AggroLevel = 0, AggroRange = 0 });
                    if (!n.AddToWorld())
                        return;
                    MonsterTiers.SetTier(n, tier);
                    n.Health = n.MaxHealth;
                    _wolf = n;
                    p.Out.SendChangeTarget(n);
                    Say(p, $"A training wolf, con {tier}: {n.ObjectID}");
                    return;
                }
            }
            DisplaySyntax(client);
        }

        private sealed class TrainingWolf : GameNPC { public int Times = 6; public override int MaxHealth => base.MaxHealth * Times; }     // (it lasts the test)
        private static TrainingWolf _wolf;
        private static int _from;
        private static long _at;

        private static void Say(GamePlayer p, string s) => p.Out.SendMessage(s, eChatType.CT_System, eChatLoc.CL_SystemWindow);
    }
}
