//// The look record's pure functions (`genesis_prime/platform/health/look`): the look the maps'
//// answers make, its one framed line and the way back. The dashboard is a development tool, so
//// the client has no say: expected values come from the registry's and the map's own contracts
//// (`registry.running`, `service` and `map/message`) and from the health report's frame, each
//// named in the test.

import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/health/look.{
  type Look, type MapEntry, type Outcome, type Player, type Spawn, Answered,
  EndedBeforeAnswer, Failed, Live, Look, MapEntry, NotAnswering, Player,
  Releasing, Respawning, Retiring, Spawn, Totals, WaitingForRestart,
}
import genesis_prime/platform/health/report.{Counts, Report}
import gleam/dict.{type Dict}
import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import qcheck
import support/number_support
import tools/owned_test

/// A player in the zone 6009 of a world, at a point.
fn player(number: Int, rank: Int, x: Float, y: Float, z: Float) -> Player {
  Player(number:, rank:, zone: 6009, x:, y:, z:)
}

/// A spawn in the zone 6009 of a world, at a point, in a state.
fn spawn(
  id: Int,
  x: Float,
  y: Float,
  z: Float,
  state: look.SpawnState,
) -> Spawn {
  Spawn(id:, zone: 6009, x:, y:, z:, state:)
}

/// A map of the world 3460 that answered with nothing in it.
fn an_empty_answer() -> MapEntry {
  MapEntry(
    map: MapId(world_id: 3460, instance: 1),
    outcome: Answered(incarnation: 4, players: [], spawns: []),
  )
}

/// Two maps that answered: 3 players and 4 spawns between them.
fn two_answers() -> List(MapEntry) {
  [
    MapEntry(
      map: MapId(world_id: 3460, instance: 1),
      outcome: Answered(
        incarnation: 7,
        players: [
          player(1, 1, 4605.65, -7.571, 494.996),
          player(2, 3, 4610.5, -7.0, 490.25),
        ],
        spawns: [
          spawn(101, 4600.0, -7.5, 480.0, Live),
          spawn(102, 4620.25, -8.0, 470.5, Respawning),
          spawn(103, 4630.0, -9.5, 460.75, Failed),
        ],
      ),
    ),
    MapEntry(
      map: MapId(world_id: 51, instance: 0),
      outcome: Answered(
        incarnation: 3,
        players: [player(1, 2, 10.5, 20.5, 30.5)],
        spawns: [spawn(900, 11.0, 21.0, 31.0, Retiring)],
      ),
    ),
  ]
}

/// The same ids in the order a `Dict` of them lists them: the order of their hashes, which is
/// not the order of their values once a `Dict` holds more than 32 keys, as a map holds its spawns.
fn a_hundred_ids_in_hash_order(first: Int) -> List(Int) {
  dict.keys(
    dict.from_list(
      list.map(number_support.counting(from: first, count: 100), fn(id) {
        #(id, Nil)
      }),
    ),
  )
}

/// The spawn of an id: a place that is its own and a state that alternates, so a spawn moved
/// without its place or its state is told from one moved whole.
fn spawn_of(id: Int) -> Spawn {
  spawn(id, int.to_float(id), 20.5, 30.5, case id % 2 {
    0 -> Live
    _ -> Failed
  })
}

/// The spawns of the one map that answered with `given`, as a look assembles them.
fn spawns_after(given: List(Spawn)) -> List(Spawn) {
  let assert Some([MapEntry(outcome: Answered(spawns:, ..), ..)]) =
    look_of(
      Ok([
        MapEntry(
          map: MapId(world_id: 3460, instance: 1),
          outcome: Answered(incarnation: 1, players: [], spawns: given),
        ),
      ]),
    ).maps
    as "the one map answered"
  spawns
}

/// A look of the listing, with fixed counters and times.
fn look_of(listing: Result(List(MapEntry), Nil)) -> Look {
  look.assemble(
    seq: 12,
    generation: 2,
    began_ms: 61_000,
    ended_ms: 61_042,
    listing:,
  )
}

