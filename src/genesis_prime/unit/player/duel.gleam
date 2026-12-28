//// The unit's side of a duel: the player's challenge, its yes, no and give-up go to the map
//// with what only the unit knows, and the map's news becomes the client's messages. The map
//// decides (genesis_prime/map/duel).
////
//// ```
//// 0xEC ─▶ the target, and whether each of the two is in combat ─▶ map
//// 0xE8, 0xE9 ─▶ the challenger whose question the client was last sent ─▶ map
//// 0xEA ─▶ map, only while the player is in a duel
//// map news ─▶ 0xEB, 0x896, 0x893, 0x895, 0x894, 0x114, 0xC1
//// ```
////
//// - **The opponent** is the player's target: 0xEC has no body (`opcode.0xec`).
//// - **The combat** of the target is what the unit's own picture holds of it, at most one
////   news behind: the map holds no combat flag.
//// - **A yes right after another player's question** was most likely meant for the question
////   before, since it has no body (`opcode.0xe8`): one less than 1,000 ms after that question
////   is dropped, and the question stays open until it runs out. The 1,000 ms are this
////   server's marked guess. A player's first question, and a question of the same player
////   again, take a yes at once.
//// - **In a duel** from the news of its start to the news of its end that names the player,
////   as the client is (`opcode.0x895`, `opcode.0x894`).

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/duel_challenged.{DuelChallenged}
import genesis_prime/data/message/duel_countdown.{DuelCountdown}
import genesis_prime/data/message/duel_ended.{DuelEnded}
import genesis_prime/data/message/duel_failed.{DuelFailed}
import genesis_prime/data/message/duel_left_area.{DuelLeftArea}
import genesis_prime/data/message/duel_started.{DuelStarted}
import genesis_prime/data/message/duel_warning_cancelled.{DuelWarningCancelled}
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
import gleam/option.{type Option, None, Some}

/// How soon after another player's question a yes is still taken for the one before: a
/// marked guess.
const late_yes_ms = 1000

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
    None ->
      dropped(
        entered,
        "a duel was declined with no challenge sent to the client",
      )
  }
}

/// The player accepted the challenge made to it (0xE8), taken at `now_ms`.
pub fn accepted(
  entered entered: unit_state.State,
  now_ms now_ms: Int,
) -> #(unit_state.State, List(Out)) {
  case entered.duel_challenger, entered.duel_yes_from_ms {
    None, _ ->
      dropped(
        entered,
        "a duel was accepted with no challenge sent to the client",
      )
    Some(_), Some(from_ms) if now_ms < from_ms ->
      dropped(
        entered,
        "a duel was accepted right after another player's question",
      )
    Some(challenger_unit_id), _ -> #(entered, [
      unit_tell.to_the_map(told: map_message.DuelAccepted(
        from: entered.address,
        challenger_unit_id:,
      )),
    ])
  }
}

/// The player gave up its duel (0xEA). The client sends it only after the start
/// (`opcode.0xea`), so with no duel nothing is told.
pub fn forfeited(
  entered entered: unit_state.State,
) -> #(unit_state.State, List(Out)) {
  case entered.duel_opponent {
    Some(_) -> #(entered, [
      unit_tell.to_the_map(told: map_message.DuelForfeited(
        from: entered.address,
      )),
    ])
    None -> dropped(entered, "a duel was given up with no duel under way")
  }
}

/// What the client asked is dropped, with a debug line.
fn dropped(
  entered: unit_state.State,
  text: String,
) -> #(unit_state.State, List(Out)) {
  #(entered, [out.Log(level: LogDebug, text:)])
}

/// The map's news of a duel, taken at `now_ms`: the client's message, the challenger kept
/// when the news asks this player, and the opponent held from the start to the end.
pub fn told(
  entered entered: unit_state.State,
  now_ms now_ms: Int,
  news news: DuelNews,
) -> #(unit_state.State, List(Out)) {
  let own = entered.unit_id
  let entered = case news {
    map_message.DuelChallenged(challenger_unit_id:, opponent_unit_id:)
      if opponent_unit_id == own
    ->
      unit_state.State(
        ..entered,
        duel_challenger: Some(challenger_unit_id),
        duel_yes_from_ms: yes_from(
          before: entered.duel_challenger,
          challenger_unit_id:,
          now_ms:,
        ),
      )
    // The start goes to the two alone.
    map_message.DuelStarted(challenger_unit_id:, opponent_unit_id:) ->
      unit_state.State(
        ..entered,
        duel_opponent: Some(case challenger_unit_id == own {
          True -> opponent_unit_id
          False -> challenger_unit_id
        }),
      )
    map_message.DuelEnded(winner_unit_id:, loser_unit_id:, ..)
      if winner_unit_id == own || loser_unit_id == own
    -> unit_state.State(..entered, duel_opponent: None)
    map_message.DuelChallenged(..)
    | map_message.DuelFailed(..)
    | map_message.DuelCountsDown(..)
    | map_message.DuelEnded(..)
    | map_message.DuelLeftArea
    | map_message.DuelWarningCancelled -> entered
  }
  #(entered, [out.Write(frame_of(news))])
}

/// The time from which a yes to the question of `challenger_unit_id`, sent at `now_ms`, is
/// taken: none, unless the question before it was another player's.
fn yes_from(
  before before: Option(Int),
  challenger_unit_id challenger_unit_id: Int,
  now_ms now_ms: Int,
) -> Option(Int) {
  case before {
    Some(unit_id) if unit_id != challenger_unit_id -> Some(now_ms + late_yes_ms)
    Some(_) | None -> None
  }
}

/// The message of the news.
pub fn frame_of(news news: DuelNews) -> Frame {
  case news {
    map_message.DuelFailed(reason:) ->
      Frame(
        message_id: duel_failed.message_id,
        body: bit_stream.must(DuelFailed(reason:), duel_failed.encode),
      )
    map_message.DuelCountsDown(challenger_unit_id:, opponent_unit_id:) ->
      Frame(
        message_id: duel_countdown.message_id,
        body: bit_stream.must(
          DuelCountdown(challenger_unit_id:, opponent_unit_id:),
          duel_countdown.encode,
        ),
      )
    map_message.DuelStarted(challenger_unit_id:, opponent_unit_id:) ->
      Frame(
        message_id: duel_started.message_id,
        body: bit_stream.must(
          DuelStarted(challenger_unit_id:, opponent_unit_id:),
          duel_started.encode,
        ),
      )
    map_message.DuelLeftArea ->
      Frame(
        message_id: duel_left_area.message_id,
        body: bit_stream.must(DuelLeftArea, duel_left_area.encode),
      )
    map_message.DuelWarningCancelled ->
      Frame(
        message_id: duel_warning_cancelled.message_id,
        body: bit_stream.must(
          DuelWarningCancelled,
          duel_warning_cancelled.encode,
        ),
      )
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
