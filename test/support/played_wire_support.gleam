//// One player of a side on the whole server, over a real socket, a real database and the
//// content load on the driven clock: entered at a place holding its quests, then moved,
//// fought with, handed in from and read. Every wait is for bytes the server writes.

import bots/bot_frames
import bots/fight_bot
import bots/game_client
import bots/quest_bot
import bots/silence
import data/world/terrain_support
import genesis_prime
import genesis_prime/data/message/quest_objective_progress
import genesis_prime/data/message/quest_state
import genesis_prime/data/message/unit_create_creature.{type UnitCreateCreature}
import genesis_prime/data/message/unit_create_static.{type UnitCreateStatic}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/quest/quest_row
import gleam/float
import gleam/function
import gleam/int
import gleam/list
import pog
import support/character_support
import support/character_tables
import support/content_support
import support/database_support
import support/driven_time
import support/game_wire_support
import support/login_support

/// A connection in play, and the bytes read beyond what was decoded.
pub type Play {
  Play(
    time: driven_time.Time,
    game: game_client.Game,
    have: BitArray,
    /// Every frame read since the player last entered a world.
    seen: List(Frame),
    player: Int,
    character: Int,
    cast_id: Int,
  )
}

/// Who plays and what the server holds for it: a character of the Faction2 and level, which
/// holds `held` with nothing done and has completed `completed`, saved at the place. The
/// server holds the place files `places`, and `stands` are statements on its content tables.
pub type Setup {
  Setup(
    name: String,
    faction: Int,
    level: Int,
    held: List(Int),
    completed: List(Int),
    world_id: Int,
    world_zone_id: Int,
    position: #(Float, Float, Float),
    places: List(String),
    stands: List(String),
  )
}

/// The player entered, and the server it plays on.
pub fn entered(
  tables tables: table_store.Tables,
  setup setup: Setup,
) -> #(Play, login_support.Started) {
  let time = driven_time.new()
  let recorded =
    list.append(
      genesis_prime.load_migrations(),
      list.filter(genesis_prime.load_places(), fn(one) {
        list.any(setup.places, fn(place) { one.name == "place/" <> place })
      }),
    )
  let started =
    login_support.start_holding(
      time:,
      recorded:,
      change: game_wire_support.with_database_filled(
        fill: fn(_db, database) { filled(database:, setup:) },
        recorded:,
        content: character_tables.content_over(tables:),
        terrain: terrain_support.flat_reader(),
        adjusted: game_wire_support.game_adjusted(
          tables:,
          tutorial: True,
          numbers: function.identity,
          game: function.identity,
        ),
      ),
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: setup.name,
      class_id: 4,
      level: setup.level,
    )
  let assert Ok(_) =
    pog.query(
      "update character set faction_id = $2, race_id = 1 where character_id = $1",
    )
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(setup.faction))
    |> pog.execute(pool)
    as "the character is of the side asked"
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: setup.world_id,
    world_zone_id: setup.world_zone_id,
    position: setup.position,
  )
  list.each(setup.held, fn(quest_id) {
    let assert Ok(quest) = quest_row.quest_of(tables:, id: quest_id)
      as "the held quest has its rows"
    // One progress value for each objective, as the login asks.
    let nothing_done =
      pog.array(pog.int, list.map(quest.objectives, fn(_) { 0 }))
    let assert Ok(_) =
      pog.query(
        "insert into character_quest (character_id, quest_id, state, placeholder_objective_id, tracked, done_mask, progress, quest_ms_left, objective_ms_left, kill_mask, used_objective, used_spawn) values ($1, $2, 1, 0, true, 0, $3, 0, $4, '{0,0,0,0,0,0}', '{}', '{}')",
      )
      |> pog.parameter(pog.int(character))
      |> pog.parameter(pog.int(quest_id))
      |> pog.parameter(nothing_done)
      |> pog.parameter(nothing_done)
      |> pog.execute(pool)
      as "the quest is held"
  })
  list.each(setup.completed, fn(quest_id) {
    let assert Ok(_) =
      pog.query(
        "insert into character_quest (character_id, quest_id, state, completed_at) values ($1, $2, 3, 'epoch')",
      )
      |> pog.parameter(pog.int(character))
      |> pog.parameter(pog.int(quest_id))
      |> pog.execute(pool)
      as "the quest is completed"
  })
  game_wire_support.send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: game_client.entry_ended)
  let #(settled, have) = game_wire_support.read_settled(time:, game:, have:)
  let seen = list.append(entry, settled)
  let player = game_client.unit_create_player_in(frames: seen).unit_id
  #(Play(time:, game:, have:, seen:, player:, character:, cast_id: 1), started)
}