/// The JSON text inside a look's record.
fn json_of(look: Look) -> String {
  let assert Ok(json) = report.unframe(look.encode(look))
    as "a look encodes to one whole record"
  json
}

/// The `maps` of a look's JSON: none for null, else each map's object as its keys and values.
fn map_objects(json_text: String) -> Option(List(Dict(String, Dynamic))) {
  let assert Ok(objects) =
    json.parse(json_text, {
      use objects <- decode.field(
        "maps",
        decode.optional(decode.list(decode.dict(decode.string, decode.dynamic))),
      )
      decode.success(objects)
    })
    as "the look's text has a maps field that is null or a list of objects"
  objects
}

/// The word an object of the `maps` list gives as its outcome.
fn outcome_word(object: Dict(String, Dynamic)) -> String {
  let assert Ok(found) = dict.get(object, "outcome")
    as "every map object has an outcome"
  let assert Ok(word) = decode.run(found, decode.string)
    as "the outcome is a word"
  word
}

fn float_between() -> qcheck.Generator(Float) {
  qcheck.bounded_float(from: -30_000.0, to: 30_000.0)
}

fn player_generator() -> qcheck.Generator(Player) {
  qcheck.map(
    qcheck.tuple6(
      qcheck.bounded_int(from: 1, to: 1000),
      qcheck.bounded_int(from: 1, to: 1000),
      qcheck.bounded_int(from: 1, to: 20_000),
      float_between(),
      float_between(),
      float_between(),
    ),
    fn(parts) {
      Player(
        number: parts.0,
        rank: parts.1,
        zone: parts.2,
        x: parts.3,
        y: parts.4,
        z: parts.5,
      )
    },
  )
}

fn state_generator() -> qcheck.Generator(look.SpawnState) {
  qcheck.from_generators(qcheck.return(Live), [
    qcheck.return(Retiring),
    qcheck.return(Respawning),
    qcheck.return(Releasing),
    qcheck.return(WaitingForRestart),
    qcheck.return(Failed),
  ])
}

fn spawn_generator() -> qcheck.Generator(Spawn) {
  qcheck.map(
    qcheck.tuple6(
      qcheck.bounded_int(from: -1000, to: 2_000_000_000),
      qcheck.bounded_int(from: 1, to: 20_000),
      float_between(),
      float_between(),
      float_between(),
      state_generator(),
    ),
    fn(parts) {
      Spawn(
        id: parts.0,
        zone: parts.1,
        x: parts.2,
        y: parts.3,
        z: parts.4,
        state: parts.5,
      )
    },
  )
}

fn outcome_generator() -> qcheck.Generator(Outcome) {
  let answered =
    qcheck.map(
      qcheck.tuple3(
        qcheck.bounded_int(from: 1, to: 1000),
        qcheck.list_from(player_generator()),
        qcheck.list_from(spawn_generator()),
      ),
      fn(parts) {
        Answered(incarnation: parts.0, players: parts.1, spawns: parts.2)
      },
    )
  qcheck.from_generators(answered, [
    qcheck.return(NotAnswering),
    qcheck.return(EndedBeforeAnswer),
  ])
}

fn entries_generator() -> qcheck.Generator(List(MapEntry)) {
  qcheck.list_from(
    qcheck.map2(
      qcheck.tuple2(
        qcheck.bounded_int(from: 1, to: 10_000),
        qcheck.bounded_int(from: 0, to: 5),
      ),
      outcome_generator(),
      fn(ids, outcome) {
        MapEntry(map: MapId(world_id: ids.0, instance: ids.1), outcome:)
      },
    ),
  )
}

// ── The listing ─────────────────────────────────────────────────────────────

