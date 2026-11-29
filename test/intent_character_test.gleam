//// The character's intents (`genesis_prime/game/intent/character`): the body of
//// each message the character takes decodes to its intent, and the same body cut
//// one byte short is refused under that message's own id. Expected values come
//// from these places.
//// - Each body is the message written by its own schema module (the layouts of
////   the client's readers, which `wire_client_message_test` reads against the
////   bytes the client sent in the recordings and `bit_stream_test` round-trips),
////   and the expected intent holds the record that was written.
//// - The reader of the client stops with 0x80070026 when a body ends inside a
////   field (`character_message_vector_test`), so a body cut short is refused,
////   except where the body is empty (a row says so).
//// - The routing table (`genesis_prime/game/routing`) is the second source of
////   the rows: the character's ids in it are exactly the rows here.

import genesis_prime/game/chat
import genesis_prime/game/intent/character
import genesis_prime/game/interaction
import genesis_prime/game/inventory
import genesis_prime/game/quest
import genesis_prime/game/routing.{InsideWorldMessage}
import genesis_prime/game/vendor_sale
import genesis_prime/message/action_set_save.{ActionSetSave}
import genesis_prime/message/action_set_tier_change.{ActionSetTierChange}
import genesis_prime/message/bit_stream
import genesis_prime/message/dialog_responses_shown.{DialogResponsesShown}
import genesis_prime/message/interaction_request.{InteractionRequest}
import genesis_prime/message/item_delete.{ItemDelete}
import genesis_prime/message/item_move.{ItemMove}
import genesis_prime/message/item_place.{ItemPlace}
import genesis_prime/message/item_split.{ItemSplit}
import genesis_prime/message/quest_abandon.{QuestAbandon}
import genesis_prime/message/quest_accept.{QuestAccept}
import genesis_prime/message/quest_ignore.{QuestIgnore}
import genesis_prime/message/quest_mention.{QuestMention}
import genesis_prime/message/quest_retry.{QuestRetry}
import genesis_prime/message/quest_track.{QuestTrack}
import genesis_prime/message/quest_turn_in.{QuestTurnIn}
import genesis_prime/message/replay_level_up.{ReplayLevelUp}
import genesis_prime/message/send_chat_line.{SendChatLine}
import genesis_prime/message/send_whisper.{SendWhisper}
import genesis_prime/message/vendor_buyback.{VendorBuyback}
import genesis_prime/message/vendor_purchase.{VendorPurchase}
import genesis_prime/message/vendor_sale.{VendorSale} as vendor_sale_message
import genesis_prime/message/vendor_sell_junk.{VendorSellJunk}
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/result
import owned_test

/// What the body cut one byte short gives.
type Cut {
  /// The client's reader refuses it, under the row's own id.
  Refused
  /// The body is empty, so there is no byte to cut.
  NothingToCut
}

type Row {
  Row(
    message_id: Int,
    body: BitArray,
    intent: character.Intent,
    cut: Cut,
    why: String,
  )
}

