//// What the sweep's bot sends and when, read from a scripted server: a Caster-kind ability is
//// pressed, pressed again inside its cooldown and released naming the player's own unit id, as
//// the client's picker names it (`PickCastTarget 0x14055bdc0`), and the bot turns to the
//// creature before its first press.

import bots/game_client
import bots/socket_read
import bots/spell_sweep
import bots/spell_sweep/expect.{type Expected}
import genesis_prime/data/message/ability_hold
import genesis_prime/data/message/cast_ability
import genesis_prime/data/message/float32
import genesis_prime/data/message/movement_command
import genesis_prime/data/message/movement_rotation.{MovementRotation}
import genesis_prime/data/message/player_movement
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/spell/target_mechanic
import gleam/float
import gleam/list
import gleam/option.{None}
import support/scripted_sweep_support
import support/tutorial_bot_support
import tools/owned_test
import unitest

/// A sweep of the abilities on a scripted server, and every message the bot sent, in order,
/// with the player's unit id.
fn swept(abilities abilities: List(Expected)) -> #(List(Frame), Int) {
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let entry = scripted_sweep_support.entry_of(abilities:)
  let _sweep =
    spell_sweep.sweep(
      seat: spell_sweep.Seat(
        game: peer.game,
        entry:,
        creature: scripted_sweep_support.creature_unit,
        // The scripted sweep has no tier pass, so the character is never played again.
        character_id: 0,
        read: scripted_sweep_support.confirming(peer:, answering: fn(_) { Nil }),
        advance: fn(_) { Nil },
        crashes: fn() { [] },
        mate: None,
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
    scripted_sweep_support.ability(
      slot: 0,
      kind: target_mechanic.Caster,
      held: True,
    ),
    scripted_sweep_support.ability(
      slot: 1,
      kind: target_mechanic.Targeted,
      held: False,
    ),
  ]
  let #(sent, player) = swept(abilities:)
  assert player != 0 && player != scripted_sweep_support.creature_unit
    as "the entry's player is neither none nor the creature"
  assert presses_of(sent:, slot: 0) == [player, player]
    as "the Caster-kind ability's press and its second press name the player's own unit"
  assert releases_of(sent:, slot: 0) == [player]
    as "the release of its held key names the player's own unit"
  assert presses_of(sent:, slot: 1) == [0, scripted_sweep_support.creature_unit]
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
  let abilities = [
    scripted_sweep_support.ability(
      slot: 0,
      kind: target_mechanic.Caster,
      held: False,
    ),
  ]
  let entry = scripted_sweep_support.entry_of(abilities:)
  let player =
    game_client.placed_at(game_client.unit_create_player_in(frames: entry))
  let assert Ok(creature) =
    game_client.creatures_created_in(frames: entry)
    |> list.find(fn(created) {
      created.unit_id == scripted_sweep_support.creature_unit
    })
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
