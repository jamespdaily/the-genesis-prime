//// The lock of an offered stack: the character's rule with an open trade, fed the client's
//// other messages that name the stack, and the unit's view of what a use may take. Expected
//// values come from these places.
//// - `0x1403ad100`, `0x1403c1360`: the client greys an offered item and starts no move, split,
////   delete, sale, deposit or use of it. [client]
//// - Item error 2, PlayerBusy, in 0x56A. [client]

import character/item/item_flags_support
import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/character_ask
import genesis_prime/character/character_out
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item/inventory
import genesis_prime/character/item/satchel_move
import genesis_prime/character/mail/mail
import genesis_prime/character/message as character_message
import genesis_prime/character/trade/trade
import genesis_prime/character/vendor/vendor_sale
import genesis_prime/data/message/bag_item_to_bank.{BagItemToBank}
import genesis_prime/data/message/client_request
import genesis_prime/data/message/code_enum_tradeskill_result.{MissingRune}
import genesis_prime/data/message/generic_unlock_request.{GenericUnlockRequest}
import genesis_prime/data/message/item_delete.{ItemDelete}
import genesis_prime/data/message/item_move.{ItemMove}
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/item_salvage_request.{ItemSalvageRequest}
import genesis_prime/data/message/item_split.{ItemSplit}
import genesis_prime/data/message/mail_result
import genesis_prime/data/message/mail_send.{MailSend}
import genesis_prime/data/message/rune_install_request.{RuneInstallRequest}
import genesis_prime/data/message/rune_slots_asked
import genesis_prime/data/message/supply_satchel_move_in.{SupplySatchelMoveIn}
import genesis_prime/data/message/trade_asked as asked
import genesis_prime/data/message/trade_invite.{TradeInvite}
import genesis_prime/data/message/trade_item_add.{TradeItemAdd}
import genesis_prime/data/message/vendor_sale.{VendorSale} as _vendor_sale_message
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store.{HeldItem}
import genesis_prime/platform/trades/trades_rule
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/player/copies
import gleam/dict
import gleam/function
import gleam/list
import gleam/option.{Some}
import gleam/set
import map/map_support
import support/character_rule_driver_support as driver
import support/facts_support
import support/fixture_tables
import support/friendship_support
import support/game_connection_support
import support/place_support
import support/rune_support
import support/trade_desk_support
import support/worn_item_support
import tools/owned_test

/// The offered stack and the one that is not.
const offered = 60

const free = 61

/// A Life rune, which may be given away and fits the one slot of the shoulder piece 84804.
const rune_item2 = 78_250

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

fn traded(outs: List(character_out.Out)) -> List(trades_rule.Command) {
  list.filter_map(outs, fn(out) {
    case out {
      character_out.Traded(effect: trade.TellTrades(message:, ..)) ->
        Ok(message.command)
      _ -> Error(Nil)
    }
  })
}

/// A character holding two stacks of rations-and-boots, in an open trade in which it offers the
/// first: its state, its rules, what its unit held before the offer and what the offer's step
/// decided.
fn offering(as_held: fn(store.HeldItem) -> store.HeldItem) {
  let tables = fixture_tables.shared()
  let character =
    world_entry_support.character(class: 1, faction: 167, level: 3)
  let held = fn(item2_id, item_guid, bag_index, stack_count) {
    HeldItem(
      ..worn_item_support.held(item2_id:, item_guid:, location: 1, bag_index:),
      stack_count:,
    )
  }
  let items = [
    as_held(held(trade_desk_support.stacking, offered, 0, 5)),
    held(trade_desk_support.tradable, free, 1, 1),
  ]
  let #(_, played, entered) =
    world_entry_support.entry_holding_played(tables:, character:, items:)
  let rules = world_entry_support.character_rules(character: played, tables:)
  let state = character.State(..played, items:)
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [
      sends(
        intent_character.AfterUnit(
          client_request.Trade(asked.TradeInvite(TradeInvite(102))),
        ),
      ),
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
      sends(
        intent_character.AfterUnit(
          client_request.Trade(asked.TradeItemAdd(TradeItemAdd(offered))),
        ),
      ),
    ])
  let assert [trades_rule.OfferItem(item:, ..)] = traded(outs)
    as "the offer is told"
  assert item.item_guid == offered
  #(state, rules, copies.Copies(..entered.copies, items:), outs)
}

