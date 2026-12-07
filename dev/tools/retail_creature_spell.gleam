//// Which spells of the retail record's pages a creature gets as its own auto-attacks and
//// specials: the rule of the retail-record import (`tools/import_retail_record`), pure, so
//// the import's database and file work stays apart from its decisions.
////
//// ```
//// spawned creature ─▶ its client name ({p:..} plural marks stripped)
////     ─▶ the pages of that name with a spawn in a world of the page's zone
////     ─▶ pages that differ: the zone holding a spawn's area, else refused
////     ─▶ each listed spell: an auto-attack, a special, or left out with its rule
//// creature no stored spawn places, named by an objective (`plan_by_name`)
////     ─▶ its client name ─▶ every page of that name, in any zone
////     ─▶ all of them list the same spells, else refused ─▶ each listed spell, as above
//// ```
////
//// - **Name and world match a page to a creature,** the server's choice (no client table
////   links a creature to a page). A Jabbithole zone is a MapZone id
////   (298 of the 299 zones on pages with an Abilities tab are rows of the client's MapZone
////   table, and 296 of those carry the client's own text of the name); the client's
////   MapZoneWorldJoin maps a zone to its worlds. A name alone matches a creature of another
////   zone with the same name.
//// - **A creature no stored spawn places takes the pages of its name in any zone, but only
////   when every one lists the same spells** at the same tiers: with no spawn there is no
////   world or area to tell pages apart, so pages that differ, even one tier apart, give the
////   creature nothing and it keeps its guess or the punch. The same holds when the pages
////   list no spell the load takes, when no page holds the name and when the client gives the
////   creature no name. This is the server's choice, as the name-and-world match is.
//// - **The zone holding a spawn's area settles pages that differ.** A spawn's area is a
////   WorldZone id, and a MapZone names a WorldZone (`MapZone.worldZoneId`) that is the area
////   or one of its parents (`WorldZone.parentZoneId`).
//// - **A listed spell is an auto-attack** when the client's Spell4 description starts
////   `[AUTO-ATTACK]`, its cast time is 0 and the load's own check of an auto-attack
////   (`creature_auto_attack.refusal_of`) passes. No client table links a creature to a
////   spell, so the role is read from that description.
//// - **A `[DEPR_AUTO-ATTACK]` spell is an auto-attack only for a creature with no other
////   auto-attack row** (Spell4 7504, 22659, 22660: the client's text marks them as
////   auto-attacks, and the creatures whose pages list them are the ones with no other).
////   Same cast time and load check; a creature that has another row keeps its rows and
////   the deprecated spell is left out. The `[DEPRECATED]` and `[DEPRECATE]` variants are
////   not auto-attacks: no retail page lists them.
//// - **Any other listed spell is a special** when the load's own check of a special
////   (`creature_special.refusal_of`) passes.
//// - **One tier of a family is kept:** the lowest `tierIndex` listed of a Spell4Base.
//// - **A special's cooldown is its Spell4 row's `spellCoolDown` where that is above 0**
////   (marked `client`), else the server's guess of 10,000 ms (marked `server_choice`).
//// - **Orders are guesses**: the auto-attacks by their number in the description then the
////   Spell4 id, the specials as the page lists them.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, Spell4Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/map_zone
import genesis_prime/data/table/map_zone_world_join
import genesis_prime/data/table/spell4
import genesis_prime/data/table/world_zone
import genesis_prime/shared/creature/creature_auto_attack
import genesis_prime/shared/creature/creature_special
import genesis_prime/shared/spell/spell_plan
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, Some}
import gleam/order
import gleam/result
import gleam/set.{type Set}
import gleam/string
import tools/jabbithole_page.{type Ability, type Page}

/// The time in milliseconds from a special's cast until the creature may cast it again
/// where its Spell4 row gives none (`spellCoolDown` 0): a guess, as the client reads a
/// cooldown only for the player's own unit.
const special_cooldown_ms = 10_000

