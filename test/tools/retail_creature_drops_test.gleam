//// The rule that gives a spawned creature a page of the retail record's drops and a list
//// of it (`tools/retail_creature_drops`). Expected values come from these places.
//// - A Jabbithole zone is a MapZone id; the client's MapZoneWorldJoin gives a zone its worlds
////   and its MapZone a WorldZone (0: none) that is a spawn's area or one of its parents
////   (WorldZone.parentZoneId). The planted places below stand for those rows: MapZone 19 for
////   MapZone 21 (Kel Voreth), whose worldZoneId is 0 and which alone joins World 1336.
//// - Creature2Difficulty: ids 1 to 24 are four blocks of six; rankValue -3 to 2 inside a
////   block is Fodder, Minion, Grunt, Challenger, Superior, Prime and groupValue 0, 5, 20, 40
////   is Solo, Group, a 20-man raid and a 40-man raid (the rows and their title texts). The
////   test reads the rows of the committed fixture.
//// - Jim's decisions: a creature with two matching pages, or one matching page
////   with a Drops tab and another without, is left out (2026-12-02); a rank difference
////   with no better-fitting same-name creature still takes the page, counted as a guess,
////   and a group difference does not (2026-12-03).
//// - The fighting unit types are 0 (NonPlayer) and 13 (Turret) (`creature_unit_type`).

import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import support/retail_drops_support as support
import tools/jabbithole_drops.{type Page, Listing, Page, Row}
import tools/owned_test
import tools/retail_creature_drops.{
  type Class, type Inputs, type Outcome, Creature, Gets, LeftOut, PageAgrees,
  RankGuess, Spawned,
}

fn inputs(
  creatures creatures: List(retail_creature_drops.Creature),
  pages pages: List(Page),
) -> Inputs {
  retail_creature_drops.Inputs(
    pages:,
    creatures:,
    difficulties: support.difficulties(),
    geography: support.geography(),
    item2_ids: support.item2_ids(),
  )
}

fn listing() -> jabbithole_drops.Listing {
  Listing(version: Some("Drop 5"), kills: 10, rows: [Row(5001, 4), Row(5002, 2)])
}

/// A page of zone 15 with a Drops tab; `url` tells pages apart.
fn page(
  name name: String,
  url url: String,
  rank rank: option.Option(String),
  eliteness eliteness: option.Option(String),
) -> Page {
  Page(
    zone: 15,
    name:,
    url:,
    captured: "20170902095552",
    rank:,
    eliteness:,
    listings: [listing()],
  )
}

fn plain_page(name name: String) -> Page {
  page(
    name:,
    url: "page/" <> name,
    rank: Some("Fodder"),
    eliteness: Some("Solo"),
  )
}

fn creature(id id: Int, name name: String) -> retail_creature_drops.Creature {
  Creature(id:, name:, difficulty_id: 1)
}

fn outcome_of(
  outcomes outcomes: List(Outcome),
  creature_id creature_id: Int,
) -> Result(Outcome, Nil) {
  list.find(outcomes, fn(outcome) { outcome.creature_id == creature_id })
}

fn class_of(
  outcomes outcomes: List(Outcome),
  creature_id creature_id: Int,
) -> Class {
  let assert Ok(LeftOut(class:, ..)) = outcome_of(outcomes:, creature_id:)
    as "the creature is left out"
  class
}

fn gets(
  outcomes outcomes: List(Outcome),
  creature_id creature_id: Int,
) -> Bool {
  case outcome_of(outcomes:, creature_id:) {
    Ok(Gets(..)) -> True
    _ -> False
  }
}

