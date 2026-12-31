//// The pages of Jabbithole's local record as the retail import reads them
//// (`tools/jabbithole_page`). A line is one page: its zone (a MapZone id), `variant`
//// (null for the plain creature, a word such as "veteran" for another version of the same
//// name), `name`, `url` and `tabs.Abilities`, a list of tables whose rows hold the spell's
//// Spell4 id (`Name.id`) and its `Tier` as text.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import gleam/dict
import gleam/int
import gleam/list
import gleam/set
import gleam/string
import support/fixture_tables
import support/reductions
import tools/jabbithole_page.{Ability}
import tools/owned_test
import tools/retail_creature_spell.{Auto, Held, Matched}

/// Mistymurk Guard, a creature of the committed fixture.
const mistymurk_guard = 35_608

/// The plain page's spell: Guard Humanoid Shared Scythe Auto Attack #1 (Spell4 44262).
const first_spell = 44_262

/// The variant page's spell: Guard Humanoid Shared Rifle Auto Attack (Spell4 44267).
const variant_spell = 44_267

fn line(variant variant: String, url url: String, rows rows: String) -> String {
  "{\"zone\":16,\"variant\":"
  <> variant
  <> ",\"name\":\"Mistymurk Guard\",\"url\":\""
  <> url
  <> "\",\"tabs\":{\"Abilities\":[{\"columns\":[],\"rows\":["
  <> rows
  <> "]}]}}"
}

fn row(spell4_id spell4_id: Int) -> String {
  "{\"Name\":{\"id\":" <> int.to_string(spell4_id) <> "},\"Tier\":\"1\"}"
}

pub fn a_variant_page_and_a_page_listing_no_spell_are_no_page_of_the_name_test() -> Nil {
  use <- owned_test.run(5000)
  let text =
    string.join(
      [
        line(
          variant: "null",
          url: "page/mistymurk-guard",
          rows: row(first_spell),
        ),
        line(
          variant: "\"veteran\"",
          url: "page/mistymurk-guard-veteran",
          rows: row(variant_spell),
        ),
        line(variant: "null", url: "page/mistymurk-guard-empty", rows: ""),
      ],
      "\n",
    )
  let assert Ok(pages) = jabbithole_page.read(text:)
  assert list.map(pages, fn(page) { #(page.url, page.abilities) })
    == [#("page/mistymurk-guard", [Ability(spell4_id: first_spell, tier: 1)])]
    as "the plain page with a spell is kept, the variant and the empty page are not"
  // a name's pages that list the same spells are one set only without the two dropped ones:
  // the variant lists another spell and the empty page lists none
  let assert Ok(creature) =
    creature2.get(
      tables: fixture_tables.shared(),
      id: Creature2Id(mistymurk_guard),
    )
  let outcomes =
    retail_creature_spell.plan_by_name(
      inputs: retail_creature_spell.Inputs(
        tables: fixture_tables.shared(),
        texts: dict.from_list([
          #(creature.localized_text_id_name, "Mistymurk Guard"),
        ]),
        pages:,
        kind_creature_ids: set.new(),
      ),
      named: set.from_list([mistymurk_guard]),
      spawned: [],
      held: Held(autos: set.new(), specials: set.new()),
    )
  let assert [Matched(autos:, pages: taken, ..)] = outcomes
  assert autos
    == [
      Auto(creature_id: mistymurk_guard, spell4_id: first_spell, order_index: 0),
    ]
    as "the creature takes the one plain page's spell"
  assert list.map(taken, fn(page) { page.url }) == ["page/mistymurk-guard"]
    as "and no other page of the name"
}

pub fn blank_lines_of_the_record_are_skipped_and_counted_test() -> Nil {
  use <- owned_test.run(5000)
  let page =
    line(variant: "null", url: "page/mistymurk-guard", rows: row(first_spell))
  // an empty line, one of spaces and one that is a carriage return; the page's line ends in
  // one too
  let lines = ["", "   ", "\r", page <> "\r", ""]
  let assert Ok(pages) = jabbithole_page.read(text: string.join(lines, "\n"))
    as "blank lines are skipped"
  assert list.map(pages, fn(page) { page.url }) == ["page/mistymurk-guard"]
  let assert Error(refusal) =
    jabbithole_page.read(text: string.join(
      list.append(lines, ["not a page"]),
      "\n",
    ))
  assert refusal.line == 6 as "the blank lines count in a line's number"
}

pub fn the_blank_check_does_not_walk_a_long_line_test() -> Nil {
  use <- owned_test.run(5000)
  // 1,000,000 characters with spaces inside, as a line of the record has: `string.trim` stops
  // at each space to ask whether the end begins there
  let long = string.repeat("ab cd", 200_000)
  let #(blank, cost) =
    reductions.spent(fn() { jabbithole_page.blank(line: long) })
  assert !blank
  assert cost < 5000
    as { "reductions of one blank check: " <> int.to_string(cost) }
}
