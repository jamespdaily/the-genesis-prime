//// What the sweep's bot sends and when, read from a scripted server: a Caster-kind ability is
//// pressed, pressed again inside its cooldown and released naming the player's own unit id, as
//// the client's picker names it (`PickCastTarget 0x14055bdc0`), and the bot turns to the
//// creature before its first press.

import bots/game_client
import bots/socket_read
import bots/spell_sweep
import bots/spell_sweep/expect.{type Expected, Expected}
import genesis_prime/data/message/ability_hold
import genesis_prime/data/message/cast_ability
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/float32
import genesis_prime/data/message/movement_command
import genesis_prime/data/message/movement_rotation.{MovementRotation}
import genesis_prime/data/message/player_movement
import genesis_prime/data/message/spell_position.{SpellPosition}
import genesis_prime/data/message/spell_started.{SpellStarted}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/spell/target_mechanic.{type Kind}
import genesis_prime/unit/cast/frame as cast_frame
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result
import support/tutorial_bot_support.{type Peer}
import tools/owned_test
import unitest

/// The creature of the scripted entry: its unit id and its Creature2 row.
const creature_unit = 77

const creature_row = 73_492

/// An ability the sweep presses: Spell4Base `5000 + slot`, of the kind given. A cooldown row
/// holds a second press; a threshold row holds a cast open until the key is released.
fn ability(slot slot: Int, kind kind: Kind, held held: Bool) -> Expected {
  Expected(
    class_id: 1,
    level: 50,
    spell4_base_id: 5000 + slot,
    spell4_id: 6000 + slot,
    name: "scripted " <> int.to_string(slot),
    cast_time_ms: 0,
    cooldown_ms: 20_000,
    channel_ms: 0,
    threshold_ms: case held {
      True -> 2000
      False -> 0
    },
    kind:,
    effect_types: [],
    caster_prerequisite_id: 0,
    target_prerequisite_id: 0,
    resource_gated: False,
    surges: False,
    cast_method: 0,
    second_press: Some(cast_result.SpellCooldown),
  )
}

/// The entry of a player holding the abilities in bag slots 0, 1, ... and a creature.
fn entry_of(abilities abilities: List(Expected)) -> List(Frame) {
  list.append(
    tutorial_bot_support.entry_with(
      quest_id: 1,
      bag: list.index_map(abilities, fn(row, index) {
        #(index, row.spell4_base_id)
      }),
    ),
    [
      tutorial_bot_support.created_creature(
        unit_id: creature_unit,
        creature_id: creature_row,
      ),
    ],
  )
}

/// The frame that confirms a press: the server's answer to each 0x9a the bot has sent, so each
/// press has an answer and a second press follows a first.
fn confirming(peer peer: Peer) -> fn(BitArray) -> #(List(Frame), BitArray) {
  fn(have) {
    let answers =
      list.filter_map(tutorial_bot_support.take_sent(peer:), fn(sent) {
        case sent.message_id {
          0x009A ->
            cast_ability.decode(sent.body)
            |> result.replace_error(Nil)
            |> result.map(fn(press) {
              cast_frame.confirmed_frame(
                client_cast_id: press.client_cast_id,
                start: SpellStarted(
                  cast_id: 900 + press.client_cast_id,
                  spell4_id: 6000,
                  root_spell4_id: 6000,
                  parent_spell4_id: 0,
                  caster_unit_id: 1,
                  caster_item_level: 0,
                  primary_target_unit_id: 0,
                  position: SpellPosition(x: 0, y: 0, z: 0),
                  yaw: 0,
                  initial_positions: [],
                  telegraph_positions: [],
                  own_cast: 1,
                  creature_activate: 0,
                ),
              )
            })
          _ -> Error(Nil)
        }
      })
    #(answers, have)
  }
}

/// A sweep of the abilities on a scripted server, and every message the bot sent, in order,
/// with the player's unit id.
fn swept(abilities abilities: List(Expected)) -> #(List(Frame), Int) {
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let entry = entry_of(abilities:)
  let _sweep =
    spell_sweep.sweep(
      seat: spell_sweep.Seat(
        game: peer.game,
        entry:,
        creature: creature_unit,
        // The scripted sweep has no tier pass, so the character is never played again.
        character_id: 0,
        read: confirming(peer:),
        advance: fn(_) { Nil },
        crashes: fn() { [] },
      ),
      have: <<>>,
      abilities:,
      passes: [],
    )
  #(
    tutorial_bot_support.all_sent(peer:),
    game_client.unit_create_player_in(frames: entry).unit_id,
  )
}

