//// The group finder over random orders of what five players, their parties, their connections,
//// the service and time do (`support/finder_scene_support`). A small model of the client's
//// flags is built from the frames each player was sent since its login. Expected values come
//// from these places.
//// - `opcode.0x5df`, `0x5e3`: the queue entry and the joined match type. `0x5e1`, `0x5e3`: the
////   statuses 0 and 10 to 15 end the match the client holds; result 23 closes the ready window.
//// - `opcode.0x5ca`, `0x5cc`, `0x5bc`, `0x5c6`, `0x5dc`: the ready window, its count of those
////   still to accept, and the match. `ui.matchmaker_panel`: the match panel shows while the
////   client holds the match's map.
//// - `0x1405c48e0`: the client queues again only with no entry, no match and none ready.
//// - `opcode.0x5f1`, `0x5e3.status`: a role check runs from 0x5f1 to 0x5df or a status 0, 1,
////   6 or 10 and above.
//// - `opcode.0x5b6`: only a group's leader leaves the group's queue; a member leaves it by
////   leaving the group.
//// - `opcode.0x5b4`, `0x5da`: the client leaves a queue only with an entry, and a match only
////   while it holds a joined match type.
//// - `opcode.0x614`, `0x621`: a vote starts, and the client holds it; the starter's holds no
////   kick. `0x60d`, `0x612`, `0x61a`, `0x61f`: it is over. `0x1405c0760`: ending the match
////   clears the held votes. `ui.vote_windows`: the add-on's windows close at a vote's end and
////   on entering or leaving the dungeon (`0x5bf`, `0x5c0`), not at `0x5dc`.
//// - `Spell4.pve_deserter`: walking out of an unfinished dungeon bars the queue for 15
////   minutes.

import genesis_prime/character/group/group
import genesis_prime/data/message/finder_asked.{type FinderAsked}
import genesis_prime/data/message/finder_kick_vote_started
import genesis_prime/data/message/finder_match_entered
import genesis_prime/data/message/finder_match_joined
import genesis_prime/data/message/finder_match_ready
import genesis_prime/data/message/finder_result
import genesis_prime/data/message/finder_state
import genesis_prime/data/message/match_queue_result
import genesis_prime/data/message/match_type
import genesis_prime/platform/groups/finder_rule.{
  Added, Alone, InCheck, InQueue, InRoleCheck, Matched, Nowhere, WithParty,
}
import genesis_prime/platform/groups/groups_rule
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{TimerId}
import gleam/list
import gleam/option.{type Option, None, Some}
import qcheck
import support/connection_rule_support as support
import support/dungeon_scene_support
import support/finder_scene_support.{type Scene} as scenes
import support/groups_rule_support as groups
import tools/owned_test

const players = [1, 2, 3, 4, 5]

/// The client's flags: a Dungeon queue entry, the joined match type (16 is none), whether a
/// match is ready with the players still to accept it, the match's map (0 is none), whether
/// a role check runs, whether it is in the dungeon, and the vote it holds and the one whose
/// window it shows.
type Model {
  Model(
    entry: Bool,
    joined: Int,
    window: Bool,
    waiting: Int,
    map: Int,
    role_check: Bool,
    inside: Bool,
    held_vote: Bool,
    window_vote: Bool,
  )
}

fn model(scene: Scene, number: Int) -> Model {
  list.fold(
    scenes.frames(scene, number),
    Model(
      entry: False,
      joined: 16,
      window: False,
      waiting: 0,
      map: 0,
      role_check: False,
      inside: False,
      held_vote: False,
      window_vote: False,
    ),
    fn(model, frame) { read(model, number, frame) },
  )
}

/// Whether the status of 0x5e1 or 0x5e3 ends the match the client holds.
fn ends(status: Int) -> Bool {
  status == 0 || status >= 10
}

/// The client forgets the match it holds.
fn ended(model: Model) -> Model {
  Model(..model, joined: 16, map: 0)
}

/// Whether the status of 0x5e1 or 0x5e3 ends a role check.
fn ends_role_check(status: Int) -> Bool {
  ends(status) || status == 1 || status == 6
}

/// The client holds a vote and shows its window.
fn voting(model: Model) -> Model {
  Model(..model, held_vote: True, window_vote: True)
}

fn vote_over(model: Model) -> Model {
  Model(..model, held_vote: False, window_vote: False)
}

