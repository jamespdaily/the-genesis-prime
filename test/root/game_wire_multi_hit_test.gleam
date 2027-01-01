//// Atomize and the multi-hit it waits for, on the whole server. Expected values come from
//// these places.
//// - Atomize (Spell4 41496, Spell4Base 25692) is cast only while its holder has Spell4
////   54913 (Prerequisite 22952), which the Medic's start passive casts when a hit of spell
////   group 333 multi-hits with Atomize on the action bar (Spell4Effects 130893). Fissure
////   (Spell4Base 26038) strikes in that group.
//// - 151 is the refusal of a caster cast prerequisite the client shows
////   (`opcode.0x7fc`).
//// - GameFormula 1240 is the multi-hit chance (`0x140460670`): its dataint01 is the cap in
////   percent, and with a dataint0 and datafloat02 of 100 the chance is 100 percent at any
////   rating.
//// - The client makes the multi-hit's number and log line from the go's damage entry, so
////   the server sends no combat log entry of its own for one (`opcode.0x7f4.hit_entry`).

import genesis_prime/data/message/combat_log
import gleam/list
import support/game_wire_support.{refusals}
import support/multi_hit_support
import support/planted_table
import tools/owned_test

const atomize = 25_692

const fissure = 26_038

/// Atomize is refused, Fissure is cast, and Atomize pressed two seconds later has
/// `answers`: its refusals, then the presses the server took.
fn atomize_around_a_strike(
  chance chance: List(#(String, planted_table.Cell)),
  answers answers: #(List(Int), List(Int)),
  when when: String,
) -> Nil {
  let #(before, struck, after) =
    multi_hit_support.three_presses(
      chance:,
      waits: atomize,
      lands: fissure,
      after_ms: 2000,
    )
  assert #(refusals(frames: before), multi_hit_support.accepted(frames: before))
    == #([151], [])
    as "Atomize is refused before any strike"
  assert refusals(frames: struck) == [] as "Fissure is cast"
  assert #(refusals(frames: after), multi_hit_support.accepted(frames: after))
    == answers
    as { "Atomize " <> when }
  // The codec knows no type 6, 7 or 13, so an entry of one would not decode.
  list.flatten([before, struck, after])
  |> list.filter(fn(frame) { frame.message_id == combat_log.message_id })
  |> list.each(fn(frame) {
    let assert Ok(_) = combat_log.decode(frame.body)
      as "no combat log entry of types 6, 7 or 13"
  })
}

// Whole server: the press crosses the connection, the unit and the creature it strikes, and no lower layer shows the next press reading what that strike started
pub fn atomize_is_refused_before_a_multi_hit_and_cast_after_one_test() -> Nil {
  use <- owned_test.run(60_000)
  atomize_around_a_strike(
    chance: multi_hit_support.always,
    answers: #([], [3]),
    when: "after a multi-hit",
  )
}

// Whole server: the press crosses the connection, the unit and the creature it strikes, and no lower layer shows the next press reading what that strike started
pub fn atomize_is_refused_after_a_strike_with_no_multi_hit_test() -> Nil {
  use <- owned_test.run(60_000)
  atomize_around_a_strike(
    chance: multi_hit_support.never,
    answers: #([151], []),
    when: "with no multi-hit",
  )
}
