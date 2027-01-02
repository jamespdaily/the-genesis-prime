//// The cast-a-spell objective (`QuestObjective.type.11`) on a running game connection: the
//// objective's spell is given to the client as a button, a press casts it on the caster, or on
//// the unit the press names when the spell takes a target, and the go counts it. Expected
//// values come from these places, and never from the helpers that
//// build the input.
//// - The goals a spell advances and the checklist a press counts: quest 7402's objective
////   13544 (type 5, count 12) is advanced by row 166903 of Spell4 39619, its button; quest
////   7782's objective 14590 is a use of Creature2 40239 (activate spell 1817, castTime 2000,
////   range 5.0) and opens 13987 (type 14, count 8, a checklist of Creature2 39082), whose
////   button is Spell4 41170 (castTime 600, range 20.0).
//// - `opcode.0x176`: a spell shortcut is the spell (18 bits), the kind (3 bits, 2 for an
////   objective), the objective's id (32) and an add bit (1 add, 0 remove), written by the
////   widths of the client's reader (`message_support.packed`), not by our codec.
//// - `opcode.0x361` and `opcode.0x35c`: quest id (15 bits), objective index (32) and progress
////   (32); quest id (15), state (32) and objective id (32), state 1 Accepted and 2 Achieved.
//// - `opcode.0x9d`: a press is the client's cast id, the Spell4 id, a target (0 for none) and
////   a position, as three floats; `opcode.0x9d.answers`: it takes the answers of a 0x9a cast.
//// - `opcode.0x7fc`: the answer to a press of a spell the client holds no button for is the
////   client cast id, the Spell4 id and result 1 (`0x14039b340`, `UnableToCreateSpell`).
//// - `QuestObjective.type.11.rows`: quest 7618's only objective, 13884, is type 11 with data
////   40471 (Spell4 40471: castTime 0, spellCoolDown 10000) and count 1, so the first go
////   finishes the quest. The quest names preq_level 8 and preq_quest0 7617 and has no giver in
////   the tests' world, so the test of the accept sets the one flag bit it needs, 0x4 (the
////   communicator call, `Quest2.flags`, which the row leaves 0), as the tests of a communicator
////   quest do. The row's other requirements are met by the character: level 8, an Exile
////   (`Quest2.questPlayerFactionEnum` 0, Faction2 167) and the quest 7617 completed.
//// - The order of the go's frames: the quest's 0x361 and 0x35c come before the 0x176 remove, as
////   for any other counted objective; the client's remove (`0x1403b9fb0`) needs only the
////   objective's id. Spell 40471 holds a node with life after its go, so its 0x7fe comes at
////   the node's end, after those frames; a spell that finishes at its go writes the 0x7fe
////   before the count (`cast_shortcut_test`).
//// - With Great Power: quest 8357's objective 15041 (type 22, no marker) counts within 100 m
////   of WorldLocation2 33909 (migration 0207, a guess) and in the circle of 34961, which its
////   text links some 530 m from the destroyer, and opens 15042 (type 36, count 75,
////   pane 5455 of Creature2 42070), whose button is Spell4 66920. The world database stands
////   the one Creature2 42070 at (-570.7, -966.7, -4366.9) in World 1061; its display is
////   Creature2DisplayInfo 27186 (Creature2DisplayGroupEntry 28087).

import genesis_prime/character/quest/objective
import genesis_prime/character/quest/objective_units
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/cast_activate.{CastActivate}
import genesis_prime/data/message/cast_objective_ability.{CastObjectiveAbility}
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/crowd_control_state
import genesis_prime/data/message/float32
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/movement_command
import genesis_prime/data/message/quest_abandon.{QuestAbandon}
import genesis_prime/data/message/quest_accept.{QuestAccept}
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/message/spell_cast_refused
import genesis_prime/data/message/unit_position_command.{UnitPositionCommand}
import genesis_prime/data/message/unit_property.{UnitProperty}
import genesis_prime/data/table/loader/store as store_tables
import genesis_prime/map/message.{ObjectsUnseen}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type ConnectionEvent, type Event, OwnEvent,
}
import genesis_prime/platform/store/store.{Character}
import genesis_prime/shared/creature/creature_combat.{Hostile}
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/exchange.{type Answer, type Message}
import gleam/dict
import gleam/list
import gleam/option.{Some}
import gleam/set
import support/content_support
import support/fixture_tables
import support/game_connection_support as connection_support
import support/message_support
import support/place_support
import support/planted_table.{Integer}
import support/quest_support
import support/vendor_support
import tools/owned_test
import unit/cast/cast_support

const quest = 7618

const objective = 13_884

const spell = 40_471

/// A shortcut message of the client's reader for the quest's objective.
fn shortcut_frame(add add: Int) -> #(Int, BitArray) {
  button_of(spell4_id: spell, objective_id: objective, add:)
}

/// A shortcut message of the client's reader: this spell, kind 2 and this objective.
fn button_of(
  spell4_id spell4_id: Int,
  objective_id objective_id: Int,
  add add: Int,
) -> #(Int, BitArray) {
  #(
    0x0176,
    message_support.packed([
      #(18, spell4_id),
      #(3, 2),
      #(32, objective_id),
      #(1, add),
    ]),
  )
}

/// A 0x35c of the client's reader with objective id 0.
fn state_frame(state state: Int) -> #(Int, BitArray) {
  message_support.quest_state_frame(quest:, state:)
}

/// A 0x361 of the client's reader for the quest's only objective.
fn progress_frame(progress progress: Int) -> #(Int, BitArray) {
  #(0x0361, message_support.packed([#(15, quest), #(32, 0), #(32, progress)]))
}

/// The frames of the quest and its button, in the order written.
fn quest_frames(frames frames: List(Frame)) -> List(#(Int, BitArray)) {
  list.map(frames, fn(frame) { #(frame.message_id, frame.body) })
  |> list.filter(fn(pair) { list.contains([0x035C, 0x0361, 0x0176], pair.0) })
}

/// The client's 0x9d press of the spell, inside the client's 0x038C, with no target and a
/// position of 0.
fn press(client_cast_id client_cast_id: Int) -> BitArray {
  let assert Ok(body) =
    cast_objective_ability.encode(CastObjectiveAbility(
      client_cast_id:,
      spell4_id: spell,
      target_unit_id: 0,
      position_x: 0,
      position_y: 0,
      position_z: 0,
    ))
    as "the message fits"
  connection_support.world_message(
    message_id: cast_objective_ability.message_id,
    body:,
  )
}

/// The dialog's accept of the quest: location 300 and bag index -1 (`opcode.0x35b`).
fn accept(quest_id quest_id: Int) -> BitArray {
  let assert Ok(body) =
    quest_accept.encode(QuestAccept(
      item: ItemPlace(location: 300, bag_index: 4_294_967_295),
      quest_id:,
    ))
    as "the dialog's accept fits the message"
  connection_support.world_message(message_id: quest_accept.message_id, body:)
}

pub fn accepting_a_cast_objective_quest_sends_its_button_after_the_state_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- fixture_tables.changed(table: "Quest2", id: quest, with: [
    #("flags", Integer(0x4)),
  ])
  let #(state, _) =
    connection_support.entered_as_with_quests_on(
      tables:,
      character: Character(
        ..connection_support.world_character(),
        level: 8,
        faction_id: 167,
      ),
      quests: [
        quest_support.completed(quest_id: 7617, at: 1000),
        quest_support.known(quest, 5),
      ],
    )
  let #(_, taken) = connection_support.read(state, accept(quest_id: quest))
  assert quest_frames(frames: connection_support.written(taken:))
    == [state_frame(state: 1), shortcut_frame(add: 1)]
    as "opcode.0x35c 1 for the accept, then opcode.0x176 {40471, kind 2, objective 13884, add}: the button comes after the quest's state"
}

pub fn a_shortcut_cast_counts_and_takes_the_button_away_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) =
    connection_support.entered_with_quests(quests: [
      quest_support.accepted(quest_id: quest, progress: [0]),
    ])
  let #(state, started) =
    connection_support.at(
      state:,
      ms: 0,
      event: OwnEvent(step.Read(press(client_cast_id: 7))),
    )
  let #(state, steps) =
    connection_support.casts_run(
      state:,
      pending: connection_support.cast_timers(steps: [started], ms: 0),
      until_ms: 20_000,
      steps: [started],
    )
  let frames =
    list.flat_map(steps, fn(taken) { connection_support.written(taken:) })
  assert list.take(list.map(frames, fn(frame) { frame.message_id }), 1)
    == [0x07FD]
    as "opcode.0x7fd: the press is confirmed first, as a 0x9a press is"
  assert quest_frames(frames:)
    == [
      progress_frame(progress: 1),
      state_frame(state: 2),
      shortcut_frame(add: 0),
    ]
    as "opcode.0x361 {7618, 0, 1} at the go, 0x35c 2 for the finished quest, then opcode.0x176 {40471, 2, 13884, remove}"
  assert list.filter(frames, fn(frame) {
      list.contains([0x07FE, 0x0361], frame.message_id)
    })
    |> list.map(fn(frame) { frame.message_id })
    == [0x0361, 0x07FE]
    as "the go counts the objective at once; the cast's finish 0x7fe waits for the node of spell 40471 to end"
  let #(_, again) =
    connection_support.at(
      state:,
      ms: 20_001,
      event: OwnEvent(step.Read(press(client_cast_id: 8))),
    )
  let assert [frame] = connection_support.written(taken: again)
    as "a press after the button is gone writes one frame"
  let assert Ok(refused) = spell_cast_refused.decode(frame.body)
  assert frame.message_id == 0x07FC
    && refused.client_cast_id == 8
    && refused.spell4_id == spell
    && cast_result.to_value(refused.result) == 1
    as "opcode.0x7fc {8, 40471, 1}: the closed objective's button is gone, and the client's own refusal of a spell it holds no button for is result 1 (0x14039b340)"
}

