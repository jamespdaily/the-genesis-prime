//// The item-use line of the coverage measure (`tools/coverage/item_use`), on the
//// client's real tables. Skipped where `GENESIS_NO_CLIENT=1`. Expected values come from
//// these places.
//// - Item2 rows with an ItemSpecial whose spell4IdOnActivate is not 0, counted over
////   Item2.itemSpecialId00 (`table_rows -- ItemSpecial`).
//// - The proxy rows (Item2.flags 0x4000) among them: the client builds each from Item2 74201,
////   which has no spell, so it never sends a use for one (`0x1404445d0.proxy`, UseItem
////   `0x1403998e0`). The measure shows them as one line apart from played and refused.
//// - The items whose spell holds only Spell4Effects rows of type 38 (GiveSchematic, dataBits00 a
////   TradeskillSchematic2 id): those whose every schematic has a TradeskillSchematic2 row (the
////   client's reader of 0x085F then adds the recipe) and those with a schematic that has none
////   (it ignores the message); counted over `table_rows -- Spell4Effects` joined with
////   `-- TradeskillSchematic2`, `-- ItemSpecial` and `-- Item2`. Only the rows that are no proxy
////   reach the server: 246 resolvable and 39 not, of the 994 rows.
//// - The items whose spell holds an Activate (7) or QuestAdvanceObjective (42) row, read from
////   Spell4Effects.effectType alone, are a floor for the played count: the server plays each
////   such item (by the shortcut plan or the activate cast). The test checks the floor, not
////   each item.

import genesis_prime/data/table/id
import genesis_prime/data/table/item2
import genesis_prime/data/table/item_special
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_effects
import genesis_prime/data/table/tradeskill_schematic2
import genesis_prime/shared/spell/activate
import genesis_prime/unit/spell/shortcut_spell
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/order
import gleam/result
import gleam/set
import gleam/string
import support/client_tables
import tools/coverage/item_use
import tools/owned_test
import unitest

/// The spell4IdOnActivate of the row's own ItemSpecial, 0 when it names none.
fn own_spell(tables tables: store.Tables, row row: item2.Item2) -> Int {
  case item_special.get(tables:, id: id.ItemSpecialId(row.item_special_id00)) {
    Ok(special) -> special.spell4_id_on_activate
    Error(Nil) -> 0
  }
}

/// Item2.flags 0x4000: the client builds the item from Item2 74201 (`0x1404445d0.proxy`).
fn is_proxy(row row: item2.Item2) -> Bool {
  int.bitwise_and(row.flags, 0x4000) != 0
}

fn refused_total(report report: item_use.Report) -> Int {
  list.fold(report.refused, 0, fn(sum, entry) { sum + entry.1 })
}

pub fn the_measure_counts_proxy_rows_apart_from_played_and_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let report = item_use.measure(tables:)
  let with_a_spell =
    list.filter(item2.all(tables), fn(row) { own_spell(tables:, row:) != 0 })
  let proxies = list.count(with_a_spell, fn(row) { is_proxy(row:) })
  assert proxies > 0 as "the client holds proxy rows that name a spell"
  assert report.proxy_items == proxies
    as "the proxy rows whose own ItemSpecial has a spell4IdOnActivate"
  assert report.items_with_a_spell == list.length(with_a_spell)
    as "items_with_a_spell stays the own-row count"
  assert report.proxy_items + report.played + refused_total(report:)
    == report.items_with_a_spell
    as "each row is a proxy, played or refused"
  assert report.played + refused_total(report:)
    == report.items_with_a_spell - proxies
    as "played and refused are over the rows that are no proxy"
}

type Outcome {
  Plays
  Refuses(reason: String)
}

/// Whether the shortcut and activate rules play the spell, and the refusal's reason if not.
fn outcome_of(
  tables tables: store.Tables,
  shortcuts shortcuts: shortcut_spell.Shortcuts,
  activations activations: activate.Activations,
  spell4_id spell4_id: Int,
) -> Outcome {
  use <- bool.guard(
    when: spell4.get(tables:, id: id.Spell4Id(spell4_id)) == Error(Nil),
    return: Refuses("no Spell4 row"),
  )
  case shortcut_spell.item_spell_of(shortcuts:, spell4_id:) {
    shortcut_spell.PlayedOnUser(..) | shortcut_spell.PlayedAtAUnit(..) -> Plays
    shortcut_spell.NotBuilt(why:) -> Refuses(why)
    shortcut_spell.OnAUnit ->
      case activate.planned_of(activations:, spell4_id:) {
        Ok(activate.Planned(..)) -> Plays
        Ok(activate.NoSpell4Row)
        | Ok(activate.CannotBePlanned(..))
        | Error(Nil) -> Refuses("not planned")
      }
  }
}

