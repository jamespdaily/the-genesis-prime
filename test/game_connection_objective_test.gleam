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

import account_store_support.{type Stored}
import experience_support
import fixture_tables
import game_client
import game_connection_dev_command_store_support as store_support
import game_connection_support as connection_support
import genesis_prime/connection/exchange.{AskStore} as connection_exchange
import genesis_prime/connection/frame.{type Frame}
import genesis_prime/game/connection as game_connection
import genesis_prime/game/connection/state as connection_state
import genesis_prime/map/message.{ObjectsSeen}
import genesis_prime/message/cast_activate.{CastActivate}
import genesis_prime/message/experience_gained.{ExperienceGained}
import genesis_prime/message/item_delete
import genesis_prime/message/item_place.{ItemPlace}
import genesis_prime/message/item_use.{ItemUse}
import genesis_prime/message/quest_accept.{QuestAccept}
import genesis_prime/message/quest_log as quest_message
import genesis_prime/shared/creature_combat.{Hostile}
import genesis_prime/shared/static_object.{StaticObject}
import genesis_prime/step.{type ConnectionEvent, type Event, OwnEvent}
import genesis_prime/store.{
  type QuestRow, CharacterLoaded, ForMove, ForWorld, HeldItem, LoadCharacter,
  Move, PlaceSaved, SavePlace, World,
}
import genesis_prime/table/id.{Creature2Id, Item2Id}
import genesis_prime/table/loader/store as store_tables
import genesis_prime/unit/exchange.{type Answer, type Message, type Request}
import genesis_prime/world_map/spawn_id.{SpawnId}
import gleam/list
import gleam/option
import gleam/set
import message_support
import owned_test
import planted_table.{Integer}
import quest_support
import quest_turn_in_support
import spawn_support
import vendor_support
import world_entry_support

const unit = 40

const client_cast_id = 9

/// The edge gap a talk is within the reach of (`opcode.0x7ea`) is far above this one.
const talk_gap = 1.0

/// The 0x262 news of a creature of the given rows as unit 40, standing `talk_gap` from
/// the player's edge straight ahead of the player, alive and hostile to nobody. The
/// creature's number, health and the rest of its spawn are Dorian Walker's, whom the
/// tests of a talk already use; the identity the client's marking reads (creature id,
/// display, outfit and hit radius) is the creature's own.
fn appears(
  creature_id creature_id: Int,
  display_info_id display_info_id: Int,
  outfit_info_id outfit_info_id: Int,
  hit_radius hit_radius: Float,
) -> Event(ConnectionEvent(Message, Answer)) {
  appears_as(
    unit_id: unit,
    creature_id:,
    display_info_id:,
    outfit_info_id:,
    hit_radius:,
  )
}

/// `appears` as this unit.
fn appears_as(
  unit_id unit_id: Int,
  creature_id creature_id: Int,
  display_info_id display_info_id: Int,
  outfit_info_id outfit_info_id: Int,
  hit_radius hit_radius: Float,
) -> Event(ConnectionEvent(Message, Answer)) {
  connection_support.creature_appears(
    unit_id:,
    creature_id:,
    display_info_id:,
    outfit_info_id:,
    hit_radius:,
    place: vendor_support.ahead_of_the_player(hit_radius:, gap: talk_gap),
    hostile_to: Hostile(exile: False, dominion: False),
  )
}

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

