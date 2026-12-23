//// The lock of an offered stack: the character's rule with an open trade, fed the client's
//// other messages that name the stack, and the unit's view of what a use may take. Expected
//// values come from these places.
//// - `0x1403ad100`, `0x1403c1360`: the client greys an offered item and starts no move, split,
////   delete, sale, deposit or use of it. [client]
//// - Item error 2, PlayerBusy, in 0x56A. [client]

import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/character_rule
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item/inventory
import genesis_prime/character/item/satchel_move
import genesis_prime/character/mail/mail
import genesis_prime/character/message as character_message
import genesis_prime/character/trade/trade
import genesis_prime/character/vendor/vendor_sale
import genesis_prime/data/message/bag_item_to_bank.{BagItemToBank}
import genesis_prime/data/message/generic_unlock_request.{GenericUnlockRequest}
import genesis_prime/data/message/item_delete.{ItemDelete}
import genesis_prime/data/message/item_move.{ItemMove}
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/item_salvage_request.{ItemSalvageRequest}
import genesis_prime/data/message/item_split.{ItemSplit}
import genesis_prime/data/message/mail_send.{MailSend}
import genesis_prime/data/message/supply_satchel_move_in.{SupplySatchelMoveIn}
import genesis_prime/data/message/vendor_sale.{VendorSale} as _vendor_sale_message
import genesis_prime/platform/store/store.{HeldItem}
import genesis_prime/platform/trades/trades_rule
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/player/copies
import gleam/dict
import gleam/list
import gleam/option.{Some}
import gleam/set
import map/map_support
import support/character_rule_driver_support as driver
import support/facts_support
import support/fixture_tables
import support/friendship_support
import support/place_support
import support/trade_desk_support
import support/worn_item_support
import tools/owned_test

/// The offered stack and the one that is not.
const offered = 60

const free = 61

