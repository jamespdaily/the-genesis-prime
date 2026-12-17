//// A /who request answered by a pure rule: the terms the client sent pick the players, the
//// answer is cut to a cap, and an asker's requests are counted in a window.
////
//// ```
//// ask(limiter, now, request, candidates) ─▶ the window has room? ─▶ answer(request, candidates)
////                                           no ─▶ UnderCooldown, no row, the filter not run
//// ```
////
//// What the client settles (`opcode.0x959`, `chat.who_terms`, `0x140646ff0`, `0x140409b60`): a term's
//// kind and value, a level's top is exclusive, a group value is the number of terms before an
//// 'or', and an 'and' records nothing. What it settles for the answer (`opcode.0x95a`): an entry
//// whose path is above 3 or whose zone has no WorldZone row is dropped, and the Who window keeps a
//// list only for the results OK and Partial. Everything else here is the server's own guess and
//// is marked where it is enforced and listed by `gaps`.
////
//// The rule holds no clock and no player list: the shell gives the time and the players, and
//// keeps one `Limiter` for each asker in the asker's connection.

import genesis_prime/data/gap
import genesis_prime/data/message/who_request.{type WhoRequest}
import genesis_prime/data/message/who_term.{
  type WhoTerm, Class, Faction, Guild, Level, Path, Player, Race, Word, Zone,
}
import genesis_prime/data/message/who_term_word.{type WhoTermWord}
import genesis_prime/data/table/loader/store.{type Tables}
import genesis_prime/shared/player/top_zone
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string

/// A player the rule may list, as the shell reads it from the players in the world.
pub type WhoPlayer {
  WhoPlayer(
    character_id: Int,
    name: String,
    realm_name: String,
    guild_name: Option(String),
    level: Int,
    race_id: Int,
    class_id: Int,
    sex: Int,
    faction_id: Int,
    path: Int,
    world_zone_id: Int,
  )
}

/// The who results the client's UI knows (`lua.GameLib.CodeEnumWhoResult`), in its order.
pub type WhoResult {
  WhoOk
  WhoPartial
  WhoUnderCooldown
}

/// The number the answer message carries for a result. Guess: the client reads no number for any
/// name (`lua.GameLib.CodeEnumWhoResult`), so the server numbers them in the UI's order.
pub fn result_number(result result: WhoResult) -> Int {
  case result {
    WhoOk -> 0
    WhoPartial -> 1
    WhoUnderCooldown -> 2
  }
}

/// A request the rule refuses because it holds a value the client's own parser cannot send. The
/// shell logs it and sends no answer.
pub type Refused {
  BadGroupValues(group_values: List(Int))
  BadTerm(term: WhoTerm)
}

/// The rows of an answer, in rising character id, and its result.
pub type Answer {
  Answer(rows: List(WhoPlayer), result: WhoResult)
}

/// Guess, a retail value (bezgelor's who.ex marks it NexusForever's): the client has no cap.
const row_cap = 50

/// Guess, a retail value (bezgelor's rate_limit.ex marks it NexusForever's): the client keeps no
/// cooldown for /who.
const requests_per_window = 10

const window_ms = 60_000

/// One asker's count of requests in the window that began at its first. The client keeps no
/// cooldown, so the window is the server's own guess.
pub opaque type Limiter {
  Limiter(window: Option(Window))
}

type Window {
  Window(start_ms: Int, used: Int)
}

pub fn new_limiter() -> Limiter {
  Limiter(window: None)
}

/// The answer to a request at a time in milliseconds, and the asker's limiter after it. Every
/// attempt counts, a refused one too, and a refusal does not move the window's start. An attempt
/// at or after the start plus 60 000 ms opens a new window; an attempt before the start counts in
/// the window. A refused request is answered with no row and UnderCooldown, and the filter does
/// not run.
pub fn ask(
  tables tables: Tables,
  limiter limiter: Limiter,
  now_ms now_ms: Int,
  asker asker: WhoPlayer,
  request request: WhoRequest,
  candidates candidates: List(WhoPlayer),
) -> #(Limiter, Result(Answer, Refused)) {
  let window = case limiter.window {
    Some(Window(start_ms:, used:)) if now_ms < start_ms + window_ms ->
      Window(start_ms:, used: used + 1)
    _ -> Window(start_ms: now_ms, used: 1)
  }
  let limiter = Limiter(window: Some(window))
  case window.used > requests_per_window {
    True -> #(limiter, Ok(Answer(rows: [], result: WhoUnderCooldown)))
    False -> #(limiter, answer(tables:, asker:, request:, candidates:))
  }
}

/// The players the request lists, at most 50 in rising character id, with Partial when more than
/// 50 matched. A player the client would drop is never listed: one whose path is above 3 or whose
/// zone has no WorldZone row (`opcode.0x95a`).
pub fn answer(
  tables tables: Tables,
  asker asker: WhoPlayer,
  request request: WhoRequest,
  candidates candidates: List(WhoPlayer),
) -> Result(Answer, Refused) {
  let matches =
    candidates
    |> list.filter(fn(player) { shown_by_client(tables:, player:) })
    |> list.filter(matches_request(tables:, asker:, request:, player: _))
    |> list.sort(fn(a, b) { int.compare(a.character_id, b.character_id) })
  case list.length(matches) > row_cap {
    True -> Ok(Answer(rows: list.take(matches, row_cap), result: WhoPartial))
    False -> Ok(Answer(rows: matches, result: WhoOk))
  }
}

fn shown_by_client(tables tables: Tables, player player: WhoPlayer) -> Bool {
  player.path <= 3
  && top_zone.chain(tables:, world_zone_id: player.world_zone_id) != []
}

