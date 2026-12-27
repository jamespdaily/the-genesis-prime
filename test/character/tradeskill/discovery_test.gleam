//// The hidden variants of grid recipes (`tradeskill/discovery`): where a character's circle
//// lies, what the client is told of it, which variant a marker makes and what a finish near a
//// circle tells. Expected values come from these places.
//// - `opcode.0x85f.floats`: the two floats of 0x85f and of each discovered entry of 0x856 are the
////   centre of a hidden variant's circle, and the row's vectorX and vectorY for any other.
//// - `0x14059e9a0`: the zone the client draws for a hidden variant is a quarter circle about
////   discoverableAngle degrees from +X toward +Y (discoverableQuadrant x 90 + 45 where the angle is
////   0), from vectorX - radius to vectorY + radius out.
//// - `CraftingLib.CodeEnumCraftingDiscoveryHotCold` (Cold 0, Warm 1, Hot 2) and
////   `CraftingLib.CodeEnumCraftingDirection` (N 1, then clockwise to NW 8, N toward +Y). A heat of
////   0 to 2 with direction 0 is a Lua error in the client, and 3 with 0 is a craft that tells none.
//// - `0x1405a0050`: the client names the recipe a marker makes among the variants the character
////   knows.
//// - The fixed centres are this server's placement (a marked choice: the client names only the
////   zone) worked out apart from the server for the fixture's rows: TradeskillSchematic2 201 and
////   204, hidden variants of the Cooking recipe 32, both vectorX 2, vectorY 2.5, radius 0.5, at
////   45 and 180 degrees. 273 is a taught variant of recipe 272, at (2.5, -1.0).

