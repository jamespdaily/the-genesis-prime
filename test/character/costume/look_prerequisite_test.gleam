//// The condition that asks whether a costume look is unlocked (PrerequisiteType 275), on the
//// character's side and on the unit's. Expected values come from these places.
//// - `0x1404a17e0`: comparison 1 passes when the look of the objectId is unlocked, 2 when it is
////   not, any other fails.
//// - `Prerequisite.prerequisiteTypeId.275.account_items`: Prerequisite 39481 holds comparison 2
////   on Item2 77686, beside a type 246 condition that passes for a player who holds no such item.
//// - No row holds comparison 1 of type 275, so that one is a planted condition.

import character/item/equip_requirement_support
import genesis_prime/character/item/equip_requirement.{type Wearer}
import genesis_prime/character/item/wearer
import genesis_prime/data/table/id.{PrerequisiteId}
import genesis_prime/shared/quest/prerequisite.{Fails, Passes}
import genesis_prime/shared/unit/copy
import genesis_prime/unit/player/copies.{Applied}
import genesis_prime/unit/player/prerequisite_player
import genesis_prime/unit/state as unit_state
import gleam/list
import gleam/set
import root/unit_take_support
import shared/quest/prerequisite_support
import support/fixture_tables
import tools/owned_test

const look = 77_686

/// The wearer of a character whose account holds these looks.
fn character_holding(looks looks: List(Int)) -> Wearer {
  equip_requirement_support.engineer()
  |> wearer.with_unlocks(
    generic_unlocks: set.new(),
    looks: set.from_list(looks),
  )
}

/// The same player as the unit checks it: the checker built from a unit that took an items copy
/// with these looks.
fn unit_holding(looks looks: List(Int)) -> Wearer {
  let entered = unit_take_support.entered()
  let held = entered.copies
  let assert Applied(copies:, ..) =
    copies.take(
      copies: held,
      revision: 1,
      change: copy.ItemsChanged(
        items: held.items,
        answered: 0,
        schematics: held.schematics,
        generic_unlocks: held.generic_unlocks,
        looks: set.from_list(looks),
        collected: held.collected,
        offered: set.new(),
      ),
    )
    as "revision 1 is above the held 0"
  let player = equip_requirement_support.engineer()
  equip_requirement.Wearer(
    ..player,
    checker: prerequisite_player.checker_of(
      entered: unit_state.State(..entered, copies:),
    ),
  )
}

pub fn a_known_look_fails_its_not_yet_condition_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let assert Ok(not_yet) =
    prerequisite.load(
      id: PrerequisiteId(39_481),
      lookups: prerequisite.lookups_of(tables:),
    )
    as "Prerequisite 39481 loads"
  let known = prerequisite_support.dye_single(condition: #(275, 1, look, 0))
  list.each(
    [#("the character", character_holding), #("the unit", unit_holding)],
    fn(side) {
      let #(name, holding) = side
      let check = fn(prerequisite, looks) {
        prerequisite.check(
          prerequisite:,
          subject: equip_requirement.subject_of(wearer: holding(looks)),
        )
      }
      assert check(not_yet, []) == Passes as { name <> ": not unlocked yet" }
      assert check(not_yet, [look]) == Fails as { name <> ": unlocked" }
      assert check(known, []) == Fails as { name <> ": comparison 1, not held" }
      assert check(known, [look]) == Passes
        as { name <> ": comparison 1, held" }
    },
  )
}
