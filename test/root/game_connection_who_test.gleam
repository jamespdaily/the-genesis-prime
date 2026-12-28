//// What the connection tells the who index and how it answers the client's /who (layer: the
//// game connection's rule with the messages the client and the server send it; no process).
//// Expected values come from these places.
//// - `opcode.0x959` and `chat.who_terms`: a request holds terms and group values; a level term
////   'N-M' sends N and M plus 1, and each group value is the number of terms before an 'or'.
//// - `opcode.0x95a`: a row's fields, and the rows the client would drop (a path above 3, a
////   zone with no WorldZone row).
//// - Guesses, from a retail value (`shared/chat/who`): at most 50 rows with Partial, and the
////   11th request in 60 seconds is UnderCooldown. The row told again every 60 seconds is this
////   project's guess.
//// - The test player is character 42 "Ab Cd", race 1, class 2, faction 166, path 3, in zone
////   6009 of the realm "Test Realm".

import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/character_out
import genesis_prime/character/character_rule
import genesis_prime/character/friendship/own_status
import genesis_prime/character/message as character_message
import genesis_prime/character/who_list
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/tell_route
import genesis_prime/data/message/friendship_presence
import genesis_prime/data/message/who_request.{WhoRequest}
import genesis_prime/data/message/who_response.{type WhoResponse}
import genesis_prime/data/message/who_term.{type WhoTerm}
import genesis_prime/data/message/who_term_level
import genesis_prime/data/message/who_term_word
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/exchange.{AskGame, AskStore, FromGame} as _
import genesis_prime/platform/step/step.{
  type ConnectionStep, CancelTimer, ConnectionId, OwnEffect, OwnEvent,
  StartTimer, TimerId, Woken,
}
import genesis_prime/platform/store/store
import genesis_prime/platform/who_index
import genesis_prime/root/server
import genesis_prime/shared/chat/who.{type WhoPlayer, WhoPlayer}
import genesis_prime/unit/exchange.{
  type Request, FromMap, ReadWho, SentByWho, TellWhoIndex,
}
import genesis_prime/unit/tell as unit_tell
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import support/connection_rule_support as support
import support/friendship_support
import support/game_connection_support
import support/map_loss_support
import support/who_support
import tools/owned_test

fn is_exit(message: who_index.Message(WhoPlayer)) -> Bool {
  case message {
    who_index.Exit(..) -> True
    who_index.Enter(..) -> False
  }
}

/// The row of the test player's character as it enters the world.
fn own_row() -> WhoPlayer {
  WhoPlayer(
    character_id: 42,
    name: "Ab Cd",
    realm_name: "Test Realm",
    guild_name: None,
    level: 1,
    race_id: 1,
    class_id: 2,
    sex: 0,
    faction_id: 166,
    path: 3,
    world_zone_id: 6009,
    account_id: 7,
    nickname: "",
    public_note: "",
    presence: friendship_presence.Available,
  )
}

fn enter(row: WhoPlayer) -> who_index.Message(WhoPlayer) {
  who_index.Enter(
    row: who_index.WhoRow(
      ..who_support.who_row(
        character: 42,
        connection: ConnectionId(1),
        player: row,
      ),
      account_id: row.account_id,
    ),
  )
}

pub fn a_row_is_made_from_the_character_test() -> Nil {
  use <- owned_test.run(20_000)
  let character =
    store.Character(..game_connection_support.world_character(), level: 9)
  let #(_, entry) = game_connection_support.entered_as(character)
  assert who_support.index_tells(entry)
    == [enter(WhoPlayer(..own_row(), level: 9))]
    as "no guild: the server has no guilds yet"
  // What the account friends are shown: the account, the nickname, the public note and the
  // state held.
  let #(state, rules) = friendship_support.a_player()
  let social =
    store.AccountSocial(
      ..store.no_own_status.social,
      display_name: Some("Nick"),
      public_note: "about me",
      presence: friendship_presence.Busy,
    )
  let status =
    own_status.loaded(store.OwnStatus(..store.no_own_status, social:))
  let #(_, outs) =
    character_rule.step(
      state: character.State(..state, status:),
      rules:,
      now: world_entry_support.now(),
      message: character_message.WhoEntered,
    )
  let assert [row] =
    list.filter_map(outs, fn(out) {
      case out {
        character_out.Listed(effect: who_list.TellIndex(who_index.Enter(row:))) ->
          Ok(row)
        _ -> Error(Nil)
      }
    })
    as "the entry tells the row"
  let store.AccountId(account_id) = rules.account_id
  assert #(
      row.account_id,
      row.player.account_id,
      row.player.nickname,
      row.player.public_note,
      row.player.presence,
    )
    == #(account_id, account_id, "Nick", "about me", friendship_presence.Busy)
    as "the account, the nickname, the public note and the state"
}

