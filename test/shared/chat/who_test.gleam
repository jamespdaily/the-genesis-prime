//// The who rule (genesis_prime/shared/chat/who): a /who request, as the client's parser makes it
//// (`chat.who_terms`, `0x140646ff0`), filtered over the players it is given, dropped as the
//// client drops an entry (`opcode.0x95a`), cut to 50 rows and limited to 10 a window. The rule is
//// pure: the players and the clock come in as inputs, so no row waits and no process runs. The
//// zone rows are the client's (`fixture_tables.shared()`); a name is compared as
//// `shared/player/name_fold` folds it, which is how `character_name.fold` folds it.
////
//// Where the client does not say, a value is this project's own marked guess: the name and guild
//// terms match by containing the text, a bare word uses its first set field, the empty /who
//// lists the asker's top zone, an answer holds at most 50 rows by rising character id, and a
//// player may ask 10 times in 60 seconds. Each is marked in the rule where it is enforced.

import genesis_prime/data/message/friendship_presence
import genesis_prime/data/message/who_request.{type WhoRequest, WhoRequest}
import genesis_prime/data/message/who_term.{
  type WhoTerm, Class, Faction, Guild, Level, Path, Player, Race, Word, Zone,
}
import genesis_prime/data/message/who_term_class.{WhoTermClass}
import genesis_prime/data/message/who_term_faction.{WhoTermFaction}
import genesis_prime/data/message/who_term_guild.{WhoTermGuild}
import genesis_prime/data/message/who_term_level.{WhoTermLevel}
import genesis_prime/data/message/who_term_path.{WhoTermPath}
import genesis_prime/data/message/who_term_player.{WhoTermPlayer}
import genesis_prime/data/message/who_term_race.{WhoTermRace}
import genesis_prime/data/message/who_term_word.{type WhoTermWord, WhoTermWord}
import genesis_prime/data/message/who_term_zone.{WhoTermZone}
import genesis_prime/shared/chat/who.{
  type Answer, type WhoPlayer, Answer, WhoOk, WhoPartial, WhoPlayer,
  WhoUnderCooldown,
}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import qcheck
import support/fixture_tables
import support/number_support
import tools/owned_test

// The WorldZone rows the tests use, from the client's rows (WorldZone.tsv in the fixture): zone 13
// has parent 0; 463 and 455 have parent 13; 19 and 28 have parent 463; 20 and 21 have parent 455;
// 12 has parent 0, so it is another top zone.
const top_zone_a = 13

const mid_zone_b = 463

const mid_zone_c = 455

const child_of_b = 19

const other_child_of_b = 28

const child_of_c = 20

const unrelated_top_zone = 12

/// A player with the fields a row does not change: level 20, race 1, class 1, a woman, of faction
/// 166, a Soldier, in a child zone of 463, with no guild.
fn player(id id: Int) -> WhoPlayer {
  WhoPlayer(
    character_id: id,
    name: "Player " <> int.to_string(id),
    realm_name: "Realm",
    guild_name: None,
    level: 20,
    race_id: 1,
    class_id: 1,
    sex: 1,
    faction_id: 166,
    path: 0,
    world_zone_id: child_of_b,
    account_id: id,
    nickname: "",
    public_note: "",
    presence: friendship_presence.Available,
  )
}

/// The asker, who is never among the rows a test gives, in a child zone of 463.
fn asker() -> WhoPlayer {
  WhoPlayer(..player(id: 1000), name: "Asker Moe")
}

fn request(terms terms: List(WhoTerm)) -> WhoRequest {
  WhoRequest(terms:, group_values: [])
}

fn answer_of(
  request request: WhoRequest,
  players players: List(WhoPlayer),
) -> Answer {
  let assert Ok(answer) =
    who.answer(
      tables: fixture_tables.shared(),
      asker: asker(),
      request:,
      candidates: players,
    )
  answer
}

/// Whether the rule answers the request or refuses it, with the answer left out.
fn refusal_of(request request: WhoRequest) -> Result(Nil, who.Refused) {
  who.answer(
    tables: fixture_tables.shared(),
    asker: asker(),
    request:,
    candidates: [player(id: 1)],
  )
  |> result.map(fn(_) { Nil })
}

fn ids(answer answer: Answer) -> List(Int) {
  list.map(answer.rows, fn(row) { row.character_id })
}

fn race(id: Int) -> WhoTerm {
  Race(WhoTermRace(race_id: id))
}

