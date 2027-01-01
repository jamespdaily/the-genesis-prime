//// The scene of an ability that waits for a multi-hit or a multi-heal, on the whole server:
//// a level 9 Medic with it and one other ability on the bar.

import bots/game_client
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import gleam/option.{type Option, None, Some}
import pog
import support/character_support
import support/content_support
import support/driven_time
import support/fixture_tables
import support/game_connection_support
import support/game_wire_support
import support/login_support
import support/planted_table.{Float, Integer}

const level = 9

/// GameFormula 1240 cells that make every hit and heal a multi one: a dataint0 and a
/// datafloat02 of 100 give a chance of 100 percent at any rating.
pub const always = [
  #("dataint0", Integer(100)),
  #("datafloat02", Float(100.0)),
]

/// GameFormula 1240 cells that cap the chance at 0.
pub const never = [#("dataint01", Integer(0))]

/// The presses the server accepted (0x07FD), each by its client cast id.
pub fn accepted(frames frames: List(Frame)) -> List(Int) {
  list.filter_map(game_client.casts_in(frames:), fn(event) {
    case event {
      game_client.CastConfirmed(client_cast_id:, ..) -> Ok(client_cast_id)
      game_client.CastRefused(..)
      | game_client.CastStarted(..)
      | game_client.CastWent(..)
      | game_client.CastFinished(..)
      | game_client.ThresholdOpened(..)
      | game_client.ThresholdIndex(..)
      | game_client.ThresholdClosed(..)
      | game_client.ThresholdEnded(..) -> Error(Nil)
    }
  })
}

/// Saves the character's first action set as these two abilities and ten empty slots.
fn with_on_the_bar(
  pool pool: pog.Connection,
  character_id character_id: Int,
  abilities abilities: #(Int, Int),
) -> Nil {
  let bar: List(Option(Int)) = [
    Some(abilities.0),
    Some(abilities.1),
    ..list.repeat(None, 10)
  ]
  list.index_map(bar, fn(base, slot) {
    let assert Ok(_) =
      pog.query(
        "insert into character_action_slot (character_id, action_set, slot, spell4_base_id) values ($1, 0, $2, $3)",
      )
      |> pog.parameter(pog.int(character_id))
      |> pog.parameter(pog.int(slot))
      |> pog.parameter(pog.nullable(pog.int, base))
      |> pog.execute(pool)
      as "the character's last save kept this action slot"
  })
  Nil
}

/// What a level 9 Medic at the marker ring reads of three presses on a world over these
/// GameFormula 1240 cells: the ability `waits`, the ability `lands` 2 s later at the
/// creature, and `waits` again `after_ms` (2,000 or more) after that. Each ability is a Spell4Base id, and each answer the frames
/// of one press.
pub fn three_presses(
  chance chance: List(#(String, planted_table.Cell)),
  waits waits: Int,
  lands lands: Int,
  after_ms after_ms: Int,
) -> #(List(Frame), List(Frame), List(Frame)) {
  // The creature at slot 0 never deflects (unit property 101 at 0), so a strike lands.
  use tables <- fixture_tables.changes(edits: [
    #("GameFormula", 1240, chance),
    #("Creature2Difficulty", 2, [#("unitPropertyMultiplier101", Float(0.0))]),
  ])
  let time = driven_time.new()
  let started =
    game_wire_support.world_on_edited(
      folder: content_support.fixture_folder,
      tables:,
      time:,
      tutorial: False,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level:,
    )
  let assert Ok(_) =
    pog.query("update character set faction_id = 167 where character_id = $1")
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "the character is an Exile, the faction Creature2 73492 is hostile to"
  with_on_the_bar(pool:, character_id: character, abilities: #(waits, lands))
  let slot = game_wire_support.ring_slot(index: 0)
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 3460,
    world_zone_id: 5967,
    position: #(slot.0 +. 12.0, slot.1, slot.2),
  )
  game_wire_support.send_play(game:, character_id: character)
  let #(entered, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      list.length(game_wire_support.targets_in(frames:)) >= 2
    })
  let target = game_wire_support.the_target_at_slot_0(frames: entered)
  game_client.face(
    game:,
    yaw: game_client.yaw_toward(from: #(slot.0 +. 12.0, slot.2), target: #(
      slot.0,
      slot.2,
    )),
    clock: 100,
  )
  let #(_, have) = game_wire_support.read_settled(time:, game:, have:)
  let press = fn(client_cast_id, ability, have) {
    game_client.press_ability(
      game:,
      client_cast_id:,
      bag_index: game_connection_support.bag_index_of(
        tables:,
        class_id: 4,
        level:,
        ability:,
      ),
      target: target.unit_id,
    )
    // The press is read back before the clock moves, so the connection has taken it.
    let #(pressed, have) = game_wire_support.read_settled(time:, game:, have:)
    driven_time.advance(time:, ms: 2000)
    let #(advanced, have) = game_wire_support.read_settled(time:, game:, have:)
    #(list.append(pressed, advanced), have)
  }
  let #(before, have) = press(1, waits, have)
  let #(struck, have) = press(2, lands, have)
  driven_time.advance(time:, ms: after_ms - 2000)
  let #(idle, have) = game_wire_support.read_settled(time:, game:, have:)
  let #(after, _) = press(3, waits, have)
  login_support.stop(started)
  #(before, list.append(struck, idle), after)
}