fn read(model: Model, number: Int, frame: Frame) -> Model {
  case frame.message_id {
    0x5f1 -> Model(..model, role_check: True)
    0x5df -> Model(..model, entry: True, role_check: False)
    0x5e3 -> {
      let assert Ok(state) = finder_state.decode(frame.body)
      let model =
        Model(
          ..model,
          entry: state.queued_dungeon == 1,
          role_check: model.role_check && !ends_role_check(state.status),
        )
      let joined = match_type.to_value(state.joined_match_type)
      case ends(state.status) {
        True if model.joined != 16 -> ended(Model(..model, held_vote: False))
        True -> Model(..model, held_vote: False)
        False -> Model(..model, joined:)
      }
    }
    0x5e1 -> {
      let assert Ok(result) = finder_result.decode(frame.body)
      let model =
        Model(
          ..model,
          role_check: model.role_check && !ends_role_check(result.status),
        )
      let model = case result.result == match_queue_result.NotWaitingToAccept {
        True -> Model(..model, window: False, waiting: 0)
        False -> model
      }
      case ends(result.status) && model.joined != 16 {
        True -> ended(model)
        False -> model
      }
    }
    0x5ca -> {
      let assert Ok(ready) = finder_match_ready.decode(frame.body)
      Model(..model, window: True, waiting: ready.allies_waiting)
    }
    0x5cc -> Model(..model, waiting: model.waiting - 1)
    0x5bc -> Model(..model, window: False, waiting: 0)
    0x5c6 -> {
      let assert Ok(match) = finder_match_joined.decode(frame.body)
      // A window left from the match before stays open until the player enters this one,
      // a stated gap, so it is not counted against this one's votes.
      Model(
        ..model,
        window: False,
        waiting: 0,
        map: match.matching_game_map_id,
        inside: False,
        window_vote: False,
      )
    }
    0x5bf -> {
      let assert Ok(match) = finder_match_entered.decode(frame.body)
      Model(
        ..model,
        map: match.matching_game_map_id,
        inside: True,
        window_vote: False,
      )
    }
    0x5c0 -> Model(..model, inside: False, window_vote: False)
    0x614 -> {
      let assert Ok(vote) = finder_kick_vote_started.decode(frame.body)
      case vote.starter_character_id == groups.id(number).character_id {
        True -> model
        False -> voting(model)
      }
    }
    0x621 -> voting(model)
    0x60d | 0x612 | 0x61a | 0x61f -> vote_over(model)
    0x5dc -> ended(model)
    _ -> model
  }
}

fn may_queue(model: Model) -> Bool {
  !model.entry && model.joined == 16 && !model.window
}

fn online(scene: Scene) -> List(Int) {
  list.filter(players, fn(number) {
    scenes.seat(scene, number).connection != None
  })
}

/// The roles a queue of the random orders offers: damage, or the class's other role.
fn role(number: Int, pick: Int) -> Int {
  case pick % 2, scenes.class_of(number) {
    1, _ -> 4
    _, 3 | _, 4 | _, 7 -> 2
    _, _ -> 1
  }
}

/// The maps a queue of the random orders names: 8 and 12 are above the players' level 30.
fn maps(pick: Int) -> List(Int) {
  case pick {
    1 -> [11]
    2 -> [10, 11]
    3 -> [10]
    4 -> [8, 11]
    _ -> [11, 10]
  }
}