fn class(id: Int) -> WhoTerm {
  Class(WhoTermClass(class_id: id))
}

fn path(id: Int) -> WhoTerm {
  Path(WhoTermPath(path: id))
}

fn zone(id: Int) -> WhoTerm {
  Zone(WhoTermZone(world_zone_id: id))
}

fn faction(id: Int) -> WhoTerm {
  Faction(WhoTermFaction(faction_id: id))
}

pub fn the_who_filter_picks_rows_by_each_term_test() -> Nil {
  use <- owned_test.run(5000)
  // Rows: the term, the players, the ids it lists, and why.
  let rows = [
    #(
      Level(WhoTermLevel(lowest: 10, top: 13)),
      list.map([9, 10, 11, 12, 13, 14], fn(level) {
        WhoPlayer(..player(id: level), level:)
      }),
      [10, 11, 12],
      "level 'N-M' sends M+1 as the top, which is exclusive (chat.who_terms): 10 to 12 match, 13 does not",
    ),
    #(
      Level(WhoTermLevel(lowest: 10, top: 11)),
      list.map([9, 10, 11], fn(level) { WhoPlayer(..player(id: level), level:) }),
      [10],
      "level 'N' alone sends N and N+1 (chat.who_terms): only N matches",
    ),
    #(
      race(5),
      [
        WhoPlayer(..player(id: 1), race_id: 4),
        WhoPlayer(..player(id: 2), race_id: 5),
        WhoPlayer(..player(id: 3), race_id: 6),
      ],
      [2],
      "a race term matches an equal race id only",
    ),
    #(
      class(3),
      [
        WhoPlayer(..player(id: 1), class_id: 3),
        WhoPlayer(..player(id: 2), class_id: 2),
      ],
      [1],
      "a class term matches an equal class id only",
    ),
    #(
      path(2),
      [
        WhoPlayer(..player(id: 1), path: 1),
        WhoPlayer(..player(id: 2), path: 2),
        WhoPlayer(..player(id: 3), path: 3),
      ],
      [2],
      "a path term matches an equal path only (0 Soldier, 1 Settler, 2 Scientist, 3 Explorer)",
    ),
    #(
      faction(166),
      [
        WhoPlayer(..player(id: 1), faction_id: 166),
        WhoPlayer(..player(id: 2), faction_id: 167),
      ],
      [1],
      "faction 166 is Dominion (chat.who_terms)",
    ),
    #(
      faction(167),
      [
        WhoPlayer(..player(id: 1), faction_id: 166),
        WhoPlayer(..player(id: 2), faction_id: 167),
      ],
      [2],
      "faction 167 is Exile (chat.who_terms)",
    ),
    #(
      zone(mid_zone_b),
      [
        WhoPlayer(..player(id: 1), world_zone_id: child_of_b),
        WhoPlayer(..player(id: 2), world_zone_id: mid_zone_b),
        WhoPlayer(..player(id: 3), world_zone_id: top_zone_a),
        WhoPlayer(..player(id: 4), world_zone_id: other_child_of_b),
      ],
      [1, 2, 4],
      "a zone term matches a player in that zone and in any child zone of it (top_zone.chain), not in its parent",
    ),
    #(
      zone(top_zone_a),
      [
        WhoPlayer(..player(id: 1), world_zone_id: child_of_b),
        WhoPlayer(..player(id: 2), world_zone_id: mid_zone_c),
        WhoPlayer(..player(id: 3), world_zone_id: child_of_c),
      ],
      [1, 2, 3],
      "a zone term for a top zone matches players two levels below it",
    ),
    #(
      zone(mid_zone_c),
      [
        WhoPlayer(..player(id: 1), world_zone_id: child_of_b),
        WhoPlayer(..player(id: 2), world_zone_id: unrelated_top_zone),
        WhoPlayer(..player(id: 3), world_zone_id: child_of_c),
      ],
      [3],
      "a zone term does not match a player in an unrelated zone, nor in a zone under another parent",
    ),
    #(
      Player(WhoTermPlayer(text: "ARIA")),
      [
        WhoPlayer(..player(id: 1), name: "Aria Stone"),
        WhoPlayer(..player(id: 2), name: "Maria Wolf"),
        WhoPlayer(..player(id: 3), name: "Bob Lee"),
      ],
      [1, 2],
      "guess (bezgelor's who.ex; the client only sends the text): a player term matches a name containing the text, ignoring case",
    ),
    #(
      Guild(WhoTermGuild(text: "dAwN")),
      [
        WhoPlayer(..player(id: 1), guild_name: Some("The Dawn Guard")),
        WhoPlayer(..player(id: 2), guild_name: Some("Dusk")),
        WhoPlayer(..player(id: 3), guild_name: None),
      ],
      [1],
      "guess (bezgelor's who.ex): a guild term matches a guild name containing the text, ignoring case; a player with no guild never matches",
    ),
    #(
      Player(WhoTermPlayer(text: "")),
      [WhoPlayer(..player(id: 1), name: "Aria Stone")],
      [],
      "guess: a player term with empty text matches nobody",
    ),
    #(
      Guild(WhoTermGuild(text: "")),
      [
        WhoPlayer(..player(id: 1), guild_name: Some("The Dawn Guard")),
        WhoPlayer(..player(id: 2), guild_name: Some("")),
      ],
      [],
      "guess: a guild term with empty text matches nobody",
    ),
  ]
  list.each(rows, fn(row) {
    let #(term, players, expected, reason) = row
    assert ids(answer_of(request: request(terms: [term]), players:)) == expected
      as reason
  })
}

