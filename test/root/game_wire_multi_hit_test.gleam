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

import bots/game_client
import genesis_prime/data/message/combat_log
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import gleam/option.{type Option, None, Some}
import pog
import support/character_support
import support/content_support
import support/driven_time
import support/fixture_tables
import support/game_connection_support
import support/game_wire_support.{
  new_player_at_level, read_settled, refusals, ring_slot, send_play, targets_in,
  the_target_at_slot_0, world_on_edited,
}
import support/login_support
import support/planted_table.{Float, Integer}
import tools/owned_test

const atomize = 25_692

const fissure = 26_038

const level = 9

/// The presses the server accepted (0x07FD), each by its client cast id.
fn accepted(frames frames: List(Frame)) -> List(Int) {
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

/// Saves the character's first action set as Atomize, Fissure and ten empty slots.
fn with_atomize_on_the_bar(
  pool pool: pog.Connection,
  character_id character_id: Int,
) -> Nil {
  let bar: List(Option(Int)) = [
    Some(atomize),
    Some(fissure),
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
/// GameFormula 1240 cells: Atomize, Fissure at the creature 2 s before, and Atomize again.
/// Each is the frames of one press.
fn three_presses(
  chance chance: List(#(String, planted_table.Cell)),
) -> #(List(Frame), List(Frame), List(Frame)) {
  // The creature at slot 0 never deflects (unit property 101 at 0), so Fissure lands.
  use tables <- fixture_tables.changes(edits: [
    #("GameFormula", 1240, chance),
    #("Creature2Difficulty", 2, [#("unitPropertyMultiplier101", Float(0.0))]),
  ])
  let time = driven_time.new()
  let started =
    world_on_edited(
      folder: content_support.fixture_folder,
      tables:,
      time:,
      tutorial: False,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    new_player_at_level(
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
  with_atomize_on_the_bar(pool:, character_id: character)
  let slot = ring_slot(index: 0)
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 3460,
    world_zone_id: 5967,
    position: #(slot.0 +. 12.0, slot.1, slot.2),
  )
  send_play(game:, character_id: character)
  let #(entered, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      list.length(targets_in(frames:)) >= 2
    })
  let target = the_target_at_slot_0(frames: entered)
  game_client.face(
    game:,
    yaw: game_client.yaw_toward(from: #(slot.0 +. 12.0, slot.2), target: #(
      slot.0,
      slot.2,
    )),
    clock: 100,
  )
  let #(_, have) = read_settled(time:, game:, have:)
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
    let #(pressed, have) = read_settled(time:, game:, have:)
    driven_time.advance(time:, ms: 2000)
    let #(advanced, have) = read_settled(time:, game:, have:)
    #(list.append(pressed, advanced), have)
  }
  let #(before, have) = press(1, atomize, have)
  let #(struck, have) = press(2, fissure, have)
  let #(after, _) = press(3, atomize, have)
  login_support.stop(started)
  #(before, struck, after)
}

// Whole server: the press crosses the connection, the unit and the creature it strikes, and no lower layer shows the next press reading what that strike started
pub fn atomize_is_refused_before_a_multi_hit_and_cast_after_one_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(
        [#("dataint0", Integer(100)), #("datafloat02", Float(100.0))],
        #([], [3]),
        "after a multi-hit",
      ),
      #([#("dataint01", Integer(0))], #([151], []), "with no multi-hit"),
    ],
    fn(case_) {
      let #(chance, expected, when) = case_
      let #(before, struck, after) = three_presses(chance:)
      assert #(refusals(frames: before), accepted(frames: before))
        == #([151], [])
        as "Atomize is refused before any strike"
      assert refusals(frames: struck) == [] as "Fissure is cast"
      assert #(refusals(frames: after), accepted(frames: after)) == expected
        as { "Atomize " <> when }
      // The codec knows no type 6, 7 or 13, so an entry of one would not decode.
      list.flatten([before, struck, after])
      |> list.filter(fn(frame) { frame.message_id == combat_log.message_id })
      |> list.each(fn(frame) {
        let assert Ok(_) = combat_log.decode(frame.body)
          as "no combat log entry of types 6, 7 or 13"
      })
    },
  )
}