pub fn talking_to_a_target_sends_its_dialog_progress_and_achieved_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 6961 (objective 12889, type 3, Creature2 57050): the talk is its last open
  // objective, so 0x357 is followed by 0x361 and 0x35c state 2.
  let #(state, _) =
    connection_support.entered_with_quests(quests: [
      quest_support.accepted(quest_id: 6961, progress: [0]),
    ])
  let state =
    connection_support.feed(
      state:,
      event: appears(
        creature_id: 57_050,
        display_info_id: 27_879,
        outfit_info_id: 9074,
        hit_radius: 1.2,
      ),
    ).0
  let #(state, talked) =
    connection_support.interaction_requested(state:, unit_id: unit, kind: 37)
  let written = as_pairs(frames: frames(taken: talked))
  let assert [dialog, progress, achieved] = written
    as "a talk that finishes a quest writes 0x357, then 0x361, then 0x35c"
  assert dialog.0 == 0x0357
    as "opcode.0x357: the dialog opens first, as for any talk"
  assert progress == progress_frame(quest: 6961, index: 0, progress: 1)
    as "opcode.0x361: objective 0 of quest 6961 is at 1 of 1"
  assert achieved == state_frame(quest: 6961, state: 2)
    as "opcode.0x35c: the last open objective is done, so the quest is Achieved"
  let #(_, again) =
    connection_support.interaction_requested(state:, unit_id: unit, kind: 37)
  assert connection_support.written_ids(again) == []
    as "a second talk to the same creature opens no dialog the client would show: it holds no open objective naming the creature and no quest of its own, so the request is declined and logged"

  // Quest 3668 (objective 4744, type 3, Creature2 12484): objectives 1 and 2 stay open.
  let #(partial, _) =
    connection_support.entered_with_quests(quests: [
      quest_support.accepted(quest_id: 3668, progress: [0, 0, 0]),
    ])
  let partial =
    connection_support.feed(
      state: partial,
      event: appears(
        creature_id: 12_484,
        display_info_id: 27_273,
        outfit_info_id: 0,
        hit_radius: 1.0,
      ),
    ).0
  let #(_, talked) =
    connection_support.interaction_requested(
      state: partial,
      unit_id: unit,
      kind: 37,
    )
  let assert [dialog, progress] = as_pairs(frames: frames(taken: talked))
    as "a talk that leaves the quest open writes 0x357 and 0x361 and no 0x35c"
  assert dialog.0 == 0x0357
  assert progress == progress_frame(quest: 3668, index: 0, progress: 1)
    as "opcode.0x361: objective 0 of quest 3668 is at 1 of 1"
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

pub fn a_kill_sends_its_experience_then_objective_progress_and_achieved_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 1857's objective 1961 (type 2, count 1) names the Beast, Creature2 73464.
  use tables <- fixture_tables.changed(table: "QuestObjective", id: 1961, with: [
    #("data", Integer(73_464)),
  ])
  let #(state, _) =
    connection_support.entered_with_quests_on(tables:, quests: [
      quest_support.accepted(quest_id: 1857, progress: [0]),
    ])
  let #(state, stale) =
    experience_support.credited_in(
      state:,
      address: connection_support.viewer_address(2),
      creature_id: 73_464,
      level: 1,
    )
  assert connection_support.written_ids(stale) == []
    as "a credit for another stay writes neither the experience nor any objective message"

  let #(_, credit) =
    experience_support.credited(state:, creature_id: 73_464, level: 1)
  assert experience_support.gains(taken: credit)
    == [
      ExperienceGained(
        experience: 5,
        rest_experience_used: 0,
        bonus_experience: 0,
        source_kind: 2,
        source_unit_id: experience_support.creature_unit_id,
      ),
    ]
    as "opcode.0x1ac: the kill's experience"
  let written = as_pairs(frames: frames(taken: credit))
  assert list.map(written, fn(frame) { frame.0 }) == [0x01AC, 0x0361, 0x035C]
    as "the experience is written first, then the objective's progress and, the quest's only objective being done, its state; the credit for the other stay left the objective open"
  assert list.drop(written, 1)
    == [
      progress_frame(quest: 1857, index: 0, progress: 1),
      state_frame(quest: 1857, state: 2),
    ]
    as "opcode.0x361 and opcode.0x35c: objective 0 of quest 1857 is at 1 of 1, and the quest is Achieved"
}

