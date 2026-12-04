//// What the host does with the unit that is a process of its own (layer: the host's rule, with
//// the messages a unit sends it; no process): it watches the unit before it tells it to begin,
//// ends the connection with reason 8 when the unit is lost, ended without a leave or never
//// started, and drops every message of a unit it does not hold. The unit's own decisions are
//// `unit_take_test`'s and `unit_process_test`'s. Expected values come from these places.
//// - The Design of #1483, 4.2, 4.2a and 4.8 (D11): the host takes the unit's end from its last
////   message, a watch end with none is the unit's loss, and a message of another unit is dropped.
//// - The client: 0x036A with reason 8 is "Lost connection with user server"
////   (`disconnect_reason.LostUserServer`), which the host tells when the unit is gone.

import character/world_entry_support
import genesis_prime/character/message as character_message
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/disconnect_notice
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/platform/step/step.{
  Input, Now, OwnEffect, OwnEvent, Watch, WatchEnded, Woken,
}
import genesis_prime/platform/store/store
import genesis_prime/shared/spell/sprint as sprint_rule
import genesis_prime/shared/unit/unit_carried
import genesis_prime/shared/unit/unit_report
import genesis_prime/unit/exchange.{FromMap, SentToCharacter, SentToLink}
import genesis_prime/unit/mail
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/process as unit_process
import genesis_prime/unit/start.{Placement, UnitLaunch}
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import map/map_support
import root/unit_take_support
import shared/creature/spawn_support
import support/connection_rule_support as support
import support/game_connection_support
import support/place_support
import tools/owned_test
import unit/life/player_life_support

fn now() -> step.Now {
  Now(monotonic_ms: support.now_ms, filetime: game_connection_support.filetime)
}

fn the_last_report() -> unit_report.Report {
  unit_report.Report(
    revision: 1,
    place: player_life_support.place(),
    health: None,
  )
}

/// The player in the world, with its unit's address.
fn in_the_world() -> #(game_connection.State, UnitAddress) {
  #(game_connection_support.in_world(), game_connection_support.own_address())
}

/// The connection's step on the unit's message `message`, at the time `stamp`.
fn told(
  state state: game_connection.State,
  message message: exchange.Message,
) -> #(game_connection.State, step.ConnectionStep(exchange.Request)) {
  game_connection_support.feed(state:, event: OwnEvent(Woken(message:)))
}

pub fn the_host_watches_the_unit_of_the_map_answer_before_it_tells_it_to_begin_test() -> Nil {
  use <- owned_test.run(20_000)
  // The step that takes the map's answer, as the rule decides it with no unit beside it: the
  // watch on the unit comes before the tell that begins it, so a unit that ends in between is seen
  // to end (Design 4.2, D11).
  let #(state, joining) = game_connection_support.joining()
  let answer = game_connection_support.map_answer(joining)
  let assert Some(ask) = support.asked(joining) as "the step asks the map"
  let #(_, step) =
    game_connection.step(
      state,
      Input(
        now: now(),
        event: OwnEvent(step.Answered(
          ask: ask.ask,
          outcome: step.Answer(connection_exchange.FromGame(FromMap(answer))),
        )),
      ),
    )
  let assert map_message.Joined(address: joined_address, ..) = answer
    as "the map took the player"
  let effects = support.effects_of(step)
  let watched =
    position(
      effects,
      Watch(connection_state.unit_watch, step.Unit(joined_address)),
    )
  let begun =
    position(effects, the_begin_tell(effects:, address: joined_address))
  assert watched < begun
    as "the unit is watched under the host's watch id before it is told to begin"
}