/// One thing that happens: its kind, the player it happens to and a second number.
fn happens(scene: Scene, event: #(Int, Int, Int)) -> Scene {
  let #(kind, a, b) = event
  let group = groups_rule.GroupId(scenes.group_id(scene, a))
  let connected = scenes.seat(scene, a).connection != None
  let grouped = connected && scenes.group_id(scene, a) != 0
  case kind {
    0 | 1 -> scenes.queue_as(scene, a, role(a, b))
    2 if b > 2 -> scenes.press(scene, a, scenes.leave_queues())
    2 -> scenes.press(scene, a, scenes.leave_queue(match_type.Dungeon))
    3 | 4 -> scenes.accept(scene, a)
    5 -> scenes.refuse(scene, a)
    6 -> {
      let ms = case b {
        1 -> 1000
        2 -> 44_999
        3 -> 60_000
        4 -> 30_000
        5 -> finder_rule.penalty_ms
        _ -> 45_000
      }
      list.fold(players, scenes.after(scene, ms), scenes.retry)
    }
    7 -> scenes.disconnect(scene, a)
    // A login, or a second one over a live connection.
    8 -> scenes.log_in(scene, a)
    9 if a != b ->
      scenes.tell(
        scene,
        a,
        groups_rule.Offer(from: groups.card(a), to: groups.card(b)),
      )
    10 if a != b -> scenes.invite(scene, a, b)
    11 if grouped ->
      scenes.tell(scene, a, groups_rule.Leave(from: groups.id(a), group:))
    12 if grouped ->
      scenes.tell(
        scene,
        a,
        groups_rule.Kick(from: groups.id(a), group:, member: groups.id(b)),
      )
    13 if grouped ->
      scenes.tell(scene, a, groups_rule.Disband(from: groups.id(a), group:))
    14 -> scenes.press(scene, a, scenes.leave_match())
    15 if b == 1 -> scenes.lose_service(scene)
    16 if connected -> scenes.camp(scene, a)
    17 if connected -> {
      let map = case b {
        1 | 2 -> dungeon_scene_support.group_copy(scenes.group_id(scene, a))
        3 -> scenes.own_copy(a)
        _ -> scenes.open_world
      }
      scenes.arrive(scene, a, map)
    }
    18 -> scenes.press(scene, a, scenes.teleport())
    19 -> scenes.press(scene, a, scenes.queue_as_group_asked())
    20 -> scenes.press(scene, a, scenes.party_queue(maps(b), role(a, b)))
    21 -> scenes.press(scene, a, scenes.random_queue(role(a, b)))
    22 -> scenes.press(scene, a, scenes.random_party_queue(role(a, b)))
    23 | 24 | 25 -> scenes.takes(scene, a, role(a, b))
    26 if b > 2 -> scenes.press(scene, a, scenes.role_answer(0, 0))
    26 -> scenes.press(scene, a, scenes.role_answer(1, 0))
    27 -> scenes.press(scene, a, scenes.leave_party_queue())
    28 -> scenes.press(scene, a, scenes.maps_queue(maps(b), role(a, b)))
    29 | 30 if connected -> scenes.start_kick(scene, a, b)
    31 | 32 if connected -> scenes.kick_vote(scene, a, b, True)
    33 if connected -> scenes.kick_vote(scene, a, b, False)
    34 if connected -> scenes.start_disband(scene, a)
    35 | 36 if connected -> scenes.disband_vote(scene, a, b > 1)
    37 if connected && b == 1 -> scenes.finishes(scene, a)
    _ -> scene
  }
}

/// The scenes a run starts from: no one queued, two queued, two in a ready check, a match of
/// two with a third queued, a match of one, a party of two in its role check, in the queue and
/// in a match, a match of one that a random queue put in Stormtalon's Lair, and a match of
/// four inside its dungeon, with no vote, with a kick vote and with a disband vote.
fn starts() -> List(Scene) {
  let fresh = scenes.new(5)
  let queued = fresh |> scenes.queue(1) |> scenes.queue(2)
  let check = scenes.after(queued, 45_000)
  let matched = check |> scenes.accept(1) |> scenes.accept(2) |> scenes.queue(3)
  let alone =
    fresh |> scenes.queue(1) |> scenes.after(45_000) |> scenes.accept(1)
  let asked =
    fresh
    |> scenes.invite(1, 2)
    |> scenes.press(1, scenes.party_queue([11], 4))
  let party = asked |> scenes.takes(1, 4) |> scenes.takes(2, 4)
  let kept =
    party |> scenes.after(45_000) |> scenes.accept(1) |> scenes.accept(2)
  let random =
    fresh
    |> scenes.press(1, scenes.random_queue(4))
    |> scenes.after(45_000)
    |> scenes.accept(1)
  let four =
    [1, 2, 3, 4]
    |> list.fold(fresh, scenes.queue)
    |> scenes.after(45_000)
    |> scenes.accept_all([1, 2, 3, 4])
    |> scenes.inside([1, 2, 3, 4])
  [
    fresh,
    queued,
    check,
    matched,
    alone,
    asked,
    party,
    kept,
    random,
    four,
    scenes.start_kick(four, 2, 4),
    scenes.start_disband(four, 2),
  ]
}

