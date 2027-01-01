//// Dual Shock and the multi-heal it waits for, on the whole server. Expected values come
//// from these places.
//// - Dual Shock (Spell4 70975, Spell4Base 47807) is cast only while its holder has Spell4
////   59037 (Prerequisite 36529), which the Medic's start passive casts when a heal of spell
////   group 248 multi-heals with Dual Shock on the action bar (Spell4Effects 141665). Triage
////   (Spell4Base 16336) heals in that group.
//// - 151 is the refusal of a caster cast prerequisite the client shows
////   (`opcode.0x7fc`).
//// - The client makes the multi-heal's number and log line from the go's heal entry, so
////   the server sends no combat log entry of type 13 (`opcode.0x247.multi_heal`).

import genesis_prime/data/message/combat_log
import genesis_prime/data/message/damage_type
import genesis_prime/data/message/spell_effect_result
import genesis_prime/data/message/spell_go
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import support/game_wire_support.{refusals}
import support/multi_hit_support
import support/planted_table
import tools/owned_test

const dual_shock = 47_807

const triage = 16_336

fn presses(
  chance chance: List(#(String, planted_table.Cell)),
  after_ms after_ms: Int,
) -> #(List(Frame), List(Frame), List(Frame)) {
  multi_hit_support.three_presses(
    chance:,
    waits: dual_shock,
    lands: triage,
    after_ms:,
  )
}

/// Dual Shock is refused, Triage is cast, and Dual Shock pressed `after_ms` later has
/// `answers`: its refusals, then the presses the server took.
fn dual_shock_around_a_heal(
  chance chance: List(#(String, planted_table.Cell)),
  after_ms after_ms: Int,
  answers answers: #(List(Int), List(Int)),
  when when: String,
) -> Nil {
  let #(before, healed, after) = presses(chance:, after_ms:)
  assert #(refusals(frames: before), multi_hit_support.accepted(frames: before))
    == #([151], [])
    as "Dual Shock is refused before any heal"
  assert refusals(frames: healed) == [] as "Triage is cast"
  assert #(refusals(frames: after), multi_hit_support.accepted(frames: after))
    == answers
    as { "Dual Shock " <> when }
}

// Whole server: the press crosses the connection and the unit that heals itself, and no lower layer shows the next press reading what that heal started
pub fn dual_shock_is_refused_before_a_multi_heal_and_cast_after_one_test() -> Nil {
  use <- owned_test.run(60_000)
  dual_shock_around_a_heal(
    chance: multi_hit_support.always,
    after_ms: 2000,
    answers: #([], [3]),
    when: "after a multi-heal",
  )
}

// Whole server: the press crosses the connection and the unit that heals itself, and no lower layer shows the next press reading what that heal started
pub fn dual_shock_is_refused_once_the_multi_heals_spell_has_ended_test() -> Nil {
  use <- owned_test.run(60_000)
  dual_shock_around_a_heal(
    chance: multi_hit_support.always,
    after_ms: 5500,
    answers: #([151], []),
    when: "once Spell4 59037 has ended",
  )
}

// Whole server: the press crosses the connection and the unit that heals itself, and no lower layer shows the next press reading what that heal started
pub fn dual_shock_is_refused_after_a_heal_with_no_multi_heal_test() -> Nil {
  use <- owned_test.run(60_000)
  dual_shock_around_a_heal(
    chance: multi_hit_support.never,
    after_ms: 2000,
    answers: #([151], []),
    when: "with no multi-heal",
  )
}

// Whole server: only the whole server writes every frame a multi-heal sends its player
pub fn a_multi_heal_sends_no_combat_log_entry_of_its_own_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(before, healed, after) =
    presses(chance: multi_hit_support.always, after_ms: 2000)
  let extra_heals =
    list.flat_map(healed, fn(frame) {
      case frame.message_id == spell_go.message_id {
        False -> []
        True -> {
          let assert Ok(go) = spell_go.decode(frame.body)
          use target <- list.flat_map(go.targets)
          use info <- list.flat_map(target.effects)
          case info.result {
            spell_effect_result.Damage(damage) ->
              case damage.description.damage_type {
                damage_type.Heal -> damage.description.hits
                _ -> []
              }
            _ -> []
          }
        }
      }
    })
  assert extra_heals != [] as "Triage's heal is a multi-heal"
  // The codec knows no type 6, 7 or 13, so an entry of one would not decode.
  list.flatten([before, healed, after])
  |> list.filter(fn(frame) { frame.message_id == combat_log.message_id })
  |> list.each(fn(frame) {
    let assert Ok(_) = combat_log.decode(frame.body)
      as "no combat log entry of types 6, 7 or 13"
  })
}