fn word(
  text text: String,
  race race: Int,
  path path: Int,
  class class: Int,
  zone zone: Int,
  second second: Int,
) -> WhoTermWord {
  WhoTermWord(
    text:,
    race_id: race,
    path:,
    class_id: class,
    world_zone_id: zone,
    second_world_zone_id: second,
  )
}

pub fn a_bare_word_term_matches_the_first_set_field_test() -> Nil {
  use <- owned_test.run(5000)
  // Rows: the word, the players, the ids it lists, and why. The client sends the word with every
  // race, path, class and zone it matches (0 for none, 4 for no path); which of them the server
  // uses is a guess (bezgelor's who.ex: race, then path, then class, then zone, else the name).
  let players = [
    WhoPlayer(
      ..player(id: 1),
      name: "Aria Stone",
      race_id: 5,
      class_id: 1,
      path: 1,
      world_zone_id: child_of_b,
    ),
    WhoPlayer(
      ..player(id: 2),
      name: "Bob Lee",
      race_id: 4,
      class_id: 2,
      path: 0,
      world_zone_id: child_of_c,
    ),
    WhoPlayer(
      ..player(id: 3),
      name: "Cy Wolf",
      race_id: 4,
      class_id: 1,
      path: 2,
      world_zone_id: child_of_c,
    ),
  ]
  let rows = [
    #(
      word(text: "x", race: 5, path: 0, class: 0, zone: 0, second: 0),
      [1],
      "race set: matches the race (path 0 is Soldier, which player 2 is, and is not used)",
    ),
    #(
      word(text: "x", race: 4, path: 4, class: 2, zone: 0, second: 0),
      [2, 3],
      "race and class both set: matches the race only",
    ),
    #(
      word(text: "x", race: 0, path: 4, class: 2, zone: 0, second: 0),
      [2],
      "path 4 (the client's none): the path is ignored and the class is used",
    ),
    #(
      word(text: "x", race: 0, path: 2, class: 2, zone: 0, second: 0),
      [3],
      "a path of 2 and a class both set: matches the path before the class",
    ),
    #(
      word(text: "x", race: 0, path: 4, class: 0, zone: mid_zone_c, second: 0),
      [2, 3],
      "only a zone set: matches the zone and its children",
    ),
    #(
      word(text: "stone", race: 0, path: 4, class: 0, zone: 0, second: 0),
      [1],
      "nothing set: matches by the name containing the text",
    ),
    #(
      word(
        text: "stone",
        race: 0,
        path: 4,
        class: 0,
        zone: 0,
        second: mid_zone_c,
      ),
      [1],
      "the second zone set alone is ignored (open in the schema): the name is used",
    ),
    #(
      word(text: "", race: 0, path: 4, class: 0, zone: 0, second: 0),
      [],
      "guess: nothing set and empty text matches nobody",
    ),
  ]
  list.each(rows, fn(row) {
    let #(term, expected, reason) = row
    assert ids(answer_of(request: request(terms: [Word(term)]), players:))
      == expected
      as reason
  })
}