/// The starts, checked: the property runs reach a match, so none of them holds for want of
/// one.
fn reached_starts() -> List(Scene) {
  let all = starts()
  let assert [
    _,
    _,
    check,
    matched,
    alone,
    asked,
    party,
    kept,
    random,
    four,
    kicking,
    disbanding,
  ] = all
  assert scenes.held(four, 4) == Matched(Added) && model(four, 4).inside
    as "the runs start in a match of four"
  assert model(kicking, 1).window_vote && model(disbanding, 1).window_vote
    as "the runs start with a vote running"
  assert scenes.held(check, 1) == InCheck as "the runs start in a ready check"
  assert scenes.held(asked, 2) == InRoleCheck
    as "the runs start in a role check"
  assert scenes.held(party, 2) == InQueue
    as "the runs start with a party queued"
  assert scenes.held(kept, 2) == Matched(WithParty)
    as "the runs start with a party matched"
  assert scenes.held(matched, 1) == Matched(Added)
    && scenes.held(matched, 3) == InQueue
    as "the runs start in a match"
  assert scenes.held(alone, 1) == Matched(Alone)
  assert scenes.held(random, 1) == Matched(Alone)
    && matched_map(random, 1) == Some(10)
    as "the runs start in a match of another dungeon than Kel Voreth"
  all
}

fn runs() -> qcheck.Generator(#(Int, List(#(Int, Int, Int)))) {
  qcheck.tuple2(
    qcheck.bounded_int(from: 0, to: 11),
    qcheck.list_from(qcheck.tuple3(
      qcheck.bounded_int(from: 0, to: 37),
      qcheck.bounded_int(from: 1, to: 5),
      qcheck.bounded_int(from: 1, to: 5),
    )),
  )
}

/// Runs the events from one of the starts, checking each step with `check`, given the scene
/// before and after.
fn over(
  from: List(Scene),
  run: #(Int, List(#(Int, Int, Int))),
  check: fn(Scene, Scene) -> Nil,
) -> Nil {
  let #(at, events) = run
  let assert [start, ..] = list.drop(from, at)
  let _last =
    list.fold(events, start, fn(scene, event) {
      let after = happens(scene, event)
      // A new service sends nothing of the old one's matches and closes none of their
      // windows, a stated gap, so that step is not compared with the one before it.
      let #(before, after) = case event {
        #(15, _, 1) -> {
          let after = forgotten_notices(after)
          #(after, after)
        }
        _ -> #(scene, after)
      }
      check(before, after)
      after
    })
  Nil
}

fn forgotten_notices(scene: Scene) -> Scene {
  list.fold(players, scene, scenes.forget_notices)
}

pub fn nobody_is_held_in_a_queue_or_a_match_test() -> Nil {
  use <- owned_test.run(60_000)
  let from = reached_starts()
  qcheck.given(runs(), fn(run) {
    over(from, run, fn(before, scene) {
      votes_end_with_their_match(before, scene)
      list.each(online(scene), fn(number) {
        let held = scenes.held(scene, number)
        let client = model(scene, number)
        assert #(number, may_queue(client) && !client.role_check)
          == #(number, held == Nowhere)
        case held {
          InRoleCheck -> {
            assert client.role_check && !client.entry
              as "a player in a role check runs one, with no entry"
          }
          Nowhere -> {
            assert client.map == 0 as "a player in no match has no match panel"
          }
          InQueue -> {
            assert client.entry as "a queued player has an entry"
          }
          InCheck -> {
            assert client.entry && client.window && client.waiting > 0
              as "a player in a ready check waits for somebody"
          }
          Matched(..) -> {
            assert client.joined != 16
              && Some(client.map) == matched_map(scene, number)
              as "a matched player has a joined type and the match panel"
          }
        }
        case held, scenes.group_id(scene, number) {
          Nowhere, _ -> Nil
          Matched(..), _ -> freed(scene, number, scenes.leave_match())
          InQueue, 0 | InCheck, 0 | InRoleCheck, 0 ->
            freed(scene, number, scenes.leave_queues())
          InQueue, _ | InCheck, _ | InRoleCheck, _ -> party_freed(scene, number)
        }
      })
    })
  })
}

