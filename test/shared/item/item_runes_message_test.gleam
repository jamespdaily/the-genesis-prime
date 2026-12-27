//// The runes of a filled item in the messages that describe it: the item message 0x111, the
//// record of a chat link and the buyback entry, each with the stored rune slot word and the
//// Item2 ids (`opcode.0x56d`: the word is the one an item message carries).

import genesis_prime/character/chat/chat
import genesis_prime/character/vendor/vendor_sale
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/chat_format
import genesis_prime/data/message/chat_format_item_guid.{ChatFormatItemGuid}
import genesis_prime/data/message/chat_line_accepted
import genesis_prime/data/message/item_added
import genesis_prime/data/message/send_chat_line.{SendChatLine}
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/shared/item/buyback
import genesis_prime/shared/item/item_frame
import gleam/list
import support/character_intent_support
import support/character_tables
import support/chat_support
import support/fixture_tables
import support/rune_support
import tools/owned_test

pub fn an_items_messages_carry_its_runes_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let types = [
    rune_support.fusion,
    rune_support.fire,
    rune_support.fire,
    rune_support.fire,
    rune_support.fire,
  ]
  let ids = [0, 78_240, 0, 0, 0]
  let slot_word = rune_support.word(types:)
  let item =
    rune_support.holding(
      item: rune_support.worn(guid: 60, item2_id: 69_754, index: 0),
      types:,
      ids:,
    )

  let frame =
    item_frame.held_item_frame(tables:, item:, now_unix_ms: 0, reason: 0)
  let assert Ok(added) = item_added.decode(frame.body) as "the frame reads"
  assert added.held_item.item.rune_slots == slot_word
  assert added.held_item.item.socketed_rune_item_ids == ids

  let assert Ok(line) =
    send_chat_line.encode(SendChatLine(
      channel_type: 4,
      channel_id: 0,
      text: bit_stream.utf16_units("see [Chest]"),
      formats: [
        chat_format.ItemGuid(ChatFormatItemGuid(
          start: 4,
          end: 11,
          item_guid: 60,
        )),
      ],
      chat_message_id: 1,
    ))
    as "the line fits its fields"
  let #(_, effects) =
    chat.take(
      chat: chat.new(speaker: chat_support.speaker(), next_whisper: 0),
      asked: character_intent_support.chat(
        message_id: send_chat_line.message_id,
        body: line,
      ),
      realm_name: "Test Realm",
      connection: ConnectionId(1),
      tables: character_tables.shared(),
      dev_commands: False,
      items: [item],
    )
  let accepted: chat_line_accepted.ChatLineAccepted =
    chat_support.accepted(effects)
  let assert [record] = accepted.items as "the link has a record"
  assert record.rune_slots == slot_word
  assert record.socketed_rune_item_ids == ids

  let entry =
    vendor_sale.buyback_entry_message(
      tables:,
      entry: buyback.BuybackEntry(
        buyback_id: 1,
        item2_id: item.item2_id,
        item_guid: item.item_guid,
        quantity: 1,
        words: item.words,
        currency_type_id: 1,
        amount: 5,
      ),
    )
  assert entry.rune_slots == slot_word
  assert [
      entry.socketed_rune_item_id_1,
      entry.socketed_rune_item_id_2,
      entry.socketed_rune_item_id_3,
      entry.socketed_rune_item_id_4,
      entry.socketed_rune_item_id_5,
      entry.socketed_rune_item_id_6,
      entry.socketed_rune_item_id_7,
      entry.socketed_rune_item_id_8,
    ]
    == list.append(ids, [0, 0, 0])
}