pub fn terms_in_one_group_must_all_match_test() -> Nil {
  use <- owned_test.run(5000)
  // 'and' pushes no group value (0x140646ff0), so terms with no 'or' between them are one group.
  let players = [
    WhoPlayer(..player(id: 1), race_id: 1, class_id: 2),
    WhoPlayer(..player(id: 2), race_id: 1, class_id: 1),
    WhoPlayer(..player(id: 3), race_id: 2, class_id: 2),
  ]
  assert ids(answer_of(request: request(terms: [race(1), class(2)]), players:))
    == [1]
    as "a player that matches only one of two terms of a group is out"
}

/// A request of terms with group values.
fn grouped(terms terms: List(WhoTerm), groups groups: List(Int)) -> WhoRequest {
  WhoRequest(terms:, group_values: groups)
}

pub fn a_player_matching_any_group_is_listed_test() -> Nil {
  use <- owned_test.run(5000)
  // Each group value is the number of terms before an 'or' (0x140646ff0).
  let race_class = [
    WhoPlayer(..player(id: 1), race_id: 1, class_id: 1),
    WhoPlayer(..player(id: 2), race_id: 2, class_id: 2),
    WhoPlayer(..player(id: 3), race_id: 2, class_id: 1),
  ]
  let level_race_class = [
    WhoPlayer(..player(id: 1), level: 30, race_id: 3, class_id: 3),
    WhoPlayer(..player(id: 2), level: 10, race_id: 1, class_id: 2),
    WhoPlayer(..player(id: 3), level: 10, race_id: 1, class_id: 3),
    WhoPlayer(..player(id: 4), level: 10, race_id: 3, class_id: 2),
  ]
  let races = [
    WhoPlayer(..player(id: 1), race_id: 1),
    WhoPlayer(..player(id: 2), race_id: 2),
    WhoPlayer(..player(id: 3), race_id: 3),
    WhoPlayer(..player(id: 4), race_id: 4),
  ]
  let rows = [
    #(
      grouped(terms: [race(1), class(2)], groups: [1]),
      race_class,
      [1, 2],
      "[race 1, class 2] with the group value 1: race 1 or class 2",
    ),
    #(
      grouped(
        terms: [Level(WhoTermLevel(lowest: 25, top: 36)), race(1), class(2)],
        groups: [1],
      ),
      level_race_class,
      [1, 2],
      "[level, race, class] with [1]: level 25 to 35, or race 1 and class 2 together",
    ),
    #(
      grouped(terms: [race(1), race(2), race(3)], groups: [1, 2]),
      races,
      [1, 2, 3],
      "three terms with [1, 2]: three groups of one term",
    ),
    #(
      grouped(terms: [race(1), class(2), faction(166)], groups: []),
      [
        WhoPlayer(..player(id: 1), race_id: 1, class_id: 2, faction_id: 166),
        WhoPlayer(..player(id: 2), race_id: 1, class_id: 2, faction_id: 167),
      ],
      [1],
      "no group values: one group of every term, all of which must match",
    ),
  ]
  list.each(rows, fn(row) {
    let #(request, players, expected, reason) = row
    assert ids(answer_of(request:, players:)) == expected as reason
  })
}

pub fn group_values_the_client_cannot_send_are_refused_test() -> Nil {
  use <- owned_test.run(5000)
  // The client's 'or' records the number of terms before it, so its values rise and each is
  // above 0 and below the term count (0x140646ff0). The wire can carry others; the rule refuses
  // the whole request. The refusal's shape (a returned value the shell logs and does not answer)
  // is this project's own guess.
  let terms = [race(1), class(2), path(0)]
  let rows = [
    #([0], True, "the value 0 would start an empty group"),
    #([3], True, "a value equal to the term count would end in an empty group"),
    #([9], True, "a value above the term count"),
    #([2, 1], True, "1 is not above 2"),
    #([1, 1], True, "a repeated value"),
    #([3, 1], True, "3 is not below the term count"),
    #([0, 2], True, "0 is not above 0"),
    #([1], False, "the plain value 1, which the client can send"),
    #([2], False, "the plain value 2, which the client can send"),
    #(
      [1, 2],
      False,
      "two rising values below the count, which the client can send",
    ),
  ]
  list.each(rows, fn(row) {
    let #(groups, refused, reason) = row
    assert refusal_of(request: grouped(terms:, groups:))
      == case refused {
        True -> Error(who.BadGroupValues(groups))
        False -> Ok(Nil)
      }
      as reason
  })
}

