using System;
using System.Linq;
using DOL.Database;
using DOL.GS.GameEvents;

namespace DOL.GS.DatabaseUpdate
{
    /// <summary>
    /// The Warlock's rows (class 59, reimagined 25 Dec 2026). The class was in the database without a spell, a trainer in the towns
    /// or a place to start. What its hexes do is in code (ClassKits, Chambers).
    /// </summary>
    [DatabaseUpdate]
    public class WarlockUpdate : IDatabaseUpdater
    {
        private const int Id = (int) eCharacterClass.Warlock;
        private static readonly Logging.Logger log = Logging.LoggerManager.Create(typeof(WarlockUpdate));

        public void Update()
        {
            int n = 0;
            if (DOLDB<DbSpecialization>.SelectObject(DB.Column("KeyName").IsEqualTo("WarlockCareer")) == null)
                n += Add(new DbSpecialization { KeyName = "WarlockCareer", Name = "Warlock Career", Icon = 0, Description = "Warlock class career.", Implementation = "DOL.GS.LiveCareerSpecialization" });
            if (DOLDB<DbClassXSpecialization>.SelectObject(DB.Column("ClassID").IsEqualTo(Id).And(DB.Column("SpecKeyName").IsEqualTo("WarlockCareer"))) == null)
                n += Add(new DbClassXSpecialization { ClassID = Id, SpecKeyName = "WarlockCareer", LevelAcquired = -100 });
            foreach (var (key, spec, baseline) in new[] { (Chambers.Cursing, Chambers.Cursing, true), (Chambers.CursingLine, Chambers.Cursing, false), (Chambers.Hexing, Chambers.Hexing, false),
                (Chambers.Songs, Chambers.Witchcraft, true), (Chambers.Witchcraft, Chambers.Witchcraft, false) })
                if (DOLDB<DbSpellLine>.SelectObject(DB.Column("KeyName").IsEqualTo(key)) == null)
                    n += Add(new DbSpellLine { KeyName = key, Name = key, Spec = spec, IsBaseLine = baseline, ClassIDHint = 0 });
            if (DOLDB<StartupLocation>.SelectObject(DB.Column("ClassID").IsEqualTo(Id)) == null)
                foreach (int race in new[] { (int) eRace.Dwarf, (int) eRace.Kobold, (int) eRace.Norseman })
                    // where a Runemaster of that race starts
                    if (DOLDB<StartupLocation>.SelectObject(DB.Column("ClassID").IsEqualTo((int) eCharacterClass.Runemaster).And(DB.Column("RaceID").IsEqualTo(race))) is StartupLocation from)
                        n += Add(new StartupLocation
                        {
                            XPos = from.XPos, YPos = from.YPos, ZPos = from.ZPos, Heading = from.Heading, Region = from.Region, MinVersion = from.MinVersion,
                            RealmID = from.RealmID, RaceID = race, ClassID = Id, ClientRegionID = from.ClientRegionID,
                        });
            if (DOLDB<DbClassXRealmAbility>.SelectObject(DB.Column("CharClass").IsEqualTo(Id)) == null)
                foreach (string key in DOLDB<DbClassXRealmAbility>.SelectObjects(DB.Column("CharClass").IsEqualTo((int) eCharacterClass.Runemaster)).Select(r => r.AbilityKey).Distinct().ToList())
                    n += Add(new DbClassXRealmAbility { CharClass = Id, AbilityKey = key });
            n += Trainers();
            if (n > 0)
                log.Info($"The Warlock: {n} rows written");
        }

        /// <summary>One near a Runemaster trainer in three towns and in Jordheim.</summary>
        private static int Trainers()
        {
            int n = 0;
            foreach (var (who, id, name, region, model, turn, far) in new[]
            {
                ("Thetus", "warlock_trainer_mularn", "Thorbjorg", 100, 507, 620, 130),
                ("Var", "warlock_trainer_vasudheim", "Grettla", 100, 177, 620, 130),
                ("Toli", "warlock_trainer_fort", "Ornulf", 100, 503, 620, 130),
                ("Signa", "warlock_trainer_jordheim", "Heid", 101, 193, 1024, 90),
            })
            {
                if (GameServer.Database.FindObjectByKey<DbMob>(id) != null)
                    continue;
                DbMob m = DOLDB<DbMob>.SelectObjects(DB.Column("Name").IsEqualTo(who)).FirstOrDefault(x => x.Region == region && x.Guild == "Runemaster Trainer");
                if (m == null)
                    continue;
                // a step or two from the Runemasters' trainer, where the floor is clear
                double way = (m.Heading + turn) % 4096 * Math.PI / 2048;
                var t = new DbMob
                {
                    ObjectId = id, ClassType = "DOL.GS.Trainer.WarlockTrainer", Name = name, Guild = "Warlock Trainer", X = m.X - (int) (Math.Sin(way) * far), Y = m.Y + (int) (Math.Cos(way) * far), Z = m.Z,
                    Speed = m.Speed, Heading = m.Heading, Region = m.Region, Model = (ushort) model, Size = 50, Level = m.Level, Realm = m.Realm,
                    EquipmentTemplateID = m.EquipmentTemplateID, NPCTemplateID = -1, Flags = m.Flags, RespawnInterval = m.RespawnInterval,
                    MeleeDamageType = m.MeleeDamageType, VisibleWeaponSlots = m.VisibleWeaponSlots, PackageID = "Warlock",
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
