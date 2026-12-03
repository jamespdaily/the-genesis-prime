//// Which page of the retail record's drops a spawned creature takes its list from, and
//// which list of the page: the rule of the drop import (`tools/import_retail_drops`),
//// pure, so the import's database and file work stays apart from its decisions.
////
//// ```
//// spawned creature ─▶ its client name (plural marks and a ` <title>` suffix removed)
////   ─▶ the plain pages of that name ─▶ those whose zone holds a spawn of the creature
////   ─▶ the one with a Drops tab ─▶ its list: the first version present, the rows that pass
////   ─▶ the page's Rank and Eliteness against the creature's difficulty row: the creature
////      takes the page, or a same-name creature that fits takes it, or the creature is left out
//// ```
////
//// - **Name and zone match a page to a creature,** the server's choice: no client table
////   links a creature to a page. A Jabbithole zone is a MapZone id; the client's
////   MapZoneWorldJoin gives it its worlds and its MapZone a WorldZone (0: none) that is a
////   spawn's area or one of its parents (WorldZone.parentZoneId). There is no fallback to a
////   world alone and none for a MapZone with no WorldZone.
//// - **Several pages are not guessed between:** a creature with two or more matching pages
////   that have a Drops tab, or one with a Drops page and a page without, is left out
////   (Jim, 2026-12-02).
//// - **The list is the first version present** in the order Drop 5, Drop 4, launch, no
////   label; a table labelled `all times` is no candidate. Its rows are those whose item has an
////   Item2 row; the weight total is the sum of their drops and `kills` stays as observed.
//// - **Rank and group** of a creature are its Creature2Difficulty row's rankValue (-3 to 2:
////   Fodder, Minion, Grunt, Challenger, Superior, Prime) and groupValue (0, 5, 20, 40: Solo,
////   Group, Small raid, Large raid), compared with the page's Rank and Eliteness one field
////   at a time; a missing field gives no evidence. A creature that agrees takes the page. One
////   that does not is left out when a same-name creature with a spawn in the page's zone
////   agrees; with none that agrees, a rank-only difference still takes the page as a counted
////   guess and a group difference is left out (Jim, 2026-12-03).

import genesis_prime/shared/creature/creature_unit_type
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}
import gleam/string
import tools/jabbithole_drops.{type Listing, type Page, type Row}
import tools/retail_creature_spell

/// A creature of the client's Creature2 table: its id, the text of its name and its
/// Creature2Difficulty row.
pub type Creature {
  Creature(id: Int, name: String, difficulty_id: Int)
}

/// A Creature2Difficulty row: its rank value and group value.
pub type Difficulty {
  Difficulty(id: Int, rank_value: Int, group_value: Int)
}

/// Where creatures have spawns: how many spawn rows of one entity type stand in one area
/// of one world.
pub type Spawned {
  Spawned(
    entity_type: Int,
    creature_id: Int,
    world_id: Int,
    area_id: Int,
    spawns: Int,
  )
}

/// The client's places: the worlds of a MapZone, the WorldZone of a MapZone and the parent
/// of a WorldZone.
pub type Geography {
  Geography(
    zone_worlds: Dict(Int, Set(Int)),
    zone_world_zone: Dict(Int, Int),
    parents: Dict(Int, Int),
  )
}

/// What the rule reads besides the spawns.
pub type Inputs {
  Inputs(
    pages: List(Page),
    creatures: List(Creature),
    difficulties: List(Difficulty),
    geography: Geography,
    item2_ids: Set(Int),
  )
}

/// The list taken from a page.
pub type Chosen {
  Chosen(
    version: Option(String),
    kills: Int,
    rows: List(Row),
    total_weight: Int,
    removed: List(Int),
  )
}

/// Whether the page agrees with the creature's rank and group.
pub type Kind {
  PageAgrees
  RankGuess
}

