//// The scripted server of the sweep's bot tests: abilities in bag slots, the entry of a player
//// holding them with a creature, and the server's confirmation of every press.

import bots/spell_sweep/expect.{type Expected, Expected}
import genesis_prime/data/message/cast_ability
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/spell_position.{SpellPosition}
import genesis_prime/data/message/spell_started.{SpellStarted}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/spell/target_mechanic.{type Kind}
import genesis_prime/unit/cast/frame as cast_frame
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result
import support/tutorial_bot_support.{type Peer}

/// The creature of the scripted entry: its unit id and its Creature2 row.
pub const creature_unit = 77

pub const creature_row = 73_492

/// An ability the sweep presses: Spell4Base `5000 + slot`, of the kind given. A cooldown row
/// holds a second press; a threshold row holds a cast open until the key is released.
pub fn ability(slot slot: Int, kind kind: Kind, held held: Bool) -> Expected {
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
    at_ally: False,
  )
}

/// The entry of a player holding the abilities in bag slots 0, 1, ... and a creature.
pub fn entry_of(abilities abilities: List(Expected)) -> List(Frame) {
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
/// press has an answer and a second press follows a first. `answering` runs with the bag slot
/// of each press before its answer is made, as a server does that acts while it answers.
pub fn confirming(
  peer peer: Peer,
  answering answering: fn(Int) -> Nil,
) -> fn(BitArray) -> #(List(Frame), BitArray) {
  fn(have) {
    let answers =
      list.filter_map(tutorial_bot_support.take_sent(peer:), fn(sent) {
        case sent.message_id {
          0x009A ->
            cast_ability.decode(sent.body)
            |> result.replace_error(Nil)
            |> result.map(fn(press) {
              answering(press.bag_index)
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