/// The 0x9d press of this spell at this unit, inside the client's 0x038C, at a position
/// of 0.
fn press_at(
  spell4_id spell4_id: Int,
  unit_id unit_id: Int,
  client_cast_id client_cast_id: Int,
) -> BitArray {
  let assert Ok(body) =
    cast_objective_ability.encode(CastObjectiveAbility(
      client_cast_id:,
      spell4_id:,
      target_unit_id: unit_id,
      position_x: 0,
      position_y: 0,
      position_z: 0,
    ))
    as "the message fits"
  connection_support.world_message(
    message_id: cast_objective_ability.message_id,
    body:,
  )
}

/// A creature of the tables' own display and outfit, as unit `unit_id`, 10.0 from the
/// player's edge straight ahead, alive and hostile to nobody (the range of the spells of
/// these tests is 15.0, 15.0 and 30.0).
fn appears_at_ten(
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
    place: vendor_support.ahead_of_the_player(hit_radius:, gap: 10.0),
    hostile_to: Hostile(exile: False, dominion: False),
  )
}

/// A player whose log holds this quest with its one objective at 0, shown these units.
fn seeing(
  quest quest: Int,
  events events: List(Event(ConnectionEvent(Message, Answer))),
) -> game_connection.State {
  let #(state, _) =
    connection_support.entered_with_quests(quests: [
      quest_support.accepted(quest_id: quest, progress: [0]),
    ])
  shown(state:, events:)
}

/// The connection after it is shown these units.
fn shown(
  state state: game_connection.State,
  events events: List(Event(ConnectionEvent(Message, Answer))),
) -> game_connection.State {
  list.fold(events, state, fn(state, event) {
    connection_support.feed(state:, event:).0
  })
}

/// The press at `ms` and the cast's timers up to `until_ms`: the state after and the
/// frames written, as ids and bodies, of the messages these tests look at.
fn pressed_and_run(
  state state: game_connection.State,
  ms ms: Int,
  press press: BitArray,
  until_ms until_ms: Int,
) -> #(game_connection.State, List(#(Int, BitArray))) {
  pressed_and_kept(state:, ms:, press:, until_ms:, keeping: [
    0x07FD,
    0x07F4,
    0x07FE,
    0x07FC,
    0x0361,
    0x035C,
  ])
}

/// `pressed_and_run` keeping the frames of these message ids.
fn pressed_and_kept(
  state state: game_connection.State,
  ms ms: Int,
  press press: BitArray,
  until_ms until_ms: Int,
  keeping keeping: List(Int),
) -> #(game_connection.State, List(#(Int, BitArray))) {
  let #(state, started) =
    connection_support.at(state:, ms:, event: OwnEvent(step.Read(press)))
  let #(state, steps) =
    connection_support.casts_run(
      state:,
      pending: connection_support.cast_timers(steps: [started], ms:),
      until_ms:,
      steps: [started],
    )
  let frames =
    list.flat_map(steps, fn(taken) { connection_support.written(taken:) })
    |> list.map(fn(frame) { #(frame.message_id, frame.body) })
    |> list.filter(fn(pair) { list.contains(keeping, pair.0) })
  #(state, frames)
}

fn ids(frames frames: List(#(Int, BitArray))) -> List(Int) {
  list.map(frames, fn(pair) { pair.0 })
}

/// A 0x361 of the client's reader for the objective at index 0 of this quest.
fn progress_of(quest quest: Int, progress progress: Int) -> #(Int, BitArray) {
  #(0x0361, message_support.packed([#(15, quest), #(32, 0), #(32, progress)]))
}

pub fn a_targeted_press_counts_at_the_go_on_the_unit_it_names_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 8184's objective 15092 is type 11 with data 42735 (castTime 0), count 10, and
  // its reward pane is target group 25705 of Creature2 41604 (display 25705, outfit
  // 9152, hit radius 1.0).
  let state =
    seeing(quest: 8184, events: [
      appears_at_ten(
        unit_id: 40,
        creature_id: 41_604,
        display_info_id: 25_705,
        outfit_info_id: 9152,
        hit_radius: 1.0,
      ),
    ])
  let #(_, frames) =
    pressed_and_run(
      state:,
      ms: 0,
      press: press_at(spell4_id: 42_735, unit_id: 40, client_cast_id: 7),
      until_ms: 5000,
    )
  assert ids(frames:) == [0x07FD, 0x07F4, 0x0361, 0x07FE]
    as "opcode.0x7fd the press, 0x7f4 the cast's start, opcode.0x361 for the go, then 0x7fe at the end of the node Spell4Effects 97459 of the spell holds after its go (the header's order)"
  assert list.contains(frames, progress_of(quest: 8184, progress: 1))
    as "opcode.0x361 {8184, 0, 1}: the unit the press named counts once, of the objective's 10"
}

pub fn the_carnivorizor_counts_a_dawngrazer_shown_with_the_neutral_faction_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 5626's objective 8389 is type 11 with data 30873 (castTime 2000), count 6, and its
  // reward pane is target group 7765 of Creature2 24248, the Gentle Dawngrazer (display
  // 22787, hit radius 2.7). The 0x262 gives it Faction2 307, "Dawngrazer Neutral", and the
  // spell's TargetCast, Prerequisite 22552, refuses only Faction2 306.
  let state =
    seeing(quest: 5626, events: [
      connection_support.creature_appears_as(
        unit_id: 40,
        creature_id: 24_248,
        display_info_id: 22_787,
        outfit_info_id: 0,
        hit_radius: 2.7,
        place: vendor_support.ahead_of_the_player(hit_radius: 2.7, gap: 10.0),
        hostile_to: Hostile(exile: False, dominion: False),
        as_spawn: fn(spawn) {
          creature_spawn.Spawn(..spawn, faction_id: 307, base_faction_id: 307)
        },
      ),
    ])
  let #(_, frames) =
    pressed_and_run(
      state:,
      ms: 0,
      press: press_at(spell4_id: 30_873, unit_id: 40, client_cast_id: 7),
      until_ms: 5000,
    )
  assert list.filter(frames, fn(frame) { frame.0 == 0x07FC }) == []
    as "the press is not refused: the pressed creature's faction is the one its 0x262 gave"
  assert list.contains(frames, progress_of(quest: 5626, progress: 1))
    as "opcode.0x361 {5626, 0, 1}: the Dawngrazer counts once, of the objective's 6"
}