/// Why a creature gets no list.
pub type Class {
  NoPageOfTheName
  NoPageInTheZones
  NoDropsTab
  SeveralPagesWithDrops(urls: List(String))
  DropsAndNoDrops(urls: List(String))
  NoUsableList
  SpawnOutsideTheZone
  SiblingFits
  GroupDiffers
}

/// What the rule did with one creature.
pub type Outcome {
  Gets(creature_id: Int, spawns: Int, page: Page, chosen: Chosen, kind: Kind)
  LeftOut(creature_id: Int, spawns: Int, class: Class)
}

/// How many creatures fell in each class.
pub type Counts {
  Counts(
    no_page_of_the_name: Int,
    no_page_in_the_zones: Int,
    no_drops_tab: Int,
    several_pages_with_drops: Int,
    drops_and_no_drops: Int,
    no_usable_list: Int,
    spawn_outside_the_zone: Int,
    sibling_fits: Int,
    group_differs: Int,
    page_agrees: Int,
    rank_guess: Int,
  )
}

/// A geography from its three relations.
pub fn geography(
  zone_worlds zone_worlds: List(#(Int, Int)),
  zone_world_zone zone_world_zone: List(#(Int, Int)),
  parents parents: List(#(Int, Int)),
) -> Geography {
  Geography(
    zone_worlds: list.fold(zone_worlds, dict.new(), fn(zones, entry) {
      dict.upsert(zones, entry.0, fn(worlds) {
        set.insert(option.unwrap(worlds, set.new()), entry.1)
      })
    }),
    zone_world_zone: dict.from_list(zone_world_zone),
    parents: dict.from_list(parents),
  )
}

/// What `plan` builds once for all the creatures.
type Context {
  Context(
    inputs: Inputs,
    spawns_of: Dict(Int, List(Spawned)),
    pages_by_name: Dict(String, List(Page)),
    creatures_by_name: Dict(String, List(Int)),
    difficulties: Dict(Int, Difficulty),
    names: Dict(Int, String),
    difficulty_of: Dict(Int, Int),
  )
}

/// The outcome for each creature with a spawn of a fighting unit type (0 and 13) and a
/// Creature2 row, in creature id order.
pub fn plan(
  inputs inputs: Inputs,
  spawned spawned: List(Spawned),
) -> List(Outcome) {
  let spawns_of =
    list.filter(spawned, fn(row) {
      result.is_ok(is_fighting(entity_type: row.entity_type))
    })
    |> list.group(fn(row) { row.creature_id })
  let population =
    list.filter(inputs.creatures, fn(creature) {
      dict.has_key(spawns_of, creature.id)
    })
    |> list.sort(fn(first, second) { int.compare(first.id, second.id) })
  let names =
    list.map(population, fn(creature) {
      #(creature.id, plain_name(creature.name))
    })
    |> dict.from_list
  let context =
    Context(
      inputs:,
      spawns_of:,
      pages_by_name: list.group(inputs.pages, fn(page) { page.name }),
      creatures_by_name: list.fold(
        population,
        dict.new(),
        fn(by_name, creature) {
          dict.upsert(by_name, plain_name(creature.name), fn(found) {
            list.append(option.unwrap(found, []), [creature.id])
          })
        },
      ),
      difficulties: list.map(inputs.difficulties, fn(row) { #(row.id, row) })
        |> dict.from_list,
      names:,
      difficulty_of: list.map(population, fn(creature) {
        #(creature.id, creature.difficulty_id)
      })
        |> dict.from_list,
    )
  list.map(population, fn(creature) { outcome_of(context:, creature:) })
}

/// Whether an entity type is a unit type the server fights with (0 and 13).
pub fn is_fighting(entity_type entity_type: Int) -> Result(Nil, Nil) {
  creature_unit_type.of_entity_type(entity_type:) |> result.replace(Nil)
}

/// The name a creature's text gives: the plural marks `{p:..}`, a ` <title>` suffix and the
/// spaces around the text are not part of it (eight creature names end in a space).
fn plain_name(text: String) -> String {
  let name = retail_creature_spell.without_plural_marks(text:) |> string.trim
  case string.ends_with(name, ">") {
    False -> name
    True ->
      case string.split_once(name, " <") {
        Ok(#(before, _)) -> before
        Error(Nil) -> name
      }
  }
}

fn outcome_of(
  context context: Context,
  creature creature: Creature,
) -> Outcome {
  let spawns = result.unwrap(dict.get(context.spawns_of, creature.id), [])
  let total = list.fold(spawns, 0, fn(sum, row) { sum + row.spawns })
  let left_out = fn(class) {
    LeftOut(creature_id: creature.id, spawns: total, class:)
  }
  let name = result.unwrap(dict.get(context.names, creature.id), "")
  let named = result.unwrap(dict.get(context.pages_by_name, name), [])
  let matching =
    list.filter(named, fn(page) { matches_any(context:, page:, spawns:) })
  let #(with_drops, without_drops) =
    list.partition(matching, fn(page) { page.listings != [] })
  case named, matching, with_drops {
    [], _, _ -> left_out(NoPageOfTheName)
    _, [], _ -> left_out(NoPageInTheZones)
    _, _, [] -> left_out(NoDropsTab)
    _, _, [_, _, ..] ->
      left_out(SeveralPagesWithDrops(urls: urls_of(with_drops)))
    _, _, [page] ->
      case without_drops {
        [_, ..] -> left_out(DropsAndNoDrops(urls: urls_of(matching)))
        [] -> {
          use chosen <- or_left_out(
            choose_list(page:, item2_ids: context.inputs.item2_ids),
            left_out(NoUsableList),
          )
          use <- bool.guard(
            when: !list.all(spawns, fn(row) {
              matches(context:, page:, spawn: row)
            }),
            return: left_out(SpawnOutsideTheZone),
          )
          fit(context:, creature:, name:, page:, chosen:, total:)
        }
      }
  }
}

fn urls_of(pages: List(Page)) -> List(String) {
  list.map(pages, fn(page) { page.url }) |> list.sort(string.compare)
}

fn or_left_out(
  result: Result(a, Nil),
  otherwise: Outcome,
  next: fn(a) -> Outcome,
) -> Outcome {
  case result {
    Ok(value) -> next(value)
    Error(Nil) -> otherwise
  }
}

/// How a creature's rank and group stand against a page's Rank and Eliteness.
type Standing {
  Fits
  OnlyTheRankDiffers
  TheGroupDiffers
}

/// The creature takes the page when it agrees; otherwise a same-name creature with a spawn
/// in the page's zone that agrees takes it, and with none, a rank difference alone is a
/// guess and a group difference leaves the creature out.
fn fit(
  context context: Context,
  creature creature: Creature,
  name name: String,
  page page: Page,
  chosen chosen: Chosen,
  total total: Int,
) -> Outcome {
  let gets = fn(kind) {
    Gets(creature_id: creature.id, spawns: total, page:, chosen:, kind:)
  }
  case standing(context:, creature_id: creature.id, page:) {
    Fits -> gets(PageAgrees)
    other -> {
      let siblings =
        result.unwrap(dict.get(context.creatures_by_name, name), [])
        |> list.filter(fn(sibling) {
          sibling != creature.id
          && matches_any(
            context:,
            page:,
            spawns: result.unwrap(dict.get(context.spawns_of, sibling), []),
          )
        })
      case
        list.any(siblings, fn(sibling) {
          standing(context:, creature_id: sibling, page:) == Fits
        })
      {
        True ->
          LeftOut(creature_id: creature.id, spawns: total, class: SiblingFits)
        False ->
          case other {
            OnlyTheRankDiffers -> gets(RankGuess)
            Fits | TheGroupDiffers ->
              LeftOut(
                creature_id: creature.id,
                spawns: total,
                class: GroupDiffers,
              )
          }
      }
    }
  }
}

fn standing(
  context context: Context,
  creature_id creature_id: Int,
  page page: Page,
) -> Standing {
  let difficulty =
    dict.get(context.difficulty_of, creature_id)
    |> result.try(fn(id) { dict.get(context.difficulties, id) })
  let rank =
    option.from_result(difficulty)
    |> option.then(fn(row) { rank_label(row.rank_value) })
  let group =
    option.from_result(difficulty)
    |> option.then(fn(row) { group_label(row.group_value) })
  let differs = fn(page_label: Option(String), label: Option(String)) {
    case page_label {
      None -> False
      Some(_) -> page_label != label
    }
  }
  case differs(page.eliteness, group), differs(page.rank, rank) {
    True, _ -> TheGroupDiffers
    False, True -> OnlyTheRankDiffers
    False, False -> Fits
  }
}

/// The label of a Creature2Difficulty rankValue, from the row titles.
fn rank_label(value: Int) -> Option(String) {
  case value {
    -3 -> Some("Fodder")
    -2 -> Some("Minion")
    -1 -> Some("Grunt")
    0 -> Some("Challenger")
    1 -> Some("Superior")
    2 -> Some("Prime")
    _ -> None
  }
}

/// The label of a Creature2Difficulty groupValue: the page's Eliteness.
fn group_label(value: Int) -> Option(String) {
  case value {
    0 -> Some("Solo")
    5 -> Some("Group")
    20 -> Some("Small raid")
    40 -> Some("Large raid")
    _ -> None
  }
}

fn matches_any(
  context context: Context,
  page page: Page,
  spawns spawns: List(Spawned),
) -> Bool {
  list.any(spawns, fn(spawn) { matches(context:, page:, spawn:) })
}

/// Whether the page's MapZone holds the spawn's world and its WorldZone (not 0) is the
/// spawn's area or one of its parents.
fn matches(
  context context: Context,
  page page: Page,
  spawn spawn: Spawned,
) -> Bool {
  let geography = context.inputs.geography
  let in_world = case dict.get(geography.zone_worlds, page.zone) {
    Ok(worlds) -> set.contains(worlds, spawn.world_id)
    Error(Nil) -> False
  }
  case in_world, dict.get(geography.zone_world_zone, page.zone) {
    True, Ok(world_zone) if world_zone != 0 ->
      set.contains(
        areas_of(
          parents: geography.parents,
          area: spawn.area_id,
          areas: set.new(),
          steps: 32,
        ),
        world_zone,
      )
    _, _ -> False
  }
}

/// Every WorldZone an area is or sits inside.
fn areas_of(
  parents parents: Dict(Int, Int),
  area area: Int,
  areas areas: Set(Int),
  steps steps: Int,
) -> Set(Int) {
  use <- bool.guard(
    when: area == 0 || steps == 0 || set.contains(areas, area),
    return: areas,
  )
  areas_of(
    parents:,
    area: result.unwrap(dict.get(parents, area), 0),
    areas: set.insert(areas, area),
    steps: steps - 1,
  )
}

/// The versions in the order a list is taken: the newest game version first, a table with
/// no label last. A table labelled `all times` is no candidate.
const version_order = [Some("Drop 5"), Some("Drop 4"), Some("launch"), None]

/// The first version of the page present in the order of versions, with the rows whose
/// item has an Item2 row; an error when the page has no list of a version in the order or
/// no row of the first one passes.
pub fn choose_list(
  page page: Page,
  item2_ids item2_ids: Set(Int),
) -> Result(Chosen, Nil) {
  use listing <- result.try(
    list.find_map(version_order, fn(version) {
      list.find(page.listings, fn(listing: Listing) {
        listing.version == version
      })
    }),
  )
  let #(kept, removed) =
    list.partition(listing.rows, fn(row: Row) {
      set.contains(item2_ids, row.item2_id)
    })
  case kept {
    [] -> Error(Nil)
    _ ->
      Ok(Chosen(
        version: listing.version,
        kills: listing.kills,
        rows: kept,
        total_weight: list.fold(kept, 0, fn(sum, row) { sum + row.drops }),
        removed: list.map(removed, fn(row) { row.item2_id }),
      ))
  }
}

/// How many creatures fell in each class.
pub fn counts(outcomes outcomes: List(Outcome)) -> Counts {
  let of = fn(class: Class) {
    list.count(outcomes, fn(outcome) {
      case outcome {
        LeftOut(class: found, ..) -> same_class(found, class)
        Gets(..) -> False
      }
    })
  }
  let kind = fn(wanted: Kind) {
    list.count(outcomes, fn(outcome) {
      case outcome {
        Gets(kind:, ..) -> kind == wanted
        LeftOut(..) -> False
      }
    })
  }
  Counts(
    no_page_of_the_name: of(NoPageOfTheName),
    no_page_in_the_zones: of(NoPageInTheZones),
    no_drops_tab: of(NoDropsTab),
    several_pages_with_drops: of(SeveralPagesWithDrops(urls: [])),
    drops_and_no_drops: of(DropsAndNoDrops(urls: [])),
    no_usable_list: of(NoUsableList),
    spawn_outside_the_zone: of(SpawnOutsideTheZone),
    sibling_fits: of(SiblingFits),
    group_differs: of(GroupDiffers),
    page_agrees: kind(PageAgrees),
    rank_guess: kind(RankGuess),
  )
}

/// Whether two classes are the same class, whatever the pages they name.
fn same_class(first: Class, second: Class) -> Bool {
  case first, second {
    SeveralPagesWithDrops(..), SeveralPagesWithDrops(..) -> True
    DropsAndNoDrops(..), DropsAndNoDrops(..) -> True
    NoPageOfTheName, NoPageOfTheName
    | NoPageInTheZones, NoPageInTheZones
    | NoDropsTab, NoDropsTab
    | NoUsableList, NoUsableList
    | SpawnOutsideTheZone, SpawnOutsideTheZone
    | SiblingFits, SiblingFits
    | GroupDiffers, GroupDiffers
    -> True
    _, _ -> False
  }
}

/// The `--list` line of each outcome: the creature, its spawns and what it got or why not.
pub fn lines(
  outcomes outcomes: List(Outcome),
  names names: Dict(Int, String),
) -> List(String) {
  list.map(outcomes, fn(outcome) {
    let name = result.unwrap(dict.get(names, outcome.creature_id), "?")
    "creature "
    <> int.to_string(outcome.creature_id)
    <> " "
    <> name
    <> " ("
    <> int.to_string(outcome.spawns)
    <> " spawns): "
    <> case outcome {
      Gets(page:, chosen:, kind:, ..) ->
        "gets the list of "
        <> page.url
        <> ": "
        <> int.to_string(list.length(chosen.rows))
        <> " items over "
        <> int.to_string(chosen.kills)
        <> " kills, "
        <> case kind {
          PageAgrees -> "the page agrees"
          RankGuess ->
            "a guess: the page's rank differs and no creature of the name fits"
        }
      LeftOut(class:, ..) -> describe(class:)
    }
  })
}

/// The sentence for a class.
pub fn describe(class class: Class) -> String {
  case class {
    NoPageOfTheName -> "no plain page has the creature's name"
    NoPageInTheZones ->
      "no page of that name has a spawn of the creature in its zone"
    NoDropsTab -> "the matching page has no Drops tab"
    SeveralPagesWithDrops(urls:) ->
      "two or more matching pages have a Drops tab: "
      <> string.join(urls, " and ")
    DropsAndNoDrops(urls:) ->
      "one matching page has a Drops tab and another has none: "
      <> string.join(urls, " and ")
    NoUsableList -> "the page's list has no usable row"
    SpawnOutsideTheZone ->
      "a spawn of the creature stands outside the page's zone"
    SiblingFits -> "a creature of the same name fits the page better"
    GroupDiffers ->
      "the page's Eliteness differs from the creature's group and no creature of the name fits"
  }
}
