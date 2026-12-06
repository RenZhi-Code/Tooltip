local addonName, ET = ...

-- Per-spec stat weights used for the item Upgrade / Downgrade % line.
--
-- Source: Ask Mr. Robot scales as distributed with the Pawn addon
--   (AskMrRobot.lua, PawnMrRobotLastUpdatedVersion = 2.1306 - includes Midnight's Devourer DH)
--   https://github.com/VgerMods/Pawn
-- Weapon Min/Max damage weights are not included (GetItemStats doesn't expose them).
--
-- Keyed [classID][specIndex] exactly like GetSpecialization() / UnitClass() return them.
-- To update: replace the numbers below; keys are Pawn stat names.

ET.StatWeights = {
    source  = "Ask Mr. Robot (via Pawn 2.13.6)",
    weights = {
    [1] = { -- Warrior
        [1] = { Strength=10.17, CritRating=8.78, HasteRating=9.76, MasteryRating=5.51, Versatility=7.17, Leech=0.01, Avoidance=0.02, MovementSpeed=0.03 }, -- Arms
        [2] = { Strength=7.73, CritRating=6.89, HasteRating=7.04, MasteryRating=5.09, Versatility=6.15, Leech=0.01, Avoidance=0.02, MovementSpeed=0.03 }, -- Fury
        [3] = { Strength=7.69, Stamina=3.75, CritRating=8.05, HasteRating=11.19, MasteryRating=7.46, Versatility=9.22, Leech=2.18, Avoidance=0.97, MovementSpeed=0.01, Armor=5.06 }, -- Protection
    },
    [2] = { -- Paladin
        [1] = { Intellect=10.80, CritRating=10.43, HasteRating=9.28, MasteryRating=8.40, Versatility=5.22, Leech=0.03, Avoidance=0.02, MovementSpeed=0.01 }, -- Holy
        [2] = { Strength=7.96, Stamina=3.06, CritRating=5.28, HasteRating=7.92, MasteryRating=7.40, Versatility=6.42, Leech=3.15, Avoidance=2.13, MovementSpeed=0.01, Armor=2.95 }, -- Protection
        [3] = { Strength=11.38, CritRating=8.14, HasteRating=9.13, MasteryRating=5.99, Versatility=8.30, Leech=0.01, Avoidance=0.02, MovementSpeed=0.03 }, -- Retribution
    },
    [3] = { -- Hunter
        [1] = { Agility=11.32, CritRating=8.62, HasteRating=7.26, MasteryRating=6.84, Versatility=6.45, Leech=0.01, Avoidance=0.03, MovementSpeed=0.02 }, -- Beast Mastery
        [2] = { Agility=9.52, CritRating=7.14, HasteRating=6.53, MasteryRating=5.94, Versatility=7.26, Leech=0.01, Avoidance=0.03, MovementSpeed=0.02 }, -- Marksmanship
        [3] = { Agility=13.75, CritRating=11.13, HasteRating=10.29, MasteryRating=5.56, Versatility=9.65, Leech=0.01, Avoidance=0.02, MovementSpeed=0.03 }, -- Survival
    },
    [4] = { -- Rogue
        [1] = { Agility=7.43, CritRating=6.17, HasteRating=6.97, MasteryRating=3.59, Versatility=5.89, Leech=0.01, Avoidance=0.02, MovementSpeed=0.03 }, -- Assassination
        [2] = { Agility=12.00, CritRating=9.97, HasteRating=12.74, MasteryRating=6.37, Versatility=10.08, Leech=0.01, Avoidance=0.02, MovementSpeed=0.03 }, -- Outlaw
        [3] = { Agility=9.24, CritRating=5.97, HasteRating=5.48, MasteryRating=5.16, Versatility=7.28, Leech=0.01, Avoidance=0.02, MovementSpeed=0.03 }, -- Subtlety
    },
    [5] = { -- Priest
        [1] = { Intellect=12.31, CritRating=10.05, HasteRating=10.92, MasteryRating=5.46, Versatility=9.20, Leech=1.00, Avoidance=0.02, MovementSpeed=0.01 }, -- Discipline
        [2] = { Intellect=4.24, CritRating=4.73, HasteRating=2.56, MasteryRating=5.13, Versatility=4.34, Leech=0.03, Avoidance=0.02, MovementSpeed=0.01 }, -- Holy
        [3] = { Intellect=11.82, CritRating=9.74, HasteRating=9.78, MasteryRating=8.77, Versatility=8.36, Leech=0.01, Avoidance=0.03, MovementSpeed=0.02 }, -- Shadow
    },
    [6] = { -- Death Knight
        [1] = { Strength=8.37, Stamina=2.42, CritRating=6.34, HasteRating=8.80, MasteryRating=6.59, Versatility=5.87, Leech=1.24, Avoidance=0.02, MovementSpeed=0.01, Armor=3.36 }, -- Blood
        [2] = { Strength=15.42, CritRating=15.54, HasteRating=8.99, MasteryRating=11.26, Versatility=8.78, Leech=0.01, Avoidance=0.02, MovementSpeed=0.03 }, -- Frost
        [3] = { Strength=9.88, CritRating=7.38, HasteRating=9.03, MasteryRating=9.59, Versatility=5.07, Leech=0.01, Avoidance=0.02, MovementSpeed=0.03 }, -- Unholy
    },
    [7] = { -- Shaman
        [1] = { Intellect=11.42, CritRating=11.37, HasteRating=7.74, MasteryRating=5.82, Versatility=8.40, Leech=0.01, Avoidance=0.03, MovementSpeed=0.02 }, -- Elemental
        [2] = { Agility=14.14, CritRating=10.24, HasteRating=11.67, MasteryRating=10.19, Versatility=9.31, Leech=0.01, Avoidance=0.02, MovementSpeed=0.03 }, -- Enhancement
        [3] = { Intellect=22.52, CritRating=15.90, HasteRating=10.05, MasteryRating=10.54, Versatility=14.58, Leech=0.03, Avoidance=0.02, MovementSpeed=0.01 }, -- Restoration
    },
    [8] = { -- Mage
        [1] = { Intellect=11.43, CritRating=7.91, HasteRating=5.98, MasteryRating=8.76, Versatility=8.06, Leech=0.01, Avoidance=0.03, MovementSpeed=0.02 }, -- Arcane
        [2] = { Intellect=7.99, CritRating=3.56, HasteRating=6.18, MasteryRating=4.55, Versatility=6.11, Leech=0.01, Avoidance=0.03, MovementSpeed=0.02 }, -- Fire
        [3] = { Intellect=12.14, CritRating=5.70, HasteRating=7.19, MasteryRating=7.58, Versatility=8.42, Leech=0.01, Avoidance=0.03, MovementSpeed=0.02 }, -- Frost
    },
    [9] = { -- Warlock
        [1] = { Intellect=12.15, CritRating=8.26, HasteRating=9.51, MasteryRating=7.95, Versatility=7.89, Leech=0.01, Avoidance=0.03, MovementSpeed=0.02 }, -- Affliction
        [2] = { Intellect=12.08, CritRating=8.55, HasteRating=7.36, MasteryRating=6.89, Versatility=8.12, Leech=0.01, Avoidance=0.03, MovementSpeed=0.02 }, -- Demonology
        [3] = { Intellect=14.60, CritRating=10.19, HasteRating=10.18, MasteryRating=9.11, Versatility=9.24, Leech=0.01, Avoidance=0.03, MovementSpeed=0.02 }, -- Destruction
    },
    [10] = { -- Monk
        [1] = { Agility=5.29, Stamina=1.98, CritRating=5.25, HasteRating=4.09, MasteryRating=4.29, Versatility=6.13, Leech=0.45, Avoidance=3.45, MovementSpeed=0.01, Armor=1.55 }, -- Brewmaster
        [2] = { Intellect=42.61, CritRating=38.24, HasteRating=58.60, MasteryRating=29.30, Versatility=38.00, Leech=0.03, Avoidance=0.02, MovementSpeed=0.01 }, -- Mistweaver
        [3] = { Agility=10.70, Stamina=0.04, CritRating=8.57, HasteRating=5.64, MasteryRating=5.80, Versatility=8.35, Leech=0.01, Avoidance=0.02, MovementSpeed=0.03 }, -- Windwalker
    },
    [11] = { -- Druid
        [1] = { Intellect=10.66, CritRating=10.26, HasteRating=9.50, MasteryRating=9.81, Versatility=7.85, Leech=0.01, Avoidance=0.03, MovementSpeed=0.02 }, -- Balance
        [2] = { Agility=9.08, CritRating=9.06, HasteRating=7.92, MasteryRating=5.98, Versatility=7.57, Leech=0.01, Avoidance=0.02, MovementSpeed=0.03 }, -- Feral
        [3] = { Agility=7.26, Stamina=3.24, CritRating=6.98, HasteRating=10.47, MasteryRating=7.55, Versatility=9.53, Leech=1.53, Avoidance=0.02, MovementSpeed=0.01, Armor=10.51 }, -- Guardian
        [4] = { Intellect=17.41, CritRating=11.81, HasteRating=21.74, MasteryRating=12.92, Versatility=10.90, Leech=0.03, Avoidance=0.02, MovementSpeed=0.01 }, -- Restoration
    },
    [12] = { -- Demon Hunter
        [1] = { Agility=10.38, CritRating=11.69, HasteRating=9.10, MasteryRating=7.16, Versatility=8.47, Leech=0.01, Avoidance=0.02, MovementSpeed=0.03 }, -- Havoc
        [2] = { Agility=16.69, Stamina=5.22, CritRating=15.36, HasteRating=15.47, MasteryRating=10.31, Versatility=14.51, Leech=3.71, Avoidance=0.02, MovementSpeed=0.01, Armor=20.96 }, -- Vengeance
        [3] = { Intellect=29.27, CritRating=21.09, HasteRating=29.16, MasteryRating=26.37, Versatility=16.64, Leech=0.01, Avoidance=0.03, MovementSpeed=0.02 }, -- Devourer
    },
    [13] = { -- Evoker
        [1] = { Intellect=14.08, CritRating=13.39, HasteRating=9.48, MasteryRating=7.83, Versatility=9.71, Leech=0.01, Avoidance=0.03, MovementSpeed=0.02 }, -- Devastation
        [2] = { Intellect=28.89, CritRating=20.47, HasteRating=14.96, MasteryRating=21.91, Versatility=18.02, Leech=0.03, Avoidance=0.02, MovementSpeed=0.01 }, -- Preservation
        [3] = { Intellect=5.54, CritRating=8.31, HasteRating=7.67, MasteryRating=11.85, Versatility=5.92, Leech=0.01, Avoidance=0.03, MovementSpeed=0.02 }, -- Augmentation
    },
    },
}
