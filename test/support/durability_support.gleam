//// What the connection tests of wear and repair share: a player in the world who holds the
//// items a test names, at Dorian Walker who stocks Item2 14838, the store's answers, and the
//// frames a wear and a repair write. The frames are built from the values a test names.

import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state.{Settings} as _
import genesis_prime/data/message/combat_log
import genesis_prime/data/message/currency_changed.{CurrencyChanged}
import genesis_prime/data/message/float32
import genesis_prime/data/message/generic_error
import genesis_prime/data/message/item_added
import genesis_prime/data/message/item_durability_changed
import genesis_prime/data/message/vendor_repair_done
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/socket/exchange.{AskStore, FromStore} as _
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type ConnectionStep}
import genesis_prime/platform/store/store.{
  type HeldItem, HeldCurrency, ItemWords,
}
import genesis_prime/shared/unit/faction_level
import genesis_prime/unit/exchange.{type Request} as _
import gleam/list
import gleam/option.{type Option, None, Some}
import support/connection_rule_support as support
import support/game_connection_support as connection_support
import support/item_builder
import support/message_support
import support/vendor_support

/// A stack of one of Item2 `item2_id` that has lost `lost` points of durability.
pub fn item(
  guid guid: Int,
  item2_id item2_id: Int,
  location location: Int,
  bag_index bag_index: Int,
  lost lost: Int,
) -> HeldItem {
  item_builder.made(
    item_guid: guid,
    item2_id: Item2Id(item2_id),
    stack: store.NewStack(
      location:,
      bag_index:,
      stack_count: 1,
      words: ItemWords(..store.plain_words, durability_lost: lost),
    ),
  )
}

/// The store gave an Exile these items and `credits` and the map took it: the state and the
/// step of the entry, with the health the last save kept.
pub fn entered(
  items items: List(HeldItem),
  credits credits: Int,
  saved_health saved_health: Option(Int),
) -> #(game_connection.State, ConnectionStep(Request)) {
  let vendors = vendor_support.stocking(creature_ids: [74_812])
  let fresh =
    connection_support.accepted(
      Settings(..connection_support.settings(), vendors:),
    ).0
  let character =
    store.Character(
      ..connection_support.world_character(),
      faction_id: faction_level.exile_faction,
    )
  let #(state, taken) =
    connection_support.joining_holding_currencies(
      in_character_select: connection_support.in_select_from(fresh),
      character:,
      saved_health:,
      saved_experience: None,
      quests: [],
      items:,
      currencies: [HeldCurrency(currency_type_id: 1, amount: credits)],
      action_sets: connection_support.no_action_sets(),
      reputations: [],
    )
  connection_support.map_joined(state:, taken:)
}

/// A living player with these items and credits, its vendor window open.
pub fn at_the_vendor(
  items items: List(HeldItem),
  credits credits: Int,
) -> game_connection.State {
  vendor_support.at_the_vendor(
    state: entered(items:, credits:, saved_health: None).0,
  )
}

/// The client's 0x14C: the item's guid (0 for all), the guild id (0 for none) and the limit.
pub fn repair_body(
  guid guid: Int,
  guild guild: Int,
  limit limit: Int,
) -> BitArray {
  <<guid:size(64)-little, guild:size(64)-little, limit:size(64)-little>>
}

/// The player's repair, read by the connection.
pub fn repair(
  state state: game_connection.State,
  guid guid: Int,
  guild guild: Int,
  limit limit: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  connection_support.read(
    state:,
    bytes: connection_support.world_message(
      message_id: 0x014C,
      body: repair_body(guid:, guild:, limit:),
    ),
  )
}

/// What the step asks of the player's items, if it ends in such an ask.
pub fn items_asked(
  taken taken: ConnectionStep(Request),
) -> Option(store.ItemsRequest) {
  case support.asked(taken) {
    Some(step.Ask(request: AskStore(store.Items(request:)), ..)) ->
      Some(request)
    _ -> None
  }
}

/// The store's answer to the items ask of the step.
pub fn answered(
  state state: game_connection.State,
  taken taken: ConnectionStep(Request),
  answer answer: store.ItemsAnswer,
) -> #(game_connection.State, ConnectionStep(Request)) {
  connection_support.answer(
    state:,
    taken:,
    outcome: step.Answer(FromStore(store.ForItems(answer))),
  )
}

/// The frames of the step with one of these message ids, in order.
pub fn written_of(
  taken taken: ConnectionStep(Request),
  ids ids: List(Int),
) -> List(Frame) {
  connection_support.written(taken:)
  |> list.filter(fn(frame) { list.contains(ids, frame.message_id) })
}

/// The ids of the frames a wear or a repair writes: 0x919, 0x1A7, 0x14D, 0x247 and 0x106.
pub const answer_ids = [0x0919, 0x01A7, 0x014D, 0x0247, 0x0106]

/// The 0x1A7 for an item: the fraction of its most durability it has left.
pub fn durability_frame(guid guid: Int, fraction fraction: Float) -> Frame {
  let assert Ok(body) =
    item_durability_changed.encode(
      item_durability_changed.ItemDurabilityChanged(
        item_guid: guid,
        fraction: float32.to_bits(fraction),
      ),
    )
    as "a guid and a float fit the message"
  Frame(message_id: item_durability_changed.message_id, body:)
}

/// The 0x919 that sets the credits to `total`.
pub fn credits_frame(total total: Int) -> Frame {
  let assert Ok(body) =
    currency_changed.encode(CurrencyChanged(
      kind: 0,
      total:,
      field_3: 0,
      field_4: 0,
    ))
    as "a total fits the message"
  Frame(message_id: currency_changed.message_id, body:)
}

/// The 0x14D, whose body is empty.
pub fn repair_done_frame() -> Frame {
  let assert Ok(body) =
    vendor_repair_done.encode(vendor_repair_done.VendorRepairDone)
    as "the message has no field to refuse"
  Frame(message_id: vendor_repair_done.message_id, body:)
}

/// The 0x247 of type 29: the unit and the fraction lost (`opcode.0x247.durability_loss`), in the
/// widths of the client's reader: 6 bits of type, the unit in 32 and the float in 32.
pub fn loss_frame(unit_id unit_id: Int, amount amount: Float) -> Frame {
  Frame(
    message_id: combat_log.message_id,
    body: message_support.packed([
      #(6, 29),
      #(32, unit_id),
      #(32, float32.to_bits(amount)),
    ]),
  )
}

/// The 0x247 of type 22, a death: the unit.
pub fn death_frame(unit_id unit_id: Int) -> Frame {
  Frame(
    message_id: combat_log.message_id,
    body: message_support.packed([#(6, 22), #(32, unit_id)]),
  )
}

/// The 0x106 with this code.
pub fn refusal_frame(code code: Int) -> Frame {
  let assert Ok(body) = generic_error.encode(generic_error.GenericError(code:))
    as "a code fits the message"
  Frame(message_id: generic_error.message_id, body:)
}

/// The durability the step's 0x111s give each item, as the bits they carry, by guid.
pub fn added_durability(
  taken taken: ConnectionStep(Request),
) -> List(#(Int, Int)) {
  list.map(written_of(taken:, ids: [item_added.message_id]), fn(frame) {
    let assert Ok(added) = item_added.decode(frame.body) as "the 0x111 decodes"
    #(added.held_item.item.item_guid, added.held_item.item.durability)
  })
}

/// The bits a message carries a durability fraction in.
pub fn fraction_bits(fraction fraction: Float) -> Int {
  float32.to_bits(fraction)
}
