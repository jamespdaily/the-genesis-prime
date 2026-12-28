//// The account's inventory: what a take of each AccountItem row gives, and the frames the client
//// is sent about the entries the account holds.
////
//// ```
//// world entry ─▶ 0x096D (the entries) ─▶ 0x0966 (each currency a held item names)
////             ─▶ 0x0968 (each entitlement the account has a stored count of)
//// new entry   ─▶ 0x0975              ─▶ 0x0966 (the currency it names, if any)
////
//// 0x0839 (entry id) ─▶ held? ─▶ grant_of(row) ─▶ prerequisite ─▶ unlock held? ─▶ bag room? ─▶ store
////                      no: 0x0970 8, 0x097C
//// ```
////
//// - **An entitlement is told as given plus stored**
////   (genesis_prime/shared/player/account_entitlement): by 0x0973 after a take, and by 0x0968 at
////   world entry and when the store refuses a take for a count the server did not know. The take
////   refuses one that would pass `Entitlement.maxCount`, which the store checks again in the
////   take's own write.
////
//// - **The order at world entry and for a new entry is the client's** (`opcode.0x96d.order`,
////   `AccountItem.accountCurrencyEnum.shown_total`): a held entry of a currency adds 1 to the
////   total the client shows, so the true total follows the entries.
//// - **A currency below 5** (C.R.E.D.D., Realm Transfer, Rename Token) is shown from the held
////   entries alone, so no total of one is sent and no take of one is built.
//// - **A take and a purchase judge a grant the same way** (`allowed`): a take against what the
////   account has, a purchase against the entries that wait in the inventory too. A purchase also
////   refuses a costume item whose look the account has unlocked (`look_unlocked`), which the
////   client's window still offers.
//// - **A multi-claim entry stays** after a take (`AccountItem.flags.multiRedeem`), so no 0x097C
////   is sent for it.

import genesis_prime/character/account_currency.{type AccountCurrencies}
import genesis_prime/character/daily_login
import genesis_prime/character/generic_unlock
import genesis_prime/character/quest/quest
import genesis_prime/data/gap
import genesis_prime/data/message/account_entitlement_changed.{
  AccountEntitlementChanged,
}
import genesis_prime/data/message/account_item_added.{AccountItemAdded}
import genesis_prime/data/message/account_item_entry.{
  type AccountItemEntry, AccountItemEntry,
}
import genesis_prime/data/message/account_item_list.{AccountItemList}
import genesis_prime/data/message/account_item_removed.{AccountItemRemoved}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/table/account_item.{type AccountItem}
import genesis_prime/data/table/entitlement
import genesis_prime/data/table/id.{
  type Item2Id, AccountItemId, EntitlementId, Item2Id, PrerequisiteId,
}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store
import genesis_prime/shared/player/account_currency_frame
import genesis_prime/shared/player/account_entitlement
import genesis_prime/shared/quest/prerequisite
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result
import gleam/set.{type Set}
import gleam/string

/// The operation of 0x0970 that answers a take (`AccountItemLib.CodeEnumAccountOperationResult`).
const operation_take_item = 3

/// The result of a take of an entry the account does not hold (`lua.AccountInventory.result_texts`).
pub const result_invalid_account_item = 8

/// The result of a take that would pass the entitlement's maxCount.
pub const result_max_entitlement_count = 14

/// The result of a take whose prerequisite the player does not meet.
pub const result_prerequisite = 20

/// The AccountCurrencyType from which the client shows the server's total and not the number of
/// entries it holds (`AccountItem.accountCurrencyEnum.shown_total`).
const first_total_currency = 5

/// The `AccountItem.entitlementScopeEnum` of the account's entitlements: the client looks such
/// a one up in the account's list and any other as a character's (`0x1404e2120`).
const account_scope = 2

/// The currency that is Fortune Coins, which the account takes none of while it holds
/// entitlement 49 (`0x1404e34b0`).
const fortune_coin_currency = 5