pub fn a_targeted_cast_whose_unit_dies_before_the_go_counts_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 8935's objective 16055 is type 11 with data 47953 (castTime 3000, target group
  // 7083 of Creature2 49963: display 26384, hit radius 1.0).
  let state =
    seeing(quest: 8935, events: [
      appears_at_ten(
        unit_id: 40,
        creature_id: 49_963,
        display_info_id: 26_384,
        outfit_info_id: 0,
        hit_radius: 1.0,
      ),
    ])
  let #(state, pressed) =
    connection_support.at(
      state:,
      ms: 0,
      event: OwnEvent(
        step.Read(press_at(spell4_id: 47_953, unit_id: 40, client_cast_id: 7)),
      ),
    )
  let #(state, pending, before) =
    connection_support.casts_left(
      state:,
      pending: connection_support.cast_timers(steps: [pressed], ms: 0),
      until_ms: 1000,
      steps: [pressed],
    )
  assert list.contains(
    list.flat_map(before, fn(taken) {
      list.map(connection_support.written(taken:), fn(frame) {
        frame.message_id
      })
    }),
    0x07FD,
  )
    as "opcode.0x7fd: the press is confirmed"
  assert pending != [] as "the cast of 3000 ms is still to go at 1000 ms"
  let #(state, _) =
    connection_support.at(
      state:,
      ms: 1000,
      event: connection_support.news_sent_by_a_peer(
        unit_id: 40,
        news: unit_news.Died,
      ),
    )
  let #(_, after) =
    connection_support.casts_run(state:, pending:, until_ms: 4000, steps: [])
  let frames =
    list.flat_map(after, fn(taken) { connection_support.written(taken:) })
  assert list.filter(frames, fn(frame) { frame.message_id == 0x0361 }) == []
    as "opcode.0x361: the unit is dead at the go (SetUnitDeathState 0x14045e740), so nothing is counted"
}

pub fn a_cast_at_a_cast_group_unit_outside_the_pane_goes_and_counts_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 7757's objective 14295 is type 11 with data 69507; Creature2 58762 (display
  // 22879, hit radius 1.0) is in its cast group and not in its reward pane.
  let state =
    seeing(quest: 7757, events: [
      appears_at_ten(
        unit_id: 40,
        creature_id: 58_762,
        display_info_id: 22_879,
        outfit_info_id: 0,
        hit_radius: 1.0,
      ),
    ])
  let #(_, frames) =
    pressed_and_run(
      state:,
      ms: 0,
      press: press_at(spell4_id: 69_507, unit_id: 40, client_cast_id: 7),
      until_ms: 5000,
    )
  assert ids(frames:) == [0x07FD, 0x07F4, 0x07FE]
    as "opcode.0x7fd, 0x7f4 and 0x7fe: the cast goes, and no opcode.0x361, as the unit is outside the reward pane"
}

pub fn a_second_cast_at_a_counted_unit_goes_and_writes_no_progress_test() -> Nil {
  use <- owned_test.run(10_000)
  let state =
    seeing(quest: 8184, events: [
      appears_at_ten(
        unit_id: 40,
        creature_id: 41_604,
        display_info_id: 25_705,
        outfit_info_id: 9152,
        hit_radius: 1.0,
      ),
      appears_at_ten(
        unit_id: 41,
        creature_id: 41_604,
        display_info_id: 25_705,
        outfit_info_id: 9152,
        hit_radius: 1.0,
      ),
    ])
  let #(state, first) =
    pressed_and_run(
      state:,
      ms: 0,
      press: press_at(spell4_id: 42_735, unit_id: 40, client_cast_id: 7),
      until_ms: 4999,
    )
  assert ids(frames: first) == [0x07FD, 0x07F4, 0x0361, 0x07FE]
    as "opcode.0x361 for the first unit, as in the first test"
  // Spell4 42735's spellCoolDown is 5000.
  let #(state, second) =
    pressed_and_run(
      state:,
      ms: 5000,
      press: press_at(spell4_id: 42_735, unit_id: 40, client_cast_id: 8),
      until_ms: 9999,
    )
  assert ids(frames: second) == [0x07FD, 0x07F4, 0x07FE]
    as "the cast at the counted unit goes, and writes no opcode.0x361"
  let #(_, third) =
    pressed_and_run(
      state:,
      ms: 10_000,
      press: press_at(spell4_id: 42_735, unit_id: 41, client_cast_id: 9),
      until_ms: 14_999,
    )
  assert list.contains(third, progress_of(quest: 8184, progress: 2))
    as "opcode.0x361 {8184, 0, 2}: a different unit of the group counts"
}

pub fn abandoning_a_quest_takes_its_cast_button_away_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) =
    connection_support.entered_with_quests(quests: [
      quest_support.accepted(quest_id: quest, progress: [0]),
    ])
  let assert Ok(body) = quest_abandon.encode(QuestAbandon(quest_id: quest))
    as "a quest id fits the message"
  let #(_, taken) =
    connection_support.read(
      state,
      connection_support.world_message(
        message_id: quest_abandon.message_id,
        body:,
      ),
    )
  assert list.filter(
      quest_frames(frames: connection_support.written(taken:)),
      fn(pair) { pair.0 == 0x0176 },
    )
    == [shortcut_frame(add: 0)]
    as "opcode.0x176 {40471, 2, 13884, remove}: an abandoned quest's objective is no longer open, so its button goes, and no add is written"
}

/// Spell4 64944 of quest 9373's objective 17880 names Spell4CCConditions row 1 for its
/// target, whose ccStateMask 218960739 has bits 0 (Stun), 1 (Sleep) and 5 (Polymorph). Its
/// target cast Prerequisite 28001 is of a type the server does not read and refuses 281
/// whatever the creature holds; no real shortcut spell with a target mask lacks one, so the
/// tests plant the row without it and meet the state test alone.
const a_masking_spell = 64_944

/// A shown creature of that spell's cast group (Creature2 57226, display 36511), on the
/// tables with the spell's target cast prerequisite cleared.
fn a_masked_target(
  tables tables: store_tables.Tables,
) -> game_connection.State {
  let #(state, _) =
    connection_support.entered_with_quests_on(tables:, quests: [
      quest_support.accepted(quest_id: 9373, progress: [0, 0]),
    ])
  connection_support.feed(
    state:,
    event: appears_at_ten(
      unit_id: 40,
      creature_id: 57_226,
      display_info_id: 36_511,
      outfit_info_id: 0,
      hit_radius: 1.5,
    ),
  ).0
}

/// The state after the unit's news.
fn after_news(
  state state: game_connection.State,
  news news: List(#(Int, unit_news.News)),
) -> game_connection.State {
  list.fold(news, state, fn(state, told) {
    connection_support.feed(
      state:,
      event: connection_support.news_sent_by_a_peer(
        unit_id: told.0,
        news: told.1,
      ),
    ).0
  })
}

/// The results of the 0x7fc refusals and the ids of the frames a press of the spell at
/// unit 40 writes at the monotonic time `ms`. The press's own state is left out, so every
/// press is the first.
fn pressed(
  state state: game_connection.State,
  ms ms: Int,
) -> #(List(Int), List(Int)) {
  let #(_, taken) =
    connection_support.at(
      state:,
      ms:,
      event: OwnEvent(
        step.Read(press_at(
          spell4_id: a_masking_spell,
          unit_id: 40,
          client_cast_id: 7,
        )),
      ),
    )
  #(
    list.map(connection_support.refusal_results(taken:), cast_result.to_value),
    connection_support.written_ids(taken),
  )
}