import character/world_entry_support
import genesis_prime/character/tradeskill/discovery
import genesis_prime/character/tradeskill/grid_craft
import genesis_prime/character/tradeskill/schematic_book.{Learned}
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/data/message/discovered_schematic.{DiscoveredSchematic}
import genesis_prime/data/message/float32
import genesis_prime/data/message/schematic_learned.{SchematicLearned}
import genesis_prime/data/message/tradeskill_craft_result
import genesis_prime/data/table/id.{TradeskillSchematic2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/tradeskill_schematic2.{type TradeskillSchematic2}
import genesis_prime/data/world/grid_point.{type GridPoint}
import genesis_prime/shared/spell/craft_spell.{
  Cold, East, Hint, Hot, NoHint, North, NorthEast, NorthWest, South, SouthEast,
  SouthWest, Warm, West,
}
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/set
import gleam_community/maths
import qcheck
import support/character_tables
import support/client_tables
import support/tradeskill_learn_support
import tools/owned_test
import unitest

/// The room a 32-bit point has from the sum that makes it.
const tolerance = 1.0e-3

fn places(character_id character_id: Int) -> discovery.Places {
  discovery.Places(character_id:, stored: dict.new())
}

fn row(tables: table_store.Tables, id: Int) -> TradeskillSchematic2 {
  let assert Ok(row) =
    tradeskill_schematic2.get(tables:, id: TradeskillSchematic2Id(id))
    as "the tables hold the recipe"
  row
}

pub fn a_known_hidden_variant_is_told_with_its_centre_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  assert schematic_book.learn(
      known: set.new(),
      tables:,
      schematic: 201,
      places: places(character_id: 1),
    )
    == Learned(SchematicLearned(
      tradeskill_id: 2,
      tradeskill_schematic2_id: 201,
      centre_x: float32.to_bits(1.3540112972259521),
      centre_y: float32.to_bits(1.7244021892547607),
    ))
    as "0x85f of a hidden variant carries the character's centre"
  let stored =
    discovery.Places(
      character_id: 1,
      stored: dict.from_list([#(201, grid_point.new(x: 9.0, y: -8.0))]),
    )
  let frames =
    tradeskill_book.login_list(
      book: [],
      learned: set.from_list([201, 204, 273]),
      tables:,
      places: stored,
      talents: tradeskill_learn_support.no_talents(),
    )
  let assert [listing] = world_entry_support.professions_lists(frames:)
    as "one 0x856"
  assert listing.learned_schematic2_ids == [201, 204, 273]
  assert listing.discovered
    == [
      DiscoveredSchematic(
        tradeskill_schematic2_id: 201,
        centre_x: float32.to_bits(9.0),
        centre_y: float32.to_bits(-8.0),
      ),
      DiscoveredSchematic(
        tradeskill_schematic2_id: 204,
        centre_x: float32.to_bits(-2.3700153827667236),
        centre_y: float32.to_bits(-0.5982986688613892),
      ),
    ]
    as "0x856 names the centre of each hidden variant it lists, the stored one first of all, and no taught variant"
  assert discovery.floats(places: stored, schematic: row(tables, 273))
    == #(2.5, -1.0)
    as "a taught variant keeps its row's vectors"
}

/// The drawn zone's middle angle in degrees.
fn drawn_angle(variant: TradeskillSchematic2) -> Float {
  case variant.discoverable_angle >. 0.0 {
    True -> variant.discoverable_angle
    False -> int.to_float(variant.discoverable_quadrant) *. 90.0 +. 45.0
  }
}

/// How far `centre` lies from the middle angle of the zone, in degrees.
fn degrees_off(centre: GridPoint, variant: TradeskillSchematic2) -> Float {
  let turned =
    maths.radians_to_degrees(maths.atan2(
      grid_point.y(centre),
      grid_point.x(centre),
    ))
    -. drawn_angle(variant)
  let assert Ok(wrapped) = float.modulo(turned +. 180.0, 360.0)
  float.absolute_value(wrapped -. 180.0)
}

/// Asserts the centre lies in the zone the client draws, the whole circle within the zone's sides
/// where the circle is small enough to.
fn assert_in_zone(centre: GridPoint, variant: TradeskillSchematic2) -> Nil {
  let name = "row " <> int.to_string(variant.id)
  let distance = grid_point.distance(from: grid_point.origin, to: centre)
  let least = variant.vector_x -. variant.radius
  let most = variant.vector_y +. variant.radius
  assert distance >=. least -. tolerance && distance <=. most +. tolerance
    as { name <> ": the centre is as far out as the zone reaches" }
  case variant.vector_x <=. variant.vector_y {
    True -> {
      assert distance >=. variant.vector_x -. tolerance
        && distance <=. variant.vector_y +. tolerance
        as { name <> ": the circle lies between the zone's two arcs" }
    }
    False -> Nil
  }
  let off = degrees_off(centre, variant)
  assert off <=. 45.0 +. tolerance as { name <> ": inside the quarter" }
  case distance >. 0.0 && variant.radius /. distance <. 0.70710678 {
    True -> {
      let assert Ok(half) = maths.asin(variant.radius /. distance)
      assert off +. maths.radians_to_degrees(half) <=. 45.0 +. tolerance
        as { name <> ": the whole circle is inside the quarter" }
    }
    False -> Nil
  }
}

pub fn a_hidden_centre_is_inside_its_drawn_zone_and_never_moves_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  list.each(
    [
      #(1, 201, grid_point.new(x: 1.3540112972259521, y: 1.7244021892547607)),
      #(7, 201, grid_point.new(x: 0.7771260142326355, y: 2.2309093475341797)),
      #(1, 204, grid_point.new(x: -2.3700153827667236, y: -0.5982986688613892)),
    ],
    fn(fixed) {
      let #(character_id, id, expected) = fixed
      let variant = row(tables, id)
      assert discovery.is_hidden(variant:)
      assert discovery.centre(places: places(character_id:), variant:)
        == expected
        as "the centre drawn for a character is the same at every call"
      assert_in_zone(expected, variant)
    },
  )
  assert !discovery.is_hidden(variant: row(tables, 273))
    as "a taught variant is not hidden"
  assert !discovery.is_hidden(variant: row(tables, 32))
    as "a base recipe is not hidden"

  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let hidden =
    tradeskill_schematic2.all(tables)
    |> list.filter(fn(variant) {
      int.bitwise_and(variant.flags, 2) != 0
      && result.is_ok(tradeskill_schematic2.get(
        tables:,
        id: TradeskillSchematic2Id(variant.tradeskill_schematic2_id_parent),
      ))
    })
  assert list.length(hidden) == 265 as "the client's hidden variants"
  let #(empty, drawn) =
    list.partition(hidden, fn(variant) {
      variant.vector_x -. variant.radius >. variant.vector_y +. variant.radius
    })
  assert list.map(empty, fn(variant) { variant.id }) |> list.sort(int.compare)
    == [3306, 3309, 3322, 3326]
    as "the rows whose zone holds no point, where no centre can lie inside it"
  list.each(hidden, fn(variant) {
    assert discovery.is_hidden(variant:)
    list.each([1, 7, 4_000_000_000], fn(character_id) {
      let centre = discovery.centre(places: places(character_id:), variant:)
      assert discovery.centre(places: places(character_id:), variant:) == centre
    })
  })
  list.each(drawn, fn(variant) {
    list.each([1, 7, 4_000_000_000], fn(character_id) {
      assert_in_zone(
        discovery.centre(places: places(character_id:), variant:),
        variant,
      )
    })
  })
}

/// The heat and direction words of the 0x853 that tells `hint`.
fn words_of(hint: craft_spell.Hint) -> #(Int, Int) {
  let frame =
    craft_spell.passed_frame(
      schematic_id: 32,
      item2_id: 12_927,
      experience: 0,
      hint:,
    )
  let assert Ok(message) = tradeskill_craft_result.decode(frame.body)
  #(message.hot_or_cold, message.direction)
}

