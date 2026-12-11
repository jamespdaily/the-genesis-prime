//// The client's auto-attack press on the whole server: the 0xE3 a Medic sends after it
//// targets a creature is answered with the class's attack cast, written as the unit's own
//// cast frames and with no 0x7fd.
//// Every wait is for bytes the server writes, with a deadline a passing test never
//// reaches. The tree, the logins and the players come from `game_wire_support`.

import bots/game_client
import genesis_prime/data/message/client_default_attack
import genesis_prime/data/message/client_set_target.{ClientSetTarget}
import gleam/list
import gleam/option.{None, Some}
import support/character_tables
import support/driven_time
import support/game_wire_support.{
  a_medic_of_a_level_at_the_marker_ring, read_settled, the_target_at_slot_0,
  world_with_the_markers_creatures,
}
import support/login_support
import tools/owned_test

/// The Medic's two attack spells, Class 4's spell4IdAttackPrimary00 and
/// spell4IdAttackUnarmed00.
const medic_attacks = [55_533, 26_434]

/// The 14 sends of 0xE3 in the recording 2026-11-07-001217 (connection 27, a Medic of class
/// 4), in order: the milliseconds since the connection's accept at which the server took
/// each (sequences 7869, 7876, 8359, 8362, 8388, 8391, 8417, 8418, 8421, 8425, 8649, 8651,
/// 8654 and 8768). Every one carries the body `00`.
const recorded_sends_ms = [
  568_225, 568_705, 597_293, 597_337, 599_506, 599_688, 602_113, 602_307,
  602_651, 602_844, 653_659, 653_919, 654_083, 679_049,
]

/// The recording's 14 sends of 0xE3 with their bodies and their gaps, sent to a Medic of
/// the bot world that holds a target, are answered with the class's attack casts: each
/// cast the caster starts is of one of the class's two attack spells, no press is confirmed
/// (the client keeps no pending cast for this message, 0x140397850), and a refusal carries
/// client cast id 0. The recorded target changes (a 0x185 for unit 514, then for 510, with a
/// clear between) are not replayed: the Medic holds one target for all 14, which every
/// recorded send had.
pub fn the_recorded_medic_default_attacks_replay_to_casts_test() -> Nil {
  use <- owned_test.run(120_000)
  let time = driven_time.new()
  let started =
    world_with_the_markers_creatures(tables: character_tables.shared(), time:)
  let #(game, frames, have, _) =
    a_medic_of_a_level_at_the_marker_ring(
      started:,
      sixth: 0,
      level: 9,
      saved_experience: None,
    )
  let target = the_target_at_slot_0(frames:)
  let assert Ok(chosen) =
    client_set_target.encode(ClientSetTarget(unit_id: target.unit_id))
  game_client.send_world(game:, message_id: 0x0185, body: chosen)
  let #(_, have) = read_settled(time:, game:, have:)
  let #(read, _, _) =
    list.fold(recorded_sends_ms, #([], have, None), fn(so_far, sent_at_ms) {
      let #(read, have, last_ms) = so_far
      case last_ms {
        Some(last_ms) -> driven_time.advance(time:, ms: sent_at_ms - last_ms)
        None -> Nil
      }
      game_client.send_world(
        game:,
        message_id: client_default_attack.message_id,
        body: <<0>>,
      )
      let #(more, have) = read_settled(time:, game:, have:)
      #(list.append(read, more), have, Some(sent_at_ms))
    })
  let events = game_client.casts_in(frames: read)
  let started_spells =
    list.filter_map(events, fn(event) {
      case event {
        game_client.CastStarted(spell4_id:, parent_spell4_id: 0, ..) ->
          Ok(spell4_id)
        _ -> Error(Nil)
      }
    })
  let refused =
    list.filter_map(events, fn(event) {
      case event {
        game_client.CastRefused(client_cast_id:, spell4_id:, result:) ->
          Ok(#(client_cast_id, spell4_id, result))
        _ -> Error(Nil)
      }
    })
  assert list.all(started_spells, fn(spell) {
    list.contains(medic_attacks, spell)
  })
    as "the casts are the class's primary or unarmed attack (Class 4 spell4IdAttackPrimary00 and spell4IdAttackUnarmed00)"
  assert started_spells == list.repeat(55_533, 14)
    as "the Medic wears its weapon, so each of the 14 sends casts the primary attack 55533: kind 2, castTime 0 and no cooldown of its own, so the sends that came 44 to 480 ms after the one before it are cast as the ones that came seconds after"
  assert refused == []
    as "no send is refused: the target is held, alive and in range for all 14"
  assert !list.any(events, fn(event) {
    case event {
      game_client.CastConfirmed(..) -> True
      _ -> False
    }
  })
    as "no 0x7fd: the client keeps no pending cast for a 0xE3 (0x140397850)"
  game_client.close(game:)
  login_support.stop(started)
}
