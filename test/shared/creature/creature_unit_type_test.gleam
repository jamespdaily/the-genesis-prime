//// Whether a creature may move (`genesis_prime/shared/creature/creature_unit_type`).
//// Expected values are the rule itself, a server choice: a Turret
//// never moves, a destructible neither moves nor fights, and a NonPlayer moves unless it
//// is placed as part of a map object,
//// the world database's `active_prop_id` not 0. A plant is sent as the client's harvest
//// node, unit type 5 with the Creature2 id as its type data (`opcode.0x262.harvest`).

import genesis_prime/data/message/unit_create_creature
import genesis_prime/shared/creature/creature_unit
import genesis_prime/shared/creature/creature_unit_type.{
  Destructible, Harvest, NonPlayer, Plant, Turret,
}
import gleam/list
import support/tutorial_bot_support
import tools/owned_test

pub fn a_destructible_stands_and_never_fights_test() -> Nil {
  use <- owned_test.run(5000)
  // 0x140649e20: unit type 2 is Destructible. That it neither moves nor fights is
  // the game rule.
  assert creature_unit_type.of_entity_type(entity_type: 2) == Ok(Destructible)
  assert creature_unit_type.entity_type(unit_type: Destructible) == 2
  assert !creature_unit_type.is_fighting(entity_type: 2)
  assert !creature_unit_type.can_move(
    unit_type: Destructible,
    world_object_id: 0,
  )
  assert !creature_unit_type.can_move(
    unit_type: Destructible,
    world_object_id: 1_238_827,
  )
}

pub fn a_plant_is_sent_as_a_harvest_node_and_never_fights_or_moves_test() -> Nil {
  use <- owned_test.run(5000)
  let assert Ok(unit) =
    unit_create_creature.decode(
      tutorial_bot_support.created_beast(unit_id: 5).body,
    )
    as "the created Beast's 0x262 decodes"
  assert creature_unit_type.entity_type(unit_type: Plant) == 5
  assert creature_unit.body(unit:, unit_type: Plant)
    == creature_unit.body(unit:, unit_type: Harvest)
    as "the client reads a plant's 0x262 as a harvest node's"
  assert !creature_unit_type.can_move(unit_type: Plant, world_object_id: 0)
  assert !creature_unit_type.is_fighting(entity_type: 5)
  assert creature_unit_type.of_entity_type(entity_type: 5) == Ok(Harvest)
    as "the number 5 alone says no more than a harvest node; the creature's row makes a plant"
}

pub fn only_creation_type_13_is_a_turret_test() -> Nil {
  use <- owned_test.run(5000)
  assert creature_unit_type.of_creation_type(creation_type: 2) == Destructible
    as "a Creature2 row of CreationTypeEnum 2 is a destructible (`Creature2.CreationTypeEnum`)"
  assert creature_unit_type.of_creation_type(creation_type: 13) == Turret
    as "a Creature2 row of CreationTypeEnum 13 is a Turret, as the world database spawns it"
  list.each([0, 1, 4, 12, 14, 18, 20, 25, 26, 100], fn(creation_type) {
    assert creature_unit_type.of_creation_type(creation_type:) == NonPlayer
      as "any other creation type, a refused one included, is a NonPlayer (server choice)"
  })
}

pub fn a_nonplayer_with_no_map_object_moves_test() -> Nil {
  use <- owned_test.run(5000)
  assert creature_unit_type.can_move(unit_type: NonPlayer, world_object_id: 0)
}

pub fn a_nonplayer_placed_as_part_of_a_map_object_never_moves_test() -> Nil {
  use <- owned_test.run(5000)
  assert !creature_unit_type.can_move(
    unit_type: NonPlayer,
    world_object_id: 1_238_827,
  )
}

pub fn a_turret_never_moves_with_or_without_a_map_object_test() -> Nil {
  use <- owned_test.run(5000)
  assert !creature_unit_type.can_move(unit_type: Turret, world_object_id: 0)
  assert !creature_unit_type.can_move(
    unit_type: Turret,
    world_object_id: 1_238_827,
  )
}
