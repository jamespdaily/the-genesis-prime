//// The contracts manager's accept rule over its inputs. The expected values are the
//// client's `ContractCanAccept` (`0x14048a2b0`): no contract type or no quality refuses; a
//// group the roll does not offer (`has_room` false) refuses; quality 4 accepts only a group
//// with nothing accepted; quality 1 (Good) accepts only the day's 0x252 id; the held count
//// of the type must be under the slots, less the accepted count of the type's first group
//// when the slots are reached and the type is 1 or 2 (the server's marked guess is which
//// group is first).

import genesis_prime/shared/quest/contract_accept.{Inputs}
import gleam/option.{None, Some}
import tools/owned_test

fn excellent() -> contract_accept.Inputs {
  Inputs(
    contract_type: 2,
    quality: 2,
    has_room: True,
    quest_id: 9894,
    good_id: 9880,
    group_accepted: 0,
    held: 0,
    first_group_accepted: Some(0),
    slots: 4,
  )
}

pub fn a_contract_with_room_and_a_free_slot_is_accepted_test() -> Nil {
  use <- owned_test.run(5000)
  assert contract_accept.can_accept(excellent())
    as "an Excellent contract the roll offers"
}

pub fn no_type_no_quality_or_no_room_refuses_test() -> Nil {
  use <- owned_test.run(5000)
  assert !contract_accept.can_accept(Inputs(..excellent(), contract_type: 0))
    as "contract type 0 (group 1) refuses"
  assert !contract_accept.can_accept(Inputs(..excellent(), quality: 0))
    as "quality 0 refuses"
  assert !contract_accept.can_accept(Inputs(..excellent(), has_room: False))
    as "a contract outside the offers refuses"
}

pub fn quality_4_is_accepted_only_when_its_group_has_nothing_accepted_test() -> Nil {
  use <- owned_test.run(5000)
  assert contract_accept.can_accept(
    Inputs(..excellent(), quality: 4, group_accepted: 0),
  )
    as "no contract of the group accepted"
  assert !contract_accept.can_accept(
    Inputs(..excellent(), quality: 4, group_accepted: 1),
  )
    as "one accepted refuses"
}

pub fn a_good_contract_is_accepted_only_when_it_is_the_days_id_test() -> Nil {
  use <- owned_test.run(5000)
  let good = Inputs(..excellent(), quality: 1, quest_id: 9880, good_id: 9880)
  assert contract_accept.can_accept(good) as "the day's Good contract"
  assert !contract_accept.can_accept(Inputs(..good, good_id: 9881))
    as "another day's Good contract refuses"
}

pub fn the_held_count_must_be_under_the_slots_test() -> Nil {
  use <- owned_test.run(5000)
  assert contract_accept.can_accept(Inputs(..excellent(), held: 3))
    as "3 held under 4 slots"
  assert !contract_accept.can_accept(Inputs(..excellent(), held: 4))
    as "4 held fill 4 slots"
  assert contract_accept.can_accept(Inputs(..excellent(), held: 4, slots: 5))
    as "the limit is the slots given"
}

pub fn the_first_groups_accepted_count_frees_slots_of_type_1_and_2_test() -> Nil {
  use <- owned_test.run(5000)
  let full = Inputs(..excellent(), held: 4, first_group_accepted: Some(1))
  assert contract_accept.can_accept(full)
    as "a held Good contract takes no slot"
  assert !contract_accept.can_accept(
    Inputs(..full, first_group_accepted: Some(0)),
  )
    as "with none of the first group held the slots stay full"
  assert !contract_accept.can_accept(Inputs(..full, first_group_accepted: None))
    as "a type with no first group frees nothing"
  assert !contract_accept.can_accept(Inputs(..full, contract_type: 3))
    as "a type of 3 or more frees nothing"
}
