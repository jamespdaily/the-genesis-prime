//// How a player leaves its plot: the place kept as it goes to one, and where the exit pad takes
//// it from there. The Escape House button leaves no plot: the unit places the player within it
//// (genesis_prime/unit/spell/casting).
////
//// ```
//// house recall or hologram, from outside World 1229 ─▶ keep the place the unit stands at
//// exit pad ─▶ on a plot and alive? ─▶ the kept place, else the bind place, else the capital
//// ```
////
//// - The kept place is where the unit stands as it asks to be moved, and a move from one plot
////   to another keeps the one held. The client calls the pad "Exit Teleporter" (Creature2 6153)
////   and names no place it leads to, so both are a marked server guess. Every place save writes the kept place beside the place itself
////   (`save_place.sql`).
//// - With no kept place the player goes to its bind point, else to its faction's capital, the
////   Transmat Terminal of BindPoint 21 (Thayd, Exile) or 56 (Illium, Dominion): a marked guess,
////   the two points bezgelor uses.
//// - The pad stands on a plot only, so an ask from outside World 1229 is refused. A dead player
////   is refused too, a marked guess. A visitor leaves as an owner does.

import genesis_prime/character/residence/residence_map
import genesis_prime/data/gap
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/shared/unit/faction_level
import gleam/bool
import gleam/dict.{type Dict}
import gleam/option.{type Option, Some}
import gleam/result

/// BindPoint 21, the Exile capital's terminal in Thayd.
const exile_capital = 21

/// BindPoint 56, the Dominion capital's terminal in Illium.
const dominion_capital = 56

/// Why a use of the pad moves nobody.
pub type Refusal {
  NotOnAPlot
  Dead
  /// No place is kept, and neither the bind point nor the capital has one.
  NowhereToGo
}

/// The sentence the log gives a refusal.
pub fn why(refusal refusal: Refusal) -> String {
  case refusal {
    NotOnAPlot -> "the player is not on a plot of the Skyplot"
    Dead -> "the player is dead"
    NowhereToGo ->
      "no place is kept, and neither the bind point nor the capital has one"
  }
}

/// The place kept after a go to a plot from `from`, when `held` was kept before it: a move from
/// one plot to another keeps what was held.
pub fn kept(held held: Option(Place), from from: Place) -> Option(Place) {
  use <- bool.guard(when: residence_map.on_a_plot(place: from), return: held)
  Some(from)
}

/// Where the exit pad takes a player from the map `map`, or why it moves nobody.
pub fn destination(
  map map: MapId,
  alive alive: Bool,
  held held: Option(Place),
  bind_point_id bind_point_id: Int,
  faction_id faction_id: Int,
  bind_places bind_places: Dict(Int, Place),
) -> Result(Place, Refusal) {
  use <- bool.guard(
    when: map.world_id != residence_map.skyplot_world_id,
    return: Error(NotOnAPlot),
  )
  use <- bool.guard(when: !alive, return: Error(Dead))
  way_off(held:, bind_point_id:, faction_id:, bind_places:)
  |> result.replace_error(NowhereToGo)
}

/// Where a player that leaves the plots goes: the place kept, else the bind point, else the
/// capital of its faction. `Error(Nil)` when none of them names a place.
pub fn way_off(
  held held: Option(Place),
  bind_point_id bind_point_id: Int,
  faction_id faction_id: Int,
  bind_places bind_places: Dict(Int, Place),
) -> Result(Place, Nil) {
  let capital = case faction_id == faction_level.exile_faction {
    True -> exile_capital
    False -> dominion_capital
  }
  option.to_result(held, Nil)
  |> result.lazy_or(fn() { dict.get(bind_places, bind_point_id) })
  |> result.lazy_or(fn() { dict.get(bind_places, capital) })
}

/// What the server does not do on the way off a plot, each a marked guess.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Housing entry",
      missing: "a dead player's exit pad: the server moves nobody, a marked guess, since the client names no rule",
    ),
    gap.Entry(
      area: "Housing entry",
      missing: "where the exit pad leads: the place left, else the bind point, else the capital, each a marked guess",
    ),
    gap.Entry(
      area: "Housing entry",
      missing: "the exit pad's place on a plot: the server takes bezgelor's, a marked guess, since no spawn data holds one",
    ),
  ]
}
