//// The item store and the account's inventory: the catalog and purchases, and the take of an
//// entry into the bags or the account.

import genesis_prime/character/account_currency
import genesis_prime/character/account_inventory
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, Ends, Log}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step.{AsFrame, AsLine, Told}
import genesis_prime/character/daily_login
import genesis_prime/character/item/holding_step
import genesis_prime/character/item_store/item_store
import genesis_prime/data/message/item_store_asked.{type ItemStoreAsked}
import genesis_prime/platform/step/step.{type Now, LogError, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item_store/purchase_refusal
import genesis_prime/shared/player/account_currency_frame
import genesis_prime/shared/player/account_entitlement
import genesis_prime/shared/unit/unit_facts
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}

/// The answer to an ask of this feature (`character_ask.ItemStoreReading`).
pub fn answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  reading reading: character_ask.ItemStoreReading,
) -> #(State, List(Out)) {
  case reading {
    character_ask.ReadTakingAccountItem(
      seq:,
      entry_id:,
      keeps_entry:,
      grant:,
      answer:,
    ) ->
      account_item_take_answered(
        state:,
        rules:,
        now:,
        seq:,
        entry_id:,
        keeps_entry:,
        grant:,
        answer:,
      )
    character_ask.ReadGivingAccountItem(answer:) ->
      account_item_given(state:, rules:, answer:)
    character_ask.ReadBuyingOffer(seq:, account_currency_type_id:, answer:) ->
      offer_bought_answered(
        state:,
        rules:,
        seq:,
        account_currency_type_id:,
        answer:,
      )
    character_ask.ReadListingPurchases(seq:, answer:) ->
      purchases_listed(state:, seq:, answer:)
  }
}

/// The client's store request (`item_store.asked`): the catalog and a refusal are answered at
/// once, within the limit the state keeps; a purchase that passes and the history ask the store,
/// and the intent stays unsettled until the answer.
pub fn item_store_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  asked asked: ItemStoreAsked,
) -> #(State, List(Out)) {
  let #(store_requests, next) =
    item_store.asked(
      asked:,
      catalog: rules.store_catalog,
      requests: state.store_requests,
      buyer: item_store.Buyer(
        tables: rules.tables,
        realm_id: rules.realm_id,
        character_id: store.character_id_number(id: state.character_id),
        held: state.account_items,
        generic_unlocks: state.generic_unlocks,
        looks: state.wardrobe.looks,
        counts: character_step.entitlement_counts(state:, rules:),
      ),
      now:,
    )
  let state = State(..state, store_requests:)
  case next {
    item_store.Answer(effects:) -> {
      let #(logs, frames, _) =
        character_step.sorted(effects:, by: fn(effect) {
          case effect {
            item_store.Log(level:, text:) -> AsLine(level:, text:)
            item_store.Send(frame:) -> AsFrame(frame:)
          }
        })
      character_step.intent_settled(
        state:,
        seq:,
        before: logs,
        frames:,
        told: character_step.quiet,
        copied: [],
      )
    }
    item_store.Buy(purchase:) ->
      character_step.asks_store(
        state:,
        request: store.AccountItems(store.BuyOffer(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          offer_id: purchase.offer_id,
          offer_name: purchase.offer_name,
          account_currency_type_id: purchase.account_currency_type_id,
          price: purchase.price,
          account_item_ids: purchase.account_item_ids,
        )),
        kind: character_ask.BuyingOffer(
          seq:,
          account_currency_type_id: purchase.account_currency_type_id,
        ),
      )
    item_store.ReadPurchases ->
      character_step.asks_store(
        state:,
        request: store.AccountItems(store.ListPurchases(
          account_id: rules.account_id,
        )),
        kind: character_ask.ListingPurchases(seq:),
      )
  }
}