/// The rule that gave a special's cooldown: the `content_source` name the table stores.
pub type CooldownSource {
  /// The client's own column, Spell4 `spellCoolDown`.
  Client
  /// The server's guess.
  ServerChoice
}

/// The `content_source` name of a cooldown's rule.
pub fn source_name(source source: CooldownSource) -> String {
  case source {
    Client -> "client"
    ServerChoice -> "server_choice"
  }
}

/// A special's cooldown in milliseconds and the rule that gave it: the Spell4 row's own
/// `spellCoolDown` where it is above 0, else the guess.
pub fn cooldown_of(row row: spell4.Spell4) -> #(Int, CooldownSource) {
  let given = row.spell_cool_down
  use <- bool.guard(when: given > 0, return: #(given, Client))
  #(special_cooldown_ms, ServerChoice)
}

/// Where creatures with a spawn stand: how many spawns a creature has in one area of one
/// world.
pub type Spawned {
  Spawned(creature_id: Int, world_id: Int, area_id: Int, spawns: Int)
}

/// One auto-attack to write.
pub type Auto {
  Auto(creature_id: Int, spell4_id: Int, order_index: Int)
}

/// One special to write.
pub type Special {
  Special(
    creature_id: Int,
    spell4_id: Int,
    order_index: Int,
    cooldown_ms: Int,
    cooldown_source: CooldownSource,
  )
}

/// Why a listed spell is not written.
pub type Refusal {
  NoSpellRow
  /// A `[DEPR_AUTO-ATTACK]` spell of a creature that has another auto-attack row, which
  /// the creature keeps alone.
  OtherAutoAttackKept
  /// Another tier of the spell's Spell4Base is listed, and the lowest tier is the one kept.
  OtherTierKept
  /// The content load's own check of the row refuses the spell: its sentence.
  Refused(sentence: String)
  /// A creature planned by name holds a special row of another source, which it keeps
  /// alone: the page's specials are left out and its auto-attacks are still planned.
  SpecialOfAnotherSourceKept
}

/// A listed spell that is not written, with the rule that left it out.
pub type SpellLeftOut {
  SpellLeftOut(spell4_id: Int, why: Refusal)
}

/// Why a creature gets no page.
pub type Why {
  NotInTheClientTable
  NoNameInTheClient
  NoPageByName
  NoPageInTheCreatureWorlds
  /// The pages of the creature's worlds list different spells even after the zone holding
  /// a spawn's area is taken: their addresses.
  PagesDisagree(urls: List(String))
  /// The pages of a creature's name agree, and none of their spells is an auto-attack or a
  /// special the load takes: nothing is written. Their addresses.
  ListsNoAutoAttack(urls: List(String))
  /// A creature planned by name holds an auto-attack row of another source in the same
  /// table, which it keeps alone: nothing is written.
  HoldsAutoAttackOfAnotherSource
}

/// What the rule did with one spawned creature.
pub type Outcome {
  Matched(
    creature_id: Int,
    spawns: Int,
    name: String,
    pages: List(Page),
    autos: List(Auto),
    specials: List(Special),
    left_out: List(SpellLeftOut),
  )
  Unmatched(creature_id: Int, spawns: Int, why: Why)
}

/// What the rule reads: the client's tables, the texts of the creatures' names by text id,
/// the pages, and the creatures whose own `creature_kind` row names their attack.
pub type Inputs {
  Inputs(
    tables: table_store.Tables,
    texts: Dict(Int, String),
    pages: List(Page),
    kind_creature_ids: Set(Int),
  )
}

/// The creatures that already hold a row of another source in each table, which a plan by
/// name leaves alone: the table's keys refuse a second row for the same creature and spell,
/// or the same place in its list. The importer's rows of the name-and-world rule are not
/// here: the same run retires those of a creature no stored spawn places.
pub type Held {
  Held(autos: Set(Int), specials: Set(Int))
}

