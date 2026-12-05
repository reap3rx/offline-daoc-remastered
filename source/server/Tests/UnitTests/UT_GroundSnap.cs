using System.Numerics;
using DOL.GS;
using NUnit.Framework;

namespace DOL.UnitTests;

/// <summary>Spawns put on the ground (owner 2026-12-03): when a spawn belongs on the floor found under or over it.</summary>
[TestFixture]
public class UT_GroundSnap
{
    [Test]
    public void FloatingAndSunkSpawnsBelongOnTheFloor()
    {
        Assert.That(GroundSnap.Belongs(1000, 1000, 3000, new Vector3(1000, 1000, 2600), 0), Is.True, "10 m in the air");
        Assert.That(GroundSnap.Belongs(1000, 1000, 2400, new Vector3(1000, 1000, 2600), 0), Is.True, "5 m under the ground");
        Assert.That(GroundSnap.Belongs(1000, 1000, 2630, new Vector3(1000, 1000, 2600), 0), Is.False, "close enough already");
        Assert.That(GroundSnap.Belongs(1000, 1000, 3000, new Vector3(1100, 1000, 2600), 0), Is.False, "the floor is off to the side");
    }

    [Test]
    public void CreaturesOfTheWaterStayInIt()
    {
        Assert.That(GroundSnap.Belongs(1000, 1000, 2000, new Vector3(1000, 1000, 1500), 2100), Is.False, "under the water");
        Assert.That(GroundSnap.Belongs(1000, 1000, 2140, new Vector3(1000, 1000, 1500), 2100), Is.False, "at the surface");
        Assert.That(GroundSnap.Belongs(1000, 1000, 3000, new Vector3(1000, 1000, 2600), 2100), Is.True, "above the water's level, on dry land");
    }

    [Test]
    public void ARoofOverItIsNotItsFloor_TheGroundBeneathIs()
    {
        // (owner 2026-12-03: curmudgeons in the air over their camp - by a lean-to, the nearest floor was its roof)
        var roof = new Vector3(1000, 1000, 5880);
        Assert.That(GroundSnap.Landing(5660, roof, new Vector3(1000, 1000, 5650)), Is.Null, "on the ground under the roof already: it stays");
        Assert.That(GroundSnap.Landing(5760, roof, new Vector3(1000, 1000, 5650)), Is.EqualTo(new Vector3(1000, 1000, 5650)), "in the air under the roof: down");
        Assert.That(GroundSnap.Landing(5400, roof, null), Is.EqualTo(roof), "under the ground, nothing beneath: up onto the floor");
        Assert.That(GroundSnap.Landing(6200, roof, new Vector3(1000, 1000, 5650)), Is.EqualTo(roof), "over the roof: the roof is under it");
    }

    [Test]
    public void AWalkerStoppedOverADip_IsPutDownOnTheFloor()
    {
        // (owner 2026-12-03: event monsters and bots "floating" where they stopped to fight - the server moves a walker
        // in a straight line between its path's points, its height too, and over a dip that line is in the air)
        Assert.That(NpcMovementComponent.Settle(5000, false, 4700), Is.EqualTo(4700f), "7.5 m over the floor: down");
        Assert.That(NpcMovementComponent.Settle(4800, false, 4700), Is.Null, "2.5 m: the client draws it on its ground");
        Assert.That(NpcMovementComponent.Settle(5000, true, 4700), Is.Null, "on a floor (a bridge, a deck): it stays");
        Assert.That(NpcMovementComponent.Settle(5000, false, null), Is.Null, "nothing under it: it stays");
    }

    [Test]
    public void HangingOverWaterOrOffAnEdge_StepsOntoTheGroundBeside()
    {
        Assert.That(GroundSnap.Hanging(1000, 1000, 4960, new Vector3(1150, 1000, 4600), 0), Is.True, "9 m up, the shore 4 m away");
        Assert.That(GroundSnap.Hanging(1000, 1000, 4630, new Vector3(1150, 1000, 4600), 0), Is.False, "level with the shore: not hanging");
        Assert.That(GroundSnap.Hanging(1000, 1000, 4500, new Vector3(1150, 1000, 4600), 0), Is.False, "below the shore: in the water");
        Assert.That(GroundSnap.Hanging(1000, 1000, 4960, new Vector3(1500, 1000, 4600), 0), Is.False, "the ground too far off");
        Assert.That(GroundSnap.Hanging(1000, 1000, 2120, new Vector3(1150, 1000, 1900), 2100), Is.False, "at the water's surface");
    }

    /// <summary>A blow's reach (owner 2026-12-04: beside a monster and "out of range"): the game draws a monster on its
    /// ground when the server has it up to 4 m off it, so a little height the screen never showed must not put it out
    /// of reach.</summary>
    [Test]
    public void ReachIsMeasuredOnTheFlat_WithALittleHeightAllowed()
    {
        Assert.That(GroundSnap.InReach(70, 0, 0, 128), Is.True, "beside it, level");
        Assert.That(GroundSnap.InReach(100, 0, 100, 128), Is.True, "2.5 m beside it, the server has it 2.5 m up: struck (141 through the air)");
        Assert.That(GroundSnap.InReach(70, 0, -120, 128), Is.True, "and 3 m under you");
        Assert.That(GroundSnap.InReach(70, 0, 200, 128), Is.False, "5 m over your head: a floor above, a wall's top");
        Assert.That(GroundSnap.InReach(140, 0, 0, 128), Is.False, "too far on the flat");
        Assert.That(GroundSnap.InReach(100, 100, 0, 128), Is.False, "too far on the flat, cornerwise");
        Assert.That(GroundSnap.InReach(10, 0, 300, 350), Is.True, "a long reach still reaches through the air (a keep's piece)");
        Assert.That(GroundSnap.InReach(0, 0, 0, -1), Is.False);
    }
}
