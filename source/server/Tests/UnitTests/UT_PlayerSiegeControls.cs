using System.Reflection;
using System.Runtime.CompilerServices;
using DOL.Database;
using DOL.GS;
using NUnit.Framework;
using static DOL.GS.PlayerSiegeControls;

namespace DOL.UnitTests
{
    // (claude 2026-12-13, siege controls) the pure rules behind the action-combat siege controls
    [TestFixture]
    public class UT_PlayerSiegeControls
    {
        private static readonly IObjectDatabase Empty = DispatchProxy.Create<IObjectDatabase, UT_UnobservedConcentration.EmptyReads>();
        private sealed class Server : GameServer { protected override IObjectDatabase DataBaseImpl => Empty; }
        private GameServer _previous;
        [SetUp] public void Setup()
        { _previous = GameServer.Instance; GameServer.LoadTestDouble((Server)RuntimeHelpers.GetUninitializedObject(typeof(Server))); }
        [TearDown] public void Cleanup() => GameServer.LoadTestDouble(_previous);

        [Test]
        public void NewestOfGroundTargetAndTargetAims()
        {
            Assert.That(ChooseArtilleryAim(true, true, 1000, 2000), Is.EqualTo(AimSource.Target));
            Assert.That(ChooseArtilleryAim(true, true, 2000, 1000), Is.EqualTo(AimSource.Ground));
        }

        [Test]
        public void TiesKeepTheGroundTargetFirst()
            => Assert.That(ChooseArtilleryAim(true, true, 0, 0), Is.EqualTo(AimSource.Ground));

        [Test]
        public void EitherAloneAimsAndNeitherHasNothing()
        {
            Assert.That(ChooseArtilleryAim(true, false, 0, 5000), Is.EqualTo(AimSource.Ground));
            Assert.That(ChooseArtilleryAim(false, true, 5000, 0), Is.EqualTo(AimSource.Target));
            Assert.That(ChooseArtilleryAim(false, false, 1, 2), Is.EqualTo(AimSource.None));
        }

        [TestCase(0, 0, 0, true)]
        [TestCase(800, 0, 0, true)]
        [TestCase(566, 565, 0, true)]      // ~799.5 across
        [TestCase(801, 0, 0, false)]
        [TestCase(600, 600, 0, false)]     // ~848 across
        [TestCase(100, 0, 400, true)]
        [TestCase(100, 0, -401, false)]
        public void PlacementStaysWithinTwentyMetres(int dx, int dy, int dz, bool ok)
        {
            Assert.That(PlacementInRange(500_000, 600_000, 8_000, 500_000 + dx, 600_000 + dy, 8_000 + dz), Is.EqualTo(ok));
        }

        [TestCase("deploy_siege_catapult", KitKind.Catapult, true)]
        [TestCase("deploy_siege_catapult3", KitKind.Catapult, true)]
        [TestCase("deploy_siege_trebuchet2", KitKind.Trebuchet, true)]
        [TestCase("deploy_siege_ballista", KitKind.Ballista, true)]
        [TestCase("deploy_siege_ram", KitKind.Ram, false)]
        [TestCase("deploy_heavy_siege_ram", KitKind.Ram, false)]
        [TestCase("offline_siege_field_repair_kit", KitKind.None, false)]
        [TestCase("ordinary_sword", KitKind.None, false)]
        [TestCase(null, KitKind.None, false)]
        public void OnlyArtilleryKitsArePlaced(string id, KitKind kind, bool placeable)
        {
            Assert.That(KindOfKit(id), Is.EqualTo(kind));
            Assert.That(IsPlaceable(KindOfKit(id)), Is.EqualTo(placeable));
        }

        [Test]
        public void IdleUnownedWeaponQueuesNothing()
        {
            var weapon = new GameSiegeCatapult();
            Assert.DoesNotThrow(() => weapon.Aim());
            Assert.DoesNotThrow(() => weapon.Fire());
            Assert.That(weapon.AimQueued, Is.False);
            Assert.That(weapon.FireQueued, Is.False);
            Assert.That(ChooseArtilleryAim(weapon), Is.EqualTo(AimSource.None));
        }
    }
}