pub fn the_host_watches_the_unit_and_the_unit_watches_the_host_and_its_map_test() -> Nil {
  use <- owned_test.run(20_000)
  // The join the host asks of the map, the map's answer and the host's step on it: each of the
  // watches is opened by the process that holds the other end, and the host's is open before it
  // tells the unit to begin (Design 4.2, D11).
  let #(state, joining) = game_connection_support.joining()
  let answer = game_connection_support.map_answer(joining)
  let assert Some(ask) = support.asked(joining) as "the step asks the map"
  let assert connection_exchange.AskGame(exchange.AskMap(
    map:,
    message: map_message.Join(joiner:, start:, ordinal:, stamp:, ..),
  )) = ask.request
    as "the ask is the join of the player's unit"
  let assert map_message.Joined(
    unit:,
    loadout:,
    address:,
    incarnation:,
    clock_origin_ms:,
  ) = answer
    as "the map took the player"
  let #(_, hosted) =
    game_connection.step(
      state,
      Input(
        now: now(),
        event: OwnEvent(step.Answered(
          ask: ask.ask,
          outcome: step.Answer(connection_exchange.FromGame(FromMap(answer))),
        )),
      ),
    )
  let launch =
    UnitLaunch(
      start:,
      placement: Placement(
        map:,
        address:,
        incarnation:,
        unit:,
        loadout:,
        clock_origin_ms:,
      ),
      link: joiner,
      ordinal:,
      stamp:,
      writer: None,
    )
  let assert Ok(settings) =
    unit_process.settings(
      launch:,
      rules: unit_take_support.the_rules(),
      entry_deadline_ms: 10_000,
    )
    as "the tables hold the unit's rows"
  let #(_, started) =
    unit_process.step(
      state: unit_process.new(settings),
      input: Input(
        now: world_entry_support.now(),
        event: OwnEvent(step.Started),
      ),
    )
  let rows = [
    #("the host, at the map's answer", support.watches(hosted), [
      #(connection_state.unit_watch, step.Unit(address)),
    ]),
    #(
      "the unit, at its start: its map, then the host that is its link",
      support.watches(started),
      [
        #(unit_process.map_watch, step.Map(map, incarnation)),
        #(unit_process.character_watch, step.Connection(joiner)),
      ],
    ),
  ]
  list.each(rows, fn(row) {
    let #(who, watched, expected) = row
    assert watched == expected
      as { who <> " opens these watches, in this order" }
  })
  let effects = support.effects_of(hosted)
  assert position(
      effects,
      Watch(connection_state.unit_watch, step.Unit(address)),
    )
    < position(effects, the_begin_tell(effects:, address:))
    as "the host's watch on the unit is open before it tells the unit to begin"
}

/// The tell of the save's pull in `effects`: the request number it carries, or none.
fn the_pull_in(
  effects effects: List(step.Effect(step.ConnectionEffect(exchange.Request))),
  address address: UnitAddress,
) -> List(Int) {
  list.filter_map(effects, fn(effect) {
    case effect {
      OwnEffect(step.Tell(
        to: step.Unit(address: to),
        request: connection_exchange.AskGame(exchange.TellUnit(
          told: unit_message.FromCharacterTold(unit_message.ReportNow(
            request:,
            ..,
          )),
          ..,
        )),
      ))
        if to == address
      -> Ok(request)
      OwnEffect(..) | Watch(..) | step.Unwatch(..) | step.Log(..) | step.Stop ->
        Error(Nil)
    }
  })
}

pub fn a_save_pull_goes_to_the_unit_process_and_its_answer_is_the_next_input_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(state, address) = in_the_world()
  let report = the_last_report()
  // The periodic save: the timer's step tells the unit to report and asks the store nothing; the
  // unit's `Reported` is the connection's next input, and it is the one that asks the store.
  let #(waiting, pulled) =
    game_connection.step(
      state,
      Input(now: now(), event: OwnEvent(step.TimerFired(step.TimerId(2)))),
    )
  assert the_pull_in(support.effects_of(pulled), address) == [1]
    as "the pull is a tell to the unit of the stay, numbered 1"
  assert support.asked(pulled) == None
    as "the store is not asked until the unit has answered: the answer is an input"
  let #(saving, answered) =
    game_connection.step(
      waiting,
      Input(
        now: now(),
        event: OwnEvent(
          Woken(message: SentToCharacter(
            stamp: now(),
            from: address,
            message: character_message.Reported(
              from: address,
              request: 1,
              report:,
            ),
          )),
        ),
      ),
    )
  let assert Some(save) = support.asked(answered)
    as "the unit's report is what the store is asked to save"
  assert save.request
    == game_connection_support.save_asked_keeping(
      sequence: 1,
      place: report.place,
      health: report.health,
    )
    as "the save carries the place and health the unit reported"
  // The unit that ends before it answers: the end of its watch while the pull is out is the loss
  // of the unit, and the connection ends with the last report it holds.
  let #(_, lost) =
    game_connection.step(
      waiting,
      Input(
        now: now(),
        event: step.WatchEnded(watch: connection_state.unit_watch),
      ),
    )
  assert support.asked(lost) != None
    as "the connection does not wait for an answer that cannot come: it asks the store to save the last report it holds"
  let assert [line] = support.logs_of(step: lost, level: step.LogWarning)
    as "and says so with one warning"
  assert support.says(line, "the unit stopped with no last message")
  let #(_, saved) =
    game_connection.step(
      saving,
      Input(
        now: now(),
        event: OwnEvent(step.Answered(
          ask: save.ask,
          outcome: game_connection_support.place_saved(),
        )),
      ),
    )
  assert support.asked(saved) == None && !support.stops(saved)
    as "a saved place needs nothing more: the player goes on playing"
}

