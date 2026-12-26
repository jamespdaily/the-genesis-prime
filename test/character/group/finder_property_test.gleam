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
//// - `opcode.0x5b4`, `0x5da`: the client leaves a queue only with an entry, and a match only
////   while it holds a joined match type.

import genesis_prime/data/message/finder_match_entered
import genesis_prime/data/message/finder_match_joined
import genesis_prime/data/message/finder_match_ready
import genesis_prime/data/message/finder_result
import genesis_prime/data/message/finder_state
import genesis_prime/data/message/match_queue_result
import genesis_prime/data/message/match_type
import genesis_prime/platform/groups/finder_rule.{
  InCheck, InQueue, Matched, Nowhere,
}
import genesis_prime/platform/groups/groups_rule
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{TimerId}
import gleam/list
import gleam/option.{None, Some}
import qcheck
import support/connection_rule_support as support
import support/dungeon_scene_support
import support/finder_scene_support.{type Scene} as scenes
import support/groups_rule_support as groups
import tools/owned_test

const players = [1, 2, 3, 4, 5]

/// The client's flags: a Dungeon queue entry, the joined match type (16 is none), whether a
/// match is ready with the players still to accept it, and the match's map (0 is none).
type Model {
  Model(entry: Bool, joined: Int, window: Bool, waiting: Int, map: Int)
}

fn model(scene: Scene, number: Int) -> Model {
  list.fold(
    scenes.frames(scene, number),
    Model(entry: False, joined: 16, window: False, waiting: 0, map: 0),
    read,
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

fn read(model: Model, frame: Frame) -> Model {
  case frame.message_id {
    0x5df -> Model(..model, entry: True)
    0x5e3 -> {
      let assert Ok(state) = finder_state.decode(frame.body)
      let model = Model(..model, entry: state.queued_dungeon == 1)
      let joined = match_type.to_value(state.joined_match_type)
      case ends(state.status) {
        True if model.joined != 16 -> ended(model)
        True -> model
        False -> Model(..model, joined:)
      }
    }
    0x5e1 -> {
      let assert Ok(result) = finder_result.decode(frame.body)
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
      Model(..model, window: False, waiting: 0, map: match.matching_game_map_id)
    }
    0x5bf -> {
      let assert Ok(match) = finder_match_entered.decode(frame.body)
      Model(..model, map: match.matching_game_map_id)
    }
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
    _ -> scene
  }
}

/// The scenes a run starts from: no one queued, two queued, two in a ready check, a match of
/// two with a third queued, and a match of one.
fn starts() -> List(Scene) {
  let fresh = scenes.new(5)
  let queued = fresh |> scenes.queue(1) |> scenes.queue(2)
  let check = scenes.after(queued, 45_000)
  let matched = check |> scenes.accept(1) |> scenes.accept(2) |> scenes.queue(3)
  let alone =
    fresh |> scenes.queue(1) |> scenes.after(45_000) |> scenes.accept(1)
  [fresh, queued, check, matched, alone]
}

/// The starts, checked: the property runs reach a match, so none of them holds for want of
/// one.
fn reached_starts() -> List(Scene) {
  let all = starts()
  let assert [_, _, check, matched, alone] = all
  assert scenes.held(check, 1) == InCheck as "the runs start in a ready check"
  assert scenes.held(matched, 1) == Matched(alone: False)
    && scenes.held(matched, 3) == InQueue
    as "the runs start in a match"
  assert scenes.held(alone, 1) == Matched(alone: True)
  all
}

fn runs() -> qcheck.Generator(#(Int, List(#(Int, Int, Int)))) {
  qcheck.tuple2(
    qcheck.bounded_int(from: 0, to: 4),
    qcheck.list_from(qcheck.tuple3(
      qcheck.bounded_int(from: 0, to: 19),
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
      // A new service sends nothing of the old one's matches.
      let after = case event {
        #(15, _, 1) -> forgotten_notices(after)
        _ -> after
      }
      check(scene, after)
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
    over(from, run, fn(_, scene) {
      list.each(online(scene), fn(number) {
        let held = scenes.held(scene, number)
        let client = model(scene, number)
        assert #(number, may_queue(client)) == #(number, held == Nowhere)
        case held {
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
            assert client.joined != 16 && client.map == scenes.kel_voreth_map
              as "a matched player has a joined type and the match panel"
          }
        }
        case held {
          Nowhere -> Nil
          _ -> {
            let button = case client.entry {
              True -> scenes.leave_queues()
              False -> scenes.leave_match()
            }
            let out = scenes.press(scene, number, button)
            assert #(
                number,
                scenes.held(out, number),
                may_queue(model(out, number)),
              )
              == #(number, Nowhere, True)
          }
        }
      })
    })
  })
}

/// Whether the notices follow one ready check and one match at a time.
fn one_place(notices: List(finder_rule.Notice)) -> Bool {
  list.fold(notices, Some(#(False, False)), fn(at, notice) {
    case at, notice {
      None, _ -> None
      Some(#(False, False)), finder_rule.MatchFound(..) -> Some(#(True, False))
      _, finder_rule.MatchFound(..) -> None
      Some(#(True, _)), finder_rule.MemberAccepted -> at
      _, finder_rule.MemberAccepted -> None
      Some(#(True, match)), finder_rule.DroppedFromCheck(..)
      | Some(#(True, match)), finder_rule.CheckCancelled
      -> Some(#(False, match))
      _, finder_rule.DroppedFromCheck(..) | _, finder_rule.CheckCancelled ->
        None
      Some(#(True, False)), finder_rule.MatchStarted(..) -> Some(#(False, True))
      _, finder_rule.MatchStarted(..) -> None
      Some(#(check, _)), finder_rule.MatchShown(..) -> Some(#(check, True))
      Some(#(check, _)), finder_rule.MatchLeft -> Some(#(check, False))
      Some(_), finder_rule.Queued(..)
      | Some(_), finder_rule.Refused(..)
      | Some(_), finder_rule.LeftQueue
      -> at
    }
  })
  != None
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
  qcheck.given(runs(), fn(run) {
    over(from, run, fn(_, scene) {
      list.each(online(scene), fn(number) {
        assert one_place(scenes.notices(scene, number))
        case scenes.held(scene, number) {
          Matched(alone: False) -> {
            assert scenes.group_id(scene, number) != 0
              as "a player of a match of two or more is in its party"
          }
          _ -> Nil
        }
        case scenes.held(scene, number), scenes.seat(scene, number).connection {
          InCheck, _ | _, None -> Nil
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