pub fn the_picture_keeps_a_shown_creatures_held_states_test() -> Nil {
  use <- owned_test.run(10_000)
  let stun = fn(instance_id) {
    #(
      40,
      unit_news.CrowdControlApplied(
        state: crowd_control_state.Stun,
        instance_id:,
      ),
    )
  }
  let stun_ended = fn(instance_id) {
    #(
      40,
      unit_news.CrowdControlEnded(
        state: crowd_control_state.Stun,
        cast_id: 2_147_500_000,
        instance_id:,
      ),
    )
  }
  use tables <- fixture_tables.changed(
    table: "Spell4",
    id: a_masking_spell,
    with: [#("prerequisiteIdTargetCast", Integer(0))],
  )
  let state = a_masked_target(tables:)
  let #(results, written) = pressed(state:, ms: 0)
  assert results == [] && written == [0x07FD]
    as "no state held: the press passes the state test and the cast starts (0x7fd)"
  let state = after_news(state:, news: [stun(28_673), stun(28_674)])
  assert pressed(state:, ms: 1000).0 == [122]
    as "0x87f of Stun reaches the cast rule's target test: Target_CannotBe_Stunned (0x1403b2240)"
  let state = after_news(state:, news: [stun_ended(28_673)])
  assert pressed(state:, ms: 2000).0 == [122]
    as "0x880 names one instance: the creature still holds the other Stun"
  let state = after_news(state:, news: [stun_ended(28_674)])
  let #(results, written) = pressed(state:, ms: 3000)
  assert results == [] && written == [0x07FD]
    as "the last instance ended: no state is held and the cast starts"
  let state =
    after_news(state:, news: [
      #(
        40,
        unit_news.CrowdControlApplied(
          state: crowd_control_state.Sleep,
          instance_id: 28_675,
        ),
      ),
    ])
  assert pressed(state:, ms: 4000).0 == [124]
    as "a held Sleep gives its own target result (Target_CannotBe_Slept, 124)"
  let state =
    after_news(state:, news: [
      #(
        77,
        unit_news.CrowdControlApplied(
          state: crowd_control_state.Stun,
          instance_id: 28_676,
        ),
      ),
      #(40, unit_news.Removed),
    ])
  let state =
    connection_support.feed(
      state:,
      event: appears_at_ten(
        unit_id: 40,
        creature_id: 57_226,
        display_info_id: 36_511,
        outfit_info_id: 0,
        hit_radius: 1.5,
      ),
    ).0
  let #(results, written) = pressed(state:, ms: 6000)
  assert results == [] && written == [0x07FD]
    as "news of unit 77, which the client does not show, changed nothing; the 0x355 of unit 40 forgot it with its Sleep, so the creature shown again holds no state and the cast starts"
}

/// The news a creature sends its viewers of a unit state it holds, for unit 40.
fn unit_state_held(
  state state: Int,
  number number: Int,
) -> #(Int, unit_news.News) {
  #(40, unit_news.UnitStateHeld(state:, number:))
}

pub fn a_unit_state_news_updates_the_picture_and_writes_no_frame_test() -> Nil {
  use <- owned_test.run(10_000)
  // The client reads no row of the unit-state type (`Spell4Effects.effectType.15`: its
  // effect switch has no case 15) and has no message that names a held state, so the news
  // of a state writes nothing; only the picture's refusal of a press shows it.
  use tables <- fixture_tables.changed(
    table: "Spell4",
    id: a_masking_spell,
    with: [#("prerequisiteIdTargetCast", Integer(0))],
  )
  let state = a_masked_target(tables:)
  let #(held, taken) =
    connection_support.feed(
      state:,
      event: connection_support.news_sent_by_a_peer(
        unit_id: 40,
        news: unit_news.UnitStateHeld(state: 6, number: 1),
      ),
    )
  assert connection_support.written_ids(taken) == []
    as "the news of a held state writes no frame to the client that shows the unit"
  assert pressed(state: held, ms: 1000).0 == [306]
    as "and the picture of the shown unit holds it: the press is refused"
  let #(ended, taken) =
    connection_support.feed(
      state: held,
      event: connection_support.news_sent_by_a_peer(
        unit_id: 40,
        news: unit_news.UnitStateEnded(number: 1),
      ),
    )
  assert connection_support.written_ids(taken) == []
    as "the end of a hold writes no frame either"
  let #(results, written) = pressed(state: ended, ms: 2000)
  assert results == [] && written == [0x07FD]
    as "and the picture no longer holds it: the cast starts"
  let #(other, taken) =
    connection_support.feed(
      state:,
      event: connection_support.news_sent_by_a_peer(
        unit_id: 77,
        news: unit_news.UnitStateHeld(state: 6, number: 1),
      ),
    )
  assert connection_support.written_ids(taken) == []
  let #(results, written) = pressed(state: other, ms: 1000)
  assert results == [] && written == [0x07FD]
    as "news of unit 77, which the client does not show, changed nothing of unit 40's picture"
}

pub fn usable_holds_the_pictures_unit_states_test() -> Nil {
  use <- owned_test.run(10_000)
  // The picture's holds are what a press is judged by: state 6 refuses a hostile press
  // (306, `Spell.CodeEnumCastResult.306_308`), a state with no reading refuses nothing, and
  // two holds of state 6 refuse until both ended.
  use tables <- fixture_tables.changed(
    table: "Spell4",
    id: a_masking_spell,
    with: [#("prerequisiteIdTargetCast", Integer(0))],
  )
  let state = a_masked_target(tables:)
  let state = after_news(state:, news: [unit_state_held(state: 1, number: 1)])
  let #(results, written) = pressed(state:, ms: 0)
  assert results == [] && written == [0x07FD]
    as "Block (state 1) is held and refuses nothing"
  let state =
    after_news(state:, news: [
      unit_state_held(state: 6, number: 2),
      unit_state_held(state: 6, number: 3),
    ])
  assert pressed(state:, ms: 1000) == #([306], [0x07FC])
    as "state 6 held: the 0x7fc carries 306"
  let state =
    after_news(state:, news: [
      #(40, unit_news.UnitStateEnded(number: 2)),
    ])
  assert pressed(state:, ms: 2000).0 == [306]
    as "the end names one hold: the creature still holds the other state 6"
  let state =
    after_news(state:, news: [
      #(40, unit_news.UnitStateEnded(number: 3)),
    ])
  let #(results, written) = pressed(state:, ms: 3000)
  assert results == [] && written == [0x07FD]
    as "the last hold ended: the cast starts"
  let state =
    after_news(state:, news: [
      unit_state_held(state: 6, number: 5),
      #(40, unit_news.Removed),
    ])
  let state =
    connection_support.feed(
      state:,
      event: appears_at_ten(
        unit_id: 40,
        creature_id: 57_226,
        display_info_id: 36_511,
        outfit_info_id: 0,
        hit_radius: 1.5,
      ),
    ).0
  let #(results, written) = pressed(state:, ms: 6000)
  assert results == [] && written == [0x07FD]
    as "the 0x355 of unit 40 forgot its hold: the creature shown again holds none and the cast starts"
}

/// A delayed QuestAdvanceObjective row of the objective's own spell does not count a cast the
/// go counted already, whether the unit the cast was aimed at is still shown when the row's
/// delay ends or has left the picture (`quest_advance.advance`: one count per cast).
///
/// Quest 8184's objective 15092 is type 11 of Spell4 42735 (count 10), whose reward pane holds
/// Creature2 41604. Spell4 42735 is given a copy of the Spell4Effects row 89873 (quest 8184,
/// index 0, amount 1) with a delayTime of 1500, which no client row holds for a quest button.
pub fn a_delayed_row_does_not_count_the_cast_the_go_counted_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- fixture_tables.added(
    table: "Spell4Effects",
    copy_of: 89_873,
    id: 999_004,
    with: [
      #("spellId", Integer(42_735)),
      #("delayTime", Integer(1500)),
      #("dataBits00", Integer(8184)),
    ],
  )
  list.each(
    [
      #("the unit is still shown when the row's delay ends", False),
      #("the unit left the picture before the row's delay ended", True),
    ],
    fn(row) {
      let #(why, leaves) = row
      let #(state, _) =
        connection_support.entered_with_quests_on(tables:, quests: [
          quest_support.accepted(quest_id: 8184, progress: [0]),
        ])
      let state =
        connection_support.feed(
          state:,
          event: appears_at_ten(
            unit_id: 40,
            creature_id: 41_604,
            display_info_id: 25_705,
            outfit_info_id: 9152,
            hit_radius: 1.0,
          ),
        ).0
      let #(state, pressed) =
        connection_support.at(
          state:,
          ms: 0,
          event: OwnEvent(
            step.Read(press_at(
              spell4_id: 42_735,
              unit_id: 40,
              client_cast_id: 7,
            )),
          ),
        )
      let #(state, pending, at_the_go) =
        connection_support.casts_left(
          state:,
          pending: connection_support.cast_timers(steps: [pressed], ms: 0),
          until_ms: 500,
          steps: [pressed],
        )
      assert list.contains(
        list.flat_map(at_the_go, fn(taken) {
          list.map(connection_support.written(taken:), fn(frame) {
            #(frame.message_id, frame.body)
          })
        }),
        progress_of(quest: 8184, progress: 1),
      )
        as "opcode.0x361 {8184, 0, 1}: the go counts the objective's spell, as the first test says"
      let state = case leaves {
        True ->
          connection_support.at(
            state:,
            ms: 600,
            event: connection_support.sent_by_the_map(
              ObjectsUnseen(unit_ids: [40]),
            ),
          ).0
        False -> state
      }
      let #(_, later) =
        connection_support.casts_run(
          state:,
          pending:,
          until_ms: 3000,
          steps: [],
        )
      assert list.filter(
          list.flat_map(later, fn(taken) { connection_support.written(taken:) }),
          fn(frame) { frame.message_id == 0x0361 },
        )
        == []
        as why
    },
  )
}

/// Quest 5041's only objective, 7367: type 5, count 5, flags 4, reward pane TargetGroup 2049
/// (Creature2 19895, 19897, 19894, 20781, 61852, 61854, 61855). Its tool is Spell4 28447
/// (castTime 1500, spellCoolDown 0, targetMaxRange 20.0; Spell4Base 14929 has the cast group
/// 2049). The quest names preq_level 20 and the Exile (`questPlayerFactionEnum` 0, Faction2
/// 167), and has no giver in the tests' world; its flags 0x40C hold the communicator bit.
const tool_quest = 5041

const tool_objective = 7367

const tool_spell = 28_447

/// The press of the tool `spell4_id` at this unit, run to the end of its cast: the frames
/// about the quest, the button and the refusals.
fn pressed_tool(
  state state: game_connection.State,
  spell4_id spell4_id: Int,
  ms ms: Int,
  unit_id unit_id: Int,
  client_cast_id client_cast_id: Int,
) -> #(game_connection.State, List(#(Int, BitArray))) {
  pressed_and_kept(
    state:,
    ms:,
    press: press_at(spell4_id:, unit_id:, client_cast_id:),
    until_ms: ms + 4999,
    keeping: [0x07FC, 0x0361, 0x035C, 0x0176],
  )
}

