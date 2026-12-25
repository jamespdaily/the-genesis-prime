//// The talk-to and use objectives on a running game connection: the player's right-click
//// of a creature that an open objective of its log names counts toward the objective and
//// the client is told. Expected values come from these places.
//// - `opcode.0x7ea` and `opcode.0x357`: a talk is the client's 0x7ea (unit, kind 37),
////   answered by 0x357, and the client sends nothing later for the talk.
//// - `opcode.0x361`: quest id (15 bits), objective index (32) and progress (32), written
////   by the widths of the client's reader (`message_support.packed`), not by our codec.
//// - `opcode.0x35c`: quest id (15), state (32) and objective id (32); state 2 is
////   Achieved, and objective id 0 leaves the quest's objectives as they are.
//// - `opcode.0x97`, `opcode.0x7fd`, `opcode.0x7f4` and `opcode.0x7fe`: a use is the client's
////   0x97, answered by the start of the cast; its go and finish come after the cast time of
////   the creature's activate spell, and the use is complete at the go.
//// - `opcode.0x801`: a cancel before the go ends the cast, and the use never happened.
//// - `opcode.0x1ac`: the kill's experience, written before its objective progress (the
////   order is this step's design choice, as for talks); the kill's amount, 5 for a level 1
////   player and the level 1 Beast (Creature2 73464), is `experience_flow_test`'s evidence.
//// - A credit told for another stay of the player is dropped (the stay rule of
////   `experience_flow_test`), so it counts for no objective either.
////
//// The client's rows in the fixture, each objective count 1 (`table_rows -- QuestObjective`):
//// - quest 6961's only objective, 12889, is type 3 for Creature2 57050, so a talk to that
////   creature finishes the quest.
//// - quest 3668's objective 0, 4744, is type 3 for Creature2 12484, and its objectives 1 and 2
////   (types 5 and 8) are not talks, so a talk to that creature leaves the quest Accepted.
//// - quest 1857's only objective, 1961, is type 2 for Creature2 5006 with count 1; pointed
////   at the Beast (Creature2 73464) by its data, the Beast's kill finishes the quest. No
////   real quest names a creature the tests' player kills at level 1.
//// - quest 9207's only objective, 17932, is type 12 for Creature2 58487, whose activate spell
////   is Spell4 1817, cast time 2000 ms (Creature2.58487 activateSpellCastTime) and maximum
////   range 1.0 (activateSpellMaxRange). Its display 24340 has hitRadius 3.5; the player's
////   Race hitRadius is 1.2, so a creature 5.0 east is 5.0 - 1.2 - 3.5 = 0.3 away.
////
//// The collect, visit and collectible objectives, from these places.
//// - `QuestObjective.type.4.progress`: the client counts nothing for them and takes the
////   server's 0x361 value, so a destroy that lowers the held count sends 0x361 and, when
////   a finished quest is no longer done, 0x35c 1. The inventory rule refuses a move to
////   the bank, so only the destroy half of a count going down is driven through the
////   connection; `objective_test` covers the rest on the rule.
//// - `opcode.0x111` and `opcode.0xbe`: a buy of Item2 14838 at Dorian Walker (stock
////   position 2) tells the new stack, then the counts. Quest 1854's objective 1959 names
////   item 3993, which the Item2 table lacks, so these tests point its data at 14838.
//// - `Prerequisite.prerequisiteTypeId.26`: a visit counts when the player's zone or a
////   parent of it is the objective's zone, and the player enters the world in zone 6009
////   (`WorldLocation2` 51596), which objective 1965 is changed to name.
//// - `QuestObjective.type.32.sources`: a use of Creature2 12919 (quest 3741, objective
////   0, VirtualItem 363) counts one; a guess, graded so.