/// No held vote outlives its match, and while the service runs no window outlives it for a
/// player in the dungeon: none is open once its match is over, or, in a match that goes on,
/// after a vote's 30 seconds.
fn votes_end_with_their_match(before: Scene, after: Scene) -> Nil {
  list.each(online(after), fn(number) {
    let client = model(after, number)
    case scenes.held(after, number) {
      Nowhere -> {
        assert #(number, client.held_vote) == #(number, False)
        case matched(before, number) && model(before, number).inside {
          True -> {
            assert #(number, client.window_vote) == #(number, False)
          }
          False -> Nil
        }
      }
      _ -> Nil
    }
  })
  let later = scenes.after(after, 30_000)
  list.each(online(later), fn(number) {
    case matched(later, number) {
      True -> {
        assert #(number, model(later, number).window_vote) == #(number, False)
      }
      False -> Nil
    }
  })
}

/// Whether the player has a wait left: a login is told of it (0x05D9). Asked of a login and
/// not of a queue, whose refusal is one of the things checked.
fn barred(scene: Scene, number: Int) -> Bool {
  scenes.ids_of(scenes.log_in(scenes.cleared(scene), number), number, [0x5d9])
  != []
}

/// The party the service holds the player in, as a login is told it: the client of a player
/// who camped holds none, while the player keeps its place in the party and the match.
fn party(scene: Scene, number: Int) -> Int {
  scenes.group_id(scenes.log_in(scene, number), number)
}

/// Only a player who walked out of its match with another of it connected, or was voted out,
/// is barred, and a barred player is in no role check, queue or ready check.
fn only_who_walked_out_is_barred(before: Scene, after: Scene) -> Nil {
  list.each(players, fn(number) {
    case barred(after, number) {
      False -> Nil
      True -> {
        assert #(number, scenes.held(after, number)) == #(number, Nowhere)
        case barred(before, number) {
          True -> Nil
          False -> {
            let party = party(before, number)
            assert matched(before, number)
              && list.any(online(before), fn(other) {
                other != number
                && matched(before, other)
                && scenes.group_id(before, other) == party
              })
              as "it left a match that another player was connected to"
          }
        }
      }
    }
  })
}

fn free(scene: Scene, number: Int) -> Nil {
  assert #(
      number,
      scenes.held(scene, number),
      may_queue(model(scene, number)),
      model(scene, number).role_check,
    )
    == #(number, Nowhere, True, False)
}

fn freed(scene: Scene, number: Int, button: FinderAsked) -> Nil {
  free(scenes.press(scene, number, button), number)
}

/// A party's place: the leader's 0x5b4 frees every member, and a member is freed by leaving
/// the party.
fn party_freed(scene: Scene, number: Int) -> Nil {
  let assert Some(group.Membership(leader:, ..)) =
    scenes.seat(scene, number).group.membership
    as "a player of a party's place is in a party"
  let own = scenes.group_id(scene, number)
  let out = scenes.press(scene, leader.character_id, scenes.leave_queues())
  list.each(online(scene), fn(member) {
    case scenes.group_id(scene, member) == own {
      True -> free(out, member)
      False -> Nil
    }
  })
  case leader.character_id == number {
    True -> Nil
    False ->
      free(
        scenes.tell(
          scene,
          number,
          groups_rule.Leave(
            from: groups.id(number),
            group: groups_rule.GroupId(own),
          ),
        ),
        number,
      )
  }
}

/// Whether the notices follow one role check, one ready check and one match at a time.
fn one_place(notices: List(finder_rule.Notice(groups_rule.Identity))) -> Bool {
  list.fold(notices, Some(At(False, False, False)), fn(at, notice) {
    case at {
      None -> None
      Some(at) -> next(at, notice)
    }
  })
  != None
}

type At {
  At(role_check: Bool, check: Bool, matched: Bool)
}

fn next(
  at: At,
  notice: finder_rule.Notice(groups_rule.Identity),
) -> Option(At) {
  case notice, at {
    finder_rule.AsksRoles(..), At(False, False, False) ->
      Some(At(..at, role_check: True))
    finder_rule.AsksRoles(..), _ -> None
    finder_rule.MemberRoles(..), At(role_check: True, ..) -> Some(at)
    finder_rule.RoleCheckFailed(..), At(role_check: True, ..) ->
      Some(At(..at, role_check: False))
    finder_rule.MemberRoles(..), _ | finder_rule.RoleCheckFailed(..), _ -> None
    finder_rule.Queued(..), _ -> Some(At(..at, role_check: False))
    finder_rule.MatchFound(..), At(False, False, False) ->
      Some(At(..at, check: True))
    finder_rule.MatchFound(..), _ -> None
    finder_rule.MemberAccepted, At(check: True, ..) -> Some(at)
    finder_rule.MemberAccepted, _ -> None
    finder_rule.DroppedFromCheck(..), At(check: True, ..)
    | finder_rule.CheckCancelled, At(check: True, ..)
    -> Some(At(..at, check: False))
    finder_rule.DroppedFromCheck(..), _ | finder_rule.CheckCancelled, _ -> None
    finder_rule.MatchStarted(..), At(check: True, matched: False, ..) ->
      Some(At(..at, check: False, matched: True))
    finder_rule.MatchStarted(..), _ -> None
    finder_rule.MatchShown(..), _ -> Some(At(..at, matched: True))
    finder_rule.MatchLeft, _ -> Some(At(..at, matched: False))
    finder_rule.Refused(..), _
    | finder_rule.LeftQueue, _
    | finder_rule.PartyLeftQueue(..), _
    | finder_rule.MatchFinished, _
    | finder_rule.PenaltyLeft(..), _
    | finder_rule.Voting(..), _
    -> Some(at)
  }
}

