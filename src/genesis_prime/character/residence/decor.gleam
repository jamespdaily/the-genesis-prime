//// The decor of a character's residence: what a change of decor (0x050B), Crate All (0x04EC) and
//// the use of a decor item from the bags (0x04E7) do, and the 0x04DE that tells the client its
//// decor. The rules are pure: the character supplies itself as `At` and carries out what they
//// give.
////
//// ```
//// entry of 0x050B ─▶ residence ▶ plot ▶ operation
////   buy:     catalogue ▶ prerequisite ▶ colour ▶ place ▶ limits ▶ money
////   change:  the decor held ▶ place or crate ▶ link ▶ placed limits ▶ side ▶ colour
////   destroy: the decor held, with its info id
//// every entry in order, against the decor and totals the accepted entries before it left
////   ─▶ Change (what one transaction stores) and Refusals (what the client is told)
//// ```
////
//// - **The catalogue** is the client's own: the HousingDecorInfo rows of hookTypeId 12, 54 and
////   22 (`0x140735880`) whose flags have bit 0 clear (`0x140734230`) and whose unlock
////   prerequisite the player meets (`0x1406ad5f0`). The server sells exactly those.
//// - **A price** is the row's cost in its own CurrencyType. A colour costs what GameFormula
////   2369 names on top (`0x1404b8680`): dataint0 credits, or dataint01 service tokens (account
////   currency 9) when the entry's token bit is set. A decor held is charged for a colour that
////   is not 0 and not the stored one, by an entry that states a colour: one that crates or
////   links the decor or poses a mannequin carries whatever colour the player was looking at,
////   and keeps the stored one (`opcode.0x50b.colour`).
//// - **A place** is measured from the plot and kept as sent (`0x1404c63d0`), the turn at length
////   1. Its height is at most GameFormula 976's and at least GameFormula 1099's datafloat01, and
////   inside is below that row's datafloat0, -60 (`0x1404c19c0`). A new height on -60 and a
////   placed decor's change of side are refused (`0x1404c2a60`). The scale is in the row's range
////   (HousingDecorInfo.minScale and maxScale; a mannequin's is 1), and the plot index is one of
////   the property's plots or none.
//// - **A link** is a place of its own with a parent's id: the parent is another placed decor,
////   the links close no ring (`0x1404ca3f0`), and only a decor of hookTypeId 12 or 22 gets one
////   (`0x1404b84d0`). Crating or destroying a parent clears its children's links
////   (`0x1404b8280`).
//// - **The limits**: what a residence owns (`0x1406aa5a0`), what stands on each side
////   (`0x1406a9e20`, `0x1406a9f10`) and the limit categories (`0x1404c7dd0`). A change is
////   refused only when it raises a count that is at its limit.

import genesis_prime/character/account_currency.{type AccountCurrencies}
import genesis_prime/character/item/currency.{type Currencies}
import genesis_prime/character/item/equip_requirement
import genesis_prime/character/residence/skyplot_plots
import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/decor_entry.{type DecorEntry, DecorEntry}
import genesis_prime/data/message/float32
import genesis_prime/data/message/housing_decor.{HousingDecor}
import genesis_prime/data/message/housing_result.{HousingResult}
import genesis_prime/data/table/color_shift
import genesis_prime/data/table/housing_decor_info.{type HousingDecorInfo}
import genesis_prime/data/table/housing_decor_limit_category
import genesis_prime/data/table/id.{
  type HousingDecorInfoId, ColorShiftId, HousingDecorInfoId,
  HousingDecorLimitCategoryId, PrerequisiteId,
}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{
  type CurrencyChange, type DecorRotation, type HeldDecor, type HeldItem,
  type HeldResidence, type NewDecor, type PlacedType, type Placement,
  CurrencyChange, DecorPosition, DecorRotation, FreeDecor, HeldDecor,
  LandscapeDecor, MannequinDecor, NewDecor, Placement,
}
import genesis_prime/shared/item/bank_place
import genesis_prime/shared/item/item_charge
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/shared/unit/unit_facts
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/function
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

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

/// What the accepted entries of one message change, all of it in one transaction: the decor
/// added, the held decor as it is stored from here (`changed`) and the held decor destroyed
/// (`removed`). The `currency_type_id` of an account currency's change is its AccountCurrencyType
/// id.
pub type Change {
  Change(
    added: List(NewDecor),
    changed: List(HeldDecor),
    removed: List(HeldDecor),
    currencies: List(CurrencyChange),
    account_currencies: List(CurrencyChange),
  )
}

/// A change of nothing.
pub const no_change =
  Change(
    added: [],
    changed: [],
    removed: [],
    currencies: [],
    account_currencies: [],
  )

/// An entry the server refused: the client's HousingResult code, and the id of the held decor
/// whose stored entry the client gets again, none for a purchase.
pub type Refusal {
  Refusal(code: Int, decor_id: Option(Int))
}

/// The entries of one message judged: what to store, and what was refused.
pub type Judged {
  Judged(change: Option(Change), refusals: List(Refusal))
}

