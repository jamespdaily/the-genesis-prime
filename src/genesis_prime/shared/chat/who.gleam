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
//// is marked where it is enforced and listed by `gaps`. A value the client's own parser cannot make
//// (`chat.who_terms`, `0x140646ff0`) is refused (`Refused`).
////
//// The rule holds no clock and no player list: the shell gives the time and the players, and
//// keeps one `Limiter` for each asker in the asker's connection.

import genesis_prime/data/gap
import genesis_prime/data/message/friendship_presence.{type FriendshipPresence}
import genesis_prime/data/message/who_request.{type WhoRequest}
import genesis_prime/data/message/who_term.{
  type WhoTerm, Class, Faction, Guild, Level, Path, Player, Race, Word, Zone,
}
import genesis_prime/data/message/who_term_class
import genesis_prime/data/message/who_term_guild
import genesis_prime/data/message/who_term_path
import genesis_prime/data/message/who_term_player
import genesis_prime/data/message/who_term_race
import genesis_prime/data/message/who_term_word.{type WhoTermWord}
import genesis_prime/data/message/who_term_zone
import genesis_prime/data/name_fold
import genesis_prime/data/table/loader/store.{type Tables}
import genesis_prime/platform/who_index
import genesis_prime/shared/player/top_zone
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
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
    /// What the player's account friends are shown, which a /who is not: the account, the
    /// nickname and the public note (both empty for none) and the state. New fields go at the
    /// end, since the select's conditions name a field by its place.
    account_id: Int,
    nickname: String,
    public_note: String,
    presence: FriendshipPresence,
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
/// at or after the start plus 60 000 ms opens a new window; guess: an attempt before the start
/// counts in the window. A request over the limit is answered with no row and UnderCooldown, and
/// the filter does not run; one inside the limit may be refused for its values (`answer`), and it
/// counts too.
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
/// 50 matched, or the refusal of a request the client's parser cannot make. A player the client
/// would drop is never listed: one whose path is above 3 or whose zone has no WorldZone row
/// (`opcode.0x95a`).
pub fn answer(
  tables tables: Tables,
  asker asker: WhoPlayer,
  request request: WhoRequest,
  candidates candidates: List(WhoPlayer),
) -> Result(Answer, Refused) {
  use Nil <- result.try(refuse(request:))
  let search = search_for(tables:, asker:, request:)
  let matches =
    candidates
    |> list.filter(fn(player) {
      let zones = top_zone.chain(tables:, world_zone_id: player.world_zone_id)
      shown_by_client(player:, zones:)
      && matches_search(search:, player:, zones:)
    })
    |> list.sort(fn(a, b) { int.compare(a.character_id, b.character_id) })
  case list.length(matches) > row_cap {
    True -> Ok(Answer(rows: list.take(matches, row_cap), result: WhoPartial))
    False -> Ok(Answer(rows: matches, result: WhoOk))
  }
}

/// Guess: the shape of a refusal. The project's rule is to refuse a value the client's own code
/// would not send, and the client says nothing of what a server answers to one, so the rule
/// returns the refusal and the shell logs it and sends no answer.
///
/// What the client's parser makes (`chat.who_terms`, `0x140646ff0`): each group value is the
/// number of terms before an 'or', so the values rise from above 0 to below the term count; a
/// path term is 0 to 3 and a word's path 0 to 4 (4 is none); a faction term is 166 or 167; a
/// level's top is the larger number plus 1, so it is above its lowest.
fn refuse(request request: WhoRequest) -> Result(Nil, Refused) {
  case
    rising_within(
      request.group_values,
      above: 0,
      below: list.length(request.terms),
    )
  {
    False -> Error(BadGroupValues(request.group_values))
    True ->
      case list.find(request.terms, fn(term) { !client_can_send(term) }) {
        Ok(term) -> Error(BadTerm(term))
        Error(Nil) -> Ok(Nil)
      }
  }
}

fn rising_within(
  values: List(Int),
  above above: Int,
  below below: Int,
) -> Bool {
  case values {
    [] -> True
    [value, ..rest] ->
      value > above
      && value < below
      && rising_within(rest, above: value, below:)
  }
}

fn client_can_send(term: WhoTerm) -> Bool {
  case term {
    Level(range) -> range.top > range.lowest
    Path(path) -> path.path >= 0 && path.path <= 3
    Faction(faction) -> faction.faction_id == 166 || faction.faction_id == 167
    Word(word) -> word.path >= 0 && word.path <= 4
    Race(_) | Class(_) | Zone(_) | Guild(_) | Player(_) -> True
  }
}

