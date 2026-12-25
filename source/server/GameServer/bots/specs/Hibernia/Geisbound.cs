namespace DOL.GS
{
    public class GeisboundBotSpec : BotSpec
    {
        public GeisboundBotSpec()
        {
            SpecName = "GeisboundBotSpec";
            Is2H = true;
            WeaponOneType = eObjectType.CelticSpear;
            WeaponTwoType = eObjectType.CelticSpear;
            SpecType = eSpecType.TwoHanded;
            Add(Specs.Celtic_Spear, 50, 0.9f);
            Add(Geasa.Spec, 48, 1.0f);
            Add(Specs.Parry, 18, 0.2f);
        }
    }
}