fn rows() -> List(Row) {
  let place = ItemPlace(location: 1, bag_index: 4)
  let other = ItemPlace(location: 1, bag_index: 9)
  let line =
    SendChatLine(
      channel_type: 1,
      channel_id: 0,
      text: [72, 105],
      formats: [],
      chat_message_id: 3,
    )
  let whisper =
    SendWhisper(
      target_name: [65, 98],
      target_realm_name: [],
      text: [72, 105],
      formats: [],
      chat_message_id: 4,
      account: 0,
    )
  let save =
    ActionSetSave(
      spell4_base_ids: [1, 2],
      action_set_index: 0,
      tier_changes: [ActionSetTierChange(spell4_base_id: 1, tier: 2)],
      amp_ids: [5],
    )
  [
    Row(
      0x01C3,
      bit_stream.must(line, send_chat_line.encode),
      character.Chat(chat.LineAsked(line:)),
      Refused,
      "0x01C3, a line on a channel",
    ),
    Row(
      0x01D4,
      bit_stream.must(whisper, send_whisper.encode),
      character.Chat(chat.WhisperAsked(whisper:)),
      Refused,
      "0x01D4, a whisper by name",
    ),
    Row(
      0x07A5,
      bit_stream.must(ReplayLevelUp(level: 7), replay_level_up.encode),
      character.LevelUpReplayed(ReplayLevelUp(level: 7)),
      Refused,
      "0x07A5, the fanfare of level 7",
    ),
    Row(
      0x00B1,
      bit_stream.must(save, action_set_save.encode),
      character.ActionSetSaved(save),
      Refused,
      "0x00B1, the ability builder's save",
    ),
    Row(
      0x07EA,
      bit_stream.must(
        InteractionRequest(unit_id: 77, kind: 2),
        interaction_request.encode,
      ),
      character.Interaction(
        interaction.RequestAsked(InteractionRequest(unit_id: 77, kind: 2)),
      ),
      Refused,
      "0x07EA, a request to talk to unit 77",
    ),
    Row(
      0x0356,
      bit_stream.must(DialogResponsesShown, dialog_responses_shown.encode),
      character.Interaction(interaction.ResponsesShownAsked(
        DialogResponsesShown,
      )),
      NothingToCut,
      "0x0356 carries nothing: the body is empty",
    ),
    Row(
      0x035B,
      bit_stream.must(
        QuestAccept(item: place, quest_id: 1234),
        quest_accept.encode,
      ),
      character.Quest(
        quest.AcceptAsked(QuestAccept(item: place, quest_id: 1234)),
      ),
      Refused,
      "0x035B, accept quest 1234",
    ),
    Row(
      0x0365,
      bit_stream.must(QuestRetry(quest_id: 1234), quest_retry.encode),
      character.Quest(quest.RetryAsked(QuestRetry(quest_id: 1234))),
      Refused,
      "0x0365, retry quest 1234",
    ),
    Row(
      0x035A,
      bit_stream.must(QuestAbandon(quest_id: 1234), quest_abandon.encode),
      character.Quest(quest.AbandonAsked(QuestAbandon(quest_id: 1234))),
      Refused,
      "0x035A, abandon quest 1234",
    ),
    Row(
      0x0360,
      bit_stream.must(
        QuestMention(quest_id: 1234, mentioned: 1),
        quest_mention.encode,
      ),
      character.Quest(
        quest.MentionAsked(QuestMention(quest_id: 1234, mentioned: 1)),
      ),
      Refused,
      "0x0360, mention quest 1234",
    ),
    Row(
      0x0364,
      bit_stream.must(
        QuestTrack(quest_id: 1234, tracked: 1),
        quest_track.encode,
      ),
      character.Quest(quest.TrackAsked(QuestTrack(quest_id: 1234, tracked: 1))),
      Refused,
      "0x0364, track quest 1234",
    ),
    Row(
      0x035E,
      bit_stream.must(
        QuestIgnore(quest_id: 1234, ignored: 1),
        quest_ignore.encode,
      ),
      character.Quest(
        quest.IgnoreAsked(QuestIgnore(quest_id: 1234, ignored: 1)),
      ),
      Refused,
      "0x035E, ignore quest 1234",
    ),
    Row(
      0x035D,
      bit_stream.must(
        QuestTurnIn(quest_id: 1234, reward_id: 2, by_communicator: 0),
        quest_turn_in.encode,
      ),
      character.QuestTurnedIn(QuestTurnIn(
        quest_id: 1234,
        reward_id: 2,
        by_communicator: 0,
      )),
      Refused,
      "0x035D, turn in quest 1234",
    ),
    Row(
      0x0182,
      bit_stream.must(ItemMove(from: place, to: other), item_move.encode),
      character.Inventory(
        inventory.MoveRequested(ItemMove(from: place, to: other)),
      ),
      Refused,
      "0x0182, move an item",
    ),
    Row(
      0x017D,
      bit_stream.must(
        ItemSplit(item_guid: 99, to: other, count: 2),
        item_split.encode,
      ),
      character.Inventory(
        inventory.SplitRequested(ItemSplit(item_guid: 99, to: other, count: 2)),
      ),
      Refused,
      "0x017D, split a stack",
    ),
    Row(
      0x0149,
      bit_stream.must(ItemDelete(place:), item_delete.encode),
      character.Inventory(inventory.DeleteRequested(ItemDelete(place:))),
      Refused,
      "0x0149, destroy an item",
    ),
    Row(
      0x00BE,
      bit_stream.must(
        VendorPurchase(unique_id: 6, quantity: 3),
        vendor_purchase.encode,
      ),
      character.Purchase(VendorPurchase(unique_id: 6, quantity: 3)),
      Refused,
      "0x00BE, buy from the open vendor",
    ),
    Row(
      0x00BB,
      bit_stream.must(VendorBuyback(buyback_id: 8), vendor_buyback.encode),
      character.BuyBack(VendorBuyback(buyback_id: 8)),
      Refused,
      "0x00BB, buy back",
    ),
    Row(
      0x0166,
      bit_stream.must(
        VendorSale(place:, quantity: 2),
        vendor_sale_message.encode,
      ),
      character.Sale(vendor_sale.StackAsked(VendorSale(place:, quantity: 2))),
      Refused,
      "0x0166, sell a stack",
    ),
    Row(
      0x0167,
      bit_stream.must(VendorSellJunk, vendor_sell_junk.encode),
      character.Sale(vendor_sale.JunkAsked(VendorSellJunk)),
      NothingToCut,
      "0x0167, sell junk: the body is empty",
    ),
  ]
}

