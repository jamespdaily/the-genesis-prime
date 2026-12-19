//// The contracts manager's accept rule, the client's `ContractCanAccept` (`0x14048a2b0`).

import gleam/option.{type Option}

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

/// Whether the contract may be accepted.
pub fn can_accept(inputs _inputs: Inputs) -> Bool {
  False
}
