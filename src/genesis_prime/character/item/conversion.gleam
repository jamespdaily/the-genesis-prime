//// A resource conversion (0x00D7): what a ResourceConversion row takes and gives.

import genesis_prime/data/table/id.{type Item2Id}
import genesis_prime/data/table/resource_conversion.{type ResourceConversion}
import gleam/option.{type Option}

/// What a conversion takes.
pub type Source {
  BagItem(item2_id: Item2Id)
  AccountCurrency(account_currency_type_id: Int)
  CharacterCurrency(currency_type_id: Int)
}

/// What a conversion gives.
pub type Target {
  Item(item2_id: Item2Id)
  Reputation(faction2_id: Int)
  Currency(currency_type_id: Int)
}

/// The account currency a row takes besides its source, each turn.
pub type Surcharge {
  Surcharge(account_currency_type_id: Int, count: Int)
}

/// One turn of a conversion.
pub type Exchange {
  Exchange(
    source: Source,
    source_count: Int,
    target: Target,
    target_count: Int,
    surcharge: Option(Surcharge),
    needs_no_window: Bool,
  )
}

/// Why the server does not serve a row.
pub type Unserved {
  TurnInVendorOnly
  IntoItself
  CountUnread
  UnknownType(type_enum: Int)
}

/// What a turn of the row takes and gives.
pub fn exchange(row row: ResourceConversion) -> Result(Exchange, Unserved) {
  Error(UnknownType(row.resource_conversion_type_enum))
}