pub fn term_values_the_client_cannot_send_are_refused_test() -> Nil {
  use <- owned_test.run(5000)
  // What the client's parser can make (chat.who_terms): a path of 0 to 3 for a path term, and
  // 0 to 4 in a word (4 is none); a faction of 166 or 167; a level whose top is above its lowest.
  let bad_path = path(4)
  let bad_faction = faction(168)
  let bad_level_equal = Level(WhoTermLevel(lowest: 10, top: 10))
  let bad_level_below = Level(WhoTermLevel(lowest: 10, top: 9))
  let bad_word_path_5 =
    Word(word(text: "x", race: 0, path: 5, class: 0, zone: 0, second: 0))
  let bad_word_path_7 =
    Word(word(text: "x", race: 0, path: 7, class: 0, zone: 0, second: 0))
  let rows = [
    #(bad_path, True, "a path term of 4 (path 4 is not a path)"),
    #(path(7), True, "a path term of 7"),
    #(bad_faction, True, "a faction other than 166 and 167"),
    #(faction(165), True, "faction 165"),
    #(
      bad_level_equal,
      True,
      "a level top equal to its lowest (the client sends the larger plus 1)",
    ),
    #(bad_level_below, True, "a level top below its lowest"),
    #(bad_word_path_5, True, "a word path of 5"),
    #(bad_word_path_7, True, "a word path of 7"),
    #(path(3), False, "path 3, the last the client sends"),
    #(faction(167), False, "faction 167"),
    #(Level(WhoTermLevel(lowest: 10, top: 11)), False, "a level of one number"),
    #(
      Word(word(text: "x", race: 0, path: 4, class: 0, zone: 0, second: 0)),
      False,
      "a word path of 4, which the client sends for none",
    ),
  ]
  list.each(rows, fn(row) {
    let #(term, refused, reason) = row
    assert refusal_of(request: request(terms: [term]))
      == case refused {
        True -> Error(who.BadTerm(term))
        False -> Ok(Nil)
      }
      as reason
  })
}

pub fn a_request_with_no_terms_lists_the_askers_top_zone_test() -> Nil {
  use <- owned_test.run(5000)
  // Guess: the client does not say what the server answers to a bare /who (0x140409b60 sends it
  // with no term and no group); the rule lists the players in the asker's own top zone.
  let players = [
    WhoPlayer(..player(id: 1), world_zone_id: child_of_b),
    WhoPlayer(..player(id: 2), world_zone_id: mid_zone_b),
    WhoPlayer(..player(id: 3), world_zone_id: child_of_c),
    WhoPlayer(..player(id: 4), world_zone_id: top_zone_a),
    WhoPlayer(..player(id: 5), world_zone_id: unrelated_top_zone),
  ]
  assert ids(answer_of(request: request(terms: []), players:)) == [1, 2, 3, 4]
    as "the asker is in 19, under 463, under 13: the players under 13 are listed, the one in 12 is not"
  let lost_asker = WhoPlayer(..asker(), world_zone_id: 0)
  let assert Ok(answer) =
    who.answer(
      tables: fixture_tables.shared(),
      asker: lost_asker,
      request: request(terms: []),
      candidates: players,
    )
  assert answer == Answer(rows: [], result: WhoOk)
    as "guess: an asker whose zone has no WorldZone row has no top zone, so nobody is listed"
}

pub fn a_player_with_a_path_above_three_is_never_listed_test() -> Nil {
  use <- owned_test.run(5000)
  // The client drops an entry whose path is above 3 (opcode.0x95a), so the rule leaves it out.
  let players = [
    WhoPlayer(..player(id: 1), path: 3),
    WhoPlayer(..player(id: 2), path: 4),
    WhoPlayer(..player(id: 3), path: 7),
  ]
  assert ids(answer_of(request: request(terms: [race(1)]), players:)) == [1]
    as "a player whose path is 4 or 7 is not in the answer"
}

pub fn a_player_whose_zone_has_no_world_zone_row_is_never_listed_test() -> Nil {
  use <- owned_test.run(5000)
  // The client drops an entry whose WorldZone has no row (opcode.0x95a): 0 and 32767 have none.
  let players = [
    WhoPlayer(..player(id: 1), world_zone_id: child_of_b),
    WhoPlayer(..player(id: 2), world_zone_id: 0),
    WhoPlayer(..player(id: 3), world_zone_id: 32_767),
  ]
  assert ids(answer_of(request: request(terms: [race(1)]), players:)) == [1]
    as "a player in a zone with no WorldZone row is not in the answer"
}

/// `count` players of race 1 with ids 1 to `count`.
fn crowd(count count: Int) -> List(WhoPlayer) {
  list.map(number_support.counting(from: 1, count:), fn(id) { player(id:) })
}

