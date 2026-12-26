//// The pure parts of a grid craft: where an additive lands the marker and which recipe a finish
//// makes. Expected values come from these places.
//// - TradeskillAdditive (`tools/table_rows`): additive 39 holds vectorX 1.0, vectorY 0.0 and
////   radius 0.4. A point of the circle of radius 0.4 centred at the marker plus the vector is
////   where the marker may lie; which point, and that every part of the circle is as likely as
////   any other of its size, is a marked guess, as no client code draws it.
//// - `0x1405a0050`: the recipe the client shows is the first variant the player knows whose
////   centre (the row's vectorX and vectorY) is within its radius of the marker, a distance equal
////   to the radius being a hit, and the base recipe otherwise.
//// - `0x1405be260`: the client's list of a recipe's variants is in the order of the records of
////   TradeskillSchematic2's file, which is not id order. The file holds variant 1280 of recipe
////   1277 as record 1964 and variant 1278 as record 1992. Their circles, (-5.5, 3.5) and
////   (-5.0, 2.5) with radius 1.0, overlap.

import genesis_prime/character/tradeskill/craft
import genesis_prime/character/tradeskill/discovery
import genesis_prime/character/tradeskill/grid_craft
import genesis_prime/data/table/id.{
  TradeskillAdditiveId, TradeskillId, TradeskillSchematic2Id,
}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/tradeskill
import genesis_prime/data/table/tradeskill_additive
import genesis_prime/data/table/tradeskill_schematic2
import genesis_prime/data/world/grid_point
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/set
import qcheck
import support/character_tables
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer}
import tools/owned_test
import unitest

/// The room a 32-bit point has from the sum that makes it.
const tolerance = 1.0e-5

fn entropy(radius_word radius: Int, angle_word angle: Int) -> BitArray {
  <<radius:size(32), angle:size(32)>>
}

pub fn an_additive_moves_the_marker_by_its_vector_and_a_point_inside_its_radius_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let additives = tradeskill_additive.all(tables)
  let assert [_, ..] = additives as "the fixture holds additives"
  let word = qcheck.bounded_int(from: 0, to: 4_294_967_295)
  let place = qcheck.bounded_int(from: -1000, to: 1000)
  use #(x, y, row, radius_word, angle_word) <- qcheck.given(qcheck.tuple5(
    place,
    place,
    qcheck.bounded_int(from: 0, to: list.length(additives) - 1),
    word,
    word,
  ))
  let assert [additive, ..] = list.drop(additives, row) as "the row exists"
  let marker =
    grid_point.new(x: int.to_float(x) /. 100.0, y: int.to_float(y) /. 100.0)
  let landed =
    grid_craft.landed(
      marker:,
      additive:,
      entropy: entropy(radius_word:, angle_word:),
    )
  let centre =
    grid_point.new(
      x: grid_point.x(marker) +. additive.vector_x,
      y: grid_point.y(marker) +. additive.vector_y,
    )
  assert grid_point.distance(from: centre, to: landed)
    <=. additive.radius +. tolerance
    as {
      "the marker lies within the radius of the marker plus the vector, additive "
      <> int.to_string(additive.id)
    }
}

pub fn fixed_draws_land_an_additive_at_known_points_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let assert Ok(east) =
    tradeskill_additive.get(tables:, id: TradeskillAdditiveId(39))
    as "the fixture holds additive 39"
  // The first word scales the radius (its square root, so the circle's area is even), the second
  // the angle. A quarter of the first word is half the radius.
  let rows = [
    #("no draw lands on the vector's end", #(0.0, 0.0), 0, 0, #(1.0, 0.0)),
    #(
      "a quarter of the radius draw is half the radius east",
      #(0.0, 0.0),
      0x4000_0000,
      0,
      #(1.2, 0.0),
    ),
    #(
      "a quarter turn is north",
      #(0.0, 0.0),
      0x4000_0000,
      0x4000_0000,
      #(1.0, 0.2),
    ),
    #("a half turn is west", #(0.0, 0.0), 0x4000_0000, 0x8000_0000, #(0.8, 0.0)),
    #(
      "from a marker that is not at the origin",
      #(2.0, -3.0),
      0,
      0,
      #(3.0, -3.0),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, from, radius_word, angle_word, expected) = row
    let landed =
      grid_craft.landed(
        marker: grid_point.new(x: from.0, y: from.1),
        additive: east,
        entropy: entropy(radius_word:, angle_word:),
      )
    assert float.loosely_equals(
      grid_point.x(landed),
      expected.0,
      tolerating: tolerance,
    )
      as { name <> ": the X axis" }
    assert float.loosely_equals(
      grid_point.y(landed),
      expected.1,
      tolerating: tolerance,
    )
      as { name <> ": the Y axis" }
  })
}

