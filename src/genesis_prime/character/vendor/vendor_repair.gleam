//// The player's repair at the open vendor: the client's 0x14C, for one item or, with a guid of
//// 0, for every damaged item worn or in the bags (`opcode.0x14c`, `0x1406f8e80`). Every
//// vendor unit repairs (`0x14050ce90`).
////
//// ```
//// 0x14C {item guid, guild id, limit} ─▶ take(...)
////                                        ├─ refused ─▶ Refused([Refuse(code), Log])   nothing asked
////                                        └─ accepted ─▶ Asks(repair) ─▶ the store (request(..))
//// the store's answer ─▶ answered(repair, items, currencies, answer)
////                        ItemsSaved: items restored; 0x919, a 0x1A7 per item, 0x14D
////                        ItemsNotSaved, SaveRefused: the log, 0x106 5, nothing changed
//// ```
////
//// - **The price** is what the client's window shows for each item (`item_price.repair_cost`),
////   in credits, summed.
//// - **The checks**, each a 0x106 with its code, the first that fails answering. The window's
////   are a buy's (`vendor_trade`): no window 16, a dead player 57, then the vendor's unit
////   (59, 16, 17 or 62). The control states are not tested: the client's repair senders test
////   none (`0x14050cf00`, `0x1403c2a20`). Then a repair a guild pays is 20 and logged, as
////   the server holds no guild allowance; no damaged item to repair (an unknown guid, a
////   whole item, one in a bank) is 18; a sum over the client's limit, which it sets only for
////   a repair of all, or over the credits held is 20. The client sends one only when its cost
////   is strictly below the money held; the server takes a cost equal to it.

import genesis_prime/character/interaction
import genesis_prime/character/item/currency.{type Currencies}
import genesis_prime/character/item/wear
import genesis_prime/character/vendor/item_price
import genesis_prime/character/vendor/vendor.{type Vendors}
import genesis_prime/character/vendor/vendor_trade.{
  type Effect, type Refusal, NoItemRow, Refuse, Send,
}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/data/message/vendor_repair.{type VendorRepair} as vendor_repair_message
import genesis_prime/data/message/vendor_repair_done
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type DurabilityChange, type GuildId,
  type HeldItem, type ItemsAnswer, type SessionEpoch, DurabilityChange,
}
import genesis_prime/shared/unit/interaction_player
import genesis_prime/shared/unit/unit_facts.{type Facts, type OwnLife}
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option}
import gleam/result
import gleam/set.{type Set}

/// The id of 0x14C.
pub const message_id = vendor_repair_message.message_id

/// A repair the store is asked to save: the credits held, what it costs and each item's
/// change.
pub type Repair {
  Repair(held: Int, cost: Int, repaired: List(DurabilityChange))
}

/// What a 0x14C is answered with.
pub type Taken {
  Refused(effects: List(Effect), logged: Set(String))
  Asks(repair: Repair, logged: Set(String))
  /// The bank of the guild `guild` is asked to pay: `worn` is each item with the points it has
  /// lost.
  AsksGuild(
    guild: GuildId,
    repair: Repair,
    worn: List(DurabilityChange),
    logged: Set(String),
  )
}

/// How a repair words and codes the refusals of its window and player: a buy's codes and
/// reach.
const trade =
  vendor_trade.Trade(
    key: "repair",
    verb: "repairs at",
    refused: "the repair",
    dead_player_code: 57,
    dead_vendor_code: 16,
    reach: interaction.CheckReach,
    control: vendor_trade.SkipControl,
  )

/// The client's code for a place or guid that holds nothing to act on (Vendor_BadItemRec).
const bad_item_rec = 18

/// Vendor_NotEnoughCash.
const not_enough_cash = 20

/// What the client's 0x14C is answered with: a refusal with the code of the first check it
/// breaks, or the store's ask.
pub fn take(
  repair repair: VendorRepair,
  items items: List(HeldItem),
  currencies currencies: Currencies,
  guild guild: Result(GuildId, GuildResult),
  opened opened: Option(vendor.Opened),
  life life: OwnLife,
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
  vendors vendors: Vendors,
  logged logged: Set(String),
) -> Result(Taken, Refusal) {
  case
    vendor_trade.opened(
      trade:,
      label: "0x14C",
      opened:,
      life:,
      player:,
      facts:,
      tables:,
      vendors:,
      logged:,
    )
  {
    Error(vendor_trade.Declined(effects:, logged:)) ->
      Ok(Refused(effects:, logged:))
    Ok(_) -> {
      let _ = guild
      priced(repair:, items:, currencies:, tables:, logged:)
    }
  }
}