/// Source: `registry.running` (`registry.gleam:228-240`): `Error(Nil)` says Maps is missing or
/// gave no answer by the deadline, "never an empty list, which says no map runs". The two are
/// two different looks, so a page that reads one never shows the other's meaning.
pub fn a_listing_that_failed_is_a_look_whose_maps_are_not_listed_and_an_empty_listing_is_a_look_of_no_maps_test() -> Nil {
  use <- owned_test.run(30_000)
  let not_listed = look_of(Error(Nil))
  let no_maps = look_of(Ok([]))

  assert not_listed.maps == None
    as "a failed listing leaves the maps not listed"
  assert no_maps.maps == Some([]) as "an empty listing is a look of no maps"
  assert map_objects(json_of(not_listed)) == None
    as "not listed encodes as null"
  assert map_objects(json_of(no_maps)) == Some([])
    as "no maps encodes as an empty list"
  assert look.encode(not_listed) != look.encode(no_maps)
    as "the two records differ"
  assert look.decode(look.encode(not_listed)) == Ok(not_listed)
    as "not listed survives the round trip as not listed"
  assert look.decode(look.encode(no_maps)) == Ok(no_maps)
    as "no maps survives the round trip as no maps"
  Nil
}

// ── The outcomes ────────────────────────────────────────────────────────────

/// Source: `service.gleam:125-139` (the asker's monitor gives `EndedBeforeAnswer`) and
/// `registry.gleam:278-300` (`NoReply` is a late answer): a map that answered, a map that did
/// not answer by the deadline and a map that ended before it answered are three outcomes.
pub fn an_answer_a_failure_and_an_ended_map_are_three_outcomes_each_with_its_own_word_in_the_record_test() -> Nil {
  use <- owned_test.run(30_000)
  let look =
    look_of(
      Ok([
        an_empty_answer(),
        MapEntry(map: MapId(world_id: 3460, instance: 2), outcome: NotAnswering),
        MapEntry(
          map: MapId(world_id: 51, instance: 0),
          outcome: EndedBeforeAnswer,
        ),
      ]),
    )
  let assert Some(objects) = map_objects(json_of(look)) as "the maps are listed"
  assert list.map(objects, outcome_word)
    == ["answered", "not_answering", "ended"]
    as "each outcome has its own word, in the order of the listing"
  assert look.decode(look.encode(look)) == Ok(look)
    as "the three outcomes survive the round trip"
  Nil
}

/// Source: the step's Scope ("a map that did not answer or ended carries no players and no
/// spawns, never empty lists") and the report's null convention (`report.gleam:67-77`: an
/// unknown is null or absent, never a made-up zero).
pub fn a_map_that_is_not_answered_never_shows_players_or_spawns_not_even_empty_lists_test() -> Nil {
  use <- owned_test.run(60_000)
  let answered_empty = look_of(Ok([an_empty_answer()]))
  let assert Some([control]) = map_objects(json_of(answered_empty))
    as "one map object"
  assert dict.has_key(control, "players") && dict.has_key(control, "spawns")
    as "control: an answered map with nothing in it still has both lists, empty"

  qcheck.given(entries_generator(), fn(entries) {
    let look = look_of(Ok(entries))
    let assert Some(objects) = map_objects(json_of(look))
      as "the maps are listed"
    assert look.decode(look.encode(look)) == Ok(look)
      as "any listing survives the round trip"
    assert list.length(objects) == list.length(entries)
      as "one object for each listed map"
    list.each(list.zip(entries, objects), fn(pair) {
      let #(entry, object) = pair
      case entry.outcome {
        Answered(..) -> {
          assert dict.has_key(object, "players")
            && dict.has_key(object, "spawns")
            as "an answered map has its players and spawns"
          Nil
        }
        NotAnswering | EndedBeforeAnswer -> {
          assert !dict.has_key(object, "players")
            && !dict.has_key(object, "spawns")
            as "a map not answered has neither key, not even an empty list"
          Nil
        }
      }
    })
  })
}

// ── The record ──────────────────────────────────────────────────────────────

