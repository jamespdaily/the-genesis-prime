//// What a ResourceConversion row takes and gives, decoded once from its
//// resourceConversionTypeEnum (`0x1404ab150`): a rule matches on `Kind`.

import genesis_prime/data/table/resource_conversion.{type ResourceConversion}

/// What the row turns into what.
pub type Kind {
  /// Type 0.
  ItemForItem
  /// Type 1.
  ItemForReputation
  /// Type 2: the source is an item sold to a turn-in vendor.
  TurnInSale
  /// Type 3.
  AccountCurrencyForReputation
  /// Type 4: one character currency for another.
  CurrencyForCurrency
  Other(number: Int)
}

/// The kind of a ResourceConversion row.
pub fn of_row(row: ResourceConversion) -> Kind {
  case row.resource_conversion_type_enum {
    0 -> ItemForItem
    1 -> ItemForReputation
    2 -> TurnInSale
    3 -> AccountCurrencyForReputation
    4 -> CurrencyForCurrency
    other -> Other(number: other)
  }
}