/// The copies of the items a step gives the unit, each with its revision, in order.
fn items_copies(outs: List(character_out.Out)) -> List(#(Int, copy.Change)) {
  list.filter_map(outs, fn(out) {
    case out {
      character_out.ToUnit(unit_message.Copy(change:, revision:, ..)) ->
        case change {
          copy.ItemsChanged(..) -> Ok(#(revision, change))
          _ -> Error(Nil)
        }
      _ -> Error(Nil)
    }
  })
}

/// The refund window of the offered stack ends, which sets bit 3 of its flags
/// (`item_refund.closed_at`): the stack is not the one offered, and one step gives the unit the
/// items and takes the offer back. A unit takes no copy whose revision is not above the last.
pub fn an_offered_stack_another_flow_changes_is_taken_back_in_copies_the_unit_takes_in_order_test() -> Nil {
  use <- owned_test.run(60_000)
  let now_ms = step.unix_milliseconds(now: world_entry_support.now())
  let #(state, rules, unit, outs) =
    offering(item_flags_support.refunding(item: _, until: now_ms))
  let #(_, changed) =
    driver.steps(state:, rules:, messages: [
      character_message.Expiring(facts: facts_beside_the_partner()),
    ])
  let assert [trades_rule.WithdrawItem(item_guid:, ..)] = traded(changed)
    as "the service is told the stack is taken back"
  assert item_guid == offered
  let last =
    list.fold(items_copies(list.append(outs, changed)), unit, fn(held, given) {
      let #(revision, change) = given
      let assert copies.Applied(copies: taken, ..) =
        copies.take(copies: held, revision:, change:)
        as "each copy is above the one before"
      taken
    })
  assert list.map(copies.usable(last), fn(item) { item.item_guid })
    == [offered, free]
}

/// A swap opens the check that counts what quests ask the character to hold, as a loot does.
pub fn a_swap_has_what_the_character_holds_counted_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules, _, outs) = offering(function.identity)
  let assert [trades_rule.OfferItem(invite:, item:)] = traded(outs)
  let assert Ok(session_epoch) = store.session_epoch(number: 1)
  let side = fn(number, gives) {
    store.TradeSide(
      account_id: store.AccountId(number),
      character_id: store.character_id(number:),
      session_epoch:,
      credits_held: 0,
      credits_given: 0,
      most_credits: 0,
      gives:,
    )
  }
  let swap =
    store.TradeSwap(
      inviter: side(1, [store.GivenStack(item:, to_index: 0)]),
      invited: side(2, []),
    )
  let answered = fn(outcome) { character_message.Answered(outcome:) }
  let go = trades_rule.Answered(trades_rule.Go(swap:, settle_by_ms: 3000))
  let #(after, _) =
    driver.steps(state:, rules:, messages: [
      character_message.TradeDelivered(trades_rule.Settle(invite:, attempt: 1)),
      answered(character_ask.Readied(delivery: go)),
      answered(character_ask.Answered(answer: store.ForItems(store.ItemsSaved))),
    ])
  assert list.map(after.items, fn(item) { item.item_guid }) == [free]
  assert list.map(after.probing, fn(probing) { probing.trigger })
    == [character_message.HeldChange]
}

/// The request that puts one rune into the first slot of an item.
fn fills(
  item_guid item_guid: Int,
  rune_item2_id rune_item2_id: Int,
) -> intent_character.Intent {
  intent_character.AfterUnit(
    client_request.RuneSlots(
      rune_slots_asked.RuneInstallRequest(
        RuneInstallRequest(item_guid:, rune_item_ids: [rune_item2_id]),
      ),
    ),
  )
}

