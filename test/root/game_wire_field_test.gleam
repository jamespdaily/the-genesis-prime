//// A field a player's ability places, on the whole server: what the client is told at
//// each pulse. The tree, the logins and the players come from `game_wire_support`.

import bots/game_client
import genesis_prime/data/message/spell_go
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/function
import gleam/list
import gleam/option.{None}
import support/character_tables
import support/driven_time
import support/fixture_tables
import support/game_wire_support.{
  a_player_of_a_faction_at_the_marker_ring, location_4_items, read_settled,
  refusals, the_target_at_slot_0, world_over_content,
}
import support/login_support
import support/planted_table
import tools/owned_test

/// Spell4Base 20396 is Energy Auger.
const energy_auger_base = 20_396

/// Spell4Effects 73301 is the damage row of 35911, which each pulse of the Auger's field
/// 34458 starts.
const auger_damage = 73_301

/// The creature of the marker ring (Creature2 73492).
const ring_creature = 73_492

// Whole server: the field's pulses are timers of the player's process, and each hit is the creature's answer written to the client
/// Text 263097: the Energy Auger damages enemies it passes through, at each of the six
/// pulses of its field's channel record (500, 3000, 500; 0x14053d1f0 counts them).
pub fn a_player_damages_a_foe_at_each_energy_auger_pulse_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(creature_row) =
    creature2.get(fixture_tables.shared(), Creature2Id(ring_creature))
    as "the ring's creature has a Creature2 row"
  // No strike is deflected (multiplier 101 is the base of the deflect chance), and the
  // creature outlives six pulses (multiplier 007 is its base health).
  use tables <- fixture_tables.changes(edits: [
    #("Creature2Difficulty", creature_row.creature2_difficulty_id, [
      #("unitPropertyMultiplier101", planted_table.Float(0.0)),
      #("unitPropertyMultiplier007", planted_table.Float(100.0)),
    ]),
  ])
  let time = driven_time.new()
  // The content is loaded from the edited rows, so the ring's creatures hold them.
  let started =
    world_over_content(
      folder: "test/fixture/world_data_ring",
      content: character_tables.content_over(tables:),
      tables:,
      time:,
      tutorial: False,
      numbers: function.identity,
    )
  let #(game, frames, have, _) =
    a_player_of_a_faction_at_the_marker_ring(
      started:,
      class_id: 2,
      faction_id: 167,
      sixth: 0,
      level: 22,
      saved_experience: None,
    )
  let assert Ok(#(auger_slot, _)) =
    list.find(location_4_items(frames:), fn(held) {
      held.1 == energy_auger_base
    })
    as "a Medic of level 22 holds Energy Auger (SpellLevel 994)"
  let creature = the_target_at_slot_0(frames:)
  let creature_at = game_client.placed_by_tail(tail: creature.tail)
  // 10 m from the creature and facing it, inside the field's rectangle.
  let press_at = #(creature_at.0 +. 10.0, creature_at.1, creature_at.2)
  game_client.move_to(
    game:,
    clock: 200,
    x: press_at.0,
    y: press_at.1,
    z: press_at.2,
  )
  game_client.face(
    game:,
    yaw: game_client.yaw_toward(from: #(press_at.0, press_at.2), target: #(
      creature_at.0,
      creature_at.2,
    )),
    clock: 210,
  )
  let #(_, have) = read_settled(time:, game:, have:)
  game_client.press_ability(
    game:,
    client_cast_id: 50,
    bag_index: auger_slot,
    target: game_client.unit_create_player_in(frames:).unit_id,
  )
  let #(at_press, have) = read_settled(time:, game:, have:)
  assert refusals(frames: at_press) == []
    as "opcode.0x7fc: the press is not refused"
  let #(_, hits) =
    list.fold([1, 2, 3, 4, 5, 6, 7], #(have, []), fn(read, _) {
      driven_time.advance(time:, ms: 500)
      let #(written, have) = read_settled(time:, game:, have: read.0)
      #(have, [auger_hits(frames: written, on: creature.unit_id), ..read.1])
    })
  assert [
      auger_hits(frames: at_press, on: creature.unit_id),
      ..list.reverse(hits)
    ]
    == [0, 1, 1, 1, 1, 1, 1, 0]
    as "opcode.0x7f4: none at the press, one hit on the foe at each of 500..3000 ms, none after"
  game_client.close(game:)
  login_support.stop(started)
}

/// How many times the gos among the frames list the Auger's damage row on the unit.
fn auger_hits(frames frames: List(Frame), on unit_id: Int) -> Int {
  list.filter(frames, fn(frame) { frame.message_id == spell_go.message_id })
  |> list.flat_map(fn(frame) {
    let assert Ok(go) = spell_go.decode(frame.body)
      as "the server's 0x7f4 decodes"
    go.targets
  })
  |> list.filter(fn(target) {
    target.unit_id == unit_id
    && list.any(target.effects, fn(effect) {
      effect.spell4_effects_id == auger_damage
    })
  })
  |> list.length
}