/// What a take of a row gives.
pub type Grant {
  GrantsItem(item2_id: Item2Id)
  GrantsCurrency(account_currency_type_id: Int, amount: Int)
  /// `count` more of an account entitlement, of which the table allows `max_count`.
  GrantsEntitlement(entitlement_id: Int, count: Int, max_count: Int)
}

/// Why the server refuses every take of a row.
pub type Unsupported {
  PrerequisiteNotRead(types: List(Int))
  ItemNotInTables(item2_id: Int)
  CharacterEntitlement
  CharacterSlots
  EntitlementNotInTables(entitlement_id: Int)
  CurrencyNotTakeable(account_currency_type_id: Int)
  InstantEventNotRun
  GrantsNothing
}

/// What a take of the row gives, or why the server refuses it whoever asks. The prerequisite a
/// player does not meet is not judged here: only one the server cannot read is.
pub fn grant_of(
  tables tables: table_store.Tables,
  row row: AccountItem,
) -> Result(Grant, Unsupported) {
  case unread_types(tables:, row:), row.entitlement_id {
    [], 0 -> grant_of_read(tables:, row:)
    [], _ -> entitlement_grant(tables:, row:)
    types, _ -> Error(PrerequisiteNotRead(types:))
  }
}

/// A row that names an entitlement. Character slots are not given: character select does not
/// count the ones taken.
fn entitlement_grant(
  tables tables: table_store.Tables,
  row row: AccountItem,
) -> Result(Grant, Unsupported) {
  let entitlement_id = row.entitlement_id
  use <- bool.guard(
    when: row.entitlement_scope_enum != account_scope,
    return: Error(CharacterEntitlement),
  )
  use <- bool.guard(
    when: entitlement_id == account_entitlement.base_character_slots_id,
    return: Error(CharacterSlots),
  )
  entitlement.get(tables:, id: EntitlementId(entitlement_id))
  |> result.map(fn(named) {
    GrantsEntitlement(
      entitlement_id:,
      count: row.entitlement_count,
      max_count: named.max_count,
    )
  })
  |> result.replace_error(EntitlementNotInTables(entitlement_id:))
}

fn grant_of_read(
  tables tables: table_store.Tables,
  row row: AccountItem,
) -> Result(Grant, Unsupported) {
  case row.instant_event_enum, row.account_currency_enum, row.item2_id {
    0, 0, 0 -> Error(GrantsNothing)
    0, 0, item2_id ->
      case item2.get(tables:, id: Item2Id(item2_id)) {
        Ok(_) -> Ok(GrantsItem(item2_id: Item2Id(item2_id)))
        Error(Nil) -> Error(ItemNotInTables(item2_id:))
      }
    0, currency, _ if currency < first_total_currency ->
      Error(CurrencyNotTakeable(account_currency_type_id: currency))
    0, currency, _ ->
      Ok(GrantsCurrency(
        account_currency_type_id: currency,
        amount: row.account_currency_amount,
      ))
    _, _, _ -> Error(InstantEventNotRun)
  }
}

/// What a refusal of every take of a row says.
pub fn describe(why why: Unsupported) -> String {
  case why {
    PrerequisiteNotRead(types:) ->
      "its prerequisite has a condition type the server does not read "
      <> string.join(list.map(types, int.to_string), ", ")
    ItemNotInTables(..) -> "its Item2 id has no row"
    CharacterEntitlement -> "it gives a character's entitlement"
    CharacterSlots -> "it gives character slots"
    EntitlementNotInTables(..) -> "its Entitlement id has no row"
    CurrencyNotTakeable(..) ->
      "it gives a currency the client counts from the held entries (1 to 4)"
    InstantEventNotRun -> "it runs an instant event"
    GrantsNothing -> "it gives nothing"
  }
}

/// What a take that passes does: the entry it takes, whether the entry stays and what it gives.
pub type Take {
  Take(entry_id: Int, keeps_entry: Bool, grant: Grant)
}

