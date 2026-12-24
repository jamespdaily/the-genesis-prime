//// A message whose entry in the message schema names its feature reaches that feature's process,
//// and no other, and a body the client's reader would refuse is refused under its own id. The
//// bodies are made from the schema's field widths (`support/routed_message`), so a message added
//// to a feature is read here with no line of its own. Which value each field holds is the
//// codec's (`client_message_test`); what the feature does with it is the feature's own test.

import connection/intent_support
import genesis_prime/connection/intent
import genesis_prime/data/message/client_message
import genesis_prime/link/intent/reader.{NotTheOwners}
import genesis_prime/link/routing.{
  AtCharacterSelect, AtWorld, BeforeHelloReply, CharacterAfterUnit,
  InsideWorldMessage, OnItsOwn,
}
import gleam/list
import gleam/result
import support/routed_message
import tools/message_schema
import tools/owned_test

pub fn a_message_that_names_its_feature_is_read_for_its_process_and_no_other_test() -> Nil {
  use <- owned_test.run(10_000)
  let bodies = routed_message.bodies()
  assert bodies != [] as "messages of the schema name their feature"
  let rows =
    list.append(
      routing.message_ids(OnItsOwn),
      routing.message_ids(InsideWorldMessage),
    )
  list.each(bodies, fn(sample) {
    let #(message_schema.Message(id: message_id, name:, ..), body) = sample
    let assert Ok(decoded) = client_message.decode(message_id:, body:) as name
    assert client_message.encode(decoded) == Ok(body) as name
    // One route: taken after the unit, so inside 0x038C with the player in the world.
    assert list.count(rows, fn(id) { id == message_id }) == 1
      as { name <> " has one row" }
    let assert Ok(row) =
      routing.routed(stage: AtWorld, arrival: InsideWorldMessage, message_id:)
      as { name <> " is taken in the world, inside 0x038C" }
    assert row.owner == CharacterAfterUnit as name
    list.each([BeforeHelloReply, AtCharacterSelect], fn(stage) {
      assert routing.route(stage:, arrival: InsideWorldMessage, message_id:)
        == Error(Nil)
        as { name <> " is taken in the world only" }
    })
    assert intent.owner_of(decoded) == reader.Character as name
    assert result.is_ok(intent.for_character(message_id:, body:)) as name
    assert intent.for_link(message_id:, body:)
      == Error(NotTheOwners(reader.Link, message_id))
      as name
    assert intent.for_unit(message_id:, body:)
      == Error(NotTheOwners(reader.Unit, message_id))
      as name
    case body {
      <<>> -> Nil
      _ -> {
        assert intent_support.refused_as_undecoded(
          outcome: intent.for_character(
            message_id:,
            body: intent_support.cut_short(body),
          ),
          message_id:,
        )
          as { name <> " cut short is refused under its own id" }
      }
    }
  })
}
