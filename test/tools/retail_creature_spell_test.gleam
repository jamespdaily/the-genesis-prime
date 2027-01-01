//// The rule of the retail-record import that gives a spawned creature the auto-attacks
//// and specials of its page (`tools/retail_creature_spell`). Expected values come from
//// these places.
//// - The client's Spell4 `description` marks an auto-attack: `[AUTO-ATTACK]` (the shared
////   attacks: Spell4 44262 "Guard Humanoid Shared Scythe - Auto Attack #1", 44263 "#2",
////   44267 the rifle's one) and `[DEPR_AUTO-ATTACK]` (Spell4 7504 "Granok_M Rifle - Ranged
////   Auto-Attack #1", 22659 "Aurin_M - Claws - Auto-Attack #1", 22660 "#2"). The three
////   deprecated spells have castTime 0.
//// - 100 Spell4 rows hold the tag `DEPR_AUTO-ATTACK`: 87 start with it (86 with castTime 0,
////   Spell4 35579 with a cast time) and 13 start `[DEPRECATED]` or `[DEPRECATE]` first
////   (Spell4 8168, 14898).
//// - The retail pages (Jabbithole) list Quick Shot (7504) for Corporal Bridgewater,
////   Radiant Sharpshot, Mistymurk Guard and Dominion Guard, Slice (22659) and Dice (22660)
////   for Wayward Guardian, Dice for Hungry Thermock Citizen. Mistymurk Guard's page lists
////   the shared scythe attacks 44262 and 44263 and the rifle 44267 as well.
//// - Decision 2026-12-03: a `[DEPR_AUTO-ATTACK]` spell is taken only for a
////   creature with no other auto-attack row; the creatures that have one keep their rows.
////   The untargetable hostile creatures that gain a row start to attack.
//// - Creature2 flags bit 0 means a player cannot target the creature
////   (`combatant.fights`): Creature2 23344 (Hungry Thermock Citizen) and 30280 (Radiant
////   Sharpshot) have it (flags 16385), 18917 (Corporal Bridgewater) does not (147586).
//// - The planted zone: a Jabbithole zone is a MapZone id and MapZoneWorldJoin gives its
////   worlds, which the committed fixture does not hold, so the test puts one row.
//// - A special's cooldown: the client's Spell4 `spellCoolDown` where it is above 0 (the
////   fixture's Spell4 54838 holds 5000, Spell4 55317 holds 0; of the client's 233 special
////   spells 36 hold one, 3500 to 10000 ms, and only Spell4 46149 holds exactly 10000); the
////   server's guess of 10000 ms where it is 0, as the client holds no cadence for it. The
////   load refuses a cooldown below its strike deadline of 1000 ms
////   (`creature_special.refusal_of`), and no real row is under 3500, so that row is an edit.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, Spell4Id}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/map_zone
import genesis_prime/data/table/map_zone_world_join
import genesis_prime/data/table/spell4
import genesis_prime/data/world/combatant
import genesis_prime/root/table_loader/derivation
import genesis_prime/root/table_loader/requirement
import gleam/dict
import gleam/int
import gleam/list
import gleam/set
import gleam/string
import support/client_tables
import support/fixture_tables
import support/planted_table.{type Cell, Integer}
import tools/jabbithole_page.{type Page, Ability, Page}
import tools/owned_test
import tools/retail_creature_spell.{
  type Held, type Outcome, type Spawned, Auto, AutoAttack, Client,
  DeprecatedAutoAttack, Held, HoldsAutoAttackOfAnotherSource, ListsNoAutoAttack,
  Matched, NoNameInTheClient, NoPageByName, NotAnAutoAttack, NotInTheClientTable,
  OtherAutoAttackKept, PagesDisagree, Refused, ServerChoice, Spawned, Special,
  SpecialOfAnotherSourceKept, SpellLeftOut, Unmatched,
}
import unitest

const quick_shot = 7504

const slice = 22_659

const dice = 22_660

const savage_rip = 44_262

const savage_tear = 44_263

const focused_plasma_shot = 44_267

const corporal_bridgewater = 18_917

const hungry_thermock_citizen = 23_344

const radiant_sharpshot = 30_280

const wayward_guardian = 38_641

const mistymurk_guard = 35_608

/// Rootbrute Grimspore and its special Roar (Spell4 55317, `spellCoolDown` 0 in the fixture).
const rootbrute_grimspore = 12_212

const roar = 55_317

/// The zone and world the planted MapZoneWorldJoin row joins.
const zone = 15

const world = 1

/// Runs the body on the fixture's tables with MapZone empty and MapZoneWorldJoin holding the
/// one row, built on the body's heap.
fn on_tables(body body: fn(store.Tables) -> a) -> a {
  on_tables_changed(edits: [], body:)
}