/// The statement that stands one unit of a Creature2 row on a server's content tables, as
/// a `Setup` takes it. `prop` is the map object the unit is bound to, 0 for none.
pub fn stand(
  entity_type entity_type: Int,
  creature creature: Int,
  world world: Int,
  area area: Int,
  at at: #(Float, Float, Float),
  display display: Int,
  outfit outfit: Int,
  faction faction: Int,
  prop prop: Int,
) -> String {
  "insert into content.spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, facing_guess) values ('server_choice', "
  <> int.to_string(entity_type)
  <> ", "
  <> int.to_string(creature)
  <> ", "
  <> int.to_string(world)
  <> ", "
  <> int.to_string(area)
  <> ", "
  <> float.to_string(at.0)
  <> ", "
  <> float.to_string(at.1)
  <> ", "
  <> float.to_string(at.2)
  <> ", 0, 0, 0, "
  <> int.to_string(display)
  <> ", "
  <> int.to_string(outfit)
  <> ", "
  <> int.to_string(faction)
  <> ", "
  <> int.to_string(faction)
  <> ", "
  <> int.to_string(prop)
  <> ", 0, false)"
}

fn filled(database database: String, setup setup: Setup) -> Nil {
  list.each(setup.places, fn(place) {
    let assert Ok(_) =
      database_support.migrate(
        with: database_support.settings(),
        database:,
        arguments: ["--place", place],
      )
      as "the place file applies"
  })
  list.each(setup.stands, content_support.change(database:, sql: _))
}

/// What `quest_bot` reads with, on the driven clock.
pub fn reading(time: driven_time.Time) -> quest_bot.Reading {
  fn(game, have) { game_wire_support.read_settled(time:, game:, have:) }
}

/// The play after what the server has written by now.
pub fn read_on(play: Play) -> Play {
  let #(frames, have) =
    game_wire_support.read_settled(
      time: play.time,
      game: play.game,
      have: play.have,
    )
  Play(..play, have:, seen: list.append(play.seen, frames))
}

/// The client's move to the place, and what the server wrote for it.
pub fn moved(
  play: Play,
  to: #(Float, Float, Float),
  clock: Int,
) -> #(Play, List(Frame)) {
  game_client.move_to(game: play.game, clock:, x: to.0, y: to.1, z: to.2)
  let #(frames, have) =
    game_wire_support.read_settled(
      time: play.time,
      game: play.game,
      have: play.have,
    )
  #(Play(..play, have:, seen: list.append(play.seen, frames)), frames)
}

/// The player, 12 m or so from the stand at `at`, turns to it and presses until the
/// creature of the stand dies.
pub fn killed(
  play: Play,
  creature: Int,
  at: #(Float, Float, Float),
  clock: Int,
) -> #(Play, List(Frame)) {
  let assert Ok(target) = standing(play.seen, creature, at)
    as { "Creature2 " <> int.to_string(creature) <> " is in sight" }
  struck_dead(play, target.unit_id, at, clock)
}

/// The player, 12 m or so from the unit that stands at `at`, turns to it and presses until it
/// dies.
pub fn struck_dead(
  play: Play,
  unit_id: Int,
  at: #(Float, Float, Float),
  clock: Int,
) -> #(Play, List(Frame)) {
  game_client.face(
    game: play.game,
    yaw: game_client.yaw_toward(from: #(at.0, at.2 +. 12.0), target: #(
      at.0,
      at.2,
    )),
    clock:,
  )
  let #(turned, have) =
    game_wire_support.read_settled(
      time: play.time,
      game: play.game,
      have: play.have,
    )
  let assert Ok(#(fight, have)) =
    fight_bot.presses_until_the_target_dies(
      ability: fight_bot.paralytic_surge,
      aim: fn(_) { Nil },
      reading: reading(play.time),
      advance: driven_time.advance(time: play.time, ms: _),
      recharge_ms: 0,
      game: play.game,
      have:,
      caster: play.player,
      target: unit_id,
      cast_id: play.cast_id,
      seen: [],
      silence: silence.Final,
    )
    as { "the player kills unit " <> int.to_string(unit_id) }
  // The global cooldown of the last press runs out.
  driven_time.advance(time: play.time, ms: 2000)
  let #(after, have) =
    game_wire_support.read_settled(time: play.time, game: play.game, have:)
  let frames = list.flatten([turned, fight, after])
  #(
    Play(
      ..play,
      have:,
      seen: list.append(play.seen, frames),
      cast_id: play.cast_id + 100,
    ),
    frames,
  )
}