/// Why a take of one player is refused.
pub type Refusal {
  NotHeld
  RowNotInTables(account_item_id: Int)
  Refused(why: Unsupported)
  PrerequisiteNotMet(prerequisite_id: Int)
  UnlockAlreadyHeld
  PastMaxCount(entitlement_id: Int)
  FortuneCoinsBlocked
  /// An entry of the same AccountItem already waits, and a second one would give no more.
  EntryWaits
}

/// The take of the entry `entry_id` of the entries the account holds, judged in turn: the entry,
/// what its row gives, the row's prerequisite on the player (`asker`, with what the account has
/// unlocked, and whether it is dead, which type 12 reads), an unlock set the account holds whole
/// (`generic_unlocks`), and what the account's entitlement counts (`counts`, given plus
/// stored) forbid: an entitlement past its maxCount, and Fortune Coins. The room in the bags is
/// the caller's to judge.
pub fn take(
  tables tables: table_store.Tables,
  held held: List(store.HeldAccountItem),
  entry_id entry_id: Int,
  asker asker: quest.Asker,
  dead dead: Bool,
  generic_unlocks generic_unlocks: Set(Int),
  counts counts: Dict(Int, Int),
) -> Result(Take, Refusal) {
  use entry <- result.try(
    list.find(held, fn(one) { one.entry_id == entry_id })
    |> result.replace_error(NotHeld),
  )
  use row <- result.try(
    account_item.get(tables:, id: AccountItemId(entry.account_item_id))
    |> result.replace_error(RowNotInTables(entry.account_item_id)),
  )
  use grant <- result.try(grant_of(tables:, row:) |> result.map_error(Refused))
  use Nil <- result.try(
    quest.prerequisite_told(
      tables:,
      prerequisite_id: row.prerequisite_id,
      asker:,
      told: prerequisite.with_death(subject: _, dead:),
    )
    |> result.replace_error(PrerequisiteNotMet(row.prerequisite_id)),
  )
  use Nil <- result.try(
    allowed(tables:, row:, grant:, generic_unlocks:, counts:, waiting: []),
  )
  Ok(Take(entry_id:, keeps_entry: daily_login.is_multi_claim(row:), grant:))
}

/// Whether an account can still take one `grant` of the row: it holds `generic_unlocks`, has
/// `counts` of each entitlement (given plus stored), and the entries `waiting` in its
/// inventory count as taken already. Refused are: an unlock it holds whole or that an entry of
/// the same row waits for, an entry of a multi-claim row while one waits, an entitlement past
/// its maxCount and Fortune Coins under entitlement 49 (`0x1404e34b0`).
///
/// The client counts a waiting entry for a multi-claim row only (`0x1404ed920`). Counting one
/// for an unlock and an entitlement too is the server's choice, so that nobody pays for a thing
/// that gives nothing: the store window leaves its buy button on there, and shows "purchase
/// failed" for the refusal.
pub fn allowed(
  tables tables: table_store.Tables,
  row row: AccountItem,
  grant grant: Grant,
  generic_unlocks generic_unlocks: Set(Int),
  counts counts: Dict(Int, Int),
  waiting waiting: List(store.HeldAccountItem),
) -> Result(Nil, Refusal) {
  let same_waits = list.any(waiting, fn(one) { one.account_item_id == row.id })
  let unlock = case grant {
    GrantsItem(item2_id:) -> generic_unlock.entries_of_item(tables:, item2_id:)
    _ -> Error(Nil)
  }
  case unlock {
    Ok(entries) -> {
      use <- bool.guard(
        when: list.all(entries, set.contains(generic_unlocks, _)),
        return: Error(UnlockAlreadyHeld),
      )
      use <- bool.guard(when: same_waits, return: Error(EntryWaits))
      Ok(Nil)
    }
    Error(Nil) -> {
      use <- bool.guard(
        when: same_waits && daily_login.is_multi_claim(row:),
        return: Error(EntryWaits),
      )
      allowed_by_counts(tables:, grant:, counts:, waiting:)
    }
  }
}

