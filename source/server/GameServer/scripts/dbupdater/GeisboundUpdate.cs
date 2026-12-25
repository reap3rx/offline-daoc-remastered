using System;
using System.Collections.Generic;
using System.Linq;
using DOL.Database;
using DOL.GS.GameEvents;

namespace DOL.GS.DatabaseUpdate
{
    /// <summary>
    /// The Geisbound's rows (class 66): its career, its lines, its Celtic Spear styles, where it starts, what it starts with and
    /// its trainers. Written into any world that doesn't have them when the server starts, so both worlds - and everyone who
    /// updates - get the class without a database change of their own. What its styles and abilities do is in code
    /// (StyleRework, ClassKits, Geasa).
    /// </summary>
    [DatabaseUpdate]
    public class GeisboundUpdate : IDatabaseUpdater
    {
        private const int Id = (int) eCharacterClass.Geisbound;
        private static readonly Logging.Logger log = Logging.LoggerManager.Create(typeof(GeisboundUpdate));

        public void Update()
        {
            int n = 0;
            if (DOLDB<DbSpecialization>.SelectObject(DB.Column("KeyName").IsEqualTo("Geasa")) == null)
            {
                n += Add(new DbSpecialization { KeyName = "GeisboundCareer", Name = "Geisbound Career", Icon = 0, Description = "Geisbound class career.", Implementation = "DOL.GS.LiveCareerSpecialization" });
                n += Add(new DbSpecialization { KeyName = "Geasa", Name = "Geasa", Icon = 0, Description = "The vows, and what is cut and spent by keeping them.", Implementation = "DOL.GS.LiveSpellHybridSpecialization" });
            }
            // trained, not given by your level (at first it was: Ryan, 24 Dec, "I don't see any spells in the list when I train it")
            if (DOLDB<DbSpellLine>.SelectObject(DB.Column("KeyName").IsEqualTo("Geasa")) is DbSpellLine { IsBaseLine: true } line)
            {
                line.IsBaseLine = false;
                GameServer.Database.SaveObject(line);
                n++;
            }
            if (DOLDB<DbSpellLine>.SelectObject(DB.Column("KeyName").IsEqualTo("Geasa")) == null)
                n += Add(new DbSpellLine { KeyName = "Geasa", Name = "Geasa", Spec = "Geasa", IsBaseLine = false, ClassIDHint = Id });
            if (DOLDB<DbClassXSpecialization>.SelectObject(DB.Column("ClassID").IsEqualTo(Id)) == null)
            {
                foreach (var (spec, at) in new[] { ("GeisboundCareer", -1000), ("CharacterStyleUserCareer", -100), ("Celtic Spear", -9), ("Geasa", -8), ("Parry", -5) })
                    n += Add(new DbClassXSpecialization { ClassID = Id, SpecKeyName = spec, LevelAcquired = at });
            }
            if (DOLDB<DbSpecXAbility>.SelectObject(DB.Column("Spec").IsEqualTo("GeisboundCareer")) == null)
            {
                foreach (var (level, key, rank) in new[]
                {
                    (1, "HibArmor", 3), (1, "Weaponry: Celtic Spears", 0), (1, "Weaponry: Shortbows", 0),
                    (5, "Evade", 1), (25, "Evade", 2),
                })
                    n += Add(new DbSpecXAbility { Spec = "GeisboundCareer", SpecLevel = level, AbilityKey = key, AbilityLevel = rank, ClassId = 0 });
            }
            if (DOLDB<DbStyle>.SelectObject(DB.Column("ClassId").IsEqualTo(Id)) == null)
            {
                foreach (DbStyle s in DOLDB<DbStyle>.SelectObjects(DB.Column("ClassId").IsEqualTo((int) eCharacterClass.Hero).And(DB.Column("SpecKeyName").IsEqualTo("Celtic Spear"))).OrderBy(s => s.ID))
                    n += Add(new DbStyle
                    {
                        ID = s.ID, ClassId = Id, Name = s.Name, SpecKeyName = s.SpecKeyName, SpecLevelRequirement = s.SpecLevelRequirement,
                        Icon = s.Icon, EnduranceCost = s.EnduranceCost, StealthRequirement = s.StealthRequirement, OpeningRequirementType = s.OpeningRequirementType,
                        OpeningRequirementValue = s.OpeningRequirementValue, AttackResultRequirement = s.AttackResultRequirement,
                        WeaponTypeRequirement = s.WeaponTypeRequirement, GrowthOffset = s.GrowthOffset, GrowthRate = s.GrowthRate, BonusToHit = s.BonusToHit,
                        BonusToDefense = s.BonusToDefense, TwoHandAnimation = s.TwoHandAnimation, RandomProc = s.RandomProc, ArmorHitLocation = s.ArmorHitLocation,
                    });
            }
            if (DOLDB<DbClassXRealmAbility>.SelectObject(DB.Column("CharClass").IsEqualTo(Id)) == null)
                foreach (string key in DOLDB<DbClassXRealmAbility>.SelectObjects(DB.Column("CharClass").IsEqualTo((int) eCharacterClass.Hero)).Select(r => r.AbilityKey).Distinct().ToList())
                    n += Add(new DbClassXRealmAbility { CharClass = Id, AbilityKey = key });
            if (DOLDB<StartupLocation>.SelectObject(DB.Column("ClassID").IsEqualTo(Id)) == null)
                foreach (int race in new[] { (int) eRace.Celt, (int) eRace.Firbolg, (int) eRace.Sylvan })
                {
                    // where a Hero of that race starts
                    StartupLocation from = DOLDB<StartupLocation>.SelectObject(DB.Column("ClassID").IsEqualTo((int) eCharacterClass.Hero).And(DB.Column("RaceID").IsEqualTo(race)));
                    if (from != null)
                        n += Add(new StartupLocation
                        {
                            XPos = from.XPos, YPos = from.YPos, ZPos = from.ZPos, Heading = from.Heading, Region = from.Region, MinVersion = from.MinVersion,
                            RealmID = from.RealmID, RaceID = race, ClassID = Id, ClientRegionID = from.ClientRegionID,
                        });
                }
            if (DOLDB<StarterEquipment>.SelectObject(DB.Column("Class").IsEqualTo(Id + ";")) == null)
                foreach (string item in new[] { "short_spear", "leaf_tacuil_helm3", "leaf_tacuil_vest3", "leaf_tacuil_leggings3", "leaf_tacuil_sleeves3", "leaf_tacuil_gauntlets3", "leaf_tacuil_boots3" })
                    n += Add(new StarterEquipment { Class = Id + ";", TemplateID = item });
            n += Trainers();
            if (n > 0)
                log.Info($"The Geisbound: {n} rows written");
        }

