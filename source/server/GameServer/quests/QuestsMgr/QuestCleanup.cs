using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;

namespace DOL.GS.Quests
{
    /// <summary>
    /// Old quests turned off, zone by zone, as each zone is finished (the Lough Derg plan, phase 2: "Vanilla or old
    /// quests can be removed" - owner 2026-11-21). A turned-off quest is left in the database, only no longer offered:
    /// the quest cache skips it (GameObject.FillDataQuestCache), so its giver stops showing it. Anyone already on one
    /// can still finish it. runtime\server\disabled-quests.txt adds more ids (one per line, # for notes) without a build.
    /// </summary>
    public static class QuestCleanup
    {
        /// <summary>Lough Derg (2026-11-22): quests that start here but send you out of the zone, mostly at levels the
        /// zone isn't for, and three XP turn-ins for level 40+. The ones the faction stories will fold in stay on.</summary>
        static readonly (int Id, string Why)[] LoughDerg =
        {
            (344, "Vial of Moss Juice XP Item: level 40+"),
            (346, "Long White Boar Tusk XP Item: level 40+"),
            (366, "Morass Leech Blood XP Item: level 41+"),
            (20238, "Ilisa's Trade: level 40, four other zones"),
            (20317, "Magic's Scar: level 36, all outside Lough Derg"),
            (20747, "Stolen Ore B (class 50): sheevra, mermen and Bran the Giant elsewhere"),
            (20748, "Stolen Ore B (class 46)"),
            (20749, "Stolen Ore B (class 44)"),
            (20750, "Stolen Ore B (class 40)"),
            (20781, "Seek the Moonstone C (class 45): Tracker Tremain and Kern elsewhere"),
            (20782, "Seek the Moonstone C (class 41)"),
            (20783, "Seek the Moonstone C (class 48)"),
            (20784, "Seek the Moonstone C (class 49)"),
            (20904, "Search for Nasco's Spear: level 27, elsewhere"),
            (20905, "Search for Nasco's Spear (other classes)"),
            (20078, "Essence of Hostility: level 24, Rolling Stone and hill hounds elsewhere"),
            (21405, "Sheerie Mischief: level 22, elsewhere"),
            (21406, "Bria's Savior: level 24, elsewhere"),
            // Occupation of Lough Gur: Lough Gur's own story (24 class versions) - it goes back on there when that zone is done
            (21407, "Occupation of Lough Gur"), (21408, "Occupation of Lough Gur"), (21409, "Occupation of Lough Gur"),
            (21410, "Occupation of Lough Gur"), (21411, "Occupation of Lough Gur"), (21412, "Occupation of Lough Gur"),
            (21413, "Occupation of Lough Gur"), (21414, "Occupation of Lough Gur"), (21415, "Occupation of Lough Gur"),
            (21416, "Occupation of Lough Gur"), (21417, "Occupation of Lough Gur"), (21418, "Occupation of Lough Gur"),
            (21515, "Occupation of Lough Gur"), (21516, "Occupation of Lough Gur"), (21517, "Occupation of Lough Gur"),
            (21518, "Occupation of Lough Gur"), (21519, "Occupation of Lough Gur"), (21520, "Occupation of Lough Gur"),
            (21521, "Occupation of Lough Gur"), (21522, "Occupation of Lough Gur"), (21523, "Occupation of Lough Gur"),
            (21524, "Occupation of Lough Gur"), (21525, "Occupation of Lough Gur"), (21526, "Occupation of Lough Gur"),
            // Folded into the faction story arcs (2026-11-22, storyquests/quests/hib_lough_derg.json): their givers,
            // targets and best ideas live on there, written for the rebuilt zone
            (20067, "Youth Gone Wrong: now Mandra's Boy (story arc)"),
            (20812, "Balm Hunt: now Balm Hunt, The Hill War"), (20813, "Balm Hunt"), (20814, "Balm Hunt"), (20815, "Balm Hunt"), (20816, "Balm Hunt"),
            (20304, "Rhian's Dyes: now Three Kinds of Trouble, The Hill War"),
            (20302, "Balance of Nature: now Balance of Nature, The Alchemist's Garden"),
            (20306, "Beautiful Music: now Beautiful Music, The Alchemist's Garden"),
            (20068, "Kylirean's New Armor: now The Watch's New Armour, The Stolen Harvest"),
            (20866, "Lesser of Two Evils: now The Lesser of Two Evils, The Stolen Harvest"),
            (20076, "Alastriona's Chest: Hughar's part is now Hughar's Ledger; the rest sent you to three other zones"),
            (20868, "Riona's Revenge: now Riona's Revenge, Who Woke the Barrow?"),
            (20075, "Regional Distinctions: the Lough Derg part is now What the Roane Saw; the rest crossed four zones"),
            // The 1.65 classics retold in the story system (2026-12-05, hib_lough_derg.json, derg_classic)
            (20069, "The Bug Catcher's Studies: now The Bug Catcher's Studies (Ignius, story)"),
            (21397, "Spicket, Spackit and Spykit: now Spackit and Spykit (Ignius, story); Spicket is out by Ardee"),
            (21399, "Little Wind: now Little Wind (Reidie, story; the ruins on Connacht's moor) - 2026-12-08"),
        };

