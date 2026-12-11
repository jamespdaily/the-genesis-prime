//// The client's auto-attack press on the whole server: the 0xE3 a Medic sends after it
//// targets a creature is answered with the class's attack cast, written as the unit's own
//// cast frames and with no 0x7fd.
//// Every wait is for bytes the server writes, with a deadline a passing test never
//// reaches. The tree, the logins and the players come from `game_wire_support`.

import bots/game_client
import genesis_prime/data/message/client_default_attack
import genesis_prime/data/message/client_set_target.{ClientSetTarget}
import gleam/list
import gleam/option.{None}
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

/// The recording 2026-11-07-001217 (connection 27, a Medic of class 4): after a 0x185
/// naming a unit, the client sends 0xE3 with the body 01 four times about 0.2 s apart
/// (sequences 8417, 8418, 8421 and 8425) and the server logged each as unhandled. The
/// same sends to the server now are answered with the Medic's attack casts: each cast the
/// caster starts is of one of the class's two attack spells, no press is confirmed (the
/// client keeps no pending cast for this message, 0x140397850), and a refusal of a send
/// that the global cooldown stops carries client cast id 0.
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
  let #(read, _) =
    list.fold([1, 2, 3, 4], #([], have), fn(so_far, _) {
      let #(read, have) = so_far
      game_client.send_world(
        game:,
        message_id: client_default_attack.message_id,
        body: <<1>>,
      )
      let #(more, have) = read_settled(time:, game:, have:)
      driven_time.advance(time:, ms: 200)
      #(list.append(read, more), have)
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
  assert started_spells != []
    as "opcode.0xe3: the first send casts the class's attack at the held target"
  assert list.all(started_spells, fn(spell) {
    list.contains(medic_attacks, spell)
  })
    as "the casts are the class's primary or unarmed attack (Class 4 spell4IdAttackPrimary00 and spell4IdAttackUnarmed00)"
  assert !list.any(events, fn(event) {
    case event {
      game_client.CastConfirmed(..) -> True
      _ -> False
    }
  })
    as "no 0x7fd: the client keeps no pending cast for a 0xE3 (0x140397850)"
  assert list.all(events, fn(event) {
    case event {
      game_client.CastRefused(client_cast_id:, ..) -> client_cast_id == 0
      _ -> True
    }
  })
    as "a refused send carries client cast id 0, as the client has no cast id for it"
  game_client.close(game:)
  login_support.stop(started)
}