/// `on_tables` with each edit applied to the fixture's rows first: a table, a row id and the
/// cells to replace (`fixture_tables.change_all`). Stops the test when an edit is refused.
fn on_tables_changed(
  edits edits: List(#(String, Int, List(#(String, Cell)))),
  body body: fn(store.Tables) -> a,
) -> a {
  let changed = case
    fixture_tables.change_all(rows: fixture_tables.rows(), edits:)
  {
    Ok(rows) -> rows
    Error(refusal) -> panic as fixture_tables.describe(refusal)
  }
  let rows =
    changed
    |> dict.insert("MapZone", [])
    |> dict.insert("MapZoneWorldJoin", [
      [Integer(1), Integer(zone), Integer(world)],
    ])
  case
    fixture_tables.edited(
      rows:,
      entries: [map_zone.entry(), map_zone_world_join.entry(), spell4.entry()],
      requirements: requirement.all(),
      derivations: derivation.all(),
    )
  {
    Ok(edited) -> body(edited)
    Error(error) ->
      panic as { "the tables did not load: " <> store.describe(error) }
  }
}

fn spell(id id: Int) -> spell4.Spell4 {
  let assert Ok(row) =
    spell4.get(tables: fixture_tables.shared(), id: Spell4Id(id))
    as "the fixture holds the spell"
  row
}

/// A page of the planted zone listing the spells in order, each at tier 1.
fn page(name name: String, url url: String, spells spells: List(Int)) -> Page {
  page_in(zone:, name:, url:, spells:)
}

/// A page of the given zone listing the spells in order, each at tier 1.
fn page_in(
  zone zone: Int,
  name name: String,
  url url: String,
  spells spells: List(Int),
) -> Page {
  Page(
    zone:,
    name:,
    url:,
    abilities: list.map(spells, fn(id) { Ability(spell4_id: id, tier: 1) }),
  )
}

/// The outcome of planning one creature that has its page.
fn outcome_of(
  tables tables: store.Tables,
  creature_id creature_id: Int,
  page page: Page,
  kind_creature_ids kind_creature_ids: List(Int),
) -> Outcome {
  let assert Ok(creature) = creature2.get(tables:, id: Creature2Id(creature_id))
    as "the fixture holds the creature"
  let outcomes =
    retail_creature_spell.plan(
      inputs: retail_creature_spell.Inputs(
        tables:,
        texts: dict.from_list([#(creature.localized_text_id_name, page.name)]),
        pages: [page],
        kind_creature_ids: set.from_list(kind_creature_ids),
      ),
      spawned: [
        Spawned(creature_id:, world_id: world, area_id: 0, spawns: 1),
      ],
    )
  let assert [outcome] = outcomes as "one creature gives one outcome"
  outcome
}

/// Humanoid Shared Unarmed Auto Attack #1 and #2 (Spell4 5649, 5652), listed by the pages
/// that several creatures share.
const unarmed_one = 5649

const unarmed_two = 5652

/// A zone no MapZoneWorldJoin row joins to a world: a creature no spawn places has no world
/// to find its page by.
const unjoined_zone = 9001

/// The outcomes of planning by name over the fixture's tables: each creature is given as
/// its id and the text of its name, the others hold no text. No creature holds a row of
/// another source unless `held` says so.
fn planned_by_name(
  tables tables: store.Tables,
  names names: List(#(Int, String)),
  pages pages: List(Page),
  named named: List(Int),
  spawned spawned: List(Spawned),
  held held: Held,
) -> List(Outcome) {
  let texts =
    list.map(names, fn(entry) {
      let assert Ok(creature) = creature2.get(tables:, id: Creature2Id(entry.0))
        as "the fixture holds the creature"
      #(creature.localized_text_id_name, entry.1)
    })
    |> dict.from_list
  retail_creature_spell.plan_by_name(
    inputs: retail_creature_spell.Inputs(
      tables:,
      texts:,
      pages:,
      kind_creature_ids: set.new(),
    ),
    named: set.from_list(named),
    spawned:,
    held:,
  )
}

fn holds_nothing() -> Held {
  Held(autos: set.new(), specials: set.new())
}

fn matched(outcome: Outcome) -> retail_creature_spell.Outcome {
  let assert Matched(..) = outcome as "the creature's page matched"
  outcome
}

pub fn the_deprecated_auto_attack_spells_of_retail_pages_are_auto_attacks_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([quick_shot, slice, dice], fn(id) {
    assert retail_creature_spell.auto_role(row: spell(id:))
      == DeprecatedAutoAttack
      as {
        "Spell4 "
        <> string.inspect(id)
        <> " starts [DEPR_AUTO-ATTACK] and has castTime 0"
      }
  })
  assert retail_creature_spell.auto_role(row: spell(id: focused_plasma_shot))
    == AutoAttack
    as "a [AUTO-ATTACK] spell with castTime 0 stays an auto-attack"
}

pub fn a_deprecated_auto_attack_with_a_cast_time_is_not_an_auto_attack_test() -> Nil {
  use <- owned_test.run(5000)
  // the same row with castTime 0 is one, so the cast time alone decides
  assert retail_creature_spell.auto_role(row: spell(id: quick_shot))
    == DeprecatedAutoAttack
    as "Spell4 7504 has castTime 0"
  fixture_tables.changed(
    table: "Spell4",
    id: quick_shot,
    with: [#("castTime", Integer(1500))],
    body: fn(edited) {
      let assert Ok(row) = spell4.get(tables: edited, id: Spell4Id(quick_shot))
      assert retail_creature_spell.auto_role(row:) == NotAnAutoAttack
        as "an auto-attack strikes at once, so a cast time makes the spell a special"
    },
  )
}

pub fn only_a_description_that_starts_with_the_deprecated_tag_is_a_deprecated_auto_attack_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tag = "DEPR_AUTO-ATTACK"
  let tagged =
    list.filter(spell4.all(client_tables.shared()), fn(row) {
      string.contains(row.description, tag)
    })
  let starting =
    list.filter(tagged, fn(row) {
      string.starts_with(row.description, "[" <> tag <> "]")
    })
  let prefixed =
    list.filter(tagged, fn(row) {
      string.starts_with(row.description, "[DEPRECATED]")
      || string.starts_with(row.description, "[DEPRECATE]")
    })
  assert prefixed != []
    as "rows start [DEPRECATED] or [DEPRECATE] before the tag"
  assert list.length(starting) + list.length(prefixed) == list.length(tagged)
    as "every tagged row starts with the tag or with a deprecation mark"
  list.each(prefixed, fn(row) {
    assert retail_creature_spell.auto_role(row:) == NotAnAutoAttack
      as { "a row starting a deprecation mark: " <> row.description }
  })
  list.each(starting, fn(row) {
    let expected = case row.cast_time {
      0 -> DeprecatedAutoAttack
      _ -> NotAnAutoAttack
    }
    assert retail_creature_spell.auto_role(row:) == expected
      as { "a row starting the tag: " <> row.description }
  })
}

pub fn a_creature_with_another_auto_attack_keeps_its_rows_and_order_and_leaves_the_deprecated_one_out_test() -> Nil {
  use <- owned_test.run(5000)
  use tables <- on_tables
  // Mistymurk Guard's page lists Quick Shot between the shared attacks
  let outcome =
    outcome_of(
      tables:,
      creature_id: mistymurk_guard,
      page: page(name: "Mistymurk Guard", url: "mistymurk-guard-7", spells: [
        focused_plasma_shot,
        quick_shot,
        savage_tear,
        savage_rip,
      ]),
      kind_creature_ids: [],
    )
    |> matched
  let assert Matched(autos:, left_out:, ..) = outcome
  assert autos
    == [
      Auto(creature_id: mistymurk_guard, spell4_id: savage_rip, order_index: 0),
      Auto(creature_id: mistymurk_guard, spell4_id: savage_tear, order_index: 1),
      Auto(
        creature_id: mistymurk_guard,
        spell4_id: focused_plasma_shot,
        order_index: 2,
      ),
    ]
    as "the numbers #1, #2 then the unnumbered one, as without the deprecated spell"
  assert left_out == [SpellLeftOut(quick_shot, OtherAutoAttackKept)]
    as "the deprecated spell is left out for the creature that has other rows"
}

pub fn a_creature_with_only_a_deprecated_auto_attack_gets_it_as_its_row_from_its_page_test() -> Nil {
  use <- owned_test.run(5000)
  use tables <- on_tables
  let url = "http://www.jabbithole.com/npcs/corporal-bridgewater-16"
  let outcome =
    outcome_of(
      tables:,
      creature_id: corporal_bridgewater,
      page: page(name: "Corporal Bridgewater", url:, spells: [quick_shot]),
      kind_creature_ids: [],
    )
    |> matched
  let assert Matched(autos:, pages:, left_out:, ..) = outcome
  assert autos
    == [
      Auto(
        creature_id: corporal_bridgewater,
        spell4_id: quick_shot,
        order_index: 0,
      ),
    ]
    as "Quick Shot is Corporal Bridgewater's one row"
  assert list.map(pages, fn(page) { page.url }) == [url]
    as "the row's source is the retail page"
  assert left_out == [] as "nothing is left out"
}

pub fn wayward_guardians_deprecated_claws_keep_the_number_order_of_their_descriptions_test() -> Nil {
  use <- owned_test.run(5000)
  use tables <- on_tables
  // the page lists Dice (#2) before Slice (#1)
  let outcome =
    outcome_of(
      tables:,
      creature_id: wayward_guardian,
      page: page(
        name: "Wayward Guardian",
        url: "http://www.jabbithole.com/npcs/wayward-guardian-53",
        spells: [dice, slice],
      ),
      kind_creature_ids: [],
    )
    |> matched
  let assert Matched(autos:, ..) = outcome
  assert autos
    == [
      Auto(creature_id: wayward_guardian, spell4_id: slice, order_index: 0),
      Auto(creature_id: wayward_guardian, spell4_id: dice, order_index: 1),
    ]
    as "Auto-Attack #1 (Slice) is struck first, then #2 (Dice)"
}

pub fn a_creature_that_gains_a_deprecated_row_fights_only_when_the_fight_rule_allows_it_test() -> Nil {
  use <- owned_test.run(5000)
  use tables <- on_tables
  let cases = [
    #(hungry_thermock_citizen, "Hungry Thermock Citizen", dice),
    #(radiant_sharpshot, "Radiant Sharpshot", quick_shot),
  ]
  list.each(cases, fn(entry) {
    let #(creature_id, name, spell4_id) = entry
    let assert Ok(creature) =
      creature2.get(tables:, id: Creature2Id(creature_id))
    assert !combatant.fights(
      kill_named: set.new(),
      has_attack_row: False,
      no_strike: False,
      gives_or_receives_quest: False,
      creature:,
    )
      as { name <> " is untargetable and holds no row, so it does not fight" }
    let outcome =
      outcome_of(
        tables:,
        creature_id:,
        page: page(name:, url: "page/" <> name, spells: [spell4_id]),
        kind_creature_ids: [],
      )
      |> matched
    let assert Matched(autos:, ..) = outcome
    assert autos != [] as { name <> " gets its deprecated spell as a row" }
    assert combatant.fights(
      kill_named: set.new(),
      has_attack_row: autos != [],
      no_strike: False,
      gives_or_receives_quest: False,
      creature:,
    )
      as { name <> " fights once it holds the row" }
    // uiFlags bit 8 draws the body dead (combatant.area_pickable): a row does not wake it
    assert !combatant.fights(
      kill_named: set.new(),
      has_attack_row: True,
      no_strike: False,
      gives_or_receives_quest: False,
      creature: creature2.Creature2(..creature, ui_flags: 256),
    )
      as { name <> " drawn dead still does not fight with a row" }
  })
}

pub fn a_deprecated_auto_attack_the_load_refuses_is_left_out_with_the_loads_sentence_test() -> Nil {
  use <- owned_test.run(5000)
  use tables <- on_tables
  // a creature with a creature_kind row of its own may hold no auto-attack row
  let deprecated =
    outcome_of(
      tables:,
      creature_id: corporal_bridgewater,
      page: page(name: "Corporal Bridgewater", url: "page/c", spells: [
        quick_shot,
      ]),
      kind_creature_ids: [corporal_bridgewater],
    )
    |> matched
  let strict =
    outcome_of(
      tables:,
      creature_id: mistymurk_guard,
      page: page(name: "Mistymurk Guard", url: "page/m", spells: [
        focused_plasma_shot,
      ]),
      kind_creature_ids: [mistymurk_guard],
    )
    |> matched
  let assert Matched(autos: deprecated_autos, left_out: deprecated_left, ..) =
    deprecated
  let assert Matched(autos: strict_autos, left_out: strict_left, ..) = strict
  assert deprecated_autos == [] && strict_autos == []
    as "neither creature gets a row"
  let assert [
    SpellLeftOut(spell4_id: 7504, why: Refused(sentence: deprecated_why)),
  ] = deprecated_left
  let assert [SpellLeftOut(why: Refused(sentence: strict_why), ..)] =
    strict_left
  assert string.contains(
    deprecated_why,
    "has a creature_kind row naming its attack",
  )
    as "the load's own sentence for a creature with a kind row"
  assert string.contains(
    strict_why,
    "has a creature_kind row naming its attack",
  )
    as "the same sentence as for an [AUTO-ATTACK] spell"
}

/// The outcome of planning Rootbrute Grimspore with its page listing Roar, on the tables where
/// Roar's `spellCoolDown` is the given value.
fn rootbrute_grimspore_with_roar_cooldown(spell_cool_down: Int) -> Outcome {
  use tables <- on_tables_changed(edits: [
    #("Spell4", roar, [#("spellCoolDown", Integer(spell_cool_down))]),
  ])
  outcome_of(
    tables:,
    creature_id: rootbrute_grimspore,
    page: page(
      name: "Rootbrute Grimspore",
      url: "page/rootbrute-grimspore",
      spells: [roar],
    ),
    kind_creature_ids: [],
  )
  |> matched
}

pub fn a_special_waits_the_cooldown_its_spell_row_gives_and_10000_only_where_the_row_gives_none_test() -> Nil {
  use <- owned_test.run(5000)
  assert spell(id: roar).spell_cool_down == 0
    as "the fixture's Spell4 55317 gives no cooldown"
  // the edit of each row is its spellCoolDown, stated with the row
  let rows = [
    #(0, 10_000, ServerChoice, "no cooldown in the row: the server's guess"),
    #(5000, 5000, Client, "5000, below 10000 as 35 real spells are: the row's"),
    #(
      10_000,
      10_000,
      Client,
      "exactly 10000, as Spell4 46149 is: the row's, and the mark says so",
    ),
  ]
  list.each(rows, fn(row) {
    let #(spell_cool_down, cooldown_ms, cooldown_source, why) = row
    let assert Matched(specials:, left_out:, ..) =
      rootbrute_grimspore_with_roar_cooldown(spell_cool_down)
    assert specials
      == [
        Special(
          creature_id: rootbrute_grimspore,
          spell4_id: roar,
          order_index: 0,
          cooldown_ms:,
          cooldown_source:,
        ),
      ]
      as { "spellCoolDown " <> int.to_string(spell_cool_down) <> ", " <> why }
    assert left_out == []
      as {
        "spellCoolDown "
        <> int.to_string(spell_cool_down)
        <> " leaves nothing out"
      }
  })
}

pub fn the_import_stores_a_listed_spell_of_the_pair_table_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- on_tables
  // 52010 and 51960 are cast through 51960 (`parent_spell`), 47284 has no pair; Spell4
  // 51960 alone gives a cooldown, 5000.
  let rows = [
    #(52_010, 10_000, ServerChoice),
    #(51_960, 5000, Client),
    #(47_284, 10_000, ServerChoice),
  ]
  list.each(rows, fn(row) {
    let #(spell4_id, cooldown_ms, cooldown_source) = row
    let assert Matched(specials:, left_out:, ..) =
      outcome_of(
        tables:,
        creature_id: rootbrute_grimspore,
        page: page(
          name: "Rootbrute Grimspore",
          url: "page/rootbrute-grimspore",
          spells: [spell4_id],
        ),
        kind_creature_ids: [],
      )
      |> matched
    assert left_out == [] as int.to_string(spell4_id)
    assert specials
      == [
        Special(
          creature_id: rootbrute_grimspore,
          spell4_id:,
          order_index: 0,
          cooldown_ms:,
          cooldown_source:,
        ),
      ]
  })
}

pub fn a_refusal_through_a_parent_is_counted_under_the_rule_alone_test() -> Nil {
  use <- owned_test.run(5000)
  let direct =
    "the special Spell4 51960 of Creature2 73464 is refused: row 7 fails"
  let rows = [
    direct,
    "the stored Spell4 65459 is cast through its parent: " <> direct,
  ]
  list.each(rows, fn(sentence) {
    assert retail_creature_spell.rule_of(refusal: Refused(sentence:))
      == "row N fails"
  })
}

pub fn a_special_whose_row_cooldown_is_under_the_load_floor_is_left_out_with_the_loads_sentence_test() -> Nil {
  use <- owned_test.run(5000)
  // no real row is under 1000 ms (the least of 233 spells is 3500), so the row is an edit
  let assert Matched(specials:, left_out:, ..) =
    rootbrute_grimspore_with_roar_cooldown(500)
  assert specials == [] as "the special is not written"
  let assert [SpellLeftOut(spell4_id: 55_317, why: Refused(sentence:))] =
    left_out
  assert sentence
    == "the cooldown of 500 ms of the special Spell4 55317 is below the strike deadline of 1000 ms, so two of the creature's strike rounds would be open at once"
    as "the sentence is the load's own, with the row's cooldown"
}

pub fn every_spell_row_gives_its_cooldown_and_the_mark_of_the_rule_that_gave_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let rows = spell4.all(client_tables.shared())
  assert list.any(rows, fn(row) { row.spell_cool_down > 0 })
    && list.any(rows, fn(row) { row.spell_cool_down == 0 })
    as "the table holds rows of both kinds"
  list.each(rows, fn(row) {
    let expected = case row.spell_cool_down > 0 {
      True -> #(row.spell_cool_down, Client)
      False -> #(10_000, ServerChoice)
    }
    assert retail_creature_spell.cooldown_of(row:) == expected
      as {
        "Spell4 "
        <> int.to_string(row.id)
        <> " has spellCoolDown "
        <> int.to_string(row.spell_cool_down)
      }
  })
}