fn cut_short(body: BitArray) -> BitArray {
  let assert Ok(shorter) =
    bit_array.slice(body, 0, bit_array.byte_size(body) - 1)
    as "a body with a byte to cut"
  shorter
}

pub fn every_row_of_the_routing_table_the_character_owns_decodes_to_its_intent_or_is_refused_by_its_own_id_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(rows(), fn(row) {
    let named = "0x" <> int.to_base16(row.message_id) <> ": " <> row.why
    assert character.decode(message_id: row.message_id, body: row.body)
      == Ok(row.intent)
      as { named <> " decodes to the row's intent" }
    case row.cut {
      NothingToCut -> Nil
      Refused -> {
        assert refused_as_undecoded(
          character.decode(
            message_id: row.message_id,
            body: cut_short(row.body),
          ),
          row.message_id,
        )
          as { named <> " cut short is refused under its own id" }
      }
    }
  })
  // The rows are the table's rows of the character, no more and no fewer.
  let owned =
    routing.message_ids(arrival: InsideWorldMessage)
    |> list.filter(fn(message_id) {
      result.map(
        routing.placed(arrival: InsideWorldMessage, message_id:),
        fn(routed) { routed.owner },
      )
      == Ok(routing.Character)
      || result.map(
        routing.placed(arrival: InsideWorldMessage, message_id:),
        fn(routed) { routed.owner },
      )
      == Ok(routing.CharacterAfterUnit)
    })
    |> list.sort(int.compare)
  assert owned
    == list.map(rows(), fn(row) { row.message_id }) |> list.sort(int.compare)
    as "the character's rows of the routing table are the rows of this test"
  // A message of another owner is not the character's.
  assert character.decode(message_id: 0x07E0, body: <<>>)
    == Error(character.NotTheCharacters(message_id: 0x07E0))
    as "0x07E0 is the link's"
}

fn refused_as_undecoded(
  outcome: Result(character.Intent, character.Refusal),
  message_id: Int,
) -> Bool {
  case outcome {
    Error(character.NotDecoded(undecoded)) -> undecoded.message_id == message_id
    _ -> False
  }
}