/// Whether the input changes neither the service nor what anyone is sent.
fn changes_nothing(
  scene: Scene,
  done: #(groups_rule.State, groups.Step),
) -> Bool {
  done.0 == scene.service && support.sends(done.1) == []
}

pub fn a_player_is_in_one_place_of_the_finder_test() -> Nil {
  use <- owned_test.run(60_000)
  let from = reached_starts()
  // The target of the vote camps, and is then voted out: too rare for the random orders.
  over(from, #(10, [#(16, 4, 1), #(31, 1, 4)]), only_who_walked_out_is_barred)
  qcheck.given(runs(), fn(run) {
    over(from, run, fn(before, scene) {
      only_who_walked_out_is_barred(before, scene)
      list.each(online(scene), fn(number) {
        assert one_place(scenes.notices(scene, number))
        case scenes.held(scene, number) {
          Matched(Added) | Matched(WithParty) -> {
            assert scenes.group_id(scene, number) != 0
              as "a player of a match of two or more is in its party"
          }
          _ -> Nil
        }
        case scenes.held(scene, number), scenes.seat(scene, number).connection {
          InCheck, _ | InRoleCheck, _ | _, None -> Nil
          _, Some(connection) -> {
            let accept =
              groups_rule.Finds(
                card: groups.card(number),
                ask: finder_rule.Answer(accept: True),
              )
            assert changes_nothing(
              scene,
              groups.told(state: scene.service, connection:, command: accept),
            )
              as "an accept with no check changes nothing"
          }
        }
      })
      list.each(scene.over, fn(timer) {
        assert changes_nothing(
          scene,
          groups.fired(state: scene.service, timer: TimerId(timer)),
        )
          as "a timer that was cancelled or taken changes nothing"
      })
    })
  })
}

/// The map of the match the service last told the player of.
fn matched_map(scene: Scene, number: Int) -> Option(Int) {
  list.fold(scenes.notices(scene, number), None, fn(map, notice) {
    case notice {
      finder_rule.MatchStarted(matching_game_map_id:, ..)
      | finder_rule.MatchShown(matching_game_map_id:) ->
        Some(matching_game_map_id)
      _ -> map
    }
  })
}

fn matched(scene: Scene, number: Int) -> Bool {
  case scenes.held(scene, number) {
    Matched(..) -> True
    _ -> False
  }
}

pub fn no_state_frame_ends_a_match_that_goes_on_test() -> Nil {
  use <- owned_test.run(60_000)
  let from = reached_starts()
  qcheck.given(runs(), fn(run) {
    over(from, run, fn(before, after) {
      list.each(online(after), fn(number) {
        case matched(before, number) && matched(after, number) {
          False -> Nil
          True -> {
            // A login's client has no frame of before.
            let old = case
              scenes.seat(before, number).connection
              == scenes.seat(after, number).connection
            {
              True -> list.length(scenes.frames(before, number))
              False -> 0
            }
            list.each(list.drop(scenes.frames(after, number), old), fn(frame) {
              let status = case frame.message_id {
                0x5e1 -> {
                  let assert Ok(result) = finder_result.decode(frame.body)
                  Some(result.status)
                }
                0x5e3 -> {
                  let assert Ok(state) = finder_state.decode(frame.body)
                  Some(state.status)
                }
                _ -> None
              }
              case status {
                Some(status) -> {
                  assert !ends(status)
                }
                None -> Nil
              }
            })
          }
        }
      })
    })
  })
}