pub fn entering_the_world_tells_the_who_index_its_row_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(_, entry) = game_connection_support.entered()
  assert who_support.index_tells(entry) == [enter(own_row())]
    as "one Enter tell"
  assert !list.any(support.effects_of(entry), fn(effect) {
    case effect {
      step.Watch(target: step.WhoIndex, ..) -> True
      OwnEffect(step.TellWatched(request: AskGame(TellWhoIndex(..)), ..)) ->
        True
      _ -> False
    }
  })
    as "and no watch of the index"
}

/// The dead test player takes the Holocrypt, a map change: the state, the steps and the unit
/// the new join gave.
fn map_changed() -> #(
  game_connection.State,
  List(ConnectionStep(Request)),
  UnitAddress,
) {
  let #(state, chosen) = game_connection_support.holocrypt_chosen()
  let #(state, joining) =
    game_connection_support.answer(
      state:,
      taken: chosen,
      outcome: step.Answer(FromGame(FromMap(map_message.Left))),
    )
  let #(_, joined) =
    game_connection_support.mapped(
      map_state: game_connection_support.map_after_a_stay(),
      taken: joining,
    )
  let #(state, back) =
    game_connection_support.answer(
      state:,
      taken: joining,
      outcome: step.Answer(FromGame(FromMap(joined))),
    )
  let assert map_message.Joined(address:, ..) = joined as "the map took them"
  #(state, [chosen, joining, back], address)
}

pub fn a_map_change_re_enters_without_ending_the_connection_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(state, changed, address) = map_changed()
  // The new map is lost, and the player is joined again.
  let #(state, saving) =
    map_loss_support.map_lost_at(
      state:,
      address:,
      ms: 2000,
      report: map_loss_support.report_with(health: None),
    )
  let #(state, rejoining) =
    map_loss_support.answered_at(
      state:,
      taken: saving,
      ms: 2000,
      outcome: game_connection_support.place_saved(),
    )
  let #(_, again) =
    map_loss_support.answered_at(
      state:,
      taken: rejoining,
      ms: 2000,
      outcome: step.Answer(
        FromGame(FromMap(game_connection_support.map_answer(rejoining))),
      ),
    )
  let steps = list.append(changed, [saving, rejoining, again])
  let assert [who_index.Enter(..) as first, who_index.Enter(..) as second] =
    list.flat_map(steps, who_support.index_tells)
    as "an Enter for the map change and one for the lost map, and no Exit"
  assert first.row.character_id == 42 && second.row.character_id == 42
  assert !list.any(steps, support.stops) as "the connection goes on"
}

/// The step and each one after it while the connection's asks are answered: a store ask with
/// the place saved, a map's with `Left`.
fn followed(
  state state: game_connection.State,
  taken taken: ConnectionStep(Request),
) -> List(ConnectionStep(Request)) {
  case support.asked(taken) {
    None -> [taken]
    Some(ask) -> {
      let outcome = case ask.request {
        AskStore(..) -> game_connection_support.place_saved()
        _ -> step.Answer(FromGame(FromMap(map_message.Left)))
      }
      let #(state, next) =
        game_connection_support.answer(state:, taken:, outcome:)
      [taken, ..followed(state:, taken: next)]
    }
  }
}

pub fn a_camp_tells_the_who_index_exit_with_its_connection_test() -> Nil {
  use <- owned_test.run(30_000)
  let exit = who_index.Exit(character_id: 42, connection: ConnectionId(1))
  let #(_, camp) =
    game_connection_support.camp_steps(
      state: game_connection_support.in_world(),
    )
  assert list.flat_map(camp, who_support.index_tells) == [exit]
  // A map change and a logout with no camp tell none: the index's watch ends the row of a
  // connection that ends.
  let #(_, changed, _) = map_changed()
  assert !list.any(list.flat_map(changed, who_support.index_tells), is_exit)
  let #(state, closed) =
    game_connection_support.feed(
      state: game_connection_support.in_world(),
      event: OwnEvent(step.PeerClosed),
    )
  assert !list.any(
    list.flat_map(followed(state:, taken: closed), who_support.index_tells),
    is_exit,
  )
  // The tell is no other process's.
  let request = AskGame(TellWhoIndex(message: exit))
  assert tell_route.told_to_a_connection(to: step.WhoIndex, request:)
    == Error(Nil)
  assert tell_route.told_to_a_unit(request:) == Error(Nil)
  assert unit_tell.told_to_the_map(request:) == Error(Nil)
}