pub fn a_type_5_tool_row_gives_its_button_counts_each_press_and_sends_the_progress_on_a_running_connection_test() -> Nil {
  use <- owned_test.run(20_000)
  let settings =
    connection_state.Settings(
      ..connection_support.settings(),
      script_rows: objective.ScriptRows(
        ..objective.no_rows(),
        tools: set.from_list([tool_objective]),
      ),
    )
  let #(state, _) =
    connection_support.entered_as_with_quests_in(
      settings:,
      character: Character(
        ..connection_support.world_character(),
        level: 20,
        faction_id: 167,
      ),
      quests: [
        // Quest 5041's Prerequisite 6692: type 6, comparison 1, value 1: quest 5044 is
        // Accepted, with its four objectives open.
        quest_support.accepted(quest_id: 5044, progress: [0, 0, 0, 0]),
        quest_support.known(tool_quest, 5),
      ],
    )
  let #(state, taken) =
    connection_support.read(state, accept(quest_id: tool_quest))
  assert quest_frames(frames: connection_support.written(taken:))
    == [
      message_support.quest_state_frame(quest: tool_quest, state: 1),
      button_of(spell4_id: tool_spell, objective_id: tool_objective, add: 1),
    ]
    as "opcode.0x35c 1 for the accept, then opcode.0x176 {28447, kind 2, objective 7367, add}: a type 5 row of the tool table is given its button after the quest's state"
  // Creature2 19895 (display group 26052, display 23465) is in the pane; Creature2 41604
  // (display 25705, outfit 9152) is not.
  let state =
    shown(state:, events: [
      appears_at_ten(
        unit_id: 40,
        creature_id: 19_895,
        display_info_id: 23_465,
        outfit_info_id: 0,
        hit_radius: 1.0,
      ),
      appears_at_ten(
        unit_id: 41,
        creature_id: 19_895,
        display_info_id: 23_465,
        outfit_info_id: 0,
        hit_radius: 1.0,
      ),
      appears_at_ten(
        unit_id: 42,
        creature_id: 19_895,
        display_info_id: 23_465,
        outfit_info_id: 0,
        hit_radius: 1.0,
      ),
      appears_at_ten(
        unit_id: 43,
        creature_id: 19_895,
        display_info_id: 23_465,
        outfit_info_id: 0,
        hit_radius: 1.0,
      ),
      appears_at_ten(
        unit_id: 44,
        creature_id: 19_895,
        display_info_id: 23_465,
        outfit_info_id: 0,
        hit_radius: 1.0,
      ),
      appears_at_ten(
        unit_id: 45,
        creature_id: 41_604,
        display_info_id: 25_705,
        outfit_info_id: 9152,
        hit_radius: 1.0,
      ),
    ])
  let #(state, outside) =
    pressed_tool(
      state:,
      spell4_id: tool_spell,
      ms: 0,
      unit_id: 45,
      client_cast_id: 6,
    )
  let assert [#(0x07FC, refusal)] = outside
    as "opcode.0x7fc alone: a press at a unit outside the cast group is refused and counts nothing"
  let assert Ok(refused) = spell_cast_refused.decode(refusal)
  assert refused.client_cast_id == 6
    && refused.spell4_id == tool_spell
    && cast_result.to_value(refused.result) == 89
    as "opcode.0x7fc {6, 28447, 89}: Creature2 41604 is not in the cast group 2049 (cast result 89, 0x1403b44b0)"
  let #(state, first) =
    pressed_tool(
      state:,
      spell4_id: tool_spell,
      ms: 5000,
      unit_id: 40,
      client_cast_id: 7,
    )
  assert first == [progress_of(quest: tool_quest, progress: 1)]
    as "opcode.0x361 {5041, 0, 1}: the first unit of the pane counts one of the 5"
  let #(state, again) =
    pressed_tool(
      state:,
      spell4_id: tool_spell,
      ms: 10_000,
      unit_id: 40,
      client_cast_id: 8,
    )
  assert again == []
    as "the same unit counts once: its second press writes no frame about the quest"
  let #(state, second) =
    pressed_tool(
      state:,
      spell4_id: tool_spell,
      ms: 15_000,
      unit_id: 41,
      client_cast_id: 9,
    )
  assert second == [progress_of(quest: tool_quest, progress: 2)]
    as "opcode.0x361 {5041, 0, 2}: a second unit counts again"
  let #(state, third) =
    pressed_tool(
      state:,
      spell4_id: tool_spell,
      ms: 20_000,
      unit_id: 42,
      client_cast_id: 10,
    )
  assert third == [progress_of(quest: tool_quest, progress: 3)]
    as "opcode.0x361 {5041, 0, 3}"
  let #(state, fourth) =
    pressed_tool(
      state:,
      spell4_id: tool_spell,
      ms: 25_000,
      unit_id: 43,
      client_cast_id: 11,
    )
  assert fourth == [progress_of(quest: tool_quest, progress: 4)]
    as "opcode.0x361 {5041, 0, 4}"
  let #(_, last) =
    pressed_tool(
      state:,
      spell4_id: tool_spell,
      ms: 30_000,
      unit_id: 44,
      client_cast_id: 12,
    )
  assert last
    == [
      progress_of(quest: tool_quest, progress: 5),
      message_support.quest_state_frame(quest: tool_quest, state: 2),
      button_of(spell4_id: tool_spell, objective_id: tool_objective, add: 0),
    ]
    as "opcode.0x361 {5041, 0, 5}, opcode.0x35c 2 for the quest's only objective done, then opcode.0x176 {28447, 2, 7367, remove}"
}

const served_quest = 7402

const served_goal = 13_544

const served_spell = 39_619

const corruption_quest = 7782

const corruption_goal = 13_987

const cleansing_spell = 41_170

/// A connection whose server's tool table holds these objectives, its character at level 45
/// of the Exile holding these quests, and the step of its entry.
fn with_tools(
  tools tools: List(Int),
  tables tables: store_tables.Tables,
  quests quests: List(store.QuestRow),
) {
  connection_support.entered_as_with_quests_in(
    settings: connection_state.Settings(
      ..connection_support.settings(),
      tables:,
      script_rows: objective.ScriptRows(
        ..objective.no_rows(),
        tools: set.from_list(tools),
      ),
    ),
    character: Character(
      ..connection_support.world_character(),
      level: 45,
      faction_id: 167,
    ),
    quests:,
  )
}

/// The 0x97 right-click of the unit, inside the client's 0x038C.
fn right_click(
  unit_id unit_id: Int,
  client_cast_id client_cast_id: Int,
) -> BitArray {
  let assert Ok(body) =
    cast_activate.encode(CastActivate(client_cast_id:, target_unit_id: unit_id))
    as "the message fits"
  connection_support.world_message(message_id: cast_activate.message_id, body:)
}

/// A Legal Documents target, Creature2 35889 (display 22798), as unit `unit_id`.
fn a_server_target(
  unit_id unit_id: Int,
) -> Event(ConnectionEvent(Message, Answer)) {
  appears_at_ten(
    unit_id:,
    creature_id: 35_889,
    display_info_id: 22_798,
    outfit_info_id: 0,
    hit_radius: 1.0,
  )
}

/// The frames about quests and buttons of the press of the spell at the unit, run to the end of
/// its cast.
fn pressed_goal(
  state state: game_connection.State,
  ms ms: Int,
  spell4_id spell4_id: Int,
  unit_id unit_id: Int,
  client_cast_id client_cast_id: Int,
) -> #(game_connection.State, List(#(Int, BitArray))) {
  pressed_and_kept(
    state:,
    ms:,
    press: press_at(spell4_id:, unit_id:, client_cast_id:),
    until_ms: ms + 4999,
    keeping: [0x07FC, 0x0361, 0x035C, 0x0176],
  )
}

