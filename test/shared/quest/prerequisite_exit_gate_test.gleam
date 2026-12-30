//// The gates of the four exit objects of the start zones (`Creature2.prerequisiteIdAnimState`),
//// checked as a press of one checks them. Expected values come from these places.
//// - The client's rows, as `gleam run -m tools/table_rows -- Prerequisite <id>` prints them:
////   12979 (Ship Controls 27196) is `7, comparison 1, Achievement 1296, value 1` and `170,
////   comparison 2, value 266`, both; 11752 (the Portal to Celestion 32269) is `7, 1, 1724, 1` or
////   `43, 1, Quest2 6844`, either; 10053 (Ship Controls 39962) is `7, 1, 1730, 1`; 19674
////   (Navigation Controls 46980) is `7, 1, 1523, 1`.
//// - `Prerequisite.prerequisiteTypeId.7`: an achievement the client's entries hold no completion
////   time for measures 0.
//// - `Prerequisite.prerequisiteTypeId.170`: the client's active interaction, by its
////   ClientSideInteraction id; comparison 2 passes while it is not the one named. 266 is the
////   yes-or-no question of Spell4 32386, the activate spell of 27196.

import genesis_prime/data/table/id.{PrerequisiteId}
import genesis_prime/shared/quest/prerequisite
import gleam/list
import gleam/option
import shared/quest/prerequisite_support as prerequisites
import support/fixture_tables
import support/quest_support
import tools/owned_test

/// The FILETIME of a completion, a time that is not 0.
const done = 133_800_000_000_000_000

/// What the gate answers a player with these achievement entries (id, word A, word B,
/// completion time) and these open quests.
fn subject(
  entries entries: List(#(Int, Int, Int, Int)),
  quests quests: List(Int),
) -> prerequisite.Subject {
  let rows =
    list.map(quests, fn(quest_id) {
      quest_support.accepted(quest_id:, progress: [0])
    })
  prerequisite.Subject(
    ..prerequisites.with_achievements(
      subject: prerequisites.holding(held: [], second_unit: option.None),
      entries:,
    ),
    quests: option.Some(quest_support.view_of(rows:)),
  )
}

fn checked(
  gate_id gate_id: Int,
  subject subject: prerequisite.Subject,
) -> prerequisite.Verdict {
  let assert Ok(gate) =
    prerequisite.load(
      id: PrerequisiteId(gate_id),
      lookups: prerequisite.lookups_of(tables: fixture_tables.shared()),
    )
    as "the client's rows hold the gate"
  prerequisite.check(prerequisite: gate, subject:)
}

pub fn an_exit_gate_reads_the_completed_achievement_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(12_979, 1296),
      #(11_752, 1724),
      #(10_053, 1730),
      #(19_674, 1523),
    ],
    fn(row) {
      let #(gate_id, achievement_id) = row
      let answers =
        list.map(
          [
            [#(achievement_id, 1, 0, done)],
            [],
            [#(achievement_id, 1, 0, 0)],
          ],
          fn(entries) {
            checked(
              gate_id:,
              subject: subject(entries:, quests: [])
                |> prerequisite.with_open_interactions(open_interactions: []),
            )
          },
        )
      assert #(gate_id, answers)
        == #(gate_id, [
          prerequisite.Passes,
          prerequisite.Fails,
          prerequisite.Fails,
        ])
        as "open with the achievement complete, closed without it and while it is not complete"
    },
  )
  assert checked(gate_id: 11_752, subject: subject(entries: [], quests: [6844]))
    == prerequisite.Passes
    as "the Portal to Celestion is open to a player on quest 6844 without the achievement"
}

pub fn an_exit_gate_is_closed_while_its_question_is_open_test() -> Nil {
  use <- owned_test.run(60_000)
  let player = subject(entries: [#(1296, 1, 0, done)], quests: [])
  list.each(
    [
      #([266], prerequisite.Fails, "its own question is open"),
      #([318, 266], prerequisite.Fails, "its own question is open with another"),
      #([318], prerequisite.Passes, "another question is open"),
      #([], prerequisite.Passes, "no question is open"),
    ],
    fn(row) {
      let #(open, expected, why) = row
      assert checked(
          gate_id: 12_979,
          subject: prerequisite.with_open_interactions(
            subject: player,
            open_interactions: open,
          ),
        )
        == expected
        as why
    },
  )
  assert checked(gate_id: 12_979, subject: player)
    == prerequisite.NotRead(prerequisite_type: 170)
    as "a check that is no press of a unit does not read the type"
}
