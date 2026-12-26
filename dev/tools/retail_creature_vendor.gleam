//// Which creature sells what, by the retail record: the rule of the vendor import.

import genesis_prime/data/table/loader/store
import tools/jabbithole_vendors.{type Page}
import tools/retail_creature_drops.{type Geography, type Spawned}

/// What the client's mini map marker says of a creature.
pub type Mark {
  NotAVendor
  Shop
  Crafting
}

/// A creature of the client's Creature2 table: its id, the text of its name and its mark.
pub type Creature {
  Creature(id: Int, name: String, mark: Mark)
}

/// What the rule reads besides the spawns.
pub type Inputs {
  Inputs(
    pages: List(Page),
    creatures: List(Creature),
    geography: Geography,
    tables: store.Tables,
  )
}

/// A row the vendor stocks or, being deprecated, holds without stocking.
pub type Stock {
  Stock(position: Int, item2_id: Int, deprecated: Bool)
}

/// Why a row of a taken list is left out.
pub type RowReason {
  OneCurrency
  TwoCurrencies
  RecordPricedOtherwise
  NoBuyLot
  NoPrice
}

/// Why a creature takes no list.
pub type NoList {
  NoPageOfTheName
  NoPageInTheZones
  DifferentLists(urls: List(String))
  SpawnOutsideTheZones
}

/// What the rule did with one creature.
pub type Outcome {
  Sells(
    creature_id: Int,
    mark: Mark,
    pages: List(Page),
    stock: List(Stock),
    left_out: List(RowReason),
  )
  EmptyShop(creature_id: Int, why: NoList)
  Unsold(creature_id: Int, mark: Mark, why: NoList)
}

/// Why the rule refuses the run.
pub type Refusal {
  UnknownItem(item2_id: Int, url: String)
}

/// The mark of a MiniMapMarker row's Lua name.
pub fn mark_of(lua_name _lua_name: String) -> Mark {
  NotAVendor
}

/// The outcome for each spawned creature, in creature id order.
pub fn plan(
  inputs _inputs: Inputs,
  spawned _spawned: List(Spawned),
) -> Result(List(Outcome), Refusal) {
  Ok([])
}
