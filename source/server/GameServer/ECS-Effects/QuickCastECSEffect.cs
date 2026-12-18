using DOL.GS.PacketHandler;
using DOL.Language;

namespace DOL.GS
{
    public class QuickCastECSGameEffect : ECSGameAbilityEffect
    {
        public QuickCastECSGameEffect(in ECSGameEffectInitParams initParams) : base(initParams)
        {
            EffectType = eEffect.QuickCast;
        }

        // (claude 2026-12-11, bug doc: quickcast toggle) Quickcast is a toggle now: on until turned off (duration 0 = no
        // expiry), every spell cast while it is on goes 1.5x faster (after dexterity, casting speed and the 40% floor) and
        // costs double power; channelled spells gather 1.5x faster too (ChannelCasting). No longer uninterruptible.
        public const int DURATION = 0;
        public const double SPEED = 1.5;

        /// <summary>Quickcast is on for this caster (players only - bots never use it).</summary>
        public static bool IsOn(GameLiving living) =>
            living != null && living is not GameBot && EffectListService.GetAbilityEffectOnTarget(living, eEffect.QuickCast) != null;

        /// <summary>A cast (or channel) time under quickcast: 1.5x the speed.</summary>
        public static int Faster(int castMs) => (int) (castMs / SPEED);

        public override ushort Icon => 0x0190;
        public override string Name => LanguageMgr.GetTranslation(((GamePlayer) Owner).Client, "Effects.QuickCastEffect.Name");
        public override bool HasPositiveEffect => true;

        public override long GetRemainingTimeForClient()
        {
            return 0;
        }

        public override void OnStartEffect()
        {
            if (Owner is GamePlayer player)   // (claude 2026-12-11, bug doc: quickcast toggle)
                player.Out.SendMessage("Quickcast on: your spells cast 1.5x faster for double the power.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
        }

        public override void OnStopEffect() { }

        public void Cancel(bool playerCancel)
        {
            if (playerCancel)
            {
                if (Owner is GamePlayer player)   // (claude 2026-12-11, bug doc: quickcast toggle)
                    player.Out.SendMessage("Quickcast off.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
            }

            End(playerCancel);
        }
    }
}
