//// A faction's level toward another (`genesis_prime/shared/unit/faction_level`), as the client
//// works it out: GetFactionLevelTo `0x140787760` over the lineage `0x140717560`, and
//// Hostile as 0 to 2 (`0x140787830`). Expected levels name the client's
//// Faction2Relationship rows. Faction2: 166 (Dominion) and 167 (Exile) have parent 165,
//// 170 and 171 have parent 164; 438 has parent 169 (whose parent is 164) and 609 has parent 971
//// (whose parent is 914). The level a held reputation makes is `ReputationToLevel` `0x1407a2a00`.

import genesis_prime/shared/unit/faction_level.{Friendly, Hostile, Neutral}
import gleam/dict
import gleam/float
import gleam/list
import support/character_tables
import support/fixture_tables
import support/planted_table.{Integer}
import tools/owned_test

pub fn faction_level_walks_parents_as_the_client_test() -> Nil {
  use <- owned_test.run(10_000)
  let levels = faction_level.of(tables: character_tables.shared())
  let level = fn(from, to) { faction_level.level(levels:, from:, to:) }
  // Rows 771 (167, 171) and 770 (166, 170): level 10.
  assert level(167, 171) == 10
  assert level(166, 170) == 10
  assert !faction_level.hostile(levels:, from: 167, to: 171)
  assert !faction_level.hostile(levels:, from: 166, to: 170)
  // Rows 686 (167, 170) and 685 (166, 171): level 0, which is Hostile.
  assert level(167, 170) == 0
  assert level(166, 171) == 0
  assert faction_level.hostile(levels:, from: 167, to: 170)
  assert faction_level.hostile(levels:, from: 166, to: 171)
  // A relationship is filed under both orders: row 771 is also (171, 167).
  assert level(171, 167) == 10
  // Rows 2943 (1441, 167) level 0 and 2944 (1441, 166) level 10.
  assert level(167, 1441) == 0
  assert level(166, 1441) == 10
  // No row relates 167 or its parent to 174: level 5. A faction toward itself with no
  // row is 10.
  assert level(167, 174) == 5
  assert level(174, 174) == 10
  assert !faction_level.hostile(levels:, from: 167, to: 174)
  // FactionDispositionFromLevel `0x140787830`: 0 to 2 Hostile, 3 to 7 Neutral, 8 to 10
  // Friendly; the boundaries are 2 and 3, 7 and 8.
  assert list.map([0, 2, 3, 7, 8, 10], fn(level) {
      faction_level.disposition_of_level(level:)
    })
    == [
      Hostile,
      Hostile,
      Neutral,
      Neutral,
      Friendly,
      Friendly,
    ]
  // Faction2Relationship 684 gives Dominion (166) and Exile (167) level 0: Hostile each way;
  // a faction toward itself is level 10: Friendly.
  assert faction_level.disposition(levels:, from: 166, to: 167) == Hostile
  assert faction_level.disposition(levels:, from: 167, to: 166) == Hostile
  assert faction_level.disposition(levels:, from: 166, to: 166) == Friendly
  assert faction_level.disposition(levels:, from: 167, to: 167) == Friendly
  // The client's parent chain stops at a faction it has met: 165 given parent 166
  // (whose parent is 165) is a cycle, and the levels still come from the same rows.
  use cyclic <- fixture_tables.changed(table: "Faction2", id: 165, with: [
    #("faction2IdParent", Integer(166)),
  ])
  let walked = faction_level.of(tables: cyclic)
  assert faction_level.level(levels: walked, from: 167, to: 171) == 10
  assert faction_level.level(levels: walked, from: 167, to: 170) == 0
}

