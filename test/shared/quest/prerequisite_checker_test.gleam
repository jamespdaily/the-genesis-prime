//// Prerequisite types 13, 14, 246 and 143 (`genesis_prime/shared/quest/prerequisite`): what the
//// checker's own game object holds. Expected values come from these places:
//// - `Prerequisite.prerequisiteTypeId.13`, `.14` and `.246` and `HoldsItemInLocations`
////   (0x1403ac590): bit n of the mask the type passes (1, 0x303 and 0x707) is inventory
////   location n; the locations the client's store holds are 0, 1, 2, 5, 8, 9 and 10, so
////   type 13 reads location 0, type 14 reads 0, 1, 8 and 9 and type 246 reads 0, 1, 2, 8, 9
////   and 10, and no mask sets bit 5. The item matches by its Item2 id, the value;
////   comparison 1 holds, 2 does not hold, any other fails. 84957 is the Item2 of the
////   condition of prerequisite 56311, End Table Penny Arcade's visibility.
//// - `Prerequisite.prerequisiteTypeId.143` (0x14049ef70): the world difficulty against the
////   value: comparison 1 equal, 2 different, any other fails; the rows hold (1, 0) Normal
////   and (1, 1) Veteran.
//// - `Prerequisite.prerequisiteTypeId.27`, `.30`, `.76`, `.142`, `.167` and `.295`: decided
////   without state (the stub slot 0x140001ba0 fails the five; 295 answers comparison 2).
//// - `Prerequisite.prerequisiteTypeId.221` (0x1404a2100 case 0xdd, vtable +0x190, the scan of the active set): false
////   unless the first unit is the player; else the twelve slots (0 to 11) of the player's active
////   action set are scanned for the Spell4Base in the objectId (the slot word at +0x118):
////   comparison 1 holds, 2 does not hold, any other fails. The rows: Prerequisite 23039, 23041
////   and 23040 gate the Stalker's three Proxies of the primary attack on 23148 Shred, 23500
////   Whiplash and 23505.
//// - The client's Prerequisite table, whose every condition of the types the last test
////   lists is decided for a caster, and so is every type 44 condition (`0x14049ee40`) over a
////   TargetGroup that tests a unit's Creature2 id alone.

import character/ability/limited_action_set_support
import genesis_prime/character/ability/limited_action_set
import genesis_prime/data/kind/target_group_kind
import genesis_prime/data/table/id
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/data/table/target_group as target_group_table
import genesis_prime/data/world/target_group
import genesis_prime/shared/quest/prerequisite.{
  Fails, NotRead, OtherPlayer, Passes, UnknownUnit,
}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import shared/quest/prerequisite_support
import support/client_tables
import support/fixture_tables
import tools/owned_test
import unitest

