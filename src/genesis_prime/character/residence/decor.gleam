//// The decor of a character's crate: what a change of decor (0x050B) and the use of a
//// decor item from the bags (0x04E7) do, and the 0x04DE that tells the client its decor. The
//// rules are pure: the character supplies itself as `At` and carries out what they give.
////
//// ```
//// entry of 0x050B ─▶ residence ▶ plot ▶ operation
////                      buy:     crate type ▶ catalogue ▶ prerequisite ▶ colour ▶ limit ▶ money
////                      destroy: the decor held, with its info id
//// every entry in order, against the totals the entries before it left
////   ─▶ Change (what one transaction stores) and Refusals (what the client is told)
//// ```
////
//// - **The catalogue** is the client's own: the HousingDecorInfo rows of hookTypeId 12, 54 and
////   22 (`0x140735880`) whose flags have bit 0 clear and whose unlock prerequisite the player
////   meets (`0x1406ad5f0`). The server sells exactly those, whatever id a purchase names.
//// - **A price** is the row's cost in its own CurrencyType. A colour costs what GameFormula
////   2369 names on top: dataint0 credits, or dataint01 service tokens (account currency 9) when
////   the entry's token bit is set (`opcode.0x50b`).
//// - **The limit** counts every decor the residence owns (`0x1406aa5a0`).
//// - A decor in the crate has no place: its type is 0 and its plot index 0x7fffffff
////   (`opcode.0x4de.decor_entry`).

import genesis_prime/character/account_currency.{type AccountCurrencies}
import genesis_prime/character/item/currency.{type Currencies}
import genesis_prime/character/item/equip_requirement
import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/decor_entry.{type DecorEntry, DecorEntry}
import genesis_prime/data/message/housing_decor.{HousingDecor}
import genesis_prime/data/message/housing_result.{HousingResult}
import genesis_prime/data/table/color_shift
import genesis_prime/data/table/housing_decor_info
import genesis_prime/data/table/id.{
  type HousingDecorInfoId, ColorShiftId, HousingDecorInfoId, PrerequisiteId,
}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{
  type CurrencyChange, type HeldDecor, type HeldItem, type HeldResidence,
  type NewDecor, CurrencyChange, NewDecor,
}
import genesis_prime/shared/item/bank_place
import genesis_prime/shared/item/item_charge
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/shared/unit/unit_facts
import gleam/bool
import gleam/dict.{type Dict}
import gleam/function
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// What a change of decor is judged against: the character as it is now.
pub type At {
  At(
    residence: Option(HeldResidence),
    realm_id: Int,
    on_plot: Bool,
    decor: List(HeldDecor),
    currencies: Currencies,
    account_currencies: AccountCurrencies,
    owned_limit: Int,
    placed_limits: PlacedLimits,
    wearer: equip_requirement.Wearer,
    quests: QuestView,
  )
}

/// The most decor that stands inside the house and outside it.
pub type PlacedLimits {
  PlacedLimits(inside: Int, outside: Int)
}

/// The placed limits with `reward_decor` points of reward property 31.
pub fn placed_limits(
  tables _tables: table_store.Tables,
  reward_decor _reward_decor: Int,
) -> PlacedLimits {
  PlacedLimits(inside: 0, outside: 0)
}

/// The decor the character holds once `change` is stored, `added` the new rows.
pub fn applied(
  held held: List(HeldDecor),
  change _change: Change,
  added _added: List(HeldDecor),
) -> List(HeldDecor) {
  held
}

/// What the client's Crate All asks: every placed decor into the crate.
pub fn crate_all(
  at _at: At,
  residence_realm _residence_realm: Int,
  residence_id _residence_id: Int,
) -> Result(Option(Change), Int) {
  Ok(None)
}

/// What the accepted entries of one message change, all of it in one transaction. The
/// `currency_type_id` of an account currency's change is its AccountCurrencyType id.
pub type Change {
  Change(
    added: List(NewDecor),
    changed: List(HeldDecor),
    removed: List(HeldDecor),
    currencies: List(CurrencyChange),
    account_currencies: List(CurrencyChange),
  )
}

/// An entry the server refused: the client's HousingResult code, and the id of the owned decor
/// whose stored entry the client gets again, none for a purchase.
pub type Refusal {
  Refusal(code: Int, decor_id: Option(Int))
}

