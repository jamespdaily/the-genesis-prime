//// The two doors of a house: their ids, the press that walks a player through one and where a
//// login of a player saved in a house arrives.
////
//// ```
//// 0x052F ─▶ own residence ▶ a house ▶ alive ▶ a door on the player's side ▶ within reach
////        ─▶ the other door's place, where the unit puts the player
//// ```
////
//// - The client's report of a door (0x04E6) is taken with the decor's props
////   (genesis_prime/character/residence/decor_prop), and stands the unit that is pressed.
//// - A door's id is no decor's: the residence id cut to 60 bits for the Outside column of
////   HousingResidenceInfo, and the same with the top bit set for the Inside column
////   (`opcode.0x4e6.door`, `0x1405b2450`).
//// - 0x052F names the residence alone (`opcode.0x52f`), so the side is the player's height:
////   the lower of the two places is the inside one. That the server moves the player is
////   inferred, since the client gives the two places and no other way in.

import genesis_prime/character/residence/decor
import genesis_prime/character/residence/house_design.{type Doors}
import genesis_prime/character/residence/residence_map
import genesis_prime/character/residence/skyplot_property
import genesis_prime/data/message/housing_door_use.{type HousingDoorUse}
import genesis_prime/data/table/id.{type RaceId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/store/store.{type HeldResidence}
import genesis_prime/shared/combat/hit_radius
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/spell_plan.{Limits}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/option.{type Option, None, Some}
import gleam/result

/// How far from a door's unit a press is taken, edge to edge in three dimensions: the client's
/// 8.0 (`0x140c48300`) and the 3.0 a request may add.
const reach = Limits(min: 0.0, max: 11.0, vertical: -1.0)

/// A height below this is under every house's inside place, so a player saved there is in no
/// place that exists: bezgelor's value, a marked guess.
const below_every_house = -1050.0

/// The ids of a residence's two doors: of the Outside column, then of the Inside column.
fn ids(residence_id residence_id: Int) -> #(Int, Int) {
  let outside = int.bitwise_and(residence_id, 0x0fffffffffffffff)
  #(outside, int.bitwise_or(outside, 0x8000000000000000))
}

/// Whether `decor_id` is the id of one of the residence's two doors.
pub fn is_door(residence_id residence_id: Int, decor_id decor_id: Int) -> Bool {
  let #(outside_id, inside_id) = ids(residence_id:)
  decor_id == outside_id || decor_id == inside_id
}

/// The place of the column the residence's door `door_id` reports under.
pub fn column(
  doors doors: Doors,
  residence_id residence_id: Int,
  door_id door_id: Int,
) -> Place {
  case door_id == ids(residence_id:).0 {
    True -> doors.outside_column
    False -> doors.inside_column
  }
}

/// Why a press of a door moves nobody.
pub type Refusal {
  AnotherResidence
  NoHouse
  Dead
  /// No unit stands for the door on the player's side.
  NoDoor
  TooFar
}

/// The sentence the log gives a refusal.
pub fn why(refusal refusal: Refusal) -> String {
  case refusal {
    AnotherResidence -> "a residence that is not the player's"
    NoHouse -> "no house stands"
    Dead -> "the player is dead"
    NoDoor -> "no door stands on the player's side"
    TooFar -> "the player is too far from the door"
  }
}

/// Where a press of a door at `place` puts the player, or why it moves nobody. `standing` is
/// the doors' units, by door id, at the places they stand.
pub fn press(
  tables tables: table_store.Tables,
  held held: Option(HeldResidence),
  realm_id realm_id: Int,
  asked asked: HousingDoorUse,
  standing standing: Dict(Int, Place),
  place place: Place,
  race_id race_id: RaceId,
  dead dead: Bool,
) -> Result(Place, Refusal) {
  use home <- result.try(
    decor.own_residence(
      held:,
      realm_id:,
      residence_realm: asked.residence_realm,
      residence_id: asked.residence_id,
    )
    |> result.replace_error(AnotherResidence),
  )
  use doors <- result.try(
    house_design.standing(tables:, residence: home).doors
    |> option.to_result(NoHouse),
  )
  use <- bool.guard(when: dead, return: Error(Dead))
  let #(pressed, other) =
    sides(tables:, doors:, residence_id: home.residence_id, place:)
  use door <- result.try(
    dict.get(standing, pressed) |> result.replace_error(NoDoor),
  )
  let range =
    activate.range_of(
      limits: reach,
      caster: activate.Body(
        place:,
        radius: hit_radius.of_playing(tables:, race_id:),
      ),
      target: activate.Body(place: door, radius: doors.hit_radius),
    )
  case range {
    activate.Within -> Ok(other)
    activate.TooClose | activate.TooFar | activate.TooHigh -> Error(TooFar)
  }
}

/// The id of the door on the side of the player at `place`, and the place of the other door.
fn sides(
  tables tables: table_store.Tables,
  doors doors: Doors,
  residence_id residence_id: Int,
  place place: Place,
) -> #(Int, Place) {
  let #(outside_id, inside_id) = ids(residence_id:)
  // The player is at the Outside column's door when its side of the line is that column's.
  case decor.inside_at(tables:, place:) == outside_column_is_inside(doors:) {
    True -> #(outside_id, doors.inside_column)
    False -> #(inside_id, doors.outside_column)
  }
}

/// Whether the Outside column's door is the one inside the house: of the two places, the lower
/// is the inside one.
fn outside_column_is_inside(doors doors: Doors) -> Bool {
  start_place.y(doors.outside_column) <. start_place.y(doors.inside_column)
}

/// The place of the door inside the house.
fn inside_door(doors doors: Doors) -> Place {
  case outside_column_is_inside(doors:) {
    True -> doors.outside_column
    False -> doors.inside_column
  }
}

/// Where a login of a visitor saved at `saved` on another player's home enters:
/// `entry_place`'s answer, but a place inside a house that has doors is the inside door of the
/// standing house. Nothing stored says which house the place was saved in, and the owner may
/// have replaced it while the visitor was away: a marked guess.
pub fn visitor_entry_place(
  tables tables: table_store.Tables,
  residence residence: HeldResidence,
  saved saved: Place,
) -> Place {
  let place = entry_place(tables:, residence: Some(residence), saved:)
  case house_design.standing(tables:, residence:).doors {
    Some(doors) ->
      case decor.inside_at(tables:, place:) {
        True -> inside_door(doors:)
        False -> place
      }
    None -> place
  }
}

/// Where a login of a player saved at `saved` enters: the saved place, or the plot's arrival
/// place for a place on a plot that no longer exists, inside with no house or below every
/// house.
pub fn entry_place(
  tables tables: table_store.Tables,
  residence residence: Option(HeldResidence),
  saved saved: Place,
) -> Place {
  use <- bool.guard(when: !residence_map.on_a_plot(place: saved), return: saved)
  let house = option.then(residence, store.house_plug(residence: _))
  let gone =
    start_place.y(saved) <. below_every_house
    || { decor.inside_at(tables:, place: saved) && option.is_none(house) }
  case gone {
    True -> skyplot_property.skyplot(tables:).entry
    False -> saved
  }
}