pub fn every_taught_variant_is_made_at_its_centre_by_a_player_who_knows_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  // A variant is taught when it is not one the player discovers: flags bit 1 marks a discovered
  // one, whose vectorX and vectorY are no centre.
  let taught =
    list.filter_map(tradeskill_schematic2.all(tables), fn(variant) {
      let discovered = int.bitwise_and(variant.flags, 2) != 0
      let parent =
        tradeskill_schematic2.get(
          tables:,
          id: tradeskill_schematic2.tradeskill_schematic2_id_parent(variant),
        )
      case parent {
        Ok(base) if !discovered -> {
          let assert Ok(skill) =
            tradeskill.get(tables:, id: TradeskillId(base.trade_skill_id))
            as "every recipe's tradeskill has a row"
          case int.bitwise_and(skill.flags, 8) != 0 {
            True -> Ok(#(base, variant))
            False -> Error(Nil)
          }
        }
        _ -> Error(Nil)
      }
    })
  assert list.length(taught) == 218
    as "the client's tables hold 218 taught variants of grid recipes"
  let missed =
    list.filter(taught, fn(pair) {
      let #(base, variant) = pair
      let made =
        grid_craft.made(
          tables:,
          base:,
          marker: grid_point.new(x: variant.vector_x, y: variant.vector_y),
          known: set.from_list([variant.id]),
          places: discovery.Places(character_id: 1, stored: dict.new()),
        )
      made.schematic.id != variant.id
    })
  assert list.map(missed, fn(pair) { { pair.1 }.id }) == []
    as "a marker at a variant's centre makes that variant"
}

/// The tables with the recipe `schematic_id` taken out and added again, so that its record is
/// the last of the file.
fn put_last(
  tables tables: store.Tables,
  schematic_id schematic_id: Int,
) -> store.Tables {
  let entry = tradeskill_schematic2.entry()
  let schema = tradeskill_schematic2.schema
  let assert [_] as row =
    list.filter(fixture_tables.committed_rows(schema), fn(row) {
      let assert [Integer(id), ..] = row as "a row holds its id first"
      id == schematic_id
    })
    as "the fixture holds the recipe"
  let assert Ok(edited) =
    store.edit(
      tables:,
      with: [
        store.remove_rows(entry, ids: [schematic_id]),
        store.put_rows(entry, planted_table.file(schema:, rows: row).1),
      ],
      requirements: [],
      derivations: [],
    )
    as "the recipe moves to the end of the file"
  edited
}

pub fn where_two_circles_overlap_the_variant_first_in_the_tables_file_is_made_test() -> Nil {
  use <- owned_test.run(60_000)
  // The committed rows are in id order, so the unedited tables hold 1278 first.
  let by_id = character_tables.shared()
  let as_the_client_holds_them = put_last(tables: by_id, schematic_id: 1278)
  let rows = [
    #("1278 first in the file", by_id, 1278),
    #("1280 first in the file", as_the_client_holds_them, 1280),
  ]
  list.each(rows, fn(row) {
    let #(name, tables, expected) = row
    let assert Ok(base) =
      tradeskill_schematic2.get(tables:, id: TradeskillSchematic2Id(1277))
      as "the fixture holds recipe 1277"
    let made =
      grid_craft.made(
        tables:,
        base:,
        marker: grid_point.new(x: -5.25, y: 3.0),
        known: set.from_list([1278, 1280]),
        places: discovery.Places(character_id: 1, stored: dict.new()),
      )
    assert made.schematic.id == expected as name
  })
}

pub fn the_clients_file_holds_variant_1280_before_variant_1278_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("client_rows")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let place = store.place(entry: tradeskill_schematic2.entry(), tables:, id: _)
  assert #(place(1280), place(1278)) == #(Ok(1964), Ok(1992))
    as "the two variants' records in the client's file"
}

pub fn the_count_limit_is_ten_when_every_variant_is_known_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  // `0x1405e47c0`: GameFormula 1091's dataint0 (10) for a tradeskill with flags bit 3 when the
  // character knows every variant or the recipe has none, else 1. Tradeskills 2, 16 and 17 have
  // the flag; 12 does not. The fixture's variants of 272 are 273 and 274, of 32 201 and 204.
  list.each(
    [
      #(272, [273, 274], 10, "every variant known"),
      #(272, [273], 1, "one variant unknown"),
      #(272, [], 1, "no variant known"),
      #(32, [201, 204], 10, "Cooking, every hidden variant known"),
      #(32, [201], 1, "Cooking, one hidden variant unknown"),
      #(1243, [], 10, "a recipe with no variant"),
      #(1462, [], 1, "a tradeskill without the flag"),
    ],
    fn(case_) {
      let #(id, known, most, why) = case_
      let assert Ok(schematic) =
        tradeskill_schematic2.get(tables:, id: TradeskillSchematic2Id(id))
      let known = set.from_list(known)
      assert craft.most_at_once(tables:, schematic:, knows: set.contains(
          known,
          _,
        ))
        == most
        as why
    },
  )
}