/// The store answered a purchase. Bought: the new entries join the inventory and are told as
/// any new entry is, then the paid currency's total by 0x966, which tells it even when the
/// client already shows that number, then the result. Too dear: the true total and the
/// refusal. A purchase the store did not save ends the connection, the state kept.
pub fn offer_bought_answered(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  account_currency_type_id account_currency_type_id: Int,
  answer answer: store.AccountItemsAnswer,
) -> #(State, List(Out)) {
  let paid = fn(state: State) {
    account_currency_frame.list_frame(totals: [
      store.HeldAccountCurrency(
        account_currency_type_id:,
        amount: account_currency.held(
          account_currencies: state.account_currencies,
          account_currency_type_id:,
        ),
      ),
    ])
  }
  let ends = fn(level, why) {
    #(state, [Ends(level:, text: "a purchase of a store offer" <> why)])
  }
  case answer {
    store.OfferBought(entries:, account_currencies:) -> {
      let #(state, added) =
        holding_step.account_items_added(
          state:,
          rules:,
          added: entries,
          account_currencies:,
        )
      character_step.intent_settled(
        state:,
        seq:,
        before: [],
        frames: list.append(added, [
          paid(state),
          item_store.bought_frame(),
        ]),
        told: character_step.quiet,
        copied: [],
      )
    }
    store.OfferTooDear(account_currencies:) -> {
      let state =
        State(
          ..state,
          account_currencies: account_currency.saved(
            account_currencies: state.account_currencies,
            totals: account_currencies,
          ),
        )
      character_step.intent_settled(
        state:,
        seq:,
        before: [
          Log(
            level: LogWarning,
            text: "a purchase of a store offer: the account holds less than the price",
          ),
        ],
        frames: [
          paid(state),
          purchase_refusal.frame(),
        ],
        told: character_step.quiet,
        copied: [],
      )
    }
    store.AccountItemNotSaved ->
      ends(LogWarning, ": a later login holds the character")
    store.AccountItemSaveRefused(constraint:) ->
      ends(
        LogError,
        ": the store refused the change by the constraint " <> constraint,
      )
    store.AccountItemTaken(..)
    | store.AccountItemGone(..)
    | store.AccountItemOverCap(..)
    | store.AccountItemAdded(..)
    | store.PurchasesListed(..) ->
      panic as "a purchase is answered with what it bought or why not"
  }
}

/// The store answered the history: it is told as it came, the newest first.
pub fn purchases_listed(
  state state: State,
  seq seq: Int,
  answer answer: store.AccountItemsAnswer,
) -> #(State, List(Out)) {
  case answer {
    store.PurchasesListed(purchases:) ->
      character_step.intent_settled(
        state:,
        seq:,
        before: [],
        frames: [item_store.history_frame(purchases:)],
        told: character_step.quiet,
        copied: [],
      )
    store.AccountItemTaken(..)
    | store.AccountItemGone(..)
    | store.AccountItemOverCap(..)
    | store.AccountItemNotSaved
    | store.AccountItemSaveRefused(..)
    | store.AccountItemAdded(..)
    | store.OfferBought(..)
    | store.OfferTooDear(..) ->
      panic as "the purchase history is answered with the purchases"
  }
}

/// The client's 0x0839: the take of an entry of the account's inventory. `account_inventory.take`
/// judges the entry, its row and the player as the unit stands, then an item needs room in the
/// bags. A take that passes asks the store, and nothing changes before its answer. A refused take
/// is answered with its result, and the client is told to drop an entry the account does not hold.
pub fn account_item_take_requested(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  entry_id entry_id: Int,
) -> #(State, List(Out)) {
  let named = take_named(entry_id:)
  case
    account_inventory.take(
      tables: rules.tables,
      held: state.account_items,
      entry_id:,
      asker: character_step.asker_of(state:, rules:, place: facts.place),
      dead: facts.life.dead,
      generic_unlocks: state.generic_unlocks,
      counts: character_step.entitlement_counts(state:, rules:),
    )
  {
    Error(refusal) -> {
      let removed = case refusal {
        account_inventory.NotHeld -> [
          account_inventory.removed_frame(entry_id:),
        ]
        account_inventory.RowNotInTables(..)
        | account_inventory.Refused(..)
        | account_inventory.PrerequisiteNotMet(..)
        | account_inventory.UnlockAlreadyHeld
        | account_inventory.PastMaxCount(..)
        | account_inventory.FortuneCoinsBlocked
        | account_inventory.EntryWaits -> []
      }
      character_step.intent_settled(
        state:,
        seq:,
        before: [
          Log(
            level: LogWarning,
            text: named <> ": " <> account_inventory.refusal_text(refusal:),
          ),
        ],
        frames: [
          account_inventory.result_frame(result: account_inventory.result_code(
            refusal:,
          )),
          ..removed
        ],
        told: character_step.quiet,
        copied: [],
      )
    }
    Ok(account_inventory.Take(entry_id:, keeps_entry:, grant:)) -> {
      let asked = fn(grant) {
        character_step.asks_store(
          state:,
          request: store.AccountItems(store.TakeAccountItem(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            entry_id:,
            keeps_entry:,
            grant:,
          )),
          kind: character_ask.TakingAccountItem(
            seq:,
            entry_id:,
            keeps_entry:,
            grant:,
          ),
        )
      }
      case grant {
        account_inventory.GrantsCurrency(account_currency_type_id:, amount:) ->
          asked(store.GrantedCurrency(account_currency_type_id:, amount:))
        account_inventory.GrantsEntitlement(entitlement_id:, count:, max_count:) ->
          asked(store.GrantedEntitlement(
            entitlement_id:,
            count:,
            most_stored: max_count
              - account_entitlement.count(
              counts: rules.given_entitlements,
              id: entitlement_id,
            ),
          ))
        account_inventory.GrantsItem(item2_id:) ->
          holding_step.placed_item(
            state:,
            rules:,
            now:,
            seq: Some(seq),
            item2_id:,
            amount: 1,
            // An item from the account inventory is bound to the character, a marked guess:
            // the client's button reads 'Bind to Character'.
            item_flags: item_property.soulbound_bit,
            named:,
            then: fn(placed) { asked(store.GrantedItem(placed:)) },
          )
      }
    }
  }
}