pub fn an_answer_is_cut_to_fifty_rows_test() -> Nil {
  use <- owned_test.run(5000)
  // Guess, a retail value (bezgelor's who.ex marks it NexusForever's): the client has no cap.
  let rows = [
    #(0, 0, WhoOk, "no match: no row, OK"),
    #(49, 49, WhoOk, "49 matches: 49 rows, OK"),
    #(50, 50, WhoOk, "50 matches: 50 rows, still OK"),
    #(51, 50, WhoPartial, "51 matches: 50 rows, Partial"),
    #(500, 50, WhoPartial, "500 matches: 50 rows, Partial"),
  ]
  list.each(rows, fn(row) {
    let #(matches, expected_rows, expected_result, reason) = row
    let answer =
      answer_of(
        request: request(terms: [race(1)]),
        players: crowd(count: matches),
      )
    assert list.length(answer.rows) == expected_rows as reason
    assert answer.result == expected_result as reason
  })
}

pub fn the_fifty_rows_are_the_lowest_character_ids_test() -> Nil {
  use <- owned_test.run(5000)
  // Guess (bezgelor's who.ex sorts by character id): 51 matches given out of order, high ids first
  // and then rising ones, leave the 50 lowest in rising order.
  let out_of_order =
    list.append(
      list.map(
        list.reverse(number_support.counting(from: 41, count: 20)),
        fn(id) { player(id:) },
      ),
      list.map(number_support.counting(from: 1, count: 31), fn(id) {
        player(id:)
      }),
    )
  let answer =
    answer_of(request: request(terms: [race(1)]), players: out_of_order)
  assert list.length(out_of_order) == 51 as "the scene holds 51 matches"
  assert ids(answer)
    == number_support.counting(from: 1, count: 31)
    |> list.append(number_support.counting(from: 41, count: 19))
    as "the 50 lowest of the ids, in rising order"
  assert answer.result == WhoPartial as "51 matches is Partial"
}

/// The results of each ask at the times given, for one asker with a fresh limiter, each time in
/// milliseconds of the clock the rule is given.
fn asked_at(times times: List(Int)) -> List(who.WhoResult) {
  let #(_, results) =
    list.fold(times, #(who.new_limiter(), []), fn(state, now_ms) {
      let #(limiter, results) = state
      let #(limiter, answer) =
        who.ask(
          tables: fixture_tables.shared(),
          limiter:,
          now_ms:,
          asker: asker(),
          request: request(terms: [race(1)]),
          candidates: [player(id: 1)],
        )
      let assert Ok(answer) = answer
      #(limiter, [answer.result, ..results])
    })
  list.reverse(results)
}

fn same_time(count count: Int, at at: Int) -> List(Int) {
  list.repeat(at, count)
}

pub fn a_who_is_refused_after_ten_in_sixty_seconds_test() -> Nil {
  use <- owned_test.run(5000)
  // Guess, a retail value (bezgelor's rate_limit.ex marks it NexusForever's): the client keeps no
  // cooldown (Who.lua knRefreshRate is for the nearby list). A fixed window that every attempt
  // counts in, refused ones too, and that a refusal does not move.
  let ten_ok = list.repeat(WhoOk, 10)
  let rows = [
    #(
      same_time(count: 10, at: 0),
      ten_ok,
      "the 1st to the 10th at second 0 are answered",
    ),
    #(
      same_time(count: 11, at: 0),
      list.append(ten_ok, [WhoUnderCooldown]),
      "the 11th at second 0 is refused",
    ),
    #(
      list.append(same_time(count: 10, at: 0), [59_999]),
      list.append(ten_ok, [WhoUnderCooldown]),
      "the 11th at second 59.999 is refused",
    ),
    #(
      list.append(same_time(count: 10, at: 0), same_time(count: 11, at: 60_000)),
      list.flatten([ten_ok, ten_ok, [WhoUnderCooldown]]),
      "an attempt at exactly second 60 is answered and starts a new window of 10",
    ),
    #(
      list.append(same_time(count: 10, at: 0), [1000, 2000, 60_000]),
      list.flatten([ten_ok, [WhoUnderCooldown, WhoUnderCooldown, WhoOk]]),
      "the 11th and 12th inside the window are refused and do not move the window start",
    ),
    #(
      list.append(same_time(count: 10, at: 0), [30_000, 60_000]),
      list.flatten([ten_ok, [WhoUnderCooldown, WhoOk]]),
      "after a refusal, the first attempt 60 seconds after the window start is answered",
    ),
    #(
      list.append(same_time(count: 10, at: 5000), [64_999, 65_000]),
      list.flatten([ten_ok, [WhoUnderCooldown, WhoOk]]),
      "the window starts at the first attempt, not at second 0: 64 999 ms is inside the window that began at 5 000 and 65 000 ms is 60 000 ms after it",
    ),
  ]
  list.each(rows, fn(row) {
    let #(attempts, expected, reason) = row
    assert asked_at(times: attempts) == expected as reason
  })
}

