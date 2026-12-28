//// What the who list's tests share: the rows of the table in a fixed order, a player of a row,
//// a /who term for a name, and what a connection's step tells the who index.

import bots/game_client
import bots/group_bot
import genesis_prime/data/message/friendship_presence
import genesis_prime/data/message/who_request.{WhoRequest}
import genesis_prime/data/message/who_response.{type WhoResponse}
import genesis_prime/data/message/who_term.{type WhoTerm}
import genesis_prime/data/message/who_term_player
import genesis_prime/platform/socket/exchange.{AskGame} as _
import genesis_prime/platform/step/step.{
  type ConnectionId, type ConnectionStep, OwnEffect,
}
import genesis_prime/platform/who_index.{type WhoRow}
import genesis_prime/platform/who_table.{type Command}
import genesis_prime/shared/chat/who.{type WhoPlayer, WhoPlayer}
import genesis_prime/unit/exchange.{type Request, TellWhoIndex}
import gleam/erlang/process.{type Name}
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/result
import support/connection_rule_support
import support/event_wait

/// The rows the table holds, in character order, or the reason there are none.
pub fn rows(
  table table: Name(Command(player)),
) -> Result(List(WhoRow(player)), who_table.TableGone) {
  who_table.read_all(table) |> result.map(sorted)
}

/// The rows in character order.
pub fn sorted(rows: List(WhoRow(player))) -> List(WhoRow(player)) {
  list.sort(rows, by: fn(a, b) { int.compare(a.character_id, b.character_id) })
}

/// A level 10 player of race 1, class 1, faction 166 and path 0 in zone 1, of no guild.
pub fn player(character character: Int, name name: String) -> WhoPlayer {
  WhoPlayer(
    character_id: character,
    name:,
    realm_name: "Test",
    guild_name: None,
    level: 10,
    race_id: 1,
    class_id: 1,
    sex: 0,
    faction_id: 166,
    path: 0,
    world_zone_id: 1,
    account_id: 1000 + character,
    nickname: "",
    public_note: "",
    presence: friendship_presence.Available,
  )
}

/// The row of the character `character` for the connection's player, kept from no one, of the
/// account `player` gives that character: a test names over it (`WhoRow(..who_row(..), ...)`)
/// only the fields it is about.
pub fn who_row(
  character character: Int,
  connection connection: ConnectionId,
  player player: player,
) -> WhoRow(player) {
  who_index.WhoRow(
    character_id: character,
    connection:,
    player:,
    hides: who_index.hides_nobody(),
    account_id: 1000 + character,
  )
}

/// A read of the table that found these players: none kept from the asker, at no table's
/// start and no age.
pub fn looked_up(players players: List(player)) -> who_table.LookedUp(player) {
  who_table.LookedUp(players:, hidden: [], start: 0, age_ms: 0)
}

/// The /who term that asks for the players whose name holds `text`.
pub fn player_named(text: String) -> WhoTerm {
  who_term.Player(who_term_player.WhoTermPlayer(text:))
}

/// What the step tells the who index, in order.
pub fn index_tells(
  taken: ConnectionStep(Request),
) -> List(who_index.Message(WhoPlayer)) {
  list.filter_map(connection_rule_support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(step.Tell(
        to: step.WhoIndex,
        request: AskGame(TellWhoIndex(message:)),
      )) -> Ok(message)
      _ -> Error(Nil)
    }
  })
}

/// Waits until the who table's row of the character, or its absence, is as `holds` says. The
/// index writes a row after the player's step, so a read that runs before it would not see it.
pub fn await_row(
  table table: Name(Command(player)),
  what what: String,
  character_id character_id: Int,
  holds holds: fn(Result(WhoRow(player), Nil)) -> Bool,
) -> Nil {
  event_wait.until(what, fn() {
    case rows(table) {
      Error(who_table.TableGone) -> False
      Ok(rows) ->
        holds(list.find(rows, fn(row) { row.character_id == character_id }))
    }
  })
}

/// The client's /who with these terms and no 'or', and the server's answer to it.
pub fn who(
  game game: game_client.Game,
  have have: BitArray,
  terms terms: List(WhoTerm),
) -> #(WhoResponse, BitArray) {
  game_client.send_world(
    game:,
    message_id: who_request.message_id,
    body: who_body(terms),
  )
  group_bot.await(
    game:,
    have:,
    message_id: who_response.message_id,
    decode: who_response.decode,
  )
}

/// The body of the client's /who with these terms and no 'or'.
pub fn who_body(terms terms: List(WhoTerm)) -> BitArray {
  let assert Ok(body) = who_request.encode(WhoRequest(terms:, group_values: []))
    as "the request encodes"
  body
}