/// What the log calls the take of an entry.
fn take_named(entry_id entry_id: Int) -> String {
  "the take of account inventory entry " <> int.to_string(entry_id)
}

/// The store answered a take. Taken: the entry leaves the list unless it can be taken again, the
/// result Ok is told, then the item joins the bags or the currency's total rises. The client's
/// window starts waiting for the bag only once Ok arrives, so Ok goes before the item. A
/// currency's old total goes first, as the entry's removal lowers the total the client shows
/// (`opcode.0x966.order`). An entry another login took is told as gone, with the total the
/// account holds. A take the store did not save ends the connection, the state kept.
pub fn account_item_take_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  entry_id entry_id: Int,
  keeps_entry keeps_entry: Bool,
  grant grant: store.AccountItemGrant,
  answer answer: store.AccountItemsAnswer,
) -> #(State, List(Out)) {
  let without_entry = fn(state: State) {
    State(
      ..state,
      account_items: list.filter(state.account_items, fn(held) {
        held.entry_id != entry_id
      }),
    )
  }
  // The state with a currency's total as the store answered it, and the 0x0966 of one total.
  let holding = fn(state: State, account_currency_type_id, amount) {
    State(
      ..state,
      account_currencies: account_currency.saved_total(
        account_currencies: state.account_currencies,
        account_currency_type_id:,
        amount:,
      ),
    )
  }
  // The state with an entitlement's stored count as the store answered it.
  let having = fn(state: State, entitlement_id, stored) {
    State(
      ..state,
      account_entitlements: dict.insert(
        state.account_entitlements,
        entitlement_id,
        stored,
      ),
    )
  }
  // The state with the stored count of an entitlement whose take the store refused, and the
  // 0x0968 that sets the client's count to it; 0 is none to tell.
  let recounted = fn(entitlement_id, stored) {
    use <- bool.guard(when: stored == 0, return: #(state, []))
    let state = having(state, entitlement_id, stored)
    #(state, [
      account_entitlement.list_frame(
        counts: dict.take(character_step.entitlement_counts(state:, rules:), [
          entitlement_id,
        ]),
      ),
    ])
  }
  let listed = fn(account_currency_type_id, amount) {
    account_currency_frame.list_frame(totals: [
      store.HeldAccountCurrency(account_currency_type_id:, amount:),
    ])
  }
  let ok_frame = account_inventory.result_frame(result: daily_login.result_ok)
  // An answer that only tells the client, with nothing to save.
  let settled = fn(state, frames) {
    character_step.intent_settled(
      state:,
      seq:,
      before: [],
      frames:,
      told: character_step.quiet,
      copied: [],
    )
  }
  let ends = fn(level, why) {
    #(state, [Ends(level:, text: take_named(entry_id:) <> why)])
  }
  case answer {
    store.AccountItemTaken(made:, total:) -> {
      let #(state, removed) = case keeps_entry {
        True -> #(state, [])
        False -> #(without_entry(state), [
          account_inventory.removed_frame(entry_id:),
        ])
      }
      let ok = list.append(removed, [ok_frame])
      case grant, total {
        store.GrantedItem(placed:), _ ->
          holding_step.claim_saved(
            state:,
            now:,
            seq: Some(seq),
            grow: placed.grow,
            made:,
            frames: list.append(
              ok,
              item_frame.placed_frames(
                tables: rules.tables,
                made:,
                grow: placed.grow,
                now_unix_ms: step.unix_milliseconds(now:),
                reason: item_frame.script,
              ),
            ),
          )
        store.GrantedCurrency(account_currency_type_id:, amount:), Some(total)
        ->
          settled(
            holding(state, account_currency_type_id, total),
            list.append(removed, [
              listed(account_currency_type_id, total - amount),
              account_currency.total_frame(account_currency_type_id:, total:),
              ok_frame,
            ]),
          )
        store.GrantedCurrency(..), None ->
          panic as "a take of a currency is answered with its total"
        store.GrantedEntitlement(entitlement_id:, ..), Some(stored) -> {
          let state = having(state, entitlement_id, stored)
          let changed =
            account_inventory.changed_frame(
              entitlement_id:,
              count: account_entitlement.count(
                counts: character_step.entitlement_counts(state:, rules:),
                id: entitlement_id,
              ),
            )
          settled(state, list.append(removed, [changed, ok_frame]))
        }
        store.GrantedEntitlement(..), None ->
          panic as "a take of an entitlement is answered with its stored count"
      }
    }
    store.AccountItemGone(total:) -> {
      let #(state, totals) = case grant, total {
        store.GrantedEntitlement(entitlement_id:, ..), Some(stored) ->
          recounted(entitlement_id, stored)
        store.GrantedCurrency(account_currency_type_id:, ..), Some(amount) -> #(
          holding(state, account_currency_type_id, amount),
          [listed(account_currency_type_id, amount)],
        )
        store.GrantedCurrency(..), None
        | store.GrantedEntitlement(..), None
        | store.GrantedItem(..), _
        -> #(state, [])
      }
      settled(without_entry(state), [
        account_inventory.result_frame(
          result: account_inventory.result_invalid_account_item,
        ),
        account_inventory.removed_frame(entry_id:),
        ..totals
      ])
    }
    store.AccountItemNotSaved ->
      ends(
        LogWarning,
        ": a later login holds the character, or the bags are not as the server held them",
      )
    store.AccountItemSaveRefused(constraint:) ->
      ends(
        LogError,
        ": the store refused the change by the constraint " <> constraint,
      )
    store.AccountItemOverCap(stored:) -> {
      let #(state, counts) = case grant {
        store.GrantedEntitlement(entitlement_id:, ..) ->
          recounted(entitlement_id, stored)
        store.GrantedItem(..) | store.GrantedCurrency(..) ->
          panic as "only a take of an entitlement can pass its most"
      }
      settled(state, [
        account_inventory.result_frame(
          result: account_inventory.result_max_entitlement_count,
        ),
        ..counts
      ])
    }
    store.AccountItemAdded(..)
    | store.OfferBought(..)
    | store.OfferTooDear(..)
    | store.PurchasesListed(..) ->
      panic as "a take of an account item is answered with what it took"
  }
}

