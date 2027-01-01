//// One player of a side on the whole server, over a real socket, a real database and the
//// content load on the driven clock: entered at a place holding its quests, then moved and
//// read. Every wait is for bytes the server writes.

import bots/bot_frames
import bots/game_client
import bots/quest_bot
import data/world/terrain_support
import genesis_prime
import genesis_prime/data/message/quest_objective_progress
import genesis_prime/data/message/quest_state
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/function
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
/// server holds the place file `place`, and `stands` are statements on its content tables.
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
    place: String,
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
        one.name == "place/" <> setup.place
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
    let assert Ok(_) =
      pog.query(
        "insert into character_quest (character_id, quest_id, state, placeholder_objective_id, tracked, done_mask, progress, quest_ms_left, objective_ms_left, kill_mask, used_objective, used_spawn) values ($1, $2, 1, 0, true, 0, '{0}', 0, '{0}', '{0,0,0,0,0,0}', '{}', '{}')",
      )
      |> pog.parameter(pog.int(character))
      |> pog.parameter(pog.int(quest_id))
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

fn filled(database database: String, setup setup: Setup) -> Nil {
  let assert Ok(_) =
    database_support.migrate(
      with: database_support.settings(),
      database:,
      arguments: ["--place", setup.place],
    )
    as "the place file applies"
  list.each(setup.stands, content_support.change(database:, sql: _))
}

pub fn reading(time: driven_time.Time) -> quest_bot.Reading {
  fn(game, have) { game_wire_support.read_settled(time:, game:, have:) }
}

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

pub fn told_state(frames: List(Frame), quest_id: Int, state: Int) -> Bool {
  bot_frames.decoded(frames, quest_state.message_id, quest_state.decode)
  |> list.any(fn(told) { told.quest_id == quest_id && told.state == state })
}

/// The objective indexes of the quest the frames tell progress of, in order.
pub fn progress_of(frames: List(Frame), quest_id: Int) -> List(Int) {
  bot_frames.decoded(
    frames,
    quest_objective_progress.message_id,
    quest_objective_progress.decode,
  )
  |> list.filter(fn(told) { told.quest_id == quest_id })
  |> list.map(fn(told) { told.objective_index })
}
