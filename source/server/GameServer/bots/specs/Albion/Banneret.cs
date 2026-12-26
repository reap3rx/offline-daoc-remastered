namespace DOL.GS
{
    public class BanneretBotSpec : BotSpec
    {
        public BanneretBotSpec()
        {
            SpecName = "BanneretBotSpec";
            WeaponOneType = eObjectType.SlashingWeapon;
            SpecType = eSpecType.OneHanded;
            Add(Specs.Slash, 50, 0.8f);
            Add(Banneret.Court, 45, 0.9f);
            Add(Banneret.Command, 38, 0.7f);
            Add(Specs.Parry, 14, 0.1f);
        }
    }
}
