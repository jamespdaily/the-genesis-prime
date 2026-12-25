//// What a character holds of each currency: the saved rows, the 15 amounts world entry sends
//// in 0x025E (genesis_prime/character/character_state) and the 0x0919 that gives the client a
//// new total (`opcode.0x919`, `opcode.0x25e`).
////
//// ```
//// store.CharacterLoaded.currencies ─▶ from_held ─▶ Currencies ─▶ bytes        (0x025E's 15 × u64, types 1 to 15)
//// a sale's or a buy's new total    ─▶ with_amount ─▶ Currencies ─▶ changed_frame (0x0919 kind type − 1)
//// a sale's payment                 ─▶ added(held, paid, cap(tables, type)) ─▶ the new total
//// a gain's before and new total    ─▶ total_frames ─▶ 0x0919, then 0x00DD of the difference
//// ```
////
//// - **Credits** are currency type 1, the first of the 15 (`opcode.0x25e`).
//// - **0x0919 carries the new total**, not a change: its kind is the currency type - 1 (0 sets
////   credits), and the client drops kinds 14 to 21 (`opcode.0x919`). Its two 32-bit fields
////   are 0.
//// - **0x00DD carries a gain**, not a total: it prints "You receive X" for the amount and
////   changes no total, so one 0x00DD beside the 0x0919 counts nothing twice
////   (`opcode.0xdd`, `opcode.0xdd.with_0x919`). The server never sends an amount of 0 or
////   less, because the client does nothing for it.
//// - **The cap** is the client's GetCurrencyCap (`0x1403b59f0`, `GetCurrencyCap.entitlement_14`):
////   credits GameFormula 1115 (500,000), Renown GameFormula 1116 (5,000), any other type its
////   CurrencyType capAmount, where 0 or no row is no cap. The client does not clamp
////   (`0x1403b5730`); `added` does, as the server's choice: the total stops at the cap and
////   the excess is lost. A purchase only lowers a total.

import genesis_prime/data/gap
import genesis_prime/data/kind/currency_kind
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/currency_changed.{CurrencyChanged}
import genesis_prime/data/message/currency_gained.{CurrencyGained}
import genesis_prime/data/table/currency_type
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{CurrencyTypeId, GameFormulaId}
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store
import gleam/bit_array
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, Some}
import gleam/result

/// The amounts held, by currency type (1 to 15); a type with no row is 0.
pub type Currencies {
  Currencies(amounts: Dict(Int, Int))
}

/// The currency type of credits, named once in `currency_kind`.
pub const credits_type = currency_kind.credits_type

/// The number of currency types 0x025E holds amounts for (`opcode.0x25e`).
const currency_types = 15

/// The GameFormula row whose dataint0 is the most credits a character holds
/// (`GetCurrencyCap.entitlement_14`).
const credit_cap_formula = 1115

/// The GameFormula row whose dataint0 is the most Renown a character holds
/// (`GetCurrencyCap.entitlement_14`).
const renown_cap_formula = 1116

/// What the tables must hold at load for the caps: the GameFormula rows of credits and
/// Renown.
pub fn requirements() -> List(table_store.Requirement) {
  [
    formula_requirement.row_present(
      from_table: "the server's credit cap",
      id: credit_cap_formula,
    ),
    formula_requirement.row_present(
      from_table: "the server's Renown cap",
      id: renown_cap_formula,
    ),
  ]
}

