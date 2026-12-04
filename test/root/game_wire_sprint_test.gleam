//// The out-of-combat sprint on the whole server: a real connection, listener and map play a
//// character at the default move-speed setting (Sprint, 2), and the client reads what moves
//// its speed. Expected values come from these places.
//// - `sprint.out_of_combat`: at the Sprint setting out of combat the client's speed is run speed
////   times property 100, which Spell4 80529 raises by 0.5 (`sprint.spell_effects`), so the
////   client needs the cast and a property 100 of 1.5.
//// - `opcode.0x7ff` and `opcode.0x7fe`: the cast starts as a 0x7FF naming the spell and ends
////   with a 0x7FE of its cast id.
//// - `opcode.0x93a`: the property rides in a 0x93A of the player's own unit.
//// - The start and the end are the server's marked guess (issue 1493): it casts 80529 itself at
////   setting 2 and ends it when combat starts.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/game_client
import genesis_prime/data/message/float32
import genesis_prime/data/message/unit_properties_changed
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import gleam/option.{None}
import support/character_tables
import support/driven_time
import support/game_wire_support.{
  TwoEntered, dagun_attack_interval_ms, dagun_z, new_player_at_level,
  read_after_the_map_and_the_creature_took_it, read_settled, send_play,
  two_players_enter_after, walk_to, world_with_a_dagun_on,
}
import support/login_support
import tools/owned_test

/// Spell4 80529, "Sprint - Tier 2".
const sprint_spell = 80_529

/// The property the sprint raises: the client's speed multiplier (`sprint.out_of_combat`).
const speed_property = 100

/// The value of property 100 each 0x93A of the frames gives `unit`, in order.
fn speeds_of(frames frames: List(Frame), unit unit: Int) -> List(Float) {
  frames
  |> list.filter(fn(frame) {
    frame.message_id == unit_properties_changed.message_id
  })
  |> list.flat_map(fn(frame) {
    let assert Ok(changed) = unit_properties_changed.decode(frame.body)
      as "0x93A decodes"
    case changed.unit_id == unit {
      True -> changed.properties
      False -> []
    }
  })
  |> list.filter(fn(property) { property.property_id == speed_property })
  |> list.map(fn(property) {
    let assert Ok(bits) = float32.bits(property.value)
      as "a property's value is 32 bits"
    let assert Ok(value) = float32.value(bits)
      as "the server sends a finite property value"
    value
  })
}

pub fn entry_out_of_combat_at_setting_2_sends_the_cast_and_property_100_1_5_test() -> Nil {
  use <- owned_test.run(120_000)
  let time = driven_time.new()
  let started =
    login_support.start_with(time:, change: fn(settings) { settings })
  let #(game, character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 10,
    )
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      list.any(frames, fn(frame) { frame.message_id == 0x01BC })
    })
  let #(after, _) = read_settled(time:, game:, have:)
  let frames = list.append(entry, after)
  let unit = game_client.unit_create_player_in(frames: entry).unit_id
  let events = game_client.casts_in(frames:)
  assert list.map(
      game_client.starts_of(events:, spell4_id: sprint_spell),
      fn(start) { start.1 },
    )
    == [unit]
    as "opcode.0x7ff: the entry out of combat at setting 2 starts the player's own cast of Spell4 80529, once"
  assert speeds_of(frames:, unit:) == [1.5]
    as "opcode.0x93a: property 100 reaches the player at 1.5, once: the client's speed is run speed times it"
  assert !list.any(events, fn(event) {
    case event {
      game_client.CastConfirmed(..) -> True
      _ -> False
    }
  })
    as "opcode.0x7fd: the server-started cast has no press to confirm"
  game_client.close(game:)
  login_support.stop(started)
}

/// The cast id of the first 0x7FF of the sprint spell among the events.
fn sprint_cast_id(events events: List(game_client.CastEvent)) -> Int {
  let assert Ok(#(cast_id, _)) =
    list.first(game_client.starts_of(events:, spell4_id: sprint_spell))
    as "a 0x7FF of Spell4 80529 was read"
  cast_id
}

pub fn combat_entry_sends_0x7fe_and_property_100_1_0_test() -> Nil {
  use <- owned_test.run(10_000)
  let time = driven_time.new()
  let started =
    world_with_a_dagun_on(tables: character_tables.shared(), blow: None, time:)
  let TwoEntered(first:, second:, first_burst:, first_acted:, first_have:, ..) =
    two_players_enter_after(
      started:,
      first_class: 4,
      level: 10,
      first_acts: fn(game, have) { read_settled(time:, game:, have:) },
    )
  let entered = list.append(first_burst, first_acted)
  let unit = game_client.unit_create_player_in(frames: first_burst).unit_id
  let entry_events = game_client.casts_in(frames: entered)
  assert game_client.starts_of(events: entry_events, spell4_id: sprint_spell)
    != []
    as "opcode.0x7ff: the player enters out of combat at setting 2 with a cast of Spell4 80529"
  let sprint_id = sprint_cast_id(events: entry_events)
  assert speeds_of(frames: entered, unit:) == [1.5]
    as "opcode.0x93a: the player enters out of combat at setting 2 with property 100 at 1.5"
  let assert [dagun] = game_client.creatures_created_in(frames: entered)
    as "the Dagun's spawn reached the player"
  // The player walks into the Dagun's ring (9 m, inside its aggro range): the Dagun strikes at
  // one attack interval, and the strike puts the player in combat.
  walk_to(game: first, z: dagun_z +. 9.0, clock: 100)
  let #(walked, first_have) =
    read_after_the_map_and_the_creature_took_it(
      game: first,
      have: first_have,
      started:,
      dagun: dagun.unit_id,
      pongs: #(1, 2),
    )
  driven_time.advance(time:, ms: dagun_attack_interval_ms())
  let #(fought, _) =
    game_client.read_until(game: first, have: first_have, found: fn(frames) {
      list.any(game_client.fight_in(frames:), fn(event) {
        event == game_client.InCombat(unit_id: unit, in_combat: True)
      })
    })
  let frames = list.append(walked, fought)
  let events = game_client.casts_in(frames:)
  assert list.contains(events, game_client.CastFinished(cast_id: sprint_id))
    as "opcode.0x7fe: combat ends the cast the server started, and the client reads its end"
  assert speeds_of(frames:, unit:) == [1.0]
    as "opcode.0x93a: property 100 is back at 1.0 once the cast ends, and no other 0x93A moves it"
  assert game_client.starts_of(events:, spell4_id: sprint_spell) == []
    as "combat starts no new sprint"
  game_client.close(game: first)
  game_client.close(game: second)
  login_support.stop(started)
}