pub fn a_character_frame_before_the_first_entered_is_written_after_it_in_two_processes_test() -> Nil {
  use <- owned_test.run(20_000)
  // The host takes the map's answer: the character has frames for the entry (the chat burst,
  // 0x1DA and 0x1BC) and the unit, a process of its own, has not entered. The frames wait. The
  // unit's `Entered` then reaches the host as a message of another process: the unit's burst is
  // written first and the character's frames right after it, and a frame the unit writes later
  // follows them (Design 4.2, T21).
  let #(state, joining) = game_connection_support.joining()
  let answer = game_connection_support.map_answer(joining)
  let assert Some(ask) = support.asked(joining) as "the step asks the map"
  let assert map_message.Joined(address:, ..) = answer
    as "the map took the player"
  let #(waiting, hosted) =
    game_connection.step(
      state,
      Input(
        now: now(),
        event: OwnEvent(step.Answered(
          ask: ask.ask,
          outcome: step.Answer(connection_exchange.FromGame(FromMap(answer))),
        )),
      ),
    )
  assert game_connection_support.written_ids(hosted) == []
    as "the character's frames of the entry wait for the unit's burst"
  let burst = Frame(message_id: 0x00AD, body: <<1>>)
  let #(attached, entered) =
    game_connection.step(
      waiting,
      Input(
        now: now(),
        event: OwnEvent(
          Woken(message: SentToLink(
            stamp: now(),
            mail: exchange.Entered(from: address, frames: [burst]),
          )),
        ),
      ),
    )
  assert game_connection_support.written_ids(entered)
    == [0x00AD, 0x01DA, 0x01BC]
    as "the unit's burst first, then the character's chat burst (opcode.0x1da, opcode.0x1bc) that waited for it"
  let later = Frame(message_id: 0x0262, body: <<2>>)
  let #(_, wrote) =
    game_connection.step(
      attached,
      Input(
        now: now(),
        event: OwnEvent(
          Woken(message: SentToLink(
            stamp: now(),
            mail: exchange.Wrote(from: address, frames: [later]),
          )),
        ),
      ),
    )
  assert game_connection_support.written_ids(wrote) == [0x0262]
    as "a frame the attached unit writes later is written at once"
}

/// How the unit takes the map's notice of another unit and the host's `Begin`.
type EntryOrder {
  NoticeFirst
  BeginFirst
}