pub fn a_rune_offered_in_a_trade_is_not_put_into_an_item_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules, _, _) =
    offering(fn(item) {
      HeldItem(..item, item2_id: Item2Id(rune_item2), stack_count: 1)
    })
  let host = rune_support.worn(guid: 62, item2_id: 84_804, index: 3)
  let fill = fn(items) {
    driver.steps(state: character.State(..state, items:), rules:, messages: [
      sends(fills(item_guid: 62, rune_item2_id: rune_item2)),
    ])
  }
  let items = [host, ..state.items]
  let #(after, outs) = fill(items)
  assert driver.all_frames(outs:)
    == [rune_support.result_frame(result: MissingRune)]
  assert friendship_support.asks_of(outs:) == []
  assert after.items == items
  // One more rune, not offered, is the one taken.
  let other = rune_support.in_bag(guid: 63, item2_id: rune_item2, index: 4)
  let #(_, outs) = fill([other, ..items])
  let assert [
    character_out.Ask(
      request: store.Items(store.ChangeItemRunes(taken: [taken], ..)),
      ..,
    ),
  ] = friendship_support.asks_of(outs:)
  assert taken.item_guid == 63
}

pub fn an_offered_item_cannot_be_moved_split_deleted_sold_mailed_banked_or_used_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules, unit, outs) = offering(function.identity)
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
      "filled with a rune",
      sends(fills(item_guid: offered, rune_item2_id: rune_item2)),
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
  // The mail refuses it by its own result, 64 (Mail_Busy).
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
      sends(intent_character.Mail(asked: mail.Sends(letter))),
    ])
  let assert [refused] =
    game_connection_support.decoded(
      driver.all_frames(outs: mailed),
      mail_result.message_id,
      mail_result.decode,
    )
  assert refused.result == 64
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
  let assert [character_out.Ask(..)] = friendship_support.asks_of(deleted)

  // The unit is told which stacks are offered, and no use takes one.
  let assert [change] = items_copies(outs)
    as "the offer's step gives the unit its items anew"
  let #(revision, items_changed) = change
  let assert copy.ItemsChanged(offered: held_back, ..) = items_changed
  assert held_back == set.from_list([offered])
  let assert copies.Applied(copies: taken, ..) =
    copies.take(copies: unit, revision:, change: items_changed)
  assert list.map(copies.usable(taken), fn(item) { item.item_guid }) == [free]
}

pub fn a_repeated_or_offered_salvage_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  // Item2 15869 is a decor item, which the salvage confirm button sends from level 8 up
  // (`0x1403c1460`); the offered stack and a second stack of the bags are both it.
  let #(state, rules, _, _) =
    offering(fn(item) { HeldItem(..item, item2_id: Item2Id(15_869)) })
  let state =
    character.State(..state, loaded: store.Character(..state.loaded, level: 10))
  let spare =
    HeldItem(
      ..worn_item_support.held(
        item2_id: 15_869,
        item_guid: 62,
        location: 1,
        bag_index: 2,
      ),
      stack_count: 1,
    )
  let state = character.State(..state, items: [spare, ..state.items])
  let salvage = fn(bag_index, item_guid) {
    character_message.ItemSalvageRequested(ItemSalvageRequest(
      place: ItemPlace(location: 1, bag_index:),
      item_guid:,
    ))
  }
  // The offered one is busy, and draws nothing.
  let #(after, outs) =
    driver.steps(state:, rules:, messages: [salvage(0, offered)])
  assert driver.all_frames(outs:) == [inventory.failed(offered, 2)]
  assert outs |> list.contains(character_out.Draw(count: 4)) == False
  assert after.items == state.items
  // The other one salvages once; the same request again finds no item with that guid.
  let #(asked, outs) =
    driver.steps(state:, rules:, messages: [
      salvage(2, 62),
      character_message.Drawn(entropy: <<0:size(32)>>),
    ])
  assert list.length(friendship_support.asks_of(outs:)) == 1
  let #(done, _) =
    driver.steps(state: asked, rules:, messages: [
      character_message.Answered(
        outcome: character_ask.Answered(
          answer: store.ForItems(store.StacksMade(made: [])),
        ),
      ),
    ])
  assert list.find(done.items, fn(item) { item.item_guid == 62 }) == Error(Nil)
  let #(again, outs) =
    driver.steps(state: done, rules:, messages: [salvage(2, 62)])
  assert again == done
  assert friendship_support.asks_of(outs:) == []
  assert driver.all_frames(outs:) == []
  assert list.length(driver.warnings(outs:)) == 1
}
