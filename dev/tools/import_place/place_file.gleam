//// One bezgelor place file and its public event, read into typed rows.
////
//// Every key of a file is read, known to hold nothing a server needs (prose and
//// bookkeeping), or listed in `missing`, so a key that is new to this reader is
//// never dropped in silence. A value of the wrong type refuses the file.

import gleam/bool
import gleam/dict.{type Dict}
import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode.{type Decoder}
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import tools/jabbithole_location

/// The `provenance` of a value.
pub type Mark {
  Derived
  Reference
  Guess
}

pub type Point {
  Point(x: Float, y: Float, z: Float)
}

pub type Circle {
  Circle(at: Point, radius: Float, mark: Mark)
}

/// A creature the file stands somewhere. `creature_id` is the Normal one, `None`
/// for a creature given for Veteran alone. `yaw` is in degrees, `phase` 0 for none,
/// `prop` the claimed ActivePropId, 0 for none.
pub type Stand {
  Stand(
    id: String,
    creature_id: Option(Int),
    name: String,
    at: Point,
    yaw: Float,
    mark: Mark,
    phase: Int,
    keep_height: Bool,
    prop: Int,
    open: Bool,
  )
}

pub type EntranceKind {
  Start
  OpenWorldPortal
  ExitPortal
  Outpost
}

pub type Entrance {
  Entrance(
    kind: EntranceKind,
    world_id: Int,
    creature_id: Option(Int),
    location_id: Option(Int),
    at: Point,
    faction_id: Option(Int),
    triggers: List(Circle),
    mark: Mark,
  )
}

pub type Door {
  Door(
    creature_id: Int,
    name: String,
    opens_on: Option(Int),
    at: Point,
    yaw: Float,
    mark: Mark,
    prop: Int,
  )
}

/// One entry of a boss's timetable.
pub type Ability {
  Ability(name: String, spell4_id: Option(Int), first_ms: Int, every_ms: Int)
}

/// An entry of `encounters` or `trash`: its auto-attack spells (none where the file
/// says `true` or `false`) and its timetable.
pub type Encounter {
  Encounter(
    id: String,
    objective_id: Option(Int),
    creature_id: Option(Int),
    mark: Mark,
    autos: List(Int),
    abilities: List(Ability),
  )
}

/// A thing the file holds that the server has no home for.
pub type Missing {
  Missing(key: String, what: String)
}

pub type Place {
  Place(
    slug: String,
    world_id: Int,
    event_ids: List(Int),
    finder_map_ids: List(Int),
    timer_bonus_minutes: Option(Int),
    entrances: List(Entrance),
    doors: List(Door),
    stands: List(Stand),
    encounters: List(Encounter),
    teleports: List(Int),
    missing: List(Missing),
  )
}

/// What a goal's `credit` names.
pub type Credit {
  Kill(List(Int))
  Activate(List(Int))
  Interact(List(Int))
}

/// What a phase of the event waits for.
pub type Trigger {
  Active(objective_id: Int)
  Succeeded(objective_id: Int)
}

pub type Thresholds {
  Thresholds(bronze: Int, silver: Int, gold: Int)
}