        /// <summary>Camelot Hills (2026-12-05): the 1.65 classics that start and play out here, retold in the story
        /// system (alb_camelot_hills.json, camelot_classic) or folded into a story quest that already tells them.</summary>
        static readonly (int Id, string Why)[] CamelotHills =
        {
            (20022, "Lady Leana: now The Lady of the Ring (Nob)"),
            (20207, "Cleric Mulgrut: now The Graveyard by the River (Bran)"),
            (20208, "Search for Sil: now Search for Sil (Sir Dorian)"),
            (20209, "Father Hugrath: now The Ruin Upriver (Frip)"),
            (20211, "Staff of Life: clashes with Aithne Con's story"),
            (20216, "The Growling Ghost: clashes with Cyfwlch's story"),
            (20515, "Zombie Problem: now Zombie Problem (Gronyr Gloyw)"),
            (20516, "Bandit Ears: now The Bounty Writ (Derwyn)"),
            (21330, "Heart of Sephucoth: folded into Sunken Cargo"),
            (21331, "Sunken Cargo: now Sunken Cargo (Cullen)"),
            (20388, "Guarding the Stone: now Guarding the Stone (Sir Bedwyr)"),
            (20587, "Willing Sacrifice: now The Willing Sacrifice (Brother Codeth)"),
            (20200, "Heart of Albion: now Heart of Albion (Lady Nimue)"),
            (20661, "Prelude to War: now Prelude to War (Master Kless)"),
        };

        /// <summary>Vale of Mularn (2026-12-05): the same, for mid_mularn.json (mularn_classic).</summary>
        static readonly (int Id, string Why)[] ValeOfMularn =
        {
            (20096, "Learn the Hunt: now Learn the Hunt (Aegan)"),
            (20097, "Rinda's Lost Keys: now Rinda's Lost Keys"),
            (20102, "Aegan's Letter to Helen: folded into Learn the Hunt"),
            (20103, "Bolli's Leather Supplies: now Bolli's Knife"),
            (20117, "Smyga's Raid: now Smyga's Raid (Carr)"),
            (20118, "Spat the Wild Cat: now Spat the Wild Cat (Vik)"),
            (20367, "Simple Misgivings: now Simple Misgivings (Hallmund)"),
            (20371, "Monstrous Beast: now Monstrous Beast (Vik)"),
            (21146, "Evenings Empty Blessing: its barrow is The Bone-Collectors' now"),
            (21464, "Defeat the Hobgoblin Anklebiter: now the same (Carr)"),
            (20369, "Mucking Through the Ick: now the same (Yver Tiu)"),
            (21465, "Brack: Rollo's Story: now Brack's Hammer (Brack, Rollo's apprentice)"),
            (20389, "Widower Hunt: now the same (Yver Tiu)"),
            (20384, "Family Business: now the same (Thrand)"),
            (20137, "Young Fire Wyrm Lord: now the same (Bolli)"),
            (20386, "Strange Powers: now the same (Yver Tiu)"),
            (21264, "Dark Places of the Soul: now the same (Yver Tiu; Idona is a merchant and keeps her shop)"),
        };

