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
//// - **A yes that follows another player's question** may have been meant for the question
////   before, since it has no body (`opcode.0xe8`). Such a yes was on its way when that
////   question's end was sent, so one less than 1,000 ms after that end is dropped, and the
////   new question stays open until it runs out. The 1,000 ms are this server's marked guess.
////   A player's first question, a question of the same player again, and one that comes
////   later than that take a yes at once.
//// - **In a duel** from the news of its start to the news of its end that names the player,
////   as the client is (`opcode.0x895`, `opcode.0x894`). Meanwhile the player is in combat,
////   the opponent is hostile in the picture, and this client holds both as PvP flagged
////   (0x8bd, to the two alone: `opcode.0x8bd`, `0x1403b4560.in_duel`).

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/duel_asked.{type DuelAsked}
import genesis_prime/data/message/duel_challenged.{DuelChallenged}
import genesis_prime/data/message/duel_countdown.{DuelCountdown}
import genesis_prime/data/message/duel_ended.{DuelEnded}
import genesis_prime/data/message/duel_failed.{DuelFailed}
import genesis_prime/data/message/duel_left_area.{DuelLeftArea}
import genesis_prime/data/message/duel_started.{DuelStarted}
import genesis_prime/data/message/duel_warning_cancelled.{DuelWarningCancelled}
import genesis_prime/map/message.{type DuelNews} as map_message
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type Now, LogDebug}
import genesis_prime/unit/life/life as connection_life
import genesis_prime/unit/life/player_life
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/sight/frames
import genesis_prime/unit/sight/shown.{
  ShownCreature, ShownObject, ShownPet, ShownPlayer,
}
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/tell as unit_tell
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/dict
import gleam/list
import gleam/option.{None, Some}

/// How long after a question's end a yes is still taken for that question: a marked guess.
const late_yes_ms = 1000

/// What the client asks of a duel, taken at `now`.
pub fn asked(
  entered entered: unit_state.State,
  now now: Now,
  asked asked: DuelAsked,
) -> #(unit_state.State, List(Out)) {
  case asked {
    duel_asked.DuelRequest(..) -> requested(entered:)
    duel_asked.DuelDecline(..) -> declined(entered:)
    duel_asked.DuelAccept(..) -> accepted(entered:, now_ms: now.monotonic_ms)
    duel_asked.DuelForfeit(..) -> forfeited(entered:)
  }
}

/// The player asked its target to a duel (0xEC).
fn requested(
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
fn declined(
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
fn accepted(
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
        "a duel was accepted right after another player's question ended",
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
fn forfeited(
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

/// The map's news of a duel: the client's message, the challenger kept when the news asks
/// this player, and the opponent held from the start to the end. The start and the end that
/// name the player change what stands between the two (`started`, `ended`).
pub fn told(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  news news: DuelNews,
) -> #(unit_state.State, List(Out)) {
  let own = entered.unit_id
  let message = out.Write(frame_of(news))
  case news {
    map_message.DuelChallenged(challenger_unit_id:, opponent_unit_id:)
      if opponent_unit_id == own
    -> #(
      unit_state.State(
        ..entered,
        duel_challenger: Some(challenger_unit_id),
        duel_yes_from_ms: case entered.duel_challenger {
          Some(unit_id) if unit_id != challenger_unit_id ->
            entered.duel_yes_from_ms
          Some(_) | None -> None
        },
      ),
      [message],
    )
    // The start goes to the two alone.
    map_message.DuelStarted(challenger_unit_id:, opponent_unit_id:) ->
      started(
        entered:,
        unit_settings:,
        now:,
        opponent: case challenger_unit_id == own {
          True -> opponent_unit_id
          False -> challenger_unit_id
        },
        message:,
      )
    map_message.DuelEnded(winner_unit_id:, loser_unit_id:, ..)
      if winner_unit_id == own || loser_unit_id == own
    ->
      ended(
        entered: unit_state.State(
          ..entered,
          duel_yes_from_ms: Some(now.monotonic_ms + late_yes_ms),
        ),
        unit_settings:,
        now:,
        message:,
      )
    map_message.DuelChallenged(..)
    | map_message.DuelFailed(..)
    | map_message.DuelCountsDown(..)
    | map_message.DuelEnded(..)
    | map_message.DuelLeftArea
    | map_message.DuelWarningCancelled -> #(entered, [message])
  }
}

/// The duel with the unit `opponent` has started: this client holds both as PvP flagged
/// before its 0x895, since it refuses an attack on an opponent that is not
/// (`0x1403b4560.in_duel`), and the player is in combat from then on.
fn started(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  opponent opponent: Int,
  message message: Out,
) -> #(unit_state.State, List(Out)) {
  let entered = with_duel(entered:, opponent:, dueling: True)
  let flags = [
    flagged(unit_id: entered.unit_id),
    ..case dict.get(entered.shown, opponent) {
      Ok(ShownPlayer(..)) -> [flagged(unit_id: opponent)]
      Ok(ShownCreature(..))
      | Ok(ShownObject(..))
      | Ok(ShownPet(..))
      | Error(Nil) -> []
    }
  ]
  let #(entered, combat) =
    connection_life.life_taken(
      entered:,
      unit_settings:,
      now:,
      taken: player_life.duel_started(life: entered.life, opponent:),
    )
  #(entered, list.flatten([flags, [message], combat]))
}

/// The duel is over: after its 0x894 this client is told the two's own PvP flags, and the
/// player is in combat only while a creature fights it. An end with no duel under way, of a
/// challenge or a countdown, changes no flag.
fn ended(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  message message: Out,
) -> #(unit_state.State, List(Out)) {
  case entered.duel_opponent {
    None -> #(entered, [message])
    Some(opponent) -> {
      let entered = with_duel(entered:, opponent:, dueling: False)
      let flags = [
        flags_of(unit_id: entered.unit_id, pvp_flags: entered.unit.pvp_flags),
        ..case dict.get(entered.shown, opponent) {
          Ok(ShownPlayer(state:)) -> [
            flags_of(unit_id: opponent, pvp_flags: case state.pvp_flagged {
              True -> pvp_flagged
              False -> 0
            }),
          ]
          Ok(ShownCreature(..))
          | Ok(ShownObject(..))
          | Ok(ShownPet(..))
          | Error(Nil) -> []
        }
      ]
      let #(entered, combat) =
        connection_life.life_taken(
          entered:,
          unit_settings:,
          now:,
          taken: player_life.duel_ended(life: entered.life),
        )
      #(entered, list.flatten([[message], flags, combat]))
    }
  }
}

/// The unit in or out of its duel with the unit `opponent`: the opponent it holds and the
/// picture's mark on it change together.
fn with_duel(
  entered entered: unit_state.State,
  opponent opponent: Int,
  dueling dueling: Bool,
) -> unit_state.State {
  let entered =
    unit_state.with_shown_unit_changed(
      entered:,
      unit_id: opponent,
      change: shown.with_player_dueling(picture: _, unit_id: opponent, dueling:),
    )
  unit_state.State(..entered, duel_opponent: case dueling {
    True -> Some(opponent)
    False -> None
  })
}

/// Bit 0 of a unit's PvP flags: flagged (`opcode.0x8bd`).
const pvp_flagged = 1

/// The write that has this client hold the unit as PvP flagged, not forced: a duellist's.
pub fn flagged(unit_id unit_id: Int) -> Out {
  flags_of(unit_id:, pvp_flags: pvp_flagged)
}

fn flags_of(unit_id unit_id: Int, pvp_flags pvp_flags: Int) -> Out {
  out.Write(frames.unit_pvp_flags_frame(unit_id:, pvp_flags:))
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