pub fn the_news_the_unit_took_while_entering_is_written_after_the_characters_chat_burst_in_both_orders_test() -> Nil {
  use <- owned_test.run(20_000)
  // Main's order for a player entering a map that holds another unit: the burst (0x61 last but
  // for the standing spells), the character's chat burst (0x1DA, 0x1BC), then the other unit's creation, whether the map's
  // notice reaches the unit before `Begin` or after it. The unit is a process of its own: its
  // messages to the link are fed to the host in the order they were sent.
  let #(state, joining) = game_connection_support.joining()
  let answer = game_connection_support.map_answer(joining)
  let assert Some(ask) = support.asked(joining) as "the step asks the map"
  let assert connection_exchange.AskGame(exchange.AskMap(
    map:,
    message: map_message.Join(joiner:, start:, ordinal:, stamp:, ..),
  )) = ask.request
    as "the ask is the join of the player's unit"
  let assert map_message.Joined(
    unit:,
    loadout:,
    address:,
    incarnation:,
    clock_origin_ms:,
  ) = answer
    as "the map took the player"
  let #(waiting, hosted) =
    game_connection.step(
      state,
      Input(
        now: now(),
        event: OwnEvent(step.Answered(
          ask: ask.ask,
          outcome: step.Answer(connection_exchange.FromGame(FromMap(answer))),
        )),
      ),
    )
  let assert OwnEffect(step.Tell(
    request: connection_exchange.AskGame(exchange.TellUnit(told:, ..)),
    ..,
  )) = the_begin_tell(effects: support.effects_of(hosted), address:)
    as "the host tells the unit to begin"
  let launch =
    UnitLaunch(
      start:,
      placement: Placement(
        map:,
        address:,
        incarnation:,
        unit:,
        loadout:,
        clock_origin_ms:,
      ),
      link: joiner,
      ordinal:,
      stamp:,
      writer: None,
    )
  let object =
    spawn_support.holoring(
      number: 9,
      place: place_support.at(
        world_id: 3460,
        world_zone_id: 6009,
        x: 0.0,
        y: 0.0,
        z: 0.0,
      ),
    )
  let notice =
    mail.StaySent(
      sent: exchange.SentByMap(
        map_message.ObjectsSeen(units: [
          spawn_support.seen(object:, unit_id: 900),
        ]),
      ),
    )
  let begin = mail.FromHost(told:)
  list.each(
    [#(NoticeFirst, [notice, begin]), #(BeginFirst, [begin, notice])],
    fn(row) {
      let #(order, mails) = row
      let assert Ok(settings) =
        unit_process.settings(
          launch:,
          rules: unit_take_support.the_rules(),
          entry_deadline_ms: 10_000,
        )
        as "the tables hold the unit's rows"
      let events = [step.Started, ..list.map(mails, step.Told)]
      let #(_, sent) =
        list.fold(events, #(unit_process.new(settings), []), fn(so_far, event) {
          let #(process_state, sent) = so_far
          let #(next, taken) =
            unit_process.step(
              state: process_state,
              input: Input(
                now: world_entry_support.now(),
                event: OwnEvent(event),
              ),
            )
          #(next, list.append(sent, support.effects_of(taken)))
        })
      let to_the_link =
        list.filter_map(sent, fn(effect) {
          case effect {
            OwnEffect(step.Send(message: mail.ToLink(mail: link_mail, ..), ..)) ->
              Ok(link_mail)
            OwnEffect(..)
            | Watch(..)
            | step.Unwatch(..)
            | step.Log(..)
            | step.Stop -> Error(Nil)
          }
        })
      let #(_, written) =
        list.fold(to_the_link, #(waiting, []), fn(so_far, link_mail) {
          let #(host, written) = so_far
          let #(next, hosted) =
            game_connection.step(
              host,
              Input(
                now: now(),
                event: OwnEvent(
                  Woken(message: SentToLink(stamp: now(), mail: link_mail)),
                ),
              ),
            )
          #(
            next,
            list.append(written, game_connection_support.written_ids(hosted)),
          )
        })
      assert list.drop(written, list.length(written) - 3)
        == [0x01DA, 0x01BC, 0x0262]
        as {
          "the chat burst, then the other unit's creation, with the "
          <> case order {
            NoticeFirst -> "notice before Begin"
            BeginFirst -> "notice after Begin"
          }
        }
      assert list.contains(list.take(written, list.length(written) - 3), 0x0061)
        as "the creation is after the burst's 0x61, and the chat burst is after the burst"
    },
  )
}