/// What both plans build once for all the creatures.
type Context {
  Context(
    tables: table_store.Tables,
    sources: spell_plan.Sources,
    texts: Dict(Int, String),
    pages_by_name: Dict(String, List(Page)),
    kind_creature_ids: Set(Int),
  )
}

/// The client's zone tables, which only the plan by name and world reads: a page's zone
/// against the worlds and areas of a creature's spawns.
type Zones {
  Zones(
    worlds: Dict(Int, Set(Int)),
    world_zone: Dict(Int, Int),
    parents: Dict(Int, Int),
  )
}

/// The text of a creature's name as the client shows it: the plural mark `{p:..}` is the
/// text for a stack of the thing, which a creature's name does not use.
pub fn without_plural_marks(text text: String) -> String {
  case string.split_once(text, "{p:") {
    Error(Nil) -> text
    Ok(#(before, rest)) ->
      case string.split_once(rest, "}") {
        Error(Nil) -> text
        Ok(#(_, after)) -> without_plural_marks(text: before <> after)
      }
  }
}

/// The outcome for each spawned creature, in creature id order.
pub fn plan(
  inputs inputs: Inputs,
  spawned spawned: List(Spawned),
) -> List(Outcome) {
  let context = context_of(inputs:)
  let zones = zones_of(tables: inputs.tables)
  list.group(spawned, fn(row) { row.creature_id })
  |> dict.to_list
  |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
  |> list.map(fn(entry) { of_creature(context:, zones:, spawned: entry.1) })
}

/// The outcome for each creature of `named` that no spawn of `spawned` places, in creature
/// id order: the pages of its name in any zone, when all of them list the same spells.
pub fn plan_by_name(
  inputs inputs: Inputs,
  named named: Set(Int),
  spawned spawned: List(Spawned),
  held held: Held,
) -> List(Outcome) {
  let context = context_of(inputs:)
  let placed = set.from_list(list.map(spawned, fn(row) { row.creature_id }))
  set.difference(named, placed)
  |> set.to_list
  |> list.sort(int.compare)
  |> list.map(fn(creature_id) { of_name(context:, creature_id:, held:) })
}

fn context_of(inputs inputs: Inputs) -> Context {
  Context(
    tables: inputs.tables,
    sources: spell_plan.sources_of(inputs.tables),
    texts: inputs.texts,
    pages_by_name: list.group(inputs.pages, fn(page) { page.name })
      |> dict.map_values(fn(_, pages) { list.reverse(pages) }),
    kind_creature_ids: inputs.kind_creature_ids,
  )
}

fn zones_of(tables tables: table_store.Tables) -> Zones {
  Zones(
    worlds: list.fold(
      map_zone_world_join.all(tables),
      dict.new(),
      fn(zones, row) {
        dict.upsert(zones, row.map_zone_id, fn(worlds) {
          set.insert(option.unwrap(worlds, set.new()), row.world_id)
        })
      },
    ),
    world_zone: map_zone.all(tables)
      |> list.map(fn(row) { #(row.id, row.world_zone_id) })
      |> dict.from_list,
    parents: world_zone.all(tables)
      |> list.map(fn(row) { #(row.id, row.parent_zone_id) })
      |> dict.from_list,
  )
}

/// What a creature's pages are: its name and the pages it takes spells from.
type Found {
  Found(name: String, pages: List(Page))
}

fn of_creature(
  context context: Context,
  zones zones: Zones,
  spawned spawned: List(Spawned),
) -> Outcome {
  let assert [first, ..] = spawned as "a group holds a row"
  let creature_id = first.creature_id
  let spawns = list.fold(spawned, 0, fn(total, row) { total + row.spawns })
  case found_for(context:, zones:, creature_id:, spawned:) {
    Error(why) -> Unmatched(creature_id:, spawns:, why:)
    Ok(Found(name:, pages:)) ->
      matched(context:, creature_id:, name:, spawns:, pages:)
  }
}

fn found_for(
  context context: Context,
  zones zones: Zones,
  creature_id creature_id: Int,
  spawned spawned: List(Spawned),
) -> Result(Found, Why) {
  use Found(name:, pages: named) <- result.try(pages_named(
    context:,
    creature_id:,
  ))
  use pages <- result.map(pages_of(zones:, spawned:, named:))
  Found(name:, pages:)
}

/// The creature's name as the client shows it and every page of the record that holds it,
/// in the record's order.
fn pages_named(
  context context: Context,
  creature_id creature_id: Int,
) -> Result(Found, Why) {
  use creature <- result.try(
    creature2.get(tables: context.tables, id: Creature2Id(creature_id))
    |> result.replace_error(NotInTheClientTable),
  )
  use text <- result.try(
    dict.get(context.texts, creature.localized_text_id_name)
    |> result.replace_error(NoNameInTheClient),
  )
  let name = without_plural_marks(text:)
  use pages <- result.map(
    dict.get(context.pages_by_name, name)
    |> result.replace_error(NoPageByName),
  )
  Found(name:, pages:)
}

/// A creature no stored spawn places: all the pages of its name when they list the same
/// spells, whatever their zone. A creature that holds an auto-attack row of another source
/// gets nothing, and one that holds a special row of another source gets no special.
fn of_name(
  context context: Context,
  creature_id creature_id: Int,
  held held: Held,
) -> Outcome {
  let unmatched = fn(why) { Unmatched(creature_id:, spawns: 0, why:) }
  use <- bool.guard(
    when: set.contains(held.autos, creature_id),
    return: unmatched(HoldsAutoAttackOfAnotherSource),
  )
  case pages_named(context:, creature_id:) {
    Error(why) -> unmatched(why)
    Ok(Found(name:, pages:)) -> {
      let urls =
        list.map(pages, fn(page) { page.url }) |> list.sort(string.compare)
      use <- bool.guard(
        when: !agree(pages),
        return: unmatched(PagesDisagree(urls:)),
      )
      by_name_outcome(
        outcome: matched(context:, creature_id:, name:, spawns: 0, pages:),
        held:,
        urls:,
      )
    }
  }
}

/// A match of a creature planned by name, less the specials it holds of another source:
/// nothing is written when that leaves no row.
fn by_name_outcome(
  outcome outcome: Outcome,
  held held: Held,
  urls urls: List(String),
) -> Outcome {
  case outcome {
    Unmatched(..) -> outcome
    Matched(creature_id:, autos:, specials:, left_out:, ..) -> {
      let #(specials, left_out) =
        specials_kept(held:, creature_id:, specials:, left_out:)
      case autos, specials {
        [], [] ->
          Unmatched(creature_id:, spawns: 0, why: ListsNoAutoAttack(urls:))
        _, _ -> Matched(..outcome, specials:, left_out:)
      }
    }
  }
}

/// The specials a creature planned by name gets: none when it holds a special row of
/// another source, whose planned specials then count among the spells left out.
fn specials_kept(
  held held: Held,
  creature_id creature_id: Int,
  specials specials: List(Special),
  left_out left_out: List(SpellLeftOut),
) -> #(List(Special), List(SpellLeftOut)) {
  use <- bool.guard(when: !set.contains(held.specials, creature_id), return: #(
    specials,
    left_out,
  ))
  #(
    [],
    list.append(
      left_out,
      list.map(specials, fn(special) {
        SpellLeftOut(special.spell4_id, SpecialOfAnotherSourceKept)
      }),
    ),
  )
}

/// The pages the creature takes its spells from: those of its name with a spawn of its in
/// a world of their zone, and when they list different spells, those whose zone holds a
/// spawn's area.
fn pages_of(
  zones zones: Zones,
  spawned spawned: List(Spawned),
  named named: List(Page),
) -> Result(List(Page), Why) {
  let worlds = set.from_list(list.map(spawned, fn(row) { row.world_id }))
  let in_worlds =
    list.filter(named, fn(page) {
      case dict.get(zones.worlds, page.zone) {
        Ok(zone_worlds) -> !set.is_empty(set.intersection(zone_worlds, worlds))
        Error(Nil) -> False
      }
    })
  use <- bool.guard(
    when: list.is_empty(in_worlds),
    return: Error(NoPageInTheCreatureWorlds),
  )
  use <- bool.guard(when: agree(in_worlds), return: Ok(in_worlds))
  let areas = areas_of(zones:, spawned:)
  let in_areas =
    list.filter(in_worlds, fn(page) {
      case dict.get(zones.world_zone, page.zone) {
        Ok(world_zone_id) -> set.contains(areas, world_zone_id)
        Error(Nil) -> False
      }
    })
  let settled = case in_areas {
    [] -> in_worlds
    [_, ..] -> in_areas
  }
  case agree(settled) {
    True -> Ok(settled)
    False ->
      Error(PagesDisagree(
        list.map(settled, fn(page) { page.url }) |> list.sort(string.compare),
      ))
  }
}

/// Whether the pages list the same spells at the same tiers.
fn agree(pages: List(Page)) -> Bool {
  case list.map(pages, fn(page) { listed(page) }) |> list.unique {
    [_] | [] -> True
    _ -> False
  }
}

fn listed(page: Page) -> List(#(Int, Int)) {
  page.abilities
  |> list.map(fn(ability) { #(ability.spell4_id, ability.tier) })
  |> list.sort(fn(first, second) {
    case int.compare(first.0, second.0) {
      order.Eq -> int.compare(first.1, second.1)
      other -> other
    }
  })
}

/// Every WorldZone a spawn's area is or sits inside.
fn areas_of(zones zones: Zones, spawned spawned: List(Spawned)) -> Set(Int) {
  list.fold(spawned, set.new(), fn(areas, row) {
    inside(parents: zones.parents, area: row.area_id, areas:, steps: 32)
  })
}

/// Every WorldZone an area is or sits inside, added to `areas`: the area, then its parents
/// by `parents` (a WorldZone's parentZoneId), at most `steps` of them.
pub fn inside(
  parents parents: Dict(Int, Int),
  area area: Int,
  areas areas: Set(Int),
  steps steps: Int,
) -> Set(Int) {
  use <- bool.guard(
    when: area == 0 || steps == 0 || set.contains(areas, area),
    return: areas,
  )
  inside(
    parents:,
    area: result.unwrap(dict.get(parents, area), 0),
    areas: set.insert(areas, area),
    steps: steps - 1,
  )
}

/// A spell of the page that is a candidate, with what the rules read of it.
type Listed {
  Listed(ability: Ability, row: spell4.Spell4)
}

fn matched(
  context context: Context,
  creature_id creature_id: Int,
  name name: String,
  spawns spawns: Int,
  pages pages: List(Page),
) -> Outcome {
  let assert [page, ..] = pages as "a creature's pages are not empty"
  let #(found, missing) =
    page.abilities
    |> first_of_each_spell
    |> list.map(fn(ability) {
      case spell4.get(tables: context.tables, id: Spell4Id(ability.spell4_id)) {
        Ok(row) -> Ok(Listed(ability:, row:))
        Error(Nil) -> Error(SpellLeftOut(ability.spell4_id, NoSpellRow))
      }
    })
    |> result.partition
  let #(auto_candidates, others) =
    list.partition(found, fn(listed) {
      auto_role(row: listed.row) == AutoAttack
    })
  let #(deprecated_candidates, special_candidates) =
    list.partition(others, fn(listed) {
      auto_role(row: listed.row) == DeprecatedAutoAttack
    })
  let #(family_left_out, special_candidates) = lowest_tiers(special_candidates)
  let loads_auto = fn(listed) { auto_loads(context:, creature_id:, listed:) }
  let #(plain_autos, plain_autos_left_out) =
    that_load(candidates: auto_candidates, loads: loads_auto)
  let #(autos, deprecated_left_out) = case plain_autos {
    [] -> that_load(candidates: deprecated_candidates, loads: loads_auto)
    [_, ..] -> #(
      plain_autos,
      list.map(deprecated_candidates, fn(listed) {
        SpellLeftOut(listed.ability.spell4_id, OtherAutoAttackKept)
      }),
    )
  }
  let autos_left_out = list.append(plain_autos_left_out, deprecated_left_out)
  let #(specials, specials_left_out) =
    that_load(candidates: special_candidates, loads: fn(listed) {
      special_loads(context:, creature_id:, listed:)
    })
  let ordered_autos =
    list.sort(autos, fn(first, second) {
      case int.compare(number_of(first.row), number_of(second.row)) {
        order.Eq ->
          int.compare(first.ability.spell4_id, second.ability.spell4_id)
        other -> other
      }
    })
  Matched(
    creature_id:,
    name:,
    spawns:,
    pages:,
    autos: list.index_map(ordered_autos, fn(listed, index) {
      Auto(
        creature_id:,
        spell4_id: listed.ability.spell4_id,
        order_index: index,
      )
    }),
    specials: list.index_map(specials, fn(listed, index) {
      let #(cooldown_ms, cooldown_source) = cooldown_of(row: listed.row)
      Special(
        creature_id:,
        spell4_id: listed.ability.spell4_id,
        order_index: index,
        cooldown_ms:,
        cooldown_source:,
      )
    }),
    left_out: list.flatten([
      missing,
      family_left_out,
      autos_left_out,
      specials_left_out,
    ]),
  )
}

/// The candidates the load takes, and the ones it refuses with its sentence.
fn that_load(
  candidates candidates: List(Listed),
  loads loads: fn(Listed) -> Result(Nil, Refusal),
) -> #(List(Listed), List(SpellLeftOut)) {
  list.map(candidates, fn(listed) {
    loads(listed)
    |> result.map(fn(_) { listed })
    |> result.map_error(fn(why) { SpellLeftOut(listed.ability.spell4_id, why) })
  })
  |> result.partition
}

/// The abilities with a spell listed twice kept once, at its first place.
fn first_of_each_spell(abilities: List(Ability)) -> List(Ability) {
  list.fold(abilities, #([], set.new()), fn(state, ability) {
    case set.contains(state.1, ability.spell4_id) {
      True -> state
      False -> #([ability, ..state.0], set.insert(state.1, ability.spell4_id))
    }
  })
  |> fn(state) { list.reverse(state.0) }
}

/// The other tiers of one family listed, which are not written.
fn lowest_tiers(
  candidates: List(Listed),
) -> #(List(SpellLeftOut), List(Listed)) {
  let lowest =
    list.fold(candidates, dict.new(), fn(lowest, listed) {
      dict.upsert(
        lowest,
        listed.row.spell4_base_id_base_spell,
        fn(found: Option(Listed)) {
          case found {
            Some(before) if before.row.tier_index <= listed.row.tier_index ->
              before
            _ -> listed
          }
        },
      )
    })
  let #(kept, others) =
    list.partition(candidates, fn(listed) {
      dict.get(lowest, listed.row.spell4_base_id_base_spell) == Ok(listed)
    })
  #(
    list.map(others, fn(listed) {
      SpellLeftOut(listed.ability.spell4_id, OtherTierKept)
    }),
    kept,
  )
}

