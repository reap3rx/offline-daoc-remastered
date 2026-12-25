namespace DOL.GS
{
    public class VeilbladeBotSpec : BotSpec
    {
        public VeilbladeBotSpec()
        {
            SpecName = "VeilbladeBotSpec";
            Is2H = false;
            WeaponOneType = eObjectType.Piercing;
            SpecType = eSpecType.OneHanded;
            Add(Specs.Piercing, 50, 0.9f);
            Add(Echoes.Spec, 48, 1.0f);
            Add(Specs.Parry, 18, 0.2f);
        }
    }
}