/// Where `wanted` stands among `effects`.
fn position(
  effects effects: List(step.Effect(step.ConnectionEffect(exchange.Request))),
  wanted wanted: step.Effect(step.ConnectionEffect(exchange.Request)),
) -> Int {
  let assert Ok(#(_, at)) =
    list.index_map(effects, fn(effect, at) { #(effect, at) })
    |> list.find(fn(indexed) { indexed.0 == wanted })
    as "the step carries the effect"
  at
}

/// The effect that tells the unit at `address` to begin, found in `effects`.
fn the_begin_tell(
  effects effects: List(step.Effect(step.ConnectionEffect(exchange.Request))),
  address address: UnitAddress,
) -> step.Effect(step.ConnectionEffect(exchange.Request)) {
  let assert Ok(found) =
    list.find(effects, fn(effect) {
      case effect {
        OwnEffect(step.Tell(
          to: step.Unit(address: to),
          request: connection_exchange.AskGame(exchange.TellUnit(
            told: unit_message.FromCharacterTold(unit_message.Begin(..)),
            ..,
          )),
        )) -> to == address
        OwnEffect(..)
        | Watch(..)
        | step.Unwatch(..)
        | step.Log(..)
        | step.Stop -> False
      }
    })
    as "the step tells the unit to begin"
  found
}

pub fn a_unit_that_ends_without_a_leave_ends_the_connection_with_reason_8_after_a_save_with_the_last_report_test() -> Nil {
  use <- owned_test.run(20_000)
  let report = the_last_report()
  // Rows 5 and 6 of the failure table: the unit's last message with no leave out (its map ended,
  // or it ended with no camp), and the end of its watch with none.
  let rows = [
    #("the unit's map ended", fn(state, address) {
      told(
        state:,
        message: SentToCharacter(
          stamp: now(),
          from: address,
          message: character_message.MapEnded(from: address, report:),
        ),
      )
    }),
    #("the unit ended with no camp", fn(state, address) {
      told(
        state:,
        message: SentToCharacter(
          stamp: now(),
          from: address,
          message: character_message.UnitEnded(
            from: address,
            carried: unit_carried.Carried(
              move_seq: 0,
              report_seq: 0,
              unrelayed_logged: set.new(),
              sprint_setting: sprint_rule.sprint_setting,
              moving: False,
            ),
            report: Some(report),
          ),
        ),
      )
    }),
    #("the unit failed", fn(state, address) {
      told(
        state:,
        message: SentToCharacter(
          stamp: now(),
          from: address,
          message: character_message.UnitFailed(
            from: address,
            text: "a copy the unit could not take",
            notice: Some(LostUserServer),
            report:,
          ),
        ),
      )
    }),
    #("the unit stopped with no last message", fn(state, _address) {
      game_connection_support.feed(
        state:,
        event: WatchEnded(connection_state.unit_watch),
      )
    }),
  ]
  list.each(rows, fn(row) {
    let #(reason, end) = row
    let #(state, address) = in_the_world()
    let #(state, taken) = end(state, address)
    let assert Some(ask) = support.asked(taken)
      as { reason <> ": the place is saved first" }
    let assert connection_exchange.AskStore(_) = ask.request
      as { reason <> ": the save is a store ask" }
    let #(_, ended) =
      game_connection_support.answer(
        state:,
        taken:,
        outcome: game_connection_support.place_saved(),
      )
    assert game_connection_support.disconnect(
        ended,
        game_connection_support.keyed(),
      )
      == LostUserServer
      as { reason <> ": the client is told reason 8 once the place is saved" }
  })
}

pub fn a_unit_killed_at_each_step_of_its_life_ends_the_connection_cleanly_for_each_step_test() -> Nil {
  use <- owned_test.run(20_000)
  // Rows 4 and 5 of the failure table: the end of the host's watch with no last message, in play
  // before the client did anything, after a move and in the camp's countdown. The loss writes
  // nothing, the last report is saved, then the client is told reason 8 once and the connection
  // ends with nothing after the notice.
  let rows = [
    #("in play", game_connection_support.in_world()),
    #(
      "after a move",
      game_connection_support.moved_to(
        state: game_connection_support.in_world(),
        x: 1.0,
        y: 2.0,
        z: 3.0,
      ),
    ),
    #("in the camp's countdown", game_connection_support.camping()),
  ]
  list.each(rows, fn(row) {
    let #(name, state) = row
    let #(lost, taken) =
      game_connection_support.feed(
        state:,
        event: WatchEnded(connection_state.unit_watch),
      )
    assert game_connection_support.written_ids(taken) == []
      as { name <> ": the loss writes nothing until the report is saved" }
    let assert Some(save) = support.asked(taken)
      as { name <> ": the last report is saved first" }
    let assert connection_exchange.AskStore(_) = save.request
      as { name <> ": the save is a store ask" }
    let #(_, ended) =
      game_connection_support.answer(
        state: lost,
        taken:,
        outcome: game_connection_support.place_saved(),
      )
    assert game_connection_support.written_ids(ended) == [0x036A]
      as { name <> ": reason 8 is written once and nothing after it" }
    assert game_connection_support.disconnect(
        ended,
        game_connection_support.keyed(),
      )
      == LostUserServer
      as { name <> ": the notice is reason 8" }
    assert support.stops(ended) as { name <> ": the connection ends" }
  })
}

pub fn a_unit_whose_start_failed_ends_the_connection_with_reason_8_test() -> Nil {
  use <- owned_test.run(20_000)
  // Row 1 of the failure table: the map answers the join with `UnitFailedToStart`; no unit exists
  // and the player is in no map, so nothing is saved and the client is told reason 8.
  let #(state, joining) = game_connection_support.joining()
  let #(_, taken) =
    game_connection_support.answer(
      state:,
      taken: joining,
      outcome: step.Answer(
        connection_exchange.FromGame(
          FromMap(map_message.UnitFailedToStart(
            reason: "the unit supervisor is not running",
          )),
        ),
      ),
    )
  assert game_connection_support.disconnect(
      taken,
      game_connection_support.keyed(),
    )
    == LostUserServer
    as "the client is told reason 8"
  assert support.asked(taken) == None
    as "no player is in the world, so no place is saved"
  let assert [line] = support.logs_of(step: taken, level: step.LogError)
    as "the supervisor's reason is logged as an error"
  assert support.says(line, "the unit supervisor is not running")
}

