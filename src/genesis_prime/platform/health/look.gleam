//// The look record: what the running maps hold of their players and spawns, as a value, its
//// one framed line and the way back. The play server writes it to a file that the read-only
//// dashboard on the host reads. Nothing here reads the clock or the disk.
////
//// ```
//// the registry's list ─┐
//// each map's answer   ─┴─▶ assemble ─▶ Look ─▶ encode ─▶ one framed line ─▶ look_file.write
////                                        ▲                                       │
////                                        └────────── decode ◀── the file's text ◀┘
//// ```
////
//// - The frame is the health report's (`report.frame`, `report.unframe`): a checksum, a space,
////   the JSON and one newline. A text that is not exactly one whole record, or is a record of
////   another version, is no look.
//// - The look has its own player and spawn types, not the map's `PlayerLook` and `SpawnLook`:
////   the platform level may not import the map's message module. The caller turns the map's
////   answer into these.
//// - No player name is in the look. A map that did not answer, or ended, carries no players
////   and no spawns, and its JSON object has no `players` or `spawns` key at all.
//// - The spawns of each answered map are in ascending order of their ids, whatever order the map
////   gave them in: `assemble` puts them in order, so the file is the same on every run and the
////   map does no sorting for it. `decode` does not check the order.

import genesis_prime/data/gap
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/health/report
import gleam/dynamic/decode
import gleam/int
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option}
import gleam/result

/// The look's version: a record of another version is no look.
pub const version = 1

/// One look: when its collection began and ended, the maps the registry listed and how each
/// answered, and the totals of those.
pub type Look {
  Look(
    /// The number of this look since the looker started, counted from 1.
    seq: Int,
    /// Which run of the looker wrote it: a restarted looker counts `seq` from 1 again.
    generation: Int,
    /// The node's uptime in milliseconds when the collection began.
    began_ms: Int,
    /// The node's uptime in milliseconds when the collection ended. The age of the data is
    /// this against the same node's uptime, so a reader on the host needs the uptime of the
    /// next health record to say how old a look is.
    ended_ms: Int,
    /// `ended_ms - began_ms`.
    took_ms: Int,
    /// The maps that ran, in the order of their ids; none when the registry gave no list
    /// (Maps was missing or late), and an empty list when no map runs. A zone with no running
    /// map has no entry: a map starts when a player joins.
    maps: Option(List(MapEntry)),
    totals: Totals,
  )
}

/// One running map and what it said to the look.
pub type MapEntry {
  MapEntry(map: MapId, outcome: Outcome)
}

/// How a map took the look.
pub type Outcome {
  /// The map answered: which run it is, each player in it (walkers included, in the order the
  /// map gave them) and each of its spawns that is not dormant (in ascending order of their ids
  /// once assembled).
  Answered(incarnation: Int, players: List(Player), spawns: List(Spawn))
  /// The map did not answer by the deadline, or answered late, and its late answer was dropped.
  NotAnswering
  /// The map ended before it answered.
  EndedBeforeAnswer
}

/// One player in an answered map: the number the map issued its unit and the rank of the
/// connection it was issued for, and where it stands. The look carries a zone and a position
/// and no facing, so a page cannot draw which way a player faces.
pub type Player {
  Player(number: Int, rank: Int, zone: Int, x: Float, y: Float, z: Float)
}

/// One spawn of an answered map that is not dormant: its id, the place it is at home and what
/// its creature is doing. The place is the spawn's own, not where the creature stands, and it
/// has no facing.
pub type Spawn {
  Spawn(id: Int, zone: Int, x: Float, y: Float, z: Float, state: SpawnState)
}

/// What a spawn's creature is doing, one word for each state the map keeps for a spawn that is
/// not dormant.
pub type SpawnState {
  Live
  Retiring
  Respawning
  Releasing
  WaitingForRestart
  Failed
}

/// What the answered maps hold, and how many maps took each outcome. The players and spawns are
/// the sums over the answered maps; the three counts add to the maps listed.
pub type Totals {
  Totals(
    players: Int,
    spawns: Int,
    answered: Int,
    not_answering: Int,
    ended: Int,
  )
}

/// The look of one collection: the listing is `Error(Nil)` when the registry gave no list. The
/// spawns of each answered map are put in ascending order of their ids; the players, the order of
/// the maps and the maps that did not answer are as given.
pub fn assemble(
  seq seq: Int,
  generation generation: Int,
  began_ms began_ms: Int,
  ended_ms ended_ms: Int,
  listing listing: Result(List(MapEntry), Nil),
) -> Look {
  let maps =
    option.from_result(listing)
    |> option.map(list.map(_, with_spawns_in_order))
  Look(
    seq:,
    generation:,
    began_ms:,
    ended_ms:,
    took_ms: ended_ms - began_ms,
    maps:,
    totals: totals_of(option.unwrap(maps, [])),
  )
}

