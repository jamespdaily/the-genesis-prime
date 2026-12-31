//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of SoldierEventResult that `schema.toml` names, each with the
//// evidence for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type SoldierEventResult {
  /// The value 0, the fact file's `PathMission.SoldierEvent.enums`.
  FailUnknown
  /// The value 1, the fact file's `PathMission.SoldierEvent.enums`.
  FailTimeOut
  /// The value 2, the fact file's `PathMission.SoldierEvent.enums`.
  FailDefenceDeath
  /// The value 3, the fact file's `PathMission.SoldierEvent.enums`.
  FailLostResources
  /// The value 4, the fact file's `PathMission.SoldierEvent.enums`.
  FailNoParticipants
  /// The value 5, the fact file's `PathMission.SoldierEvent.enums`.
  FailLeaveArea
  /// The value 6, the fact file's `PathMission.SoldierEvent.enums`.
  FailDeath
  /// The value 7, the fact file's `PathMission.SoldierEvent.enums`.
  FailParticipation
  /// The value 8, the fact file's `PathMission.SoldierEvent.enums`.
  ScriptCancel
  /// The value 9, the fact file's `PathMission.SoldierEvent.enums`.
  Success
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: SoldierEventResult) -> Int {
  case value {
    FailUnknown -> 0
    FailTimeOut -> 1
    FailDefenceDeath -> 2
    FailLostResources -> 3
    FailNoParticipants -> 4
    FailLeaveArea -> 5
    FailDeath -> 6
    FailParticipation -> 7
    ScriptCancel -> 8
    Success -> 9
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> SoldierEventResult {
  case number {
    0 -> FailUnknown
    1 -> FailTimeOut
    2 -> FailDefenceDeath
    3 -> FailLostResources
    4 -> FailNoParticipants
    5 -> FailLeaveArea
    6 -> FailDeath
    7 -> FailParticipation
    8 -> ScriptCancel
    9 -> Success
    other -> Other(other)
  }
}