/// TargetGroup 847 is type 3 with value 248 (`table_rows -- TargetGroup`): its members are
/// the units whose current Faction2 is 248 (`0x1403b4a20`), and the faction is the one
/// the killed creature's spawn row gives, which the kill's credit carries.
pub fn a_kill_counts_toward_a_group_objective_by_the_credits_faction_test() -> Nil {
  use <- owned_test.run(10_000)
  // Objective 1961 as type 8 (a kill of a unit of a TargetGroup) naming group 847.
  use tables <- fixture_tables.changed(table: "QuestObjective", id: 1961, with: [
    #("type", Integer(8)),
    #("data", Integer(847)),
  ])
  let #(state, _) =
    connection_support.entered_with_quests_on(tables:, quests: [
      quest_support.accepted(quest_id: 1857, progress: [0]),
    ])

  // No creature is shown to this connection, so the faction can only come from the credit.
  let #(_, other) =
    experience_support.credited_of_faction(
      state:,
      address: connection_support.own_address(),
      creature_id: 73_464,
      faction_id: 249,
      level: 1,
    )
  assert list.map(as_pairs(frames: frames(taken: other)), fn(frame) { frame.0 })
    == [0x01AC]
    as "a kill of a creature of Faction2 249 is no member of group 847 (type 3, faction 248), so only the experience is written"

  let #(_, member) =
    experience_support.credited_of_faction(
      state:,
      address: connection_support.own_address(),
      creature_id: 73_464,
      faction_id: 248,
      level: 1,
    )
  assert list.drop(as_pairs(frames: frames(taken: member)), 1)
    == [
      progress_frame(quest: 1857, index: 0, progress: 1),
      state_frame(quest: 1857, state: 2),
    ]
    as "a kill of a creature of Faction2 248, which the connection does not show, is a member of group 847 and finishes the objective"
}

/// Strange Brew's only objective, 14233 (type 15, count 1), names the reward pane
/// TargetGroup 4793 (type 1), the Creature2 ids 38117 (Raken), 38125 (Elja) and 40502
/// (Meloth) in that order (`table_rows -- QuestObjective type=15`, `-- TargetGroup 4793`).
/// Its progress is 0 until the third of them is dead, then 1 of 1 (`0x140551840`).
const strange_brew = 7908

pub fn a_named_group_kill_sends_no_progress_until_its_last_member_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) =
    connection_support.entered_with_quests(quests: [
      quest_support.accepted(quest_id: strange_brew, progress: [0]),
    ])
  let #(state, first) =
    experience_support.credited(state:, creature_id: 38_117, level: 1)
  assert connection_support.written_ids(first) == [0x01AC]
    as "opcode.0x361: the group's first member dead leaves the objective at 0, so only the experience (0x1ac) is written"
  let #(state, second) =
    experience_support.credited(state:, creature_id: 38_125, level: 1)
  assert connection_support.written_ids(second) == [0x01AC]
    as "the second member dead still leaves it at 0, and sends nothing for the objective"
  let #(_, third) =
    experience_support.credited(state:, creature_id: 40_502, level: 1)
  assert as_pairs(frames: frames(taken: third))
    |> list.map(fn(frame) { frame.0 })
    == [0x01AC, 0x0361, 0x035C]
    as "the third member completes the group: the experience, then the progress, then the state, as for any kill"
  assert quest_frames(taken: third)
    == [
      progress_frame(quest: strange_brew, index: 0, progress: 1),
      state_frame(quest: strange_brew, state: 2),
    ]
    as "opcode.0x361 and opcode.0x35c: objective 0 of quest 7908 is at 1 of 1 (count 1), and the quest, whose only objective is done, is Achieved"
}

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

/// A held stack of Item2 14838 (quest 1854's objective 1959 once its data is changed to it, type 4, count 3): the guid
/// only has to differ between the stacks.
fn stack_of_14838(slot slot: Int, count count: Int) -> store.HeldItem {
  HeldItem(
    item_guid: 3_993_000 + slot,
    item2_id: Item2Id(14_838),
    location: 1,
    bag_index: slot,
    stack_count: count,
    words: store.ItemWords(
      random_stats: 0,
      charges: 0,
      item_flags: 0,
      expires_at_unix_ms: option.None,
    ),
  )
}

/// A 0x149 of the item at inventory slot `slot`, inside 0x038C.
fn destroys(slot slot: Int) -> BitArray {
  let assert Ok(body) =
    item_delete.encode(
      item_delete.ItemDelete(place: ItemPlace(location: 1, bag_index: slot)),
    )
    as "a place fits the message"
  connection_support.world_message(message_id: item_delete.message_id, body:)
}