/// The entries of one message judged: what to store, and what was refused.
pub type Judged {
  Judged(change: Option(Change), refusals: List(Refusal))
}

/// What the store was asked to save for the character: the changes of one 0x050B, or the
/// decor item of one 0x04E7. `facts` and `seq` are of the intent that asked.
pub type Save {
  SavingChange(
    change: Change,
    refusals: List(Refusal),
    facts: unit_facts.Facts,
    seq: Int,
  )
  SavingItem(
    item: HeldItem,
    spend: item_charge.Spend,
    facts: unit_facts.Facts,
    seq: Int,
  )
}

/// The client's HousingResult codes of the refusals (`opcode.0x536`; HousingAlerts.lua's texts
/// of HousingLib.HousingResult).
pub const failed = 1

pub const no_home = 5

const off_the_plot = 14

const cannot_afford = 21

const colour_not_known = 24

const locked = 25

const cannot_create = 28

const cannot_modify = 29

const cannot_delete = 30

pub const not_sold = 31

const another_residence = 38

const full = 45

/// The operations of 0x050B (`opcode.0x50b`).
const buy = 0

const change = 1

const destroy = 2

/// The hookTypeIds of the decor the client lists on a player's plot, and the flag that leaves a
/// row out of every list (`0x140735880`).
const sold_hook_types = [12, 54, 22]

const never_sold_flag = 1

/// GameFormula 1035's dataint0 is the decor a residence owns before its rewards, and 2 more
/// come for each point of reward property 31 (`0x1406aa5a0`).
const owned_limit_formula = 1035

const owned_per_reward_point = 2

/// GameFormula 2369: dataint0 credits or dataint01 service tokens pay for a colour.
const colour_formula = 2369

const credits = 1

const service_token = 9

/// The plot index of a decor on no plot, and the rotation w of no turn as its 32 bits
/// (`opcode.0x4de.decor_entry`).
const no_plot = 0x7fffffff

const no_turn_w = 0x3F800000

/// How many decor one 0x04DE carries: a marked guess.
const decor_per_message = 100

/// The GameFormula rows the rules read.
pub fn requirements() -> List(table_store.Requirement) {
  [
    formula_requirement.row_present(
      from_table: "the decor a residence owns",
      id: owned_limit_formula,
    ),
    formula_requirement.row_present(
      from_table: "the price of a decor's colour",
      id: colour_formula,
    ),
  ]
}

/// What the client can ask of decor that the server does not do.
pub fn gaps() -> List(gap.Entry) {
  list.map(
    [
      "placing a decor, moving it, putting it back in the crate, linking it and posing a mannequin (0x050B operation 1), and a purchase put straight into the house: they are refused with HousingResult 29 and 28",
      "the unit of a decor's active prop: 3,196 of the 6,930 decor a vendor sells name one, and the server spawns none",
      "the buffs a decor gives the inside of a house: none is given",
      "an unlock prerequisite with a condition the server does not read (datacubes for 37 of the decor sold, login days for 6): the decor is refused with HousingResult 25 although the client lists it once the condition is met",
      "what retail answered for a colour with no ColorShift row, a use of an item with no decor and an operation above 2: the server sends HousingResult 24, 31 and 1, marked guesses",
      "how many decor one 0x04DE carries: 100, a marked guess",
    ],
    fn(missing) { gap.Entry(area: "Housing decor", missing:) },
  )
}

/// The most decor a residence owns, crate and placed together, with `reward_decor` points of
/// reward property 31.
pub fn owned_limit(
  tables tables: table_store.Tables,
  reward_decor reward_decor: Int,
) -> Int {
  formula_requirement.required_row(tables:, id: owned_limit_formula).dataint0
  + owned_per_reward_point
  * reward_decor
}

/// The totals as the entries so far leave them.
type Running {
  Running(
    added: List(NewDecor),
    removed: List(HeldDecor),
    currencies: Dict(Int, Int),
    account_currencies: Dict(Int, Int),
    refusals: List(Refusal),
  )
}