/// The 0x9a presses the bot sent for the bag slot, each as its target and press bit.
fn presses_of(sent sent: List(Frame), slot slot: Int) -> List(Int) {
  list.filter_map(sent, fn(frame) {
    case frame.message_id {
      0x009A ->
        case cast_ability.decode(frame.body) {
          Ok(press) if press.bag_index == slot -> Ok(press.target_unit_id)
          _ -> Error(Nil)
        }
      _ -> Error(Nil)
    }
  })
}

/// The 0x4db releases the bot sent for the bag slot, each as its target.
fn releases_of(sent sent: List(Frame), slot slot: Int) -> List(Int) {
  list.filter_map(sent, fn(frame) {
    case frame.message_id {
      0x04DB ->
        case ability_hold.decode(frame.body) {
          Ok(hold) if hold.bag_index == slot && hold.held == 0 ->
            Ok(hold.target_unit_id)
          _ -> Error(Nil)
        }
      _ -> Error(Nil)
    }
  })
}

/// A Caster-kind press, its second press inside the cooldown and the release of its held key
/// all name the player's own unit id, taken from the entry's frames, and not 0; a Targeted
/// ability's press with no target still names 0 and its press at the creature names the
/// creature. The target of each is the client's picker's (`game_client.picked_target`).
pub fn the_caster_press_and_its_repeats_name_the_players_unit_not_0_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("scripted_peer")
  let abilities = [
    ability(slot: 0, kind: target_mechanic.Caster, held: True),
    ability(slot: 1, kind: target_mechanic.Targeted, held: False),
  ]
  let #(sent, player) = swept(abilities:)
  assert player != 0 && player != creature_unit
    as "the entry's player is neither none nor the creature"
  assert presses_of(sent:, slot: 0) == [player, player]
    as "the Caster-kind ability's press and its second press name the player's own unit"
  assert releases_of(sent:, slot: 0) == [player]
    as "the release of its held key names the player's own unit"
  assert presses_of(sent:, slot: 1) == [0, creature_unit]
    as "the Targeted ability's press with no target names 0 and its press at the creature names the creature"
}

/// The 0x637 yaws the bot sent before its first press, in order.
fn yaws_before_the_first_press(sent sent: List(Frame)) -> List(Int) {
  list.take_while(sent, fn(frame) { frame.message_id != 0x009A })
  |> list.filter(fn(frame) { frame.message_id == 0x0637 })
  |> list.flat_map(fn(frame) {
    let assert Ok(report) = player_movement.decode(frame.body)
      as "the 0x637 decodes"
    list.filter_map(report.commands, fn(command) {
      case command {
        movement_command.Rotation(MovementRotation(yaw:, ..)) -> Ok(yaw)
        _ -> Error(Nil)
      }
    })
  })
}

/// The bot turns to the creature before a Caster-kind press: a 0x637 that sets the player's
/// facing toward the creature's place, from the player's own place, comes before the first 0x9a.
/// The server aims a spell's hit shape from the caster's facing. Facing the creature is the
/// server's own choice of scene, a marked guess: the client sets no facing for a Caster-kind spell.
pub fn the_bot_faces_the_creature_before_a_caster_kind_press_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("scripted_peer")
  let abilities = [ability(slot: 0, kind: target_mechanic.Caster, held: False)]
  let entry = entry_of(abilities:)
  let player =
    game_client.placed_at(game_client.unit_create_player_in(frames: entry))
  let assert Ok(creature) =
    game_client.creatures_created_in(frames: entry)
    |> list.find(fn(created) { created.unit_id == creature_unit })
  let there = game_client.placed_by_tail(tail: creature.tail)
  let toward =
    game_client.yaw_toward(from: #(player.0, player.2), target: #(
      there.0,
      there.2,
    ))
  assert float.absolute_value(toward) >. 0.01
    as "the creature does not stand in the direction the player already faces"
  let #(sent, _) = swept(abilities:)
  let assert [yaw] = yaws_before_the_first_press(sent:)
    as "one facing is sent before the first press"
  assert yaw == float32.to_bits(toward)
    as "the facing is the yaw from the player's place toward the creature's"
}