pub fn destroying_a_collected_item_lowers_its_progress_test() -> Nil {
  use <- owned_test.run(10_000)
  // The player holds 1 + 2 of item 14838, so quest 1854 is Achieved, as the log saved
  // it. Objective 1959 names item 3993, which the Item2 table lacks, so its data is
  // changed to 14838, a row the destroy can look up. No creature receives quest 1854 in
  // the client's rows, so the server would complete it on entry; Dorian Walker is given it
  // (`questIdReceive01`) so the player holds it Achieved, as this test is about.
  use tables <- quest_turn_in_support.with_changes(changes: [
    #("QuestObjective", 1959, [#("data", Integer(14_838))]),
    #("Creature2", 74_812, [#("questIdReceive01", Integer(1854))]),
  ])
  let #(state, _) =
    connection_support.entered_with_quests_and_items_on(
      tables:,
      quests: [
        quest_support.active(
          quest_id: 1854,
          state: 2,
          placeholder: 0,
          tracked: False,
          done_mask: 1,
          progress: [3],
        ),
      ],
      items: [
        stack_of_14838(slot: 0, count: 1),
        stack_of_14838(slot: 1, count: 2),
      ],
    )
  let #(state, taken) = connection_support.read(state, destroys(slot: 0))
  let #(state, answered) =
    connection_support.answer(
      state:,
      taken:,
      outcome: step.Answer(
        connection_exchange.FromStore(store.ForItems(store.ItemsSaved)),
      ),
    )
  assert connection_support.written_ids(answered) == [0x0148, 0x0361, 0x035C]
    as "opcode.0x148 tells the destroy, then 0x361 lowers the count, then 0x35c 1 takes the quest back to Accepted: the client counts nothing for a collect objective and sets done when value >= count (0x1406115a0)"
  assert quest_frames(taken: answered)
    == [
      progress_frame(quest: 1854, index: 0, progress: 2),
      state_frame(quest: 1854, state: 1),
    ]
    as "opcode.0x361 and opcode.0x35c: 2 of 3 are held, and the quest is Accepted"
  // The 2 left in slot 1 are destroyed: 0 held, the quest already Accepted, so no state.
  let #(state, taken) = connection_support.read(state, destroys(slot: 1))
  let #(_, answered) =
    connection_support.answer(
      state:,
      taken:,
      outcome: step.Answer(
        connection_exchange.FromStore(store.ForItems(store.ItemsSaved)),
      ),
    )
  assert quest_frames(taken: answered)
    == [progress_frame(quest: 1854, index: 0, progress: 0)]
    as "no held item is no count, and an Accepted quest has no state to send"
  assert connection_support.written_ids(answered) == [0x0148, 0x0361]
    as "0x148 then 0x361"
}

