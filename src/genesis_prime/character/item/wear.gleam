//// What a death takes from the gear a player wears: a share of each worn armor's and
//// weapon's most durability (`durability.after_death`). The client holds no share, so it is
//// the server's guess, the game number `gear_death_loss_percent`. Only a death wears gear.
////
//// ```
//// Died ─▶ taken ─▶ death: the items at their new loss, 0x1A7 per item, the 0x247 of the loss
//// a place save, a turn-in ─▶ to_save: the loss of every item worn or in the bags
////                            ─▶ save_place.sql
//// ```
////
//// A death asks the store nothing: the character holds the wear at once and the next place
//// save writes it, a turn-in's own too.

import genesis_prime/character/vendor/vendor_trade.{type Effect, Log, Send}
import genesis_prime/data/gap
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
  type DurabilityChange, type HeldItem, DurabilityChange, HeldItem, ItemWords,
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
    let most = durability.most_of(tables:, item:)
    case item.location == bank_place.worn_location && held < most {
      True ->
        Ok(DurabilityChange(
          item_guid: item.item_guid,
          lost: durability.after_death(most:, lost: held, percent:),
        ))
      False -> Error(Nil)
    }
  })
}

/// Whether the item is worn or in the bags: where a place save writes its loss and a repair of
/// all restores it (`0x1406f8e80`).
pub fn carried(item item: HeldItem) -> Bool {
  item.location == bank_place.worn_location
  || item.location == bank_place.inventory_location
}

/// The points lost of each item of `items` worn or in the bags that holds durability, as a
/// place save writes them.
pub fn to_save(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
) -> List(DurabilityChange) {
  items
  |> list.filter(fn(item) {
    carried(item:) && durability.most_of(tables:, item:) > 0
  })
  |> list.map(fn(item) {
    DurabilityChange(
      item_guid: item.item_guid,
      lost: item.words.durability_lost,
    )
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
          most: durability.most_of(tables:, item:),
          lost: change.lost,
        ),
      )
    })
  })
}

/// What a death that makes the changes `worn` leaves: the items at their new loss and the
/// effects, in order. `amount` is the fraction of its most durability each item lost and
/// `unit_id` the player's.
pub fn death(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  worn worn: List(DurabilityChange),
  amount amount: Float,
  unit_id unit_id: Int,
) -> #(List(HeldItem), List(Effect)) {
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

/// When a death's wear is lost.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Gear durability",
      missing: "A connection that crashes after a death and before the next place save, at most 60 seconds later while the store answers, loses that death's wear, as it loses the experience of that time. So does one that ends while the player is between two maps, since a move saves nothing itself, and a refused move whose one save gets no answer. So does a camp whose save gets no answer five times, and a camp or an end when the death comes after the database stored the save or a turn-in's but before the save, asked again, is answered: the store then holds that number and writes nothing. That save's health and place are lost with it. A repair whose answer is lost leaves its items out of the last save, so when the store did not make them whole they lose the wear of a death met since the last place save.",
    ),
  ]
}