/// The connection's step on the client's /who.
fn asked(
  state state: game_connection.State,
  ms ms: Int,
  terms terms: List(WhoTerm),
  groups groups: List(Int),
) -> #(game_connection.State, ConnectionStep(Request)) {
  let assert Ok(body) =
    who_request.encode(WhoRequest(terms:, group_values: groups))
    as "the request encodes"
  game_connection_support.at(
    state:,
    ms:,
    event: OwnEvent(
      step.Read(game_connection_support.world_message(
        message_id: who_request.message_id,
        body:,
      )),
    ),
  )
}

/// The reads of the who table the step asks for, in order.
fn reads(taken: ConnectionStep(Request)) -> List(Request) {
  list.filter_map(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(step.Tell(
        to: step.WhoTable,
        request: AskGame(ReadWho(..)) as request,
      )) -> Ok(request)
      _ -> Error(Nil)
    }
  })
}

/// The 0x95A answers the step writes.
fn answers(taken: ConnectionStep(Request)) -> List(WhoResponse) {
  game_connection_support.decoded(
    game_connection_support.written(taken:),
    who_response.message_id,
    who_response.decode,
  )
}

/// The connection's step on the players the table gave for its read.
fn given(
  state state: game_connection.State,
  taken taken: ConnectionStep(Request),
  players players: List(WhoPlayer),
) -> #(game_connection.State, ConnectionStep(Request)) {
  let assert [AskGame(ReadWho(asker:, request:, ..))] = reads(taken)
    as "the request reads the who table once"
  game_connection_support.feed(
    state:,
    event: OwnEvent(
      Woken(message: SentByWho(asker:, request:, found: Ok(players))),
    ),
  )
}

/// The names and the result of the one answer to the /who, the table giving `players`.
fn listed_names(
  terms terms: List(WhoTerm),
  groups groups: List(Int),
  players players: List(WhoPlayer),
) -> #(List(String), Int) {
  let #(state, taken) =
    asked(state: game_connection_support.in_world(), ms: 1000, terms:, groups:)
  assert answers(taken) == [] as "no answer before the table is read"
  let #(_, answered) = given(state:, taken:, players:)
  let assert [answer] = answers(answered) as "one 0x95A"
  #(list.map(answer.entries, fn(entry) { entry.name }), answer.result)
}

pub fn a_bare_who_answers_for_the_zone_it_was_asked_in_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(state, taken) =
    asked(
      state: game_connection_support.in_world(),
      ms: 1000,
      terms: [],
      groups: [],
    )
  // WorldZone rows: 6009 is under the top zone 4961, and 1304 is a top zone of its own.
  let #(state, _) =
    game_connection_support.read(
      state:,
      bytes: game_connection_support.zone_changed_message(old: 6009, new: 1304),
    )
  // The table filtered its rows by the zone of the request, so these are what it gives.
  let players = [
    WhoPlayer(..own_row(), character_id: 1, name: "Anna"),
    WhoPlayer(..own_row(), character_id: 2, name: "Bert", world_zone_id: 4961),
  ]
  let #(_, answered) = given(state:, taken:, players:)
  let assert [answer] = answers(answered) as "one 0x95A"
  assert list.map(answer.entries, fn(entry) { entry.name }) == ["Anna", "Bert"]
    as "the players of the zone the asker was in when it asked"
}

fn level(lowest: Int, top: Int) -> WhoTerm {
  who_term.Level(who_term_level.WhoTermLevel(lowest:, top:))
}

fn word(text: String, race_id race_id: Int) -> WhoTerm {
  who_term.Word(who_term_word.WhoTermWord(
    text:,
    race_id:,
    path: 4,
    class_id: 0,
    world_zone_id: 0,
    second_world_zone_id: 0,
  ))
}

pub fn who_terms_give_the_matching_rows_test() -> Nil {
  use <- owned_test.run(20_000)
  let anna =
    WhoPlayer(..own_row(), character_id: 1, name: "Anna", level: 10, path: 0)
  let bert = WhoPlayer(..own_row(), character_id: 2, name: "Bert", level: 19)
  let cora =
    WhoPlayer(
      ..own_row(),
      character_id: 3,
      name: "Cora",
      level: 20,
      race_id: 4,
      faction_id: 167,
      world_zone_id: 1304,
    )
  let players = [anna, bert, cora]
  // '10-19' sends 10 and 20, and 20 is not listed.
  assert listed_names(terms: [level(10, 20)], groups: [], players:)
    == #(["Anna", "Bert"], 0)
  // The terms of a group must all match.
  assert listed_names(
      terms: [who_support.player_named("r"), level(10, 20)],
      groups: [],
      players:,
    )
    == #(["Bert"], 0)
  // A player of any one group is listed: ("ann" and 10-19) or the word "cor".
  assert listed_names(
      terms: [
        who_support.player_named("ann"),
        level(10, 20),
        word("cor", race_id: 0),
      ],
      groups: [2],
      players:,
    )
    == #(["Anna", "Cora"], 0)
  // A bare word that the client resolved to a race matches the race, not the name (a guess).
  assert listed_names(terms: [word("ber", race_id: 4)], groups: [], players:)
    == #(["Cora"], 0)
  // A bare word that names nothing is a name.
  assert listed_names(terms: [word("ber", race_id: 0)], groups: [], players:)
    == #(["Bert"], 0)
}