pub fn buying_a_collected_item_sends_its_progress_test() -> Nil {
  use <- owned_test.run(10_000)
  // Item2 14838 is Dorian Walker's stock at position 2 for 67 credits
  // (`opcode.0xbe`); the objective of quest 1854 counts one of it.
  let rows = case
    fixture_tables.change(
      rows: fixture_tables.rows(),
      table: "QuestObjective",
      id: 1959,
      with: [#("data", Integer(14_838)), #("count", Integer(1))],
    )
  {
    Ok(changed) -> changed
    Error(refusal) -> panic as fixture_tables.describe(refusal)
  }
  use tables <- fixture_tables.on_rows(rows:, reaching: [])
  let fresh =
    connection_support.accepted(
      connection_state.Settings(
        ..connection_support.settings(),
        tables:,
        vendors: vendor_support.stocking(creature_ids: [74_812]),
      ),
    ).0
  let state =
    connection_support.entered_stocking_with_quests(
      in_character_select: connection_support.in_select_from(fresh),
      credits: 100,
      items: [],
      quests: [quest_support.accepted(quest_id: 1854, progress: [0])],
    )
  let walker =
    spawn_support.dorian_walker(
      number: 1,
      place: connection_support.entry_place(),
    )
  let #(state, _) =
    connection_support.feed(
      state:,
      event: appears(
        creature_id: 74_812,
        display_info_id: walker.display_info_id,
        outfit_info_id: walker.outfit_info_id,
        hit_radius: walker.combat.hit_radius,
      ),
    )
  let #(state, _) =
    connection_support.interaction_requested(state:, unit_id: unit, kind: 0x31)
  let #(state, taken) =
    connection_support.purchase_requested(state:, unique_id: 2, quantity: 1)
  assert quest_frames(taken:) == []
    as "nothing is told before the store has saved the buy"
  let #(_, answered) =
    connection_support.answer(
      state:,
      taken:,
      outcome: step.Answer(
        connection_exchange.FromStore(
          store.ForItems(
            store.Bought(amount: 33, made: [
              HeldItem(
                item_guid: 900,
                item2_id: Item2Id(14_838),
                location: 1,
                bag_index: 0,
                stack_count: 1,
                words: store.ItemWords(
                  random_stats: 0,
                  charges: 0,
                  item_flags: 0,
                  expires_at_unix_ms: option.None,
                ),
              ),
            ]),
          ),
        ),
      ),
    )
  let ids = connection_support.written_ids(answered)
  assert list.contains(ids, 0x0111)
    as "opcode.0x111: the new stack is told first"
  assert list.drop_while(ids, fn(id) { id != 0x0111 })
    |> list.drop(1)
    |> list.filter(fn(id) { id == 0x0361 || id == 0x035C })
    == [0x0361, 0x035C]
    as "then 0x361 and 0x35c 2: the one item finishes the quest"
  assert quest_frames(taken: answered)
    == [
      progress_frame(quest: 1854, index: 0, progress: 1),
      state_frame(quest: 1854, state: 2),
    ]
    as "opcode.0x361 and opcode.0x35c: 1 of 1, and the quest is Achieved"
}

pub fn accepting_a_quest_counts_held_items_and_the_current_zone_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quests 1854 (type 4, objective 1959, whose item 3993 the Item2 table lacks, so
  // it names the held 14838) and 1862 (type 17, objective 1965) come by the
  // communicator here, as 1872 does (flags 4), and 1862's visit names zone 6009,
  // the zone the player enters the world in (`WorldLocation2` 51596).
  let rows =
    list.fold(
      [
        #("Quest2", 1854, [#("flags", Integer(4))]),
        #("Quest2", 1862, [#("flags", Integer(4))]),
        #("QuestObjective", 1959, [#("data", Integer(14_838))]),
        #("QuestObjective", 1965, [#("data", Integer(6009))]),
      ],
      fixture_tables.rows(),
      fn(rows, edit) {
        case
          fixture_tables.change(rows:, table: edit.0, id: edit.1, with: edit.2)
        {
          Ok(changed) -> changed
          Error(refusal) -> panic as fixture_tables.describe(refusal)
        }
      },
    )
  use tables <- fixture_tables.on_rows(rows:, reaching: [])
  let #(state, _) =
    connection_support.entered_with_quests_and_items_on(
      tables:,
      quests: [quest_support.known(1854, 5), quest_support.known(1862, 5)],
      items: [stack_of_14838(slot: 0, count: 2)],
    )
  let accepts = fn(quest_id) {
    let assert Ok(body) =
      quest_accept.encode(QuestAccept(
        item: ItemPlace(location: 300, bag_index: 4_294_967_295),
        quest_id:,
      ))
      as "the dialog's accept fits the message"
    body
  }
  let #(state, taken) =
    connection_support.read(
      state,
      connection_support.world_message(
        message_id: quest_accept.message_id,
        body: accepts(1854),
      ),
    )
  assert quest_frames(taken:)
    == [
      state_frame(quest: 1854, state: 1),
      progress_frame(quest: 1854, index: 0, progress: 2),
    ]
    as "opcode.0x35c 1 for the accept, then 0x361 for the 2 of 3 held (locations 0, 1, 8 and 9 count: 0x140552550)"
  let #(_, taken) =
    connection_support.read(
      state,
      connection_support.world_message(
        message_id: quest_accept.message_id,
        body: accepts(1862),
      ),
    )
  assert quest_frames(taken:)
    == [
      state_frame(quest: 1862, state: 1),
      progress_frame(quest: 1862, index: 0, progress: 1),
      state_frame(quest: 1862, state: 2),
    ]
    as "a quest accepted in the zone counts its visit at once (prerequisite 26, 0x1403c92e0), then 0x35c 2 for the quest it finishes"
}

pub fn activating_a_quest_anim_collectible_sends_its_progress_test() -> Nil {
  use <- owned_test.run(10_000)
  // Creature2 12919 (display 21373) names quest 3741, objective index 0 (objective
  // 4813, type 32, count 6), and its activate spell 1817 takes 2000 ms with a
  // maximum range of 5.0 (`Creature2.12919`).
  let #(state, started) =
    connection_support.at(
      state: seeing_a_use_target(
        quest: 3741,
        creature_id: 12_919,
        display_info_id: 21_373,
      ),
      ms: 0,
      event: OwnEvent(step.Read(right_click())),
    )
  let #(_, go) =
    connection_support.casts_run(
      state:,
      pending: connection_support.cast_timers(steps: [started], ms: 0),
      until_ms: 2000,
      steps: [],
    )
  assert list.map(list.flat_map(go, fn(taken) { frames(taken:) }), fn(frame) {
      frame.message_id
    })
    == [0x07F4, 0x07FE, 0x0361]
    as "opcode.0x7f4 and 0x7fe at 2000 ms, then 0x361 only: 1 of 6, so the quest stays Accepted"
  assert list.flat_map(go, fn(taken) { quest_frames(taken:) })
    == [progress_frame(quest: 3741, index: 0, progress: 1)]
    as "opcode.0x361: one virtual item of the six"
}

const grenade = 12_444

const slaver_shack = 17_397

/// Creature2DisplayGroupEntry 33992 puts Creature2 17397 (display group 32860) on
/// Creature2DisplayInfo 30233.
const slaver_shack_display = 30_233

/// The connection of a player who holds the grenade (Item2 12444) at {1, 0} and quest
/// 4743 accepted, and sees Creature2 17397 as unit 40, 5.0 east of the player.
fn seeing_a_slaver_shack_holding_the_grenade() -> game_connection.State {
  let state =
    connection_support.entered_with_items_and_quests(
      items: [
        HeldItem(
          item_guid: 4_000_001,
          item2_id: Item2Id(grenade),
          location: 1,
          bag_index: 0,
          stack_count: 1,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: option.None,
          ),
        ),
      ],
      quests: [quest_support.accepted(quest_id: 4743, progress: [0, 0, 0, 0])],
    )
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
            creature_id: Creature2Id(slaver_shack),
            display_info_id: slaver_shack_display,
          ),
          unit_id: unit,
        ),
      ]),
    ),
  ).0
}