pub fn an_item_condition_reads_the_locations_of_its_mask_test() -> Nil {
  use <- owned_test.run(5000)
  // Each type with the locations its mask names.
  let types = [#(13, [0]), #(14, [0, 1, 8, 9]), #(246, [0, 1, 2, 8, 9, 10])]
  list.each(types, fn(type_) {
    let #(type_id, locations) = type_
    list.each([0, 1, 2, 5, 8, 9, 10], fn(location) {
      let holds = list.contains(locations, location)
      let subject =
        prerequisite_support.holding(held: [], second_unit: None)
        |> prerequisite_support.checked_by(
          items: [#(84_957, location)],
          book: [],
          world_difficulty: 0,
        )
      let described =
        "type "
        <> int.to_string(type_id)
        <> " with the item at location "
        <> int.to_string(location)
      assert prerequisite_support.verdict(
          condition: #(type_id, 1, 0, 84_957),
          subject:,
        )
        == case holds {
          True -> Passes
          False -> Fails
        }
        as { described <> ", comparison 1" }
      assert prerequisite_support.verdict(
          condition: #(type_id, 2, 0, 84_957),
          subject:,
        )
        == case holds {
          True -> Fails
          False -> Passes
        }
        as { described <> ", comparison 2" }
      assert prerequisite_support.verdict(
          condition: #(type_id, 3, 0, 84_957),
          subject:,
        )
        == Fails
        as { described <> ", comparison 3" }
    })
    assert prerequisite_support.verdict(
        condition: #(type_id, 1, 0, 3),
        subject: prerequisite_support.holding(held: [], second_unit: None)
          |> prerequisite_support.checked_by(
            items: [#(84_957, 0)],
            book: [],
            world_difficulty: 0,
          ),
      )
      == Fails
      as "another Item2 than the one at location 0 is not held"
  })
}

pub fn a_world_difficulty_condition_compares_the_checkers_difficulty_test() -> Nil {
  use <- owned_test.run(5000)
  let on = fn(difficulty) {
    prerequisite_support.holding(held: [], second_unit: None)
    |> prerequisite_support.checked_by(
      items: [],
      book: [],
      world_difficulty: difficulty,
    )
  }
  // Each case: comparison, value, and whether it passes on difficulty 0.
  let cases = [
    #(1, 0, Passes),
    #(1, 1, Fails),
    #(2, 1, Passes),
    #(2, 0, Fails),
    #(3, 0, Fails),
  ]
  list.each(cases, fn(case_) {
    let #(comparison, value, expected) = case_
    assert prerequisite_support.verdict(
        condition: #(143, comparison, 0, value),
        subject: on(0),
      )
      == expected
      as {
        "type 143, comparison "
        <> int.to_string(comparison)
        <> ", value "
        <> int.to_string(value)
        <> " on difficulty 0"
      }
  })
  assert prerequisite_support.verdict(
      condition: #(143, 1, 0, 1),
      subject: on(1),
    )
    == Passes
    as "a checker in a Veteran world meets difficulty 1"
}

pub fn every_condition_of_the_nine_types_is_decided_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let types = [
    13,
    14,
    27,
    30,
    38,
    47,
    76,
    118,
    130,
    142,
    143,
    167,
    193,
    203,
    214,
    246,
    290,
    295,
  ]
  let every_condition =
    prerequisite_table.all(tables)
    |> list.flat_map(fn(row) {
      [
        #(
          row.prerequisite_type_id0,
          row.prerequisite_comparison_id0,
          row.object_id0,
          row.value0,
        ),
        #(
          row.prerequisite_type_id1,
          row.prerequisite_comparison_id1,
          row.object_id1,
          row.value1,
        ),
        #(
          row.prerequisite_type_id2,
          row.prerequisite_comparison_id2,
          row.object_id2,
          row.value2,
        ),
      ]
    })
  let conditions =
    list.filter(every_condition, fn(condition) {
      list.contains(types, condition.0)
    })
  list.each(types, fn(type_id) {
    assert list.any(conditions, fn(condition) { condition.0 == type_id })
      as {
        "the client's Prerequisite table holds a condition of type "
        <> int.to_string(type_id)
      }
    assert prerequisite.is_read(type_id:)
      as { "the server reads type " <> int.to_string(type_id) }
  })
  let caster =
    prerequisite_support.holding(held: [], second_unit: Some(7))
    |> prerequisite_support.checked_by(items: [], book: [], world_difficulty: 0)
  list.each(conditions, fn(condition) {
    assert case prerequisite_support.verdict(condition:, subject: caster) {
      Passes | Fails -> True
      NotRead(..) -> False
    }
      as {
        "a caster decides the condition ("
        <> int.to_string(condition.0)
        <> ", "
        <> int.to_string(condition.1)
        <> ", "
        <> int.to_string(condition.2)
        <> ", "
        <> int.to_string(condition.3)
        <> ") of the client's table"
      }
  })
  // Type 44 holds a TargetGroup the check walks, so a condition is decided for a caster only
  // when the groups it reaches test the unit's Creature2 id alone: a faction group needs the
  // unit's faction and a creature-set or UnitRace group a value the server does not hold.
  let groups = target_group_table.all(tables)
  let creature_only =
    list.filter(every_condition, fn(condition) {
      condition.0 == 44
      && list.all(
        target_group.kinds_read(tree: target_group.load(
          group: condition.3,
          rows: target_group.rows_of(tables:),
        )),
        fn(kind) {
          kind == target_group_kind.ByCreature
          || kind == target_group_kind.NotCreature
        },
      )
    })
  assert creature_only != []
    as "the client's table holds a type 44 condition over creature groups"
  list.each(creature_only, fn(condition) {
    let assert Ok(loaded) =
      prerequisite_support.load_with_groups(
        id: 1,
        rows: [
          prerequisite_support.row(id: 1, flags: 0, conditions: [condition]),
        ],
        groups:,
      )
      as "a condition of the table loads over the table's groups"
    assert case prerequisite.check(prerequisite: loaded, subject: caster) {
      Passes | Fails -> True
      NotRead(..) -> False
    }
      as {
        "a caster decides the type 44 condition over group "
        <> int.to_string(condition.3)
        <> " of the client's table"
      }
  })
}