pub fn a_creature_with_no_stored_spawn_takes_the_autos_of_its_one_page_by_name_in_the_order_of_their_descriptions_test() -> Nil {
  use <- owned_test.run(5000)
  use tables <- on_tables
  // the page lists Auto Attack #2 (44263) before #1 (44262), in a zone no world joins
  let url = "http://www.jabbithole.com/npcs/mistymurk-guard-7"
  let outcomes =
    planned_by_name(
      tables:,
      names: [#(mistymurk_guard, "Mistymurk Guard")],
      pages: [
        page_in(zone: unjoined_zone, name: "Mistymurk Guard", url:, spells: [
          savage_tear,
          savage_rip,
        ]),
      ],
      named: [mistymurk_guard],
      spawned: [],
      held: holds_nothing(),
    )
  let assert [
    Matched(creature_id:, spawns:, name:, pages:, autos:, specials:, left_out:),
  ] = outcomes
  assert creature_id == mistymurk_guard
    && spawns == 0
    && name == "Mistymurk Guard"
    as "the creature has no spawn and its page's name"
  assert list.map(pages, fn(page) { page.url }) == [url]
    as "the row's source is the one page, whatever its zone"
  assert autos
    == [
      Auto(creature_id: mistymurk_guard, spell4_id: savage_rip, order_index: 0),
      Auto(creature_id: mistymurk_guard, spell4_id: savage_tear, order_index: 1),
    ]
    as "the numbers #1 then #2, as for a creature with a spawn"
  assert specials == [] && left_out == [] as "the page lists nothing else"
}

pub fn the_pages_of_one_name_in_several_zones_that_list_the_same_spells_in_another_order_are_one_set_and_every_zone_counts_test() -> Nil {
  use <- owned_test.run(5000)
  use tables <- on_tables
  let name = "Groundswell Sapper"
  let sixteen =
    page_in(zone: 16, name:, url: "page/groundswell-sapper-16", spells: [
      unarmed_two,
      unarmed_one,
    ])
  let four_oh_one =
    page_in(zone: 401, name:, url: "page/groundswell-sapper-401", spells: [
      unarmed_one,
      unarmed_two,
    ])
  let plan = fn(pages) {
    planned_by_name(
      tables:,
      names: [#(wayward_guardian, name)],
      pages:,
      named: [wayward_guardian],
      spawned: [],
      held: holds_nothing(),
    )
  }
  let assert [Matched(pages:, autos:, ..)] = plan([sixteen, four_oh_one])
  assert list.map(pages, fn(page) { page.zone }) == [16, 401]
    as "both zones' pages are the creature's pages"
  assert autos
    == [
      Auto(
        creature_id: wayward_guardian,
        spell4_id: unarmed_one,
        order_index: 0,
      ),
      Auto(
        creature_id: wayward_guardian,
        spell4_id: unarmed_two,
        order_index: 1,
      ),
    ]
    as "the same two spells in either listing order, in the order of their numbers"
  // a third page in a zone no world joins, listing another spell, counts as well
  let third =
    page_in(
      zone: unjoined_zone,
      name:,
      url: "page/groundswell-sapper-9001",
      spells: [
        unarmed_one,
        5960,
      ],
    )
  assert plan([sixteen, four_oh_one, third])
    == [
      Unmatched(
        creature_id: wayward_guardian,
        spawns: 0,
        why: PagesDisagree(urls: [
          "page/groundswell-sapper-16",
          "page/groundswell-sapper-401",
          "page/groundswell-sapper-9001",
        ]),
      ),
    ]
    as "a zone no world joins still holds a page of the name"
}

pub fn pages_of_one_name_that_differ_in_one_spell_or_one_tier_or_only_beyond_the_autos_give_nothing_and_name_their_addresses_in_order_test() -> Nil {
  use <- owned_test.run(5000)
  use tables <- on_tables
  // Augmented Brawler: one entry apart, the later zone first in the file
  let brawler = [
    page_in(
      zone: 41,
      name: "Augmented Brawler",
      url: "page/augmented-brawler-41",
      spells: [
        unarmed_one,
        unarmed_two,
      ],
    ),
    page_in(
      zone: 203,
      name: "Augmented Brawler",
      url: "page/augmented-brawler-203",
      spells: [
        unarmed_one,
        unarmed_two,
        5960,
      ],
    ),
  ]
  // the same two spells, one at another tier
  let tiered = [
    Page(zone: 5, name: "Tier Twin", url: "page/tier-twin-5", abilities: [
      Ability(spell4_id: unarmed_one, tier: 1),
      Ability(spell4_id: unarmed_two, tier: 1),
    ]),
    Page(zone: 6, name: "Tier Twin", url: "page/tier-twin-6", abilities: [
      Ability(spell4_id: unarmed_one, tier: 1),
      Ability(spell4_id: unarmed_two, tier: 2),
    ]),
  ]
  // Ravenous Freak: the autos agree, one page lists a special and a spell besides
  let freak = [
    page_in(
      zone: 14,
      name: "Ravenous Freak",
      url: "page/ravenous-freak-14",
      spells: [
        unarmed_one,
        unarmed_two,
      ],
    ),
    page_in(
      zone: 5,
      name: "Ravenous Freak",
      url: "page/ravenous-freak-5",
      spells: [
        unarmed_one,
        unarmed_two,
        roar,
        5960,
        54_838,
      ],
    ),
  ]
  let outcomes =
    planned_by_name(
      tables:,
      names: [
        #(corporal_bridgewater, "Ravenous Freak"),
        #(mistymurk_guard, "Tier Twin"),
        #(wayward_guardian, "Augmented Brawler"),
      ],
      pages: list.flatten([brawler, tiered, freak]),
      named: [wayward_guardian, mistymurk_guard, corporal_bridgewater],
      spawned: [],
      held: holds_nothing(),
    )
  assert outcomes
    == [
      Unmatched(
        creature_id: corporal_bridgewater,
        spawns: 0,
        why: PagesDisagree(urls: [
          "page/ravenous-freak-14",
          "page/ravenous-freak-5",
        ]),
      ),
      Unmatched(
        creature_id: mistymurk_guard,
        spawns: 0,
        why: PagesDisagree(urls: ["page/tier-twin-5", "page/tier-twin-6"]),
      ),
      Unmatched(
        creature_id: wayward_guardian,
        spawns: 0,
        why: PagesDisagree(urls: [
          "page/augmented-brawler-203",
          "page/augmented-brawler-41",
        ]),
      ),
    ]
    as "each creature gets nothing, and the addresses in the sorted order of their text"
}

pub fn a_page_that_lists_no_auto_attack_gives_no_row_and_says_so_and_a_page_with_a_special_only_writes_the_special_test() -> Nil {
  use <- owned_test.run(5000)
  use tables <- on_tables
  let grond_url = "page/grond-the-corpsemaker"
  let watcher_url = "page/dreadwatcher"
  let outcomes =
    planned_by_name(
      tables:,
      names: [
        #(mistymurk_guard, "Grond the Corpsemaker"),
        #(wayward_guardian, "Dreadwatcher"),
      ],
      pages: [
        // spells no Spell4 row of the client holds: nothing the import takes
        page_in(
          zone: unjoined_zone,
          name: "Grond the Corpsemaker",
          url: grond_url,
          spells: [1, 2],
        ),
        // one special the load takes (Roar, no cooldown in its row) and no auto-attack
        page_in(
          zone: unjoined_zone,
          name: "Dreadwatcher",
          url: watcher_url,
          spells: [
            roar,
          ],
        ),
      ],
      named: [mistymurk_guard, wayward_guardian],
      spawned: [],
      held: holds_nothing(),
    )
  let assert [first, second] = outcomes
  assert first
    == Unmatched(
      creature_id: mistymurk_guard,
      spawns: 0,
      why: ListsNoAutoAttack(urls: [grond_url]),
    )
    as "nothing is written, and the addresses say which page lists no auto-attack"
  let assert Matched(autos:, specials:, left_out:, ..) = second
  assert autos == [] as "the page lists no auto-attack"
  assert specials
    == [
      Special(
        creature_id: wayward_guardian,
        spell4_id: roar,
        order_index: 0,
        cooldown_ms: 10_000,
        cooldown_source: ServerChoice,
      ),
    ]
    as "the special is written all the same"
  assert left_out == [] as "nothing else is listed"
}

pub fn a_creature_the_client_gives_no_name_or_whose_name_no_plain_page_holds_gets_no_page_and_a_plural_mark_is_stripped_before_the_match_test() -> Nil {
  use <- owned_test.run(5000)
  use tables <- on_tables
  let url = "page/rootbrute-grimspore"
  // the texts hold no name for Corporal Bridgewater, and no row is 999999999
  let outcomes =
    planned_by_name(
      tables:,
      names: [
        #(hungry_thermock_citizen, "[STUB] Durv"),
        #(radiant_sharpshot, "Eunos Babin"),
        #(rootbrute_grimspore, "Rootbrute Grimspore{p:Rootbrute Grimspores}"),
      ],
      pages: [
        page_in(zone: unjoined_zone, name: "Rootbrute Grimspore", url:, spells: [
          33_247,
          33_248,
        ]),
        // a page of another name does not stand in for the names without a page
        page_in(zone: unjoined_zone, name: "Durv", url: "page/durv", spells: [
          33_247,
        ]),
      ],
      named: [
        corporal_bridgewater,
        hungry_thermock_citizen,
        radiant_sharpshot,
        rootbrute_grimspore,
        999_999_999,
      ],
      spawned: [],
      held: holds_nothing(),
    )
  let assert [plural, unnamed, durv, eunos, absent] = outcomes
  let assert Matched(creature_id:, name:, pages:, autos:, ..) = plural
  assert creature_id == rootbrute_grimspore && name == "Rootbrute Grimspore"
    as "the plural mark is stripped, and the name then matches its page"
  assert list.map(pages, fn(page) { page.url }) == [url]
  assert list.length(autos) == 2 as "both of the page's auto-attacks are taken"
  assert unnamed
    == Unmatched(
      creature_id: corporal_bridgewater,
      spawns: 0,
      why: NoNameInTheClient,
    )
    as "no text for the name, so no page"
  assert durv
    == Unmatched(
      creature_id: hungry_thermock_citizen,
      spawns: 0,
      why: NoPageByName,
    )
    as "the stub name's text is not the name Durv"
  assert eunos
    == Unmatched(creature_id: radiant_sharpshot, spawns: 0, why: NoPageByName)
    as "no page holds the name"
  assert absent
    == Unmatched(creature_id: 999_999_999, spawns: 0, why: NotInTheClientTable)
    as "a named creature the client's Creature2 table does not hold"
}

pub fn the_creatures_planned_by_name_are_the_named_creatures_no_stored_spawn_places_and_no_row_of_another_source_holds_test() -> Nil {
  use <- owned_test.run(5000)
  use tables <- on_tables
  let page_of = fn(name, spells) {
    page_in(zone: unjoined_zone, name:, url: "page/" <> name, spells:)
  }
  let planned = fn(held) {
    planned_by_name(
      tables:,
      names: [
        #(wayward_guardian, "Wayward Guardian"),
        #(mistymurk_guard, "Mistymurk Guard"),
        #(corporal_bridgewater, "Corporal Bridgewater"),
        #(yeti_snowstalker, "Yeti Snowstalker"),
        #(rootbrute_grimspore, "Rootbrute Grimspore"),
      ],
      pages: [
        page_of("Wayward Guardian", [slice, dice]),
        page_of("Mistymurk Guard", [savage_rip, savage_tear]),
        page_of("Corporal Bridgewater", [quick_shot]),
        page_of("Yeti Snowstalker", [33_251, 33_252]),
        page_of("Rootbrute Grimspore", [33_247, 33_248, roar]),
      ],
      // Corporal Bridgewater is not named, so it is left alone
      named: [
        wayward_guardian,
        mistymurk_guard,
        yeti_snowstalker,
        rootbrute_grimspore,
      ],
      // Mistymurk Guard has a stored spawn: the name-and-world rule plans it
      spawned: [
        Spawned(
          creature_id: mistymurk_guard,
          world_id: world,
          area_id: 0,
          spawns: 3,
        ),
      ],
      held:,
    )
  }
  let ids = fn(outcomes: List(Outcome)) {
    list.map(outcomes, fn(outcome) { outcome.creature_id })
  }
  let free = planned(holds_nothing())
  assert ids(free) == [rootbrute_grimspore, wayward_guardian, yeti_snowstalker]
    as "the named creatures with no spawn, in id order, and no other"
  // Yeti Snowstalker holds migrated autos, Rootbrute Grimspore a migrated special
  let held =
    Held(
      autos: set.from_list([yeti_snowstalker]),
      specials: set.from_list([rootbrute_grimspore]),
    )
  let assert [grimspore, guardian, yeti] = planned(held)
  assert yeti
    == Unmatched(
      creature_id: yeti_snowstalker,
      spawns: 0,
      why: HoldsAutoAttackOfAnotherSource,
    )
    as "a creature that holds autos of another source keeps them alone"
  let assert Matched(autos:, specials:, left_out:, ..) = grimspore
  assert list.map(autos, fn(row) { row.spell4_id }) == [33_247, 33_248]
    as "a creature that holds a special only still gets its autos"
  assert specials == [] as "and its special is not written"
  assert left_out == [SpellLeftOut(roar, SpecialOfAnotherSourceKept)]
    as "the special is left out with its reason"
  let assert Matched(creature_id: 38_641, ..) = guardian
  Nil
}

/// Yeti Snowstalker, whose migrated retail-record rows are Spell4 33251 and 33252.
const yeti_snowstalker = 51_126

pub fn a_by_name_row_of_a_creature_no_player_can_attack_or_that_takes_no_part_in_combat_starts_no_fight_test() -> Nil {
  use <- owned_test.run(5000)
  use tables <- on_tables
  // Hungry Thermock Citizen is drawn dead (uiFlags 32 here, 256 edited in below) and
  // Radiant Sharpshot is untargetable (flags bit 0)
  let outcomes =
    planned_by_name(
      tables:,
      names: [
        #(hungry_thermock_citizen, "Hungry Thermock Citizen"),
        #(radiant_sharpshot, "Radiant Sharpshot"),
      ],
      pages: [
        page_in(
          zone: unjoined_zone,
          name: "Hungry Thermock Citizen",
          url: "page/h",
          spells: [
            2605,
          ],
        ),
        page_in(
          zone: unjoined_zone,
          name: "Radiant Sharpshot",
          url: "page/r",
          spells: [
            2764,
          ],
        ),
      ],
      named: [hungry_thermock_citizen, radiant_sharpshot],
      spawned: [],
      held: holds_nothing(),
    )
  let assert [
    Matched(autos: citizen_autos, ..),
    Matched(autos: sharpshot_autos, ..),
  ] = outcomes
  assert citizen_autos != [] && sharpshot_autos != []
    as "both creatures get a by-name row"
  let fights = fn(creature, has_attack_row, no_strike) {
    combatant.fights(
      kill_named: set.new(),
      has_attack_row:,
      no_strike:,
      gives_or_receives_quest: False,
      creature:,
    )
  }
  let assert Ok(sharpshot) =
    creature2.get(tables:, id: Creature2Id(radiant_sharpshot))
  assert !fights(sharpshot, False, False)
    as "untargetable with no row, it does not fight"
  assert !fights(sharpshot, sharpshot_autos != [], True)
    as "a creature that takes no part in combat (no_strike) does not fight with a row"
  // as a stored row of any source does, the row wakes an untargetable creature: the
  // fight rule reads `has_attack_row` and not the source
  assert fights(sharpshot, sharpshot_autos != [], False)
    as "an untargetable creature fights once it holds a row, whatever the row's source"
  let assert Ok(citizen) =
    creature2.get(tables:, id: Creature2Id(hungry_thermock_citizen))
  // uiFlags bit 8 draws the body dead (combatant.area_pickable): a row does not wake it
  let dead = creature2.Creature2(..citizen, ui_flags: 256)
  assert !fights(dead, citizen_autos != [], False)
    as "a creature drawn as a lying body does not fight with a row"
  assert !fights(dead, citizen_autos != [], True)
    as "nor does one that is drawn dead and takes no part in combat"
}
