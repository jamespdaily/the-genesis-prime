//// The slots of the ring the units of one marker stand on (`genesis_prime/map/objective_spawn`),
//// the server's marked guess of where in a circle each stands.
////
////   marker radius + occupants -> `ring_points` (or `outer_points`, outside what stands) -> slots

import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/order
import gleam/result
import gleam_community/maths

/// The least distance between two units of one creature, a server's marked guess: 260 of the
/// 15,671 stored retail rows (1.7 percent) have a sibling of the same creature within 1 m,
/// and the 5th percentile of the gap is 1.7 m.
pub const least_gap = 1.0

/// The radius of a marker's ring when its most-held creature has `units` units on it: the
/// larger of half the marker's radius and the radius at which `units` units of that creature,
/// evenly dealt round the ring, stand at least `least_gap` apart (the chord of 2 pi / units of
/// that radius). Creatures of other kinds may stand as near as they fall, so only the most
/// units of one creature widens it.
pub fn ring_radius(
  marker_radius marker_radius: Float,
  units units: Int,
) -> Float {
  case units {
    n if n <= 1 -> marker_radius /. 2.0
    _ ->
      float.max(
        marker_radius /. 2.0,
        least_gap /. { 2.0 *. maths.sin(maths.pi() /. int.to_float(units)) },
      )
  }
}

/// One ring slot: the angle of its point on the ring and the ring's radius.
pub type RingSlot {
  RingSlot(angle: Float, reach: Float)
}

/// The slots of the ring of the creatures a marker stands, `occupants` their Creature2 ids in
/// slot order: one slot at the centre for one occupant, else the ring of `ring_radius` for the
/// most units `k` any creature has, cut into `k` * `w` equal steps, each slot a step of its
/// own. The steps are `w` lanes of `k`, a lane's steps `w` apart, and a creature's units
/// are dealt into one lane (`deal_lanes`), so two of its units are at least 1 / `k` of the
/// circle apart and stand `least_gap` apart on that radius. Units of different creatures
/// stand on different steps, and with one unit each they are 2 pi / (number of creatures)
/// apart in the order of the slots.
pub fn ring_points(
  marker_radius marker_radius: Float,
  occupants occupants: List(Int),
) -> List(RingSlot) {
  case occupants {
    [] -> []
    [_] -> [RingSlot(angle: 0.0, reach: 0.0)]
    _ -> {
      let by_size =
        list.index_map(occupants, fn(creature, slot) { #(creature, slot) })
        |> list.group(fn(entry) { entry.0 })
        |> dict.values
        |> list.map(fn(held) {
          list.map(held, fn(entry) { entry.1 }) |> list.sort(int.compare)
        })
        |> list.sort(fn(one, other) {
          int.compare(list.length(other), list.length(one))
          |> order.break_tie(int.compare(
            result.unwrap(list.first(one), 0),
            result.unwrap(list.first(other), 0),
          ))
        })
      let most =
        list.fold(by_size, 0, fn(most, slots) {
          int.max(most, list.length(slots))
        })
      let #(lanes, dealt) =
        lanes_for(sizes: by_size, most:, total: list.length(occupants))
      let reach = ring_radius(marker_radius:, units: most)
      list.flat_map(dealt, fn(entry) {
        let #(lane, before, slots) = entry
        list.index_map(slots, fn(slot, nth) {
          #(slot, lane + { before + nth } * lanes)
        })
      })
      |> list.sort(fn(one, other) { int.compare(one.0, other.0) })
      |> list.map(fn(entry) {
        RingSlot(
          angle: 2.0
            *. maths.pi()
            *. int.to_float(entry.1)
            /. int.to_float(most * lanes),
          reach:,
        )
      })
    }
  }
}

/// The fewest lanes of `most` steps, from as many as the `total` units fill, that hold every
/// creature of `sizes` (the slots of its units, the most units first) each wholly in one
/// lane, with each creature's lane, the steps taken before it in that lane and its slots. A
/// lane for each creature always holds them, so the search ends there.
fn lanes_for(
  sizes sizes: List(List(Int)),
  most most: Int,
  total total: Int,
) -> #(Int, List(#(Int, Int, List(Int)))) {
  search_lanes(sizes:, most:, lanes: { total + most - 1 } / most)
}

fn search_lanes(
  sizes sizes: List(List(Int)),
  most most: Int,
  lanes lanes: Int,
) -> #(Int, List(#(Int, Int, List(Int)))) {
  case deal_lanes(sizes:, lanes:, most:) {
    Ok(dealt) -> #(lanes, dealt)
    Error(Nil) -> search_lanes(sizes:, most:, lanes: lanes + 1)
  }
}

/// Each creature of `sizes` in the first of `lanes` lanes of `most` steps with room for all
/// its units: the lane, the steps taken in it before the creature, and its slots; none when a
/// creature fits no lane.
fn deal_lanes(
  sizes sizes: List(List(Int)),
  lanes lanes: Int,
  most most: Int,
) -> Result(List(#(Int, Int, List(Int))), Nil) {
  list.try_fold(sizes, #(list.repeat(0, lanes), []), fn(state, slots) {
    let #(taken, dealt) = state
    let units = list.length(slots)
    use lane <- result.try(
      list.index_map(taken, fn(held, lane) { #(lane, held) })
      |> list.find(fn(lane) { lane.1 + units <= most }),
    )
    Ok(
      #(
        list.index_map(taken, fn(held, other) {
          case other == lane.0 {
            True -> held + units
            False -> held
          }
        }),
        [#(lane.0, lane.1, slots), ..dealt],
      ),
    )
  })
  |> result.map(fn(state) { state.1 })
}

/// The slots of units added to a marker that stands `standing` others already: evenly on a
/// ring `least_gap` outside the others' (`ring_radius` of that many), or wider when the added
/// ones need it, so that none of the others moves. The server's marked guess.
pub fn outer_points(
  marker_radius marker_radius: Float,
  standing standing: Int,
  occupants occupants: List(Int),
) -> List(RingSlot) {
  let units = list.length(occupants)
  let reach =
    float.max(
      ring_radius(marker_radius:, units: standing) +. least_gap,
      ring_radius(marker_radius:, units:),
    )
  list.index_map(occupants, fn(_, slot) {
    RingSlot(
      angle: 2.0 *. maths.pi() *. int.to_float(slot) /. int.to_float(units),
      reach:,
    )
  })
}
