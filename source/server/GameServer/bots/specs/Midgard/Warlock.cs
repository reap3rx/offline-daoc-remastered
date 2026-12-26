namespace DOL.GS
{
    public class WarlockBotSpec : BotSpec
    {
        public WarlockBotSpec()
        {
            SpecName = "WarlockBotSpec";
            WeaponOneType = eObjectType.Staff;
            Is2H = true;
            SpecType = eSpecType.None;
            Add(Specs.Cursing, 46, 1.0f);
            Add(Specs.Witchcraft, 30, 0.6f);
            Add(Specs.Hexing, 12, 0.1f);
        }
    }
}