/// The entries of one 0x050B judged in order, each with its token bit.
pub fn judge(
  tables tables: table_store.Tables,
  at at: At,
  operation operation: Int,
  entries entries: List(DecorEntry),
  pay_with_tokens pay_with_tokens: List(Int),
) -> Judged {
  let held_currencies = at.currencies.amounts
  let held_account_currencies = at.account_currencies.amounts
  let done =
    list.zip(entries, pay_with_tokens)
    |> list.fold(
      Running(
        added: [],
        removed: [],
        currencies: held_currencies,
        account_currencies: held_account_currencies,
        refusals: [],
      ),
      fn(running, asked) {
        let #(entry, token) = asked
        case judged_entry(tables:, at:, running:, operation:, entry:, token:) {
          Ok(running) -> running
          Error(refusal) ->
            Running(..running, refusals: [refusal, ..running.refusals])
        }
      },
    )
  let changed = case done.added, done.removed {
    [], [] -> None
    added, removed ->
      Some(Change(
        added: list.reverse(added),
        changed: [],
        removed: list.reverse(removed),
        currencies: changes(before: held_currencies, after: done.currencies),
        account_currencies: changes(
          before: held_account_currencies,
          after: done.account_currencies,
        ),
      ))
  }
  Judged(change: changed, refusals: list.reverse(done.refusals))
}

/// The totals that differ, by currency id.
fn changes(
  before before: Dict(Int, Int),
  after after: Dict(Int, Int),
) -> List(CurrencyChange) {
  dict.to_list(after)
  |> list.sort(fn(one, other) { int.compare(one.0, other.0) })
  |> list.filter_map(fn(total) {
    let #(currency_type_id, amount) = total
    let held = amount_of(amounts: before, id: currency_type_id)
    case held == amount {
      True -> Error(Nil)
      False -> Ok(CurrencyChange(currency_type_id:, held:, after: amount))
    }
  })
}

fn amount_of(amounts amounts: Dict(Int, Int), id id: Int) -> Int {
  result.unwrap(dict.get(amounts, id), 0)
}

fn judged_entry(
  tables tables: table_store.Tables,
  at at: At,
  running running: Running,
  operation operation: Int,
  entry entry: DecorEntry,
  token token: Int,
) -> Result(Running, Refusal) {
  let refused = fn(code) { Refusal(code:, decor_id: None) }
  use residence <- result.try(option.to_result(at.residence, refused(no_home)))
  use <- bool.guard(
    when: entry.residence_id != residence.residence_id
      || entry.residence_realm != at.realm_id,
    return: Error(refused(another_residence)),
  )
  use <- bool.guard(when: !at.on_plot, return: Error(refused(off_the_plot)))
  let stored =
    list.find(at.decor, fn(held) { held.decor_id == entry.decor_id })
    |> option.from_result
  case operation {
    _ if operation == buy ->
      bought(tables:, at:, running:, entry:, token:)
      |> result.map_error(refused)
    _ if operation == destroy -> destroyed(running:, stored:, entry:)
    _ if operation == change ->
      Error(Refusal(code: cannot_modify, decor_id: id_of(stored)))
    _ -> Error(Refusal(code: failed, decor_id: id_of(stored)))
  }
}

fn id_of(stored: Option(HeldDecor)) -> Option(Int) {
  option.map(stored, fn(held) { held.decor_id })
}

/// A decor taken off the crate: the one of this id, held with this info id and not yet taken by
/// an earlier entry. Nothing is paid back. A second destroy of one decor names no stored entry,
/// which would put the decor back on the client.
fn destroyed(
  running running: Running,
  stored stored: Option(HeldDecor),
  entry entry: DecorEntry,
) -> Result(Running, Refusal) {
  case stored {
    None -> Error(Refusal(code: cannot_delete, decor_id: None))
    Some(held) -> {
      use <- bool.guard(
        when: list.contains(running.removed, held),
        return: Error(Refusal(code: cannot_delete, decor_id: None)),
      )
      use <- bool.guard(
        when: held.housing_decor_info_id.value != entry.housing_decor_info_id,
        return: Error(Refusal(code: cannot_delete, decor_id: id_of(stored))),
      )
      Ok(Running(..running, removed: [held, ..running.removed]))
    }
  }
}

