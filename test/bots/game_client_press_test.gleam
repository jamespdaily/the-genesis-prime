//// A bot's press picks its message by the ability's targeting kind, as the client's cast
//// check does (`CheckCastTarget` 0x14039a040): a Ground ability's press is 0x009B with the
//// point, any other kind's is 0x009A.

import bots/game_client
import genesis_prime/data/message/cast_ability
import genesis_prime/data/message/cast_ability_at_point.{CastAbilityAtPoint}
import genesis_prime/data/message/float32
import genesis_prime/shared/spell/target_mechanic
import gleam/list
import tools/owned_test

pub fn a_ground_ability_is_pressed_with_0x009b_test() -> Nil {
  use <- owned_test.run(5000)
  let press = fn(kind) {
    game_client.press_message(
      kind:,
      client_cast_id: 7,
      bag_index: 2,
      target: 1000,
      point: #(1.5, -2.25, 3.0),
    )
  }
  let assert Ok(placed) =
    cast_ability_at_point.encode(CastAbilityAtPoint(
      client_cast_id: 7,
      bag_index: 2,
      x: float32.to_bits(1.5),
      y: float32.to_bits(-2.25),
      z: float32.to_bits(3.0),
    ))
  assert press(target_mechanic.Ground)
    == #(cast_ability_at_point.message_id, placed)
    as "a Ground ability is pressed at its point"
  list.each([target_mechanic.Caster, target_mechanic.Targeted], fn(kind) {
    assert press(kind)
      == #(
        cast_ability.message_id,
        game_client.press_body(
          client_cast_id: 7,
          bag_index: 2,
          target: 1000,
          press: 1,
        ),
      )
      as "any other ability is pressed with 0x009A"
  })
}
