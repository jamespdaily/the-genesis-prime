//// The rule that hides a unit whose visibility prerequisite fails
//// (`genesis_prime/shared/quest/visibility`). Expected values come from these places:
//// - `Creature2.prerequisiteIdVisibility`: the client never tests the column; it removes a
////   unit only on the server's 0x355 or a 0x262 flag of 128, so the server decides, and a
////   prerequisite that passes, one the server does not read and none (0) show the unit.
//// - `Prerequisite 41803` (`table_rows -- Prerequisite 41803`): flags 1 (OR), type 43
////   comparison 1 on quest 10527 value 3 or on quest 10532 value 3 (objective index 3,
////   open: in the active list, not done, reachable). Quest 10527's objective 3 is
////   QuestObjective 21323 (flags 3: it waits for the earlier objectives without flag 0x20,
////   which are 21321 and 21324 at indexes 0 and 2, so a done mask of 0b101 opens it).

import genesis_prime/data/message/public_event_objective_status.{Active}
import genesis_prime/data/table/id.{PrerequisiteId}
import genesis_prime/shared/quest/prerequisite.{type Prerequisite, Subject}
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/shared/quest/visibility
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/set
import shared/quest/prerequisite_support
import support/character_tables
import support/quest_support
import tools/owned_test

/// Prerequisite 41803 as the client's rows give it, with the quests it reads.
fn start_arrow() -> Prerequisite {
  let tables = character_tables.shared()
  let assert Ok(loaded) =
    prerequisite.load(
      id: PrerequisiteId(41_803),
      lookups: prerequisite.lookups_of(tables:),
    )
    as "the client's rows hold Prerequisite 41803 and the quests it reads"
  loaded
}

/// A player whose quest log is this.
fn player_with(log log: QuestView) -> prerequisite.Subject {
  Subject(
    ..prerequisite_support.holding(held: [], second_unit: option.None),
    quests: Some(log),
  )
}

pub fn a_type_47_visibility_condition_is_not_decided_test() -> Nil {
  use <- owned_test.run(5000)
  // Prerequisite 13046 (Creature2 34586's) is type 47 comparison 2. Type 47 fails every
  // cast, effect and gossip entry (`Prerequisite.prerequisiteTypeId.47`, slot 0x140001ba0
  // returns false), but the client never tests Creature2's visibility column, so a
  // creature behind it stays shown until the server's reading of that gate is settled
  // (an open question).
  // The same holds for the client's other stub types 27, 30, 76, 142 and 167, which call the
  // same slot (`Prerequisite.prerequisiteTypeId.27` and the others): Prerequisite 18689
  // (type 27, Creature2 45883's) and 7616 (type 76, flags 1, Creature2 23110's) are real rows;
  // the rows of 30 (as 2249), 142 and 167 (as 24027's first condition) are planted.
  let gates = [
    #(
      47,
      prerequisite_support.single(id: 13_046, condition: #(47, 2, 0, 12_156)),
    ),
    #(27, prerequisite_support.single(id: 18_689, condition: #(27, 1, 0, 0))),
    #(
      76,
      prerequisite_support.loaded(id: 7616, rows: [
        prerequisite_support.row(id: 7616, flags: 1, conditions: [
          #(76, 1, 8276, 0),
        ]),
      ]),
    ),
    #(30, prerequisite_support.single(id: 2249, condition: #(30, 1, 3611, 48))),
    #(142, prerequisite_support.single(id: 7, condition: #(142, 1, 0, 1))),
    #(167, prerequisite_support.single(id: 8, condition: #(167, 1, 6, 0))),
  ]
  let subject = player_with(log: quest_support.view_of(rows: []))
  list.each(gates, fn(gate) {
    let #(type_id, gated) = gate
    assert prerequisite.check(prerequisite: gated, subject:)
      == prerequisite.Fails
      as { "a cast behind type " <> int.to_string(type_id) <> " fails" }
    assert prerequisite.check_for_visibility(prerequisite: gated, subject:)
      == prerequisite.NotRead(prerequisite_type: type_id)
      as {
        "a visibility prerequisite behind type "
        <> int.to_string(type_id)
        <> " is not decided"
      }
    assert visibility.hidden([gated], subject) == set.new()
      as {
        "so the creature behind type "
        <> int.to_string(type_id)
        <> " stays shown"
      }
  })
}