/// The checks of what the repair names and of its price, at an open window.
fn priced(
  repair repair: VendorRepair,
  items items: List(HeldItem),
  currencies currencies: Currencies,
  tables tables: table_store.Tables,
  logged logged: Set(String),
) -> Result(Taken, Refusal) {
  use <- bool.lazy_guard(repair.guild_id != 0, fn() {
    Ok(refused_logged(
      reason: "guild",
      text: "0x14C asks guild "
        <> int.to_string(repair.guild_id)
        <> " to pay a repair, and the server holds no guild repair allowance, so it answers "
        <> int.to_string(not_enough_cash),
      code: not_enough_cash,
      logged:,
    ))
  })
  let damaged =
    list.filter(items, fn(item) {
      item.words.durability_lost > 0
      && wear.carried(item:)
      && { repair.item_guid == 0 || item.item_guid == repair.item_guid }
    })
  use <- bool.lazy_guard(damaged == [], fn() {
    Ok(refused_logged(
      reason: "nothing damaged",
      text: "0x14C repairs item "
        <> int.to_string(repair.item_guid)
        <> " (0 for all), and the player wears and carries no such damaged item, so the server answers "
        <> int.to_string(bad_item_rec),
      code: bad_item_rec,
      logged:,
    ))
  })
  use cost <- result.map(
    list.try_fold(damaged, 0, fn(total, item) {
      item_price.repair_cost(
        tables:,
        item2_id: item.item2_id.value,
        crafted: item.words.crafted,
        lost: item.words.durability_lost,
      )
      |> result.map(int.add(total, _))
      |> result.replace_error(NoItemRow(item2_id: item.item2_id))
    }),
  )
  let held = currency.credits(currencies:)
  // The client sets the limit only for a repair of all.
  case cost > held || { repair.item_guid == 0 && cost > repair.limit } {
    True -> Refused(effects: [Refuse(code: not_enough_cash)], logged:)
    False ->
      Asks(
        repair: Repair(
          held:,
          cost:,
          repaired: list.map(damaged, fn(item) {
            DurabilityChange(item_guid: item.item_guid, lost: 0)
          }),
        ),
        logged:,
      )
  }
}

fn refused_logged(
  reason reason: String,
  text text: String,
  code code: Int,
  logged logged: Set(String),
) -> Taken {
  let vendor_trade.Declined(effects:, logged:) =
    vendor_trade.refused_logged(trade:, reason:, text:, code:, logged:)
  Refused(effects:, logged:)
}

/// The store's request for the repair: the credits and the items in one change.
pub fn request(
  repair repair: Repair,
  account_id account_id: AccountId,
  character_id character_id: CharacterId,
  session_epoch session_epoch: SessionEpoch,
) -> store.Request {
  store.Items(store.RepairItems(
    account_id:,
    character_id:,
    session_epoch:,
    currency_type_id: currency.credits_type,
    held: repair.held,
    cost: repair.cost,
    repaired: repair.repaired,
  ))
}

/// What the guilds service's answer leaves: the items, and the effects in order.
pub fn guild_answered(
  tables tables: table_store.Tables,
  repair repair: Repair,
  items items: List(HeldItem),
  answer answer: Result(Nil, GuildResult),
  logged logged: Set(String),
) -> #(List(HeldItem), List(Effect), Set(String)) {
  let _ = #(tables, repair, answer)
  #(items, [], logged)
}

/// What the store's answer leaves: the items, the amounts held and the effects, in order.
pub fn answered(
  tables tables: table_store.Tables,
  repair repair: Repair,
  items items: List(HeldItem),
  currencies currencies: Currencies,
  answer answer: ItemsAnswer,
) -> #(List(HeldItem), Currencies, List(Effect)) {
  case answer {
    store.ItemsSaved -> {
      let total = repair.held - repair.cost
      let restored = wear.applied(items:, changes: repair.repaired)
      #(
        restored,
        currency.with_amount(
          currencies:,
          currency_type_id: currency.credits_type,
          total:,
        ),
        list.flatten([
          [
            Send(currency.changed_frame(
              currency_type_id: currency.credits_type,
              total:,
            )),
          ],
          list.map(
            wear.durability_frames(
              tables:,
              items: restored,
              changes: repair.repaired,
            ),
            Send,
          ),
          [Send(done_frame())],
        ]),
      )
    }
    store.ItemsNotSaved -> #(
      items,
      currencies,
      vendor_trade.not_saved(what: not_repaired(repair:)),
    )
    store.SaveRefused(constraint:) -> #(
      items,
      currencies,
      vendor_trade.save_refused(what: not_repaired(repair:), constraint:),
    )
    store.ItemMade(..)
    | store.StacksMade(..)
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.CurrencySet(..)
    | store.DailyLoginClaimed(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.DailyLoginAlreadyClaimed(..) ->
      panic as "the store answers a repair with ItemsSaved, ItemsNotSaved or SaveRefused"
  }
}

/// What a log line calls a repair the store did not save.
pub fn not_repaired(repair repair: Repair) -> String {
  "the repair of "
  <> int.to_string(list.length(repair.repaired))
  <> " items for "
  <> int.to_string(repair.cost)
  <> " credits was not saved"
}

/// The frame that says a repair is done.
pub fn done_frame() -> Frame {
  let body =
    bit_stream.must(
      vendor_repair_done.VendorRepairDone,
      vendor_repair_done.encode,
    )
  Frame(message_id: vendor_repair_done.message_id, body:)
}
