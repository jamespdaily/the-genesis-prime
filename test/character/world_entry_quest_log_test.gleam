//// What world entry sends in 0x035F, the player's quest log
//// (`genesis_prime/character/world_entry`, `genesis_prime/character/quest/quest_log`). Expected
//// values come from these places.
//// - `opcode.0x35f.entry_order` and `lua.event.QuestInit`: the client takes the
////   quest log once per play, after the player's own state (0x25E), and the log
////   belongs to the client's process, not to a game object (`quest_log.process_wide`),
////   so the Holocrypt's join, which reuses the game object, sends none
////   (`character_rows_c4_test`).
//// - The lists of the message (`opcode.0x35f`): the completed list, the second list
////   (states 4 to 7), then the active list, each in quest id order. An active
////   entry's flags word is the tracked bit shifted by 1 and the done mask shifted by
////   2: tracked with a done mask of 1 is 2 + 4 = 6.
//// - The reset time is the latest daily or weekly reset before the entry time,
////   2025-04-24 10:00:00 UTC (the entry is made at 2025-04-24 20:26:40 UTC,
////   `world_entry_support.filetime`), 1745488800 Unix seconds.
//// - `QuestObjective.type.4.progress`: the client takes the log's collect progress as
////   sent and counts nothing, so the log sent at login holds each collect objective's
////   count of the items the character holds (item locations 0, 1, 8 and 9), not the
////   saved progress.

import character/world_entry_support
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/quest_log
import genesis_prime/character/world_entry
import genesis_prime/data/message/quest_active.{QuestActive}
import genesis_prime/data/message/quest_completed.{QuestCompleted}
import genesis_prime/data/message/quest_known.{QuestKnown}
import genesis_prime/data/message/quest_log as quest_message
import genesis_prime/data/table/id.{Item2Id, Spell4Id}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{HeldItem}
import gleam/list
import gleam/set
import gleam/string
import shared/item/item_charge_support
import support/character_tables
import support/item_builder
import support/message_support
import support/quest_support
import support/tradeskill_learn_support as learning
import tools/owned_test
import unit/cast/cast_support

const reset_time = 1_745_488_800

/// The one 0x35F among the frames, decoded.
fn quest_log_of(frames frames: List(Frame)) -> quest_message.QuestLog {
  let frame =
    world_entry_support.only_frame(
      frames:,
      message_id: quest_message.message_id,
    )
  let assert Ok(message) = quest_message.decode(frame.body) as "0x35F decodes"
  message
}

/// The message ids of the frames from the first 0x25E on, as many as `count`.
fn from_the_character_state(
  frames frames: List(Frame),
  count count: Int,
) -> List(Int) {
  cast_support.ids(frames:)
  |> list.drop_while(fn(id) { id != 0x025E })
  |> list.take(count)
}

pub fn the_play_entry_sends_the_quest_log_after_the_character_state_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let character =
    world_entry_support.character(class: 2, faction: 166, level: 1)
  // A character with no quests is sent the empty log, right after 0x25E.
  let #(effects, played, _) =
    world_entry_support.entry_played(tables:, character:)
  let frames = world_entry_support.frames_of(effects:)
  assert from_the_character_state(frames:, count: 6)
    == [0x025E, 0x00AE, 0x03BE, 0x03A6, 0x0507, 0x035F]
    as "opcode.0x35f.entry_order: 0x35F follows 0x25E, also when the character has no quest"
  assert quest_log_of(frames:)
    == quest_message.QuestLog(completed: [], known: [], active: [], reset_time:)
    as "the empty log is three empty lists and the latest reset time"
  assert quest_log.told_reset(played.quests) == reset_time
    as "the log the connection keeps remembers the time the client was told"
  // A character with quests is sent each in its list, in quest id order. Quest 3626's
  // three objectives are collects of one each (objectives 4652 to 4654, items 6875, 6752
  // and 6753), counted from what the player holds at entry: one of item 6875, so the
  // saved progress [5, 0, 3] is sent as [1, 0, 0] and the done mask keeps bit 0.
  let #(effects, _, _) =
    world_entry_support.entry_at_played(
      tables:,
      character:,
      items: list.append(world_entry_support.novice_items(character:), [
        HeldItem(
          ..item_builder.held_item(),
          item_guid: 6875,
          item2_id: Item2Id(6875),
          location: 1,
          bag_index: 7,
          stack_count: 1,
        ),
      ]),
      quests: [
        quest_support.completed(quest_id: quest_support.daily, at: reset_time),
        quest_support.active(
          quest_id: 3626,
          state: 1,
          placeholder: 0,
          tracked: True,
          done_mask: 1,
          progress: [5, 0, 3],
        ),
        quest_support.known(
          quest_id: quest_support.daily_two_objectives,
          state: 6,
        ),
        quest_support.active(
          quest_id: quest_support.daily_with_a_placeholder,
          state: 2,
          placeholder: quest_support.placeholder_objective,
          tracked: False,
          done_mask: 0,
          progress: [1],
        ),
      ],
      now: world_entry_support.now(),
    )
  let frames = world_entry_support.frames_of(effects:)
  assert from_the_character_state(frames:, count: 6)
    == [0x025E, 0x00AE, 0x03BE, 0x03A6, 0x0507, 0x035F]
  assert quest_log_of(frames:)
    == quest_message.QuestLog(
      completed: [QuestCompleted(quest_id: 1857, in_current_period: 1)],
      known: [QuestKnown(quest_id: 3204, state: 6)],
      active: [
        QuestActive(
          quest_id: 3626,
          state: 1,
          placeholder_objective_id: 0,
          flags: 6,
          progress: [1, 0, 0],
          quest_ms_left: 0,
          objective_ms_left: [0, 0, 0],
        ),
        QuestActive(
          quest_id: 6216,
          state: 2,
          placeholder_objective_id: 9461,
          flags: 0,
          progress: [1],
          quest_ms_left: 0,
          objective_ms_left: [0],
        ),
      ],
      reset_time:,
    )
    as "the saved quests are sent as the saved rows give them, each in its list, but a collect objective's progress is the held count (item 6875 x1 for 3626's first objective)"
}

