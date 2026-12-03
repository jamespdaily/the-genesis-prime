//// Which page of the retail record's drops a spawned creature takes its list from, and
//// which list of the page: the rule of the drop import (`tools/import_retail_drops`),
//// pure. Stub.

import gleam/dict.{type Dict}
import gleam/option.{type Option}
import gleam/set.{type Set}
import tools/jabbithole_drops.{type Page, type Row}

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
  zone_worlds _zone_worlds: List(#(Int, Int)),
  zone_world_zone zone_world_zone: List(#(Int, Int)),
  parents parents: List(#(Int, Int)),
) -> Geography {
  Geography(
    zone_worlds: dict.new(),
    zone_world_zone: dict.from_list(zone_world_zone),
    parents: dict.from_list(parents),
  )
}

/// The outcome for each creature with a spawn of a fighting unit type.
pub fn plan(
  inputs _inputs: Inputs,
  spawned _spawned: List(Spawned),
) -> List(Outcome) {
  []
}

/// The first list of the page in the version order, with the rows that pass.
pub fn choose_list(
  page _page: Page,
  item2_ids _item2_ids: Set(Int),
) -> Result(Chosen, Nil) {
  Error(Nil)
}

/// How many creatures fell in each class.
pub fn counts(outcomes _outcomes: List(Outcome)) -> Counts {
  Counts(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
}

/// The `--list` line of each outcome.
pub fn lines(
  outcomes _outcomes: List(Outcome),
  names _names: Dict(Int, String),
) -> List(String) {
  []
}