/// What the store was asked to save for the character: the changes of one 0x050B or 0x04EC, or
/// the decor item of one 0x04E7. `facts` and `seq` are of the intent that asked.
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
  /// A change of the house plot's plug (0x0510): the plug stored after it, none for the
  /// Construction Yard, and the money and crated decor saved with it.
  SavingPlug(
    plug: Option(Int),
    change: Change,
    facts: unit_facts.Facts,
    seq: Int,
  )
}

/// What a save is called in a log line.
pub fn save_named(save save: Save) -> String {
  case save {
    SavingChange(..) | SavingItem(..) -> "a change of decor"
    SavingPlug(..) -> "a change of the house plot's plug"
  }
}

/// The client's HousingResult codes of the refusals (`opcode.0x536`; HousingAlerts.lua's texts
/// of HousingLib.HousingResult).
pub const failed = 1

pub const no_home = 5

const off_the_plot = 14

const bad_place = 20

const cannot_afford = 21

const too_many_placed = 22

const not_allowed = 24

const locked = 25

const cannot_create = 28

const cannot_modify = 29

const cannot_delete = 30

pub const not_sold = 31

const another_residence = 38

const full = 45

/// What 0x050B's operation asks (`opcode.0x50b`).
type Operation {
  Buy
  Restate
  Destroy
}

fn operation_of(number: Int) -> Result(Operation, Nil) {
  case number {
    0 -> Ok(Buy)
    1 -> Ok(Restate)
    2 -> Ok(Destroy)
    _ -> Error(Nil)
  }
}

/// The decor type a decor of this hookTypeId is placed as on a house's plot
/// (`opcode.0x4de.decor_entry`); the hooks that have one are the hooks the catalogue lists
/// (`0x140735880`). Every other decor, a hook's, a wallpaper's and warplot decor among them, no
/// house places freely.
fn placed_type_of(hook_type_id: Int) -> Result(PlacedType, Nil) {
  case hook_type_id {
    12 -> Ok(FreeDecor)
    22 -> Ok(LandscapeDecor)
    54 -> Ok(MannequinDecor)
    _ -> Error(Nil)
  }
}

/// The flag that leaves a row out of every list (`0x140734230`).
const never_sold_flag = 1

/// GameFormula 1035's dataint0 is the decor a residence owns before its rewards, and 2 more
/// come for each point of reward property 31 (`0x1406aa5a0`).
const owned_limit_formula = 1035

const owned_per_reward_point = 2

/// The placed limit of each side before its rewards, dataint0, and one more for each point of
/// reward property 31 (`0x1406a9e20`, `0x1406a9f10`).
const inside_limit_formula = 1178

const outside_limit_formula = 1097

/// GameFormula 976's datafloat0 is the highest a decor stands (`0x1404c2a60`).
const highest_formula = 976

/// GameFormula 1099: datafloat0 is the height below which a decor is inside the house
/// (`0x1404c19c0`); datafloat01, where the client stops taking a place as the house's inside, is
/// this server's lowest height, a marked guess.
const sides_formula = 1099

/// The farthest a decor stands from the plot's middle along x or z: bezgelor's value, a marked
/// guess.
const farthest_sideways = 1024.0

/// The HousingDecorLimitCategory counted on each side by itself, lights (`0x1404c7dd0`).
const per_side_category = 2

/// GameFormula 2369: dataint0 credits or dataint01 service tokens pay for a colour.
const colour_formula = 2369

const credits = 1

/// The height of the plot's ground in the world, which a stored place is measured from
/// (`0x1404c27a0`).
pub const plot_height = -715.0

const service_token = 9

/// The rotation w of no turn as its 32 bits (`opcode.0x4de.decor_entry`).
const no_turn_w = 0x3F800000

/// How many decor one 0x04DE carries: a marked guess.
const decor_per_message = 100

/// The GameFormula rows the rules read.
pub fn requirements() -> List(table_store.Requirement) {
  [
    #("the decor a residence owns", owned_limit_formula),
    #("the price of a decor's colour", colour_formula),
    #("the decor placed inside a house", inside_limit_formula),
    #("the decor placed outside a house", outside_limit_formula),
    #("the highest a decor stands", highest_formula),
    #("the inside of a house", sides_formula),
  ]
  |> list.map(fn(row) {
    formula_requirement.row_present(from_table: row.0, id: row.1)
  })
}

