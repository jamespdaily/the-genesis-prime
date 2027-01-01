//// Quest 7759 "Tresayne's Late Arrival" on a running game connection, from the accept to
//// the hand-in, with the shards this server's stored places and rows start. Expected values
//// come from these places.
//// - `support/touch_support`: the quest's goals and creatures.
//// - `opcode.0x361`: quest id (15 bits), objective index (32) and progress (32).
//// - `opcode.0x35c`: quest id (15), state (32) and objective id (32); state 1 is Accepted,
////   2 Achieved and 3 Completed.
//// - `0x1406115a0`: a checklist's progress is a mask of the bits done, so the three of
////   objective 18011 are 7.
//// - Creature2 38401 gives and receives the quest, at its stored place; the charger 58866
////   stands at the world database's place and casts spell 1817 for 2,000 ms.

import bots/game_client
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/standing_creature
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/cast_activate.{CastActivate}
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/quest_accept.{QuestAccept}
import genesis_prime/data/message/quest_turn_in.{QuestTurnIn} as quest_turn_in_message
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/exchange.{FromStore} as _
import genesis_prime/platform/step/step.{type ConnectionStep}
import genesis_prime/platform/store/store.{Character}
import genesis_prime/shared/creature/creature_combat
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/unit/exchange.{type Request}
import gleam/list
import gleam/option.{Some}
import gleam/set
import support/character_tables
import support/database_support
import support/game_connection_support as connection_support
import support/message_support
import support/touch_support
import tools/owned_test

const caretaker = 38_401

const caretaker_unit = 40

const charger_unit = 41

fn caretakers_place() -> Place {
  touch_support.at(x: 1521.607, y: -672.32, z: -3609.647)
}

/// The tests' settings with the goals and the sets the load derives from the stored rows.
fn settings(database: String) -> connection_state.Settings {
  let tables = character_tables.content_tables()
  let goals =
    standing_creature.touch_goals(
      rows: touch_support.standing_rows(database:),
      tables:,
    )
  connection_state.Settings(
    ..connection_support.settings(),
    touch_goals: goals,
    script_rows: objective.ScriptRows(
      ..objective.no_rows(),
      touches: goals,
      uncountable_hidden: objective.uncountable_hidden(
        tables:,
        standing: set.from_list([
          touch_support.shard,
          touch_support.charger,
          touch_support.capacitor,
        ]),
        touches: goals,
      ),
    ),
  )
}

/// The connection after it sees this creature as this unit at the place, hostile to nobody.
fn seeing(
  state state: game_connection.State,
  unit unit: Int,
  creature creature: Int,
  place place: Place,
) -> game_connection.State {
  connection_support.feed(
    state:,
    event: connection_support.creature_appears(
      unit_id: unit,
      creature_id: creature,
      display_info_id: 25_000,
      outfit_info_id: 0,
      hit_radius: 1.0,
      place:,
      hostile_to: creature_combat.Hostile(exile: False, dominion: False),
    ),
  ).0
}

/// A run of the connection: its state, the ms it is at and every step so far.
type Run {
  Run(
    state: game_connection.State,
    ms: Int,
    steps: List(ConnectionStep(Request)),
  )
}

/// The client's bytes read a second after the last.
fn read(run: Run, bytes: BitArray) -> Run {
  let ms = run.ms + 1000
  let #(state, taken) =
    connection_support.at(
      state: run.state,
      ms:,
      event: step.OwnEvent(step.Read(bytes)),
    )
  Run(state:, ms:, steps: list.append(run.steps, [taken]))
}

/// The client's move to the place.
fn moved(run: Run, x: Float, y: Float, z: Float) -> Run {
  read(
    run,
    connection_support.moves_message([
      game_client.position_command(x:, y:, z:),
    ]),
  )
}

/// The casts the last step started run to their end.
fn casts(run: Run) -> Run {
  let assert Ok(last) = list.last(run.steps) as "a step was taken"
  let #(state, steps) =
    connection_support.casts_run(
      state: run.state,
      pending: connection_support.cast_timers(steps: [last], ms: run.ms),
      until_ms: run.ms + 5000,
      steps: [],
    )
  Run(state:, ms: run.ms + 5000, steps: list.append(run.steps, steps))
}