import character/experience_support
import character/world_entry_support
import connection/game_connection_dev_command_store_support as store_support
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/cast_activate.{CastActivate}
import genesis_prime/data/message/client_activate_unit.{ClientActivateUnit}
import genesis_prime/data/message/interaction_request.{InteractionRequest}
import genesis_prime/data/message/quest_log as quest_message
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/world/checklist_index
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/map/message.{ObjectsSeen}
import genesis_prime/platform/socket/exchange.{AskStore} as _
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{OwnEvent}
import genesis_prime/platform/store/store.{
  type QuestRow, CharacterLoaded, ForMove, ForWorld, LoadCharacter, Move,
  PlaceSaved, SavePlace, World,
}
import genesis_prime/shared/creature/spawn.{type Row}
import genesis_prime/shared/creature/static_object.{StaticObject}
import genesis_prime/unit/exchange.{type Request}
import gleam/dict
import gleam/int
import gleam/list
import gleam/set
import platform/store/account_store_support.{type Stored}
import shared/creature/spawn_support
import support/character_tables
import support/collect_placement_support as collect
import support/fixture_tables
import support/game_connection_support as connection_support
import support/message_support
import support/planted_table.{Integer}
import support/quest_support
import tools/owned_test

const unit = 40

const client_cast_id = 9

/// The ids and bodies the step writes to the client, in order.
fn frames(taken taken: step.ConnectionStep(Request)) -> List(Frame) {
  connection_support.written(taken:)
}

/// A 0x361 of the client's reader.
fn progress_frame(
  quest quest: Int,
  index index: Int,
  progress progress: Int,
) -> #(Int, BitArray) {
  message_support.quest_progress_frame(quest:, index:, progress:)
}

/// A 0x35c of the client's reader with objective id 0.
fn state_frame(quest quest: Int, state state: Int) -> #(Int, BitArray) {
  message_support.quest_state_frame(quest:, state:)
}