/// What the client can ask of decor that the server does not do. The client sends one entry
/// for each decor whose colour it shows changed, a linked one too (`0x1404b8110`), which is
/// why the server cannot tell the two colour cases from a paid change.
pub fn gaps() -> List(gap.Entry) {
  list.map(
    [
      "the client's tests that a place overlaps nothing and lies on the property's ground (0x1404c2a60): they need its models, and the server takes any place within its bounds",
      "the plot a decor stands on: it is taken as the client sends it, since where the house stands is not known; a wrong index misplaces only the player's own decor",
      "the lowest a decor stands (-300) and the farthest sideways from the plot's middle (1,024): marked guesses",
      "the unit of a house door placed as a decor: none stands for the 51 decor whose active prop is one; only the two doors of the standing house get a unit",
      "the unit of a prop whose creature is locked to a path: none stands for those 35 decor",
      "the unit of a prop with another activate spell of its own than 1817: none stands for those 5 decor",
      "the unit of a mannequin: none stands for those 2 decor",
      "the unit of a target dummy, a prop the player may attack: none stands for those 5 decor",
      "the visibility prerequisite of 17 decor's prop creatures: a residence's world holds no index of them, so each of those units stands for every player",
      "a use of a prop on another player's plot counts for no quest objective, so the quests that ask for it (9732, 9772, 10459, 10460) can not be done by it",
      "what the value 63 of a plot building's 0x0262 means: it is bezgelor's, sent as it is",
      "the buffs a decor gives the inside of a house: none is given",
      "an unlock prerequisite with a condition the server does not read (datacubes for 37 of the decor sold, login days for 6): the decor is refused with HousingResult 25 although the client lists it once the condition is met",
      "what retail answered for a colour with no ColorShift row, a use of an item with no decor and an operation above 2: the server sends HousingResult 24, 31 and 1, marked guesses",
      "how many decor one 0x04DE carries: 100, a marked guess",
      "a colour for a decor with others linked to it: the client shows the price once and sends an entry for each of them, and the server charges each one",
      "a colour the player only looked at on linked decor: when the decor they are linked to already has it and is placed, the client sends theirs as it sends a paid colour, and the server charges it",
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

/// The placed limits with `reward_decor` points of reward property 31.
pub fn placed_limits(
  tables tables: table_store.Tables,
  reward_decor reward_decor: Int,
) -> PlacedLimits {
  let limit = fn(id) {
    formula_requirement.required_row(tables:, id:).dataint0 + reward_decor
  }
  PlacedLimits(
    inside: limit(inside_limit_formula),
    outside: limit(outside_limit_formula),
  )
}

/// The player's residence `held` when a message names it, or the code of the refusal.
pub fn own_residence(
  held held: Option(HeldResidence),
  realm_id realm_id: Int,
  residence_realm residence_realm: Int,
  residence_id residence_id: Int,
) -> Result(HeldResidence, Int) {
  use residence <- result.try(option.to_result(held, no_home))
  case residence_id == residence.residence_id && residence_realm == realm_id {
    True -> Ok(residence)
    False -> Error(another_residence)
  }
}

/// `own_residence` for a change, which the client sends from the plot.
pub fn on_own_plot(
  at at: At,
  residence_realm residence_realm: Int,
  residence_id residence_id: Int,
) -> Result(HeldResidence, Int) {
  use residence <- result.try(own_residence(
    held: at.residence,
    realm_id: at.realm_id,
    residence_realm:,
    residence_id:,
  ))
  case at.on_plot {
    True -> Ok(residence)
    False -> Error(off_the_plot)
  }
}

/// The decor and totals as the accepted entries so far leave them: `decor` the held decor by id.
type Running {
  Running(
    decor: Dict(Int, HeldDecor),
    added: List(NewDecor),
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
        decor: by_id(at.decor),
        added: [],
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
  let changed = differing(held: at.decor, after: done.decor)
  let removed =
    list.filter(at.decor, fn(held) { !dict.has_key(done.decor, held.decor_id) })
  let change = case done.added, changed, removed {
    [], [], [] -> None
    added, _, _ ->
      Some(Change(
        added: list.reverse(added),
        changed:,
        removed:,
        currencies: changes(before: held_currencies, after: done.currencies),
        account_currencies: changes(
          before: held_account_currencies,
          after: done.account_currencies,
        ),
      ))
  }
  Judged(change:, refusals: list.reverse(done.refusals))
}

fn by_id(decor: List(HeldDecor)) -> Dict(Int, HeldDecor) {
  list.fold(decor, dict.new(), fn(all, held) {
    dict.insert(all, held.decor_id, held)
  })
}

/// The decor of `held` that `after` holds otherwise, one row for each, in `held`'s order.
fn differing(
  held held: List(HeldDecor),
  after after: Dict(Int, HeldDecor),
) -> List(HeldDecor) {
  list.filter_map(held, fn(held) {
    case dict.get(after, held.decor_id) {
      Ok(after) if after != held -> Ok(after)
      Ok(_) | Error(Nil) -> Error(Nil)
    }
  })
}

/// The totals that differ, by currency id.
pub fn changes(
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
  use _ <- result.try(
    on_own_plot(
      at:,
      residence_realm: entry.residence_realm,
      residence_id: entry.residence_id,
    )
    |> result.map_error(Refusal(code: _, decor_id: None)),
  )
  let stored = dict.get(running.decor, entry.decor_id) |> option.from_result
  let refused = fn(code) {
    Refusal(code:, decor_id: option.map(stored, fn(held) { held.decor_id }))
  }
  case operation_of(operation) {
    Ok(Buy) ->
      bought(tables:, at:, running:, entry:, token:)
      |> result.map_error(Refusal(code: _, decor_id: None))
    Ok(Restate) ->
      case stored {
        Some(held) ->
          restated(tables:, at:, running:, held:, entry:, token:)
          |> result.map_error(refused)
        None -> Error(refused(cannot_modify))
      }
    Ok(Destroy) ->
      case stored {
        Some(held) ->
          destroyed(running:, held:, entry:) |> result.map_error(refused)
        None -> Error(refused(cannot_delete))
      }
    Error(Nil) -> Error(refused(failed))
  }
}

/// A decor taken off the residence: the one of this id, held with this info id. Nothing is paid
/// back, and its children stay where they stand.
fn destroyed(
  running running: Running,
  held held: HeldDecor,
  entry entry: DecorEntry,
) -> Result(Running, Int) {
  use <- bool.guard(
    when: held.housing_decor_info_id.value != entry.housing_decor_info_id,
    return: Error(cannot_delete),
  )
  let decor = dict.delete(running.decor, held.decor_id)
  Ok(
    Running(
      ..running,
      decor: unlinked(decor:, parents: set.from_list([held.decor_id])),
    ),
  )
}

/// The decor with every link to one of `parents` cleared.
fn unlinked(
  decor decor: Dict(Int, HeldDecor),
  parents parents: Set(Int),
) -> Dict(Int, HeldDecor) {
  dict.map_values(decor, fn(_, held) {
    case held.placed {
      Some(Placement(parent_decor_id: Some(parent), ..) as placement) ->
        case set.contains(parents, parent) {
          True ->
            HeldDecor(
              ..held,
              placed: Some(Placement(..placement, parent_decor_id: None)),
            )
          False -> held
        }
      Some(_) | None -> held
    }
  })
}

/// A held decor as the entry states it: stood on the plot, or in the crate for decor type 0,
/// which clears its place and every link to it; in the entry's colour when it states one.
fn restated(
  tables tables: table_store.Tables,
  at at: At,
  running running: Running,
  held held: HeldDecor,
  entry entry: DecorEntry,
  token token: Int,
) -> Result(Running, Int) {
  let info = held.housing_decor_info_id
  use <- bool.guard(
    when: info.value != entry.housing_decor_info_id,
    return: Error(cannot_modify),
  )
  use placed <- result.try(stood(
    tables:,
    running:,
    row: housing_decor_info.get(tables:, id: info)
      |> result.replace_error(cannot_modify),
    entry:,
    held: Some(held),
  ))
  use _ <- result.try(room(
    tables:,
    at:,
    running:,
    info:,
    before: held.placed,
    after: placed,
  ))
  use _ <- result.try(stays(tables:, before: held.placed, after: placed))
  let colour = case states_colour(at:, decor_id: held.decor_id, after: placed) {
    True -> entry.color_shift_id
    False -> held.color_shift_id
  }
  use running <- result.map(case colour == held.color_shift_id {
    True -> Ok(running)
    False -> {
      use _ <- result.try(known_colour(tables:, colour:))
      let #(price, token_price) = colour_price(tables:, colour:, token:)
      charged(running:, price:, token_price:)
    }
  })
  let decor =
    dict.insert(
      running.decor,
      held.decor_id,
      HeldDecor(..held, color_shift_id: colour, placed:),
    )
  let decor = case placed {
    None -> unlinked(decor:, parents: set.from_list([held.decor_id]))
    Some(_) -> decor
  }
  Running(..running, decor:)
}

/// Whether an entry that leaves the decor at `after` states its colour: only Decor:Place and the
/// paid button do, and neither crates the decor, changes its link nor poses a mannequin on the
/// plot (`opcode.0x50b.colour`). `after` is compared with the decor as the message found it, not
/// as the entries before left it: a parent crated in the same message has already cleared the
/// link that its child's own entry asks to clear.
fn states_colour(
  at at: At,
  decor_id decor_id: Int,
  after after: Option(Placement),
) -> Bool {
  let before =
    list.find(at.decor, fn(held) { held.decor_id == decor_id })
    |> option.from_result
    |> option.then(fn(held) { held.placed })
  case before, after {
    _, None -> False
    None, Some(after) -> after.parent_decor_id == None
    Some(before), Some(after) ->
      after.parent_decor_id == before.parent_decor_id
      && after.mannequin_word == before.mannequin_word
  }
}

/// A purchase, into the crate or straight onto the plot, or the code of its refusal.
fn bought(
  tables tables: table_store.Tables,
  at at: At,
  running running: Running,
  entry entry: DecorEntry,
  token token: Int,
) -> Result(Running, Int) {
  use <- bool.guard(when: entry.decor_id != 0, return: Error(cannot_create))
  let info = HousingDecorInfoId(entry.housing_decor_info_id)
  use row <- result.try(sold_row(tables:, id: info))
  use <- bool.guard(
    when: !unlocked(tables:, at:, prerequisite_id: row.prerequisite_id_unlock),
    return: Error(locked),
  )
  let colour = entry.color_shift_id
  use _ <- result.try(known_colour(tables:, colour:))
  use placed <- result.try(stood(
    tables:,
    running:,
    row: Ok(row),
    entry:,
    held: None,
  ))
  use <- bool.guard(
    when: list.length(at.decor) + list.length(running.added) >= at.owned_limit,
    return: Error(full),
  )
  use _ <- result.try(room(
    tables:,
    at:,
    running:,
    info:,
    before: None,
    after: placed,
  ))
  use _ <- result.try(stays(tables:, before: None, after: placed))
  let #(colour_price, token_price) = colour_price(tables:, colour:, token:)
  use running <- result.map(charged(
    running:,
    price: [#(row.cost_currency_type_id, row.cost), ..colour_price],
    token_price:,
  ))
  Running(..running, added: [
    NewDecor(housing_decor_info_id: info, color_shift_id: colour, placed:),
    ..running.added
  ])
}

/// Where the entry stands the decor of `row`, its link included: the held decor `held`, or a
/// purchase for none. `None` for the crate's type 0, which needs no row.
fn stood(
  tables tables: table_store.Tables,
  running running: Running,
  row row: Result(HousingDecorInfo, Int),
  entry entry: DecorEntry,
  held held: Option(HeldDecor),
) -> Result(Option(Placement), Int) {
  use <- bool.guard(
    when: store.placed_type(number: entry.decor_type) == Ok(None),
    return: Ok(None),
  )
  use row <- result.try(row)
  use placement <- result.try(placement_of(tables:, row:, entry:))
  use _ <- result.try(linkable(
    running:,
    placed_type: placement.placed_type,
    child: option.map(held, fn(decor) { decor.decor_id }),
    before: held
      |> option.then(fn(decor) { decor.placed })
      |> option.then(fn(placed) { placed.parent_decor_id }),
    parent: placement.parent_decor_id,
  ))
  Ok(Some(placement))
}

/// Where the entry stands a decor of `row`, or the code of the refusal: 29 for decor no house
/// places freely, 24 for a type that is not its hook's or a scale outside the row's range, and 20
/// for a float that is infinite or no number, a turn of no length, or a place or plot the
/// property does not hold.
fn placement_of(
  tables tables: table_store.Tables,
  row row: HousingDecorInfo,
  entry entry: DecorEntry,
) -> Result(Placement, Int) {
  use placed_type <- result.try(
    placed_type_of(row.hook_type_id)
    |> result.replace_error(cannot_modify),
  )
  use <- bool.guard(
    when: store.placed_type(number: entry.decor_type) != Ok(Some(placed_type)),
    return: Error(not_allowed),
  )
  use scale <- result.try(finite(entry.scale))
  use x <- result.try(finite(entry.position_x))
  use y <- result.try(finite(entry.position_y))
  use z <- result.try(finite(entry.position_z))
  use turn_x <- result.try(finite(entry.rotation_x))
  use turn_y <- result.try(finite(entry.rotation_y))
  use turn_z <- result.try(finite(entry.rotation_z))
  use turn_w <- result.try(finite(entry.rotation_w))
  use rotation <- result.try(normalised(turn_x, turn_y, turn_z, turn_w))
  let highest =
    formula_requirement.required_row(tables:, id: highest_formula).datafloat0
  let lowest =
    formula_requirement.required_row(tables:, id: sides_formula).datafloat01
  let sideways = fn(value) { float.absolute_value(value) <=. farthest_sideways }
  use <- bool.guard(
    when: !{ y <=. highest && y >=. lowest && sideways(x) && sideways(z) },
    return: Error(bad_place),
  )
  use <- bool.guard(
    when: !{
      entry.plot_index == store.no_plot
      || list.any(skyplot_plots.plots(tables:), fn(plot) {
        plot.index == entry.plot_index
      })
    },
    return: Error(bad_place),
  )
  use scale <- result.map(sized(row:, placed_type:, scale:))
  Placement(
    placed_type:,
    mannequin_word: entry.mannequin_word,
    plot_index: entry.plot_index,
    scale:,
    position: DecorPosition(x:, y:, z:),
    rotation:,
    parent_decor_id: case entry.parent_decor_id {
      0 -> None
      parent -> Some(parent)
    },
  )
}

/// The float of 32 bits a client sent, refused when it is infinite or no number.
pub fn finite(bits: Int) -> Result(Float, Int) {
  float32.bits(number: bits)
  |> result.try(float32.value)
  |> result.replace_error(bad_place)
}

/// The turn at length 1, each part rounded to the 32-bit float it is held and sent as, refused
/// when it has no length.
pub fn normalised(
  x: Float,
  y: Float,
  z: Float,
  w: Float,
) -> Result(DecorRotation, Int) {
  case float.square_root(x *. x +. y *. y +. z *. z +. w *. w) {
    Ok(length) if length >. 0.0 -> {
      let part = fn(value) { float32.rounded(value /. length) }
      Ok(DecorRotation(x: part(x), y: part(y), z: part(z), w: part(w)))
    }
    Ok(_) | Error(Nil) -> Error(bad_place)
  }
}

/// The scale a decor is held at: a mannequin's is 1; any other's is in its row's range, a sent 0
/// being 1 (bezgelor).
fn sized(
  row row: HousingDecorInfo,
  placed_type placed_type: PlacedType,
  scale scale: Float,
) -> Result(Float, Int) {
  case placed_type {
    MannequinDecor -> Ok(1.0)
    FreeDecor | LandscapeDecor -> {
      let scale = case scale <=. 0.0 && scale >=. 0.0 {
        True -> 1.0
        False -> scale
      }
      case scale >=. row.min_scale && scale <=. row.max_scale {
        True -> Ok(scale)
        False -> Error(not_allowed)
      }
    }
  }
}

/// Whether the client would link the child to `parent`, a parent it already has aside: 24 when
/// the child's hook takes no link, the parent is not another placed decor, or the link closes a
/// ring.
fn linkable(
  running running: Running,
  placed_type placed_type: PlacedType,
  child child: Option(Int),
  before before: Option(Int),
  parent parent: Option(Int),
) -> Result(Nil, Int) {
  use <- bool.guard(when: parent == before, return: Ok(Nil))
  case parent, placed_type {
    None, _ -> Ok(Nil)
    Some(parent), FreeDecor | Some(parent), LandscapeDecor ->
      case stands_clear_of(decor: running.decor, parent:, child:) {
        True -> Ok(Nil)
        False -> Error(not_allowed)
      }
    Some(_), MannequinDecor -> Error(not_allowed)
  }
}

/// Whether `parent` is a placed decor and neither it nor a decor above it is the child.
fn stands_clear_of(
  decor decor: Dict(Int, HeldDecor),
  parent parent: Int,
  child child: Option(Int),
) -> Bool {
  use <- bool.guard(when: Some(parent) == child, return: False)
  case dict.get(decor, parent) {
    Ok(HeldDecor(placed: Some(placement), ..)) ->
      case placement.parent_decor_id {
        Some(above) -> stands_clear_of(decor:, parent: above, child:)
        None -> True
      }
    Ok(HeldDecor(placed: None, ..)) | Error(Nil) -> False
  }
}

type Side {
  Inside
  Outside
}

fn side_of(tables tables: table_store.Tables, height height: Float) -> Side {
  case inside(tables:, height:) {
    True -> Inside
    False -> Outside
  }
}

/// Whether a height above the plot's (`plot_height`) is inside the house, for a decor and for
/// the player.
pub fn inside(tables tables: table_store.Tables, height height: Float) -> Bool {
  height <. side_line(tables:)
}

/// Whether a place on the plot is inside the house (`inside`).
pub fn inside_at(
  tables tables: table_store.Tables,
  place place: Place,
) -> Bool {
  inside(tables:, height: start_place.y(place) -. plot_height)
}

/// The height below which a decor is inside the house.
fn side_line(tables tables: table_store.Tables) -> Float {
  formula_requirement.required_row(tables:, id: sides_formula).datafloat0
}

/// 20 for a new height on the line between the sides, which the client places on neither, and
/// for a placed decor that would change sides.
fn stays(
  tables tables: table_store.Tables,
  before before: Option(Placement),
  after after: Option(Placement),
) -> Result(Nil, Int) {
  case before, after {
    _, None -> Ok(Nil)
    Some(before), Some(after) if before.position.y == after.position.y -> Ok(Nil)
    _, Some(after) -> {
      let height = after.position.y
      let line = side_line(tables:)
      let crossed = case before {
        Some(before) ->
          side_of(tables:, height: before.position.y)
          != side_of(tables:, height:)
        None -> False
      }
      case crossed || height <=. line && height >=. line {
        True -> Error(bad_place)
        False -> Ok(Nil)
      }
    }
  }
}

/// One count the client keeps of the placed decor.
type Count {
  OnSide(side: Side)
  /// A limit category, counted on one side or over the whole plot.
  OfCategory(id: Int, side: Option(Side))
}

/// The counts a decor of `info` placed so is part of, each with its limit; none for a decor in
/// the crate.
fn counted_in(
  tables tables: table_store.Tables,
  at at: At,
  info info: HousingDecorInfoId,
  placed placed: Option(Placement),
) -> List(#(Count, Int)) {
  case placed {
    None -> []
    Some(placement) -> {
      let side = side_of(tables:, height: placement.position.y)
      let limit = case side {
        Inside -> at.placed_limits.inside
        Outside -> at.placed_limits.outside
      }
      let of_category = {
        use row <- result.try(housing_decor_info.get(tables:, id: info))
        use category <- result.map(housing_decor_limit_category.get(
          tables:,
          id: HousingDecorLimitCategoryId(row.housing_decor_limit_category_id),
        ))
        let side = case category.id == per_side_category {
          True -> Some(side)
          False -> None
        }
        #(OfCategory(id: category.id, side:), category.decor_limit)
      }
      [#(OnSide(side), limit), ..result.values([of_category])]
    }
  }
}

/// 22 when the decor would be part of a count it is not part of and that is at its limit: a decor
/// over a limit still moves where it counts already.
fn room(
  tables tables: table_store.Tables,
  at at: At,
  running running: Running,
  info info: HousingDecorInfoId,
  before before: Option(Placement),
  after after: Option(Placement),
) -> Result(Nil, Int) {
  let counted =
    list.map(counted_in(tables:, at:, info:, placed: before), fn(one) { one.0 })
    |> set.from_list
  let joins =
    list.filter(counted_in(tables:, at:, info:, placed: after), fn(one) {
      !set.contains(counted, one.0)
    })
  use <- bool.guard(when: joins == [], return: Ok(Nil))
  let others =
    list.append(
      list.map(dict.values(running.decor), fn(held) {
        #(held.housing_decor_info_id, held.placed)
      }),
      list.map(running.added, fn(new) {
        #(new.housing_decor_info_id, new.placed)
      }),
    )
    |> list.flat_map(fn(decor) {
      counted_in(tables:, at:, info: decor.0, placed: decor.1)
    })
  case
    list.all(joins, fn(one) {
      let #(count, limit) = one
      list.count(others, fn(other) { other.0 == count }) < limit
    })
  {
    True -> Ok(Nil)
    False -> Error(too_many_placed)
  }
}

/// 24 for a colour that is no ColorShift row, 0 naming none.
fn known_colour(
  tables tables: table_store.Tables,
  colour colour: Int,
) -> Result(Nil, Int) {
  case
    colour == 0
    || result.is_ok(color_shift.get(tables:, id: ColorShiftId(colour)))
  {
    True -> Ok(Nil)
    False -> Error(not_allowed)
  }
}

/// What the colour costs, in currencies and in account currencies: nothing for no colour.
fn colour_price(
  tables tables: table_store.Tables,
  colour colour: Int,
  token token: Int,
) -> #(List(#(Int, Int)), List(#(Int, Int))) {
  use <- bool.guard(when: colour == 0, return: #([], []))
  let formula = formula_requirement.required_row(tables:, id: colour_formula)
  case token {
    1 -> #([], [#(service_token, formula.dataint01)])
    _ -> #([#(credits, formula.dataint0)], [])
  }
}

/// The totals after both prices are taken, or 21.
fn charged(
  running running: Running,
  price price: List(#(Int, Int)),
  token_price token_price: List(#(Int, Int)),
) -> Result(Running, Int) {
  use currencies <- result.try(paid(amounts: running.currencies, price:))
  use account_currencies <- result.map(paid(
    amounts: running.account_currencies,
    price: token_price,
  ))
  Running(..running, currencies:, account_currencies:)
}

/// The totals after each cost of the price is taken, or 21 when one of them does not have it.
pub fn paid(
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

/// Every placed decor `which` takes, put in the crate, with each link to one of them cleared:
/// the rows that change.
pub fn crated(
  held: List(HeldDecor),
  which which: fn(Placement) -> Bool,
) -> List(HeldDecor) {
  let taken =
    list.filter(held, fn(one) { option.map(one.placed, which) == Some(True) })
    |> list.map(fn(one) { one.decor_id })
    |> set.from_list
  let after =
    unlinked(decor: by_id(held), parents: taken)
    |> dict.map_values(fn(decor_id, one) {
      case set.contains(taken, decor_id) {
        True -> HeldDecor(..one, placed: None)
        False -> one
      }
    })
  differing(held:, after:)
}

/// What Crate All stores: every placed decor in the crate, none when nothing is placed.
pub fn crate_all(
  at at: At,
  residence_realm residence_realm: Int,
  residence_id residence_id: Int,
) -> Result(Option(Change), Int) {
  use _ <- result.map(on_own_plot(at:, residence_realm:, residence_id:))
  case crated(at.decor, which: fn(_) { True }) {
    [] -> None
    changed -> Some(Change(..no_change, changed:))
  }
}

/// The decor the character holds once `change` is stored, `added` the new rows.
pub fn applied(
  held held: List(HeldDecor),
  change change: Change,
  added added: List(HeldDecor),
) -> List(HeldDecor) {
  let changed = by_id(change.changed)
  let removed = by_id(change.removed)
  held
  |> list.filter(fn(held) { !dict.has_key(removed, held.decor_id) })
  |> list.map(fn(held) { result.unwrap(dict.get(changed, held.decor_id), held) })
  |> list.append(added)
}

/// The row of a decor a vendor sells on a player's plot.
fn sold_row(
  tables tables: table_store.Tables,
  id id: HousingDecorInfoId,
) -> Result(HousingDecorInfo, Int) {
  use row <- result.try(
    housing_decor_info.get(tables:, id:) |> result.replace_error(not_sold),
  )
  case
    result.is_ok(placed_type_of(row.hook_type_id))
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

/// A held decor as 0x04DE carries it: where it stands, or in the crate with type 0 and on no
/// plot (`opcode.0x4de.decor_entry`). The unit of an active prop is 0, and the client shows the
/// decor without one (`0x1405ab8c0`).
fn entry_of(
  realm_id realm_id: Int,
  residence residence: HeldResidence,
  decor decor: HeldDecor,
) -> DecorEntry {
  let crated =
    DecorEntry(
      residence_realm: realm_id,
      residence_id: residence.residence_id,
      decor_id: decor.decor_id,
      decor_type: 0,
      mannequin_word: 0,
      hook_index: 0,
      second_hook_choice: 0,
      plot_index: store.no_plot,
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
  case decor.placed {
    None -> crated
    Some(placement) ->
      DecorEntry(
        ..crated,
        decor_type: store.placed_type_number(placement.placed_type),
        mannequin_word: placement.mannequin_word,
        plot_index: placement.plot_index,
        scale: float32.to_bits(placement.scale),
        position_x: float32.to_bits(placement.position.x),
        position_y: float32.to_bits(placement.position.y),
        position_z: float32.to_bits(placement.position.z),
        rotation_x: float32.to_bits(placement.rotation.x),
        rotation_y: float32.to_bits(placement.rotation.y),
        rotation_z: float32.to_bits(placement.rotation.z),
        rotation_w: float32.to_bits(placement.rotation.w),
        parent_decor_id: option.unwrap(placement.parent_decor_id, 0),
      )
  }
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

/// All the decor as an entry onto the plot tells it: each message states how many follow, so
/// the loading screen stays until the last one (`opcode.0x4de`).
pub fn entry_frames(
  realm_id realm_id: Int,
  residence residence: HeldResidence,
  decor decor: List(HeldDecor),
) -> List(Frame) {
  frames(
    entries: list.map(decor, entry_of(realm_id:, residence:, decor: _)),
    remaining: function.identity,
  )
}

/// The frames of a player already in the world: each states 0 remaining, since a number above 0
/// holds the loading screen (`opcode.0x4de`).
fn world_frames(entries entries: List(DecorEntry)) -> List(Frame) {
  frames(entries:, remaining: fn(_following) { 0 })
}

/// What a saved change tells the client: the entry of each decor in `held`, the added and the
/// changed, and each destroyed decor's with the info id 0, which removes it
/// (`opcode.0x4de.decor_entry`).
pub fn changed_frames(
  realm_id realm_id: Int,
  residence residence: HeldResidence,
  held held: List(HeldDecor),
  removed removed: List(HeldDecor),
) -> List(Frame) {
  let entry = entry_of(realm_id:, residence:, decor: _)
  world_frames(entries: list.append(
    list.map(held, entry),
    list.map(removed, fn(held) {
      DecorEntry(..entry(held), housing_decor_info_id: 0)
    }),
  ))
}

/// What the refused entries of one message tell the client: each one's result, then the decor as
/// `decor` holds it, the committed state, which puts the client's copy back: the client keeps
/// nothing of a refused change (`0x1405aaeb0`), and the entry is sent again as bezgelor does.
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
        world_frames(entries: [entry_of(realm_id:, residence:, decor: held)])
      _, _ -> []
    }
    [result_frame(code: refusal.code), ..stored]
  })
}

/// What a change that was not stored tells the client: its refused entries, then every other
/// decor the change would have touched, as `decor` holds it.
pub fn unsaved_frames(
  realm_id realm_id: Int,
  residence residence: Option(HeldResidence),
  decor decor: List(HeldDecor),
  change change: Change,
  refusals refusals: List(Refusal),
) -> List(Frame) {
  let touched = by_id(list.append(change.changed, change.removed))
  let resent =
    set.from_list(
      option.values(list.map(refusals, fn(refusal) { refusal.decor_id })),
    )
  let others = case residence {
    Some(residence) ->
      list.filter_map(decor, fn(held) {
        case
          dict.has_key(touched, held.decor_id)
          && !set.contains(resent, held.decor_id)
        {
          True -> Ok(entry_of(realm_id:, residence:, decor: held))
          False -> Error(Nil)
        }
      })
    None -> []
  }
  list.append(
    refusal_frames(realm_id:, residence:, decor:, refusals:),
    world_frames(entries: others),
  )
}

/// 0x0536 with a HousingResult code: the handler reads neither the realm nor the 64-bit id, and
/// an empty name prints the result's own text (`opcode.0x536`).
pub fn result_frame(code code: Int) -> Frame {
  named_result_frame(code:, name: "")
}

/// `result_frame` about the player this name names: the texts of some codes exist only with a
/// name (`HousingLib.HousingResult.visit`).
pub fn named_result_frame(code code: Int, name name: String) -> Frame {
  Frame(
    message_id: housing_result.message_id,
    body: bit_stream.must(
      HousingResult(realm: 0, field_2: 0, name:, result: code),
      housing_result.encode,
    ),
  )
}