pub fn a_page_matches_a_creature_by_name_and_the_zone_chain_only_test() -> Nil {
  use <- owned_test.run(5000)
  let zed = plain_page(name: "Zed")
  // name and a spawn in the chain
  assert gets(
    outcomes: retail_creature_drops.plan(
      inputs: inputs(creatures: [creature(id: 1, name: "Zed")], pages: [zed]),
      spawned: [support.spawn(creature_id: 1, area: 100)],
    ),
    creature_id: 1,
  )
    as "the name and a spawn whose area chain holds the page's WorldZone match"
  // plural marks and a title suffix of the client's text are not part of the name
  list.each(["Zed{p:s}", "Zed <Boss>", "Zed "], fn(text) {
    assert gets(
      outcomes: retail_creature_drops.plan(
        inputs: inputs(creatures: [creature(id: 1, name: text)], pages: [zed]),
        spawned: [support.spawn(creature_id: 1, area: 100)],
      ),
      creature_id: 1,
    )
      as { "the text " <> text <> " is the name Zed" }
  })
  // one same-name page, right world, wrong area
  assert class_of(
      outcomes: retail_creature_drops.plan(
        inputs: inputs(creatures: [creature(id: 1, name: "Zed")], pages: [zed]),
        spawned: [support.spawn(creature_id: 1, area: 200)],
      ),
      creature_id: 1,
    )
    == retail_creature_drops.NoPageInTheZones
    as "a page of the right world whose zone does not hold the spawn's area matches nothing"
  // a MapZone with no WorldZone, in a world other MapZones join
  assert class_of(
      outcomes: retail_creature_drops.plan(
        inputs: inputs(creatures: [creature(id: 1, name: "Zed")], pages: [
          Page(..zed, zone: 18),
        ]),
        spawned: [support.spawn(creature_id: 1, area: 100)],
      ),
      creature_id: 1,
    )
    == retail_creature_drops.NoPageInTheZones
    as "a MapZone with WorldZone 0 matches nothing in a world other MapZones join"
  // a page of another world
  assert class_of(
      outcomes: retail_creature_drops.plan(
        inputs: inputs(creatures: [creature(id: 1, name: "Zed")], pages: [
          Page(..zed, zone: 17),
        ]),
        spawned: [support.spawn(creature_id: 1, area: 300)],
      ),
      creature_id: 1,
    )
    == retail_creature_drops.NoPageInTheZones
    as "a page whose zone is in world 2 does not match a spawn of world 1 in its WorldZone"
  // unit types: a Turret counts, a type 5 spawn does not
  let turret =
    Spawned(..support.spawn(creature_id: 1, area: 100), entity_type: 13)
  assert gets(
    outcomes: retail_creature_drops.plan(
      inputs: inputs(creatures: [creature(id: 1, name: "Zed")], pages: [zed]),
      spawned: [turret],
    ),
    creature_id: 1,
  )
    as "a Turret spawn is a fighting spawn"
  let other =
    Spawned(..support.spawn(creature_id: 1, area: 100), entity_type: 5)
  assert retail_creature_drops.plan(
      inputs: inputs(creatures: [creature(id: 1, name: "Zed")], pages: [zed]),
      spawned: [other],
    )
    == []
    as "a creature with only a type 5 spawn is not in the population"
}

pub fn a_mapzone_with_no_worldzone_holds_the_spawns_of_a_world_no_other_mapzone_joins_test() -> Nil {
  use <- owned_test.run(5000)
  // each row: the page's MapZone, the spawn's world and area, whether the page is taken
  list.each(
    [
      #(19, 3, 100, True, "the one MapZone of world 3 holds a spawn there"),
      #(19, 3, 0, True, "the spawn's area is not read"),
      #(19, 1, 100, False, "MapZones 15, 16 and 18 join world 1 too"),
      #(19, 2, 300, False, "MapZone 19 does not join world 2"),
      #(
        17,
        2,
        300,
        True,
        "a MapZone with a WorldZone holds the areas inside it",
      ),
      #(17, 2, 100, False, "and no other area, though it alone joins world 2"),
    ],
    fn(row) {
      let #(zone, world_id, area, taken, reason) = row
      assert gets(
          outcomes: retail_creature_drops.plan(
            inputs: inputs(creatures: [creature(id: 1, name: "Zed")], pages: [
              Page(..plain_page(name: "Zed"), zone:),
            ]),
            spawned: [
              Spawned(..support.spawn(creature_id: 1, area:), world_id:),
            ],
          ),
          creature_id: 1,
        )
        == taken
        as reason
    },
  )
}

