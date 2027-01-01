//// A login at a place stored for a quest goal (genesis_prime/character/world_entry).
//// Expected values come from these places.
//// - `QuestObjective` 9088 (quest 5992, type 22, no marker) and `WorldLocation2` 24938, the
////   landing of its teleporter, which migration 0199 stores for it.
//// - `opcode.0x35f`: the log sent at login holds each objective's progress.

import character/world_entry_support
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/place_objective
import genesis_prime/data/message/quest_log as quest_message
import genesis_prime/data/table/id.{WorldLocation2Id}
import genesis_prime/data/table/world_location2
import gleam/dict
import gleam/list
import gleam/option.{None}
import support/character_tables
import support/place_support
import support/quest_support
import tools/owned_test

pub fn a_login_at_a_stored_place_counts_the_open_goal_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let assert Ok(landing) =
    world_location2.get(tables:, id: WorldLocation2Id(24_938))
    as "the tables hold the landing"
  let effects =
    world_entry_support.entry_with_scripts(
      tables:,
      character: world_entry_support.character(
        class: 2,
        faction: 166,
        level: 14,
      ),
      quests: [
        quest_support.active(
          quest_id: 5992,
          state: 1,
          placeholder: 0,
          tracked: False,
          done_mask: 0,
          progress: [0, 0, 0],
        ),
      ],
      place: place_support.at(
        world_id: landing.world_id,
        world_zone_id: landing.world_zone_id,
        x: landing.position0,
        y: landing.position1,
        z: landing.position2,
      ),
      scripts: objective.ScriptRows(
        ..objective.no_rows(),
        stored_places: dict.from_list([
          #(9088, [
            place_objective.StoredPlace(world_location2_id: 24_938, reach: None),
          ]),
        ]),
      ),
    )
  let frame =
    world_entry_support.only_frame(
      frames: world_entry_support.frames_of(effects:),
      message_id: quest_message.message_id,
    )
  let assert Ok(log) = quest_message.decode(frame.body) as "0x35F decodes"
  let assert Ok(quest) =
    list.find(log.active, fn(quest) { quest.quest_id == 5992 })
    as "the quest is in the log"
  assert quest.progress == [1, 0, 0]
}
