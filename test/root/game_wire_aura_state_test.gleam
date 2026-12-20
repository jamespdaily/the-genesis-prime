//// A crowd-control state an aura gives a creature, on the whole server: the creature's own
//// 0x87f when the aura's go strikes it and its 0x880 when the aura ends. The clock is driven.
//// Expected values come from these places.
//// - `opcode.0x87f` and `opcode.0x880`: the client shows a state from the first and removes it
////   with the second only (`0x14045dd00`); it never ends a state on time.
//// - The planted rows: Spell4Effects 96126 (Paralytic Surge's stun row) becomes a Proxy
////   (effect type 26, the shape of Fissure's row 141501) that starts Spell4 41886, Fissure's
////   debuff, as an aura of 7000 ms (Spell4Base 26081 castMethod 10, Spell4 41886 spellDuration
////   7000) whose row 94370 is a CCStateSet that lasts until removed (flags bit 2, no duration).
////   That the aura's end ends the state is the server's own choice (a guess, marked in
////   `spell_plan.control_of`). A pressed ability cannot be an aura (castMethod 10 is not
////   built, `cast_cost.is_built`), so the aura is a child.

import bots/game_client
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/message/unit_cc_state_applied
import genesis_prime/data/message/unit_cc_state_ended
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import gleam/option.{None}
import support/driven_time
import support/fixture_tables
import support/game_wire_support.{
  a_medic_of_a_level_at_the_marker_ring, read_settled, ring_slot,
  the_target_at_slot_0, world_with_the_markers_creatures,
}
import support/login_support
import support/planted_table.{Integer}
import tools/owned_test

/// The frames read while the clock moves in 250 ms steps until a frame of the message arrives,
/// or the steps run out.
fn advanced_until(
  time time: driven_time.Time,
  game game: game_client.Game,
  have have: BitArray,
  id id: Int,
  steps steps: Int,
) -> #(List(Frame), BitArray) {
  case steps {
    0 -> #([], have)
    _ -> {
      driven_time.advance(time:, ms: 250)
      let #(frames, have) = read_settled(time:, game:, have:)
      case of_message(frames:, id:) {
        [] -> {
          let #(later, have) =
            advanced_until(time:, game:, have:, id:, steps: steps - 1)
          #(list.append(frames, later), have)
        }
        _ -> #(frames, have)
      }
    }
  }
}

/// The frames of the message, in order.
fn of_message(frames frames: List(Frame), id id: Int) -> List(Frame) {
  list.filter(frames, fn(frame) { frame.message_id == id })
}

// Whole server: the strike's answer comes from the creature's process, the aura's end from the cast rule's timer on the connection, and the 0x880 from the creature's process through the map to the connection, which no layer below holds together
pub fn an_aura_that_snares_a_creature_sends_0x87f_then_0x880_when_the_aura_ends_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changes(edits: [
    #("Spell4Effects", 96_126, [
      #("effectType", Integer(26)),
      #("targetFlags", Integer(4)),
      #("durationTime", Integer(0)),
      #("dataBits00", Integer(41_886)),
      #("dataBits03", Integer(1_065_353_216)),
      #("dataBits04", Integer(1)),
      #("dataBits05", Integer(60)),
    ]),
    #("Spell4", 41_886, [#("spellDuration", Integer(7000))]),
    #("Spell4Base", 26_081, [#("castMethod", Integer(10))]),
    #("Spell4Effects", 94_370, [
      #("effectType", Integer(4)),
      #("durationTime", Integer(0)),
      #("flags", Integer(2)),
      #("dataBits00", Integer(0)),
      #("dataBits01", Integer(0)),
      #("dataBits02", Integer(0)),
      #("dataBits03", Integer(1)),
    ]),
  ])
  let time = driven_time.new()
  let started = world_with_the_markers_creatures(tables:, time:)
  let #(game, frames, have, _) =
    a_medic_of_a_level_at_the_marker_ring(
      started:,
      sixth: 0,
      level: 3,
      saved_experience: None,
    )
  let target = the_target_at_slot_0(frames:)
  let slot = ring_slot(index: 0)
  game_client.face(
    game:,
    yaw: game_client.yaw_toward(from: #(slot.0 +. 12.0, slot.2), target: #(
      slot.0,
      slot.2,
    )),
    clock: 100,
  )
  let #(_, have) = read_settled(time:, game:, have:)
  game_client.press_ability(
    game:,
    client_cast_id: 1,
    bag_index: 2,
    target: target.unit_id,
  )
  let #(pressed, have) = read_settled(time:, game:, have:)
  let assert [confirmed] = of_message(frames: pressed, id: 0x07FD)
    as "opcode.0x7fd: the press is confirmed"
  let assert Ok(confirmed) = spell_cast_confirmed.decode(confirmed.body)
  // The press, the proxy's child and its go are driven by the clock inside the settled read.
  let assert [applied] = of_message(frames: pressed, id: 0x087F)
    as "opcode.0x87f: the creature the child's go struck shows the state once"
  let assert Ok(applied) = unit_cc_state_applied.decode(applied.body)
  assert applied.unit_id == target.unit_id
  assert of_message(frames: pressed, id: 0x0880) == []
    as "the state is not ended with the go: it has no end of its own"
  driven_time.advance(time:, ms: 5000)
  let #(before, have) = read_settled(time:, game:, have:)
  assert of_message(frames: before, id: 0x0880) == []
    as "nothing ends the state before the aura does (the client never ends one on time)"
  let #(after, _) = advanced_until(time:, game:, have:, id: 0x0880, steps: 16)
  let assert [ended] = of_message(frames: after, id: 0x0880)
    as "opcode.0x880: the aura's end ends the state, once"
  let assert Ok(ended) = unit_cc_state_ended.decode(ended.body)
  assert ended.unit_id == applied.unit_id
    && ended.state == applied.state
    && ended.instance_id == applied.instance_id
    as "the creature, the state and the instance the 0x87f gave"
  assert ended.cast_id != confirmed.server_cast_id
    as "the cast that landed it is the proxy's child, not the pressed cast"
  game_client.close(game:)
  login_support.stop(started)
}