        /// <summary>Connacht (2026-12-08, quest round 2): the 1.65 classics that start and play out here, retold in
        /// hib_connacht.json (cn_classic).</summary>
        static readonly (int Id, string Why)[] Connacht =
        {
            (20837, "Wolf Infestation: now Lean Wolves (Druidess Eabha)"),
            (20840, "Fagan's Wand: now The Blackthorn Wand (Nyderra, story)"),
            // (the classics that start here and cross into other zones, retold too - owner 2026-12-08; cn_cq)
            (20070, "Evan's Notes: now Evan's Notes (Ruan at Evan's stall)"),
            (20071, "Cristin's Supplies: now Cristin's Supplies (Dallan at Cristin's stall)"),
            (20074, "Fearan: now Fearan (Deirbhile at Fianait's stall)"),
            (20081, "Larylle's Necklace: now Larylle's Necklace (story)"),
            (20870, "Eoghan's Spell: now Eoghan's Spell (story)"),
            (21398, "Straw's In Town: now Straw's In Town (Tethra, story)"),
            (21401, "Keara's Enchantment: now Keara's Enchantment (story)"),
            (21402, "Rest in Peace: now Rest in Peace (Gogarty Muire, story)"),
        };

        /// <summary>East Svealand (2026-12-08, quest round 2): the 1.65 classics that start and play out here, retold in
        /// mid_east_svealand.json - and (owner 2026-12-08) the ones that go under the hills or were left over, retold in
        /// es_cq. (Class quests left on for the class pass: Cape of the Mother Wolf, Krrrck's Torment, The Legend of
        /// Fenrir's Folly, An End to the Daggers, Bones of the Dead - their givers' story people still give them.)</summary>
        /// <summary>Salisbury Plains (Round 3; classics pass 2026-12-10, r3/classic_r34_plan.md).</summary>
        static readonly (int Id, string Why)[] SalisburyPlains =
        {
            (20034, "Escaped Bandits: their camp is Cottrel's runaways now (The Men Who Ran South)"),
            (20213, "Growler's Necklace: part of The Growling Ghost (off); Cyfwlch is Camelot Hills' story"),
            // FOLD - folded into story quests:
            (20605, "Druid Medicine: folded into The White Horse (Rhodri's medicine)"),
            // NEW - retold as new story quests:
            (20640, "Supplies for Lillian: now Supplies for Lillian (Beria, story)"),
        };
        /// <summary>Campacorentin (Round 4; classics pass 2026-12-10, r3/classic_r34_plan.md).</summary>
        static readonly (int Id, string Why)[] Campacorentin =
        {
            (20222, "Amulet of the Planes: Lonry Aetheoc and Ciraron Webweaver are gone (class pass to retell)"),
            (20035, "Oaken Boots: the Oaken Knight is the story's now; Calya's smithing is Contyth's Hammer (BMS)"),
            // FOLD - folded into story quests:
            (21334, "Goblin Hunting: folded into The Missing Page (the boy's remains, Huntress Lenna)"),
            // NEW - retold as new story quests:
            (20037, "Nenet's Research: now Nenet's Research (story)"),
            (20224, "The Walelden's Pendant: now The Walelden's Pendant (story)"),
            (20637, "Outcast Ormgarth: now Outcast Ormgarth (story)"),
        };
        /// <summary>West Svealand (Round 3; classics pass 2026-12-10, r3/classic_r34_plan.md).</summary>
        static readonly (int Id, string Why)[] WestSvealand =
        {
            (20125, "Paranoid Guard: Squirt is cleared (ws_helda's house)"),
            (20375, "Protect Huginfell: covered by Huginfel's Own and Count Them"),
            // FOLD - folded into story quests:
            (20126, "Reach of the Shadow: folded into The Haxa"),
            (20129, "Living Warning: folded into The Wolf-Cord (Fridgeir)"),
            (20381, "Trustan's Belongings: folded into The Southern Road"),
            (21141, "Sveawolf Guardian: folded into Old Smoke"),
            (21147, "Fervent: folded into Fed (Wildtooth)"),
            (21187, "Better Off Buried: folded into The Haxa"),
            // NEW - retold as new story quests:
            (20116, "Minx Wiley: now Silent Death (story)"), (20120, "Hunting Party: now Silent Death (story)"),
            (20130, "Silent Death: now Silent Death (story)"),
            (20124, "Lover's Circle: now Sugnhild (story)"), (20131, "Sugnhild's Revenge: now Sugnhild (story)"),
            (20127, "Waking of the Fallen: now The Healer of Eir (story)"),
            (20377, "Protecting the Healer: now The Healer of Eir (story)"),
        };
        /// <summary>Gotar (Round 4; classics pass 2026-12-10, r3/classic_r34_plan.md). Nimh's Secret, Furf's Reward,
        /// Zrit-Zrit's Item and Cargila's Blessing stay on: all Skona Ravine, for Skona's round.</summary>
        static readonly (int Id, string Why)[] Gotar =
        {
            (20380, "Helping the Werewolves: needs The Creatures of Myrkwood, which is off"),
            // NEW - retold as new story quests:
            (21145, "Looking Ahead: now Looking Ahead (Greyfell, story)"),
        };
        /// <summary>Silvermine Mountains (Round 3; classics pass 2026-12-10, r3/classic_r34_plan.md).</summary>
        static readonly (int Id, string Why)[] Silvermine =
        {
            (20063, "Enchanted Bandit Hunt: Seireadan is the Stone-Singer's now"),
            (20308, "Sad Fomorie: Stinky is Stinky's story now"),
            (20310, "A Piece of Gormghlaith's Mind: Boss is Boss's story now"),
            (20320, "Piaras and Lhia: level 49, all out of zone; Lhia for Lough Gur's round"),
            (20906, "Returning for More: needs Traces of the Mad Changlings, which is off"),
            (20980, "Vial of Glowing Gasses -- Kill Task: tasks come from the Bounty Master"),
            // FOLD - folded into story quests:
            (20060, "Troya's Research: folded into Moon-Lung"),
            (20072, "Gormghlaith's Tea: folded into Stolen Tools"),
            (20875, "Treasure Hunt: folded into The Overseer"),
            (20316, "Freeing Osier: now Freeing Osier (Rionach, story)"),
            // NEW - retold as new story quests:
            (20303, "Clik's Raids: now Little Thieves (story)"), (20869, "Scuttle: now Little Thieves (story)"),
            (20309, "Spinner's Cloak: now Banba's Cloak (story)"), (20314, "Returning to the Source: now Banba's Cloak (story)"),
            (20319, "Banba's Road to Grandmaster: now Banba's Cloak (story)"),
            (21400, "Lochlain's Curse: now Coilin's Curse (story)"),
        };
        /// <summary>Shannon Estuary (Round 4; classics pass 2026-12-10, r3/classic_r34_plan.md).</summary>
        static readonly (int Id, string Why)[] Shannon =
        {
            (20871, "Setting Sail: Ualtar is cleared"),
            (20936, "Criofan's Fish: Kaen Kedger is the story's now (class pass to retell)"),
            (20937, "Criofan's Fish"), (20938, "Criofan's Fish"),
            (20981, "Detrital Crab Meat -- Kill Task: tasks come from the Bounty Master"),
            // FOLD - folded into story quests:
            (20313, "Storyteller's Tale: folded into The Eriu Hostage"),
            (20809, "Tadhg's Lost Treasure: folded into Salt in the River"),
            (20817, "Connla's Fever: folded into The Salt in the Barrels"),
            // NEW - retold as new story quests:
            (20312, "Sile's Sight: now Sile's Sight (Oran O'Braonain, story)"),
        };