pub fn reputation_to_level_follows_the_client_ladder_test() -> Nil {
  use <- owned_test.run(10_000)
  // ReputationToLevel `0x1407a2a00`: 32000 and above is 10, 16000 is 9, 8000 is 8, 4000 is 7 and
  // 2000 is 6 (each from its bound up); above -2000 is 5, above -4000 is 4, above -8000 is 3,
  // above -16000 is 2, above -32000 is 1 and anything else 0 (a bound itself belongs below).
  let rows = [
    #(32_000.0, 10),
    #(31_999.0, 9),
    #(16_000.0, 9),
    #(8000.0, 8),
    #(4000.0, 7),
    #(2000.0, 6),
    #(1999.0, 5),
    #(0.0, 5),
    #(-1999.0, 5),
    #(-2000.0, 4),
    #(-3999.0, 4),
    #(-4000.0, 3),
    #(-8000.0, 2),
    #(-16_000.0, 1),
    #(-32_000.0, 0),
  ]
  list.each(rows, fn(row) {
    let #(reputation, level) = row
    assert faction_level.of_reputation(reputation:) == level
      as {
        "a reputation of " <> float.to_string(reputation) <> " makes the level"
      }
  })
}

pub fn a_held_standing_comes_before_any_relationship_test() -> Nil {
  use <- owned_test.run(10_000)
  let levels = faction_level.of(tables: character_tables.shared())
  let holding = fn(standings: List(#(Int, Float))) {
    let held = dict.from_list(standings)
    fn(faction) { dict.get(held, faction) }
  }
  let level_with = fn(standings, from, to) {
    faction_level.level_with(levels:, held: holding(standings), from:, to:)
  }
  // Faction2Relationship 1207 gives Exile (167) level 10 toward 438; a held standing of -5000
  // over 438 is level 3 and wins.
  assert level_with([], 167, 438) == 10
  assert level_with([#(438, -5000.0)], 167, 438) == 3
    as "a held standing of -5000 over 438 is level 3, not the relationship 1207's 10"
  // 609 has parent 971: a standing of 3000 held over 971 only counts for 609 when 609 has
  // none (level 6), and the relationship 1839 (level 0, 609 and 167) is not read.
  assert level_with([], 167, 609) == 0
  assert level_with([#(971, 3000.0)], 167, 609) == 6
  // 609's own standing wins over its parent's, whichever is higher.
  assert level_with([#(609, -3000.0), #(971, 3000.0)], 167, 609) == 4
  assert level_with([#(609, 3000.0), #(971, -3000.0)], 167, 609) == 6
  // A standing held over a faction that is not the other's lineage changes nothing: not the
  // player's own faction, not a faction the other is a parent of, not a faction of another
  // lineage.
  assert level_with([#(167, 9000.0), #(648, 9000.0), #(165, 9000.0)], 167, 438)
    == 10
  assert level_with([#(609, 9000.0)], 167, 971)
    == faction_level.level(levels:, from: 167, to: 971)
  // With no standing held, the answer is `level`, for each pair.
  list.each([167, 166], fn(from) {
    list.each([438, 609, 648, 971, 165, 999_999, 167], fn(to) {
      assert level_with([], from, to)
        == faction_level.level(levels:, from:, to:)
        as "a player with no standing is read as the relationships read it"
    })
  })
}

pub fn a_held_standing_decides_a_units_hostility_before_the_relationship_test() -> Nil {
  use <- owned_test.run(10_000)
  // Dominion (166) is Hostile to 171 by Faction2Relationship 685 (level 0) and Friendly to
  // 170 by 770 (level 10). A held standing makes the level by the client's ladder
  // (`ReputationToLevel` `0x1407a2a00`): -8000.0 is level 2, -4000.0 level 3, 32000.0 level
  // 10; Hostile is level 0 to 2 (`0x140787830`).
  let levels = faction_level.of(tables: character_tables.shared())
  let rows = [
    #("no standing over 171: its relationship, level 0", [], 171, True),
    #("no standing over 170: its relationship, level 10", [], 170, False),
    #("-8000.0 over 170: level 2 beats level 10", [#(170, -8000.0)], 170, True),
    #("-4000.0 over 171: level 3 beats level 0", [#(171, -4000.0)], 171, False),
    #(
      "32000.0 over 171: level 10 beats level 0",
      [#(171, 32_000.0)],
      171,
      False,
    ),
  ]
  list.each(rows, fn(row) {
    let #(why, standings, to, expected) = row
    let held = dict.from_list(standings)
    assert faction_level.hostile_with(
        levels:,
        held: fn(faction) { dict.get(held, faction) },
        from: 166,
        to:,
      )
      == expected
      as why
  })
}
