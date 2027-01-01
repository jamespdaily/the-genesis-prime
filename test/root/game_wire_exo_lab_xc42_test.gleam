//// Exo-Lab XC42 on the whole server, over real sockets, a real database, the content load
//// and the lab's place file: the press of the floor in Flamedancer Enclave, the goals of
//// "The Cult of the Cube" inside, and "Defenders of the Cube". Expected values come from these
//// places.
//// - Creature2 36236 (Unstable Ground), a door that casts Spell4 64956 (2 s); its stand in
////   World 1061 is the world database's spawn row 36015.
//// - World 1833: WorldLocation2 29589 the landing (WorldZone 4240), 29590 a point of the
////   centre hall (WorldZone 4238).
//// - Quest2 7375 and 8551 (goals 13656 and 15226: zone 1978), 7376 and 7377 (find her, catch
////   up, defeat Kevo 36265, the Cube's fate), each handed in over the communicator (flag 8).
//// - Quest2 7384, given by the Augmented Human (Creature2 36606): 8 kills of TargetGroup
////   4491, handed in over the communicator (flag 8).
//// - Quest state 1 is Accepted, 2 Achieved and 3 Completed.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/fight_bot
import bots/game_client
import bots/quest_bot
import bots/silence
import data/world/terrain_support
import genesis_prime
import genesis_prime/data/message/enter_world
import genesis_prime/data/message/quest_objective_progress
import genesis_prime/data/message/quest_state
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/data/message/unit_create_creature.{type UnitCreateCreature}
import genesis_prime/data/message/unit_create_door
import genesis_prime/data/message/unit_create_static
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place
import genesis_prime/platform/socket/frame.{type Frame}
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
import support/game_wire_support.{read_settled, send_play}
import support/login_support
import support/quest_plan_support
import tools/owned_test
import unitest

const exile = 167

const dominion = 166

const unstable_ground = 36_236

const kevo = 36_265

const augmented_human = 36_606

/// The floor's stand (the world database's spawn 36015).
const floor = #(2227.677, -868.4747, 3765.562)

/// A side's two quests of the way in.
type Side {
  Side(faction: Int, name: String, find: Int, race: Int)
}

/// A connection in play, and the bytes read beyond what was decoded.
type Play {
  Play(
    time: driven_time.Time,
    game: game_client.Game,
    have: BitArray,
    /// Every frame read since the player last entered a world.
    seen: List(Frame),
    player: Int,
    cast_id: Int,
  )
}

// Whole server: the press, the change of world, the goals by place and by kill and the two hand-ins cross the unit, the character, two maps and the store
pub fn the_cult_of_the_cube_is_played_to_its_end_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use tables <- game_wire_support.on_rows_with_a_paralytic_surge_that_kills
  list.each(
    [
      Side(faction: exile, name: "Cube Seeker", find: 7375, race: 7376),
      Side(faction: dominion, name: "Cube Hunter", find: 8551, race: 7377),
    ],
    cube_played(_, tables),
  )
}

fn cube_played(side: Side, tables: table_store.Tables) -> Nil {
  let #(play, started) =
    entered(
      tables:,
      name: side.name,
      faction: side.faction,
      held: [side.find],
      world_id: 1061,
      world_zone_id: 1948,
      position: #(floor.0 +. 2.5, floor.1, floor.2),
    )
  let assert [ground] =
    game_wire_support.creates(
      frames: play.seen,
      decode: unit_create_door.decode,
    )
    |> list.filter(fn(door) { door.creature_id == unstable_ground })
    as "the floor is in sight"

  // The press: the 2 s cast, then the departure's timer.
  let #(pressed, have) =
    quest_bot.activate(
      game: play.game,
      have: play.have,
      read: reading(play.time),
      client_cast_id: 1,
      unit_id: ground.unit_id,
    )
  let assert [_] = pressed.confirmed as "the server takes the press"
  driven_time.advance(time: play.time, ms: 2000)
  let #(cast, have) = read_settled(time: play.time, game: play.game, have:)
  driven_time.advance(time: play.time, ms: 1)
  let #(left, have) = read_settled(time: play.time, game: play.game, have:)
  let arrived = list.append(cast, left)
  let assert [change] = game_wire_support.of_id(arrived, enter_world.message_id)
    as "the player changes world once"
  let assert Ok(change) = enter_world.decode(change.body)
  assert change.world_id == 1833
  let own = game_client.unit_create_player_in(frames: arrived)
  let landing = quest_plan_support.place_of(29_589)
  assert game_wire_support.is_near(
    left: game_client.placed_by_tail(tail: own.tail),
    right: #(
      start_place.x(landing),
      start_place.y(landing),
      start_place.z(landing),
    ),
  )
    as "the player stands at the landing"
  // The client says its terrain is loaded, then names the zone it stands in.
  let assert Ok(loaded) =
    terrain_loaded.encode(TerrainLoaded(world_zone_id: 4240))
    as "the 0x00F2 encodes"
  game_client.send_world(
    game: play.game,
    message_id: terrain_loaded.message_id,
    body: loaded,
  )
  game_client.report_zone(game: play.game, old: 1948, new: 4240)
  let play =
    read_on(
      Play(..play, have:, seen: arrived, player: own.unit_id, cast_id: 10),
    )
  assert told_state(play.seen, side.find, 2)
    as "the goal to find the hiding place counts on arrival"

  // The first hand-in, and the next quest over the communicator.
  let play = handed_in(play, side.find)
  // The client rings the call itself and mentions the quest before the player takes it.
  let #(_, have) =
    quest_bot.mention(
      game: play.game,
      have: play.have,
      read: reading(play.time),
      quest_id: side.race,
    )
  let #(accepted, have) =
    quest_bot.accept(
      game: play.game,
      have:,
      read: reading(play.time),
      quest_id: side.race,
    )
  let play = Play(..play, have:, seen: list.append(play.seen, accepted.frames))
  assert told_state(accepted.frames, side.race, 1) as "the next quest is taken"

  // The centre hall, then the north room, 12 m from Kevo.
  let #(play, in_hall) = moved(play, #(62.17, -7.76, 120.25), 2000)
  assert progress_of(in_hall, side.race) == [0] as "Zin is located in the hall"
  let #(play, in_north) = moved(play, #(18.0, -0.08, 2.0), 3000)
  assert progress_of(in_north, side.race) == [1]
    as "Zin is caught up with in the north room"

  let #(play, fought) = killed(play, kevo, #(18.0, -0.08, -10.0), 4000)
  assert list.contains(progress_of(fought, side.race), 2)
    as "Kevo's death counts"
  assert told_state(fought, side.race, 2) as "the quest is Achieved"
  let play = handed_in(play, side.race)
  game_client.close(play.game)
  login_support.stop(started)
}

