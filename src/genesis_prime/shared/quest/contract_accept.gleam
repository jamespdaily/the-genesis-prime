//// The contracts manager's accept rule, the client's `ContractCanAccept` (`0x14048a2b0`).

import gleam/option.{type Option, Some}

/// What the rule reads of a contract and the character who would accept it.
pub type Inputs {
  Inputs(
    contract_type: Int,
    quality: Int,
    has_room: Bool,
    quest_id: Int,
    good_id: Int,
    group_accepted: Int,
    held: Int,
    first_group_accepted: Option(Int),
    slots: Int,
  )
}

/// Whether the contract may be accepted, as `0x14048a2b0` answers: no contract type or no
/// quality refuses, a group the roll does not offer or has no room in refuses, quality 4
/// takes only a group with nothing accepted, quality 1 (Good) only the day's id, and the
/// contracts of the type held must number less than the slots. When the slots are reached
/// and the type is 1 or 2, the accepted contracts of the type's first group (the Good one)
/// are not counted.
pub fn can_accept(inputs inputs: Inputs) -> Bool {
  case inputs {
    Inputs(contract_type: 0, ..) | Inputs(quality: 0, ..) -> False
    Inputs(has_room: False, ..) -> False
    Inputs(quality: 4, group_accepted:, ..) -> group_accepted == 0
    Inputs(quality: 1, quest_id:, good_id:, ..) if quest_id != good_id -> False
    Inputs(contract_type:, held:, first_group_accepted:, slots:, ..) -> {
      let freed = case first_group_accepted {
        Some(accepted) if slots <= held && contract_type < 3 -> accepted
        _ -> 0
      }
      held - freed < slots
    }
  }
}