/// Whether the row can no longer be taken because the account has unlocked its look: the
/// prerequisite of a costume item asks that the look is not unlocked yet (type 275,
/// `Prerequisite.prerequisiteTypeId.275.account_items`). A take judges the whole prerequisite on
/// the player; a purchase, which another character of the account may take, judges only this.
pub fn look_unlocked(
  tables tables: table_store.Tables,
  row row: AccountItem,
  looks looks: Set(Int),
) -> Bool {
  case
    prerequisite_table.get(tables:, id: PrerequisiteId(row.prerequisite_id))
  {
    Ok(named) ->
      list.any(prerequisite.looks_refused(row: named), set.contains(looks, _))
    Error(Nil) -> False
  }
}

fn allowed_by_counts(
  tables tables: table_store.Tables,
  grant grant: Grant,
  counts counts: Dict(Int, Int),
  waiting waiting: List(store.HeldAccountItem),
) -> Result(Nil, Refusal) {
  let held = fn(id) { account_entitlement.count(counts:, id:) }
  case grant {
    GrantsEntitlement(entitlement_id:, count:, max_count:) -> {
      use <- bool.guard(
        when: held(entitlement_id)
          + waiting_of(tables:, waiting:, entitlement_id:)
          + count
          > max_count,
        return: Error(PastMaxCount(entitlement_id:)),
      )
      Ok(Nil)
    }
    GrantsCurrency(account_currency_type_id:, ..)
      if account_currency_type_id == fortune_coin_currency
    -> {
      use <- bool.guard(
        when: held(account_entitlement.no_fortune_coins_id) > 0,
        return: Error(FortuneCoinsBlocked),
      )
      Ok(Nil)
    }
    GrantsCurrency(..) | GrantsItem(..) -> Ok(Nil)
  }
}

/// What the waiting entries would add to the account's count of an entitlement.
fn waiting_of(
  tables tables: table_store.Tables,
  waiting waiting: List(store.HeldAccountItem),
  entitlement_id entitlement_id: Int,
) -> Int {
  list.fold(waiting, 0, fn(sum, one) {
    let grant =
      account_item.get(tables:, id: AccountItemId(one.account_item_id))
      |> result.map(fn(row) { grant_of(tables:, row:) })
    case grant {
      Ok(Ok(GrantsEntitlement(entitlement_id: given, count:, ..)))
        if given == entitlement_id
      -> sum + count
      _ -> sum
    }
  })
}

/// The result of 0x0970 that answers a refused take.
pub fn result_code(refusal refusal: Refusal) -> Int {
  case refusal {
    NotHeld -> result_invalid_account_item
    Refused(why: PrerequisiteNotRead(..)) | PrerequisiteNotMet(..) ->
      result_prerequisite
    PastMaxCount(..) -> result_max_entitlement_count
    RowNotInTables(..)
    | Refused(..)
    | UnlockAlreadyHeld
    | FortuneCoinsBlocked
    | EntryWaits -> daily_login.result_generic_fail
  }
}

/// The 0x0970 that answers a take with `result`.
pub fn result_frame(result result: Int) -> Frame {
  daily_login.result_frame(operation: operation_take_item, result:)
}

/// What the log says of a refused take.
pub fn refusal_text(refusal refusal: Refusal) -> String {
  case refusal {
    NotHeld -> "the account holds no such entry"
    RowNotInTables(account_item_id:) ->
      "AccountItem " <> int.to_string(account_item_id) <> " has no row"
    Refused(why:) -> describe(why:)
    PrerequisiteNotMet(prerequisite_id:) ->
      "prerequisite " <> int.to_string(prerequisite_id) <> " does not hold"
    UnlockAlreadyHeld -> "the account holds every unlock of the item"
    PastMaxCount(..) -> "the entitlement would pass its maxCount"
    FortuneCoinsBlocked ->
      "the account holds the entitlement that stops Fortune Coins"
    EntryWaits -> "an entry of the same AccountItem waits in the inventory"
  }
}