pub fn type_221_reads_the_first_twelve_slots_of_the_active_bar_test() -> Nil {
  use <- owned_test.run(60_000)
  let held = 18_309
  let on = fn(bar) {
    prerequisite_support.holding(held: [], second_unit: None)
    |> prerequisite_support.barred(bar:)
  }
  let verdict = fn(comparison, subject) {
    prerequisite_support.verdict(
      condition: #(221, comparison, held, 0),
      subject:,
    )
  }
  let slot_5 = [0, 0, 0, 0, 0, held, 0, 0, 0, 0, 0, 0]
  assert verdict(1, on(slot_5)) == Passes
    as "comparison 1 passes when a slot of the bar holds the Spell4Base"
  assert verdict(2, on(slot_5)) == Fails
    as "comparison 2 fails when a slot holds it"
  assert verdict(1, on([27_638, 20_684, 20_325])) == Fails
    as "comparison 1 fails when no slot holds it"
  assert verdict(2, on([27_638, 20_684, 20_325])) == Passes
    as "comparison 2 passes when no slot holds it"
  list.each([0, 3, 4], fn(comparison) {
    assert verdict(comparison, on(slot_5)) == Fails
      as "any comparison but 1 and 2 fails when a slot holds the Spell4Base"
    assert verdict(comparison, on([])) == Fails
      as "any comparison but 1 and 2 fails when no slot holds it"
  })
  let first = [27_638, 20_684, 20_325, 0, 0, 0, 0, 0, 0, 0, 0]
  assert verdict(1, on(list.append(first, [held]))) == Passes
    as "slot 11, the twelfth, is read"
  assert verdict(1, on(list.append(first, [0, held]))) == Fails
    as "slot 12, the thirteenth, is not read: the loop ends at 12"
  assert verdict(2, on(list.append(first, [0, held]))) == Passes
    as "so a base in slot 12 is not held"
  // Another set: the saved sets hold the base in set 1, and the copy the unit reads holds the
  // active set's bar alone.
  let elsewhere = 30_828
  let tables = fixture_tables.shared()
  let class_id = 1
  let judged =
    limited_action_set_support.judged_with_rows(
      tables:,
      class_id:,
      level: 50,
      rows: limited_action_set_support.with_rows(
        slots: limited_action_set_support.rows_of(set: 1, ids: [
          elsewhere,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
        ]),
        tiers: [],
        amps: [],
      ),
    )
  assert list.any(limited_action_set.rows(saved: judged.saved).slots, fn(row) {
    row.action_set == 1 && row.spell4_base_id == Some(elsewhere)
  })
    as "the player saved the Spell4Base in set 1, so the check has a set that holds it to leave unread"
  let active =
    limited_action_set.held_bars(
      saved: judged.saved,
      class_bar: limited_action_set_support.class_abilities_of(
        tables:,
        class_id:,
      ),
    ).bar
  assert !list.contains(active, Some(id.Spell4BaseId(elsewhere)))
    as "the active set's bar does not hold what set 1 holds"
  assert prerequisite_support.verdict(
      condition: #(221, 1, elsewhere, 0),
      subject: prerequisite_support.barred_by_slots(
        subject: prerequisite_support.holding(held: [], second_unit: None),
        slots: active,
      ),
    )
    == Fails
    as "a base in another set is not held"
  list.each([OtherPlayer, UnknownUnit], fn(unit) {
    list.each([1, 2], fn(comparison) {
      list.each([slot_5, []], fn(bar) {
        let subject = prerequisite_support.of_unit(subject: on(bar), unit:)
        assert verdict(comparison, subject)
          == case unit {
            UnknownUnit -> NotRead(prerequisite_type: 221)
            _ -> Fails
          }
          as "a unit that is not the player is false for both comparisons, whatever the bar holds; a unit the check cannot name is not read"
      })
    })
  })
  list.each([1, 2], fn(comparison) {
    list.each([slot_5, []], fn(bar) {
      assert verdict(
          comparison,
          prerequisite_support.of_unit(
            subject: on(bar),
            unit: prerequisite.NonPlayer(creature2_id: 15_727),
          ),
        )
        == Fails
        as "a creature is false for both comparisons, whatever the bar holds"
    })
  })
  assert verdict(
      1,
      prerequisite_support.checked_by(
        prerequisite_support.holding(held: [], second_unit: None),
        items: [],
        book: [held],
        world_difficulty: 0,
      ),
    )
    == NotRead(prerequisite_type: 221)
    as "a check whose checker holds no copy of the bar does not read type 221, as 214 does not without a book"
}

pub fn a_branch_chain_starts_the_right_children_for_each_bar_test() -> Nil {
  use <- owned_test.run(60_000)
  // The Stalker's three Proxies of the primary attack are gated by Prerequisite 23039 (Shred
  // 23148 held), 23041 (23148 not held and Whiplash 23500 held) and 23040 (23148 not held and
  // 23505 not held), as the committed rows give them.
  let shred = prerequisite_support.fixture_row(row: 23_039)
  let whiplash = prerequisite_support.fixture_row(row: 23_041)
  let default = prerequisite_support.fixture_row(row: 23_040)
  let passing = fn(bar) {
    let subject =
      prerequisite_support.holding(held: [], second_unit: None)
      |> prerequisite_support.barred(bar:)
    list.filter_map(
      [#("shred", shred), #("whiplash", whiplash), #("default", default)],
      fn(gate) {
        case prerequisite.check(prerequisite: gate.1, subject:) {
          Passes -> Ok(gate.0)
          Fails | NotRead(..) -> Error(Nil)
        }
      },
    )
  }
  assert passing([23_148, 0, 0]) == ["shred"]
    as "Shred on the bar: the Shred branch only"
  assert passing([0, 23_500]) == ["whiplash", "default"]
    as "Whiplash alone on the bar: the Whiplash branch and, because the default's gate names 23505 and not 23500, the default as well (the data as the table reads; open)"
  assert passing([23_148, 23_500]) == ["shred"]
    as "Shred and Whiplash: the Shred branch only"
  assert passing([27_638, 20_684]) == ["default"]
    as "neither on the bar: the default only"
  assert passing([]) == ["default"] as "an empty bar: the default only"
}
