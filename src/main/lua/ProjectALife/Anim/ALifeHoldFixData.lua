ProjectALife = ProjectALife or {}

local Data = {
    sneakFamilies = { handgun = true, twohand = true, heavy = true, onehand = true },
    labFamilies = { handgun = true },
    byClass = { handgun = "handgun", rifle = "firearm", spear = "twohand", melee = "onehand" },
    twoHandMelee = "twohand",
    smg = { "Base.JS5_SMG" },
    fallback = "onehand",
    types = {
        handgun = {
            "Base.Pistol", "Base.Pistol2", "Base.Pistol3", "Base.Revolver", "Base.Revolver_Long",
            "Base.Revolver_Short",
        },
        firearm = {
            "Base.AssaultRifle", "Base.AssaultRifle2", "Base.DoubleBarrelShotgun", "Base.HuntingRifle",
            "Base.JS5_SMG", "Base.L92_Carbine", "Base.L94_Rifle", "Base.MSR7T_Rifle", "Base.PALServiceRifle",
            "Base.Shotgun", "Base.ShotgunSawnoff", "Base.VarmintRifle",
        },
        twohand = {
            "Base.Axe", "Base.Axe_Sawblade", "Base.BaseballBat", "Base.BaseballBat_Nails",
            "Base.BaseballBat_Sawblade", "Base.BaseballBat_Spiked", "Base.Broom", "Base.Broom_BarbedWire",
            "Base.Broom_Twig", "Base.ClosedUmbrellaBlack", "Base.Crowbar", "Base.GardenFork", "Base.GardenHoe",
            "Base.Golfclub", "Base.IronBar", "Base.LeafRake", "Base.Mop", "Base.PickAxe", "Base.Plank",
            "Base.Poolcue", "Base.Rake", "Base.Shovel", "Base.Shovel2", "Base.SpearCrafted",
            "Base.SpearCraftedFireHardened", "Base.SpearCrude", "Base.SpearGlass", "Base.SpearHandFork",
            "Base.SpearHuntingKnife", "Base.SpearKnife", "Base.SpearKnifeSmall", "Base.SpearScrewdriver",
            "Base.SpearSteakKnife", "Base.Spear_Plunger", "Base.TableLeg",
        },
        heavy = {
            "Base.Cudgel_Nails", "Base.Cudgel_Sawblade", "Base.WoodAxe",
        },
        onehand = {
            "Base.BallPeenHammer", "Base.BoneClub", "Base.BreadKnife", "Base.ButterKnife", "Base.ChairLeg",
            "Base.ChairLeg_Nails", "Base.ClubHammer", "Base.CrudeKnife", "Base.FightingKnife", "Base.Fork",
            "Base.GridlePan", "Base.Hammer", "Base.HandAxe", "Base.HandFork", "Base.HandShovel", "Base.HuntingKnife",
            "Base.IceAxe", "Base.KitchenKnife", "Base.KnifeFillet", "Base.KnifeParing", "Base.KnifeShiv",
            "Base.LargeBoneClub_Spiked", "Base.LargeKnife", "Base.LeadPipe", "Base.LongCrudeKnife", "Base.Machete",
            "Base.MacheteForged", "Base.Machete_Crude", "Base.MeatCleaver", "Base.MetalBar", "Base.MetalPipe",
            "Base.MetalPipe_Railspike", "Base.Nightstick", "Base.Pan", "Base.PipeWrench", "Base.RollingPin",
            "Base.Saucepan", "Base.Screwdriver", "Base.ShortBat", "Base.ShortBat_Nails", "Base.SmallKnife",
            "Base.SmithingHammer", "Base.SteakKnife", "Base.SwitchKnife", "Base.TireIron", "Base.Wrench",
        },
    },
}
ProjectALife.HoldFixData = Data

return Data
