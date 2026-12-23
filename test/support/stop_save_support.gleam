//// What the tests of a server stop while a store worker holds a character's save share: a
//// player in the world, a lock on the character table held by a connection of a pool of the
//// test's own so the save waits, a count of the statements the database reports waiting, and
//// the stop that is sent while they wait and ends once the lock is released.
//// Each wait for the database is for a count it reports, with a bound a passing test never
//// reaches: a save that never reaches the store fails by it, naming what did not happen.

import bots/game_client
import genesis_prime/data/message/guild_list
import gleam/bool
import gleam/erlang/atom
import gleam/erlang/process
import load/load_wait_lock
import pog
import root/ask_support
import support/content_support
import support/driven_time
import support/event_wait
import support/game_wire_support
import support/login_support
import support/mailbox_support
import support/table_lock_support

/// Where the player of a stop's test stands when it is stopped: the position its last 0x0637
/// held.
pub const moved_to = #(100.5, -20.25, 300.125)

/// Where the player of a stop's test that needs a creature in reach stands when it is
/// stopped: two units from where a new character enters, so the creature placed beside the
/// entry is still within the reach of a request.
pub const stepped_to = #(3.5, 2.5, 4.5)

/// The rotation its last 0x0637 held.
pub const turned_to = #(1.5, -0.25, 0.5)

/// How long a wait for the lock to hold a statement may take: a save reaches the database in a
/// few milliseconds, so a passing test never nears it.
const reach_bound_ms = 5000

/// A player in the world: its connection, its character's id, and the bytes read beyond the
/// entry.
pub type Player {
  Player(game: game_client.Game, character_id: Int, have: BitArray)
}

/// The player of the account `number`, a level 9 Medic of this name, in the world: its play is
/// sent and the entry read.
pub fn in_the_world(
  started started: login_support.Started,
  number number: Int,
  name name: String,
) -> Player {
  let #(game, character_id) =
    game_wire_support.new_player(started:, number:, character_name: name)
  game_wire_support.send_play(game:, character_id:)
  let #(_entry, have) = game_client.read_entry_kept(game:, have: <<>>)
  Player(game:, character_id:, have:)
}

/// The player has moved to `moved_to` and turned to `turned_to`, and the connection has taken
/// both and everything it set going: a settled read of the clock `time` is through.
pub fn moved(player player: Player, time time: driven_time.Time) -> Player {
  walked(player:, time:, position: moved_to)
}

/// The player has stepped to `stepped_to` and turned to `turned_to`, taken as `moved` takes
/// its move.
pub fn stepped(player player: Player, time time: driven_time.Time) -> Player {
  walked(player:, time:, position: stepped_to)
}

fn walked(
  player player: Player,
  time time: driven_time.Time,
  position position: #(Float, Float, Float),
) -> Player {
  game_wire_support.send_move(game: player.game, position:, rotation: turned_to)
  let #(_frames, have) =
    game_wire_support.read_settled(time:, game: player.game, have: player.have)
  Player(..player, have:)
}

/// The guild settle of the player's entry is over. The settle starts at a timer of the clock
/// `time` and reads the character table outside it, so a test that goes on to lock the table
/// waits here for the guild list (0x0497) the answer writes: without this, a later advance
/// starts the read under the lock, and it is counted as a statement that waits.
pub fn guild_listed(
  player player: Player,
  time time: driven_time.Time,
) -> Player {
  driven_time.advance(time:, ms: 1)
  let #(_list, have) =
    game_client.read_message(
      game: player.game,
      have: player.have,
      message_id: guild_list.message_id,
    )
  Player(..player, have:)
}

/// A pool of the test's own for the lock and for the counts of what waits for it: the
/// server's pool holds two connections, and its statements are what the lock holds.
pub fn lock_pool(started: login_support.Started) -> pog.Connection {
  content_support.connect_with(
    config: pog.Config(
      ..started.settings.pool,
      pool_name: process.new_name("lock_pool"),
      pool_size: 3,
    ),
  )
}

/// Waits until at least `statements` statements of the database wait for a lock, and fails
/// naming `what` when that has not happened within the bound of real time after the call.
pub fn await_waiting(
  pool pool: pog.Connection,
  statements statements: Int,
  what what: String,
) -> Nil {
  let limit = ask_support.monotonic_ms() + reach_bound_ms
  event_wait.until(what, fn() {
    load_wait_lock.waiting(pool:) >= statements || past(limit:, what:)
  })
}

/// Whether `limit`, a moment of the node's clock, has passed; it fails naming `what` when it
/// has, so a wait that never ends ends the test at once.
fn past(limit limit: Int, what what: String) -> Bool {
  use <- bool.guard(when: ask_support.monotonic_ms() <= limit, return: False)
  panic as { "no passing test waits this long for this: " <> what }
}

/// Sends the tree the exit the server's stop sends while the lock is held, waits until the
/// connection has taken the exit its wait for the store's worker keeps going past, releases the
/// lock, and returns once the tree has ended. The connection is held while the exit travels, so
/// it is seen in the connection's mailbox whenever the supervisors send it, and the lock is
/// released only after the connection has taken it: the save is answered after the exit, as the
/// tests are about. A connection that ended instead of taking the exit has not kept waiting,
/// and the lock is released for the test's own checks to fail on it.
pub fn stop_then_release(
  started started: login_support.Started,
  lock lock: table_lock_support.Lock,
) -> Nil {
  let assert [connection] =
    ask_support.connections_of(started.settings.game.listener)
    as "the game listener holds the one connection"
  let exit = atom.create("EXIT")
  let stopping =
    ask_support.while_suspended(process: connection, body: fn() {
      let stopping = ask_support.begin_stop_tree(started.tree)
      event_wait.until("the stop's exit reaches the connection", fn() {
        mailbox_support.tagged(connection, exit) > 0
      })
      stopping
    })
  event_wait.until("the connection to take the stop's exit", fn() {
    !process.is_alive(connection)
    || mailbox_support.tagged(connection, exit) == 0
  })
  table_lock_support.release_lock(lock)
  let _reason =
    ask_support.ended(watched: stopping, what: "the tree to end at its stop")
  Nil
}