/// The places of the numeric fields in a `WhoPlayer`, as the who table's select reads them
/// (genesis_prime/platform/who_table `select`): the record's name is in the first place.
const level_field = 6

const race_field = 7

const class_field = 8

const faction_field = 10

const path_field = 11

const world_zone_field = 12

/// What the who table's select keeps rows by for a request that `answer` takes, one list of
/// conditions for each group of terms: every player `answer` would list meets all of one list,
/// so only the numeric terms filter, and the texts are matched by `answer` alone. No list means
/// no row is wanted.
pub fn conditions(
  tables tables: Tables,
  asker asker: WhoPlayer,
  request request: WhoRequest,
) -> List(List(who_index.Condition)) {
  case search_for(tables:, asker:, request:) {
    UnderTopZone(top_zone_id: Ok(top)) -> [
      [zone_under(tables:, world_zone_id: top)],
    ]
    UnderTopZone(top_zone_id: Error(Nil)) -> []
    AnyGroup(groups:) ->
      list.map(groups, list.flat_map(_, term_conditions(tables:, term: _)))
  }
}

fn term_conditions(
  tables tables: Tables,
  term term: WhoTerm,
) -> List(who_index.Condition) {
  case term {
    Level(range) -> [
      who_index.AtLeast(field: level_field, value: range.lowest),
      who_index.Below(field: level_field, value: range.top),
    ]
    Race(race) -> [
      who_index.OneOf(field: race_field, values: [race.race_id]),
    ]
    Path(path) -> [who_index.OneOf(field: path_field, values: [path.path])]
    Class(class) -> [
      who_index.OneOf(field: class_field, values: [class.class_id]),
    ]
    Faction(faction) -> [
      who_index.OneOf(field: faction_field, values: [faction.faction_id]),
    ]
    Zone(zone) -> [zone_under(tables:, world_zone_id: zone.world_zone_id)]
    Word(word) -> term_conditions(tables:, term: meant(word))
    Guild(_) | Player(_) -> []
  }
}

/// The player's zone is `world_zone_id` or a zone under it.
fn zone_under(
  tables tables: Tables,
  world_zone_id world_zone_id: Int,
) -> who_index.Condition {
  who_index.OneOf(
    field: world_zone_field,
    values: top_zone.zones_under(tables:, world_zone_id:),
  )
}

/// What a request asks for, worked out once for all the candidates.
type Search {
  /// No term: the players under the asker's top zone, or nobody when the asker's zone has no row.
  UnderTopZone(top_zone_id: Result(Int, Nil))
  /// The terms in groups, a player listed when it matches every term of one group. The texts of
  /// the terms are folded.
  AnyGroup(groups: List(List(WhoTerm)))
}

/// Guess: the client does not say what the server answers to a bare /who (`0x140409b60` sends it
/// with no term and no group), so the server lists the players under the asker's own top zone.
fn search_for(
  tables tables: Tables,
  asker asker: WhoPlayer,
  request request: WhoRequest,
) -> Search {
  case request.terms {
    [] ->
      UnderTopZone(
        top_zone_id: top_zone.chain(tables:, world_zone_id: asker.world_zone_id)
        |> list.last,
      )
    terms ->
      AnyGroup(groups: split_at(
        terms: list.map(terms, folded),
        cuts: request.group_values,
        taken: 0,
      ))
  }
}

/// The term with the text of a name, guild or word term folded, so that each candidate is
/// compared with a text folded once.
fn folded(term: WhoTerm) -> WhoTerm {
  case term {
    Guild(guild) ->
      Guild(who_term_guild.WhoTermGuild(text: name_fold.fold(name: guild.text)))
    Player(named) ->
      Player(
        who_term_player.WhoTermPlayer(text: name_fold.fold(name: named.text)),
      )
    Word(word) ->
      Word(
        who_term_word.WhoTermWord(..word, text: name_fold.fold(name: word.text)),
      )
    Level(_) | Race(_) | Path(_) | Class(_) | Faction(_) | Zone(_) -> term
  }
}

/// The player's zone and its parents up to the top zone: empty when the zone has no row.
type Zones =
  List(Int)

fn shown_by_client(player player: WhoPlayer, zones zones: Zones) -> Bool {
  player.path <= 3 && zones != []
}