/// The client's 0x943 of the grenade at {1, 0}, at unit 40, inside the client's 0x038C.
fn grenade_thrown() -> BitArray {
  let assert Ok(body) =
    item_use.encode(ItemUse(
      client_cast_id:,
      item: ItemPlace(location: 1, bag_index: 0),
      target_unit_id: unit,
      second_item: ItemPlace(location: 300, bag_index: 0xffffffff),
      position_x: 0,
      position_y: 0,
      position_z: 0,
    ))
    as "the message fits"
  connection_support.world_message(message_id: item_use.message_id, body:)
}

pub fn throwing_the_grenade_at_a_slaver_shack_sends_its_progress_after_the_go_test() -> Nil {
  use <- owned_test.run(10_000)
  // Spell4 26663's castTime is 0, so its go is written with the start. Quest 4743 has
  // four objectives, and the use of Creature2 17397 counts two of them: QuestObjective
  // 6553 (type 14, TargetGroup 2187 holding the shack, 1 of 3) and QuestObjective 7616
  // (type 12, data 17397, count 1). Two of the four are not all, so the quest stays
  // Accepted: two 0x361 and no 0x35c.
  let #(_, thrown) =
    connection_support.at(
      state: seeing_a_slaver_shack_holding_the_grenade(),
      ms: 0,
      event: OwnEvent(step.Read(grenade_thrown())),
    )
  assert list.map(frames(taken: thrown), fn(frame) { frame.message_id })
    == [0x07FD, 0x07F4, 0x07FE, 0x0361, 0x0361]
    as "opcode.0x7fd, then the go and the finish of the cast at its start, then the use counts: 0x361 for each of the two objectives it counts"
  assert list.drop(as_pairs(frames: frames(taken: thrown)), 3)
    == [
      progress_frame(quest: 4743, index: 0, progress: 1),
      progress_frame(quest: 4743, index: 1, progress: 1),
    ]
    as "opcode.0x361: objective 0 of quest 4743 (QuestObjective 6553) is at 1 of 3, and objective 1 (QuestObjective 7616) at 1 of 1"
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
      loaded_spawns: spawn_id.LoadedSpawns(ids: set.from_list([SpawnId(unit)])),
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

/// The fixture's rows with the Tower's marker moved to World 3460, zone 6009, centred at
/// x, y, z with its radius 5, and these edits of other rows.
fn with_the_tower_marker_at(
  x x: Float,
  y y: Float,
  z z: Float,
  also also: List(#(String, Int, List(#(String, planted_table.Cell)))),
  body body: fn(store_tables.Tables) -> a,
) -> a {
  with_marker_at(marker: 7778, x:, y:, z:, also:, body:)
}

/// The tests' settings over these tables, with the Tower's objective an arrival objective.
fn arriving_at_the_tower(
  tables tables: store_tables.Tables,
) -> connection_state.Settings {
  connection_state.Settings(
    ..connection_support.settings(),
    tables:,
    arrival_objectives: set.from_list([4770]),
  )
}

pub fn moving_into_the_marker_of_a_place_script_sends_its_progress_and_achieved_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- with_the_tower_marker_at(
    x: 60.0,
    y: -853.8716,
    z: -560.188,
    also: [],
  )
  let #(state, entry) =
    connection_support.entered_with_quests_in(
      settings: arriving_at_the_tower(tables:),
      quests: [quest_support.accepted(quest_id: 3667, progress: [0])],
    )
  assert quest_frames(taken: entry) == []
    as "the player enters 31 from the marker, so the entry settle completes nothing"
  // 2.0 east of the marker's centre, inside its radius 5.
  let #(state, moved) =
    connection_support.read(
      state:,
      bytes: connection_support.moves_message([
        game_client.position_command(x: 62.0, y: -853.8716, z: -560.188),
      ]),
    )
  assert quest_frames(taken: moved)
    == [
      progress_frame(quest: 3667, index: 0, progress: 1),
      state_frame(quest: 3667, state: 2),
    ]
    as "opcode.0x361 sets the objective to its count 1, then 0x35c state 2: the Master Control Panel receives the quest"
  let #(_, again) =
    connection_support.read(
      state:,
      bytes: connection_support.moves_message([
        game_client.position_command(x: 63.0, y: -853.8716, z: -560.188),
      ]),
    )
  assert quest_frames(taken: again) == []
    as "a second update inside the marker sends nothing: the objective is done"
}

pub fn accepting_a_quest_at_its_place_script_marker_completes_it_test() -> Nil {
  use <- owned_test.run(10_000)
  // Kept: no rule test pins the accept that settles at the player's place; the character's rule has no
  // row of a quest accept (a gap, no covering row).
  // The player enters at WorldLocation2 51596's place; the marker is centred there. The
  // quest comes by the communicator (flags 4) as the other accepts here do, with its
  // prerequisite quests (3479 or 3480, Prerequisite 3560) taken out and its faction
  // set to either (the test's player is not the quest's Exile).
  use tables <- with_the_tower_marker_at(
    x: 29.128599166870117,
    y: -853.87158203125,
    z: -560.18798828125,
    also: [
      #("Quest2", 3667, [
        #("flags", Integer(4)),
        #("preq_flags", Integer(0)),
        #("questPlayerFactionEnum", Integer(2)),
        #("preq_quest0", Integer(0)),
        #("preq_quest01", Integer(0)),
        #("prerequisiteId", Integer(0)),
      ]),
    ],
  )
  let #(state, _) =
    connection_support.entered_with_quests_in(
      settings: arriving_at_the_tower(tables:),
      quests: [quest_support.known(3667, 5)],
    )
  let assert Ok(body) =
    quest_accept.encode(QuestAccept(
      item: ItemPlace(location: 300, bag_index: 4_294_967_295),
      quest_id: 3667,
    ))
    as "the dialog's accept fits the message"
  let #(_, taken) =
    connection_support.read(
      state,
      connection_support.world_message(
        message_id: quest_accept.message_id,
        body:,
      ),
    )
  assert quest_frames(taken:)
    == [
      state_frame(quest: 3667, state: 1),
      progress_frame(quest: 3667, index: 0, progress: 1),
      state_frame(quest: 3667, state: 2),
    ]
    as "0x35c 1 for the accept, then 0x361 and 0x35c 2: the player already stands in the marker, so the objective completes at accept"
}