/// The frames of the abandon of the quest that are about the button.
fn given_up(
  state state: game_connection.State,
  quest_id quest_id: Int,
) -> List(#(Int, BitArray)) {
  let assert Ok(body) = quest_abandon.encode(QuestAbandon(quest_id:))
    as "a quest id fits the message"
  let #(_, taken) =
    connection_support.read(
      state,
      connection_support.world_message(
        message_id: quest_abandon.message_id,
        body:,
      ),
    )
  quest_frames(frames: connection_support.written(taken:))
  |> list.filter(fn(pair) { pair.0 == 0x0176 })
}

pub fn the_button_of_a_named_goal_comes_counts_and_goes_test() -> Nil {
  use <- owned_test.run(30_000)
  use tables <- fixture_tables.changed(table: "Quest2", id: served_quest, with: [
    #("flags", Integer(0x8 + 0x4)),
  ])
  let served_button = fn(add) {
    button_of(spell4_id: served_spell, objective_id: served_goal, add:)
  }
  // Quest 7402: the accept gives the button, a press counts once for a unit, and giving the
  // quest up takes the button away.
  let #(state, _) =
    with_tools(tools: [served_goal], tables:, quests: [
      quest_support.known(served_quest, 5),
    ])
  let #(state, taken) =
    connection_support.read(state, accept(quest_id: served_quest))
  assert quest_frames(frames: connection_support.written(taken:))
    == [
      message_support.quest_state_frame(quest: served_quest, state: 1),
      served_button(1),
    ]
    as "opcode.0x35c 1, then opcode.0x176 {39619, kind 2, objective 13544, add}"
  let state = shown(state:, events: [a_server_target(unit_id: 40)])
  let #(state, first) =
    pressed_goal(
      state:,
      ms: 0,
      spell4_id: served_spell,
      unit_id: 40,
      client_cast_id: 7,
    )
  assert first == [progress_of(quest: served_quest, progress: 1)]
    as "one press counts one: opcode.0x361 {7402, 0, 1}, and row 166903 adds nothing"
  // Spell4 39619 has a cooldown of 6 s, so the second press comes after it.
  let #(state, again) =
    pressed_goal(
      state:,
      ms: 7000,
      spell4_id: served_spell,
      unit_id: 40,
      client_cast_id: 8,
    )
  let assert [#(0x07FC, refusal)] = again
    as "the same unit counts once: a refusal and nothing else"
  let assert Ok(refused) = spell_cast_refused.decode(refusal)
  assert refused.result == cast_result.PrereqTargetCast
    as "the spell's own Prerequisite 16870 refuses a unit that carries it"
  assert given_up(state:, quest_id: served_quest) == [served_button(0)]
    as "opcode.0x176 remove: a quest given up takes its button away"
  // The press that reaches the count takes the button away.
  let #(state, _) =
    with_tools(tools: [served_goal], tables:, quests: [
      quest_support.accepted(quest_id: served_quest, progress: [11]),
    ])
  let state = shown(state:, events: [a_server_target(unit_id: 40)])
  let #(_, last) =
    pressed_goal(
      state:,
      ms: 0,
      spell4_id: served_spell,
      unit_id: 40,
      client_cast_id: 7,
    )
  assert last
    == [
      progress_of(quest: served_quest, progress: 12),
      message_support.quest_state_frame(quest: served_quest, state: 2),
      served_button(0),
    ]
    as "opcode.0x361 12, 0x35c 2, then the 0x176 remove"
  // Quest 7782: no button while the checklist is closed behind the use of Creature2 40239.
  let cleansing_button = fn(add) {
    button_of(spell4_id: cleansing_spell, objective_id: corruption_goal, add:)
  }
  let #(state, entry) =
    with_tools(tools: [corruption_goal], tables:, quests: [
      quest_support.accepted(quest_id: corruption_quest, progress: [0, 0]),
    ])
  assert quest_frames(frames: connection_support.written(taken: entry))
    |> list.filter(fn(pair) { pair.0 == 0x0176 })
    == []
    as "no button before objective 14590 is done"
  let state =
    shown(state:, events: [
      connection_support.creature_appears(
        unit_id: 50,
        creature_id: 40_239,
        display_info_id: 25_465,
        outfit_info_id: 0,
        hit_radius: 1.0,
        place: vendor_support.ahead_of_the_player(hit_radius: 1.0, gap: 3.0),
        hostile_to: Hostile(exile: False, dominion: False),
      ),
      appears_at_ten(
        unit_id: 51,
        creature_id: 39_082,
        display_info_id: 27_975,
        outfit_info_id: 0,
        hit_radius: 1.0,
      ),
    ])
  let #(state, used) =
    pressed_and_kept(
      state:,
      ms: 0,
      press: right_click(unit_id: 50, client_cast_id: 3),
      until_ms: 5000,
      keeping: [0x07FC, 0x0361, 0x035C, 0x0176],
    )
  assert used
    == [
      message_support.quest_progress_frame(
        quest: corruption_quest,
        index: 0,
        progress: 1,
      ),
      cleansing_button(1),
    ]
    as "the use finishes objective 14590 and opens 13987: its button comes"
  let #(state, cleansed) =
    pressed_goal(
      state:,
      ms: 10_000,
      spell4_id: cleansing_spell,
      unit_id: 51,
      client_cast_id: 4,
    )
  assert cleansed
    == [
      message_support.quest_progress_frame(
        quest: corruption_quest,
        index: 1,
        progress: 1,
      ),
    ]
    as "opcode.0x361 {7782, 1, 1}: the unit's checklist index 0 sets bit 0"
  // The log as it is stored then: objective 14590 done (bit 0), 13987 at 1 of 8.
  let #(_, relogged) =
    with_tools(tools: [corruption_goal], tables:, quests: [
      quest_support.active(
        quest_id: corruption_quest,
        state: 1,
        placeholder: 0,
        tracked: False,
        done_mask: 1,
        progress: [1, 1],
      ),
    ])
  assert quest_frames(frames: connection_support.written(taken: relogged))
    |> list.filter(fn(pair) { pair.0 == 0x0176 })
    == [cleansing_button(1)]
    as "the button comes back at a login"
  assert given_up(state:, quest_id: corruption_quest) == [cleansing_button(0)]
    as "a quest given up takes its button away"
}

pub fn a_unit_gone_before_the_go_counts_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  use #(how, news) <- list.each([
    #("died", unit_news.Died),
    #("left the player's sight", unit_news.Removed),
  ])
  let #(state, _) =
    with_tools(tools: [served_goal], tables: fixture_tables.shared(), quests: [
      quest_support.accepted(quest_id: served_quest, progress: [0]),
    ])
  let state = shown(state:, events: [a_server_target(unit_id: 40)])
  let #(state, pressed) =
    connection_support.at(
      state:,
      ms: 0,
      event: OwnEvent(
        step.Read(press_at(
          spell4_id: served_spell,
          unit_id: 40,
          client_cast_id: 7,
        )),
      ),
    )
  let #(state, pending, before) =
    connection_support.casts_left(
      state:,
      pending: connection_support.cast_timers(steps: [pressed], ms: 0),
      until_ms: 50,
      steps: [pressed],
    )
  assert list.contains(
    list.flat_map(before, fn(taken) {
      list.map(connection_support.written(taken:), fn(frame) {
        frame.message_id
      })
    }),
    0x07FD,
  )
    as "the press is confirmed"
  assert pending != [] as "the cast of 100 ms is still to go at 50 ms"
  let #(state, _) =
    connection_support.at(
      state:,
      ms: 50,
      event: connection_support.news_sent_by_a_peer(unit_id: 40, news:),
    )
  let #(_, after) =
    connection_support.casts_run(state:, pending:, until_ms: 4000, steps: [])
  assert list.flat_map(after, fn(taken) { connection_support.written(taken:) })
    |> list.filter(fn(frame) { frame.message_id == 0x0361 })
    == []
    as {
      "neither the press nor row 166903 counts a unit that "
      <> how
      <> " before the go"
    }
}