pub fn no_proxy_row_is_in_a_refusal_reason_or_the_played_count_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let report = item_use.measure(tables:)
  let shortcuts = shortcut_spell.shortcuts(tables:)
  let activations = activate.activations(tables:)
  // The outcome of each row that is no proxy, by the two rules that decide a use.
  let outcomes =
    list.filter_map(item2.all(tables), fn(row) {
      case own_spell(tables:, row:), is_proxy(row:) {
        0, _ | _, True -> Error(Nil)
        spell4_id, False ->
          Ok(outcome_of(tables:, shortcuts:, activations:, spell4_id:))
      }
    })
  assert report.played == list.count(outcomes, fn(outcome) { outcome == Plays })
    as "the played count is the rows that are no proxy and play"
  let refused_by = fn(word) {
    list.count(outcomes, fn(outcome) {
      case outcome {
        Refuses(reason:) -> string.contains(reason, word)
        Plays -> False
      }
    })
  }
  let line_of = fn(word) {
    list.fold(report.refused, 0, fn(sum, entry) {
      case string.contains(entry.0, word) {
        True -> sum + entry.1
        False -> sum
      }
    })
  }
  assert refused_total(report:)
    == list.count(outcomes, fn(outcome) { outcome != Plays })
    as "the refusals are the rows that are no proxy and are refused"
  assert line_of("type 127") == refused_by("type 127")
    as "the type 127 line is the talent unlock rows that are no proxy"
  assert line_of("type 127") == 1
    as "Item2 30510 is the one type 127 item that is no proxy"
  assert line_of("type 38") == refused_by("type 38")
    as "the type 38 line is the unresolvable rows that are no proxy"
}

pub fn the_render_names_the_proxy_line_with_the_clients_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let report = item_use.measure(tables: client_tables.shared())
  let lines = string.split(item_use.render(report:), "\n")
  let reason = "the client never sends a use for it"
  assert list.count(lines, fn(line) { string.contains(line, reason) }) == 1
    as "one line names the reason"
  assert list.any(lines, fn(line) {
    string.contains(line, reason)
    && string.contains(line, int.to_string(report.proxy_items))
  })
    as "and carries the proxy count"
  let refusal_lines =
    list.filter(lines, fn(line) { string.starts_with(line, "- ") })
  assert list.length(refusal_lines) == list.length(report.refused)
    as "one refusal line per reason"
  assert list.all(refusal_lines, fn(line) { !string.contains(line, reason) })
    as "no refusal line holds the proxy rows"
}

pub fn every_item_row_with_a_spell_is_counted_once_and_no_fewer_are_played_than_hold_an_activate_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let report = item_use.measure(tables:)
  assert report.items_with_a_spell
    == list.count(item2.all(tables), fn(row) { own_spell(tables:, row:) != 0 })
    as "the client's Item2 rows whose own ItemSpecial names a spell"
  assert list.all(report.refused, fn(entry) { entry.0 != "" && entry.1 > 0 })
    as "each refusal has a reason and a row"
  let activating =
    spell4_effects.all(tables)
    |> list.filter(fn(row) { list.contains([7, 42], row.effect_type) })
    |> list.map(fn(row) { row.spell_id })
    |> set.from_list
  let activate_items =
    list.count(item2.all(tables), fn(row) {
      !is_proxy(row:)
      && case
        item_special.get(tables:, id: id.ItemSpecialId(row.item_special_id00))
      {
        Ok(special) ->
          special.spell4_id_on_activate != 0
          && set.contains(activating, special.spell4_id_on_activate)
          && spell4.get(tables:, id: id.Spell4Id(special.spell4_id_on_activate))
          != Error(Nil)
        Error(Nil) -> False
      }
    })
  assert activate_items > 0
    as "the client holds items whose spell has an Activate or QuestAdvance row"
  assert report.played >= activate_items
    as "the played count is at least the items whose spell holds an Activate or QuestAdvance row"
}

