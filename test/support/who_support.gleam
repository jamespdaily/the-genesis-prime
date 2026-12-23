//// What the who list's tests share: the rows of the table in a fixed order, a player of a row,
//// a /who term for a name, and what a connection's step tells the who index.

import genesis_prime/data/message/who_term.{type WhoTerm}
import genesis_prime/data/message/who_term_player
import genesis_prime/platform/socket/exchange.{AskGame} as _
import genesis_prime/platform/step/step.{type ConnectionStep, OwnEffect}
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
  )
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
