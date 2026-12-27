//// The unit's intents (`genesis_prime/unit/intent/unit`) made from the body of the
//// message they come from, for the tests that give a rule of the unit the
//// message the client sent. The body is built as the connection's tests build
//// it, and the link-level reader reads it as the connection does, so a test of a
//// rule starts from the value the rule takes. A body the reader refuses is a
//// fault of the test.

import genesis_prime/connection/intent
import genesis_prime/data/message/ability_hold
import genesis_prime/data/message/cancel_buff
import genesis_prime/data/message/cancel_cast
import genesis_prime/data/message/cast_ability
import genesis_prime/data/message/cast_activate.{type CastActivate}
import genesis_prime/data/message/cast_bind_point.{type CastBindPoint}
import genesis_prime/data/message/cast_objective_ability.{
  type CastObjectiveAbility,
}
import genesis_prime/data/message/choose_resurrection.{type ChooseResurrection}
import genesis_prime/data/message/client_activate_unit.{type ClientActivateUnit}
import genesis_prime/data/message/client_side_interaction_result
import genesis_prime/data/message/innate_index_chosen.{type InnateIndexChosen}
import genesis_prime/data/message/item_use.{type ItemUse}
import genesis_prime/data/message/tradeskill_circuit_finish.{
  type TradeskillCircuitFinish,
}
import genesis_prime/data/message/tradeskill_craft.{type TradeskillCraft}
import genesis_prime/link/intent/reader
import genesis_prime/unit/intent/unit.{type Cast, type Kind, type Movement}
import gleam/bit_array

/// The body with its last byte cut off: the client's reader refuses it when the
/// body ends inside a field.
pub fn cut_short(body: BitArray) -> BitArray {
  let assert Ok(shorter) =
    bit_array.slice(body, 0, bit_array.byte_size(body) - 1)
    as "a body with a byte to cut"
  shorter
}

/// Whether the outcome is the refusal of a body the client's reader refuses, under
/// this message id.
pub fn refused_as_undecoded(
  outcome outcome: Result(intent, reader.Refusal),
  message_id message_id: Int,
) -> Bool {
  case outcome {
    Error(reader.NotDecoded(undecoded)) -> undecoded.message_id == message_id
    _ -> False
  }
}

fn intent(message_id message_id: Int, body body: BitArray) -> unit.Intent {
  let assert Ok(intent) = intent.for_unit(message_id:, body:)
    as "the body the test built is one the client's reader reads"
  intent
}

/// The movement message of this id with this body.
pub fn movement(message_id message_id: Int, body body: BitArray) -> Movement {
  let assert unit.Moving(movement:) = intent(message_id:, body:)
    as "the id is one of the movement messages"
  movement
}

/// The cast message of this id with this body.
pub fn cast(message_id message_id: Int, body body: BitArray) -> Cast {
  let assert unit.Casting(cast:) = intent(message_id:, body:)
    as "the id is one of the cast messages"
  cast
}

/// A 0x9a with this body.
pub fn pressed(body body: BitArray) -> Cast {
  cast(message_id: cast_ability.message_id, body:)
}

/// A 0x4db with this body.
pub fn held(body body: BitArray) -> Cast {
  cast(message_id: ability_hold.message_id, body:)
}

/// A 0x801 with this body.
pub fn cancelled(body body: BitArray) -> Cast {
  cast(message_id: cancel_cast.message_id, body:)
}

/// A 0x802 with this body.
pub fn buff_cancelled(body body: BitArray) -> Cast {
  cast(message_id: cancel_buff.message_id, body:)
}

/// A 0x805 with this body.
pub fn answered(body body: BitArray) -> Cast {
  cast(message_id: client_side_interaction_result.message_id, body:)
}

/// A 0x97 with this body.
pub fn activation(body body: BitArray) -> CastActivate {
  let assert unit.Activating(press:) =
    intent(message_id: cast_activate.message_id, body:)
    as "0x97 is the right-click of a unit"
  press
}

/// A 0x98 with this body.
pub fn binding(body body: BitArray) -> CastBindPoint {
  let assert unit.Binding(press:) =
    intent(message_id: cast_bind_point.message_id, body:)
    as "0x98 is the right-click of a bind point"
  press
}

/// A 0x84f with this body.
pub fn circuit_finishing(body body: BitArray) -> TradeskillCircuitFinish {
  let assert unit.CircuitFinishing(press:) =
    intent(message_id: tradeskill_circuit_finish.message_id, body:)
    as "0x84f is the finish of a circuit craft"
  press
}

/// A 0x852 with this body.
pub fn crafting(body body: BitArray) -> TradeskillCraft {
  let assert unit.Crafting(press:) =
    intent(message_id: tradeskill_craft.message_id, body:)
    as "0x852 is the press of a craft"
  press
}

/// A 0x9d with this body.
pub fn shortcut(body body: BitArray) -> CastObjectiveAbility {
  let assert unit.ShortcutPressed(press:) =
    intent(message_id: cast_objective_ability.message_id, body:)
    as "0x9d is the press of an objective's button"
  press
}

/// A 0xb3 with this body.
pub fn unit_activation(body body: BitArray) -> ClientActivateUnit {
  let assert unit.UnitActivated(activation:) =
    intent(message_id: client_activate_unit.message_id, body:)
    as "0xb3 is the use of a unit"
  activation
}

/// A 0x943 with this body.
pub fn item_use(body body: BitArray) -> ItemUse {
  let assert unit.ItemUsed(request:) =
    intent(message_id: item_use.message_id, body:)
    as "0x943 is the use of an item"
  request
}

/// A 0x15a with this body.
pub fn resurrection(body body: BitArray) -> ChooseResurrection {
  let assert unit.ResurrectionChosen(choice:) =
    intent(message_id: choose_resurrection.message_id, body:)
    as "0x15a is the choice of a resurrection"
  choice
}

/// A 0x16f with this body.
pub fn innate(body body: BitArray) -> InnateIndexChosen {
  let assert unit.InnateChosen(chosen:) =
    intent(message_id: innate_index_chosen.message_id, body:)
    as "0x16f is the choice of an innate"
  chosen
}

/// The kind and direction of a dash message of this id with this body.
pub fn dash(message_id message_id: Int, body body: BitArray) -> #(Kind, Int) {
  let assert unit.Dashing(kind:, direction:) = intent(message_id:, body:)
    as "the id is one of the dash messages"
  #(kind, direction)
}
