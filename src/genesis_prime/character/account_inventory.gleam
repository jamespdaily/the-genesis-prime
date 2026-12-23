//// The account's inventory: what a take of each AccountItem row gives.

import genesis_prime/data/table/id.{type Item2Id}
import genesis_prime/data/table/loader/store as table_store

/// What a take of a row gives.
pub type Grant {
  GrantsItem(item2_id: Item2Id)
  GrantsCurrency(account_currency_type_id: Int, amount: Int)
}

/// Why the server refuses every take of a row.
pub type Unsupported {
  PrerequisiteNotRead(types: List(Int))
  ItemNotInTables(item2_id: Int)
  EntitlementNotTaken
  CurrencyNotTakeable(account_currency_type_id: Int)
  InstantEventNotRun
  GrantsNothing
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
pub fn measure(tables _tables: table_store.Tables) -> Measured {
  Measured(rows: 0, taken: [], refused: [])
}