pub fn the_hint_names_heat_and_direction_test() -> Nil {
  use <- owned_test.run(60_000)
  let distances = discovery.HintDistances(hot: 1.0, warm: 2.5)
  let at = fn(x, y) { grid_point.new(x:, y:) }
  let told = fn(marker, circles) {
    discovery.hint(marker:, circles:, distances:)
  }
  let origin = grid_point.origin
  list.each(
    [
      #(at(0.0, 1.5), Hint(Hot, South), "half a unit outside the circle"),
      #(at(0.0, -2.0), Hint(Hot, North), "the edge of hot"),
      #(at(-3.0, 0.0), Hint(Warm, East), "two units outside"),
      #(at(3.5, 0.0), Hint(Warm, West), "the edge of warm"),
      #(at(3.75, 0.0), Hint(Cold, West), "past warm"),
      #(at(0.0, 0.0), Hint(Hot, North), "on the centre itself"),
    ],
    fn(case_) {
      let #(marker, expected, why) = case_
      assert told(marker, [#(origin, 1.0)]) == expected as why
    },
  )
  list.each(
    [
      #(at(0.0, 10.0), North, 1),
      #(at(10.0, 10.0), NorthEast, 2),
      #(at(10.0, 0.0), East, 3),
      #(at(10.0, -10.0), SouthEast, 4),
      #(at(0.0, -10.0), South, 5),
      #(at(-10.0, -10.0), SouthWest, 6),
      #(at(-10.0, 0.0), West, 7),
      #(at(-10.0, 10.0), NorthWest, 8),
    ],
    fn(case_) {
      let #(centre, direction, word) = case_
      assert told(origin, [#(centre, 1.0)]) == Hint(Cold, direction)
        as "the direction runs from the marker to the circle"
      assert words_of(Hint(Cold, direction)) == #(0, word)
    },
  )
  assert words_of(Hint(Warm, North)) == #(1, 1)
  assert words_of(Hint(Hot, North)) == #(2, 1)
  assert words_of(NoHint) == #(3, 0)
  assert told(origin, [#(at(10.0, 0.0), 1.0), #(at(0.0, 5.0), 4.0)])
    == Hint(Hot, North)
    as "the circle whose edge is nearest is told, not the one whose centre is"
  assert told(origin, []) == NoHint as "nothing is left to discover"

  let place = qcheck.bounded_int(from: -30, to: 30)
  use #(marker_x, marker_y, x, y, radius) <- qcheck.given(qcheck.tuple5(
    place,
    place,
    place,
    place,
    qcheck.bounded_int(from: 0, to: 5),
  ))
  let #(heat, direction) =
    words_of(
      told(at(int.to_float(marker_x), int.to_float(marker_y)), [
        #(at(int.to_float(x), int.to_float(y)), int.to_float(radius)),
      ]),
    )
  assert heat >= 0 && heat <= 2 && direction >= 1 && direction <= 8
    as "a circle left to discover is always told with a heat and a direction"
}

pub fn a_taught_variant_the_player_does_not_know_is_not_found_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let drawn = grid_point.new(x: 1.3540112972259521, y: 1.7244021892547607)
  let stored = grid_point.new(x: 5.0, y: 5.0)
  let moved =
    discovery.Places(character_id: 1, stored: dict.from_list([#(201, stored)]))
  list.each(
    [
      #(
        272,
        grid_point.new(x: 2.5, y: -1.0),
        [],
        places(character_id: 1),
        272,
        False,
        "a taught variant the character does not know, at its centre",
      ),
      #(
        32,
        drawn,
        [],
        places(character_id: 1),
        201,
        True,
        "a hidden variant the character does not know, at its centre",
      ),
      #(
        32,
        grid_point.origin,
        [],
        places(character_id: 1),
        32,
        False,
        "outside every circle",
      ),
      #(
        32,
        drawn,
        [201],
        places(character_id: 1),
        201,
        False,
        "a hidden variant already known",
      ),
      #(32, stored, [], moved, 201, True, "the stored centre"),
      #(32, drawn, [], moved, 32, False, "not where it was drawn"),
    ],
    fn(case_) {
      let #(base, marker, known, places, expected, found, why) = case_
      let made =
        grid_craft.made(
          tables:,
          base: row(tables, base),
          marker:,
          known: set.from_list(known),
          places:,
        )
      assert #(made.schematic.id, made.found) == #(expected, found) as why
    },
  )
}