pub fn one_askers_limit_does_not_use_up_another_askers_test() -> Nil {
  use <- owned_test.run(5000)
  // Guess (bezgelor keys the window by player): the state is the asker's own, held in its
  // connection (the rule takes it and returns it), so what one asker spends is not the other's.
  let spend = fn(limiter, count) {
    list.fold(number_support.counting(from: 1, count:), limiter, fn(limiter, _) {
      let #(limiter, _) =
        who.ask(
          tables: fixture_tables.shared(),
          limiter:,
          now_ms: 0,
          asker: asker(),
          request: request(terms: [race(1)]),
          candidates: [player(id: 1)],
        )
      limiter
    })
  }
  let first = spend(who.new_limiter(), 10)
  let second = who.new_limiter()
  let #(_, first_answer) =
    who.ask(
      tables: fixture_tables.shared(),
      limiter: first,
      now_ms: 0,
      asker: asker(),
      request: request(terms: [race(1)]),
      candidates: [player(id: 1)],
    )
  let #(_, second_answer) =
    who.ask(
      tables: fixture_tables.shared(),
      limiter: second,
      now_ms: 0,
      asker: WhoPlayer(..asker(), character_id: 2000),
      request: request(terms: [race(1)]),
      candidates: [player(id: 1)],
    )
  let assert Ok(first_answer) = first_answer
  let assert Ok(second_answer) = second_answer
  assert first_answer.result == WhoUnderCooldown
    as "the first asker spent its 10"
  assert second_answer.result == WhoOk
    as "the second asker has all 10 of its own"
}

pub fn a_refused_who_does_not_run_the_filter_test() -> Nil {
  use <- owned_test.run(5000)
  // The client shows its previous list on a result other than OK or Partial (opcode.0x95a), so a
  // refused answer holds no row even when players match.
  let limiter = {
    list.fold(
      number_support.counting(from: 1, count: 10),
      who.new_limiter(),
      fn(limiter, _) {
        let #(limiter, _) =
          who.ask(
            tables: fixture_tables.shared(),
            limiter:,
            now_ms: 0,
            asker: asker(),
            request: request(terms: [race(1)]),
            candidates: [],
          )
        limiter
      },
    )
  }
  let #(_, answer) =
    who.ask(
      tables: fixture_tables.shared(),
      limiter:,
      now_ms: 1,
      asker: asker(),
      request: request(terms: [race(1)]),
      candidates: crowd(count: 5),
    )
  assert answer == Ok(Answer(rows: [], result: WhoUnderCooldown))
    as "five players match and none is listed: the answer is empty and UnderCooldown"
}

pub fn a_refused_request_counts_in_the_window_test() -> Nil {
  use <- owned_test.run(5000)
  // Guess: every attempt counts, a request the rule refuses for its values too (the shell
  // answers none of them, but a flood of them must not be free).
  let refuse = fn(limiter, now_ms) {
    who.ask(
      tables: fixture_tables.shared(),
      limiter:,
      now_ms:,
      asker: asker(),
      request: grouped(terms: [race(1)], groups: [0]),
      candidates: [player(id: 1)],
    )
  }
  let #(limiter, first) = refuse(who.new_limiter(), 0)
  assert first == Error(who.BadGroupValues([0]))
    as "the first refused request is refused for its values"
  let limiter =
    list.fold(
      number_support.counting(from: 2, count: 9),
      limiter,
      fn(limiter, _) {
        let #(limiter, _) = refuse(limiter, 0)
        limiter
      },
    )
  let #(_, eleventh) = refuse(limiter, 1)
  assert eleventh == Ok(Answer(rows: [], result: WhoUnderCooldown))
    as "the 11th attempt, refused for its values too, is over the limit: UnderCooldown comes first"
}