pub fn a_message_from_an_address_that_is_not_the_attached_unit_is_dropped_at_the_host_for_each_kind_test() -> Nil {
  use <- owned_test.run(20_000)
  let foreign = map_support.address(number: 99)
  let report = the_last_report()
  let kinds = [
    #(
      "the burst of another unit",
      SentToLink(
        stamp: now(),
        mail: exchange.Entered(from: foreign, frames: [
          Frame(message_id: 0x019B, body: <<1>>),
        ]),
      ),
    ),
    #(
      "frames of another unit",
      SentToLink(
        stamp: now(),
        mail: exchange.Wrote(from: foreign, frames: [
          Frame(message_id: 0x0262, body: <<2>>),
        ]),
      ),
    ),
    #(
      "the end of another unit, to the link",
      SentToLink(stamp: now(), mail: exchange.Gone(from: foreign)),
    ),
    #(
      "a report of another unit",
      SentToCharacter(
        stamp: now(),
        from: foreign,
        message: character_message.Reported(from: foreign, request: 1, report:),
      ),
    ),
    #(
      "the last message of another unit",
      SentToCharacter(
        stamp: now(),
        from: foreign,
        message: character_message.UnitFailed(
          from: foreign,
          text: "a fault",
          notice: None,
          report:,
        ),
      ),
    ),
    #(
      "a message of the unit the connection holds, named as another's",
      SentToCharacter(
        stamp: now(),
        from: foreign,
        message: character_message.MapEnded(
          from: game_connection_support.own_address(),
          report:,
        ),
      ),
    ),
  ]
  list.each(kinds, fn(kind) {
    let #(name, message) = kind
    let #(state, _) = in_the_world()
    let #(after, taken) = told(state:, message:)
    assert after == state as { name <> ": the connection is as it was" }
    assert support.writes(taken) == [] as { name <> ": nothing is written" }
    assert support.asked(taken) == None && !support.stops(taken)
      as { name <> ": the connection goes on" }
    assert list.all(support.logs(taken), fn(line) {
      line.level == step.LogDebug
    })
      as { name <> ": at most a debug line says so" }
  })
}

pub fn a_unit_end_message_for_each_cause_keeps_its_notice_test() -> Nil {
  use <- owned_test.run(20_000)
  // Row 15: the unit's `End(text, notice)` is kept whole in `UnitFailed`, and the host ends as it
  // ended before the unit was a process: a refused innate choice and an invalid camp give no
  // notice (`unit/take.gleam` `innate_choice.describe`, `camp.describe`), a failed copy gives
  // reason 8 (`gear.describe`).
  let report = the_last_report()
  let causes = [
    #("a refused innate choice", None),
    #("an invalid camp", None),
    #("a failed copy", Some(LostUserServer)),
  ]
  list.each(causes, fn(cause) {
    let #(name, notice) = cause
    let #(state, address) = in_the_world()
    let failed =
      SentToCharacter(
        stamp: now(),
        from: address,
        message: character_message.UnitFailed(
          from: address,
          text: name,
          notice:,
          report:,
        ),
      )
    let #(state, taken) = told(state:, message: failed)
    let assert Some(ask) = support.asked(taken)
      as { name <> ": the place is saved first" }
    let assert connection_exchange.AskStore(_) = ask.request
      as { name <> ": the save is a store ask" }
    let #(_, ended) =
      game_connection_support.answer(
        state:,
        taken:,
        outcome: game_connection_support.place_saved(),
      )
    case notice {
      Some(reason) -> {
        assert game_connection_support.disconnect(
            ended,
            game_connection_support.keyed(),
          )
          == reason
          as { name <> ": the notice the unit kept is the client's" }
      }
      None -> {
        assert game_connection_support.heard(
            taken: ended,
            cipher: game_connection_support.keyed(),
          )
          == []
          as { name <> ": no notice is written" }
        assert support.stops(ended) as { name <> ": the connection ends" }
      }
    }
  })
}