/// Source: `message.gleam:392-432` (`MapLook`, `PlayerLook`, `SpawnLook`: the six state words
/// of a spawn that is not dormant) and the frame (`report.gleam:169-190`): the checksum, a
/// space, the JSON and one newline. Four spawns hold four of the six words, so the other two
/// are in the table below it, one look for each word.
pub fn a_look_with_every_field_set_encodes_and_decodes_to_itself_and_is_one_framed_line_test() -> Nil {
  use <- owned_test.run(30_000)
  let look = look_of(Ok(two_answers()))
  let text = look.encode(look)

  assert look.seq == 12 && look.generation == 2
  assert look.began_ms == 61_000
    && look.ended_ms == 61_042
    && look.took_ms == 42
  assert look.totals
    == Totals(players: 3, spawns: 4, answered: 2, not_answering: 0, ended: 0)
    as "the totals are 3 players and 4 spawns in 2 answered maps"
  assert string.ends_with(text, "\n")
    && !string.contains(string.drop_end(text, 1), "\n")
    as "the record is one line with one final newline"
  assert result.is_ok(report.unframe(text))
    as "the line is a whole framed record"
  assert look.decode(text) == Ok(look)
    as "the look decodes to itself, every field and every place"

  list.each(
    [
      #(Live, "live"),
      #(Retiring, "retiring"),
      #(Respawning, "respawning"),
      #(Releasing, "releasing"),
      #(WaitingForRestart, "waiting_for_restart"),
      #(Failed, "failed"),
    ],
    fn(row) {
      let #(state, word) = row
      let one =
        look_of(
          Ok([
            MapEntry(
              map: MapId(world_id: 3460, instance: 1),
              outcome: Answered(incarnation: 1, players: [], spawns: [
                spawn(1, 1.0, 2.0, 3.0, state),
              ]),
            ),
          ]),
        )
      let assert Ok(words) =
        json.parse(
          json_of(one),
          decode.at(
            ["maps"],
            decode.list(decode.at(
              ["spawns"],
              decode.list(decode.at(["state"], decode.string)),
            )),
          ),
        )
        as "the state of each spawn is a word"
      assert words == [[word]] as "the state has its word in the record"
      assert look.decode(look.encode(one)) == Ok(one)
        as "the state survives the round trip"
    },
  )
}

/// Source: the frame (`report.gleam:169-200`): the text must be exactly one record whose
/// checksum matches its JSON; a reader that gets a cut file (the sampler's in-place write
/// leaves one) reads none.
pub fn a_cut_empty_doubled_or_trailing_text_and_a_bad_checksum_are_no_look_test() -> Nil {
  use <- owned_test.run(30_000)
  let look = look_of(Ok(two_answers()))
  let text = look.encode(look)
  let flipped = case string.first(text) {
    Ok("0") -> "1" <> string.drop_start(text, 1)
    _ -> "0" <> string.drop_start(text, 1)
  }
  assert look.decode(text) == Ok(look) as "control: the whole record decodes"

  list.each(
    [
      #("cut", string.slice(text, 0, string.length(text) / 2)),
      #("cut before the newline", string.drop_end(text, 1)),
      #("empty", ""),
      #("two records", text <> text),
      #("a record and trailing text", text <> "x"),
      #("one flipped checksum digit", flipped),
    ],
    fn(row) {
      assert look.decode(row.1) == Error(Nil) as { row.0 <> " is no look" }
    },
  )
}

/// Source: the versioned decoder (`report.gleam:131-135`): a record of another version is no
/// record of this one. A look and a health report are two files with their own versions, and
/// neither reads as the other.
pub fn a_record_of_another_version_and_a_health_report_are_no_look_and_a_look_is_no_health_report_test() -> Nil {
  use <- owned_test.run(30_000)
  let look = look_of(Ok(two_answers()))
  let json = json_of(look)
  let later = string.replace(json, "\"v\":1", "\"v\":2")
  assert later != json as "control: the version is in the text as v:1"
  assert look.version == 1
  assert look.decode(look.encode(look)) == Ok(look)
    as "control: this version decodes"
  assert look.decode(report.frame(later)) == Error(Nil)
    as "the version plus one is no look, though its checksum is right"

  let health =
    report.frame(
      report.encode(Report(
        generation: 2,
        seq: 12,
        uptime_ms: 61_000,
        busy_share: Some(0.25),
        memory_bytes: 93_211_234,
        processes: 412,
        log: Some(Counts(warning: 3, error: 1, critical_or_worse: 0)),
        tree: None,
      )),
    )
  assert report.latest(health) != None as "control: the health text is a report"
  assert look.decode(health) == Error(Nil) as "a health report is no look"
  assert report.latest(look.encode(look)) == None
    as "a look is no health report"
}