/// The currencies the saved rows give.
pub fn from_held(held held: List(store.HeldCurrency)) -> Currencies {
  Currencies(
    amounts: dict.from_list(
      list.map(held, fn(row) { #(row.currency_type_id, row.amount) }),
    ),
  )
}

/// The amounts as rows, as the rules that take the store's rows read them.
pub fn to_held(currencies currencies: Currencies) -> List(store.HeldCurrency) {
  dict.to_list(currencies.amounts)
  |> list.map(fn(row) {
    store.HeldCurrency(currency_type_id: row.0, amount: row.1)
  })
}

/// The credits held.
pub fn credits(currencies currencies: Currencies) -> Int {
  held(currencies:, currency_type_id: credits_type)
}

/// The currencies with `total` held of a currency type.
pub fn with_amount(
  currencies currencies: Currencies,
  currency_type_id currency_type_id: Int,
  total total: Int,
) -> Currencies {
  Currencies(amounts: dict.insert(currencies.amounts, currency_type_id, total))
}

/// What is held of a currency type, 0 when there is no row.
pub fn held(
  currencies currencies: Currencies,
  currency_type_id currency_type_id: Int,
) -> Int {
  result.unwrap(dict.get(currencies.amounts, currency_type_id), 0)
}

/// The most credits a character holds: they always have a cap.
pub fn credits_cap(tables tables: table_store.Tables) -> Int {
  formula_cap(tables:, formula: credit_cap_formula)
}

/// The most a character holds of a currency type (the client's GetCurrencyCap), or None
/// when the type has no cap.
pub fn cap(
  tables tables: table_store.Tables,
  currency_type_id currency_type_id: Int,
) -> Option(Int) {
  case currency_kind.kind_of(number: currency_type_id) {
    currency_kind.Credits -> Some(credits_cap(tables:))
    // Renown's cap is its own GameFormula row (`GetCurrencyCap.entitlement_14`).
    currency_kind.Renown ->
      Some(formula_cap(tables:, formula: renown_cap_formula))
    currency_kind.NoCurrency | currency_kind.Other(_) ->
      case currency_type.get(tables:, id: CurrencyTypeId(currency_type_id)) {
        Ok(row) if row.cap_amount > 0 -> Some(row.cap_amount)
        Ok(_) | Error(Nil) -> option.None
      }
  }
}

fn formula_cap(tables tables: table_store.Tables, formula formula: Int) -> Int {
  let assert Ok(row) = game_formula.get(tables:, id: GameFormulaId(formula))
    as "the cap's GameFormula row is required at load (requirements)"
  row.dataint0
}

/// The total held after `paid` is added to `held` under `cap`: it stops at the cap, and a
/// total already at the cap stays.
pub fn added(held held: Int, paid paid: Int, cap cap: Option(Int)) -> Int {
  case cap {
    option.None -> held + paid
    option.Some(cap) -> int.max(held, int.min(cap, held + paid))
  }
}

/// The 15 amounts of 0x025E, 8 bytes each, little-endian, type 1 first.
pub fn bytes(currencies currencies: Currencies) -> BitArray {
  int.range(from: 0, to: currency_types, with: [], run: list.prepend)
  |> list.reverse
  |> list.map(fn(index) {
    <<held(currencies:, currency_type_id: index + 1):little-size(64)>>
  })
  |> bit_array.concat
}

/// The 0x0919 that sets the client's amount of a currency type to `total`: kind type - 1
/// (`opcode.0x919`).
pub fn changed_frame(
  currency_type_id currency_type_id: Int,
  total total: Int,
) -> Frame {
  let body =
    bit_stream.must(
      CurrencyChanged(
        kind: currency_type_id - 1,
        total:,
        field_3: 0,
        field_4: 0,
      ),
      currency_changed.encode,
    )
  Frame(message_id: currency_changed.message_id, body:)
}

/// The frames of a currency that is `before` and becomes `total`: the 0x0919 that sets the
/// total, then, when the total is higher, the 0x00DD of the gain that prints "You receive X"
/// (`opcode.0xdd.with_0x919`). The gain is `total - before`, so a gain a cap cut short
/// shows what the player got, and a total that is not higher gives the 0x0919 alone, as the
/// client does nothing for an amount of 0 or less (`opcode.0xdd`). A spend uses `changed_frame`.
pub fn total_frames(
  currency_type_id currency_type_id: Int,
  before before: Int,
  total total: Int,
) -> List(Frame) {
  let total_frame = changed_frame(currency_type_id:, total:)
  case total > before {
    False -> [total_frame]
    True -> {
      let body =
        bit_stream.must(
          CurrencyGained(
            currency_type_id:,
            amount: total - before,
            signature_amount: 0,
          ),
          currency_gained.encode,
        )
      [total_frame, Frame(message_id: currency_gained.message_id, body:)]
    }
  }
}

/// What the currency messages leave undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Currency",
      missing: "which gains retail sent the gain notice (0xDD) for: the client does not say, so the server sends one with each currency total that rose, for credits and every other currency",
    ),
    gap.Entry(
      area: "Currency",
      missing: "the part of a gain that came from Signature: the notice carries 0 for it, which is right while the server does not send the player's reward property 39 (AccountCurrency) and gives no premium bonus, since the Signature word changes only the client's chat line, so the client prints no Signature line. The client's RewardPropertyPremiumModifier rows 227 to 230 (system 1, tier 1, the tier the server tells every player) give property 39 a 0.5 bonus for currencies 15 to 18, a 50% essence bonus the server neither pays nor tells.",
    ),
  ]
}
