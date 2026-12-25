namespace DOL.GS
{
    public class CaliburnBotSpec : BotSpec
    {
        public CaliburnBotSpec()
        {
            SpecName = "CaliburnBotSpec";
            Is2H = true;
            WeaponOneType = eObjectType.TwoHandedWeapon;
            WeaponTwoType = eObjectType.TwoHandedWeapon;
            DamageType = eWeaponDamageType.Slash;
            SpecType = eSpecType.TwoHanded;
            Add(Specs.Two_Handed, 50, 0.9f);
            Add(Brands.Spec, 48, 1.0f);
            Add(Specs.Parry, 18, 0.2f);
        }
    }
}