pub fn a_creature_with_two_matching_pages_or_one_with_and_one_without_drops_is_left_out_test() -> Nil {
  use <- owned_test.run(5000)
  let first = plain_page(name: "Twin")
  let second = Page(..first, url: "page/twin-second")
  let creatures = [creature(id: 1, name: "Twin")]
  // 4a: two matching pages with Drops, the lists differ
  let different = Page(..second, listings: [Listing(..listing(), kills: 20)])
  assert class_of(
      outcomes: retail_creature_drops.plan(
        inputs: inputs(creatures:, pages: [first, different]),
        spawned: [support.spawn(creature_id: 1, area: 100)],
      ),
      creature_id: 1,
    )
    == retail_creature_drops.SeveralPagesWithDrops(urls: [
      "page/Twin",
      "page/twin-second",
    ])
    as "4a: two matching pages with Drops leave the creature out, naming both"
  // 4a: identical lists are still left out
  assert class_of(
      outcomes: retail_creature_drops.plan(
        inputs: inputs(creatures:, pages: [first, second]),
        spawned: [support.spawn(creature_id: 1, area: 100)],
      ),
      creature_id: 1,
    )
    == retail_creature_drops.SeveralPagesWithDrops(urls: [
      "page/Twin",
      "page/twin-second",
    ])
    as "4a: identical lists do not make the pages one"
  // 4b: one with Drops, one with none
  let without = Page(..second, listings: [])
  assert class_of(
      outcomes: retail_creature_drops.plan(
        inputs: inputs(creatures:, pages: [first, without]),
        spawned: [support.spawn(creature_id: 1, area: 100)],
      ),
      creature_id: 1,
    )
    == retail_creature_drops.DropsAndNoDrops(urls: [
      "page/Twin",
      "page/twin-second",
    ])
    as "4b: a page with Drops and a page without leave the creature out"
}

/// Each Creature2Difficulty id the cases use with the rank and group the client's rows
/// and titles give it.
fn labelled_ids() -> List(#(Int, String, String)) {
  [
    #(1, "Fodder", "Solo"),
    #(6, "Prime", "Solo"),
    #(7, "Fodder", "Group"),
    #(12, "Prime", "Group"),
    #(13, "Fodder", "Small raid"),
    #(18, "Prime", "Small raid"),
    #(19, "Fodder", "Large raid"),
    #(24, "Prime", "Large raid"),
  ]
}

fn on_difficulty(
  creature creature: retail_creature_drops.Creature,
  difficulty difficulty: Int,
) -> retail_creature_drops.Creature {
  Creature(..creature, difficulty_id: difficulty)
}