/// The entry with the spawns of an answered map in ascending order of their ids; an entry of a map
/// that did not answer as it is.
fn with_spawns_in_order(entry: MapEntry) -> MapEntry {
  case entry.outcome {
    Answered(incarnation:, players:, spawns:) ->
      MapEntry(
        ..entry,
        outcome: Answered(
          incarnation:,
          players:,
          spawns: list.sort(spawns, fn(first, second) {
            int.compare(first.id, second.id)
          }),
        ),
      )
    NotAnswering | EndedBeforeAnswer -> entry
  }
}

/// The totals of the maps: a map that did not answer counts once, as what it was, and adds no
/// player and no spawn.
fn totals_of(maps: List(MapEntry)) -> Totals {
  list.fold(
    maps,
    Totals(players: 0, spawns: 0, answered: 0, not_answering: 0, ended: 0),
    fn(totals, entry) {
      case entry.outcome {
        Answered(players:, spawns:, ..) ->
          Totals(
            ..totals,
            players: totals.players + list.length(players),
            spawns: totals.spawns + list.length(spawns),
            answered: totals.answered + 1,
          )
        NotAnswering ->
          Totals(..totals, not_answering: totals.not_answering + 1)
        EndedBeforeAnswer -> Totals(..totals, ended: totals.ended + 1)
      }
    },
  )
}

/// The record that holds the look: its checksum, a space, its JSON and a newline.
pub fn encode(look: Look) -> String {
  json.object([
    #("v", json.int(version)),
    #("seq", json.int(look.seq)),
    #("generation", json.int(look.generation)),
    #("began_ms", json.int(look.began_ms)),
    #("ended_ms", json.int(look.ended_ms)),
    #("took_ms", json.int(look.took_ms)),
    #("maps", json.nullable(look.maps, json.array(_, entry_json))),
    #("totals", totals_json(look.totals)),
  ])
  |> json.to_string
  |> report.frame
}

fn totals_json(totals: Totals) -> Json {
  json.object([
    #("players", json.int(totals.players)),
    #("spawns", json.int(totals.spawns)),
    #("answered", json.int(totals.answered)),
    #("not_answering", json.int(totals.not_answering)),
    #("ended", json.int(totals.ended)),
  ])
}