/// The condition types of the row's prerequisite that the server does not read. A prerequisite
/// that does not load gives none here: the check of the take refuses it.
fn unread_types(
  tables tables: table_store.Tables,
  row row: AccountItem,
) -> List(Int) {
  case row.prerequisite_id {
    0 -> []
    named ->
      quest.loaded_prerequisite(tables:, prerequisite_id: named)
      |> result.map(fn(loaded) {
        prerequisite.unread_types(prerequisite: loaded)
      })
      |> result.unwrap([])
  }
}

/// Every AccountItem row by what a take of it does, each list in row id order.
pub type Measured {
  Measured(
    rows: Int,
    taken: List(#(Int, Grant)),
    refused: List(#(Int, Unsupported)),
  )
}

/// Classifies every AccountItem row of the tables.
pub fn measure(tables tables: table_store.Tables) -> Measured {
  let graded =
    list.map(account_item.all(tables), fn(row) {
      #(row.id, grant_of(tables:, row:))
    })
  Measured(
    rows: list.length(graded),
    taken: list.filter_map(graded, fn(one) {
      case one {
        #(id, Ok(grant)) -> Ok(#(id, grant))
        #(_, Error(_)) -> Error(Nil)
      }
    }),
    refused: list.filter_map(graded, fn(one) {
      case one {
        #(id, Error(why)) -> Ok(#(id, why))
        #(_, Ok(_)) -> Error(Nil)
      }
    }),
  )
}

/// The stored entries judged against the tables: the ones whose AccountItem row is there, and
/// the rest, in the order they were held.
pub type Judged {
  Judged(
    kept: List(store.HeldAccountItem),
    dropped: List(store.HeldAccountItem),
  )
}

pub fn judged(
  tables tables: table_store.Tables,
  held held: List(store.HeldAccountItem),
) -> Judged {
  let #(kept, dropped) =
    list.partition(held, fn(one) {
      result.is_ok(account_item.get(
        tables:,
        id: AccountItemId(one.account_item_id),
      ))
    })
  Judged(kept:, dropped:)
}

/// The words of a warning that name the dropped entries.
pub fn dropped_text(dropped dropped: List(store.HeldAccountItem)) -> String {
  list.map(dropped, fn(one) {
    "entry "
    <> int.to_string(one.entry_id)
    <> " names AccountItem "
    <> int.to_string(one.account_item_id)
    <> ", which has no row"
  })
  |> string.join("; ")
}

/// The currencies the entries name whose totals the client takes from the server, each once. An
/// entry with no AccountItem row names none.
fn named_currencies(
  tables tables: table_store.Tables,
  held held: List(store.HeldAccountItem),
) -> List(Int) {
  held
  |> list.filter_map(fn(one) {
    case account_item.get(tables:, id: AccountItemId(one.account_item_id)) {
      Ok(row) if row.account_currency_enum >= first_total_currency ->
        Ok(row.account_currency_enum)
      Ok(_) | Error(Nil) -> Error(Nil)
    }
  })
  |> list.unique
}

/// The 0x0966 with the total of each currency the entries name, none when they name none.
fn totals_frames(
  tables tables: table_store.Tables,
  held held: List(store.HeldAccountItem),
  account_currencies account_currencies: AccountCurrencies,
) -> List(Frame) {
  case named_currencies(tables:, held:) {
    [] -> []
    named -> [
      account_currency_frame.list_frame(
        totals: list.map(named, fn(account_currency_type_id) {
          store.HeldAccountCurrency(
            account_currency_type_id:,
            amount: account_currency.held(
              account_currencies:,
              account_currency_type_id:,
            ),
          )
        }),
      ),
    ]
  }
}

/// The frames of world entry: 0x096D with every entry held and the totals they name, then
/// 0x0968 with each entitlement the account has a stored count of. Each is sent on its own
/// condition: an account that holds no entry is still sent its entitlements.
pub fn entry_frames(
  tables tables: table_store.Tables,
  held held: List(store.HeldAccountItem),
  account_currencies account_currencies: AccountCurrencies,
  given given: Dict(Int, Int),
  stored stored: Dict(Int, Int),
) -> List(Frame) {
  let entries = case held {
    [] -> []
    _ -> [
      Frame(
        message_id: account_item_list.message_id,
        body: bit_stream.must(
          AccountItemList(entries: list.map(held, entry)),
          account_item_list.encode,
        ),
      ),
      ..totals_frames(tables:, held:, account_currencies:)
    ]
  }
  let entitlements = case dict.is_empty(stored) {
    True -> []
    False -> [
      account_entitlement.list_frame(counts: dict.take(
        account_entitlement.counts(given:, stored:),
        dict.keys(stored),
      )),
    ]
  }
  list.append(entries, entitlements)
}

/// The 0x0973 that sets one entitlement's count.
pub fn changed_frame(
  entitlement_id entitlement_id: Int,
  count count: Int,
) -> Frame {
  Frame(
    message_id: account_entitlement_changed.message_id,
    body: bit_stream.must(
      AccountEntitlementChanged(entitlement_id:, count:),
      account_entitlement_changed.encode,
    ),
  )
}

/// The frames of entries the account gained while in the world: one 0x0975 each, then the totals
/// the new entries name, as the account holds them after the gain.
pub fn added_frames(
  tables tables: table_store.Tables,
  added added: List(store.HeldAccountItem),
  account_currencies account_currencies: AccountCurrencies,
) -> List(Frame) {
  list.append(
    list.map(added, fn(one) {
      Frame(
        message_id: account_item_added.message_id,
        body: bit_stream.must(
          AccountItemAdded(entry: entry(one)),
          account_item_added.encode,
        ),
      )
    }),
    totals_frames(tables:, held: added, account_currencies:),
  )
}

/// The 0x097C that takes the entry `entry_id` off the client's list.
pub fn removed_frame(entry_id entry_id: Int) -> Frame {
  Frame(
    message_id: account_item_removed.message_id,
    body: bit_stream.must(
      AccountItemRemoved(entry_id:),
      account_item_removed.encode,
    ),
  )
}

/// The record of a held entry. The client reads the last four values and keeps nothing of them
/// (`0x140006000`).
fn entry(held: store.HeldAccountItem) -> AccountItemEntry {
  AccountItemEntry(
    entry_id: held.entry_id,
    account_item_id: held.account_item_id,
    field_3: 0,
    field_4: 0,
    realm_id: 0,
    character_id: 0,
  )
}

/// What the server does not do that the client does, or that the client's code does not show,
/// for the account inventory.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Account inventory",
      missing: "the effects of a taken entitlement: it is counted, told to the client and read by prerequisite type 273, and only the realm bank's slots (entitlement 75) are applied, so no title, lasting buff or other slot an entitlement gives is",
    ),
    gap.Entry(
      area: "Account inventory",
      missing: "item cooldowns (0x0974): the client's tables hold no length for one, so AccountItem rows 27, 28 and 29 can be taken again at once, a marked guess",
    ),
    gap.Entry(
      area: "Account inventory",
      missing: "the 5-bit number, the flag, the realm and the character of each 0x096D and 0x0975 entry are sent as 0: the client reads them and keeps nothing of them, and what they stand for is open",
    ),
    gap.Entry(
      area: "Account inventory",
      missing: "an item whose prerequisite refuses a player who has its pet flair unlocked (type 190) is given to that player too, since the server stores no unlock of one",
    ),
    gap.Entry(
      area: "Account inventory",
      missing: "a contract reward's coin pack goes to the account inventory window as its other account items do, a marked guess",
    ),
  ]
}