pub fn visibility_hides_a_failing_prerequisite_and_shows_a_passing_or_unread_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let arrow = start_arrow()
  let open_objective_3 =
    quest_support.view_of(rows: [
      quest_support.active(
        quest_id: 10_527,
        state: 1,
        placeholder: 0,
        tracked: False,
        done_mask: 0b101,
        progress: [1, 0, 1, 0, 0],
      ),
    ])
  assert visibility.hidden([arrow], player_with(log: open_objective_3))
    == set.new()
    as "quest 10527 with objective 3 open passes Prerequisite 41803 (type 43 on quest 10527 value 3), so the unit is shown"
  assert visibility.hidden(
      [arrow],
      player_with(log: quest_support.view_of(rows: [])),
    )
    == set.from_list([PrerequisiteId(41_803)])
    as "neither quest in the log fails Prerequisite 41803 (type 43 needs the objective in the active list), so the unit is hidden"
  assert !prerequisite.is_read(type_id: 188)
    as "the condition type 188 is one the server does not read"
  let unread = prerequisite_support.single(id: 7, condition: #(188, 1, 0, 0))
  assert visibility.hidden(
      [unread],
      player_with(log: quest_support.view_of(rows: [])),
    )
    == set.new()
    as "a type-188 condition reads as not read, which does not hide the unit"
  // A goal the player is told of is not read by visibility: types 118 and 119 show and hide
  // as they do with no goal, while a gate reads the goal.
  let status_gate =
    prerequisite_support.single(id: 8, condition: #(118, 1, 228, 1))
  let bit_gate =
    prerequisite_support.single(id: 9, condition: #(119, 2, 228, 0))
  let without = player_with(log: quest_support.view_of(rows: []))
  let told =
    prerequisite_support.told_of(subject: without, objectives: [
      prerequisite_support.goal(id: 228, status: Active, count: 0),
    ])
  assert prerequisite.check(prerequisite: status_gate, subject: told)
    == prerequisite.Passes
    && prerequisite.check(prerequisite: bit_gate, subject: told)
    == prerequisite.Passes
    as "a gate reads goal 228 as open with no bit counted"
  list.each([without, told], fn(subject) {
    assert visibility.hidden([status_gate, bit_gate], subject)
      == set.from_list([PrerequisiteId(8)])
      as "type 118 reads inactive and type 119 is not read, so only the first hides"
  })
}

pub fn a_mount_display_is_hidden_from_a_dominion_character_and_shown_to_an_exile_test() -> Nil {
  use <- owned_test.run(60_000)
  // `table_rows -- Prerequisite 19`: type 250 comparison 1 value 167, the player's base
  // faction is Exile (Faction2 167); the four EXILE mount displays of the tutorial hold it
  // as their Creature2 `prerequisiteIdVisibility`, and 74787 holds none.
  let tables = character_tables.shared()
  let assert Ok(exiles_only) =
    prerequisite.load(
      id: PrerequisiteId(19),
      lookups: prerequisite.lookups_of(tables:),
    )
    as "the client's rows hold Prerequisite 19"
  let faction = fn(faction_id) {
    Subject(
      ..prerequisite_support.holding(held: [], second_unit: option.None),
      factions: Some(prerequisite.Factions(
        current: faction_id,
        base: faction_id,
      )),
    )
  }
  assert visibility.hidden([exiles_only], faction(167)) == set.new()
    as "an Exile (167) passes Prerequisite 19, so the mount displays are shown"
  assert visibility.hidden([exiles_only], faction(166))
    == set.from_list([PrerequisiteId(19)])
    as "a Dominion character (166) fails it, so the mount displays are hidden and 74787, with no prerequisite, is shown"
}
