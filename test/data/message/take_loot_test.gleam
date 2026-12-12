//// The client's take of one loot (0x014F, `genesis_prime/data/message/take_loot`), its vacuum
//// (0x01AD, `loot_vacuum`) and the server's answer that the loot was taken (0x08A5,
//// `loot_taken`). Expected values come from these places.
//// - `opcode.0x14f`: the client registers a writer only (the oracle answers `no_reader` for
////   0x14F), so no reader settles the vectors and the writer's widths are their source: the
////   writer 0x14039cff0 writes two u32 and one bit (65 bits, nine bytes, the bit in the lowest bit
////   of the ninth), and 0x14039cff0 gives the first u32 the owner's unit id (the loot
////   manager's entry word 4) and the second the loot id, the bit saying the take is of the one
////   item the loot window asked for.
//// - `opcode.0x1ad`: the vacuum has no body; a body with a byte in it is more than the client
////   writes.
//// - `opcode.0x8a5`: the client's reader 0x1400a4c30 reads two u32 (the owner's unit id and the
////   looter's) and one loot item (0x1400a4920); the answer is dispatched to 0x1403db050, which
////   removes the pickup unit.
//// A body one byte short ends inside the bit, and a body with more than the seven padding bits
//// unread is refused by the reader's end check, so the 11 and 13 byte rows of the brief are
//// refused as trailing bytes, as the 10 byte row is.

import code_rule/repository
import genesis_prime/data/message/client_message
import genesis_prime/data/message/loot_vacuum.{LootVacuum}
import genesis_prime/data/message/take_loot.{TakeLoot}
import gleam/list
import gleam/option.{None, Some}
import simplifile
import support/message_support
import tools/message_schema
import tools/owned_test

pub fn take_loot_decodes_owner_id_and_bit_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    #(7, 0xC000_0001, 0, "the one bit clear: the click's take"),
    #(7, 0xC000_0001, 1, "the one bit set: the loot window's take of one item"),
    #(0xFFFF_FFFF, 0xFFFF_FFFF, 1, "the highest ids, from the writer's widths"),
    #(0, 0, 0, "the lowest ids"),
  ]
  list.each(rows, fn(row) {
    let #(owner, loot, bit, why) = row
    let body = message_support.packed([#(32, owner), #(32, loot), #(1, bit)])
    message_support.assert_codec(
      name: why,
      body:,
      value: TakeLoot(owner_unit_id: owner, loot_id: loot, one_item: bit),
      encode: take_loot.encode,
      decode: take_loot.decode,
    )
    assert client_message.decode(message_id: take_loot.message_id, body:)
      == Ok(
        client_message.TakeLoot(message: TakeLoot(
          owner_unit_id: owner,
          loot_id: loot,
          one_item: bit,
        )),
      )
      as { why <> ", under message 0x014F" }
  })
  assert message_support.packed([#(32, 7), #(32, 9), #(1, 1)])
    == <<7, 0, 0, 0, 9, 0, 0, 0, 1>>
    as "the owner's u32, the loot id's u32, then the bit in the lowest bit of the ninth byte"
}

pub fn take_loot_short_body_ends_connection_test() -> Nil {
  use <- owned_test.run(5000)
  let whole = message_support.packed([#(32, 7), #(32, 9), #(1, 1)])
  let rows = [
    #(<<>>, "an empty body"),
    #(<<7, 0, 0, 0>>, "only the owner"),
    #(
      <<7, 0, 0, 0, 9, 0, 0, 0>>,
      "eight bytes: the bit is past the end of data",
    ),
    #(<<whole:bits, 0>>, "ten bytes: a whole byte unread after the bit"),
    #(<<whole:bits, 0, 0>>, "eleven bytes"),
    #(<<whole:bits, 0, 0, 0, 0>>, "thirteen bytes"),
  ]
  list.each(rows, fn(row) {
    let #(body, why) = row
    let assert Error(_) = take_loot.decode(body) as why
    let assert Error(_) =
      client_message.decode(message_id: take_loot.message_id, body:)
      as { why <> ", under message 0x014F" }
  })
  let assert Ok(_) = take_loot.decode(whole)
    as "the nine bytes the client writes are read, so the refusals above are of the length"
  Nil
}

pub fn vacuum_decodes_an_empty_body_test() -> Nil {
  use <- owned_test.run(5000)
  message_support.assert_codec(
    name: "the vacuum",
    body: <<>>,
    value: LootVacuum,
    encode: loot_vacuum.encode,
    decode: loot_vacuum.decode,
  )
  assert client_message.decode(message_id: loot_vacuum.message_id, body: <<>>)
    == Ok(client_message.LootVacuum(message: LootVacuum))
    as "an empty body under message 0x01AD"
  let assert Error(_) = loot_vacuum.decode(<<0>>)
    as "a byte in the body is more than the client writes"
  let assert Error(_) =
    client_message.decode(message_id: loot_vacuum.message_id, body: <<0>>)
    as "a byte under 0x01AD is refused"
  Nil
}

/// What the schema says of each of the three messages: its id, its direction word, the names of
/// its fields in wire order.
const messages = [
  #("take_loot", 0x014F, "client to server", [
    "owner_unit_id",
    "loot_id",
    "one_item",
  ]),
  #("loot_vacuum", 0x01AD, "client to server", []),
  #("loot_taken", 0x08A5, "server to client", [
    "owner_unit_id",
    "looter_unit_id",
    "item",
  ]),
]

pub fn take_and_vacuum_schema_evidence_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert Ok(text) =
    simplifile.read("src/genesis_prime/data/message/schema.toml")
    as "the schema file could not be read"
  let assert Ok(schema) = message_schema.parse(text)
    as "the schema file is not a schema"
  let fact_keys = repository.fact_keys()
  list.each(messages, fn(row) {
    let #(name, id, direction, field_names) = row
    let assert Ok(message) =
      list.find(schema.messages, fn(message) { message.name == name })
      as { name <> " is declared in the schema" }
    assert message.id == id as { name <> ": its message number" }
    assert message.direction
      == case direction {
        "client to server" -> message_schema.ClientToServer
        _ -> message_schema.ServerToClient
      }
      as { name <> ": the way it travels" }
    assert list.contains(fact_keys, message.evidence)
      as {
        name
        <> ": its evidence "
        <> message.evidence
        <> " is a key of the fact file"
      }
    assert list.map(message.fields, fn(field) { field.name }) == field_names
      as { name <> ": its fields in wire order" }
    // One row per field: its evidence is a fact key, and it is named by a fact or open.
    list.each(message.fields, fn(field) {
      let why = name <> "." <> field.name
      let assert Some(evidence) = field.evidence
        as { why <> " names its evidence" }
      assert list.contains(fact_keys, evidence)
        as {
          why <> ": its evidence " <> evidence <> " is a key of the fact file"
        }
      case field.named_by, field.open {
        Some(key), None -> {
          assert list.contains(fact_keys, key)
            as { why <> ": named by " <> key <> ", a key of the fact file" }
          Nil
        }
        None, Some(_question) -> Nil
        _, _ ->
          panic as {
            why <> " is named by a fact or open, never both or neither"
          }
      }
    })
  })
  // The answer's looter is the player's unit id, which the client names; no field is open.
  let assert Ok(taken) =
    list.find(schema.messages, fn(message) { message.name == "loot_taken" })
    as "loot_taken is declared"
  assert list.all(taken.fields, fn(field) { field.open == None })
    as "0x1400a4c30 and 0x1403db050 settle every field of 0x08A5"
}
