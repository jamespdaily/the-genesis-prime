//// Check 1 of the combat sitting for the sitting bot: a creature's new walk starts where its old one stood.

import bots/sitting_bot/cast_checks.{type Verdict, NotSeen}
import bots/sitting_bot/creature_book
import genesis_prime/data/gap
import genesis_prime/data/message/movement_kind_5.{type MovementKind5}
import genesis_prime/data/message/relayed_movement.{type RelayedMovement}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spline2.{type Spline2}
import genesis_prime/data/table/spline2_node.{type Spline2Node}
import genesis_prime/shared/creature/creature_route.{type Route}
import gleam/dict.{type Dict}
import gleam/option.{type Option, None}

/// The Creature2 id check 1 judges: the Explosives Expert of the combat sitting.
pub const explosives_expert = 25_828

/// The two tables' rows a walk is rebuilt from.
pub opaque type Routes {
  Routes(splines: Dict(Int, Spline2), nodes: Dict(Int, List(Spline2Node)))
}

/// Whether the two kind 5s of a pair had another 0x0638 of the unit between them.
pub type Pair {
  Entry
  Return
}

/// Why a kind 5, or a pair of them, was not judged.
pub type Unjudged {
  Backwards
  StartNotZero
  NoTime
  NoRoute
}

/// Why no route is built from a kind 5.
pub type Unbuilt {
  NotHeld(spline_id: Int)
  NotANumber
  Refused(refusal: creature_route.Refusal)
}

/// The biggest gap of the pairs judged, and the kind of pair that had it.
pub type Biggest {
  Biggest(gap: Float, pair: Pair)
}

/// What the watch has read and judged.
pub type Summary {
  Summary(
    kind_5s: Int,
    entry_pairs: Int,
    return_pairs: Int,
    biggest: Option(Biggest),
    elsewhere: Int,
    not_judged: Dict(Unjudged, Int),
  )
}

/// What the bot has read of the walks of creatures.
pub opaque type Watch {
  Watch(summary: Summary)
}

pub fn routes_from(
  splines _splines: List(Spline2),
  nodes _nodes: List(Spline2Node),
  named _named: List(Int),
) -> Routes {
  Routes(splines: dict.new(), nodes: dict.new())
}

pub fn routes_read(
  folder _folder: String,
) -> Result(Routes, table_store.LoadError) {
  Ok(routes_from(splines: [], nodes: [], named: []))
}

pub fn nodes_held(routes _routes: Routes) -> List(#(Int, Int)) {
  []
}

pub fn route_of(
  routes _routes: Routes,
  kind_5 kind_5: MovementKind5,
) -> Result(Route, Unbuilt) {
  Error(NotHeld(spline_id: kind_5.spline_id))
}

pub fn new() -> Watch {
  Watch(summary: Summary(
    kind_5s: 0,
    entry_pairs: 0,
    return_pairs: 0,
    biggest: None,
    elsewhere: 0,
    not_judged: dict.new(),
  ))
}

pub fn took_move(
  watch watch: Watch,
  routes _routes: Routes,
  creatures _creatures: creature_book.Book,
  unit_id _unit_id: Int,
  commands _commands: List(RelayedMovement),
) -> Watch {
  watch
}

pub fn removed(watch watch: Watch, unit_id _unit_id: Int) -> Watch {
  watch
}

pub fn summary(watch watch: Watch) -> Summary {
  watch.summary
}

pub fn verdict(watch _watch: Watch) -> Verdict {
  NotSeen
}

pub fn line(
  watch _watch: Watch,
  creatures _creatures: creature_book.Book,
) -> String {
  "check 1: stub"
}

pub fn gaps() -> List(gap.Entry) {
  []
}