fn matches_search(
  search search: Search,
  player player: WhoPlayer,
  zones zones: Zones,
) -> Bool {
  case search {
    UnderTopZone(top_zone_id:) -> list.last(zones) == top_zone_id
    AnyGroup(groups:) ->
      list.any(groups, list.all(_, term_matches(player:, zones:, term: _)))
  }
}

/// The terms split at the group values, which the request holds rising from above 0 to below the
/// term count (`refuse`): each value is the number of terms before an 'or' (`0x140646ff0`), and
/// the terms of a group must all match.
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
  player player: WhoPlayer,
  zones zones: Zones,
  term term: WhoTerm,
) -> Bool {
  case term {
    // The top is exclusive: 'N-M' sends the larger plus 1 (`chat.who_terms`).
    Level(range) -> player.level >= range.lowest && player.level < range.top
    Race(race) -> player.race_id == race.race_id
    Path(path) -> player.path == path.path
    Class(class) -> player.class_id == class.class_id
    Faction(faction) -> player.faction_id == faction.faction_id
    // A zone term lists a player in that zone or any zone under it (the player's zones hold it).
    Zone(zone) -> list.contains(zones, zone.world_zone_id)
    Guild(guild) ->
      case player.guild_name {
        Some(name) -> contains(name:, folded_text: guild.text)
        None -> False
      }
    Player(named) -> contains(name: player.name, folded_text: named.text)
    Word(word) -> term_matches(player:, zones:, term: meant(word))
  }
}

/// What a bare word stands for. Guess (bezgelor's who.ex is the lead; the client sends the
/// word with every race, path, class and zone it matches and does not say which decides): the
/// first of the word's race, path, class and zone that is set decides, and with none set the
/// word is a name. A path of 4 is the client's none. The second zone is ignored.
fn meant(word: WhoTermWord) -> WhoTerm {
  case word.race_id, word.path, word.class_id, word.world_zone_id {
    race_id, _, _, _ if race_id != 0 -> Race(who_term_race.WhoTermRace(race_id:))
    _, path, _, _ if path != 4 -> Path(who_term_path.WhoTermPath(path:))
    _, _, class_id, _ if class_id != 0 ->
      Class(who_term_class.WhoTermClass(class_id:))
    _, _, _, world_zone_id if world_zone_id != 0 ->
      Zone(who_term_zone.WhoTermZone(world_zone_id:))
    _, _, _, _ -> Player(who_term_player.WhoTermPlayer(text: word.text))
  }
}

/// Guess (bezgelor's who.ex; the client sends only the text): a name contains the text, ignoring
/// case (the text arrives folded, `name_fold.fold`, as the project folds names); empty text
/// matches nobody.
fn contains(name name: String, folded_text folded_text: String) -> Bool {
  folded_text != "" && string.contains(name_fold.fold(name:), folded_text)
}

/// What the rule leaves undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    who(
      "The client does not say what a /who with no word answers with, so the server lists the players under the asker's own top zone, which is a guess.",
    ),
    who(
      "The client sends a bare word with every race, path, class and zone it matches and does not say which decides, so the server takes the first set of race, path, class and zone, in that order, and else the name, which is a guess; the second zone it sends is ignored.",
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
      "The client sends no group value or term value outside what its parser makes, so the server refuses a request that holds one by returning a refusal that the shell logs and does not answer, which is a guess.",
    ),
    who(
      "The client keeps no clock for /who, so the server counts an attempt whose time is before its window's start inside that window, which is a guess.",
    ),
    who(
      "The numbers of the results OK, Partial and UnderCooldown are not read from the client, so the server sends 0, 1 and 2 in the UI's order, which is a guess.",
    ),
    who(
      "The client has no fact on who a /who leaves out, so the server leaves out a player who is invisible or ignores the asker, except from that player's own /who, which is its own choice.",
    ),
    who(
      "The client has no fact on game masters, players in a private map or a housing plot, the other faction or players the asker ignores, so the server lists them all, as bezgelor does, which is a guess.",
    ),
    who(
      "The client says nothing of how soon a change must show in a /who, so a player's connection tells its row again every 60 seconds, which heals a lost arrival or change within that time, and the list's index, when it starts again, drops a row not told to it within 120 seconds, which heals a lost departure that long after that start; both times are a guess.",
    ),
    who(
      "The client says nothing of a server that cannot read its list, so the server answers a /who with no row and Partial when the list's table is gone, which is a guess.",
    ),
  ]
}

fn who(missing: String) -> gap.Entry {
  gap.Entry(area: "Who search", missing:)
}
