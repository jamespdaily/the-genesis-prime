//// One bezgelor place file and its public event, read into typed rows.
////
//// Every key of a file is read, known to hold nothing a server needs (prose and
//// bookkeeping), listed in `missing`, or refuses the file, so a key that is new to
//// this reader is never dropped in silence. A value of the wrong type refuses the file.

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
/// `prop` the claimed ActivePropId, 0 for none; `faction_ids` are the file's own,
/// which no row takes.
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
    faction_ids: List(Int),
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
  Ability(spell4_id: Option(Int), first_ms: Int, every_ms: Int)
}

/// An entry of `encounters` or `trash`: its auto-attack spells (none where the file
/// says `true` or `false`) and its timetable.
pub type Encounter {
  Encounter(
    id: String,
    objective_id: Option(Int),
    creature_id: Option(Int),
    autos: List(Int),
    abilities: List(Ability),
  )
}

/// An entry of `shiphand.teleports`: the phase of the event that takes the group, and the
/// WorldLocation2 row it is taken to.
pub type Teleport {
  Teleport(phase: Int, location_id: Int, mark: Mark)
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
    teleports: List(Teleport),
    missing: List(Missing),
  )
}

/// What a goal's `credit` names: `Use` for its `activate` and `interact`.
pub type Credit {
  Kill(List(Int))
  /// A `kill` with `amounts`: each creature with what one death of it counts for.
  WeighedKill(List(#(Int, Int)))
  Use(List(Int))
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

/// The keys with no missing line where no decoder reads them, in every object: prose,
/// and the marks of values that are not written. The lists below hold the keys of one
/// kind of object that change nothing in play: labels, bookkeeping and copies of what
/// the client says itself.
const silent = [
  "basis", "provenance", "label", "labels", "name", "notes", "sources",
]

const silent_place = [
  "schema", "generated_by", "kind", "coordinate_note", "world_asset", "zone_ids",
  "client_description", "objectives", "anchors",
]

const silent_stand = [
  "encounter", "role", "height", "faction_basis", "entity_type", "display_info",
]

const silent_entrance = ["yaw", "instance_portal_id"]

const silent_encounter = ["role", "abilities"]

const silent_script = ["module", "tuning_basis", "text_basis"]

/// The place of the file's text.
pub fn place(file file: String, text text: String) -> Result(Place, Refusal) {
  parse(file:, text:, decoder: place_decoder())
}

/// The first event of `event_ids` in the events file's text, `None` when it holds
/// none of them.
pub fn event(
  file file: String,
  text text: String,
  event_ids event_ids: List(Int),
) -> Result(Option(Event), Refusal) {
  let rows = decode.at(["events"], decode.list(decode.dynamic))
  use rows <- result.try(parse(file:, text:, decoder: rows))
  let found =
    list.index_map(rows, fn(row, index) { #(index, row) })
    |> list.find(fn(entry) {
      decode.run(entry.1, decode.at(["id"], decode.int))
      |> result.map(list.contains(event_ids, _))
      |> result.unwrap(False)
    })
  case found {
    Error(Nil) -> Ok(None)
    Ok(#(index, row)) ->
      decode.run(row, event_decoder())
      |> result.map(Some)
      |> result.map_error(refusal(file, ["events", int.to_string(index)], _))
  }
}

/// The file's text decoded, or the refusal that names the file and the field.
pub fn parse(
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

/// A value read with what it holds that the server has no home for.
type Read(a) =
  #(a, List(Missing))

/// The decoder's value, with a missing line for each key of the object that is
/// neither `read` nor silent, before the lines the decoder gives. The line's key
/// starts with `prefix`, and `what` names the value.
fn object(
  prefix prefix: String,
  what what: fn(a) -> String,
  read read: List(String),
  also_silent also_silent: List(String),
  decoder decoder: Decoder(Read(a)),
) -> Decoder(Read(a)) {
  use keys <- decode.then(
    decode.dict(decode.string, decode.dynamic) |> decode.map(dict.keys),
  )
  use #(value, missing) <- decode.map(decoder)
  let others =
    list.filter(keys, fn(key) {
      !list.contains(read, key)
      && !list.contains(silent, key)
      && !list.contains(also_silent, key)
    })
    |> list.sort(string.compare)
    |> list.map(fn(key) { Missing(prefix <> key, what(value)) })
  #(value, list.append(others, missing))
}

/// What `next` decodes, refused for an object with a key that is neither one of
/// `keys` nor silent: for an object whose reader has no missing line to give.
pub fn only(keys: List(String), next: fn() -> Decoder(a)) -> Decoder(a) {
  use found <- decode.then(
    decode.dict(decode.string, decode.dynamic) |> decode.map(dict.keys),
  )
  let unknown =
    list.find(found, fn(key) {
      !list.contains(keys, key) && !list.contains(silent, key)
    })
  case unknown {
    Error(Nil) -> next()
    Ok(key) -> {
      use value <- decode.then(next())
      decode.failure(value, "no key " <> key)
    }
  }
}

/// A list of values with all their missing lines.
fn each(value: Decoder(Read(a))) -> Decoder(Read(List(a))) {
  use read <- decode.map(decode.list(value))
  let #(values, missing) = list.unzip(read)
  #(values, list.flatten(missing))
}

/// A place written as `[x, y, z]`.
pub fn point() -> Decoder(Point) {
  use numbers <- decode.then(decode.list(jabbithole_location.number()))
  case numbers {
    [x, y, z] -> decode.success(Point(x, y, z))
    _ -> decode.failure(Point(0.0, 0.0, 0.0), "[x, y, z]")
  }
}

/// The word of a `provenance` value.
pub fn mark() -> Decoder(Mark) {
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

/// The auto-attack spells, or the Normal ones of `{normal, veteran}`. `true` names
/// none, and the creature keeps its kind's attack. So it does for `false`, a creature
/// that never swings, which is missing under `key`.
fn auto_spells(key: String) -> Decoder(Read(List(Int))) {
  let named = decode.map(decode.list(decode.int), fn(spells) { #(spells, []) })
  let swings = {
    use swings <- decode.map(decode.bool)
    case swings {
      True -> #([], [])
      False -> #([], [Missing(key <> " false", "")])
    }
  }
  or_of_normal(decode.one_of(named, or: [swings]), #([], []))
}

/// A value, or the Normal one of `{normal, veteran}`; `none` where that names
/// none.
fn or_of_normal(value: Decoder(a), none: a) -> Decoder(a) {
  decode.one_of(value, or: [
    {
      use <- only(["normal", "veteran"])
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
  object(
    prefix: "",
    what: fn(_) { "" },
    read:,
    also_silent: silent_place,
    decoder: {
      use slug <- decode.field("slug", decode.string)
      use world_id <- decode.field("world_id", decode.int)
      use event_ids <- decode.field("public_event_ids", decode.list(decode.int))
      use finder_map_ids <- decode.optional_field(
        "matching_game_map_ids",
        [],
        decode.list(decode.int),
      )
      use timer_bonus_minutes <- int_field("timer_bonus_minutes")
      use #(entrances, of_entrances) <- decode.field(
        "entrances",
        each(entrance()),
      )
      use #(doors, of_doors) <- decode.optional_field(
        "doors",
        #([], []),
        each(door()),
      )
      use #(stands, of_stands) <- decode.field("spawns", each(stand()))
      use #(encounters, of_encounters) <- decode.optional_field(
        "encounters",
        #([], []),
        each(encounter("encounters.")),
      )
      use #(trash, of_trash) <- decode.optional_field(
        "trash",
        #([], []),
        each(encounter("trash.")),
      )
      use #(teleports, of_shiphand) <- decode.optional_field(
        "shiphand",
        #([], []),
        shiphand(),
      )
      decode.success(#(
        Place(
          slug:,
          world_id:,
          event_ids:,
          finder_map_ids:,
          timer_bonus_minutes:,
          entrances:,
          doors:,
          stands:,
          encounters: list.append(encounters, trash),
          teleports:,
          missing: [],
        ),
        list.flatten([
          of_entrances,
          of_doors,
          of_stands,
          of_encounters,
          of_trash,
          of_shiphand,
        ]),
      ))
    },
  )
  |> decode.map(fn(read) { Place(..read.0, missing: read.1) })
}

fn entrance() -> Decoder(Read(Entrance)) {
  let what = fn(entrance: Entrance) {
    case entrance.creature_id {
      Some(id) -> "Creature2 " <> int.to_string(id)
      None -> ""
    }
  }
  let read = [
    "kind", "position", "world_location_id", "world_id", "creature_id",
    "faction", "triggers",
  ]
  object(
    prefix: "entrances.",
    what:,
    read:,
    also_silent: silent_entrance,
    decoder: {
      use kind <- decode.field("kind", entrance_kind())
      use at <- decode.field("position", point())
      use location_id <- int_field("world_location_id")
      use world_id <- decode.field("world_id", decode.int)
      use creature_id <- int_field("creature_id")
      use faction_id <- int_field("faction")
      use triggers <- decode.optional_field(
        "triggers",
        [],
        decode.list(circle()),
      )
      use mark <- decode.field("provenance", mark())
      decode.success(
        #(
          Entrance(
            kind:,
            world_id:,
            creature_id:,
            location_id:,
            at:,
            faction_id:,
            triggers:,
            mark:,
          ),
          [],
        ),
      )
    },
  )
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
  use <- only(["position", "radius"])
  use at <- decode.field("position", point())
  use radius <- decode.field("radius", jabbithole_location.number())
  use mark <- decode.field("provenance", mark())
  decode.success(Circle(at:, radius:, mark:))
}

fn door() -> Decoder(Read(Door)) {
  let what = fn(door: Door) { "Creature2 " <> int.to_string(door.creature_id) }
  let read = [
    "creature_id", "opens_on_objective", "position", "yaw", "active_prop_id",
  ]
  object(prefix: "doors.", what:, read:, also_silent: [], decoder: {
    use creature_id <- decode.field("creature_id", decode.int)
    use name <- decode.field("name", decode.string)
    use opens_on <- int_field("opens_on_objective")
    use at <- decode.field("position", point())
    use yaw <- decode.field("yaw", jabbithole_location.number())
    use mark <- decode.field("provenance", mark())
    use prop <- decode.field("active_prop_id", decode.int)
    decode.success(
      #(Door(creature_id:, name:, opens_on:, at:, yaw:, mark:, prop:), []),
    )
  })
}

fn stand() -> Decoder(Read(Stand)) {
  let what = fn(stand: Stand) { stand.id }
  let read = [
    "id", "creature_id", "position", "yaw", "phase", "keep_height",
    "active_prop_id", "open", "faction1", "faction2",
  ]
  object(prefix: "spawns.", what:, read:, also_silent: silent_stand, decoder: {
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
    use faction1 <- int_field("faction1")
    use faction2 <- int_field("faction2")
    decode.success(
      #(
        Stand(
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
          faction_ids: option.values([faction1, faction2]),
        ),
        [],
      ),
    )
  })
}

fn encounter(prefix: String) -> Decoder(Read(Encounter)) {
  let what = fn(encounter: Encounter) { encounter.id }
  let read = ["id", "objective_id", "creature_id", "script"]
  object(prefix:, what:, read:, also_silent: silent_encounter, decoder: {
    use id <- decode.field("id", decode.string)
    use objective_id <- int_field("objective_id")
    use creature_id <- decode.field("creature_id", creature_id())
    use #(#(autos, abilities), missing) <- decode.optional_field(
      "script",
      #(#([], []), []),
      script(prefix),
    )
    decode.success(#(
      Encounter(id:, objective_id:, creature_id:, autos:, abilities:),
      list.map(missing, fn(one) { Missing(..one, what: id) }),
    ))
  })
}

/// The auto-attack spells and the timetable; the encounter names the missing lines.
fn script(prefix: String) -> Decoder(Read(#(List(Int), List(Ability)))) {
  let what = fn(_) { "" }
  let inner =
    object(
      prefix: prefix <> "script.encounter.",
      what:,
      read: ["auto_attack", "abilities"],
      also_silent: silent_script,
      decoder: {
        use #(autos, still) <- decode.optional_field(
          "auto_attack",
          #([], []),
          auto_spells(prefix <> "script.encounter.auto_attack"),
        )
        use #(abilities, missing) <- decode.optional_field(
          "abilities",
          #([], []),
          each(ability(prefix)),
        )
        decode.success(#(#(autos, abilities), list.append(still, missing)))
      },
    )
  object(
    prefix: prefix <> "script.",
    what:,
    read: ["encounter"],
    also_silent: silent_script,
    decoder: decode.optional_field(
      "encounter",
      #(#([], []), []),
      inner,
      decode.success,
    ),
  )
}

fn ability(prefix: String) -> Decoder(Read(Ability)) {
  object(
    prefix: prefix <> "abilities.",
    what: fn(_) { "" },
    read: ["spell4_id", "first_ms", "every_ms"],
    also_silent: [],
    decoder: {
      use spell4_id <- int_field("spell4_id")
      use first_ms <- decode.field("first_ms", decode.int)
      use every_ms <- decode.field("every_ms", decode.int)
      decode.success(#(Ability(spell4_id:, first_ms:, every_ms:), []))
    },
  )
}

/// The teleports of the `shiphand` block, by their phase, and every other entry of it as
/// missing. A teleport of a block with no mark is a guess.
fn shiphand() -> Decoder(Read(List(Teleport))) {
  use block <- decode.then(decode.dict(decode.string, decode.dynamic))
  use mark <- decode.optional_field("provenance", Guess, mark())
  use teleports <- decode.optional_field(
    "teleports",
    dict.new(),
    by_id(of: decode.int),
  )
  let others =
    dict.to_list(block)
    |> list.sort(fn(one, other) { string.compare(one.0, other.0) })
    |> list.flat_map(fn(entry) { shiphand_entries(entry.0, entry.1) })
  decode.success(#(
    dict.to_list(teleports)
      |> list.sort(fn(one, other) { int.compare(one.0, other.0) })
      |> list.map(fn(one) { Teleport(phase: one.0, location_id: one.1, mark:) }),
    others,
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

fn credit() -> Decoder(Read(Credit)) {
  let read = ["kill", "amounts", "activate", "interact"]
  object(
    prefix: "credit.",
    what: fn(_) { "" },
    read:,
    also_silent: [],
    decoder: {
      let uses = fn(name) {
        use ids <- decode.field(name, decode.list(decode.int))
        use amounts <- amounts()
        decode.success(#(Use(ids), unheld(amounts, listed: [])))
      }
      decode.one_of(kill_credit(), or: [uses("activate"), uses("interact")])
    },
  )
}

/// What a kill of each creature adds to the goal, where the file says.
fn amounts(next: fn(Dict(Int, Int)) -> Decoder(b)) -> Decoder(b) {
  decode.optional_field("amounts", dict.new(), by_id(of: decode.int), next)
}

/// An amount of a creature the goal's `kill` does not list has no home. The goal names
/// the line.
fn unheld(amounts: Dict(Int, Int), listed listed: List(Int)) -> List(Missing) {
  case list.all(dict.keys(amounts), list.contains(listed, _)) {
    True -> []
    False -> [Missing("credit.amounts", "")]
  }
}

/// A `kill`, with its `amounts` where it has them: one they leave out adds 1 (bezgelor's
/// rule).
fn kill_credit() -> Decoder(#(Credit, List(Missing))) {
  use kill <- decode.field("kill", decode.list(decode.int))
  use amounts <- amounts()
  let credit = case dict.is_empty(amounts) {
    True -> Kill(kill)
    False ->
      WeighedKill(
        list.map(kill, fn(id) {
          #(id, dict.get(amounts, id) |> result.unwrap(1))
        }),
      )
  }
  decode.success(#(credit, unheld(amounts, listed: kill)))
}

fn trigger() -> Decoder(#(Int, Trigger)) {
  use <- only(["phase", "on"])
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

/// An object keyed by ids.
fn by_id(of value: Decoder(a)) -> Decoder(Dict(Int, a)) {
  let key = {
    use word <- decode.then(decode.string)
    case int.parse(word) {
      Ok(id) -> decode.success(id)
      Error(Nil) -> decode.failure(0, "an id")
    }
  }
  decode.dict(key, value)
}

fn event_decoder() -> Decoder(Event) {
  let what = fn(event: Event) { "event " <> int.to_string(event.id) }
  let read = [
    "id", "sequence", "bonus", "credit", "counts", "enter", "enter_zones",
    "locations", "centers", "radii", "phase_on", "early_kills", "thresholds",
  ]
  object(prefix: "event.", what:, read:, also_silent: ["scope"], decoder: {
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
      by_id(of: credit()),
    )
    use counts <- decode.optional_field(
      "counts",
      dict.new(),
      by_id(of: decode.int),
    )
    use enter <- ids("enter")
    use enter_zones <- decode.optional_field(
      "enter_zones",
      dict.new(),
      by_id(of: decode.int),
    )
    use locations <- decode.optional_field(
      "locations",
      dict.new(),
      by_id(of: decode.int),
    )
    use centers <- decode.optional_field(
      "centers",
      dict.new(),
      by_id(of: point()),
    )
    use radii <- decode.optional_field(
      "radii",
      dict.new(),
      by_id(of: jabbithole_location.number()),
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
    decode.success(#(
      Event(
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
        missing: [],
      ),
      missing,
    ))
  })
  |> decode.map(fn(read) { Event(..read.0, missing: read.1) })
}