/// The quest frames of the run after its first `from` steps.
fn quest_frames(run: Run, from: Int) -> List(#(Int, BitArray)) {
  list.drop(run.steps, from)
  |> list.flat_map(fn(taken) { connection_support.written_pairs(taken:) })
  |> list.filter(fn(frame) { frame.0 == 0x0361 || frame.0 == 0x035C })
}

fn progress(index: Int, progress: Int) -> #(Int, BitArray) {
  message_support.quest_progress_frame(
    quest: touch_support.quest,
    index:,
    progress:,
  )
}

fn state(state: Int) -> #(Int, BitArray) {
  #(
    0x035C,
    message_support.packed([#(15, touch_support.quest), #(32, state), #(32, 0)]),
  )
}

pub fn tresaynes_late_arrival_is_finished_on_the_wire_test() -> Nil {
  use <- owned_test.run(60_000)
  let database =
    database_support.new_database_with_places(on: database_support.shared())
  let shards =
    touch_support.started(database:, tables: character_tables.content_tables())
  assert list.length(shards) == 5 as "the five stored shards start"
  let #(state_, _) =
    connection_support.entered_under(
      settings: settings(database),
      character: Character(
        ..connection_support.world_character(),
        level: 40,
        place: Some(caretakers_place()),
      ),
      quests: [],
    )
  let state_ =
    seeing(
      state: state_,
      unit: caretaker_unit,
      creature: caretaker,
      place: caretakers_place(),
    )
    |> seeing(
      unit: charger_unit,
      creature: touch_support.charger,
      place: touch_support.at(x: 1437.323, y: -685.33, z: -3466.234),
    )
  let state_ =
    list.index_fold(shards, state_, fn(state_, shard: creature_spawn.Spawn, n) {
      seeing(
        state: state_,
        unit: 50 + n,
        creature: touch_support.shard,
        place: shard.place,
      )
    })
  let run = Run(state: state_, ms: 0, steps: [])

  let assert Ok(accept) =
    quest_accept.encode(QuestAccept(
      item: ItemPlace(location: 300, bag_index: 4_294_967_295),
      quest_id: touch_support.quest,
    ))
    as "the dialog's accept fits the message"
  let run =
    read(
      run,
      connection_support.world_message(
        message_id: quest_accept.message_id,
        body: accept,
      ),
    )
  assert quest_frames(run, 0) == [state(1)] as "the quest is accepted"

  let seen = list.length(run.steps)
  let assert Ok(press) =
    cast_activate.encode(CastActivate(
      client_cast_id: 9,
      target_unit_id: charger_unit,
    ))
    as "the message fits"
  let run =
    moved(run, 1435.3, -685.33, -3466.234)
    |> read(connection_support.world_message(
      message_id: cast_activate.message_id,
      body: press,
    ))
    |> casts
  assert quest_frames(run, seen) == [progress(0, 1)] as "the charger is pressed"

  let seen = list.length(run.steps)
  let run =
    list.fold(shards, run, fn(run, shard: creature_spawn.Spawn) {
      let x = start_place.x(shard.place)
      let y = start_place.y(shard.place)
      let z = start_place.z(shard.place)
      moved(run, x, y +. 10.0, z) |> moved(x, y, z)
    })
  assert quest_frames(run, seen)
    == [
      progress(1, 1),
      progress(1, 2),
      progress(1, 3),
      progress(1, 4),
      progress(1, 5),
      progress(2, 7),
      state(2),
    ]
    as "each shard counts, and the fifth finishes the quest's goals"

  let seen = list.length(run.steps)
  let assert Ok(turn_in) =
    quest_turn_in_message.encode(QuestTurnIn(
      quest_id: touch_support.quest,
      reward_id: 0,
      by_communicator: 0,
    ))
    as "the message fits"
  let run =
    moved(run, 1521.607, -672.32, -3609.647)
    |> read(connection_support.world_message(
      message_id: quest_turn_in_message.message_id,
      body: turn_in,
    ))
  // The turn-in asks the store; the frames follow its answer.
  let assert Ok(asked) = list.last(run.steps) as "a step was taken"
  let #(_, answered) =
    connection_support.answer(
      state: run.state,
      taken: asked,
      outcome: step.Answer(
        FromStore(
          store.ForItems(
            store.TurnedIn(credits: 0, made: [], account_currencies: []),
          ),
        ),
      ),
    )
  let run = Run(..run, steps: list.append(run.steps, [answered]))
  assert list.contains(quest_frames(run, seen), state(3))
    as "the Caretaker takes the quest"
}