pub type Event {
  Event(
    id: Int,
    mark: Mark,
    sequence: List(List(Int)),
    bonus: List(Int),
    credit: Dict(Int, Credit),
    counts: Dict(Int, Int),
    enter: List(Int),
    enter_zones: Dict(Int, Int),
    locations: Dict(Int, Int),
    centers: Dict(Int, Point),
    radii: Dict(Int, Float),
    phases: List(#(Int, Trigger)),
    early_kills: List(Int),
    thresholds: Option(Thresholds),
    missing: List(Missing),
  )
}

pub type Refusal {
  Refusal(file: String, field: String, why: String)
}

/// The keys read by no decoder that hold nothing a server needs: prose, bookkeeping
/// and copies of what the client says itself.
const silent = [
  "basis", "provenance", "label", "labels", "name", "notes", "sources",
]

const silent_place = [
  "schema", "generated_by", "kind", "coordinate_note", "world_asset", "zone_ids",
  "client_description", "objectives", "anchors",
]

const silent_stand = [
  "encounter", "role", "height", "faction1", "faction2", "faction_basis",
  "entity_type", "display_info",
]

const silent_entrance = ["yaw", "instance_portal_id"]

const silent_encounter = ["role", "abilities"]

const silent_script = ["module", "tuning_basis", "text_basis"]

/// The place of the file's text.
pub fn place(file file: String, text text: String) -> Result(Place, Refusal) {
  parse(file:, text:, decoder: place_decoder())
}

/// The first event of `event_ids` in the events file's text.
pub fn event(
  file file: String,
  text text: String,
  event_ids event_ids: List(Int),
) -> Result(Event, Refusal) {
  let rows = {
    use rows <- decode.field("events", decode.list(decode.dynamic))
    decode.success(rows)
  }
  use rows <- result.try(parse(file:, text:, decoder: rows))
  let found =
    list.index_map(rows, fn(row, index) { #(index, row) })
    |> list.find(fn(entry) {
      decode.run(entry.1, decode.at(["id"], decode.int))
      |> result.map(list.contains(event_ids, _))
      |> result.unwrap(False)
    })
  case found {
    Error(Nil) ->
      Error(Refusal(
        file:,
        field: "events",
        why: "no event of "
          <> string.join(list.map(event_ids, int.to_string), ", "),
      ))
    Ok(#(index, row)) ->
      decode.run(row, event_decoder())
      |> result.map_error(refusal(file, ["events", int.to_string(index)], _))
  }
}

fn parse(
  file file: String,
  text text: String,
  decoder decoder: Decoder(a),
) -> Result(a, Refusal) {
  json.parse(text, decoder)
  |> result.map_error(fn(error) {
    case error {
      json.UnableToDecode(errors) -> refusal(file, [], errors)
      _ -> Refusal(file:, field: "", why: "not JSON")
    }
  })
}

fn refusal(
  file: String,
  before: List(String),
  errors: List(decode.DecodeError),
) -> Refusal {
  case errors {
    [decode.DecodeError(expected:, found:, path:), ..] ->
      Refusal(
        file:,
        field: string.join(list.append(before, path), "."),
        why: "expected " <> expected <> ", found " <> found,
      )
    [] -> Refusal(file:, field: "", why: "refused")
  }
}

/// The decoder's value with the object's keys that are neither `read` nor silent.
fn object(
  read read: List(String),
  also_silent also_silent: List(String),
  decoder decoder: Decoder(a),
) -> Decoder(#(a, List(String))) {
  use keys <- decode.then(
    decode.dict(decode.string, decode.dynamic) |> decode.map(dict.keys),
  )
  use value <- decode.then(decoder)
  let others =
    list.filter(keys, fn(key) {
      !list.contains(read, key)
      && !list.contains(silent, key)
      && !list.contains(also_silent, key)
    })
    |> list.sort(string.compare)
  decode.success(#(value, others))
}

fn missing_keys(
  prefix: String,
  what: String,
  keys: List(String),
) -> List(Missing) {
  list.map(keys, fn(key) { Missing(prefix <> key, what) })
}

fn point() -> Decoder(Point) {
  use numbers <- decode.then(decode.list(jabbithole_location.number()))
  case numbers {
    [x, y, z] -> decode.success(Point(x, y, z))
    _ -> decode.failure(Point(0.0, 0.0, 0.0), "[x, y, z]")
  }
}

fn mark() -> Decoder(Mark) {
  use word <- decode.then(decode.string)
  case word {
    "derived" -> decode.success(Derived)
    "reference" -> decode.success(Reference)
    "guess" -> decode.success(Guess)
    _ -> decode.failure(Guess, "derived, reference or guess")
  }
}

/// A creature id, or the Normal one of `{normal, veteran}`.
fn creature_id() -> Decoder(Option(Int)) {
  or_of_normal(decode.map(decode.int, Some), None)
}

/// The auto-attack spells, none for `true` or `false`; or the Normal ones of
/// `{normal, veteran}`.
fn auto_spells() -> Decoder(List(Int)) {
  let spells =
    decode.one_of(decode.list(decode.int), or: [
      decode.map(decode.bool, fn(_) { [] }),
    ])
  or_of_normal(spells, [])
}

/// A value, or the Normal one of `{normal, veteran}`; `none` where that names
/// none.
fn or_of_normal(value: Decoder(a), none: a) -> Decoder(a) {
  decode.one_of(value, or: [
    {
      use normal <- decode.optional_field("normal", none, value)
      decode.success(normal)
    },
  ])
}

fn int_field(name: String, next: fn(Option(Int)) -> Decoder(a)) -> Decoder(a) {
  decode.optional_field(name, None, decode.optional(decode.int), next)
}

fn place_decoder() -> Decoder(Place) {
  let read = [
    "slug", "world_id", "public_event_ids", "matching_game_map_ids",
    "timer_bonus_minutes", "entrances", "doors", "spawns", "encounters", "trash",
    "shiphand",
  ]
  object(read:, also_silent: silent_place, decoder: {
    use slug <- decode.field("slug", decode.string)
    use world_id <- decode.field("world_id", decode.int)
    use event_ids <- decode.field("public_event_ids", decode.list(decode.int))
    use finder_map_ids <- decode.optional_field(
      "matching_game_map_ids",
      [],
      decode.list(decode.int),
    )
    use timer_bonus_minutes <- int_field("timer_bonus_minutes")
    use entrances <- decode.field("entrances", decode.list(entrance()))
    use doors <- decode.optional_field("doors", [], decode.list(door()))
    use stands <- decode.field("spawns", decode.list(stand()))
    use encounters <- decode.optional_field(
      "encounters",
      [],
      decode.list(encounter("encounters.")),
    )
    use trash <- decode.optional_field(
      "trash",
      [],
      decode.list(encounter("trash.")),
    )
    use shiphand <- decode.optional_field("shiphand", #([], []), shiphand())
    let all_encounters = list.append(encounters, trash)
    let missing =
      list.flatten([
        list.flat_map(entrances, fn(one) { one.1 }),
        list.flat_map(doors, fn(one) { one.1 }),
        list.flat_map(stands, fn(one) { one.1 }),
        list.flat_map(all_encounters, fn(one) { one.1 }),
        shiphand.1,
      ])
    decode.success(Place(
      slug:,
      world_id:,
      event_ids:,
      finder_map_ids:,
      timer_bonus_minutes:,
      entrances: list.map(entrances, fn(one) { one.0 }),
      doors: list.map(doors, fn(one) { one.0 }),
      stands: list.map(stands, fn(one) { one.0 }),
      encounters: list.map(all_encounters, fn(one) { one.0 }),
      teleports: shiphand.0,
      missing:,
    ))
  })
  |> decode.map(fn(found) {
    let #(place, others) = found
    Place(
      ..place,
      missing: list.append(missing_keys("", "", others), place.missing),
    )
  })
}

fn entrance() -> Decoder(#(Entrance, List(Missing))) {
  let read = [
    "kind", "position", "world_location_id", "world_id", "creature_id",
    "faction", "triggers",
  ]
  object(read:, also_silent: silent_entrance, decoder: {
    use kind <- decode.field("kind", entrance_kind())
    use at <- decode.field("position", point())
    use location_id <- int_field("world_location_id")
    use world_id <- decode.field("world_id", decode.int)
    use creature_id <- int_field("creature_id")
    use faction_id <- int_field("faction")
    use triggers <- decode.optional_field("triggers", [], decode.list(circle()))
    use mark <- decode.field("provenance", mark())
    decode.success(Entrance(
      kind:,
      world_id:,
      creature_id:,
      location_id:,
      at:,
      faction_id:,
      triggers:,
      mark:,
    ))
  })
  |> decode.map(fn(found) {
    let #(entrance, others) = found
    let what = case entrance.creature_id {
      Some(id) -> "Creature2 " <> int.to_string(id)
      None -> ""
    }
    #(entrance, missing_keys("entrances.", what, others))
  })
}

fn entrance_kind() -> Decoder(EntranceKind) {
  use word <- decode.then(decode.string)
  case word {
    "start" -> decode.success(Start)
    "open_world_portal" -> decode.success(OpenWorldPortal)
    "exit_portal" -> decode.success(ExitPortal)
    "outpost" -> decode.success(Outpost)
    _ -> decode.failure(Start, "a known entrance kind")
  }
}

fn circle() -> Decoder(Circle) {
  use at <- decode.field("position", point())
  use radius <- decode.field("radius", jabbithole_location.number())
  use mark <- decode.field("provenance", mark())
  decode.success(Circle(at:, radius:, mark:))
}

fn door() -> Decoder(#(Door, List(Missing))) {
  let read = [
    "creature_id", "opens_on_objective", "position", "yaw", "active_prop_id",
  ]
  object(read:, also_silent: [], decoder: {
    use creature_id <- decode.field("creature_id", decode.int)
    use name <- decode.field("name", decode.string)
    use opens_on <- int_field("opens_on_objective")
    use at <- decode.field("position", point())
    use yaw <- decode.field("yaw", jabbithole_location.number())
    use mark <- decode.field("provenance", mark())
    use prop <- decode.field("active_prop_id", decode.int)
    decode.success(Door(creature_id:, name:, opens_on:, at:, yaw:, mark:, prop:))
  })
  |> decode.map(fn(found) {
    let #(door, others) = found
    let what = "Creature2 " <> int.to_string(door.creature_id)
    #(door, missing_keys("doors.", what, others))
  })
}

fn stand() -> Decoder(#(Stand, List(Missing))) {
  let read = [
    "id", "creature_id", "position", "yaw", "phase", "keep_height",
    "active_prop_id", "open",
  ]
  object(read:, also_silent: silent_stand, decoder: {
    use id <- decode.field("id", decode.string)
    use creature_id <- decode.field("creature_id", creature_id())
    use name <- decode.field("name", decode.string)
    use at <- decode.field("position", point())
    use yaw <- decode.field("yaw", jabbithole_location.number())
    use mark <- decode.field("provenance", mark())
    use phase <- decode.optional_field("phase", 0, decode.int)
    use keep_height <- decode.optional_field("keep_height", False, decode.bool)
    use prop <- decode.optional_field("active_prop_id", 0, decode.int)
    use open <- decode.optional_field("open", False, decode.bool)
    decode.success(Stand(
      id:,
      creature_id:,
      name:,
      at:,
      yaw:,
      mark:,
      phase:,
      keep_height:,
      prop:,
      open:,
    ))
  })
  |> decode.map(fn(found) {
    let #(stand, others) = found
    #(stand, missing_keys("spawns.", stand.id, others))
  })
}

fn encounter(prefix: String) -> Decoder(#(Encounter, List(Missing))) {
  let read = ["id", "objective_id", "creature_id", "script"]
  object(read:, also_silent: silent_encounter, decoder: {
    use id <- decode.field("id", decode.string)
    use objective_id <- int_field("objective_id")
    use creature_id <- decode.field("creature_id", creature_id())
    // Where the entry has no mark of its own, its script's stands for it.
    use own <- decode.optional_field(
      "provenance",
      None,
      decode.map(mark(), Some),
    )
    use scripted <- decode.then(decode.optionally_at(
      ["script", "provenance"],
      Guess,
      mark(),
    ))
    use script <- decode.optional_field(
      "script",
      #(#([], []), []),
      script(prefix),
    )
    let #(#(autos, abilities), missing) = script
    let mark = option.unwrap(own, scripted)
    decode.success(#(
      Encounter(
        id:,
        objective_id:,
        creature_id:,
        mark:,
        autos:,
        abilities: list.map(abilities, fn(one) { one.0 }),
      ),
      list.append(missing, list.flat_map(abilities, fn(one) { one.1 })),
    ))
  })
  |> decode.map(fn(found) {
    let #(#(encounter, missing), others) = found
    let missing =
      list.map(missing, fn(one) { Missing(..one, what: encounter.id) })
    #(
      encounter,
      list.append(missing_keys(prefix, encounter.id, others), missing),
    )
  })
}

type Kit =
  #(List(Int), List(#(Ability, List(Missing))))

fn script(prefix: String) -> Decoder(#(Kit, List(Missing))) {
  let inner =
    object(
      read: ["auto_attack", "abilities"],
      also_silent: silent_script,
      decoder: {
        use autos <- decode.optional_field("auto_attack", [], auto_spells())
        use abilities <- decode.optional_field(
          "abilities",
          [],
          decode.list(ability(prefix)),
        )
        decode.success(#(autos, abilities))
      },
    )
  object(read: ["encounter"], also_silent: silent_script, decoder: {
    use found <- decode.optional_field("encounter", #(#([], []), []), inner)
    decode.success(found)
  })
  |> decode.map(fn(found) {
    let #(#(kit, others), outer) = found
    #(
      kit,
      list.append(
        missing_keys(prefix <> "script.", "", outer),
        missing_keys(prefix <> "script.encounter.", "", others),
      ),
    )
  })
}

fn ability(prefix: String) -> Decoder(#(Ability, List(Missing))) {
  let read = ["spell4_id", "first_ms", "every_ms"]
  object(read:, also_silent: [], decoder: {
    use name <- decode.field("name", decode.string)
    use spell4_id <- int_field("spell4_id")
    use first_ms <- decode.field("first_ms", decode.int)
    use every_ms <- decode.field("every_ms", decode.int)
    decode.success(Ability(name:, spell4_id:, first_ms:, every_ms:))
  })
  |> decode.map(fn(found) {
    let #(ability, others) = found
    #(ability, missing_keys(prefix <> "abilities.", "", others))
  })
}

/// The WorldLocation2 rows the `shiphand` block takes the group to, and every entry of
/// the block as missing: the server has no home for any of it.
fn shiphand() -> Decoder(#(List(Int), List(Missing))) {
  use block <- decode.then(decode.dict(decode.string, decode.dynamic))
  use teleports <- decode.then(case dict.get(block, "teleports") {
    Error(Nil) -> decode.success(dict.new())
    Ok(_) -> {
      use teleports <- decode.field(
        "teleports",
        decode.dict(decode.string, decode.int),
      )
      decode.success(teleports)
    }
  })
  let landings =
    dict.to_list(teleports)
    |> list.sort(fn(one, other) { string.compare(one.0, other.0) })
  let others =
    dict.to_list(block)
    |> list.sort(fn(one, other) { string.compare(one.0, other.0) })
    |> list.flat_map(fn(entry) { shiphand_entries(entry.0, entry.1) })
  decode.success(#(
    list.map(landings, fn(landing) { landing.1 }),
    list.append(
      list.map(landings, fn(landing) {
        Missing(
          "shiphand.teleports",
          "phase "
            <> landing.0
            <> " to WorldLocation2 "
            <> int.to_string(landing.1),
        )
      }),
      others,
    ),
  ))
}

/// A line for each entry of one part of the `shiphand` block, named by its id where it
/// has one.
fn shiphand_entries(part: String, value: Dynamic) -> List(Missing) {
  use <- bool.guard(part == "teleports" || list.contains(silent, part), [])
  let key = "shiphand." <> part
  decode.run(value, decode.list(decode.dynamic))
  |> result.map(
    list.index_map(_, fn(entry, index) {
      let id =
        decode.run(entry, decode.at(["id"], decode.string))
        |> result.unwrap(int.to_string(index + 1))
      Missing(key, id)
    }),
  )
  // A part that is no list is one thing with no home.
  |> result.unwrap([Missing(key, "")])
}

fn credit() -> Decoder(#(Credit, List(Missing))) {
  object(read: ["kill", "activate", "interact"], also_silent: [], decoder: {
    let ids = fn(name, wrap) {
      use ids <- decode.field(name, decode.list(decode.int))
      decode.success(wrap(ids))
    }
    decode.one_of(ids("kill", Kill), or: [
      ids("activate", Activate),
      ids("interact", Interact),
    ])
  })
  |> decode.map(fn(found) {
    let #(credit, others) = found
    #(credit, missing_keys("credit.", "", others))
  })
}

fn trigger() -> Decoder(#(Int, Trigger)) {
  use phase <- decode.field("phase", decode.int)
  use on <- decode.field("on", {
    use word <- decode.then(decode.string)
    let parsed = case string.split_once(word, ":") {
      Ok(#("active", id)) -> result.map(int.parse(id), Active)
      Ok(#("succeeded", id)) -> result.map(int.parse(id), Succeeded)
      _ -> Error(Nil)
    }
    case parsed {
      Ok(trigger) -> decode.success(trigger)
      Error(Nil) -> decode.failure(Active(0), "active:G or succeeded:G")
    }
  })
  decode.success(#(phase, on))
}

/// An object keyed by objective ids.
fn by_objective(of value: Decoder(a)) -> Decoder(Dict(Int, a)) {
  let key = {
    use word <- decode.then(decode.string)
    case int.parse(word) {
      Ok(id) -> decode.success(id)
      Error(Nil) -> decode.failure(0, "an objective id")
    }
  }
  decode.dict(key, value)
}

fn event_decoder() -> Decoder(Event) {
  let read = [
    "id", "sequence", "bonus", "credit", "counts", "enter", "enter_zones",
    "locations", "centers", "radii", "phase_on", "early_kills", "thresholds",
  ]
  object(read:, also_silent: ["scope"], decoder: {
    use id <- decode.field("id", decode.int)
    use mark <- decode.field("provenance", mark())
    use sequence <- decode.field(
      "sequence",
      decode.list(decode.list(decode.int)),
    )
    let ids = fn(name, next) {
      decode.optional_field(name, [], decode.list(decode.int), next)
    }
    use bonus <- ids("bonus")
    use credits <- decode.optional_field(
      "credit",
      dict.new(),
      by_objective(of: credit()),
    )
    use counts <- decode.optional_field(
      "counts",
      dict.new(),
      by_objective(of: decode.int),
    )
    use enter <- ids("enter")
    use enter_zones <- decode.optional_field(
      "enter_zones",
      dict.new(),
      by_objective(of: decode.int),
    )
    use locations <- decode.optional_field(
      "locations",
      dict.new(),
      by_objective(of: decode.int),
    )
    use centers <- decode.optional_field(
      "centers",
      dict.new(),
      by_objective(of: point()),
    )
    use radii <- decode.optional_field(
      "radii",
      dict.new(),
      by_objective(of: jabbithole_location.number()),
    )
    use phases <- decode.optional_field("phase_on", [], decode.list(trigger()))
    use early_kills <- ids("early_kills")
    use thresholds <- decode.optional_field("thresholds", None, {
      use limits <- decode.then(decode.list(decode.int))
      case limits {
        [bronze, silver, gold] ->
          decode.success(Some(Thresholds(bronze:, silver:, gold:)))
        _ -> decode.failure(None, "three limits")
      }
    })
    let missing =
      dict.to_list(credits)
      |> list.sort(fn(one, other) { int.compare(one.0, other.0) })
      |> list.flat_map(fn(entry) {
        list.map(entry.1.1, fn(one) {
          Missing(..one, what: int.to_string(entry.0))
        })
      })
    decode.success(Event(
      id:,
      mark:,
      sequence:,
      bonus:,
      credit: dict.map_values(credits, fn(_, one) { one.0 }),
      counts:,
      enter:,
      enter_zones:,
      locations:,
      centers:,
      radii:,
      phases:,
      early_kills:,
      thresholds:,
      missing:,
    ))
  })
  |> decode.map(fn(found) {
    let #(event, others) = found
    let what = "event " <> int.to_string(event.id)
    Event(
      ..event,
      missing: list.append(missing_keys("event.", what, others), event.missing),
    )
  })
}