/// Source: step disposition 3 (the record carries when its collection began and ended on the
/// node's uptime clock, the clock of the health report's `uptime_ms`, `sampler.gleam:83`; the
/// age of the data is the collection's end). A clock that goes back is no collection.
pub fn the_time_a_collection_took_is_its_end_minus_its_start_and_a_record_that_ends_before_it_began_is_no_look_test() -> Nil {
  use <- owned_test.run(30_000)
  list.each([#(0, 0), #(61_000, 61_042), #(5, 2005)], fn(row) {
    let #(began, ended) = row
    let look =
      look.assemble(
        seq: 1,
        generation: 1,
        began_ms: began,
        ended_ms: ended,
        listing: Ok([]),
      )
    assert look.took_ms == ended - began
      as "the time taken is the end minus the start"
  })

  let made = look_of(Ok([]))
  assert look.decode(look.encode(
      Look(..made, began_ms: 400, ended_ms: 500, took_ms: 100),
    ))
    == Ok(Look(..made, began_ms: 400, ended_ms: 500, took_ms: 100))
    as "control: a text whose end is after its start decodes"
  assert look.decode(look.encode(
      Look(..made, began_ms: 500, ended_ms: 400, took_ms: -100),
    ))
    == Error(Nil)
    as "a text that ends before it began is no look"
  assert look.decode(look.encode(
      Look(..made, began_ms: 400, ended_ms: 500, took_ms: 7),
    ))
    == Error(Nil)
    as "a text whose time taken is not its end minus its start is no look"
}

/// Source: the totals' definition (`look.gleam`, `Totals`: the sums over the answered maps, and
/// the three outcome counts add to the maps listed): a record whose totals are not those sums
/// is no look, whichever count is wrong.
pub fn a_record_whose_totals_are_not_the_sums_of_its_maps_is_no_look_test() -> Nil {
  use <- owned_test.run(30_000)
  let made = look_of(Ok(two_answers()))
  assert look.decode(look.encode(made)) == Ok(made)
    as "control: the totals of the assembled look are the sums"
  list.each(
    [
      #("players", Totals(..made.totals, players: made.totals.players + 1)),
      #("spawns", Totals(..made.totals, spawns: made.totals.spawns + 1)),
      #("answered", Totals(..made.totals, answered: made.totals.answered + 1)),
      #(
        "not answering",
        Totals(..made.totals, not_answering: made.totals.not_answering + 1),
      ),
      #("ended", Totals(..made.totals, ended: made.totals.ended + 1)),
    ],
    fn(row) {
      assert look.decode(look.encode(Look(..made, totals: row.1))) == Error(Nil)
        as { "a record with the wrong " <> row.0 <> " total is no look" }
    },
  )
}

// ── The order of the spawns ─────────────────────────────────────────────────

