//// Which home a player of the Skyplot stands on, and what a visitor is sent of it.

import genesis_prime/data/message/housing_visit_asked.{type HousingVisitAsked}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{
  type CharacterId, type HeldDecor, type HeldResidence,
}
import genesis_prime/shared/creature/static_object
import genesis_prime/shared/player/map_answer
import gleam/option.{type Option, None}
import gleam/set.{type Set}

/// The home of another player the player is visiting, if any.
pub type Visit {
  NotVisiting
  /// On the way to the home, or on it before the first read of it answers.
  Entering(home: store.Home)
  /// The home as the player was last sent it.
  Shown(home: store.Home, decor: List(HeldDecor), unread: Unread)
}

/// What the owner of a shown home changed that the visitor has not read, and whether the timer
/// that reads it is running.
pub type Unread {
  Unread(decor_ids: Set(Int), house: Bool, timing: Bool)
}

/// The player as a visit is judged for it.
pub type Visitor {
  Visitor(
    visit: Visit,
    residence: Option(HeldResidence),
    character_id: CharacterId,
    name: String,
    realm_id: Int,
    on_a_plot: Bool,
    dead: Bool,
  )
}

/// What a press for a home, or the store's answer about it, comes to.
pub type Judged {
  /// Refused with a HousingResult code, about the player this name names.
  Refused(code: Int, name: String)
  /// The player goes to its own plot.
  GoesHome
  /// The store is asked whose home it is.
  Searches(by: store.HomeBy, name: String)
  /// Nobody moves.
  Stays(why: String)
  /// The player goes to this home.
  Joins(home: store.Home)
}

/// What a read of the home comes to.
pub type Read {
  /// The player is sent these frames; `plug` is the building the map is told when it differs
  /// from the one it has, and `replaced` whether a house the player was shown is gone.
  Showing(
    visit: Visit,
    frames: List(Frame),
    plug: Option(static_object.Plug),
    replaced: Bool,
  )
  /// The home was never shown: the player leaves it, told this code.
  Unshown(code: Int, name: String)
  /// The player is shown what it was shown.
  Kept(visit: Visit)
}

pub fn judge(
  asked _asked: HousingVisitAsked,
  visitor _visitor: Visitor,
) -> Judged {
  Stays(why: "visits are not built")
}

pub fn found(
  answer _answer: store.HomeAnswer,
  by _by: store.HomeBy,
  name _name: String,
  visitor _visitor: Visitor,
) -> Judged {
  Stays(why: "visits are not built")
}

pub fn changed(
  visit visit: Visit,
  change _change: map_answer.PlotChange,
) -> #(Visit, Option(Int)) {
  #(visit, None)
}

pub fn due(
  visit visit: Visit,
  reader _reader: CharacterId,
) -> #(Visit, Option(store.HomeRequest)) {
  #(visit, None)
}

pub fn timer_started(visit _visit: Visit) -> List(Int) {
  []
}

pub fn read(
  tables _tables: table_store.Tables,
  visit visit: Visit,
  visitor _visitor: Visitor,
  rows _rows: store.HomeRows,
  answer _answer: Option(store.HomeAnswer),
) -> Read {
  Kept(visit:)
}