        /// <summary>One beside a Champion or Hero trainer of the mainland and Tir na Nog.</summary>
        private static int Trainers()
        {
            int n = 0;
            foreach (var (beside, id, name, dx, dy, dz, model) in new[]
            {
                ("a1:Siodhachan", "geisbound_trainer_mag_mell", "Ferdia", -148, 158, 0, 353),
                ("a1:Searlas", "geisbound_trainer_ardagh", "Laeg", 0, -130, 0, 302),
                ("a1:Sheelah", "geisbound_trainer_druim_ligen", "Aoife", -41, -123, 0, 310),
                ("a1:Riofach", "geisbound_trainer_tir_na_nog", "Scathach", 48, 131, 0, 310),
            })
            {
                if (GameServer.Database.FindObjectByKey<DbMob>(id) != null)
                    continue;
                string who = beside.Substring(3);
                DbMob m = DOLDB<DbMob>.SelectObjects(DB.Column("Name").IsEqualTo(who)).FirstOrDefault(x => x.Region is (200 or 201) && x.Guild is ("Hero Trainer" or "Champion Trainer"));
                if (m == null)
                    continue;
                var t = new DbMob
                {
                    ObjectId = id, ClassType = "DOL.GS.Trainer.GeisboundTrainer", Name = name, Guild = "Geisbound Trainer", X = m.X + dx, Y = m.Y + dy, Z = m.Z + dz,
                    Speed = m.Speed, Heading = m.Heading, Region = m.Region, Model = (ushort) model, Size = 50, Level = m.Level, Realm = m.Realm,
                    EquipmentTemplateID = m.EquipmentTemplateID, NPCTemplateID = -1, Flags = m.Flags, RespawnInterval = m.RespawnInterval,
                    MeleeDamageType = m.MeleeDamageType, VisibleWeaponSlots = m.VisibleWeaponSlots, PackageID = "Geisbound",
                    Strength = m.Strength, Constitution = m.Constitution, Dexterity = m.Dexterity, Quickness = m.Quickness, Intelligence = m.Intelligence,
                    Piety = m.Piety, Empathy = m.Empathy, Charisma = m.Charisma, Brain = "", ItemsListTemplateID = "", PathID = "", OwnerID = "",
                };
                n += Add(t);
            }
            return n;
        }

        private static int Add(DataObject o)
        {
            o.AllowAdd = true;   // (the tables of skills refuse new rows otherwise)
            return GameServer.Database.AddObject(o) ? 1 : 0;
        }
    }
}