/// The unit of the creature that was created within 1 m of the stand, across the floor.
pub fn standing(
  frames: List(Frame),
  creature: Int,
  at: #(Float, Float, Float),
) -> Result(UnitCreateCreature, Nil) {
  game_client.creatures_created_in(frames:)
  |> list.find(fn(unit) {
    let place = game_client.placed_by_tail(tail: unit.tail)
    unit.creature_id == creature
    && float.absolute_value(place.0 -. at.0) <. 1.0
    && float.absolute_value(place.2 -. at.2) <. 1.0
  })
}

/// The quest handed in over the communicator.
pub fn handed_in(play: Play, quest_id: Int) -> Play {
  turned_in(play, quest_id, reward_id: 0, by_communicator: True)
}

/// The quest handed in to the creature that receives it, which stands by the player, with the
/// choice of the Quest2Reward row of `reward_id`, 0 for a quest with no choice rows.
pub fn handed_in_at(
  play: Play,
  quest_id: Int,
  reward_id reward_id: Int,
) -> Play {
  turned_in(play, quest_id, reward_id:, by_communicator: False)
}

fn turned_in(
  play: Play,
  quest_id: Int,
  reward_id reward_id: Int,
  by_communicator by_communicator: Bool,
) -> Play {
  let #(answer, have) =
    quest_bot.turn_in_settled(
      game: play.game,
      have: play.have,
      read: reading(play.time),
      quest_id:,
      reward_id:,
      by_communicator:,
    )
  assert told_state(answer.frames, quest_id, 3)
    as { "Quest2 " <> int.to_string(quest_id) <> " is handed in" }
  Play(..play, have:, seen: list.append(play.seen, answer.frames))
}

/// Whether the frames tell the quest in the state.
pub fn told_state(frames: List(Frame), quest_id: Int, state: Int) -> Bool {
  bot_frames.decoded(frames, quest_state.message_id, quest_state.decode)
  |> list.any(fn(told) { told.quest_id == quest_id && told.state == state })
}

/// The objective indexes of the quest the frames tell progress of, in order.
pub fn progress_of(frames: List(Frame), quest_id: Int) -> List(Int) {
  list.map(progress_in(frames, quest_id), fn(told) { told.0 })
}

/// The objective index and the progress of each 0x361 of the quest among the frames.
pub fn progress_in(frames: List(Frame), quest_id: Int) -> List(#(Int, Int)) {
  bot_frames.decoded(
    frames,
    quest_objective_progress.message_id,
    quest_objective_progress.decode,
  )
  |> list.filter(fn(told) { told.quest_id == quest_id })
  |> list.map(fn(told) { #(told.objective_index, told.progress) })
}

/// What the server wrote for a use of the unit and for the 2 s of its cast.
pub fn used(
  play: Play,
  unit_id: Int,
  client_cast_id: Int,
) -> #(List(Frame), Play) {
  let #(pressed, have) =
    quest_bot.activate(
      game: play.game,
      have: play.have,
      read: reading(play.time),
      client_cast_id:,
      unit_id:,
    )
  let assert [_] = pressed.confirmed as "the server takes the press"
  driven_time.advance(time: play.time, ms: 2000)
  let #(cast, have) =
    game_wire_support.read_settled(time: play.time, game: play.game, have:)
  #(list.append(pressed.frames, cast), Play(..play, have:))
}

/// The static units of the creature the frames create.
pub fn statics(frames: List(Frame), creature: Int) -> List(UnitCreateStatic) {
  game_wire_support.creates(frames:, decode: unit_create_static.decode)
  |> list.filter(fn(unit) { unit.creature_id == creature })
}

/// The static unit among these created within 1 m of the place, across the floor.
pub fn static_at(
  units: List(UnitCreateStatic),
  place: #(Float, Float, Float),
) -> Result(UnitCreateStatic, Nil) {
  list.find(units, fn(unit) {
    let stood = game_client.placed_by_tail(tail: unit.tail)
    float.absolute_value(stood.0 -. place.0) <. 1.0
    && float.absolute_value(stood.2 -. place.2) <. 1.0
  })
}
