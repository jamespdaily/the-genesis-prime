//// The account inventory's messages against the client vectors of the fact file: the take
//// request 0x839 as the client's writer 0x14007d840 makes it (`vector.opcode.0x839.body`), and
//// the list 0x96D, the arrival 0x975 and the removal 0x97C as the client's own reader takes them
//// back whole (`vector.opcode.0x96d.body`, `vector.opcode.0x975.body`,
//// `vector.opcode.0x97c.body`, and a changed entitlement 0x973 as
//// `vector.opcode.0x973.body`). Four fields of a held entry are read by the client and dropped
//// (0x140006000), so the schema marks each open.

import connection/intent_support
import genesis_prime/character/intent/character
import genesis_prime/connection/intent
import genesis_prime/data/message/account_entitlement_changed.{
  AccountEntitlementChanged,
}
import genesis_prime/data/message/account_item_added.{AccountItemAdded}
import genesis_prime/data/message/account_item_entry.{AccountItemEntry}
import genesis_prime/data/message/account_item_list.{AccountItemList}
import genesis_prime/data/message/account_item_removed.{AccountItemRemoved}
import genesis_prime/data/message/account_item_take_request.{
  AccountItemTakeRequest,
}
import gleam/list
import gleam/option
import simplifile
import support/message_support
import tools/message_generator
import tools/message_schema
import tools/owned_test

const large_entry_id = 0x0123456789ABCDEF

const large_entry_bytes = "efcdab89 67452301"

pub fn the_take_request_reads_the_clients_64_bit_entry_id_test() -> Nil {
  use <- owned_test.run(20_000)
  assert account_item_take_request.message_id == 0x0839
    as "opcode.0x839: the take request is message 0x839"
  let body = message_support.hex(large_entry_bytes)
  let request = AccountItemTakeRequest(entry_id: large_entry_id)
  message_support.assert_codec(
    name: "vector.opcode.0x839.body",
    body:,
    value: request,
    encode: account_item_take_request.encode,
    decode: account_item_take_request.decode,
  )
  assert intent.for_character(message_id: 0x0839, body:)
    == Ok(character.AccountItemTake(request:))
    as "the connection reads it into the character's take intent"
  assert intent_support.refused_as_undecoded(
    outcome: intent.for_character(
      message_id: 0x0839,
      body: intent_support.cut_short(body),
    ),
    message_id: 0x0839,
  )
    as "a body cut short is refused, which ends the connection"
}

/// The entry of the vectors with every field set.
fn full_entry() -> account_item_entry.AccountItemEntry {
  AccountItemEntry(
    entry_id: large_entry_id,
    account_item_id: 2485,
    field_3: 0x15,
    field_4: 1,
    realm_id: 7,
    character_id: 153,
  )
}

pub fn the_account_item_messages_match_the_clients_layout_test() -> Nil {
  use <- owned_test.run(20_000)
  assert account_item_list.message_id == 0x096D
  assert account_item_added.message_id == 0x0975
  assert account_item_removed.message_id == 0x097C
  message_support.assert_codec(
    name: "vector.opcode.0x96d.body",
    body: message_support.hex(
      "02000000 efcdab89 67452301 b5090000 f5019009 00000000 00002000 00000000 00004034 23120100 00000000 00000000 00",
    ),
    value: AccountItemList(entries: [
      full_entry(),
      AccountItemEntry(
        entry_id: 2,
        account_item_id: 0x11223344,
        field_3: 0,
        field_4: 0,
        realm_id: 0,
        character_id: 0,
      ),
    ]),
    encode: account_item_list.encode,
    decode: account_item_list.decode,
  )
  message_support.assert_codec(
    name: "vector.opcode.0x975.body",
    body: message_support.hex(
      "efcdab89 67452301 b5090000 f5019009 00000000 000000",
    ),
    value: AccountItemAdded(entry: full_entry()),
    encode: account_item_added.encode,
    decode: account_item_added.decode,
  )
  assert account_entitlement_changed.message_id == 0x0973
  message_support.assert_codec(
    name: "vector.opcode.0x973.body",
    body: message_support.hex("4b000000 17000000"),
    value: AccountEntitlementChanged(entitlement_id: 75, count: 23),
    encode: account_entitlement_changed.encode,
    decode: account_entitlement_changed.decode,
  )
  message_support.assert_codec(
    name: "vector.opcode.0x97c.body",
    body: message_support.hex(large_entry_bytes),
    value: AccountItemRemoved(entry_id: large_entry_id),
    encode: account_item_removed.encode,
    decode: account_item_removed.decode,
  )
  let assert Ok(text) = simplifile.read(message_generator.schema_path)
    as "the schema file reads"
  let assert Ok(schema) = message_schema.parse(text)
    as "the schema file is a schema"
  let assert Ok(entry) =
    list.find(schema.records, fn(record) { record.name == "account_item_entry" })
    as "the schema holds the entry record"
  assert list.filter_map(entry.fields, fn(field) {
      case option.is_some(field.open) {
        True -> Ok(field.name)
        False -> Error(Nil)
      }
    })
    == ["field_3", "field_4", "realm_id", "character_id"]
    as "the fields the client drops are marked open with their questions"
}
