//// An emote at a named creature on the whole server: a player beside a creature sends the
//// client's 0x037E aimed at it and is told the achievement the emote completed, over real
//// sockets, a real database and the content load's spawn. Expected values come from these places.
//// - `opcode.0x37e`: the client sends the emote's id, the unit it is aimed at and a has-target
////   bit of 1 (`opcode.0x37e.target`).
//// - `AchievementChecklist.type104.objectIdAlt`: a type 104 slot names a creature and the emote
////   to use at it, 29 (laugh) on the client's Achievement 5321. The row here is a copy of its
////   shape that names the marker ring's creature, Creature2 73492.
//// - `opcode.0xaf`: the update holds the entry with its word A and completion time.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client
import genesis_prime/data/message/achievement_update
import genesis_prime/data/message/emote_request.{EmoteRequest}
import gleam/list
import gleam/option.{None}
import support/achievement_support
import support/driven_time
import support/game_wire_support.{
  a_medic_of_a_level_at_the_marker_ring, await_settled, the_target_at_slot_0,
  world_with_the_markers_creatures,
}
import support/login_support
import tools/owned_test

const laugh = 29

/// The marker ring's creature.
const creature = 73_492

const achievement_id = 5321

/// The entries of the achievement the 0x00AF frames hold.
fn entries(frames frames) {
  bot_frames.decoded(
    frames,
    achievement_update.message_id,
    achievement_update.decode,
  )
  |> list.flat_map(fn(update) { update.entries })
  |> list.filter(fn(entry) { entry.achievement_id == achievement_id })
}

// Whole server: a 0x037E aimed at a creature goes to the character, which asks its unit what the target is, and the tick is saved and told in a 0x00AF, over one real connection, which no layer below holds together
pub fn an_emote_at_a_named_creature_ticks_its_achievement_over_the_wire_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.emote_listing(
      id: achievement_id,
      emote: laugh,
      creatures: [creature],
    ),
  ])
  let time = driven_time.new()
  let started = world_with_the_markers_creatures(tables:, time:)
  let #(game, frames, have, _) =
    a_medic_of_a_level_at_the_marker_ring(
      started:,
      sixth: 0,
      level: 9,
      saved_experience: None,
    )
  assert entries(frames:) == [] as "the entry tells no entry of the row"
  let target = the_target_at_slot_0(frames:)
  let assert Ok(body) =
    emote_request.encode(EmoteRequest(
      emote_id: laugh,
      seed: 0,
      target_unit_id: target.unit_id,
      has_target: 1,
      silent: 0,
    ))
    as "the 0x037E encodes"
  game_client.send_world(game:, message_id: emote_request.message_id, body:)
  let #(told, _) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the achievement's 0x00AF",
      found: fn(frames) { entries(frames:) != [] },
    )
  let assert [entry] = entries(frames: told)
    as "one 0x00AF holds the entry of the row"
  assert entry.word_a == 1 && entry.completed_filetime != 0
    as "the one slot is met, so the row is complete"
  game_client.close(game:)
  login_support.stop(started)
}
