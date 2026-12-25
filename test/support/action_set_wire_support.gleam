//// What the whole-server tests of the action sets share: a bot's player holding two copies of
//// the action set unlock item, the use of the first copy and the next login.

import bots/game_client
import genesis_prime/data/message/action_set
import genesis_prime/data/message/item_use
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{AccountId}
import gleam/list
import pog
import shared/item/item_charge_support
import support/driven_time
import support/game_wire_support
import support/login_support
import support/path_unlock_support

/// Item2 41263, whose one charge opens action set 1.
pub const unlock_item = 41_263

/// A server of the test's own and the player in its world.
pub type Holder {
  Holder(
    time: driven_time.Time,
    started: login_support.Started,
    pool: pog.Connection,
    game: game_client.Game,
    character: Int,
    /// The frames of the entry.
    burst: List(Frame),
    /// The bytes read and not yet taken as frames.
    have: BitArray,
  )
}

/// A new server, and a player of class 4 at level 3 who has entered the world with a copy of
/// `unlock_item` in each of the bag slots 0 and 1.
pub fn entered_holder() -> Holder {
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: fn(settings) { settings })
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 3,
    )
  item_charge_support.store_two_copies(pool:, character:, item2_id: unlock_item)
  game_wire_support.send_play(game:, character_id: character)
  let #(burst, have) = game_client.read_entry_kept(game:, have: <<>>)
  Holder(time:, started:, pool:, game:, character:, burst:, have:)
}

/// Uses the copy in bag slot 0 and reads until the opened set's 0x019D is among the frames.
pub fn use_first_copy(holder holder: Holder) -> #(List(Frame), BitArray) {
  game_client.send_world(
    game: holder.game,
    message_id: item_use.message_id,
    body: item_charge_support.bag_use_body(client_cast_id: 1, bag_index: 0),
  )
  game_wire_support.await_settled(
    time: holder.time,
    game: holder.game,
    have: holder.have,
    what: "the opened set's 0x019D",
    found: fn(frames) {
      list.any(frames, fn(frame) { frame.message_id == action_set.message_id })
    },
  )
}

/// The client leaves, logs in again and plays the character: the frames of that entry.
pub fn relog(holder holder: Holder) -> List(Frame) {
  let Holder(started:, pool:, game:, character:, ..) = holder
  game_client.close(game:)
  login_support.await_no_game_connection(started)
  let again =
    game_wire_support.in_select(
      started:,
      port: login_support.ports(started).game_port,
      account: AccountId(path_unlock_support.account_of(pool:, character:)),
    )
  game_wire_support.send_play(game: again, character_id: character)
  let #(reentry, _) = game_client.read_entry_kept(game: again, have: <<>>)
  reentry
}