fn auto_loads(
  context context: Context,
  creature_id creature_id: Int,
  listed listed: Listed,
) -> Result(Nil, Refusal) {
  let row =
    creature_auto_attack.Row(
      creature_id:,
      spell4_id: listed.ability.spell4_id,
      order_index: 0,
    )
  case
    creature_auto_attack.refusal_of(
      row:,
      tables: context.tables,
      kind_creature_ids: context.kind_creature_ids,
    )
  {
    Ok(sentence) -> Error(Refused(sentence:))
    Error(Nil) -> Ok(Nil)
  }
}

fn special_loads(
  context context: Context,
  creature_id creature_id: Int,
  listed listed: Listed,
) -> Result(Nil, Refusal) {
  let row =
    creature_special.Row(
      creature_id:,
      spell4_id: listed.ability.spell4_id,
      order_index: 0,
      cooldown_ms: cooldown_of(row: listed.row).0,
    )
  case
    creature_special.refusal_of(
      row:,
      tables: context.tables,
      sources: context.sources,
    )
  {
    Ok(sentence) -> Error(Refused(sentence:))
    Error(Nil) -> Ok(Nil)
  }
}

/// The number the description gives an auto-attack (`Auto-Attack #2`), or a number past any
/// real one for a description with none, so unnumbered ones come last.
fn number_of(row: spell4.Spell4) -> Int {
  case string.split_once(row.description, "#") {
    Ok(#(_, after)) ->
      string.to_graphemes(after)
      |> list.take_while(fn(character) {
        string.contains("0123456789", character)
      })
      |> string.concat
      |> int.parse
      |> result.unwrap(unnumbered)
    Error(Nil) -> unnumbered
  }
}

const unnumbered = 1_000_000

/// How a listed spell reads as an auto-attack.
pub type AutoRole {
  /// Its description starts `[AUTO-ATTACK]` and its cast time is 0.
  AutoAttack
  /// Its description starts `[DEPR_AUTO-ATTACK]` and its cast time is 0: taken only for a
  /// creature with no other auto-attack row.
  DeprecatedAutoAttack
  NotAnAutoAttack
}

/// The role the spell's description and cast time give it.
pub fn auto_role(row row: spell4.Spell4) -> AutoRole {
  use <- bool.guard(when: row.cast_time != 0, return: NotAnAutoAttack)
  case
    string.starts_with(row.description, "[AUTO-ATTACK]"),
    string.starts_with(row.description, "[DEPR_AUTO-ATTACK]")
  {
    True, _ -> AutoAttack
    False, True -> DeprecatedAutoAttack
    False, False -> NotAnAutoAttack
  }
}

/// The sentence for a refusal.
pub fn describe(refusal refusal: Refusal) -> String {
  case refusal {
    NoSpellRow -> "the client's Spell4 table has no such spell"
    OtherAutoAttackKept ->
      "the creature has another auto-attack row, which it keeps alone"
    OtherTierKept ->
      "another tier of its Spell4Base is listed, and the lowest tier is the one kept"
    Refused(sentence:) -> sentence
    SpecialOfAnotherSourceKept ->
      "the creature holds a special row of another source, which it keeps alone"
  }
}

/// The sentence of a refusal with its numbers replaced by `N`, so spells left out by one
/// rule are counted together; the special check's prefix naming the spell and the creature
/// is left off.
pub fn rule_of(refusal refusal: Refusal) -> String {
  let sentence = describe(refusal:)
  let named_by_the_load =
    string.starts_with(sentence, "the special Spell4 ")
    || string.starts_with(sentence, "the auto-attack Spell4 ")
  let rule = case named_by_the_load {
    True ->
      case string.split_once(sentence, ": ") {
        Ok(#(_, rest)) -> rest
        Error(Nil) -> sentence
      }
    False -> sentence
  }
  string.to_graphemes(rule)
  |> list.fold(#([], False), fn(state, character) {
    let #(kept, in_number) = state
    case string.contains("0123456789", character) {
      True ->
        case in_number {
          True -> state
          False -> #(["N", ..kept], True)
        }
      False -> #([character, ..kept], False)
    }
  })
  |> fn(state) { list.reverse(state.0) }
  |> string.concat
}