pub fn login_sends_the_log_with_the_held_count_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let character =
    world_entry_support.character(class: 2, faction: 166, level: 1)
  // Quest 3185's objective 4130 is a type 4 for item 6053, count 8. The saved
  // row says eight were counted and the quest is Achieved, but the bag holds one
  // (location 1), so the player has lost seven since the save.
  let items = [
    HeldItem(
      ..item_builder.held_item(),
      item_guid: 6053,
      item2_id: Item2Id(6053),
      location: 1,
      bag_index: 0,
      stack_count: 1,
    ),
  ]
  let saved =
    quest_support.active(
      quest_id: 3185,
      state: 2,
      placeholder: 0,
      tracked: False,
      done_mask: 1,
      progress: [8],
    )
  let #(effects, played, _) =
    world_entry_support.entry_at_played(
      tables:,
      character:,
      items:,
      quests: [saved],
      now: world_entry_support.now(),
    )
  let frames = world_entry_support.frames_of(effects:)
  assert quest_log_of(frames:)
    == quest_message.QuestLog(
      completed: [],
      known: [],
      active: [
        QuestActive(
          quest_id: 3185,
          state: 1,
          placeholder_objective_id: 0,
          flags: 0,
          progress: [1],
          quest_ms_left: 0,
          objective_ms_left: [0],
        ),
      ],
      reset_time:,
    )
    as "0x035F carries the held count (one), the done bit cleared and the quest Accepted, as the client's own accept check counts (0x140552550)"
  assert !list.contains(cast_support.ids(frames:), 0x0361)
    as "the whole log is one message, so no 0x361 follows at login"
  assert quest_log.stored_state(log: played.quests, quest_id: 3185) == 1
    as "the log the connection keeps is the one sent"
}

pub fn the_log_sent_at_login_counts_a_quest_finished_before_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let character =
    world_entry_support.character(class: 2, faction: 166, level: 1)
  // Quest 7540's objective 13654 (type 24, data 6305, count 1) is saved with no
  // progress, though quest 6305 was completed since (a save lost, or a quest finished
  // while the objective was not open): the client takes the whole log in 0x35F, so the
  // count is in it (`QuestObjective.type.24`).
  let #(effects, played, _) =
    world_entry_support.entry_at_played(
      tables:,
      character:,
      items: [],
      quests: [
        quest_support.completed(quest_id: 6305, at: 1_745_000_000),
        quest_support.accepted(quest_id: 7540, progress: [0, 0]),
      ],
      now: world_entry_support.now(),
    )
  let frames = world_entry_support.frames_of(effects:)
  assert quest_log_of(frames:)
    == quest_message.QuestLog(
      completed: [QuestCompleted(quest_id: 6305, in_current_period: 0)],
      known: [],
      active: [
        QuestActive(
          quest_id: 7540,
          state: 1,
          placeholder_objective_id: 0,
          flags: 4,
          progress: [1, 0],
          quest_ms_left: 0,
          objective_ms_left: [0, 0],
        ),
      ],
      reset_time:,
    )
    as "0x035F carries progress 1 for objective 0 and its done bit (flags 4: the done mask 1 shifted by 2); 6305 has no repeat period, so its completed bit is clear"
  assert !list.contains(cast_support.ids(frames:), 0x0361)
    as "the whole log is one message, so no 0x361 follows at login"
  assert quest_log.stored_state(log: played.quests, quest_id: 7540) == 1
    as "the log the connection keeps is the one sent, with the quest still Accepted"
}