pub fn entering_the_world_at_the_marker_of_a_place_script_holds_it_done_test() -> Nil {
  use <- owned_test.run(10_000)
  // The saved quest is Accepted with nothing done and the player enters standing in the
  // marker (WorldLocation2 51596's place): the entry settle completes the objective, so
  // the log the client is sent holds the quest Achieved with the objective at 1
  // (`opcode.0x35f`).
  use tables <- with_the_tower_marker_at(
    x: 29.128599166870117,
    y: -853.87158203125,
    z: -560.18798828125,
    also: [],
  )
  let #(_, entry) =
    connection_support.entered_with_quests_in(
      settings: arriving_at_the_tower(tables:),
      quests: [quest_support.accepted(quest_id: 3667, progress: [0])],
    )
  let log_frame =
    world_entry_support.only_frame(
      frames: connection_support.written(taken: entry),
      message_id: quest_message.message_id,
    )
  let assert Ok(message) = quest_message.decode(log_frame.body)
    as "the quest log frame decodes"
  assert list.map(message.active, fn(active) {
      #(active.quest_id, active.state, active.progress)
    })
    == [#(3667, 2, [1])]
    as "the entry log holds quest 3667 Achieved with objective 4770 at its count 1"
}

// ---- a place that left the stand-in ----
//
// Quest 5362 "Missing in Action": objective 8074 (index 0, type 5, count 1, "Travel to ... last
// known position", marker WorldLocation2 17073, radius 1 m) then 8075 (index 1, type 12, flags
// 3). The completion is the server's choice (`QuestObjective.type.5`), told by 0x361 and 0x35c.

/// The fixture's rows with this WorldLocation2 marker moved to World 3460, zone 6009, centred
/// at x, y, z, and these edits of other rows.
fn with_marker_at(
  marker marker: Int,
  x x: Float,
  y y: Float,
  z z: Float,
  also also: List(#(String, Int, List(#(String, planted_table.Cell)))),
  body body: fn(store_tables.Tables) -> a,
) -> a {
  let rows =
    list.fold(
      [
        #("WorldLocation2", marker, [
          #("worldId", Integer(3460)),
          #("worldZoneId", Integer(6009)),
          #("position0", planted_table.Float(x)),
          #("position1", planted_table.Float(y)),
          #("position2", planted_table.Float(z)),
        ]),
        ..also
      ],
      fixture_tables.rows(),
      fn(rows, edit) {
        case
          fixture_tables.change(rows:, table: edit.0, id: edit.1, with: edit.2)
        {
          Ok(changed) -> changed
          Error(refusal) -> panic as fixture_tables.describe(refusal)
        }
      },
    )
  fixture_tables.on_rows(rows:, reaching: [], body:)
}