/// The store answered a new entry of the account's inventory: it is held and told.
pub fn account_item_given(
  state state: State,
  rules rules: Rules,
  answer answer: store.AccountItemsAnswer,
) -> #(State, List(Out)) {
  case answer {
    store.AccountItemAdded(held:, account_currencies:) -> {
      let #(state, frames) =
        holding_step.account_items_added(
          state:,
          rules:,
          added: [held],
          account_currencies:,
        )
      character_step.event_outs(
        state:,
        told: Told(..character_step.quiet, frames:),
      )
    }
    store.AccountItemSaveRefused(constraint:) -> #(state, [
      Log(
        level: LogError,
        text: "a new account item: the store refused it by the constraint "
          <> constraint,
      ),
    ])
    store.AccountItemTaken(..)
    | store.AccountItemGone(..)
    | store.AccountItemOverCap(..)
    | store.AccountItemNotSaved
    | store.OfferBought(..)
    | store.OfferTooDear(..)
    | store.PurchasesListed(..) ->
      panic as "a new account item is answered with its entry"
  }
}

/// An account item chosen for the account by the server's own command.
pub fn account_item_give_chosen(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  account_item_id account_item_id: Int,
) -> #(State, List(Out)) {
  character_step.asks_store(
    state:,
    request: store.AccountItems(store.AddAccountItem(
      account_id: rules.account_id,
      account_item_id:,
    )),
    kind: character_ask.GivingAccountItem,
  )
}
