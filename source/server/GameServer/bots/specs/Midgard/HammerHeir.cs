namespace DOL.GS
{
    public class HammerHeirBotSpec : BotSpec
    {
        public HammerHeirBotSpec()
        {
            SpecName = "HammerHeirBotSpec";
            Is2H = true;
            WeaponOneType = eObjectType.Hammer;
            WeaponTwoType = eObjectType.Hammer;
            DamageType = eWeaponDamageType.Crush;
            SpecType = eSpecType.TwoHanded;
            Add(Specs.Hammer, 50, 0.9f);
            Add(Hammers.Craft, 48, 1.0f);
            Add(Specs.Parry, 18, 0.2f);
        }
    }
}