pub fn the_page_goes_to_the_creature_whose_rank_and_group_fit_test() -> Nil {
  use <- owned_test.run(5000)
  // The mapping is read from the rows: each id takes the page that carries its labels,
  // and a rank or a group that differs is not an agreement.
  list.each(labelled_ids(), fn(entry) {
    let #(difficulty, rank, group) = entry
    let lone = [on_difficulty(creature(id: 1, name: "Lone"), difficulty)]
    let outcomes_for = fn(rank, group) {
      retail_creature_drops.plan(
        inputs: inputs(creatures: lone, pages: [
          page(
            name: "Lone",
            url: "page/lone",
            rank: Some(rank),
            eliteness: Some(group),
          ),
        ]),
        spawned: [support.spawn(creature_id: 1, area: 100)],
      )
    }
    let assert Ok(Gets(kind: agrees, ..)) =
      outcome_of(outcomes: outcomes_for(rank, group), creature_id: 1)
      as "the page with its own labels is taken"
    assert agrees == PageAgrees
      as { "difficulty " <> "row agrees with " <> rank <> " " <> group }
    let assert Ok(Gets(kind: guess, ..)) =
      outcome_of(outcomes: outcomes_for("Minion", group), creature_id: 1)
    assert guess == RankGuess
      as "a rank that differs, alone with no sibling, is taken as a counted guess"
    assert class_of(outcomes: outcomes_for(rank, "Wrong"), creature_id: 1)
      == retail_creature_drops.GroupDiffers
      as "7b: a group that differs, with no sibling that fits, leaves the creature out"
  })
  // 7a: a same-name creature that fits takes the page, the others are left out
  let siblings = [
    on_difficulty(creature(id: 1, name: "Rho"), 6),
    on_difficulty(creature(id: 2, name: "Rho"), 5),
    on_difficulty(creature(id: 3, name: "Rho"), 12),
  ]
  let rho =
    page(
      name: "Rho",
      url: "page/rho",
      rank: Some("Prime"),
      eliteness: Some("Solo"),
    )
  let outcomes =
    retail_creature_drops.plan(
      inputs: inputs(creatures: siblings, pages: [rho]),
      spawned: [
        support.spawn(creature_id: 1, area: 100),
        support.spawn(creature_id: 2, area: 100),
        support.spawn(creature_id: 3, area: 100),
      ],
    )
  assert gets(outcomes:, creature_id: 1)
    as "the sibling that fits takes the page"
  assert class_of(outcomes:, creature_id: 2)
    == retail_creature_drops.SiblingFits
    as "7a: a Superior creature is left out when a Prime sibling fits"
  assert class_of(outcomes:, creature_id: 3)
    == retail_creature_drops.SiblingFits
    as "7a: a Group creature is left out when a Solo sibling fits"
  // a missing Rank judges by the group alone, a missing Eliteness by the rank alone, both
  // missing: every sibling takes the page
  let three = [
    on_difficulty(creature(id: 1, name: "Rho"), 1),
    on_difficulty(creature(id: 2, name: "Rho"), 6),
    on_difficulty(creature(id: 3, name: "Rho"), 12),
  ]
  let all_spawns = [
    support.spawn(creature_id: 1, area: 100),
    support.spawn(creature_id: 2, area: 100),
    support.spawn(creature_id: 3, area: 100),
  ]
  let takers = fn(rank, eliteness) {
    retail_creature_drops.plan(
      inputs: inputs(creatures: three, pages: [
        Page(..rho, rank:, eliteness:),
      ]),
      spawned: all_spawns,
    )
    |> list.filter(fn(outcome) {
      case outcome {
        Gets(kind: PageAgrees, ..) -> True
        _ -> False
      }
    })
    |> list.map(fn(outcome) { outcome.creature_id })
  }
  assert takers(None, Some("Solo")) == [1, 2]
    as "no Rank: both Solo creatures agree, the Group one does not"
  assert takers(Some("Prime"), None) == [2, 3]
    as "no Eliteness: both Prime creatures agree"
  assert takers(None, None) == [1, 2, 3] as "neither: all siblings take it"
  // a sibling whose own spawn lies outside the zone still counts as a sibling
  let straddler = [
    on_difficulty(creature(id: 1, name: "Rho"), 5),
    on_difficulty(creature(id: 2, name: "Rho"), 6),
  ]
  let straddling =
    retail_creature_drops.plan(
      inputs: inputs(creatures: straddler, pages: [rho]),
      spawned: [
        support.spawn(creature_id: 1, area: 100),
        support.spawn(creature_id: 2, area: 100),
        support.spawn(creature_id: 2, area: 200),
      ],
    )
  assert class_of(outcomes: straddling, creature_id: 2)
    == retail_creature_drops.SpawnOutsideTheZone
    as "the Prime creature has a spawn outside the zone, so it is left out"
  assert class_of(outcomes: straddling, creature_id: 1)
    == retail_creature_drops.SiblingFits
    as "it still counts as the sibling that fits, so the Superior creature is left out"
}