pub fn the_button_of_goal_15042_casts_at_the_destroyer_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let destroyer_place =
    place_support.at(
      world_id: 1061,
      world_zone_id: 2313,
      x: -570.7,
      y: -966.7,
      z: -4366.9,
    )
  let reused =
    objective_units.reused(
      tables:,
      spawn_counts: dict.from_list([#(42_070, 1)]),
      placed_counts: dict.new(),
      touches: [],
      presses: dict.new(),
    )
  let settings =
    connection_state.Settings(
      ..connection_support.settings(),
      script_rows: objective.ScriptRows(
        ..objective.no_rows(),
        stored_places: content_support.stored_goal_places(tables:),
      ),
      reused_unit_objectives: reused,
    )
  // 150 m to the side of marker 33909, where nothing counts the goal.
  let #(state, _) =
    connection_support.entered_as_with_quests_in(
      settings:,
      character: Character(
        ..connection_support.world_character(),
        level: 50,
        place: Some(place_support.at(
          world_id: 1061,
          world_zone_id: 2313,
          x: -413.0,
          y: -906.1,
          z: -4362.3,
        )),
      ),
      quests: [quest_support.accepted(quest_id: 8357, progress: [0, 0])],
    )
  let #(state, moved) =
    connection_support.read(
      state,
      connection_support.moves_message([
        movement_command.Position(UnitPositionCommand(
          x: float32.to_bits(value: -560.7),
          y: float32.to_bits(value: -966.7),
          z: float32.to_bits(value: -4366.9),
          blends: 0,
        )),
      ]),
    )
  assert quest_frames(frames: connection_support.written(taken: moved))
    == [
      message_support.quest_progress_frame(quest: 8357, index: 0, progress: 1),
      button_of(spell4_id: 66_920, objective_id: 15_042, add: 1),
    ]
    as "beside the destroyer goal 15041 counts, and the button of goal 15042 comes"
  let state =
    shown(state:, events: [
      connection_support.creature_appears(
        unit_id: 40,
        creature_id: 42_070,
        display_info_id: 27_186,
        outfit_info_id: 0,
        hit_radius: 1.0,
        place: destroyer_place,
        hostile_to: Hostile(exile: True, dominion: True),
      ),
    ])
  // Two presses at the one destroyer, each run to its end.
  let cast = fn(state, ms, client_cast_id) {
    pressed_and_kept(
      state:,
      ms:,
      press: press_at(spell4_id: 66_920, unit_id: 40, client_cast_id:),
      until_ms: ms + 20_000,
      keeping: [0x07FC, 0x0361],
    )
  }
  let #(state, first) = cast(state, 0, 7)
  assert first
    == [
      message_support.quest_progress_frame(quest: 8357, index: 1, progress: 1),
    ]
    as "the press is not refused and counts one of the 75"
  let #(_, second) = cast(state, 30_000, 8)
  assert second
    == [
      message_support.quest_progress_frame(quest: 8357, index: 1, progress: 2),
    ]
    as "the same destroyer counts again"
}

/// Quest 5887's objective 9215: type 5, count 4, no pane. Its button is Spell4 31895
/// (castTime 1500, spellCoolDown 7500), cast on the caster, and Prerequisite 33691 lets a
/// player with quest 5887 or 5888 cast it.
const robot_quest = 5887

const robot_goal = 9215

const robot_spell = 31_895

fn robot_button(add add: Int) -> #(Int, BitArray) {
  button_of(spell4_id: robot_spell, objective_id: robot_goal, add:)
}

/// The press of the extractor robot's button, with no target, run for `until_ms`.
fn summoned(
  state state: game_connection.State,
  ms ms: Int,
  client_cast_id client_cast_id: Int,
) -> #(game_connection.State, List(#(Int, BitArray))) {
  pressed_goal(state:, ms:, spell4_id: robot_spell, unit_id: 0, client_cast_id:)
}