pub fn a_pull_with_no_answer_fires_its_deadline_as_report_late_and_not_as_a_cast_timer_and_the_save_goes_out_with_the_last_report_test() -> Nil {
  use <- owned_test.run(20_000)
  // The periodic save pulls the unit's report (request 1) and starts the report deadline
  // (`report_deadline_timer(1)`, a number from 2,000,000,000, which lies inside the cast timers'
  // range). The unit does not answer; the deadline fires and the host takes it as `ReportLate`,
  // saves the last report it holds and says so with a warning.
  let #(state, address) = in_the_world()
  let #(waiting, pulled) =
    game_connection.step(
      state,
      Input(now: now(), event: OwnEvent(step.TimerFired(step.TimerId(2)))),
    )
  assert the_pull_in(support.effects_of(pulled), address) == [1]
    as "the pull is request 1"
  assert support.asked(pulled) == None
    as "the store waits for the unit's answer"
  let #(_, late) =
    game_connection.step(
      waiting,
      Input(
        now: now(),
        event: OwnEvent(
          step.TimerFired(connection_state.report_deadline_timer(request: 1)),
        ),
      ),
    )
  let assert Some(save) = support.asked(late)
    as "the deadline's step asks the store to save"
  let assert connection_exchange.AskStore(_) = save.request
    as "the save is a store ask"
  let assert [line] = support.logs_of(step: late, level: step.LogWarning)
    as "one warning says the report was late"
  assert support.says(line, "the unit's report was late")
}

pub fn a_unit_that_ends_before_the_hosts_watch_opens_ends_the_connection_with_the_entry_report_test() -> Nil {
  use <- owned_test.run(20_000)
  // The unit has ended when the host takes the map's answer: the host's watch finds no process and
  // the shell gives the end of the watch before anything in the mailbox (`platform/step/watch`), so the
  // first thing the host takes after the answer is `WatchEnded` for the unit, with no `Entered` and
  // no last message (an entering unit sends none). The place it saves is the entry's, the report
  // the character's join made, and the client is told reason 8.
  let #(state, joining) = game_connection_support.joining()
  let answer = game_connection_support.map_answer(joining)
  let assert Some(ask) = support.asked(joining) as "the step asks the map"
  let #(waiting, _) =
    game_connection.step(
      state,
      Input(
        now: now(),
        event: OwnEvent(step.Answered(
          ask: ask.ask,
          outcome: step.Answer(connection_exchange.FromGame(FromMap(answer))),
        )),
      ),
    )
  let #(lost, taken) =
    game_connection.step(
      waiting,
      Input(now: now(), event: WatchEnded(connection_state.unit_watch)),
    )
  let assert Some(save) = support.asked(taken)
    as "the connection saves the report it holds"
  let assert connection_exchange.AskStore(_) = save.request
    as "the save is a store ask"
  let #(_, ended) =
    game_connection.step(
      lost,
      Input(
        now: now(),
        event: OwnEvent(step.Answered(
          ask: save.ask,
          outcome: game_connection_support.place_saved(),
        )),
      ),
    )
  assert game_connection_support.written_ids(taken) == []
    as "the loss writes nothing until the report is saved"
  assert game_connection_support.written_ids(ended) == [0x036A]
    as "nothing of the character's held entry frames is written before reason 8 (failure table row 4)"
  assert support.stops(ended) as "the connection ends"
  let assert Ok(notice) =
    list.last(game_connection_support.heard(
      taken: ended,
      cipher: game_connection_support.keyed(),
    ))
    as "the connection writes frames"
  let assert Ok(disconnect_notice.DisconnectNotice(reason:)) =
    disconnect_notice.decode(notice.body)
    as "the last frame is a 0x036A"
  assert notice.message_id == 0x036A && reason == LostUserServer
    as "the last thing the client is told is reason 8, once the entry's place is saved"
}