        /// <summary>Avalon Marsh (2026-12-10, Round 5): the classics retold or folded in alb_avalon_marsh.json.</summary>
        static readonly (int Id, string Why)[] AvalonMarsh =
        {
            (20019, "Camdene's Components: now Camdene's Components (Dilwen, am_camdenes_components)"),
            (20030, "Slythcur Cloak: now Slythcur Cloak (Mallt, am_slythcur_cloak)"),
            (20041, "Tyngyr's Daughter: now Tyngyr's Daughter (Ffraid Blade, am_tyngyrs_daughter)"),
            (20217, "Reaching Beyond: now Apples on the Tide (Old Cari, am_isle_apples)"),
            (20638, "Dugan's Magical Totem: now The Crowned Man (Granfer Sedge, am_false_king)"),
        };

        /// <summary>Myrkwood (2026-12-10, Round 5): the classics retold in mid_myrkwood.json.</summary>
        static readonly (int Id, string Why)[] Myrkwood =
        {
            (20099, "Trapper's Pride: now Trapper's Pride (Wariel, mw_trapper)"),
            (20128, "The Creatures of Myrkwood: now The Creatures of Myrkwood (Vigulf, mw_creatures)"),
        };

        /// <summary>Valley of Bri Leith (2026-12-10, Round 5): the classic folded into hib_bri_leith.json.</summary>
        static readonly (int Id, string Why)[] BriLeith =
        {
            (21423, "Traces of the Mad Changlings: now Fair Swap (Dunlaith, bl_fair_swap)"),
        };