fn as_pairs(frames frames: List(Frame)) -> List(#(Int, BitArray)) {
  list.map(frames, fn(frame) { #(frame.message_id, frame.body) })
}

/// The connection of a player whose log holds quest 9207 (objective 17932, type 12,
/// Creature2 58487), which sees Creature2 58487 as unit 40, 5.0 east of the player.
fn seeing_the_use_target() -> game_connection.State {
  seeing_a_use_target(quest: 9207, creature_id: 58_487, display_info_id: 24_340)
}

/// The connection of a player whose log holds this quest, accepted with one objective
/// open, which sees this creature as unit 40, 5.0 east of the player.
fn seeing_a_use_target(
  quest quest: Int,
  creature_id creature_id: Int,
  display_info_id display_info_id: Int,
) -> game_connection.State {
  let #(state, _) =
    connection_support.entered_with_quests(quests: [
      quest_support.accepted(quest_id: quest, progress: [0]),
    ])
  let place =
    connection_support.standing_at(
      x: 29.128599166870117 +. 5.0,
      y: -853.87158203125,
      z: -560.18798828125,
    )
  connection_support.feed(
    state:,
    event: connection_support.sent_by_the_map(
      ObjectsSeen(units: [
        spawn_support.seen(
          object: StaticObject(
            ..spawn_support.holoring(number: unit, place:),
            creature_id: Creature2Id(creature_id),
            display_info_id:,
          ),
          unit_id: unit,
        ),
      ]),
    ),
  ).0
}

/// The client's 0x97 right-click of the unit, inside the client's 0x038C.
fn right_click() -> BitArray {
  right_click_on(unit_id: unit)
}

/// The client's 0x97 right-click of this unit.
fn right_click_on(unit_id unit_id: Int) -> BitArray {
  let assert Ok(body) =
    cast_activate.encode(CastActivate(client_cast_id:, target_unit_id: unit_id))
    as "the message fits"
  connection_support.world_message(message_id: cast_activate.message_id, body:)
}

/// `seeing_units` for a player whose saved log holds these rows, under these settings, which
/// sees each of these objects (spawn id, unit id, creature id, display info id): the unit
/// id is the run's, the spawn is the row's.
fn seeing_spawns(
  settings settings: connection_state.Settings,
  rows rows: List(QuestRow),
  objects objects: List(#(Int, Int, Int, Int)),
) -> game_connection.State {
  let #(state, _) =
    connection_support.entered_with_quests_in(settings:, quests: rows)
  let place =
    connection_support.standing_at(
      x: 29.128599166870117 +. 2.7,
      y: -853.87158203125,
      z: -560.18798828125,
    )
  connection_support.feed(
    state:,
    event: connection_support.sent_by_the_map(
      ObjectsSeen(
        units: list.map(objects, fn(seen) {
          spawn_support.seen(
            object: StaticObject(
              ..spawn_support.holoring(number: seen.0, place:),
              creature_id: Creature2Id(seen.2),
              display_info_id: seen.3,
            ),
            unit_id: seen.1,
          )
        }),
      ),
    ),
  ).0
}

fn ids_of(steps steps: List(step.ConnectionStep(Request))) -> List(Int) {
  list.flat_map(steps, fn(taken) { connection_support.written_ids(taken) })
}

pub fn using_a_target_sends_progress_after_the_activate_go_test() -> Nil {
  use <- owned_test.run(10_000)
  // Kept: the go and the finish the unit writes come before the character's
  // 0x361 and 0x35c, the host's order of the two writers; what the use counts is
  // `objective_rows_1_test` and `objective_rows_2_test`.
  let #(state, started) =
    connection_support.at(
      state: seeing_the_use_target(),
      ms: 0,
      event: OwnEvent(step.Read(right_click())),
    )
  assert connection_support.written_ids(started) == [0x07FD]
    as "opcode.0x7fd: the cast starts, and the right-click alone counts nothing"
  let #(state, pending, before) =
    connection_support.casts_left(
      state:,
      pending: connection_support.cast_timers(steps: [started], ms: 0),
      until_ms: 1999,
      steps: [],
    )
  assert ids_of(steps: before) == []
    as "Creature2.58487 activateSpellCastTime 2000: 1 ms before the go nothing is written, 0x361 included"
  let #(_, go) =
    connection_support.casts_run(state:, pending:, until_ms: 2000, steps: [])
  assert list.map(list.flat_map(go, fn(taken) { frames(taken:) }), fn(frame) {
      frame.message_id
    })
    == [0x07F4, 0x07FE, 0x0361, 0x035C]
    as "opcode.0x7f4 and 0x7fe: the go and the finish at 2000 ms, then the use counts: 0x361 and, the quest's only objective being done, 0x35c"
  let counted =
    list.flat_map(go, fn(taken) { as_pairs(frames: frames(taken:)) })
    |> list.drop(2)
  assert counted
    == [
      progress_frame(quest: 9207, index: 0, progress: 1),
      state_frame(quest: 9207, state: 2),
    ]
    as "opcode.0x361 and opcode.0x35c: objective 0 of quest 9207 is at 1 of 1, and the quest is Achieved"
}

/// The 0x361 frames the steps write.
fn progress_frames(
  steps steps: List(step.ConnectionStep(Request)),
) -> List(#(Int, BitArray)) {
  list.flat_map(steps, fn(taken) { as_pairs(frames: frames(taken:)) })
  |> list.filter(fn(frame) { frame.0 == 0x0361 })
}

/// Strange Brew's only objective, 14233 (type 15, count 1), names the reward pane
/// TargetGroup 4793 (type 1), the Creature2 ids 38117 (Raken), 38125 (Elja) and 40502
/// (Meloth) in that order (`table_rows -- QuestObjective type=15`, `-- TargetGroup 4793`).
/// Its progress is 0 until the third of them is dead, then 1 of 1 (`0x140551840`).
const strange_brew = 7908

pub fn a_relog_keeps_the_group_members_already_killed_test() -> Nil {
  use <- owned_test.run(10_000)
  // The saved row has killed the pane's first two members (bits 0 and 1).
  let #(state, entry) =
    connection_support.entered_with_quests(quests: [
      quest_support.accepted_with_kills(
        quest_id: strange_brew,
        progress: [0],
        kill_mask: [3, 0, 0, 0, 0, 0],
      ),
    ])
  let log =
    world_entry_support.only_frame(
      frames: frames(taken: entry),
      message_id: quest_message.message_id,
    )
  let assert Ok(message) = quest_message.decode(log.body)
    as "the quest log frame decodes"
  assert list.map(message.active, fn(active) {
      #(active.quest_id, active.progress)
    })
    == [#(strange_brew, [0])]
    as "opcode.0x35f: the log sent at entry gives the objective's progress, 0, and never the mask"

  let #(_, last) =
    experience_support.credited(state:, creature_id: 40_502, level: 1)
  assert as_pairs(frames: frames(taken: last))
    |> list.map(fn(frame) { frame.0 })
    == [0x01AC, 0x0361, 0x035C]
    as "the third member's kill after the relog completes the group, since the saved mask held the other two"
  assert quest_frames(taken: last)
    == [
      progress_frame(quest: strange_brew, index: 0, progress: 1),
      state_frame(quest: strange_brew, state: 2),
    ]
    as "opcode.0x361 and opcode.0x35c: the objective is at 1 of 1 and the quest Achieved"

  // A saved row that killed only the first member (bit 0) is still two short.
  let #(state, _) =
    connection_support.entered_with_quests(quests: [
      quest_support.accepted_with_kills(
        quest_id: strange_brew,
        progress: [0],
        kill_mask: [1, 0, 0, 0, 0, 0],
      ),
    ])
  let #(_, short) =
    experience_support.credited(state:, creature_id: 40_502, level: 1)
  assert quest_frames(taken: short) == []
    as "a mask holding only the first member leaves the group one short after the third's kill, so the relog keeps exactly the members killed and the quest is not Achieved"
}

/// The 0x361 and 0x35c frames the step writes, in order.
fn quest_frames(
  taken taken: step.ConnectionStep(Request),
) -> List(#(Int, BitArray)) {
  list.filter(as_pairs(frames: frames(taken:)), fn(frame) {
    frame.0 == 0x0361 || frame.0 == 0x035C
  })
}

const other_unit = 41

/// A right-click use of the unit at monotonic time `at` ms, run to the cast's go, which
/// counts the use: the connection after it and the steps it took.
fn right_click_used(
  state state: game_connection.State,
  at at: Int,
  unit_id unit_id: Int,
) -> #(game_connection.State, List(step.ConnectionStep(Request))) {
  let #(state, started) =
    connection_support.at(
      state:,
      ms: at,
      event: OwnEvent(step.Read(right_click_on(unit_id:))),
    )
  let #(state, go) =
    connection_support.casts_run(
      state:,
      pending: connection_support.cast_timers(steps: [started], ms: at),
      until_ms: at + 2000,
      steps: [],
    )
  #(state, [started, ..go])
}

/// The quest rows the store gives the stored character at its next login.
fn quests_at_the_next_login(stored stored: Stored) -> List(QuestRow) {
  let assert ForWorld(CharacterLoaded(quests:, ..)) =
    account_store_support.ask(
      store: stored.store,
      request: World(LoadCharacter(stored.account, stored.character_id, 0)),
    )
    as "the account's character loads"
  quests
}

/// What the connection's save timer asks the store, answered by the store: the place saved
/// with the quest rows the log builds, which are returned.
fn saved_through_the_store(
  state state: game_connection.State,
  stored stored: Stored,
) -> List(QuestRow) {
  let #(_, save) =
    connection_support.feed(
      state:,
      event: OwnEvent(step.TimerFired(connection_state.save_timer)),
    )
  let assert AskStore(Move(SavePlace(quests:, ..)) as asked) =
    connection_support.ask_request(save)
    as "the save timer asks the store to save the place"
  assert store_support.through_the_store(stored:, request: asked)
    == ForMove(PlaceSaved)
    as "the store saved the place"
  quests
}

pub fn a_relogged_player_using_the_same_spawn_again_counts_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  // The server's choice: an object a quest counted counts once for the objective, also
  // after a relog. Quest 6723's objective 10383 is type 23 on Creature2 30826 and 30827,
  // count 15 (the client keeps no per-object record, `0x1405517a0`). Spawn 40 is used,
  // the place is saved with the real store, and the next login uses spawn 40 again, then
  // spawn 41.
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let settings =
    connection_state.Settings(
      ..connection_support.settings(),
      loaded_spawns: spawn_id.LoadedSpawns(
        ids: set.from_list([SpawnId(unit), SpawnId(other_unit)]),
        beaconed: set.new(),
      ),
    )
  let objects = [
    #(unit, unit, 30_826, 26_092),
    #(other_unit, other_unit, 30_827, 25_769),
  ]
  let state =
    seeing_spawns(
      settings:,
      rows: [quest_support.untouched(quest_id: 6723)],
      objects:,
    )
  let #(state, first) = right_click_used(state:, at: 0, unit_id: unit)
  assert progress_frames(steps: first)
    == [progress_frame(quest: 6723, index: 0, progress: 1)]
    as "opcode.0x361: the first use counts one of 15"
  let saved = saved_through_the_store(state:, stored:)
  let loaded = quests_at_the_next_login(stored:)
  assert loaded == saved
    as "the next login finds the rows the log saved, with the object used"
  let relogged = seeing_spawns(settings:, rows: loaded, objects:)
  let #(relogged, again) =
    right_click_used(state: relogged, at: 5000, unit_id: unit)
  assert progress_frames(steps: again) == []
    as "the object used before the relog counts nothing again: no 0x361"
  assert saved_through_the_store(state: relogged, stored:) == loaded
    as "and the log saves as it was loaded: no progress is written"
  let #(_, other) =
    right_click_used(state: relogged, at: 10_000, unit_id: other_unit)
  assert progress_frames(steps: other)
    == [progress_frame(quest: 6723, index: 0, progress: 2)]
    as "opcode.0x361: another object counts, 2 of 15"
  account_store_support.stop(stored.store)
}

pub fn a_relogged_player_using_a_placed_spawn_again_counts_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  // The same as for a stored spawn, for objects the server placed at the markers of quest
  // 6723's objective 10383 (type 23 on Creature2 30826 and 30827, count 15): their spawn
  // ids are from 1,000,000,000 up, which the settings' ids hold (the load puts the placed
  // ids in the term). The server's choice: an object a quest counted counts once for the
  // objective, also after a relog.
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let placed = 1_000_000_040
  let other_placed = 1_000_000_041
  let settings =
    connection_state.Settings(
      ..connection_support.settings(),
      loaded_spawns: spawn_id.LoadedSpawns(
        ids: set.from_list([SpawnId(placed), SpawnId(other_placed)]),
        beaconed: set.new(),
      ),
    )
  let objects = [
    #(placed, unit, 30_826, 26_092),
    #(other_placed, other_unit, 30_827, 25_769),
  ]
  let state =
    seeing_spawns(
      settings:,
      rows: [quest_support.untouched(quest_id: 6723)],
      objects:,
    )
  let #(state, first) = right_click_used(state:, at: 0, unit_id: unit)
  assert progress_frames(steps: first)
    == [progress_frame(quest: 6723, index: 0, progress: 1)]
    as "opcode.0x361: the first use counts one of 15"
  let saved = saved_through_the_store(state:, stored:)
  let loaded = quests_at_the_next_login(stored:)
  assert loaded == saved
    as "the next login finds the rows the log saved, with the placed object used"
  let relogged = seeing_spawns(settings:, rows: loaded, objects:)
  let #(relogged, again) =
    right_click_used(state: relogged, at: 5000, unit_id: unit)
  assert progress_frames(steps: again) == []
    as "the placed object used before the relog counts nothing again: no 0x361"
  assert saved_through_the_store(state: relogged, stored:) == loaded
    as "and the log saves as it was loaded: no progress is written"
  let #(_, other) =
    right_click_used(state: relogged, at: 10_000, unit_id: other_unit)
  assert progress_frames(steps: other)
    == [progress_frame(quest: 6723, index: 0, progress: 2)]
    as "opcode.0x361: another placed object counts, 2 of 15"
  account_store_support.stop(stored.store)
}

pub fn the_same_spawn_in_a_new_map_run_after_a_relog_counts_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  // A map run gives its units ids from 1 again, so the same object is another unit id
  // after the map restarts: the object is the spawn, which the run keeps. Spawn 40 is used
  // as unit 40, the place is saved, and the next login sees spawn 40 as unit 7 of a new run.
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let settings =
    connection_state.Settings(
      ..connection_support.settings(),
      loaded_spawns: spawn_id.LoadedSpawns(
        ids: set.from_list([SpawnId(unit)]),
        beaconed: set.new(),
      ),
    )
  let state =
    seeing_spawns(
      settings:,
      rows: [quest_support.untouched(quest_id: 6723)],
      objects: [#(unit, unit, 30_826, 26_092)],
    )
  let #(state, first) = right_click_used(state:, at: 0, unit_id: unit)
  assert progress_frames(steps: first)
    == [progress_frame(quest: 6723, index: 0, progress: 1)]
    as "opcode.0x361: the first use counts one of 15"
  let _saved = saved_through_the_store(state:, stored:)
  let relogged =
    seeing_spawns(settings:, rows: quests_at_the_next_login(stored:), objects: [
      #(unit, 7, 30_826, 26_092),
    ])
  let #(_, again) = right_click_used(state: relogged, at: 5000, unit_id: 7)
  assert progress_frames(steps: again) == []
    as "spawn 40 under unit 7 of the new run counts nothing again"
  account_store_support.stop(stored.store)
}

// ---- a used crate counts once and is released ----
//
// Expected values: `QuestObjective.type.32.sources` (a use of Creature2 12919, the Exile
// Supply Crate, counts for quest 3741's objective 4813, type 32, count 6), and the client
// keeps no record of a crate it used and offers it again until the objective is done
// (`QuestObjective.type.32.repeat_use`), so the once and the release are the server's
// choice (a used quest object vanishes for everyone). Creature2 12919's
// activate spell 1817 has castTime 2000 and range 5.0, so a press goes at 2000 ms.

// ---- a place script of a visible, marked type 5 objective ----
//
// "The Tower" (quest 3667) has one objective, 4770 (type 5, count 1), that the arrival table
// lists; its marker WorldLocation2 7778 is moved here into the World 3460 and zone 6009 the
// tests' player stands in (the real marker is in World 426), centred where the test says.
// The completion is the server's choice (`QuestObjective.type.5`: nothing the client sends
// completes it), told by 0x361 and 0x35c (`opcode.0x361`, `opcode.0x35c`).

// ---- a place that left the stand-in ----
//
// Quest 5362 "Missing in Action": objective 8074 (index 0, type 5, count 1, "Travel to ... last
// known position", marker WorldLocation2 17073, radius 1 m) then 8075 (index 1, type 12, flags
// 3). The completion is the server's choice (`QuestObjective.type.5`), told by 0x361 and 0x35c.

/// The first unit the placement stands of the creature for the checklist objective, once the
/// objective names the circle 51744 (World 3460), with the checklist index the load gives it.
fn placed_checklist_unit(
  objective objective: Int,
  creature creature: Int,
) -> #(Row, Int) {
  use changed <- fixture_tables.changes(edits: [
    #("QuestObjective", objective, [
      #("worldLocationsIdIndicator00", Integer(51_744)),
      #("worldLocationsIdIndicator01", Integer(0)),
      #("worldLocationsIdIndicator02", Integer(0)),
    ]),
  ])
  let tables = character_tables.content_over(tables: changed)
  let units =
    list.filter(
      collect.placed_in(tables:, worlds: [3460]).checklist_rows,
      fn(row: Row) { row.creature_id == creature },
    )
  let assert [first, ..] = units as "the placement stands the units"
  let assert Ok(of) = creature2.get(tables, Creature2Id(creature))
    as "the creature has a row"
  let given =
    checklist_index.assign(
      tables:,
      candidates: list.map(units, fn(row: Row) {
        spawn.checklist_candidate(
          spawn_id: row.id,
          creature: of,
          faction_id: row.faction_id,
        )
      }),
    )
  let assert Ok(index) = dict.get(given, first.id)
    as "a unit of a checklist has an index"
  #(first, index)
}

