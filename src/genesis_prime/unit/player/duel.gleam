//// The unit's side of a duel: the player's challenge and its no go to the map with what
//// only the unit knows, and the map's news becomes the client's messages. The map decides
//// (genesis_prime/map/duel).
////
//// ```
//// 0xEC ─▶ the target, and whether each of the two is in combat ─▶ map
//// 0xE9 ─▶ the challenger whose question the client was last sent ─▶ map
//// map news ─▶ 0xEB, 0x896, 0x894
//// ```
////
//// - **The opponent** is the player's target: 0xEC has no body (`opcode.0xec`).
//// - **The combat** of the target is what the unit's own picture holds of it, at most one
////   news behind: the map holds no combat flag.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/duel_challenged.{DuelChallenged}
import genesis_prime/data/message/duel_ended.{DuelEnded}
import genesis_prime/data/message/duel_failed.{DuelFailed}
import genesis_prime/map/message.{type DuelNews} as map_message
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{LogDebug}
import genesis_prime/unit/life/player_life
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/sight/shown.{
  ShownCreature, ShownObject, ShownPet, ShownPlayer,
}
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/tell as unit_tell
import gleam/dict
import gleam/option.{None, Some}

/// The player asked its target to a duel (0xEC).
pub fn requested(
  entered entered: unit_state.State,
) -> #(unit_state.State, List(Out)) {
  let target_in_combat = case entered.held_target {
    None -> False
    Some(unit_id) ->
      case dict.get(entered.shown, unit_id) {
        Ok(ShownPlayer(state:)) -> state.in_combat
        Ok(ShownCreature(..))
        | Ok(ShownObject(..))
        | Ok(ShownPet(..))
        | Error(Nil) -> False
      }
  }
  #(entered, [
    unit_tell.to_the_map(told: map_message.DuelAsked(
      from: entered.address,
      target: entered.held_target,
      in_combat: player_life.in_combat(life: entered.life),
      target_in_combat:,
    )),
  ])
}

/// The player declined the challenge made to it (0xE9). The client sends it only while it
/// holds one (`opcode.0xe9`), so with none sent to it nothing is told.
pub fn declined(
  entered entered: unit_state.State,
) -> #(unit_state.State, List(Out)) {
  case entered.duel_challenger {
    Some(challenger_unit_id) -> #(entered, [
      unit_tell.to_the_map(told: map_message.DuelDeclined(
        from: entered.address,
        challenger_unit_id:,
      )),
    ])
    None -> #(entered, [
      out.Log(
        level: LogDebug,
        text: "a duel was declined with no challenge sent to the client",
      ),
    ])
  }
}

/// The map's news of a duel: the client's message, and the challenger kept when the news
/// asks this player.
pub fn told(
  entered entered: unit_state.State,
  news news: DuelNews,
) -> #(unit_state.State, List(Out)) {
  let entered = case news {
    map_message.DuelChallenged(challenger_unit_id:, opponent_unit_id:)
      if opponent_unit_id == entered.unit_id
    -> unit_state.State(..entered, duel_challenger: Some(challenger_unit_id))
    map_message.DuelChallenged(..)
    | map_message.DuelFailed(..)
    | map_message.DuelCountsDown(..)
    | map_message.DuelStarted(..)
    | map_message.DuelEnded(..) -> entered
  }
  #(entered, [out.Write(frame_of(news))])
}

/// The message of the news.
pub fn frame_of(news news: DuelNews) -> Frame {
  case news {
    map_message.DuelFailed(reason:) ->
      Frame(
        message_id: duel_failed.message_id,
        body: bit_stream.must(DuelFailed(reason:), duel_failed.encode),
      )
    map_message.DuelCountsDown(..) | map_message.DuelStarted(..) ->
      Frame(message_id: 0, body: <<>>)
    map_message.DuelChallenged(challenger_unit_id:, opponent_unit_id:) ->
      Frame(
        message_id: duel_challenged.message_id,
        body: bit_stream.must(
          DuelChallenged(challenger_unit_id:, opponent_unit_id:),
          duel_challenged.encode,
        ),
      )
    map_message.DuelEnded(winner_unit_id:, loser_unit_id:, reason:) ->
      Frame(
        message_id: duel_ended.message_id,
        body: bit_stream.must(
          DuelEnded(winner_unit_id:, loser_unit_id:, reason:),
          duel_ended.encode,
        ),
      )
  }
}
