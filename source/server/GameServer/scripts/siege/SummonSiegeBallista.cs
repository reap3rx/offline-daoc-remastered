using System.Collections.Generic;
using DOL.GS.Keeps;

namespace DOL.GS.Spells
{
    [SpellHandler(eSpellType.SummonSiegeBallista)]
    public class SummonSiegeBallista : SpellHandler
    {
	    public SummonSiegeBallista(GameLiving caster, Spell spell, SpellLine line)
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

            
            foreach (AbstractArea area in Caster.CurrentAreas)
            {
	            if (area is KeepArea)
	            {
		            if (((KeepArea)area).Keep.IsPortalKeep)
		            {
			            MessageToCaster("You cannot use siege weapons here (PK)!", PacketHandler.eChatType.CT_SpellResisted);
			            return false;
		            }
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
            
            GameSiegeBallista bal = new GameSiegeBallista();
            Point3D spot = _spot ?? new Point3D(Caster.X, Caster.Y, Caster.Z); // (claude 2026-12-13, siege controls)
            bal.X = spot.X;
            bal.Y = spot.Y;
            bal.Z = spot.Z;
            bal.Heading = PlayerSiegeControls.PlacedHeading(Caster, spot);
            bal.CurrentRegion = Caster.CurrentRegion;
            bal.Model = 0x0A55;
            bal.Level = 3;
            bal.Name = "field ballista";
            bal.Realm = Caster.Realm;
            bal.AddToWorld();
            PlayerSiegeControls.ControlIfNear(bal, Caster); // (claude 2026-12-13, siege controls) placed away: walk to it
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