/// Source: the order the look file had when the map sorted its spawns by id, which the file keeps
/// so that it is the same on every run (the map no longer sorts): the spawns of each answered map
/// are in ascending order of their ids, whatever order the map answered in. A player's order is
/// the map's (`unit_address.compare`) and a map that did not answer holds no spawn, so the
/// assembling changes neither.
pub fn a_look_gives_the_spawns_of_each_answered_map_in_the_order_of_their_ids_and_leaves_the_players_and_the_other_outcomes_as_they_came_test() -> Nil {
  use <- owned_test.run(30_000)
  let first_ids = number_support.counting(from: 1, count: 100)
  let second_ids = number_support.counting(from: 1001, count: 100)
  assert a_hundred_ids_in_hash_order(1) != first_ids
    && a_hundred_ids_in_hash_order(1001) != second_ids
    as "control: the hash order of each hundred ids is not the order of the ids"
  let players = [
    player(1, 5, 10.5, 20.5, 30.5),
    player(2, 2, 11.5, 21.5, 31.5),
  ]
  let first = MapId(world_id: 3460, instance: 1)
  let second = MapId(world_id: 51, instance: 0)
  let silent =
    MapEntry(map: MapId(world_id: 3460, instance: 2), outcome: NotAnswering)
  let ended =
    MapEntry(map: MapId(world_id: 51, instance: 1), outcome: EndedBeforeAnswer)
  let made =
    look_of(
      Ok([
        MapEntry(
          map: first,
          outcome: Answered(
            incarnation: 7,
            players:,
            spawns: list.map(a_hundred_ids_in_hash_order(1), spawn_of),
          ),
        ),
        silent,
        MapEntry(
          map: second,
          outcome: Answered(
            incarnation: 3,
            players:,
            spawns: list.map(a_hundred_ids_in_hash_order(1001), spawn_of),
          ),
        ),
        ended,
      ]),
    )
  assert made.maps
    == Some([
      MapEntry(
        map: first,
        outcome: Answered(
          incarnation: 7,
          players:,
          spawns: list.map(first_ids, spawn_of),
        ),
      ),
      silent,
      MapEntry(
        map: second,
        outcome: Answered(
          incarnation: 3,
          players:,
          spawns: list.map(second_ids, spawn_of),
        ),
      ),
      ended,
    ])
    as "each answered map lists its hundred spawns whole in ascending order of their ids; its players (rank 5 then 2), the order of the maps and the two maps that did not answer are as they came"
  assert look.decode(look.encode(made)) == Ok(made)
    as "the ordered look survives the round trip"

  list.each(
    [
      #([], [], "a map with no spawn stays with none"),
      #([7], [7], "a map with one spawn stays with one"),
      #([1, 2, 3, 4, 5, 6], [1, 2, 3, 4, 5, 6], "a list in order stays whole"),
      #([3, 1, 2], [1, 2, 3], "a short list in another order is put in order"),
    ],
    fn(row) {
      let #(given, expected, reason) = row
      assert spawns_after(list.map(given, spawn_of))
        == list.map(expected, spawn_of)
        as reason
    },
  )
}

// ── The totals ──────────────────────────────────────────────────────────────

/// Source: the population statement of the step (look players are every player in an answered
/// map, walkers included, `map.gleam:1262-1270`; look spawns are the non-dormant spawns,
/// `message.gleam:396, :414`): the totals count those two and nothing else, and a map that did
/// not answer counts once, as what it was, and adds no player and no spawn.
pub fn the_totals_count_the_players_and_spawns_of_answered_maps_only_and_count_each_unanswered_map_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let mixed =
    list.append(two_answers(), [
      MapEntry(map: MapId(world_id: 3460, instance: 2), outcome: NotAnswering),
      MapEntry(
        map: MapId(world_id: 51, instance: 1),
        outcome: EndedBeforeAnswer,
      ),
      MapEntry(
        map: MapId(world_id: 51, instance: 2),
        outcome: EndedBeforeAnswer,
      ),
    ])
  assert look_of(Ok(mixed)).totals
    == Totals(players: 3, spawns: 4, answered: 2, not_answering: 1, ended: 2)
    as "the unanswered maps add to their own counts and to no player or spawn"
  assert look_of(Error(Nil)).totals
    == Totals(players: 0, spawns: 0, answered: 0, not_answering: 0, ended: 0)
    as "a listing that failed has no map to count"

  qcheck.given(entries_generator(), fn(entries) {
    let totals = look_of(Ok(entries)).totals
    let held = fn(of: fn(List(Player), List(Spawn)) -> Int) {
      list.fold(entries, 0, fn(sum, entry) {
        case entry.outcome {
          Answered(players:, spawns:, ..) -> sum + of(players, spawns)
          NotAnswering | EndedBeforeAnswer -> sum
        }
      })
    }
    assert totals.players == held(fn(players, _) { list.length(players) })
      as "the players are the sum over the answered maps"
    assert totals.spawns == held(fn(_, spawns) { list.length(spawns) })
      as "the spawns are the sum over the answered maps"
    assert totals.answered + totals.not_answering + totals.ended
      == list.length(entries)
      as "each listed map is counted once, as what it was"
    assert totals.not_answering
      == list.count(entries, fn(entry) { entry.outcome == NotAnswering })
    assert totals.ended
      == list.count(entries, fn(entry) { entry.outcome == EndedBeforeAnswer })
  })
}