fn facts_beside_the_partner() -> unit_facts.Facts {
  let facts = facts_support.at(dict.new(), now_ms: 0)
  let partner =
    unit_facts.AnotherPlayer(
      address: Some(map_support.address(number: 2)),
      place: Some(facts.place),
      hit_radius: place_support.player_hit_radius,
      faction_id: 167,
    )
  unit_facts.Facts(..facts, units: dict.from_list([#(102, partner)]))
}

fn sends(intent: intent_character.Intent) -> character_message.Message {
  character_message.Forwarded(
    seq: 1,
    intent:,
    facts: facts_beside_the_partner(),
  )
}

fn traded(outs: List(character_rule.Out)) -> List(trades_rule.Command) {
  list.filter_map(outs, fn(out) {
    case out {
      character_rule.Traded(effect: trade.TellTrades(message:, ..)) ->
        Ok(message.command)
      _ -> Error(Nil)
    }
  })
}

/// A character holding two stacks of rations-and-boots, in an open trade in which it offers the
/// first: its state, its rules, what its unit held before the offer and what the offer's step
/// decided.
fn offering() {
  let tables = fixture_tables.shared()
  let character =
    world_entry_support.character(class: 4, faction: 167, level: 3)
  let held = fn(item2_id, item_guid, bag_index, stack_count) {
    HeldItem(
      ..worn_item_support.held(item2_id:, item_guid:, location: 1, bag_index:),
      stack_count:,
    )
  }
  let items = [
    held(trade_desk_support.stacking, offered, 0, 5),
    held(trade_desk_support.tradable, free, 1, 1),
  ]
  let #(_, played, entered) =
    world_entry_support.entry_holding_played(tables:, character:, items:)
  let rules = world_entry_support.character_rules(character: played, tables:)
  let state = character.State(..played, items:)
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [
      sends(intent_character.Trade(trade.Invites(102))),
    ])
  let assert [trades_rule.Inviting(invite:)] = traded(outs)
    as "the service is told of the invite"
  let deliver = fn(delivery) { character_message.TradeDelivered(delivery) }
  let #(state, _) =
    driver.steps(state:, rules:, messages: [
      deliver(trades_rule.Registered(invite:)),
      deliver(trades_rule.Resulted(invite, trades_rule.PlayerAcceptedInvite)),
    ])
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [
      sends(intent_character.Trade(trade.AddsItem(offered))),
    ])
  let assert [trades_rule.OfferItem(item:, ..)] = traded(outs)
    as "the offer is told"
  assert item.item_guid == offered
  #(state, rules, copies.Copies(..entered.copies, items:), outs)
}

pub fn an_offered_item_cannot_be_moved_split_deleted_sold_mailed_banked_or_used_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules, unit, outs) = offering()
  let at = fn(bag_index) { ItemPlace(location: 1, bag_index:) }
  let requests = [
    #(
      "moved",
      sends(
        intent_character.Inventory(
          inventory.MoveRequested(ItemMove(from: at(0), to: at(5))),
        ),
      ),
    ),
    #(
      "moved onto",
      sends(
        intent_character.Inventory(
          inventory.MoveRequested(ItemMove(from: at(1), to: at(0))),
        ),
      ),
    ),
    #(
      "split",
      sends(
        intent_character.Inventory(
          inventory.SplitRequested(ItemSplit(
            item_guid: offered,
            to: at(5),
            count: 2,
          )),
        ),
      ),
    ),
    #(
      "deleted",
      sends(
        intent_character.Inventory(
          inventory.DeleteRequested(ItemDelete(place: at(0))),
        ),
      ),
    ),
    #(
      "banked",
      sends(
        intent_character.Inventory(
          inventory.BankMoveRequested(BagItemToBank(
            item_guid: offered,
            into_bank: 1,
          )),
        ),
      ),
    ),
    #(
      "sold",
      sends(
        intent_character.Sale(
          vendor_sale.StackAsked(VendorSale(place: at(0), quantity: 1)),
        ),
      ),
    ),
    #(
      "put in the satchel",
      sends(
        intent_character.SatchelMove(
          satchel_move.MoveInAsked(SupplySatchelMoveIn(
            item_guid: offered,
            count: 1,
          )),
        ),
      ),
    ),
    #(
      "salvaged",
      character_message.ItemSalvageRequested(ItemSalvageRequest(
        place: at(0),
        item_guid: offered,
      )),
    ),
    #(
      "unlocked",
      character_message.GenericUnlockRequested(
        GenericUnlockRequest(place: at(0)),
      ),
    ),
  ]
  list.each(requests, fn(request) {
    let #(what, message) = request
    let #(after, outs) = driver.steps(state:, rules:, messages: [message])
    assert driver.all_frames(outs:) == [inventory.failed(offered, 2)] as what
    assert friendship_support.asks_of(outs:) == [] as what
    assert after.items == state.items as what
  })
  // Mail carries no item.
  let letter =
    MailSend(
      recipient_name: "Cd Ef",
      recipient_realm_name: "",
      subject: "boots",
      body: "",
      gift_amount: 0,
      cash_on_delivery_amount: 0,
      delivery_speed: 1,
      mailbox_unit_id: 0,
      item_ids: <<offered:64-little>>,
    )
  let #(_, mailed) =
    driver.steps(state:, rules:, messages: [
      character_message.Mailed(asked: mail.Sends(letter), own_realm: 1),
    ])
  assert friendship_support.asks_of(outs: mailed) == []
  // The stack that is not offered is deleted as ever.
  let #(_, deleted) =
    driver.steps(state:, rules:, messages: [
      sends(
        intent_character.Inventory(
          inventory.DeleteRequested(ItemDelete(place: at(1))),
        ),
      ),
    ])
  let assert [character_rule.Ask(..)] = friendship_support.asks_of(deleted)

  // The unit is told which stacks are offered, and no use takes one.
  let assert [change] =
    list.filter_map(outs, fn(out) {
      case out {
        character_rule.ToUnit(unit_message.Copy(change:, revision:, ..)) ->
          case change {
            copy.ItemsChanged(..) -> Ok(#(revision, change))
            _ -> Error(Nil)
          }
        _ -> Error(Nil)
      }
    })
    as "the offer's step gives the unit its items anew"
  let #(revision, items_changed) = change
  let assert copy.ItemsChanged(offered: held_back, ..) = items_changed
  assert held_back == set.from_list([offered])
  let assert copies.Applied(copies: taken, ..) =
    copies.take(copies: unit, revision:, change: items_changed)
  assert list.map(copies.usable(taken), fn(item) { item.item_guid }) == [free]
}
