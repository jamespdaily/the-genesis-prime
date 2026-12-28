//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of CastResult that `schema.toml` names, each with the evidence
//// for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type CastResult {
  /// The value 1, the fact file's `Spell.CodeEnumCastResult`.
  UnableToCreateSpell
  /// The value 4, the fact file's `Spell.CodeEnumCastResult`.
  SpellUnknown
  /// The value 5, the fact file's `Spell.CodeEnumCastResult`.
  SpellBad
  /// The value 6, the fact file's `opcode.0x801`.
  SpellCancelled
  /// The value 11, the fact file's `opcode.0x801`.
  SpellInterrupted
  /// The value 13, the fact file's `Spell.CodeEnumCastResult`.
  SpellAlreadyCasting
  /// The value 14, the fact file's `Spell.CodeEnumCastResult`.
  SpellGlobalCooldown
  /// The value 15, the fact file's `Spell.CodeEnumCastResult`.
  SpellCooldown
  /// The value 16, the fact file's `Spell.CodeEnumCastResult`.
  SpellGroupCooldown
  /// The value 17, the fact file's `Spell.CodeEnumCastResult`.
  SpellPreRequisites
  /// The value 22, the fact file's `0x1403998e0`.
  ItemBad
  /// The value 25, the fact file's `0x140398cc0`.
  ItemCharges
  /// The value 26, the fact file's `0x140398cc0`.
  ItemTooHighLevel
  /// The value 28, the fact file's `0x140398cc0`.
  ItemQuestRequirementsNotMet
  /// The value 29, the fact file's `0x140398cc0`.
  ItemObjectiveComplete
  /// The value 30, the fact file's `Spell.CodeEnumCastResult`.
  CasterUnknown
  /// The value 31, the fact file's `Spell.CodeEnumCastResult`.
  CasterMustHaveTarget
  /// The value 32, the fact file's `Spell.CodeEnumCastResult`.
  CasterCannotBePrimaryTarget
  /// The value 33, the fact file's `Spell.CodeEnumCastResult`.
  CasterNotIncontrolOfSelf
  /// The value 34, the fact file's `Spell.CodeEnumCastResult`.
  CasterMovement
  /// The value 51, the fact file's `Spell4CastResult.vital_cost`.
  CasterVitalCostResource1
  /// The value 53, the fact file's `Spell4CastResult.vital_cost`.
  CasterVitalCostResource3
  /// The value 55, the fact file's `Spell4CastResult.vital_cost`.
  CasterVitalCostResource5
  /// The value 57, the fact file's `Spell.CodeEnumCastResult`.
  CasterCannotBeDead
  /// The value 59, the fact file's `Spell4Conditions.moving`.
  CasterCannotBeInCombat
  /// The value 60, the fact file's `Spell4Conditions.moving`.
  CasterMustBeInCombat
  /// The value 63, the fact file's `Spell4Conditions.moving`.
  CasterCannotBeMoving
  /// The value 64, the fact file's `Spell4Conditions.moving`.
  CasterMustBeMoving
  /// The value 67, the fact file's `Spell4Conditions.moving`.
  CasterCannotBePiloting
  /// The value 68, the fact file's `Spell4Conditions.moving`.
  CasterMustBePiloting
  /// The value 69, the fact file's `Spell4Conditions.moving`.
  CasterCannotBeEmbarked
  /// The value 70, the fact file's `Spell4Conditions.moving`.
  CasterMustBeEmbarked
  /// The value 89, the fact file's `0x1403b44b0`.
  TargetGroup
  /// The value 90, the fact file's `Spell.CodeEnumCastResult`.
  TargetUnknown
  /// The value 91, the fact file's `Spell.CodeEnumCastResult`.
  NoTarget
  /// The value 99, the fact file's `Spell.CodeEnumCastResult`.
  TargetFaction
  /// The value 100, the fact file's `Spell.CodeEnumCastResult`.
  TargetIsNotUseable
  /// The value 101, the fact file's `Spell.CodeEnumCastResult`.
  TargetOrientation
  /// The value 102, the fact file's `Spell.CodeEnumCastResult`.
  TargetCannotBePlayer
  /// The value 104, the fact file's `Spell.CodeEnumCastResult`.
  TargetRangeMin
  /// The value 105, the fact file's `Spell.CodeEnumCastResult`.
  TargetRangeMax
  /// The value 106, the fact file's `Spell.CodeEnumCastResult`.
  TargetCannotBeDead
  /// The value 107, the fact file's `Spell.CodeEnumCastResult`.
  TargetMustBeDead
  /// The value 108, the fact file's `Spell.CodeEnumCastResult`.
  TargetCannotBeInCombat
  /// The value 109, the fact file's `opcode.0x9d.target_checks`.
  TargetMustBeInCombat
  /// The value 146, the fact file's `Spell.CodeEnumCastResult.146`.
  ClientSideInteractionFail
  /// The value 147, the fact file's `Spell.CodeEnumCastResult.stacking`.
  StackingRefreshExistingSpell
  /// The value 148, the fact file's `Spell.CodeEnumCastResult.stacking`.
  StackingTargetHasMorePowerfulSpells
  /// The value 149, the fact file's `Spell.CodeEnumCastResult.stacking`.
  StackingCasterHasMorePowerfulSpells
  /// The value 151, the fact file's `0x1405648a0`.
  PrereqCasterCast
  /// The value 166, the fact file's `Spell.CodeEnumCastResult`.
  CasterNeedsLos
  /// The value 169, the fact file's `Spell.CodeEnumCastResult`.
  WeaponSlot
  /// The value 180, the fact file's `Spell.CodeEnumCastResult`.
  SchematicAlreadyKnown
  /// The value 181, the fact file's `0x140466b90`.
  TradeskillTier
  /// The value 182, the fact file's `Spell.CodeEnumCastResult`.
  SpellNoCharges
  /// The value 183, the fact file's `Spell.CodeEnumCastResult`.
  TargetRangeVertical
  /// The value 255, the fact file's `opcode.0x9d.target_checks`.
  TargetMustBeCastersPet
  /// The value 256, the fact file's `opcode.0x9d.target_checks`.
  TargetMustBeCastersMaster
  /// The value 281, the fact file's `0x1405648a0`.
  PrereqTargetCast
  /// The value 282, the fact file's `0x1405648a0`.
  PrereqCasterPersistence
  /// The value 283, the fact file's `0x1405648a0`.
  PrereqTargetPersistence
  /// The value 285, the fact file's `Spell.CodeEnumCastResult`.
  IllegalSpellCast
  /// The value 286, the fact file's `opcode.0x9d.target_checks`.
  TargetNotInSameGroup
  /// The value 302, the fact file's `0x1403b2c40`.
  CasterCannotBeAbilityRestriction
  /// The value 303, the fact file's `0x1403b2c40`.
  TargetCannotBeAbilityRestriction
  /// The value 306, the fact file's `Spell.CodeEnumCastResult.306_308`.
  TargetHostileInvulnerability
  /// The value 307, the fact file's `Spell.CodeEnumCastResult.306_308`.
  TargetInvulnerableToOther
  /// The value 308, the fact file's `Spell.CodeEnumCastResult.306_308`.
  TargetBeneficialInvulnerability
  /// The value 317, the fact file's `Spell.CodeEnumCastResult`.
  Queued
  /// The value 320, the fact file's `0x1403b1f40`.
  ItemAlreadyUnlocked
  /// The value 322, the fact file's `opcode.0x9d.target_checks`.
  TargetMustBePvpFlagged
  /// The value 323, the fact file's `opcode.0x9d.target_checks`.
  CasterMustBePvpFlagged
  /// The value 330, the fact file's `Spell.CodeEnumCastResult.330`.
  RapidTransportInvalid
  /// The value 331, the fact file's `0x1403b1f40.rapid_transport`.
  ServiceTokensInsufficientFunds
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: CastResult) -> Int {
  case value {
    UnableToCreateSpell -> 1
    SpellUnknown -> 4
    SpellBad -> 5
    SpellCancelled -> 6
    SpellInterrupted -> 11
    SpellAlreadyCasting -> 13
    SpellGlobalCooldown -> 14
    SpellCooldown -> 15
    SpellGroupCooldown -> 16
    SpellPreRequisites -> 17
    ItemBad -> 22
    ItemCharges -> 25
    ItemTooHighLevel -> 26
    ItemQuestRequirementsNotMet -> 28
    ItemObjectiveComplete -> 29
    CasterUnknown -> 30
    CasterMustHaveTarget -> 31
    CasterCannotBePrimaryTarget -> 32
    CasterNotIncontrolOfSelf -> 33
    CasterMovement -> 34
    CasterVitalCostResource1 -> 51
    CasterVitalCostResource3 -> 53
    CasterVitalCostResource5 -> 55
    CasterCannotBeDead -> 57
    CasterCannotBeInCombat -> 59
    CasterMustBeInCombat -> 60
    CasterCannotBeMoving -> 63
    CasterMustBeMoving -> 64
    CasterCannotBePiloting -> 67
    CasterMustBePiloting -> 68
    CasterCannotBeEmbarked -> 69
    CasterMustBeEmbarked -> 70
    TargetGroup -> 89
    TargetUnknown -> 90
    NoTarget -> 91
    TargetFaction -> 99
    TargetIsNotUseable -> 100
    TargetOrientation -> 101
    TargetCannotBePlayer -> 102
    TargetRangeMin -> 104
    TargetRangeMax -> 105
    TargetCannotBeDead -> 106
    TargetMustBeDead -> 107
    TargetCannotBeInCombat -> 108
    TargetMustBeInCombat -> 109
    ClientSideInteractionFail -> 146
    StackingRefreshExistingSpell -> 147
    StackingTargetHasMorePowerfulSpells -> 148
    StackingCasterHasMorePowerfulSpells -> 149
    PrereqCasterCast -> 151
    CasterNeedsLos -> 166
    WeaponSlot -> 169
    SchematicAlreadyKnown -> 180
    TradeskillTier -> 181
    SpellNoCharges -> 182
    TargetRangeVertical -> 183
    TargetMustBeCastersPet -> 255
    TargetMustBeCastersMaster -> 256
    PrereqTargetCast -> 281
    PrereqCasterPersistence -> 282
    PrereqTargetPersistence -> 283
    IllegalSpellCast -> 285
    TargetNotInSameGroup -> 286
    CasterCannotBeAbilityRestriction -> 302
    TargetCannotBeAbilityRestriction -> 303
    TargetHostileInvulnerability -> 306
    TargetInvulnerableToOther -> 307
    TargetBeneficialInvulnerability -> 308
    Queued -> 317
    ItemAlreadyUnlocked -> 320
    TargetMustBePvpFlagged -> 322
    CasterMustBePvpFlagged -> 323
    RapidTransportInvalid -> 330
    ServiceTokensInsufficientFunds -> 331
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> CastResult {
  case number {
    1 -> UnableToCreateSpell
    4 -> SpellUnknown
    5 -> SpellBad
    6 -> SpellCancelled
    11 -> SpellInterrupted
    13 -> SpellAlreadyCasting
    14 -> SpellGlobalCooldown
    15 -> SpellCooldown
    16 -> SpellGroupCooldown
    17 -> SpellPreRequisites
    22 -> ItemBad
    25 -> ItemCharges
    26 -> ItemTooHighLevel
    28 -> ItemQuestRequirementsNotMet
    29 -> ItemObjectiveComplete
    30 -> CasterUnknown
    31 -> CasterMustHaveTarget
    32 -> CasterCannotBePrimaryTarget
    33 -> CasterNotIncontrolOfSelf
    34 -> CasterMovement
    51 -> CasterVitalCostResource1
    53 -> CasterVitalCostResource3
    55 -> CasterVitalCostResource5
    57 -> CasterCannotBeDead
    59 -> CasterCannotBeInCombat
    60 -> CasterMustBeInCombat
    63 -> CasterCannotBeMoving
    64 -> CasterMustBeMoving
    67 -> CasterCannotBePiloting
    68 -> CasterMustBePiloting
    69 -> CasterCannotBeEmbarked
    70 -> CasterMustBeEmbarked
    89 -> TargetGroup
    90 -> TargetUnknown
    91 -> NoTarget
    99 -> TargetFaction
    100 -> TargetIsNotUseable
    101 -> TargetOrientation
    102 -> TargetCannotBePlayer
    104 -> TargetRangeMin
    105 -> TargetRangeMax
    106 -> TargetCannotBeDead
    107 -> TargetMustBeDead
    108 -> TargetCannotBeInCombat
    109 -> TargetMustBeInCombat
    146 -> ClientSideInteractionFail
    147 -> StackingRefreshExistingSpell
    148 -> StackingTargetHasMorePowerfulSpells
    149 -> StackingCasterHasMorePowerfulSpells
    151 -> PrereqCasterCast
    166 -> CasterNeedsLos
    169 -> WeaponSlot
    180 -> SchematicAlreadyKnown
    181 -> TradeskillTier
    182 -> SpellNoCharges
    183 -> TargetRangeVertical
    255 -> TargetMustBeCastersPet
    256 -> TargetMustBeCastersMaster
    281 -> PrereqTargetCast
    282 -> PrereqCasterPersistence
    283 -> PrereqTargetPersistence
    285 -> IllegalSpellCast
    286 -> TargetNotInSameGroup
    302 -> CasterCannotBeAbilityRestriction
    303 -> TargetCannotBeAbilityRestriction
    306 -> TargetHostileInvulnerability
    307 -> TargetInvulnerableToOther
    308 -> TargetBeneficialInvulnerability
    317 -> Queued
    320 -> ItemAlreadyUnlocked
    322 -> TargetMustBePvpFlagged
    323 -> CasterMustBePvpFlagged
    330 -> RapidTransportInvalid
    331 -> ServiceTokensInsufficientFunds
    other -> Other(other)
  }
}
