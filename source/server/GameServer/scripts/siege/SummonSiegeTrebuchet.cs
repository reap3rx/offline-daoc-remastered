using System.Collections.Generic;
using System.Linq;
using DOL.GS.Keeps;

namespace DOL.GS.Spells
{
    [SpellHandler(eSpellType.SummonSiegeTrebuchet)]
    public class SummonSiegeTrebuchet : SpellHandler
    {
	    public SummonSiegeTrebuchet(GameLiving caster, Spell spell, SpellLine line)
            : base(caster, spell, line) { }

        private Point3D _spot; // (claude 2026-12-13, siege controls) where the engine is set up

        public override bool StartSpell(GameLiving target)
        {
            if (!Caster.CurrentZone.IsOF || Caster.CurrentRegion.IsDungeon)
            {
			    MessageToCaster("You cannot use siege weapons here!", PacketHandler.eChatType.CT_SpellResisted);
			    return false;
		    }
            // (claude 2026-12-13, siege controls) set up where the client chose (/siegeplace), within 20 m - or at the
            // caster's feet as always when no point was sent
            if (!PlayerSiegeControls.TryTakePlacement(Caster, out _spot, out string placeError))
            {
                MessageToCaster(placeError, PacketHandler.eChatType.CT_SpellResisted);
                return false;
            }


            var currentAreas = Caster.CurrentAreas.ToList();
            
            foreach (var area1 in currentAreas)
            {
	            var area = (AbstractArea) area1;
	            if (area is KeepArea {Keep: {IsPortalKeep: true}})
	            {
		            MessageToCaster("You cannot use siege weapons here (PK)!", PacketHandler.eChatType.CT_SpellResisted);
		            return false;
	            }
            }

            //Only allow one treb/catapult in the radius
            int trebSummonRadius = 500;
			foreach (GameNPC npc in WorldMgr.GetNPCsCloseToSpot(Caster.CurrentRegionID, _spot, (ushort) trebSummonRadius)) // (claude 2026-12-13, siege controls) around the spot
			{
				if (npc is GameSiegeCatapult)
				{
					MessageToCaster("You are too close to another trebuchet or catapult and cannot summon here!", PacketHandler.eChatType.CT_SpellResisted);
                    return false;
				}
			}

            return base.StartSpell(target);
        }
        
	    public override void ApplyEffectOnTarget(GameLiving target)
        {
	        if (!Caster.CurrentZone.IsOF || Caster.CurrentRegion.IsDungeon){
		        MessageToCaster("You cannot use siege weapons here!", PacketHandler.eChatType.CT_SpellResisted);
		        return;
	        }
	        
            base.ApplyEffectOnTarget(target);
            
            GameSiegeTrebuchet tre = new GameSiegeTrebuchet();
            Point3D spot = _spot ?? new Point3D(Caster.X, Caster.Y, Caster.Z); // (claude 2026-12-13, siege controls)
            tre.X = spot.X;
            tre.Y = spot.Y;
            tre.Z = spot.Z;
            tre.Heading = PlayerSiegeControls.PlacedHeading(Caster, spot);
            tre.CurrentRegion = Caster.CurrentRegion;
            tre.Model = 0xA2E;
            tre.Level = 3;
            tre.Name = "trebuchet";
            tre.Realm = Caster.Realm;
            tre.AddToWorld();
            PlayerSiegeControls.ControlIfNear(tre, Caster); // (claude 2026-12-13, siege controls) placed away: walk to it
        }

        public override bool CheckBeginCast(GameLiving selectedTarget)
        {
	        if (!Caster.CurrentZone.IsOF || Caster.CurrentRegion.IsDungeon){
		        MessageToCaster("You cannot use siege weapons here!", PacketHandler.eChatType.CT_SpellResisted);
		        return false;
	        }

            return base.CheckBeginCast(selectedTarget);
        }

        public override IList<string> DelveInfo
		{
			get
			{
				var list = new List<string>();
				list.Add(string.Format("  {0}", ShortDescription));

				return list;
			}
		}
    }
}