/// The results of the refusals the frames are, each for the extractor robot's spell.
fn refused_with(
  frames frames: List(#(Int, BitArray)),
) -> List(cast_result.CastResult) {
  list.map(frames, fn(frame) {
    let assert #(0x07FC, body) = frame as "opcode.0x7fc"
    let assert Ok(refused) = spell_cast_refused.decode(body)
    assert refused.spell4_id == robot_spell
    refused.result
  })
}

pub fn the_extractor_button_is_finished_on_the_wire_test() -> Nil {
  use <- owned_test.run(30_000)
  // The quest has no giver in the tests' world, so its flags hold the communicator bit 0x4
  // besides the row's 0x8.
  use tables <- fixture_tables.changed(table: "Quest2", id: robot_quest, with: [
    #("flags", Integer(0x8 + 0x4)),
  ])
  let #(state, _) =
    with_tools(tools: [robot_goal], tables:, quests: [
      quest_support.known(robot_quest, 5),
    ])
  let #(state, taken) =
    connection_support.read(state, accept(quest_id: robot_quest))
  assert quest_frames(frames: connection_support.written(taken:))
    == [
      message_support.quest_state_frame(quest: robot_quest, state: 1),
      robot_button(1),
    ]
    as "opcode.0x35c 1, then opcode.0x176 {31895, kind 2, objective 9215, add}"
  let state =
    list.fold([1, 2, 3], state, fn(state, count) {
      let #(state, frames) =
        summoned(state:, ms: count * 10_000, client_cast_id: count)
      assert frames == [progress_of(quest: robot_quest, progress: count)]
        as "opcode.0x361 {5887, 0, n}: a finished cast counts one"
      state
    })
  let #(_, last) = summoned(state:, ms: 40_000, client_cast_id: 4)
  assert last
    == [
      progress_of(quest: robot_quest, progress: 4),
      robot_button(0),
    ]
    as "opcode.0x361 {5887, 0, 4}, then opcode.0x176 {31895, 2, 9215, remove}; the hidden second slot waits for the samples"
}

pub fn a_press_of_the_extractor_button_that_does_not_finish_counts_nothing_test() -> Nil {
  use <- owned_test.run(30_000)
  let holding = fn(quests) {
    with_tools(tools: [robot_goal], tables: fixture_tables.shared(), quests:).0
  }
  let open = [
    quest_support.accepted(quest_id: robot_quest, progress: [0, 0, 0]),
  ]
  // Without the quest the client is given no button, so the press is refused 1
  // (`opcode.0x7fc`, 0x14039b340).
  let #(_, without) = summoned(state: holding([]), ms: 0, client_cast_id: 1)
  assert refused_with(frames: without) == [cast_result.UnableToCreateSpell]
    as "without the quest"
  // A press inside the spell's cooldown of 7,500 ms.
  let #(state, first) = summoned(state: holding(open), ms: 0, client_cast_id: 2)
  assert first == [progress_of(quest: robot_quest, progress: 1)]
    as "the base press counts one"
  let #(_, cooling) = summoned(state:, ms: 5000, client_cast_id: 3)
  assert refused_with(frames: cooling) == [cast_result.SpellCooldown]
    as "during the cooldown"
  // A cast the client cancels 500 ms into its 1,500 ms (`opcode.0x801`).
  let #(state, started) =
    connection_support.at(
      state: holding(open),
      ms: 0,
      event: OwnEvent(
        step.Read(press_at(
          spell4_id: robot_spell,
          unit_id: 0,
          client_cast_id: 4,
        )),
      ),
    )
  let assert Ok(confirmed) =
    connection_support.written(taken: started)
    |> list.find(fn(frame) {
      frame.message_id == spell_cast_confirmed.message_id
    })
    as "opcode.0x7fd: the press is confirmed"
  let assert Ok(confirmed) = spell_cast_confirmed.decode(confirmed.body)
  let #(state, cancelled) =
    connection_support.at(
      state:,
      ms: 500,
      event: OwnEvent(
        step.Read(connection_support.world_message(
          0x0801,
          cast_support.cancel_body(
            cast_id: confirmed.server_cast_id,
            reason: cast_result.SpellCancelled,
            bit: 1,
          ),
        )),
      ),
    )
  let #(state, run) =
    connection_support.casts_run(
      state:,
      pending: connection_support.cast_timers(
        steps: [started, cancelled],
        ms: 500,
      ),
      until_ms: 9000,
      steps: [cancelled],
    )
  assert list.flat_map(run, fn(taken) { connection_support.written(taken:) })
    |> list.filter(fn(frame) { frame.message_id == 0x0361 })
    == []
    as "a cancelled cast counts nothing"
  let #(_, next) = summoned(state:, ms: 20_000, client_cast_id: 5)
  assert next == [progress_of(quest: robot_quest, progress: 1)]
    as "the next cast that finishes is the first counted"
}

pub fn a_login_with_two_summons_keeps_the_count_and_the_button_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(state, entry) =
    with_tools(tools: [robot_goal], tables: fixture_tables.shared(), quests: [
      quest_support.accepted(quest_id: robot_quest, progress: [2, 0, 0]),
    ])
  assert quest_frames(frames: connection_support.written(taken: entry))
    |> list.filter(fn(pair) { pair.0 == 0x0176 })
    == [robot_button(1)]
    as "the button comes back at a login"
  let #(_, third) = summoned(state:, ms: 0, client_cast_id: 1)
  assert third == [progress_of(quest: robot_quest, progress: 3)]
    as "the count of 2 is kept: the next summon is the third"
}

/// Quest2 8604's objective 15363 (type 11, count 8), its tool Spell4 43164 (castTime 2000,
/// range 15.0, TargetCast Prerequisite 17071: health at 50 % or less and not under 43164),
/// and its creature.
const plan_quest = 8604

const plan_goal = 15_363

const reboot_spell = 43_164

/// A Defiled Protector (Creature2 41884: display 28909) as unit 40, told a maximum health of
/// 100 (property 7) and a health of 50.
fn wounded_protector(
  state state: game_connection.State,
) -> game_connection.State {
  let bits = float32.to_bits(100.0)
  shown(state:, events: [
    appears_at_ten(
      unit_id: 40,
      creature_id: 41_884,
      display_info_id: 28_909,
      outfit_info_id: 0,
      hit_radius: 1.0,
    ),
    connection_support.news_sent_by_a_peer(
      unit_id: 40,
      news: unit_news.PropertiesChanged(properties: [
        UnitProperty(property_id: 7, base: bits, value: bits),
      ]),
    ),
    connection_support.news_sent_by_a_peer(
      unit_id: 40,
      news: unit_news.Health(health: 50, dead: False),
    ),
  ])
}

pub fn a_wounded_unit_takes_its_tool_once_until_it_is_removed_test() -> Nil {
  use <- owned_test.run(20_000)
  // The server counts a stand of objective 15363 again: 2 stands for a count of 8.
  let settings =
    connection_state.Settings(
      ..connection_support.settings(),
      reused_unit_objectives: set.from_list([plan_goal]),
    )
  let #(state, _) =
    connection_support.entered_as_with_quests_in(
      settings:,
      character: Character(
        ..connection_support.world_character(),
        level: 49,
        faction_id: 167,
      ),
      quests: [quest_support.accepted(quest_id: plan_quest, progress: [0])],
    )
  let #(state, first) =
    pressed_tool(
      state: wounded_protector(state:),
      spell4_id: reboot_spell,
      ms: 0,
      unit_id: 40,
      client_cast_id: 7,
    )
  assert first == [progress_of(quest: plan_quest, progress: 1)]
    as "opcode.0x361 {8604, 0, 1}: 50 % is accepted and the go counts"
  let #(state, again) =
    pressed_tool(
      state:,
      spell4_id: reboot_spell,
      ms: 5000,
      unit_id: 40,
      client_cast_id: 8,
    )
  let assert [#(0x07FC, refusal)] = again
    as "opcode.0x7fc alone: the unit is already under Spell4 43164, so it counts nothing"
  let assert Ok(refused) = spell_cast_refused.decode(refusal)
  assert refused.client_cast_id == 8
    && cast_result.to_value(refused.result) == 281
    as "opcode.0x7fc {8, 43164, 281}: Prerequisite 17071's second condition"
  // The unit dies, its body is removed, and it respawns under the same unit id.
  let state =
    shown(state:, events: [
      connection_support.news_sent_by_a_peer(unit_id: 40, news: unit_news.Died),
      connection_support.news_sent_by_a_peer(
        unit_id: 40,
        news: unit_news.Removed,
      ),
    ])
  let #(_, respawned) =
    pressed_tool(
      state: wounded_protector(state:),
      spell4_id: reboot_spell,
      ms: 10_000,
      unit_id: 40,
      client_cast_id: 9,
    )
  assert respawned == [progress_of(quest: plan_quest, progress: 2)]
    as "opcode.0x361 {8604, 0, 2}: the body that respawns holds no Spell4 43164"
}