// Whole server: the object's talk, eight kills counted by the character and the hand-in cross the unit, the map and the store
pub fn defenders_of_the_cube_is_taken_in_the_lab_and_handed_in_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  use tables <- game_wire_support.on_rows_with_a_paralytic_surge_that_kills
  let #(play, started) =
    entered(
      tables:,
      name: "Cube Defender",
      faction: exile,
      held: [],
      world_id: 1833,
      world_zone_id: 4237,
      position: #(122.0, -9.55, 190.0),
    )
  let assert [human] =
    game_wire_support.creates(
      frames: play.seen,
      decode: unit_create_static.decode,
    )
    |> list.filter(fn(object) { object.creature_id == augmented_human })
    as "the Augmented Human is in sight"
  let #(dialog, have) =
    quest_bot.talk(
      game: play.game,
      have: play.have,
      read: reading(play.time),
      unit_id: human.unit_id,
    )
  assert dialog.dialogs != [] as "the Augmented Human opens a dialog"
  let #(accepted, have) =
    quest_bot.accept(
      game: play.game,
      have:,
      read: reading(play.time),
      quest_id: 7384,
    )
  assert told_state(accepted.frames, 7384, 1) as "the quest is taken in the lab"
  let play = Play(..play, have:)

  // The eight constructs of the centre hall.
  let #(play, frames) =
    [
      #(35_924, #(16.0, -0.85, 135.0)),
      #(35_925, #(-20.0, -0.85, 123.0)),
      #(35_925, #(-15.0, -0.85, 120.0)),
      #(35_927, #(44.0, -3.16, 120.0)),
      #(35_927, #(50.0, -4.68, 126.0)),
      #(35_927, #(22.0, -0.85, 82.0)),
      #(35_927, #(11.0, -0.85, 90.0)),
      #(35_926, #(-22.0, -0.53, 115.0)),
    ]
    |> list.index_fold(#(play, []), fn(done, stand, index) {
      let #(play, frames) = done
      let #(creature, at) = stand
      let clock = 1000 * { index + 2 }
      let #(play, _) = moved(play, #(at.0, at.1, at.2 +. 12.0), clock)
      let #(play, fought) = killed(play, creature, at, clock + 500)
      #(play, list.append(frames, fought))
    })
  assert list.length(progress_of(frames, 7384)) == 8
    as "each of the eight kills counts"
  assert told_state(frames, 7384, 2) as "the quest is Achieved"
  let play = handed_in(play, 7384)
  game_client.close(play.game)
  login_support.stop(started)
}

fn reading(time: driven_time.Time) -> quest_bot.Reading {
  fn(game, have) { read_settled(time:, game:, have:) }
}