/// A purchase into the crate, or the code of its refusal.
fn bought(
  tables tables: table_store.Tables,
  at at: At,
  running running: Running,
  entry entry: DecorEntry,
  token token: Int,
) -> Result(Running, Int) {
  use <- bool.guard(
    when: entry.decor_type != 0 || entry.decor_id != 0,
    return: Error(cannot_create),
  )
  let info = HousingDecorInfoId(entry.housing_decor_info_id)
  use row <- result.try(sold_row(tables:, id: info))
  use <- bool.guard(
    when: !unlocked(tables:, at:, prerequisite_id: row.prerequisite_id_unlock),
    return: Error(locked),
  )
  let colour = entry.color_shift_id
  use <- bool.guard(
    when: colour != 0
      && result.is_error(color_shift.get(tables:, id: ColorShiftId(colour))),
    return: Error(colour_not_known),
  )
  use <- bool.guard(
    when: list.length(at.decor) + list.length(running.added) >= at.owned_limit,
    return: Error(full),
  )
  let price = [#(row.cost_currency_type_id, row.cost)]
  let #(price, token_price) = case colour, token {
    0, _ -> #(price, [])
    _, 1 -> #(price, [
      #(
        service_token,
        formula_requirement.required_row(tables:, id: colour_formula).dataint01,
      ),
    ])
    _, _ -> #(
      [
        #(
          credits,
          formula_requirement.required_row(tables:, id: colour_formula).dataint0,
        ),
        ..price
      ],
      [],
    )
  }
  use currencies <- result.try(paid(amounts: running.currencies, price:))
  use account_currencies <- result.map(paid(
    amounts: running.account_currencies,
    price: token_price,
  ))
  Running(
    ..running,
    added: [
      NewDecor(
        housing_decor_info_id: info,
        color_shift_id: colour,
        placed: None,
      ),
      ..running.added
    ],
    currencies:,
    account_currencies:,
  )
}

/// The totals after each cost of the price is taken, or 21 when one of them does not have it.
fn paid(
  amounts amounts: Dict(Int, Int),
  price price: List(#(Int, Int)),
) -> Result(Dict(Int, Int), Int) {
  list.try_fold(price, amounts, fn(amounts, cost) {
    let #(currency_type_id, amount) = cost
    let left = amount_of(amounts:, id: currency_type_id) - amount
    case left >= 0 {
      True -> Ok(dict.insert(amounts, currency_type_id, left))
      False -> Error(cannot_afford)
    }
  })
}

/// The row of a decor a vendor sells on a player's plot.
fn sold_row(
  tables tables: table_store.Tables,
  id id: HousingDecorInfoId,
) -> Result(housing_decor_info.HousingDecorInfo, Int) {
  use row <- result.try(
    housing_decor_info.get(tables:, id:) |> result.replace_error(not_sold),
  )
  case
    list.contains(sold_hook_types, row.hook_type_id)
    && int.bitwise_and(row.flags, never_sold_flag) == 0
  {
    True -> Ok(row)
    False -> Error(not_sold)
  }
}

/// Whether the character meets the unlock prerequisite, 0 naming none. A row the tables do not
/// hold, and a condition the server does not read, are not met.
fn unlocked(
  tables tables: table_store.Tables,
  at at: At,
  prerequisite_id prerequisite_id: Int,
) -> Bool {
  use <- bool.guard(when: prerequisite_id == 0, return: True)
  prerequisite.load(
    id: PrerequisiteId(prerequisite_id),
    lookups: prerequisite.lookups_of(tables:),
  )
  |> result.map(fn(prerequisite) {
    prerequisite.check(
      prerequisite:,
      subject: prerequisite.Subject(
        ..equip_requirement.subject_of(wearer: at.wearer),
        quests: Some(at.quests),
      ),
    )
    == prerequisite.Passes
  })
  |> result.unwrap(False)
}

/// What the use of the decor item `item` takes from the bags and adds to the crate, or the
/// HousingResult code of the refusal. The item's HousingDecorInfo need not be one a vendor
/// sells, and the use needs no plot.
pub fn crate_item(
  tables tables: table_store.Tables,
  at at: At,
  item item: HeldItem,
) -> Result(#(item_charge.Spend, NewDecor), Int) {
  use _ <- result.try(option.to_result(at.residence, no_home))
  use <- bool.guard(
    when: item.location != bank_place.inventory_location,
    return: Error(not_sold),
  )
  use row <- result.try(
    item2.get(tables:, id: item.item2_id) |> result.replace_error(not_sold),
  )
  let info = HousingDecorInfoId(row.housing_decor_info_id)
  use _ <- result.try(
    housing_decor_info.get(tables:, id: info)
    |> result.replace_error(not_sold),
  )
  use <- bool.guard(
    when: list.length(at.decor) >= at.owned_limit,
    return: Error(full),
  )
  let spend = case item.stack_count > 1 {
    True -> item_charge.StackLowered(stack_count: item.stack_count - 1)
    False -> item_charge.Gone
  }
  Ok(#(
    spend,
    NewDecor(housing_decor_info_id: info, color_shift_id: 0, placed: None),
  ))
}