pub fn travelling_to_the_last_known_position_sends_progress_and_achieved_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- with_marker_at(
    marker: 17_073,
    x: 60.0,
    y: -853.8716,
    z: -560.188,
    also: [],
  )
  let settings =
    connection_state.Settings(
      ..connection_support.settings(),
      tables:,
      arrival_objectives: set.from_list([8074]),
    )
  let moves_in =
    connection_support.moves_message([
      game_client.position_command(x: 60.5, y: -853.8716, z: -560.188),
    ])
  let #(state, entry) =
    connection_support.entered_with_quests_in(settings:, quests: [
      quest_support.accepted(quest_id: 5362, progress: [0, 0]),
    ])
  assert quest_frames(taken: entry) == []
    as "the player enters 31 m from the marker, so the entry settle completes nothing"
  let #(_, moved) = connection_support.read(state:, bytes: moves_in)
  assert quest_frames(taken: moved)
    == [progress_frame(quest: 5362, index: 0, progress: 1)]
    as "opcode.0x361 sets objective 8074 to its count 1 within the marker's 1 m; the quest stays Accepted, for the type 12 objective after it is open now"
  // The quest saved with the objective after it already done: the place finishes the quest.
  let #(state, _) =
    connection_support.entered_with_quests_in(settings:, quests: [
      quest_support.active(
        quest_id: 5362,
        state: 1,
        placeholder: 0,
        tracked: False,
        done_mask: 2,
        progress: [0, 1],
      ),
    ])
  let #(_, achieved) = connection_support.read(state:, bytes: moves_in)
  assert quest_frames(taken: achieved)
    == [
      progress_frame(quest: 5362, index: 0, progress: 1),
      state_frame(quest: 5362, state: 2),
    ]
    as "opcode.0x361 then 0x35c state 2: the last open objective is done"
}