/// Whether the player is in the request's list. A request with no term lists the players under
/// the asker's own top zone. Guess: the client does not say what the server answers to a bare
/// /who (`0x140409b60` sends it with no term and no group).
fn matches_request(
  tables tables: Tables,
  asker asker: WhoPlayer,
  request request: WhoRequest,
  player player: WhoPlayer,
) -> Bool {
  case request.terms {
    [] -> {
      let top_zones = top_zone.top_zones(tables)
      case top_zone.of(top_zones:, world_zone_id: asker.world_zone_id) {
        Error(Nil) -> False
        Ok(asker_top) ->
          top_zone.of(top_zones:, world_zone_id: player.world_zone_id)
          == Ok(asker_top)
      }
    }
    terms ->
      groups(terms:, group_values: request.group_values)
      |> list.any(list.all(_, term_matches(tables:, player:, term: _)))
  }
}

/// The terms split into groups at the group values: each value is the number of terms before an
/// 'or' (`0x140646ff0`), and the terms of a group must all match. Guess: a value that is not
/// above the last kept one and below the term count is ignored, so no group is empty and none
/// lists everyone (the client cannot send one; the wire can).
fn groups(
  terms terms: List(WhoTerm),
  group_values group_values: List(Int),
) -> List(List(WhoTerm)) {
  let count = list.length(terms)
  let cuts =
    list.fold(group_values, [], fn(kept, value) {
      let above_last = case kept {
        [] -> value > 0
        [last, ..] -> value > last
      }
      case above_last && value < count {
        True -> [value, ..kept]
        False -> kept
      }
    })
    |> list.reverse
  split_at(terms:, cuts:, taken: 0)
}

fn split_at(
  terms terms: List(WhoTerm),
  cuts cuts: List(Int),
  taken taken: Int,
) -> List(List(WhoTerm)) {
  case cuts {
    [] -> [terms]
    [cut, ..rest] -> {
      let #(group, after) = list.split(terms, cut - taken)
      [group, ..split_at(terms: after, cuts: rest, taken: cut)]
    }
  }
}

fn term_matches(
  tables tables: Tables,
  player player: WhoPlayer,
  term term: WhoTerm,
) -> Bool {
  case term {
    // The top is exclusive: 'N-M' sends the larger plus 1 (`chat.who_terms`).
    Level(range) -> player.level >= range.lowest && player.level < range.top
    Race(race) -> player.race_id == race.race_id
    Path(path) -> player.path == path.path
    Class(class) -> player.class_id == class.class_id
    Faction(faction) -> player.faction_id == faction.faction_id
    Zone(zone) -> in_zone(tables:, player:, world_zone_id: zone.world_zone_id)
    Guild(guild) ->
      case player.guild_name {
        Some(name) -> contains(name:, text: guild.text)
        None -> False
      }
    Player(named) -> contains(name: player.name, text: named.text)
    Word(word) -> word_matches(tables:, player:, word:)
  }
}

/// A zone term lists a player in that zone or any zone under it (the player's chain of parents
/// holds it).
fn in_zone(
  tables tables: Tables,
  player player: WhoPlayer,
  world_zone_id world_zone_id: Int,
) -> Bool {
  list.contains(
    top_zone.chain(tables:, world_zone_id: player.world_zone_id),
    world_zone_id,
  )
}

/// Guess (bezgelor's who.ex is the lead; the client sends the word with every race, path, class
/// and zone it matches and says no order): the first of the word's race, path, class and zone
/// that is set decides, and with none set the word is a name. A path of 4 is the client's none.
/// The second zone is ignored.
fn word_matches(
  tables tables: Tables,
  player player: WhoPlayer,
  word word: WhoTermWord,
) -> Bool {
  case word.race_id, word.path, word.class_id, word.world_zone_id {
    race, _, _, _ if race != 0 -> player.race_id == race
    _, path, _, _ if path != 4 -> player.path == path
    _, _, class, _ if class != 0 -> player.class_id == class
    _, _, _, zone if zone != 0 -> in_zone(tables:, player:, world_zone_id: zone)
    _, _, _, _ -> contains(name: player.name, text: word.text)
  }
}

/// Guess (bezgelor's who.ex; the client sends only the text): a name contains the text, ignoring
/// case; empty text matches nobody.
fn contains(name name: String, text text: String) -> Bool {
  text != "" && string.contains(string.lowercase(name), string.lowercase(text))
}

/// What the rule leaves undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    who(
      "The client does not say what a /who with no word answers with, so the server lists the players under the asker's own top zone, which is a guess.",
    ),
    who(
      "The client sends a bare word with every race, path, class and zone it matches and says which decides, so the server takes the first set of race, path, class and zone, in that order, and else the name, which is a guess; the second zone it sends is ignored.",
    ),
    who(
      "The client sends only the text of a player or guild term, so the server lists the names that contain it, ignoring case, and a term with empty text lists nobody, which is a guess.",
    ),
    who(
      "The client has no cap on a /who answer, so the server lists at most 50 players, the 50 lowest by character id, which is a retail value taken as a guess.",
    ),
    who(
      "The client has no cooldown for /who, so the server refuses an asker's 11th request in 60 seconds as UnderCooldown, which is a retail value taken as a guess.",
    ),
    who(
      "The numbers of the results OK, Partial and UnderCooldown are not read from the client, so the server sends 0, 1 and 2 in the UI's order, which is a guess.",
    ),
  ]
}

fn who(missing: String) -> gap.Entry {
  gap.Entry(area: "Who search", missing:)
}