/// The connection of a player whose log holds this row, which sees the placed unit 2.7 east
/// of the player as unit 40, with its creature, faction, display and checklist index.
fn seeing_the_placed_unit(
  quest quest: QuestRow,
  unit placed: #(Row, Int),
) -> game_connection.State {
  let #(row, index) = placed
  let #(state, _) = connection_support.entered_with_quests(quests: [quest])
  let place =
    connection_support.standing_at(
      x: 29.128599166870117 +. 2.7,
      y: -853.87158203125,
      z: -560.18798828125,
    )
  connection_support.feed(
    state:,
    event: connection_support.sent_by_the_map(
      ObjectsSeen(units: [
        spawn_support.seen(
          object: StaticObject(
            ..spawn_support.holoring(number: unit, place:),
            creature_id: Creature2Id(row.creature_id),
            faction_id: row.faction_id,
            base_faction_id: row.faction_id,
            display_info_id: row.display_info_id,
            checklist_index: index,
          ),
          unit_id: unit,
        ),
      ]),
    ),
  ).0
}

pub fn a_placed_units_click_counts_for_its_objective_test() -> Nil {
  use <- owned_test.run(60_000)
  // Type 14: QuestObjective 4478 (quest 3490, count 6), whose Creature2 11179 has no activate
  // spell and is offered Interact through its quest link, so the click is 0xb3 (`opcode.0xb3`).
  let #(_, index) as used = placed_checklist_unit(4478, 11_179)
  let assert Ok(activate_body) =
    client_activate_unit.encode(ClientActivateUnit(unit_id: unit))
    as "the message fits"
  let #(_, taken) =
    connection_support.at(
      state: seeing_the_placed_unit(
        quest: quest_support.accepted(quest_id: 3490, progress: [0]),
        unit: used,
      ),
      ms: 0,
      event: OwnEvent(
        step.Read(connection_support.world_message(
          message_id: client_activate_unit.message_id,
          body: activate_body,
        )),
      ),
    )
  assert progress_frames(steps: [taken])
    == [
      progress_frame(
        quest: 3490,
        index: 0,
        progress: int.bitwise_shift_left(1, index),
      ),
    ]
    as "opcode.0x361: the use of the placed unit sets its own bit"

  // Type 18: QuestObjective 21319 (quest 10525, objective index 1, count 2), a talk to
  // Creature2 73422 (`opcode.0x7ea`, kind 37).
  let #(_, index) as talked = placed_checklist_unit(21_319, 73_422)
  let assert Ok(talk_body) =
    interaction_request.encode(InteractionRequest(unit_id: unit, kind: 37))
    as "the message fits"
  let #(_, taken) =
    connection_support.at(
      state: seeing_the_placed_unit(
        quest: quest_support.active(
          quest_id: 10_525,
          state: 1,
          placeholder: 0,
          tracked: False,
          done_mask: 0b1,
          progress: [1, 0, 0, 0, 0, 0],
        ),
        unit: talked,
      ),
      ms: 0,
      event: OwnEvent(
        step.Read(connection_support.world_message(
          message_id: interaction_request.message_id,
          body: talk_body,
        )),
      ),
    )
  assert progress_frames(steps: [taken])
    == [
      progress_frame(
        quest: 10_525,
        index: 1,
        progress: int.bitwise_shift_left(1, index),
      ),
    ]
    as "opcode.0x361: the talk to the placed unit sets its own bit"
}