pub fn item_use_coverage_plays_the_type_38_items_and_names_the_rest_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let report = item_use.measure(tables:)
  // The spells whose every Spell4Effects row is of type 38, with the schematic ids they name.
  let by_spell =
    list.group(spell4_effects.all(tables), fn(row) { row.spell_id })
  let recipe_spells =
    dict.filter(by_spell, fn(_, rows) {
      list.all(rows, fn(row) { row.effect_type == 38 })
    })
  let resolves = fn(spell4_id) {
    let assert Ok(rows) = dict.get(recipe_spells, spell4_id)
    list.all(rows, fn(row) {
      result.is_ok(tradeskill_schematic2.get(
        tables:,
        id: id.TradeskillSchematic2Id(row.data_bits00),
      ))
    })
  }
  let recipe_rows =
    list.filter(item2.all(tables), fn(row) {
      dict.has_key(recipe_spells, own_spell(tables:, row:))
    })
  let recipe_items =
    recipe_rows
    |> list.filter(fn(row) { !is_proxy(row:) })
    |> list.map(fn(row) { own_spell(tables:, row:) })
  let resolving = list.count(recipe_items, resolves)
  let ignored = list.length(recipe_items) - resolving
  let proxy_recipes = list.count(recipe_rows, fn(row) { is_proxy(row:) })
  assert proxy_recipes > 0
    as "some of the client's recipe items are proxies, which never reach the server"
  assert resolving > 0 && ignored > 0
    as "the client's items that are no proxy and teach a recipe: some name schematics that have a row, some do not"
  let refused_for_it =
    list.filter(report.refused, fn(entry) {
      string.contains(entry.0, "type 38")
    })
  assert list.fold(refused_for_it, 0, fn(sum, entry) { sum + entry.1 })
    == ignored
    as "the non-proxy items whose schematic has no row stay refused, each by a reason on the type 38 row"
  assert list.all(refused_for_it, fn(entry) {
    string.contains(entry.0, "TradeskillSchematic2")
  })
    as "the reason says why: the schematic has no TradeskillSchematic2 row, so the client ignores the message"
  let shortcuts = shortcut_spell.shortcuts(tables:)
  let resolving_spells = recipe_items |> list.filter(resolves) |> list.unique
  assert list.all(resolving_spells, fn(spell4_id) {
    let assert Ok(rows) = dict.get(recipe_spells, spell4_id)
    let schematics =
      rows
      |> list.sort(fn(a, b) {
        int.compare(a.order_index, b.order_index)
        |> order.break_tie(int.compare(a.id, b.id))
      })
      |> list.map(fn(row) { row.data_bits00 })
    case shortcut_spell.item_spell_of(shortcuts:, spell4_id:) {
      shortcut_spell.PlayedOnUser(gives:, ..) -> gives.recipes == schematics
      shortcut_spell.NotBuilt(..)
      | shortcut_spell.PlayedAtAUnit(..)
      | shortcut_spell.OnAUnit -> False
    }
  })
    as "each spell of the non-proxy items whose recipes all have a row is cast on the user and teaches the schematics its type 38 rows name, in orderIndex order"
}

pub fn an_item_played_with_a_row_left_out_has_a_line_of_its_own_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let report = item_use.measure(tables:)
  let shortcuts = shortcut_spell.shortcuts(tables:)
  let activations = activate.activations(tables:)
  // The rows that are no proxy, cast at a unit, whose activate plan leaves a row out.
  let in_part =
    list.count(item2.all(tables), fn(row) {
      let spell4_id = own_spell(tables:, row:)
      !is_proxy(row:)
      && spell4_id != 0
      && spell4.get(tables:, id: id.Spell4Id(spell4_id)) != Error(Nil)
      && shortcut_spell.item_spell_of(shortcuts:, spell4_id:)
      == shortcut_spell.OnAUnit
      && case activate.planned_of(activations:, spell4_id:) {
        Ok(activate.Planned(dropped:, ..)) -> dropped.left_out != []
        Ok(activate.NoSpell4Row)
        | Ok(activate.CannotBePlanned(..))
        | Error(Nil) -> False
      }
    })
  assert in_part > 0 as "the client holds such an item"
  assert report.played_in_part == in_part
    as "the items played in part are those whose activate plan leaves a row out"
  assert list.any(string.split(item_use.render(report:), "\n"), fn(line) {
    string.starts_with(line, "Played in part: " <> int.to_string(in_part))
  })
    as "and the measure shows them on a line of their own"
}
