//// What a death takes from the gear a player wears: a share of each worn armor's and
//// weapon's most durability (`durability.after_death`). The client holds no share, so it is
//// the server's guess, the game number `gear_death_loss_percent`. Only a death wears gear.

import genesis_prime/character/vendor/vendor_trade.{type Effect, Log, Send}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/combat_log.{CombatLog}
import genesis_prime/data/message/combat_log_durability_loss.{
  CombatLogDurabilityLoss,
}
import genesis_prime/data/message/combat_log_entry
import genesis_prime/data/message/float32
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{LogInfo}
import genesis_prime/platform/store/store.{
  type DurabilityChange, type HeldItem, type ItemsAnswer, DurabilityChange,
  HeldItem, ItemWords,
}
import genesis_prime/shared/item/bank_place
import genesis_prime/shared/item/durability
import genesis_prime/shared/item/item_frame
import gleam/int
import gleam/list
import gleam/result

/// The changes a death makes to `items`: one for each worn item that holds durability and
/// has some left, in the order given.
pub fn taken(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  percent percent: Int,
) -> List(DurabilityChange) {
  list.filter_map(items, fn(item) {
    let held = item.words.durability_lost
    let most = durability.most(tables:, item2_id: item.item2_id.value)
    case item.location == bank_place.worn_location && held < most {
      True ->
        Ok(DurabilityChange(
          item_guid: item.item_guid,
          held_lost: held,
          lost: durability.after_death(most:, lost: held, percent:),
        ))
      False -> Error(Nil)
    }
  })
}

/// `items` with each change of `changes` made to the item it names.
pub fn applied(
  items items: List(HeldItem),
  changes changes: List(DurabilityChange),
) -> List(HeldItem) {
  list.map(items, fn(item) {
    case list.find(changes, fn(change) { change.item_guid == item.item_guid }) {
      Ok(change) ->
        HeldItem(
          ..item,
          words: ItemWords(..item.words, durability_lost: change.lost),
        )
      Error(Nil) -> item
    }
  })
}

/// The 0x1A7 of each changed item, in the order of `changes`: the fraction of its most
/// durability it has left.
pub fn durability_frames(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  changes changes: List(DurabilityChange),
) -> List(Frame) {
  list.filter_map(changes, fn(change) {
    list.find(items, fn(item) { item.item_guid == change.item_guid })
    |> result.map(fn(item) {
      item_frame.durability_changed_frame(
        guid: item.item_guid,
        fraction: durability.fraction(
          most: durability.most(tables:, item2_id: item.item2_id.value),
          lost: change.lost,
        ),
      )
    })
  })
}

/// What the store's answer to the wear `worn` leaves: the items and the effects, in order.
/// `amount` is the fraction of its most durability each item lost and `unit_id` the player's.
pub fn answered(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  worn worn: List(DurabilityChange),
  amount amount: Float,
  unit_id unit_id: Int,
  answer answer: ItemsAnswer,
) -> #(List(HeldItem), List(Effect)) {
  case answer {
    store.ItemsSaved -> {
      let left = applied(items:, changes: worn)
      #(
        left,
        list.flatten([
          [
            Log(
              level: LogInfo,
              text: "a death took durability from "
                <> int.to_string(list.length(worn))
                <> " worn items",
            ),
          ],
          list.map(durability_frames(tables:, items: left, changes: worn), Send),
          [Send(loss_frame(unit_id:, amount:))],
        ]),
      )
    }
    store.ItemsNotSaved -> #(items, [
      vendor_trade.not_saved_log(what: not_saved(changes: worn)),
    ])
    store.SaveRefused(constraint:) -> #(items, [
      vendor_trade.save_refused_log(what: not_saved(changes: worn), constraint:),
    ])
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
      panic as "the store answers a wear with ItemsSaved, ItemsNotSaved or SaveRefused"
  }
}

/// What a log line calls the wear of a death the store did not save.
pub fn not_saved(changes changes: List(DurabilityChange)) -> String {
  "the loss of durability of "
  <> int.to_string(list.length(changes))
  <> " worn items was not saved"
}

/// The combat log line of a death's loss (`opcode.0x247.durability_loss`): the player's
/// unit and `amount`, the fraction of its most durability each item lost.
pub fn loss_frame(unit_id unit_id: Int, amount amount: Float) -> Frame {
  let body =
    bit_stream.must(
      CombatLog(
        entry: combat_log_entry.DurabilityLoss(CombatLogDurabilityLoss(
          caster_unit_id: unit_id,
          amount: float32.to_bits(amount),
        )),
      ),
      combat_log.encode,
    )
  Frame(message_id: combat_log.message_id, body:)
}
