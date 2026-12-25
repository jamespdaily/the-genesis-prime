//// The decor of a character's crate: what a change of decor (0x050B) and the use of a
//// decor item from the bags (0x04E7) do.

import genesis_prime/character/item/equip_requirement
import genesis_prime/data/message/decor_entry.{type DecorEntry}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{
  type CurrencyChange, type HeldAccountCurrency, type HeldCurrency,
  type HeldDecor, type HeldItem, type HeldResidence, type NewDecor,
}
import genesis_prime/shared/item/item_charge
import genesis_prime/shared/unit/unit_facts
import gleam/option.{type Option, None}

/// What a change of decor is judged against: the character as it is now.
pub type At {
  At(
    residence: Option(HeldResidence),
    realm_id: Int,
    on_plot: Bool,
    decor: List(HeldDecor),
    currencies: List(HeldCurrency),
    account_currencies: List(HeldAccountCurrency),
    owned_limit: Int,
    wearer: equip_requirement.Wearer,
  )
}

/// What the accepted entries of one message change, all of it in one transaction. The
/// `currency_type_id` of an account currency's change is its AccountCurrencyType id.
pub type Change {
  Change(
    added: List(NewDecor),
    removed: List(HeldDecor),
    currencies: List(CurrencyChange),
    account_currencies: List(CurrencyChange),
  )
}

/// An entry the server refused: the client's HousingResult code, and the stored entry the
/// client gets again, none for a purchase.
pub type Refusal {
  Refusal(code: Int, stored: Option(HeldDecor))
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

/// The most decor a residence owns, crate and placed together.
pub fn owned_limit(
  tables _tables: table_store.Tables,
  reward_decor _reward_decor: Int,
) -> Int {
  0
}

/// The entries of one 0x050B judged.
pub fn judge(
  tables _tables: table_store.Tables,
  at _at: At,
  operation _operation: Int,
  entries _entries: List(DecorEntry),
  pay_with_tokens _pay_with_tokens: List(Int),
) -> Judged {
  Judged(change: None, refusals: [])
}

/// What the use of the decor item `item` takes from the bags and adds to the crate, or the
/// HousingResult code of the refusal.
pub fn crate_item(
  tables _tables: table_store.Tables,
  at _at: At,
  item _item: HeldItem,
) -> Result(#(item_charge.Spend, NewDecor), Int) {
  Error(0)
}

/// The 0x04DE frames that send the crate decor `decor` of the residence.
pub fn crate_frames(
  realm_id _realm_id: Int,
  residence _residence: HeldResidence,
  decor _decor: List(HeldDecor),
) -> List(Frame) {
  []
}