/// A level 45 player of the faction who holds the quests with nothing done, entered at the
/// place, on a server that holds the lab's place file and the floor's stand.
fn entered(
  tables tables: table_store.Tables,
  name name: String,
  faction faction: Int,
  held held: List(Int),
  world_id world_id: Int,
  world_zone_id world_zone_id: Int,
  position position: #(Float, Float, Float),
) -> #(Play, login_support.Started) {
  let time = driven_time.new()
  let place = "place/exo_lab_xc42"
  let recorded =
    list.append(
      genesis_prime.load_migrations(),
      list.filter(genesis_prime.load_places(), fn(one) { one.name == place }),
    )
  let started =
    login_support.start_holding(
      time:,
      recorded:,
      change: game_wire_support.with_database_filled(
        fill: fn(_db, database) { filled(database) },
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
      character_name: name,
      class_id: 4,
      level: 45,
    )
  let assert Ok(_) =
    pog.query(
      "update character set faction_id = $2, race_id = 1 where character_id = $1",
    )
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(faction))
    |> pog.execute(pool)
    as "the character is of the side asked"
  character_support.move_to(
    pool:,
    character_id: character,
    world_id:,
    world_zone_id:,
    position:,
  )
  list.each(held, fn(quest_id) {
    let assert Ok(_) =
      pog.query(
        "insert into character_quest (character_id, quest_id, state, placeholder_objective_id, tracked, done_mask, progress, quest_ms_left, objective_ms_left, kill_mask, used_objective, used_spawn) values ($1, $2, 1, 0, true, 0, '{0}', 0, '{0}', '{0,0,0,0,0,0}', '{}', '{}')",
      )
      |> pog.parameter(pog.int(character))
      |> pog.parameter(pog.int(quest_id))
      |> pog.execute(pool)
      as "the quest is held"
  })
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: game_client.entry_ended)
  let #(settled, have) = read_settled(time:, game:, have:)
  let seen = list.append(entry, settled)
  let player = game_client.unit_create_player_in(frames: seen).unit_id
  #(Play(time:, game:, have:, seen:, player:, cast_id: 1), started)
}

fn filled(database: String) -> Nil {
  let assert Ok(_) =
    database_support.migrate(
      with: database_support.settings(),
      database:,
      arguments: ["--place", "exo_lab_xc42"],
    )
    as "the lab's place file applies"
  content_support.change(
    database:,
    sql: "insert into content.spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess) values ('client', 4, 36236, 1061, 1948, 2227.677, -868.4747, 3765.562, -3.141593, 0, 0, 25316, 0, 219, 219, 1966618, 0, null, null, false)",
  )
}

fn read_on(play: Play) -> Play {
  let #(frames, have) =
    read_settled(time: play.time, game: play.game, have: play.have)
  Play(..play, have:, seen: list.append(play.seen, frames))
}

/// The client's move to the place, and what the server wrote for it.
fn moved(
  play: Play,
  to: #(Float, Float, Float),
  clock: Int,
) -> #(Play, List(Frame)) {
  game_client.move_to(game: play.game, clock:, x: to.0, y: to.1, z: to.2)
  let #(frames, have) =
    read_settled(time: play.time, game: play.game, have: play.have)
  #(Play(..play, have:, seen: list.append(play.seen, frames)), frames)
}

/// The player, 12 m or so from the stand at `at`, turns to it and presses until the
/// creature of the stand dies.
fn killed(
  play: Play,
  creature: Int,
  at: #(Float, Float, Float),
  clock: Int,
) -> #(Play, List(Frame)) {
  let assert Ok(target) = standing(play.seen, creature, at)
    as { "Creature2 " <> int.to_string(creature) <> " is in sight" }
  game_client.face(
    game: play.game,
    yaw: game_client.yaw_toward(from: #(at.0, at.2 +. 12.0), target: #(
      at.0,
      at.2,
    )),
    clock:,
  )
  let #(turned, have) =
    read_settled(time: play.time, game: play.game, have: play.have)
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
      target: target.unit_id,
      cast_id: play.cast_id,
      seen: [],
      silence: silence.Final,
    )
    as { "the player kills Creature2 " <> int.to_string(creature) }
  // The global cooldown of the last press runs out.
  driven_time.advance(time: play.time, ms: 2000)
  let #(after, have) = read_settled(time: play.time, game: play.game, have:)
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
fn standing(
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

fn handed_in(play: Play, quest_id: Int) -> Play {
  let #(answer, have) =
    quest_bot.turn_in_settled(
      game: play.game,
      have: play.have,
      read: reading(play.time),
      quest_id:,
      reward_id: 0,
      by_communicator: True,
    )
  assert told_state(answer.frames, quest_id, 3)
    as { "Quest2 " <> int.to_string(quest_id) <> " is handed in" }
  Play(..play, have:, seen: list.append(play.seen, answer.frames))
}

fn told_state(frames: List(Frame), quest_id: Int, state: Int) -> Bool {
  bot_frames.decoded(frames, quest_state.message_id, quest_state.decode)
  |> list.any(fn(told) { told.quest_id == quest_id && told.state == state })
}

/// The objective indexes of the quest the frames tell progress of, in order.
fn progress_of(frames: List(Frame), quest_id: Int) -> List(Int) {
  bot_frames.decoded(
    frames,
    quest_objective_progress.message_id,
    quest_objective_progress.decode,
  )
  |> list.filter(fn(told) { told.quest_id == quest_id })
  |> list.map(fn(told) { told.objective_index })
}