        /// <summary>Round 6 (missed at its install) and Round 7 (claude 2026-12-11): classics retold as story quests.</summary>
        static readonly (int Id, string Why)[] LoughGur =
        {
            (20903, "The Piper's Price: now The Piper's Price (Amynda, lg_pipers_price)"),
        };
        static readonly (int Id, string Why)[] BlackMountainsNorth =
        {
            (20024, "Thinking Cap: now The Thinking Cap (Hafwen, bn_thinking_cap)"),
            (20026, "Dragon Ant Charm: now The Dragon-Ant Charm (Nonn, bn_ant_charm)"),
            (20693, "Afanc Hatchling Tongue: now The Afanc's Brood (Heilyn, bn_afanc_tongue)"),
        };
        static readonly (int Id, string Why)[] CliffsOfMoher =
        {
            (20900, "The Broken Seal: now The Broken Seal (Tobryn, cm_broken_seal)"),
            (20907, "The Anxious Healer: now The Anxious Healer (Cinead, cm_anxious_healer)"),
            (20977, "Gold Lined Drinking Horn: now The Gold-Lined Horn (Pethos, cm_drinking_horn)"),
        };
        static readonly (int Id, string Why)[] Skona =
        {
            (20135, "Furf's Reward: now Furf (Tradande, sk_furf)"),
            (20139, "Zrit-Zrit's Item: folded into The Caches (sk_timber_badgers)"),
            (20142, "Cargila's Blessing: now Nine Lives (sk_cargila)"),
            (20134, "Nimh's Secret: no Nimh in Skona's world - it can't be finished"),
        };

        static readonly (int Id, string Why)[] EastSvealand =
        {
            (20098, "Sveabone Hilt Sword: now The First Blade (Gridash)"),
            (20107, "Tric's Lost List: now Tric's Book (Tric)"),
            (20109, "Tomte Jerkin: now Horseshoe Bracers (Ingerd the Smith)"),
            (20110, "Hole of the Dead: now The Drake-Slayer's Barrow (Frimeth)"),
            (20113, "Bluebell's Disappearance: now Bluebell (Dwarven Guard Eske)"),
            (20114, "Copious Striders: now The Strider's Leg (Alomali)"),
            (20115, "Letter to Sveck: now A Letter to Sveck (Kristen)"),
            (20368, "Svartmoln's Appetite: now The Smokehouse Bear (Kyba)"),
            (20370, "A Deed of Old: now A Deed of Old (Sveck)"),
            (20372, "Tomte Problems: now Thorgil's Chest (Thorgil)"),
            (20373, "Tomte Plot: now The Tomte Plot (Thorgil)"),
            (20374, "Covet Wiley: now The Night Thief of Dvalin (Asta the Wainwright)"),
            (21463, "Troubled Wild: now Troubled Wild (Erekith)"),
            (20119, "Klippa's Claw: now Klippa's Claw (Alomali and Lilib, es_cq)"),
            (20122, "Thorgil's Daughter: now Thorhalla (Thorgil, es_cq)"),
            (20376, "Tomte of Doom: now The Tomte Map (Yandu, es_cq)"),
            (21140, "Brutal Chains: folded into A Thrall's Price (Kolbein's pens; the runaways' cut collars)"),
        };