pub fn a_unit_that_dies_in_the_entry_window_gives_the_entry_report_equal_to_the_final_one_test() -> Nil {
  use <- owned_test.run(20_000)
  // Row 3 (D11): a unit that ended in the entry window sends no last message, and the host saves
  // the report the join made. The same unit, begun with nothing in between and then ended by its
  // map, gives a last report with the same place and health, so the save is what the unit's would
  // have been. Both are made from the one join the host asked of the map.
  let #(state, joining) = game_connection_support.joining()
  let answer = game_connection_support.map_answer(joining)
  let assert Some(ask) = support.asked(joining) as "the step asks the map"
  let assert connection_exchange.AskGame(exchange.AskMap(
    map:,
    message: map_message.Join(joiner:, start:, ordinal:, stamp:, ..),
  )) = ask.request
    as "the ask is the join of the player's unit"
  let assert map_message.Joined(
    unit:,
    loadout:,
    address:,
    incarnation:,
    clock_origin_ms:,
  ) = answer
    as "the map took the player"
  let #(waiting, _) =
    game_connection.step(
      state,
      Input(
        now: now(),
        event: OwnEvent(step.Answered(
          ask: ask.ask,
          outcome: step.Answer(connection_exchange.FromGame(FromMap(answer))),
        )),
      ),
    )
  let #(_, lost) =
    game_connection.step(
      waiting,
      Input(now: now(), event: WatchEnded(connection_state.unit_watch)),
    )
  let assert Some(save) = support.asked(lost)
    as "the host saves the report it holds"
  let assert connection_exchange.AskStore(store.Move(store.SavePlace(
    place: saved_place,
    health: saved_health,
    ..,
  ))) = save.request
    as "the save is the place's save"
  let assert Ok(settings) =
    unit_process.settings(
      launch: UnitLaunch(
        start:,
        placement: Placement(
          map:,
          address:,
          incarnation:,
          unit:,
          loadout:,
          clock_origin_ms:,
        ),
        link: joiner,
        ordinal:,
        stamp:,
        writer: None,
      ),
      rules: unit_take_support.the_rules(),
      entry_deadline_ms: 10_000,
    )
    as "the tables hold the unit's rows"
  let taken = fn(state, event) {
    let #(state, taken) =
      unit_process.step(
        state:,
        input: Input(now: world_entry_support.now(), event:),
      )
    #(state, support.effects_of(taken))
  }
  let #(started, _) = taken(unit_process.new(settings), OwnEvent(step.Started))
  let #(begun, _) =
    taken(
      started,
      OwnEvent(
        step.Told(
          mail.FromHost(
            unit_message.FromCharacterTold(unit_message.Begin(
              from: start.character,
              block: [],
              quests: start.quests,
            )),
          ),
        ),
      ),
    )
  let #(_, ended) = taken(begun, WatchEnded(unit_process.map_watch))
  let assert [last] =
    list.filter_map(ended, fn(effect) {
      case effect {
        OwnEffect(step.Send(
          message: mail.ToCharacter(
            message: character_message.MapEnded(report:, ..),
            ..,
          ),
          ..,
        )) -> Ok(report)
        _ -> Error(Nil)
      }
    })
    as "the unit's map ending gives one last report"
  assert last.place == saved_place
    as "the saved place is the place of the unit's last report"
  assert last.health == saved_health
    as "the saved health is the health of the unit's last report"
}

pub fn a_unit_killed_before_its_left_leaves_the_leave_answered_and_the_camp_finished_test() -> Nil {
  use <- owned_test.run(20_000)
  // Row 8: the camp's leave is out with the map and the unit ends before the map's `Left` reaches
  // it. The map answers the leave and the host, which has no last message of the unit, takes the
  // end of its watch as the unit's loss: it saves the last report it holds and the client is told
  // reason 8 and not the camp's 0x594. The steps are taken with no unit beside the host.
  let #(leaving, asked) = game_connection_support.leaving_the_map()
  let assert Some(ask) = support.asked(asked) as "the leave is asked of the map"
  assert ask.request == game_connection_support.leave_asked()
    as "the ask is the leave of the player's unit"
  let #(answered, left) =
    game_connection.step(
      leaving,
      Input(
        now: now(),
        event: OwnEvent(step.Answered(
          ask: ask.ask,
          outcome: step.Answer(
            connection_exchange.FromGame(FromMap(map_message.Left)),
          ),
        )),
      ),
    )
  let #(lost, taken) =
    game_connection.step(
      answered,
      Input(now: now(), event: WatchEnded(connection_state.unit_watch)),
    )
  assert game_connection_support.written_ids(left) == []
    && support.asked(left) == None
    as "the map's answer alone ends nothing: the camp waits for the unit's end"
  assert game_connection_support.written_ids(taken) == []
    && !support.stops(taken)
    as "the loss writes nothing until the report is saved"
  let assert Some(save) = support.asked(taken)
    as "the connection saves the last report it holds"
  let #(_, ended) =
    game_connection.step(
      lost,
      Input(
        now: now(),
        event: OwnEvent(step.Answered(
          ask: save.ask,
          outcome: game_connection_support.place_saved(),
        )),
      ),
    )
  assert game_connection_support.disconnect(
      ended,
      game_connection_support.keyed(),
    )
    == LostUserServer
    as "the client is told reason 8"
}