/// The 0x176 of the client's reader for quest 7618's objective: Spell4 40471 (18 bits),
/// kind 2 (3 bits), objective 13884 (32 bits) and the add bit (1 bit).
fn button_body() -> BitArray {
  message_support.packed([#(18, 40_471), #(3, 2), #(32, 13_884), #(1, 1)])
}

pub fn entering_the_world_sends_a_button_for_each_open_cast_objective_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let character =
    world_entry_support.character(class: 2, faction: 166, level: 1)
  // Quest 7618's only objective, 13884, is a type 11 cast of Spell4 40471 and is saved
  // with no progress, so it is open (`QuestObjective.type.11.rows`).
  let #(effects, played, _) =
    world_entry_support.entry_at_played(
      tables:,
      character:,
      items: [],
      quests: [quest_support.accepted(quest_id: 7618, progress: [0])],
      now: world_entry_support.now(),
    )
  let frames = world_entry_support.frames_of(effects:)
  assert from_the_character_state(frames:, count: 7)
    == [0x025E, 0x00AE, 0x03BE, 0x03A6, 0x0507, 0x035F, 0x0176]
    as "opcode.0x176: the button follows the quest log, so the client finds the objective in it"
  assert world_entry_support.only_frame(frames:, message_id: 0x0176).body
    == button_body()
    as "opcode.0x176 {40471, kind 2, objective 13884, add 1}"
  assert played.buttons
    == set.from_list([
      objective.Button(spell4_id: Spell4Id(40_471), objective_id: 13_884),
    ])
    as "the entry holds the buttons the client was told, so a later close takes them away"
}

pub fn entering_the_world_sends_no_button_for_a_done_cast_objective_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let character =
    world_entry_support.character(class: 2, faction: 166, level: 1)
  // Quest 6372's objectives 9771 and 9767 are done (the done mask's bits 0 and 1): of its
  // type 11 objectives of spell 33300, 9771 is done, 9768 is open and 9770 waits for 9769
  // (flags 3), which is type 22 (`QuestObjective.type.11.rows`).
  let #(effects, played, _) =
    world_entry_support.entry_at_played(
      tables:,
      character:,
      items: [],
      quests: [
        quest_support.active(
          quest_id: 6372,
          state: 1,
          placeholder: 0,
          tracked: False,
          done_mask: 0b11,
          progress: [1, 1, 0, 0, 0],
        ),
      ],
      now: world_entry_support.now(),
    )
  let frames = world_entry_support.frames_of(effects:)
  assert world_entry_support.only_frame(frames:, message_id: 0x0176).body
    == message_support.packed([#(18, 33_300), #(3, 2), #(32, 9768), #(1, 1)])
    as "opcode.0x176: one button, for the open objective 9768; the done 9771 and the waiting 9770 get none"
  assert played.buttons
    == set.from_list([
      objective.Button(spell4_id: Spell4Id(33_300), objective_id: 9768),
    ])
    as "the entry holds only the button it sent"
}

pub fn a_play_entry_with_an_achieved_quest_no_creature_receives_queues_its_completion_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest 1857 (flags 0, no creature receives it) is saved Achieved; quest 10520 is saved
  // Achieved too, but Dorian Walker (Creature2 74812) receives it
  // (`table_rows -- Creature2 questIdReceive00=10520`). The client
  // takes both in 0x035F as Achieved, and the server's queue holds the first alone.
  let tables = character_tables.shared()
  let character =
    world_entry_support.character(class: 2, faction: 166, level: 1)
  let #(effects, played, _) =
    world_entry_support.entry_at_played(
      tables:,
      character:,
      items: [],
      quests: [
        quest_support.active(
          quest_id: 1857,
          state: 2,
          placeholder: 0,
          tracked: False,
          done_mask: 1,
          progress: [1],
        ),
        quest_support.active(
          quest_id: 10_520,
          state: 2,
          placeholder: 0,
          tracked: False,
          done_mask: 0b11111,
          progress: [7, 1, 1, 1, 1],
        ),
      ],
      now: world_entry_support.now(),
    )
  assert played.completing == [1857]
    as "the quest the server completes is queued, the one a creature receives is not"
  let achieved =
    list.map(
      quest_log_of(frames: world_entry_support.frames_of(effects:)).active,
      fn(quest) { #(quest.quest_id, quest.state) },
    )
  assert achieved == [#(1857, 2), #(10_520, 2)]
    as "the client is told both Achieved; the completion is made after the entry, so it is no part of the entry's frames"
}

pub fn a_play_entry_with_an_accepted_quest_queues_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let character =
    world_entry_support.character(class: 2, faction: 166, level: 1)
  let #(_, played, _) =
    world_entry_support.entry_at_played(
      tables:,
      character:,
      items: [],
      quests: [
        quest_support.accepted(quest_id: 1857, progress: [0]),
        quest_support.completed(quest_id: 5859, at: 1_745_000_000),
      ],
      now: world_entry_support.now(),
    )
  assert played.completing == []
    as "an Accepted quest and a Completed one wait for no completion"
}

pub fn a_used_spawn_the_loaded_world_lacks_is_dropped_at_load_and_reported_test() -> Nil {
  use <- owned_test.run(10_000)
  // A saved quest keeps the spawns of the objects its objectives counted. A spawn the
  // loaded world lacks (its row was deleted, and one added later has a new id; or a spawn
  // the server placed that the load no longer places, because a stored row now serves its
  // marker) has no object to count: the load drops it and the entry's effects begin with
  // one warning that names it; the spawns the world has stay, the ones the server places
  // among them (an id from 1,000,000,000 up that the ids term holds). The load reports once
  // whether it joins at once or asks the store to fill an item's charges first.
  let tables = character_tables.shared()
  let character =
    world_entry_support.character(class: 2, faction: 166, level: 1)
  let placed = 1_000_000_000
  let cases = [
    #("the load joins at once", []),
    #("an item with no charges recorded is filled first", [
      item_charge_support.unset(
        guid: 21,
        item2: 2509,
        location: 1,
        bag_index: 0,
        count: 1,
      ),
    ]),
  ]
  list.each(cases, fn(row) {
    let #(reason, unset) = row
    let #(load_effects, join_effects, played, _) =
      world_entry_support.entry_with_spawns_played(
        tables:,
        character:,
        quests: [
          quest_support.accepted_with_used(
            quest_id: quest_support.one_time,
            progress: [0, 0, 0],
            used: [#(0, 5), #(1, 6), #(2, 7), #(2, placed), #(3, placed + 1)],
          ),
        ],
        spawns: spawn_id.LoadedSpawns(
          ids: set.from_list([SpawnId(5), SpawnId(7), SpawnId(placed)]),
          beaconed: set.new(),
        ),
        unset:,
      )
    assert quest_support.used_of(
        log: played.quests,
        quest_id: quest_support.one_time,
      )
      == [#(0, 5), #(2, 7), #(2, placed)]
      as {
        reason
        <> ": the spawns the world has stay, a placed one among them; the one it lost and the placed one it no longer places are dropped"
      }
    let assert [warning] = world_entry.warnings_of(effects: load_effects)
      as { reason <> ": the load reports the dropped spawns once" }
    assert string.contains(warning, "spawn 6 of objective 1 of quest 2347")
      as {
        reason
        <> ": the warning names the spawn the world lacks, its objective and its quest"
      }
    assert string.contains(
      warning,
      "spawn 1000000001 of objective 3 of quest 2347",
    )
      as { reason <> ": and the placed spawn this load no longer places" }
    assert !string.contains(warning, "spawn 5")
      && !string.contains(warning, "spawn 7")
      && !string.contains(warning, "spawn 1000000000")
      as { reason <> ": and none that the world has" }
    assert world_entry.warnings_of(effects: join_effects) == []
      as { reason <> ": the join that follows the fill reports nothing again" }
  })
}

pub fn login_sets_the_learn_tradeskills_progress_from_the_stored_book_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let character =
    world_entry_support.character(class: 2, faction: 167, level: 10)
  // Quest 9022's objective 16221 (type 37, count 2) is saved with no progress; the store
  // holds one tradeskill (row 1), learned since the save or before the accept was counted.
  let #(_, loaded) =
    world_entry_support.loaded_with_tradeskills(
      tables:,
      character:,
      unset: [],
      quests: [quest_support.accepted(quest_id: 9022, progress: [0])],
      tradeskills: [learning.held_active(1, 0)],
    )
  let assert world_entry.Join(state:, ..) = loaded as "the load joins at once"
  let played =
    world_entry_support.played_in(joined: world_entry_support.joined_state(
      state:,
      tables:,
      character:,
      place: world_entry_support.join_place(),
      now: world_entry_support.now(),
    ))
  let frames = world_entry_support.frames_of(effects: played.effects)
  let assert [quest] = quest_log_of(frames:).active
    as "the log holds the one quest"
  assert quest.progress == [1]
    as "QuestObjective.type.37: 0x035F carries the count of the stored tradeskills"
  assert quest.state == 1 as "one of two: the quest stays Accepted"
  assert !list.contains(cast_support.ids(frames:), 0x0361)
    as "the whole log is one message, so no 0x361 follows at login"
}