        /// <summary>Black Mountains South (2026-12-08, quest round 2): the 1.65 classics that start here, retold in
        /// alb_black_mtns_south.json - the ones that cross into other zones too (owner 2026-12-08: retell them to the new
        /// standard, keeping their theme; bm_cq).</summary>
        static readonly (int Id, string Why)[] BlackMountainsSouth =
        {
            (20017, "Ripper: now Ripper (Lieutenant Jursen, story)"),
            (20020, "Goblin Incursion: now Goblin Incursion (Guard Reed, story)"),
            (20021, "Hunt for Slith: now The Mother of the Marsh (Commander Burcrif)"),
            (20023, "Dunan's Bear Tooth: now Dunan's Bear Tooth (story)"),
            (20028, "Sals' Jar: now Sals' Jar (story)"),
            (20031, "Siom's Staff: now Siom's Staff (bm_cq_siom)"),
            (20218, "Contyth's Hammer: now Contyth's Hammer (bm_cq_contyth)"),
            (20510, "Flint Weapons: now the end of Rock Imps (Stonemason Harwin)"),
            (20511, "Nain Hunting: now The Nain Raids (Sir Ambiz)"),
            (20512, "Rock Imps: now Rock Imps (Crep Pew, story)"),
            (20548, "Niea's Missing Brother: now Niea's Missing Brother (bm_cq_niea)"),
            (20550, "Tainted Magic: now The Conjurer's Pouch (Maggie McClellan)"),
            (20570, "Barnett's Shield: now Barnett's Shield (bm_cq_barnett)"),
            (21332, "Price of Courage: now Price of Courage (Jezzy Piper)"),
            (21333, "Sir Gleran's Lost Necklace: now Sir Gleran's Necklace (bm_cq_necklace)"),
        };

        /// <summary>The guards', merchants' and crafters' old tasks (/task, whisper "task") are retired: repeatable work
        /// comes from the Bounty Masters (owner 2026-11-21: "No /whisper tasks. Tasks can come from the Bounty Master").</summary>
        public static bool GuardTasksRetired = true;

        /// <summary>What a would-be task giver says instead: where the nearest Bounty Master is.</summary>
        public static bool TellAboutBounties(GamePlayer player, GameLiving giver)
        {
            if (player == null || giver == null || giver.Realm == eRealm.None)
                return false;
            BountyMasterNPC master = BountyMasterRuntime.GetMaster(player.Realm);
            foreach (GameObject o in player.CurrentRegion?.Objects ?? System.Array.Empty<GameObject>())
                if (o is BountyMasterNPC m && m.Realm == player.Realm &&
                    (master == null || player.GetDistanceTo(m) < player.GetDistanceTo(master)))
                    master = m;
            string where = master == null ? "a Bounty Master" : $"{master.Name}, the Bounty Master in {master.CurrentZone?.Description}";
            player.Out.SendMessage($"{giver.Name} says, \"We don't hand out tasks any more. Ask {where} for work.\"",
                PacketHandler.eChatType.CT_Say, PacketHandler.eChatLoc.CL_ChatWindow);
            return true;
        }

        static HashSet<int> _ids;

        public static IReadOnlyCollection<int> BuiltIn => LoughDerg.Concat(CamelotHills).Concat(ValeOfMularn).Concat(Connacht).Concat(EastSvealand).Concat(BlackMountainsSouth)
            .Concat(AvalonMarsh).Concat(Myrkwood).Concat(BriLeith)
            .Concat(SalisburyPlains).Concat(Campacorentin).Concat(WestSvealand).Concat(Gotar).Concat(Silvermine).Concat(Shannon)
            .Concat(LoughGur).Concat(BlackMountainsNorth).Concat(CliffsOfMoher).Concat(Skona)
            .Select(q => q.Id).ToArray();

        /// <summary>Whether a data quest is turned off.</summary>
        public static bool IsDisabled(int id)
        {
            _ids ??= Load();
            return _ids.Contains(id);
        }

        public static void Reload() => _ids = Load();

        static HashSet<int> Load()
        {
            var ids = new HashSet<int>(BuiltIn);
            try
            {
                string root = GameServer.Instance?.Configuration?.RootDirectory;
                string f = root == null ? null : Path.Combine(root, "disabled-quests.txt");
                if (f != null && File.Exists(f))
                    foreach (string line in File.ReadAllLines(f))
                    {
                        string t = line.Split('#')[0].Trim();
                        if (int.TryParse(t, out int id))
                            ids.Add(id);
                    }
            }
            catch (Exception ex)
            {
                Console.WriteLine($"[QuestCleanup] {ex.Message}");
            }
            return ids;
        }
    }
}