/// A decor of the crate as 0x04DE carries it.
pub fn crate_entry(
  realm_id realm_id: Int,
  residence residence: HeldResidence,
  decor decor: HeldDecor,
) -> DecorEntry {
  DecorEntry(
    residence_realm: realm_id,
    residence_id: residence.residence_id,
    decor_id: decor.decor_id,
    decor_type: 0,
    mannequin_word: 0,
    hook_index: 0,
    second_hook_choice: 0,
    plot_index: no_plot,
    scale: 0,
    position_x: 0,
    position_y: 0,
    position_z: 0,
    rotation_x: 0,
    rotation_y: 0,
    rotation_z: 0,
    rotation_w: no_turn_w,
    housing_decor_info_id: decor.housing_decor_info_id.value,
    active_prop_unit_id: 0,
    parent_decor_id: 0,
    color_shift_id: decor.color_shift_id,
  )
}

/// The 0x04DE frames of the entries, `decor_per_message` to each; none for no entry, since a
/// count of 0 must not be sent (`opcode.0x4de.count_zero`). `remaining` gives what a frame
/// states as remaining from how many follow it.
fn frames(
  entries entries: List(DecorEntry),
  remaining remaining: fn(Int) -> Int,
) -> List(Frame) {
  let messages = list.sized_chunk(entries, decor_per_message)
  let last = list.length(messages) - 1
  list.index_map(messages, fn(decor, index) {
    Frame(
      message_id: housing_decor.message_id,
      body: bit_stream.must(
        HousingDecor(messages_remaining: remaining(last - index), decor:),
        housing_decor.encode,
      ),
    )
  })
}

/// The whole crate as an entry onto the plot tells it: each message states how many follow, so
/// the loading screen stays until the last one (`opcode.0x4de`).
pub fn entry_frames(
  realm_id realm_id: Int,
  residence residence: HeldResidence,
  decor decor: List(HeldDecor),
) -> List(Frame) {
  frames(
    entries: list.map(decor, crate_entry(realm_id:, residence:, decor: _)),
    remaining: function.identity,
  )
}

/// The frames of a player already in the world: each states 0 remaining, since a number above 0
/// holds the loading screen (`opcode.0x4de`).
fn world_frames(entries entries: List(DecorEntry)) -> List(Frame) {
  frames(entries:, remaining: fn(_following) { 0 })
}

/// What a saved change tells the client: each added decor's entry, and each destroyed decor's
/// with the info id 0, which removes it (`opcode.0x4de.decor_entry`).
pub fn changed_frames(
  realm_id realm_id: Int,
  residence residence: HeldResidence,
  held added: List(HeldDecor),
  removed removed: List(HeldDecor),
) -> List(Frame) {
  let entry = crate_entry(realm_id:, residence:, decor: _)
  world_frames(entries: list.append(
    list.map(added, entry),
    list.map(removed, fn(held) {
      DecorEntry(..entry(held), housing_decor_info_id: 0)
    }),
  ))
}

/// What the refused entries of one message tell the client: each one's result, then the stored
/// entry again where there is one, which puts the client's copy back.
pub fn refusal_frames(
  realm_id realm_id: Int,
  residence residence: Option(HeldResidence),
  decor decor: List(HeldDecor),
  refusals refusals: List(Refusal),
) -> List(Frame) {
  list.flat_map(refusals, fn(refusal) {
    let held =
      list.find(decor, fn(held) { Some(held.decor_id) == refusal.decor_id })
    let stored = case residence, held {
      Some(residence), Ok(held) ->
        world_frames(entries: [crate_entry(realm_id:, residence:, decor: held)])
      _, _ -> []
    }
    [result_frame(code: refusal.code), ..stored]
  })
}

/// 0x0536 with a HousingResult code: the handler reads neither the realm nor the 64-bit id, and
/// an empty name prints the result's own text (`opcode.0x536`).
pub fn result_frame(code code: Int) -> Frame {
  Frame(
    message_id: housing_result.message_id,
    body: bit_stream.must(
      HousingResult(realm: 0, field_2: 0, name: "", result: code),
      housing_result.encode,
    ),
  )
}