fn entry_json(entry: MapEntry) -> Json {
  let map = [
    #("world", json.int(entry.map.world_id)),
    #("instance", json.int(entry.map.instance)),
  ]
  json.object(case entry.outcome {
    Answered(incarnation:, players:, spawns:) ->
      list.append(map, [
        #("outcome", json.string("answered")),
        #("incarnation", json.int(incarnation)),
        #("players", json.array(players, player_json)),
        #("spawns", json.array(spawns, spawn_json)),
      ])
    NotAnswering ->
      list.append(map, [#("outcome", json.string("not_answering"))])
    EndedBeforeAnswer -> list.append(map, [#("outcome", json.string("ended"))])
  })
}

fn player_json(player: Player) -> Json {
  json.object([
    #("number", json.int(player.number)),
    #("rank", json.int(player.rank)),
    #("zone", json.int(player.zone)),
    #("x", json.float(player.x)),
    #("y", json.float(player.y)),
    #("z", json.float(player.z)),
  ])
}

fn spawn_json(spawn: Spawn) -> Json {
  json.object([
    #("id", json.int(spawn.id)),
    #("zone", json.int(spawn.zone)),
    #("x", json.float(spawn.x)),
    #("y", json.float(spawn.y)),
    #("z", json.float(spawn.z)),
    #("state", json.string(state_word(spawn.state))),
  ])
}

/// The word a spawn's state has in the record.
fn state_word(state: SpawnState) -> String {
  case state {
    Live -> "live"
    Retiring -> "retiring"
    Respawning -> "respawning"
    Releasing -> "releasing"
    WaitingForRestart -> "waiting_for_restart"
    Failed -> "failed"
  }
}

fn state_decoder() -> decode.Decoder(SpawnState) {
  decode.then(decode.string, fn(word) {
    case word {
      "live" -> decode.success(Live)
      "retiring" -> decode.success(Retiring)
      "respawning" -> decode.success(Respawning)
      "releasing" -> decode.success(Releasing)
      "waiting_for_restart" -> decode.success(WaitingForRestart)
      "failed" -> decode.success(Failed)
      _ -> decode.failure(Live, "a spawn state the record names")
    }
  })
}

fn player_decoder() -> decode.Decoder(Player) {
  use number <- decode.field("number", decode.int)
  use rank <- decode.field("rank", decode.int)
  use zone <- decode.field("zone", decode.int)
  use x <- decode.field("x", decode.float)
  use y <- decode.field("y", decode.float)
  use z <- decode.field("z", decode.float)
  decode.success(Player(number:, rank:, zone:, x:, y:, z:))
}

fn spawn_decoder() -> decode.Decoder(Spawn) {
  use id <- decode.field("id", decode.int)
  use zone <- decode.field("zone", decode.int)
  use x <- decode.field("x", decode.float)
  use y <- decode.field("y", decode.float)
  use z <- decode.field("z", decode.float)
  use state <- decode.field("state", state_decoder())
  decode.success(Spawn(id:, zone:, x:, y:, z:, state:))
}

/// The outcome a word names: only `answered` has the rest of the fields.
fn outcome_decoder(word: String) -> decode.Decoder(Outcome) {
  case word {
    "answered" -> {
      use incarnation <- decode.field("incarnation", decode.int)
      use players <- decode.field("players", decode.list(player_decoder()))
      use spawns <- decode.field("spawns", decode.list(spawn_decoder()))
      decode.success(Answered(incarnation:, players:, spawns:))
    }
    "not_answering" -> decode.success(NotAnswering)
    "ended" -> decode.success(EndedBeforeAnswer)
    _ -> decode.failure(NotAnswering, "an outcome the record names")
  }
}

fn entry_decoder() -> decode.Decoder(MapEntry) {
  use world_id <- decode.field("world", decode.int)
  use instance <- decode.field("instance", decode.int)
  use word <- decode.field("outcome", decode.string)
  use outcome <- decode.then(outcome_decoder(word))
  decode.success(MapEntry(map: MapId(world_id:, instance:), outcome:))
}

fn totals_decoder() -> decode.Decoder(Totals) {
  use players <- decode.field("players", decode.int)
  use spawns <- decode.field("spawns", decode.int)
  use answered <- decode.field("answered", decode.int)
  use not_answering <- decode.field("not_answering", decode.int)
  use ended <- decode.field("ended", decode.int)
  decode.success(Totals(players:, spawns:, answered:, not_answering:, ended:))
}

/// The look and its version, as the JSON holds them.
fn versioned_decoder() -> decode.Decoder(#(Int, Look)) {
  use v <- decode.field("v", decode.int)
  use seq <- decode.field("seq", decode.int)
  use generation <- decode.field("generation", decode.int)
  use began_ms <- decode.field("began_ms", decode.int)
  use ended_ms <- decode.field("ended_ms", decode.int)
  use took_ms <- decode.field("took_ms", decode.int)
  use maps <- decode.field(
    "maps",
    decode.optional(decode.list(entry_decoder())),
  )
  use totals <- decode.field("totals", totals_decoder())
  decode.success(#(
    v,
    Look(seq:, generation:, began_ms:, ended_ms:, took_ms:, maps:, totals:),
  ))
}

/// The look the whole text of a file holds, or none: the text must be exactly one record whose
/// checksum matches its JSON, whose JSON is a look of this version, whose collection ended no
/// earlier than it began, in the time it says it took, and whose totals are the sums of the
/// maps it lists. A cut, empty, doubled or trailing-bytes text is none, and so is a health
/// report.
pub fn decode(text: String) -> Result(Look, Nil) {
  use json_text <- result.try(report.unframe(text))
  case json.parse(json_text, versioned_decoder()) {
    Ok(#(v, look)) if v == version ->
      case is_consistent(look) {
        True -> Ok(look)
        False -> Error(Nil)
      }
    _ -> Error(Nil)
  }
}

/// Whether the look's own numbers agree: the collection ended no earlier than it began, in the
/// time it says it took, and the totals are the sums of the maps listed.
fn is_consistent(look: Look) -> Bool {
  look.ended_ms >= look.began_ms
  && look.took_ms == look.ended_ms - look.began_ms
  && look.totals == totals_of(option.unwrap(look.maps, []))
}

/// What the look does not say, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Look file",
      missing: "where a creature stands: a creature's dot in the look is its spawn's home place, and no creature is asked for its own place",
    ),
    gap.Entry(
      area: "Look file",
      missing: "a zone with no running map: it has no entry in the look, since a map starts when a player joins",
    ),
    gap.Entry(
      area: "Look file",
      missing: "the age of a look: its end time is on the server's uptime clock, so a reader on the host needs the uptime of the next health record to say how old the look is",
    ),
    gap.Entry(
      area: "Look file",
      missing: "which way a player or a creature faces: the look holds a zone and a position for each and no facing",
    ),
  ]
}
