//// What the scripted bots (`item_bot`, `quest_bot`) share: reading the frames one
//// message kind came in, and what the frames tell of the bot's own player.

import bots/game_client
import genesis_prime/data/message/achievement_list
import genesis_prime/data/message/achievement_update
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/currency_changed
import genesis_prime/data/message/enter_world
import genesis_prime/data/message/float32
import genesis_prime/data/message/player_character_state
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/message/spell_cast_refused
import genesis_prime/data/message/spell_failed
import genesis_prime/data/message/spell_finished
import genesis_prime/data/message/unit_properties_changed
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/float
import gleam/list
import gleam/option.{type Option}
import gleam/result
import gleam/set.{type Set}

/// Every frame of the message id, decoded as the client's reader reads it, in the
/// order they came; a body the reader refuses stops the test, since the server
/// wrote it.
pub fn decoded(
  frames: List(Frame),
  message_id: Int,
  decode: fn(BitArray) -> Result(a, e),
) -> List(a) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id == message_id {
      True -> {
        let assert Ok(message) = decode(frame.body)
          as "the client's reader reads a message the server wrote"
        Ok(message)
      }
      False -> Error(Nil)
    }
  })
}

/// The frames up to the `nth` 0xAD (enter world) and the frames after it; with 0, none up to
/// it and all after. A run that departed holds two: the entry's and the landing's, so 2 splits
/// the entry's frames from the landing's. A run with fewer than `nth` has all its frames in the
/// first list.
pub fn at_enter_world(
  frames: List(Frame),
  nth nth: Int,
) -> #(List(Frame), List(Frame)) {
  let #(through, after, _) =
    list.fold(frames, #([], [], 0), fn(held, frame) {
      let #(through, after, entered) = held
      case entered >= nth {
        True -> #(through, [frame, ..after], entered)
        False ->
          case frame.message_id == enter_world.message_id {
            True -> #([frame, ..through], after, entered + 1)
            False -> #([frame, ..through], after, entered)
          }
      }
    })
  #(list.reverse(through), list.reverse(after))
}

/// How many 0xAD the frames hold.
pub fn enter_worlds_in(frames: List(Frame)) -> Int {
  list.count(frames, fn(frame) { frame.message_id == enter_world.message_id })
}

/// What the frames since a ride's press say of its cast.
pub type Cast {
  /// Neither the server's refusal, nor an interrupt, nor the next world's entry yet.
  Running
  Refused(result: Int)
  Interrupted
  Arrived
}

/// The reading of the cast of this client cast id by the frames since its press: the refusal
/// (0x7fc), the next world's entry, or an interrupt of the server's cast (its 0x7f9, or its
/// 0x7fe with no 0x7f4).
pub fn cast_of(
  frames frames: List(Frame),
  client_cast_id client_cast_id: Int,
) -> Cast {
  let refused =
    decoded(frames, spell_cast_refused.message_id, spell_cast_refused.decode)
    |> list.find(fn(refusal) { refusal.client_cast_id == client_cast_id })
  let arrived = enter_worlds_in(frames) > 0 && game_client.entry_ended(frames)
  let server_casts =
    decoded(
      frames,
      spell_cast_confirmed.message_id,
      spell_cast_confirmed.decode,
    )
    |> list.filter_map(fn(confirmed) {
      case confirmed.client_cast_id == client_cast_id {
        True -> Ok(confirmed.server_cast_id)
        False -> Error(Nil)
      }
    })
  let failed =
    decoded(frames, spell_failed.message_id, spell_failed.decode)
    |> list.any(fn(failed) { list.contains(server_casts, failed.cast_id) })
  let went =
    game_client.go_targets_in(frames:)
    |> list.map(fn(go) { go.0 })
  let ended_without_going =
    decoded(frames, spell_finished.message_id, spell_finished.decode)
    |> list.any(fn(finished) {
      list.contains(server_casts, finished.cast_id)
      && !list.contains(went, finished.cast_id)
    })
  case refused {
    Ok(refusal) -> Refused(result: cast_result.to_value(refusal.result))
    Error(Nil) if arrived -> Arrived
    Error(Nil) ->
      case failed || ended_without_going {
        True -> Interrupted
        False -> Running
      }
  }
}

/// The last level the frames tell of the unit (0x938 stat 10), `or` when they tell none.
pub fn level_in(frames frames: List(Frame), own own: Int, or or: Int) -> Int {
  game_client.levels_in(frames:, units: [own])
  |> list.last
  |> result.unwrap(or:)
}

/// The completed achievements after these frames: those of the play's list (0x00AE) and of
/// each update (0x00AF) whose completion time is not 0 (`opcode.0xae`: 0 is not complete),
/// less those an update removes (`opcode.0xaf`).
pub fn completed_after(held: Set(Int), frames frames: List(Frame)) -> Set(Int) {
  let listed =
    decoded(frames, achievement_list.message_id, achievement_list.decode)
    |> list.map(fn(list) { #(0, list.entries) })
  let updated =
    decoded(frames, achievement_update.message_id, achievement_update.decode)
    |> list.map(fn(update) { #(update.remove, update.entries) })
  use held, #(remove, entries) <- list.fold(list.append(listed, updated), held)
  use held, entry <- list.fold(entries, held)
  case remove == 0 && entry.completed_filetime != 0 {
    True -> set.insert(held, entry.achievement_id)
    False -> set.delete(held, entry.achievement_id)
  }
}

/// The last health the frames tell of the unit (0x92f), `or` when they tell none.
pub fn own_health_in(
  frames frames: List(Frame),
  own own: Int,
  or or: Option(Int),
) -> Option(Int) {
  game_client.own_health_of(events: game_client.fight_in(frames:), unit: own)
  |> list.last
  |> option.from_result
  |> option.or(or)
}

/// The last maximum health (property 7) a 0x93a of the frames gives the unit, `or` when none
/// does.
pub fn full_health_in(
  frames frames: List(Frame),
  own own: Int,
  or or: Int,
) -> Int {
  decoded(
    frames,
    unit_properties_changed.message_id,
    unit_properties_changed.decode,
  )
  |> list.filter(fn(changed) { changed.unit_id == own })
  |> list.flat_map(fn(changed) { changed.properties })
  |> list.filter(fn(property) { property.property_id == 7 })
  |> list.last
  |> result.try(fn(property) {
    float32.bits(property.value) |> result.try(float32.value)
  })
  |> result.map(float.truncate)
  |> result.unwrap(or:)
}

/// The credits the frames leave the player: the last 0x919 of kind 0, else the entry's 0x25E,
/// whose first currency they are, `or` when they tell neither.
pub fn credits_in(frames frames: List(Frame), or or: Int) -> Int {
  use credits, frame <- list.fold(frames, or)
  case frame.message_id {
    0x0919 ->
      case currency_changed.decode(frame.body) {
        Ok(changed) if changed.kind == 0 -> changed.total
        _ -> credits
      }
    0x025E ->
      decoded(
        [frame],
        player_character_state.message_id,
        player_character_state.decode,
      )
      |> list.fold(credits, fn(credits, state) {
        case state.currencies {
          <<first:little-size(64), _:bytes>> -> first
          _ -> credits
        }
      })
    _ -> credits
  }
}