pub fn a_who_with_no_table_answers_partial_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(state, taken) =
    asked(
      state: game_connection_support.in_world(),
      ms: 1000,
      terms: [],
      groups: [],
    )
  let assert [request] = reads(taken) as "the request reads the who table"
  let never_started = process.new_name("who_table_never_started")
  let assert Ok(message) = server.read_who_table(never_started, request)
    as "a missing table is a message for the connection, not a fault"
  let #(_, answered) =
    game_connection_support.feed(state:, event: OwnEvent(Woken(message:)))
  let assert [answer] = answers(answered) as "one 0x95A"
  assert answer.entries == []
  assert answer.result == 1 as "Partial, which is a guess"
}

pub fn a_who_answer_is_capped_cooled_down_and_holds_only_rows_the_client_keeps_test() -> Nil {
  use <- owned_test.run(30_000)
  let row = fn(id) {
    WhoPlayer(..own_row(), character_id: id, name: "P" <> int.to_string(id))
  }
  let fifty_one =
    int.range(from: 1, to: 52, with: [], run: fn(rows, id) { [row(id), ..rows] })
  // More than 50 match: the 50 lowest by character id, and Partial.
  assert listed_names(terms: [], groups: [], players: fifty_one)
    == #(
      list.sort(fifty_one, fn(a, b) {
        int.compare(a.character_id, b.character_id)
      })
        |> list.take(50)
        |> list.map(fn(player) { player.name }),
      1,
    )
  // The client drops a path above 3 and a zone with no row, so neither is sent.
  let no_path = WhoPlayer(..row(2), path: 4)
  let no_zone = WhoPlayer(..row(3), world_zone_id: 32_000)
  assert listed_names(terms: [level(1, 2)], groups: [], players: [
      row(1),
      no_path,
      no_zone,
    ])
    == #(["P1"], 0)
  // Ten requests in 60 seconds read the table; the 11th in them does not.
  let state =
    int.range(
      from: 0,
      to: 10,
      with: game_connection_support.in_world(),
      run: fn(state, _) {
        let #(state, taken) = asked(state:, ms: 1000, terms: [], groups: [])
        assert list.length(reads(taken)) == 1
        state
      },
    )
  let #(_, refused) = asked(state:, ms: 60_999, terms: [], groups: [])
  assert reads(refused) == []
  let assert [answer] = answers(refused) as "answered at once"
  assert answer.entries == []
  assert answer.result == 2 as "UnderCooldown"
}

/// The timer of the row told again, which no other timer of the connection has.
const resend_timer = TimerId(23)

fn starts_resend(taken: ConnectionStep(Request)) -> Bool {
  list.contains(
    support.effects_of(taken),
    OwnEffect(StartTimer(timer: resend_timer, after_ms: 60_000)),
  )
}

pub fn the_who_row_is_resent_every_minute_until_a_camp_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(state, entry) = game_connection_support.entered()
  assert starts_resend(entry) as "the entry starts the timer"
  let #(state, first) =
    game_connection_support.fired_at(state:, timer: resend_timer, ms: 61_000)
  assert who_support.index_tells(first) == [enter(own_row())]
    as "the whole row again"
  assert starts_resend(first)
  let #(state, second) =
    game_connection_support.fired_at(state:, timer: resend_timer, ms: 121_000)
  assert who_support.index_tells(second) == [enter(own_row())]
  assert starts_resend(second)
  let #(state, camp) = game_connection_support.camp_steps(state:)
  assert list.any(camp, fn(taken) {
    list.contains(
      support.effects_of(taken),
      OwnEffect(CancelTimer(resend_timer)),
    )
  })
    as "the camp cancels the timer"
  let #(_, after) =
    game_connection_support.fired_at(state:, timer: resend_timer, ms: 181_000)
  assert who_support.index_tells(after) == []
    as "a timer that fired anyway tells nothing"
}