pub fn a_clock_that_goes_backwards_does_not_open_a_new_window_test() -> Nil {
  use <- owned_test.run(5000)
  // Guess: a time earlier than the window's start counts as inside the window.
  let ten_ok = list.repeat(WhoOk, 10)
  let rows = [
    #(
      list.append(same_time(count: 10, at: 10_000), [5000]),
      list.append(ten_ok, [WhoUnderCooldown]),
      "an attempt before the window's start, with the 10 spent, is refused",
    ),
    #(
      [10_000, 5000],
      [WhoOk, WhoOk],
      "an attempt before the window's start, with some left, is answered and counted",
    ),
    #(
      list.flatten([[10_000], same_time(count: 9, at: 5000), [5000]]),
      list.append(ten_ok, [WhoUnderCooldown]),
      "attempts before the window's start count in it: the 11th is refused",
    ),
  ]
  list.each(rows, fn(row) {
    let #(attempts, expected, reason) = row
    assert asked_at(times: attempts) == expected as reason
  })
}

pub fn the_answer_never_holds_more_than_fifty_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  // Players, each at a level, race, class, path, faction and zone the table holds, and groups of
  // terms that the request joins as the client does: the group values are the sums of the sizes of
  // the groups before them.
  let player_generator =
    qcheck.tuple6(
      qcheck.bounded_int(from: 1, to: 50),
      qcheck.bounded_int(from: 1, to: 4),
      qcheck.bounded_int(from: 1, to: 4),
      qcheck.bounded_int(from: 0, to: 3),
      qcheck.bounded_int(from: 166, to: 167),
      qcheck.from_generators(qcheck.constant(child_of_b), [
        qcheck.constant(mid_zone_c),
        qcheck.constant(child_of_c),
        qcheck.constant(unrelated_top_zone),
        qcheck.constant(other_child_of_b),
      ]),
    )
  let term_generator =
    qcheck.from_generators(
      qcheck.map(qcheck.bounded_int(from: 1, to: 4), race),
      [
        qcheck.map(qcheck.bounded_int(from: 1, to: 4), class),
        qcheck.map(qcheck.bounded_int(from: 0, to: 3), path),
        qcheck.map(qcheck.bounded_int(from: 166, to: 167), faction),
        qcheck.map(qcheck.bounded_int(from: 1, to: 50), fn(level) {
          Level(WhoTermLevel(lowest: level, top: level + 10))
        }),
        qcheck.map(
          qcheck.from_generators(qcheck.constant(mid_zone_b), [
            qcheck.constant(mid_zone_c),
            qcheck.constant(top_zone_a),
          ]),
          zone,
        ),
      ],
    )
  let groups_generator =
    qcheck.generic_list(
      qcheck.generic_list(term_generator, qcheck.bounded_int(from: 1, to: 3)),
      qcheck.bounded_int(from: 1, to: 4),
    )
  let crowd_generator =
    qcheck.generic_list(player_generator, qcheck.bounded_int(from: 0, to: 120))
  use #(drawn, groups) <- qcheck.given(qcheck.tuple2(
    crowd_generator,
    groups_generator,
  ))
  let players =
    list.index_map(drawn, fn(parts, index) {
      let #(level, race_id, class_id, path, faction_id, world_zone_id) = parts
      WhoPlayer(
        ..player(id: index + 1),
        level:,
        race_id:,
        class_id:,
        path:,
        faction_id:,
        world_zone_id:,
      )
    })
  let sizes = list.map(groups, list.length)
  let group_values =
    list.scan(sizes, 0, fn(total, size) { total + size })
    |> list.take(list.length(sizes) - 1)
  let all =
    answer_of(
      request: grouped(terms: list.flatten(groups), groups: group_values),
      players:,
    )
  // What one group lists of the players, one at a time, so that no cap cuts it.
  let listed_by = fn(group) {
    list.filter(players, fn(candidate) {
      ids(answer_of(request: request(terms: group), players: [candidate])) != []
    })
    |> list.map(fn(candidate) { candidate.character_id })
  }
  let per_group = list.map(groups, listed_by)
  assert list.length(all.rows) <= 50 as "an answer holds at most 50 rows"
  assert list.all(ids(all), fn(id) { list.any(per_group, list.contains(_, id)) })
    as "every row matches at least one group"
  case all.result {
    WhoOk -> {
      assert list.all(per_group, fn(listed) {
        list.all(listed, list.contains(ids(all), _))
      })
        as "below the cap, the groups' lists are all in the answer"
    }
    WhoPartial | WhoUnderCooldown -> Nil
  }
}
