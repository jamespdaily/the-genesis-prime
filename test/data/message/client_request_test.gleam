//// A message whose entry in the message schema names its feature reaches the process its
//// feature's folder names, and no other, and a body the client's reader would refuse is refused
//// under its own id. The bodies are made from the schema's field widths
//// (`support/routed_message`), so a message added to a feature is read here with no line of its
//// own. Which value each field holds is the codec's (`client_message_test`); what the feature
//// does with it is the feature's own test.

import connection/intent_support
import genesis_prime/connection/intent
import genesis_prime/data/message/client_message
import genesis_prime/link/intent/reader.{NotTheOwners}
import genesis_prime/link/routing.{
  AtCharacterSelect, AtWorld, BeforeHelloReply, CharacterAfterUnit,
  InsideWorldMessage, OnItsOwn, Unit,
}
import gleam/list
import gleam/option.{Some}
import gleam/result
import support/routed_message
import tools/message_schema
import tools/owned_test

pub fn a_message_that_names_its_feature_is_read_for_its_process_and_no_other_test() -> Nil {
  use <- owned_test.run(10_000)
  let bodies = routed_message.bodies()
  list.each(
    [message_schema.UnitProcess, message_schema.CharacterProcess],
    fn(process) {
      assert list.any(bodies, fn(sample) {
        option.map({ sample.0 }.route, fn(route) { route.process })
        == Some(process)
      })
        as "messages of the schema name a feature of each process"
    },
  )
  let rows =
    list.append(
      routing.message_ids(OnItsOwn),
      routing.message_ids(InsideWorldMessage),
    )
  list.each(bodies, fn(sample) {
    let #(message_schema.Message(id: message_id, name:, route:, ..), body) =
      sample
    let assert Some(route) = route as name
    let #(owner, taker) = case route.process {
      message_schema.UnitProcess -> #(Unit, reader.Unit)
      message_schema.CharacterProcess -> #(CharacterAfterUnit, reader.Character)
    }
    let assert Ok(decoded) = client_message.decode(message_id:, body:) as name
    assert client_message.encode(decoded) == Ok(body) as name
    // One route: inside 0x038C with the player in the world.
    assert list.count(rows, fn(id) { id == message_id }) == 1
      as { name <> " has one row" }
    let assert Ok(row) =
      routing.routed(stage: AtWorld, arrival: InsideWorldMessage, message_id:)
      as { name <> " is taken in the world, inside 0x038C" }
    assert row.owner == owner as name
    list.each([BeforeHelloReply, AtCharacterSelect], fn(stage) {
      assert routing.route(stage:, arrival: InsideWorldMessage, message_id:)
        == Error(Nil)
        as { name <> " is taken in the world only" }
    })
    assert intent.owner_of(decoded) == taker as name
    list.each(readings(message_id:, body:), fn(reading) {
      let #(asked, read) = reading
      case asked == taker {
        True -> {
          assert result.is_ok(read) as name
        }
        False -> {
          assert read == Error(NotTheOwners(asked, message_id)) as name
        }
      }
    })
    case body {
      <<>> -> Nil
      _ -> {
        let assert Ok(read) =
          list.key_find(
            readings(message_id:, body: intent_support.cut_short(body)),
            taker,
          )
          as name
        assert intent_support.refused_as_undecoded(outcome: read, message_id:)
          as { name <> " cut short is refused under its own id" }
      }
    }
  })
}

/// What each owner's reading of a body gives, without the intent, since each has its own type.
fn readings(message_id message_id: Int, body body: BitArray) {
  [
    #(reader.Link, result.replace(intent.for_link(message_id:, body:), Nil)),
    #(reader.Unit, result.replace(intent.for_unit(message_id:, body:), Nil)),
    #(
      reader.Character,
      result.replace(intent.for_character(message_id:, body:), Nil),
    ),
  ]
}