pub fn a_list_is_the_first_usable_version_with_the_rows_that_pass_and_its_total_is_their_sum_test() -> Nil {
  use <- owned_test.run(5000)
  let listing = fn(version, kills, rows: List(#(Int, Int))) {
    Listing(
      version:,
      kills:,
      rows: list.map(rows, fn(row) { Row(row.0, row.1) }),
    )
  }
  let page_of = fn(listings) { Page(..plain_page(name: "Pick"), listings:) }
  let chosen = fn(listings) {
    retail_creature_drops.choose_list(
      page: page_of(listings),
      item2_ids: support.item2_ids(),
    )
  }
  // the order of the versions
  let assert Ok(five) =
    chosen([
      listing(None, 50, [#(5001, 5)]),
      listing(Some("launch"), 40, [#(5001, 4)]),
      listing(Some("Drop 4"), 30, [#(5001, 3)]),
      listing(Some("Drop 5"), 20, [#(5001, 2)]),
    ])
  assert five.version == Some("Drop 5") && five.kills == 20
    as "Drop 5 comes before every older version, whatever the order on the page"
  let assert Ok(four) =
    chosen([
      listing(None, 50, [#(5001, 5)]),
      listing(Some("launch"), 40, [#(5001, 4)]),
      listing(Some("Drop 4"), 30, [#(5001, 3)]),
    ])
  assert four.version == Some("Drop 4") as "Drop 4 comes before launch"
  let assert Ok(launch) =
    chosen([
      listing(None, 50, [#(5001, 5)]),
      listing(Some("launch"), 40, [#(5001, 4)]),
    ])
  assert launch.version == Some("launch")
    as "launch comes before a table with no label"
  let assert Ok(unlabelled) = chosen([listing(None, 50, [#(5001, 5)])])
  assert unlabelled.version == None
    as "a table with no label is the last candidate"
  // all times alone is not a candidate
  assert chosen([listing(Some("all times"), 50, [#(5001, 5)])]) == Error(Nil)
    as "a table labelled all times alone gives no list"
  // an item with no Item2 row is removed and listed
  let assert Ok(partial) =
    chosen([
      listing(Some("Drop 5"), 20, [#(5001, 2), #(999_999, 3), #(5002, 1)]),
    ])
  assert partial.rows == [Row(5001, 2), Row(5002, 1)]
    as "the item with no Item2 row is not in the list"
  assert partial.removed == [999_999] as "and it is listed as removed"
  // drops below the kills: the kills stay as observed, the total is the sum of the drops
  assert partial.kills == 20 && partial.total_weight == 3
    as "the list keeps its kills as observed and its total is the sum of the kept drops (2 + 1)"
  // a list emptied by the removal is no list, whatever an older version holds
  assert chosen([
      listing(Some("Drop 5"), 20, [#(999_999, 3)]),
      listing(Some("Drop 4"), 30, [#(5001, 3)]),
    ])
    == Error(Nil)
    as "the first version present is the list; emptied by the removal it is no list and an older one is not taken in its place"
  // and through the rule it is class 5
  let creatures = [creature(id: 1, name: "Pick")]
  let outcomes =
    retail_creature_drops.plan(
      inputs: inputs(creatures:, pages: [
        page_of([listing(Some("Drop 5"), 20, [#(999_999, 3)])]),
      ]),
      spawned: [support.spawn(creature_id: 1, area: 100)],
    )
  assert class_of(outcomes:, creature_id: 1)
    == retail_creature_drops.NoUsableList
    as "5: a list with no usable row leaves the creature out"
}

pub fn each_class_of_creature_with_no_list_is_counted_apart_test() -> Nil {
  use <- owned_test.run(5000)
  // One creature of each class, each with a name of its own; ids 1 to 11.
  let creatures = [
    creature(id: 1, name: "Nameless"),
    creature(id: 2, name: "Elsewhere"),
    creature(id: 3, name: "Bare"),
    creature(id: 4, name: "Twice"),
    creature(id: 5, name: "Mixed"),
    creature(id: 6, name: "Hollow"),
    creature(id: 7, name: "Straddle"),
    on_difficulty(creature(id: 8, name: "Pair"), 6),
    on_difficulty(creature(id: 9, name: "Pair"), 5),
    on_difficulty(creature(id: 10, name: "Differs"), 7),
    creature(id: 11, name: "Agrees"),
    on_difficulty(creature(id: 12, name: "Guess"), 5),
  ]
  let pages = [
    // class 2: the page is in zone 16, the creature stands in area 100
    Page(..plain_page(name: "Elsewhere"), zone: 16),
    // class 3: no Drops tab
    Page(..plain_page(name: "Bare"), listings: []),
    // class 4a
    plain_page(name: "Twice"),
    Page(..plain_page(name: "Twice"), url: "page/twice-second"),
    // class 4b
    plain_page(name: "Mixed"),
    Page(..plain_page(name: "Mixed"), url: "page/mixed-second", listings: []),
    // class 5
    Page(..plain_page(name: "Hollow"), listings: [
      Listing(Some("Drop 5"), 10, [Row(999_999, 2)]),
    ]),
    // class 6
    plain_page(name: "Straddle"),
    // class 7a: the Prime creature fits, the Superior one is left out
    page(
      name: "Pair",
      url: "page/pair",
      rank: Some("Prime"),
      eliteness: Some("Solo"),
    ),
    // class 7b: the page says Solo, the creature is a Group one
    plain_page(name: "Differs"),
    // gets a list, the page agrees
    plain_page(name: "Agrees"),
    // gets a list, the rank differs and no sibling fits
    page(
      name: "Guess",
      url: "page/guess",
      rank: Some("Prime"),
      eliteness: Some("Solo"),
    ),
  ]
  let spawned =
    list.map([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12], fn(id) {
      support.spawn(creature_id: id, area: 100)
    })
    |> list.append([support.spawn(creature_id: 7, area: 200)])
  let outcomes =
    retail_creature_drops.plan(inputs: inputs(creatures:, pages:), spawned:)
  let counts = retail_creature_drops.counts(outcomes:)
  assert counts.no_page_of_the_name == 1 as "class 1 is counted alone"
  assert counts.no_page_in_the_zones == 1 as "class 2"
  assert counts.no_drops_tab == 1 as "class 3 is counted apart from class 1"
  assert counts.several_pages_with_drops == 1 as "class 4a"
  assert counts.drops_and_no_drops == 1 as "class 4b"
  assert counts.no_usable_list == 1 as "class 5"
  assert counts.spawn_outside_the_zone == 1 as "class 6"
  assert counts.sibling_fits == 1 as "class 7a"
  assert counts.group_differs == 1 as "class 7b"
  assert counts.page_agrees == 2
    as "the creatures whose page agrees (the Prime Pair and Agrees)"
  assert counts.rank_guess == 1 as "the creature that takes the page as a guess"
  let names =
    dict.from_list(list.map(creatures, fn(row) { #(row.id, row.name) }))
  let lines = retail_creature_drops.lines(outcomes:, names:)
  assert list.contains(
    lines,
    "creature 1 Nameless (1 spawns): no plain page has the creature's name",
  )
    as "a creature with no page by name is listed with its rule"
  assert list.contains(
    lines,
    "creature 3 Bare (1 spawns): the matching page has no Drops tab",
  )
    as "a creature whose page has no Drops tab is listed apart"
  assert list.contains(
    lines,
    "creature 12 Guess (1 spawns): gets the list of page/guess: 2 items over 10 kills, a guess: the page's rank differs and no creature of the name fits",
  )
    as "the rank guess says so"
  assert list.contains(
    lines,
    "creature 11 Agrees (1 spawns): gets the list of page/Agrees: 2 items over 10 kills, the page agrees",
  )
    as "a creature whose page agrees says so"
  assert list.length(lines) == 12 as "one line for each creature"
}
