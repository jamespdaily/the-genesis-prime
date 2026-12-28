//// The invite that makes two characters neighbours, as the character's rule judges and ends it
//// (`character_rule`, `character/residence/neighbour_invite`). Expected values come from these
//// places.
//// - `opcode.0x512`, `opcode.0x513`, `opcode.0x514`: the client's invite and answer, and the
////   invite it is shown.
//// - `opcode.0x536.neighbour`, `HousingLib.HousingResult`: the codes the client has a text for:
////   1 failed, 4 not online, 5 no home, 6 no such player, 7 not valid, 8 already a neighbour, 9 no
////   invite, 11 list full, 12 expired, 13 declined, 16 accepted, 19 already invited, 43 the player
////   is ignored, 44 the target ignores.
//// - The order of the checks, the limit of 25 and the 60 seconds are the design's: the last two
////   are marked guesses.

import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/message as character_message
import genesis_prime/character/residence/neighbours
import genesis_prime/connection/character as connection_character
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/neighbour_change
import genesis_prime/data/message/neighbour_invited.{NeighbourInvited}
import genesis_prime/data/message/neighbour_level
import genesis_prime/data/message/residence_privacy_level
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step.{CancelTimer, OwnEffect, TimerId}
import genesis_prime/platform/store/store
import genesis_prime/shared/deadline_timer.{
  CancelDeadlineTimer, StartDeadlineTimer,
}
import genesis_prime/shared/friendship/neighbour_tell.{
  Accepted, Declined, Expired, Invite, Refused, Sender, Tell,
}
import genesis_prime/shared/player/after_save
import genesis_prime/shared/unit/unit_report
import genesis_prime/unit/state as unit_state
import gleam/list
import gleam/option.{None, Some}
import support/character_rule_driver_support as driver
import support/friendship_support
import support/neighbour_support
import support/own_status_support
import support/visit_support
import tools/owned_test

/// How far a row of the invite table goes before it is answered.
type Stage {
  /// The rule answers with no ask.
  AtOnce
  /// The store is asked whose home was named, and its outcome is answered.
  AfterStore(outcome: character_ask.Outcome)
  /// The store gives the other player's home, and the registry says it is not online.
  AfterRegistry
}

type Row {
  Row(
    why: String,
    change: fn(State) -> State,
    asked: fn(Rules) -> character_message.Message,
    stage: Stage,
    expected: #(Int, String),
  )
}

fn homed(answer: store.HomeAnswer) -> Stage {
  AfterStore(character_ask.Answered(store.ForHomes(answer)))
}

fn found(ignored ignored: Bool) -> store.HomeAnswer {
  store.HomeFound(
    home: visit_support.home(visit_support.yard()),
    ignored:,
    level: residence_privacy_level.Public,
    link: None,
  )
}

fn named(name: String) -> fn(Rules) -> character_message.Message {
  fn(_) { own_status_support.forwarded(neighbour_support.invite_named(name)) }
}

fn identified(
  realm: fn(Rules) -> Int,
  character_id: Int,
  name: String,
) -> fn(Rules) -> character_message.Message {
  fn(rules) {
    own_status_support.forwarded(neighbour_support.invite(
      realm_id: realm(rules),
      character_id:,
      name:,
    ))
  }
}

fn here(rules: Rules) -> Int {
  rules.realm_id
}

fn unchanged(state: State) -> State {
  state
}

/// The player ignoring the other player.
fn ignoring(state: State) -> State {
  friendship_support.holding(state:, entries: [
    friendship_support.entry(
      id: 1,
      other: neighbour_support.friend_id,
      number: 1,
      note: "",
    ),
  ])
}

fn holding(listed: List(neighbours.Neighbour)) -> fn(State) -> State {
  neighbour_support.listing(_, listed)
}

pub fn an_invite_is_judged_in_order_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(resident, rules) = neighbour_support.a_resident()
  let own = neighbour_support.own_id(resident)
  let rows = [
    Row(
      "no home of one's own",
      fn(state) { State(..state, residence: None) },
      named(neighbour_support.friend_name),
      AtOnce,
      #(5, ""),
    ),
    Row("itself by name", unchanged, named("AB CD"), AtOnce, #(7, "")),
    Row("itself by identity", unchanged, identified(here, own, ""), AtOnce, #(
      7,
      "",
    )),
    Row(
      "both a name and an identity",
      unchanged,
      identified(
        here,
        neighbour_support.friend_id,
        neighbour_support.friend_name,
      ),
      AtOnce,
      #(7, ""),
    ),
    Row(
      "neither a name nor an identity",
      unchanged,
      identified(fn(_) { 0 }, 0, ""),
      AtOnce,
      #(7, ""),
    ),
    Row(
      "an identity of another realm",
      unchanged,
      identified(
        fn(rules) { rules.realm_id + 1 },
        neighbour_support.friend_id,
        "",
      ),
      AtOnce,
      #(7, ""),
    ),
    Row(
      "a name no character can have, with no read of the store",
      unchanged,
      named("Bea 0wner"),
      AtOnce,
      #(6, "Bea 0wner"),
    ),
    Row(
      "a name no character has",
      unchanged,
      named("No One"),
      homed(store.NoOwner),
      #(6, "No One"),
    ),
    Row(
      "an identity no character has",
      unchanged,
      identified(here, 99, ""),
      homed(store.NoOwner),
      #(7, ""),
    ),
    Row(
      "a player with no home",
      unchanged,
      named("bea owner"),
      homed(store.NoHome(owner_name: neighbour_support.friend_name)),
      #(5, neighbour_support.friend_name),
    ),
    Row(
      "a target that ignores the player, before the list is looked at",
      holding([neighbour_support.friend()]),
      named(neighbour_support.friend_name),
      homed(found(ignored: True)),
      #(44, neighbour_support.friend_name),
    ),
    Row(
      "a neighbour already, before the ignore is looked at",
      fn(state) {
        ignoring(state)
        |> neighbour_support.listing([neighbour_support.friend()])
      },
      named(neighbour_support.friend_name),
      homed(found(ignored: False)),
      #(8, neighbour_support.friend_name),
    ),
    Row(
      "a player the inviter ignores, before the limit is looked at",
      fn(state) {
        ignoring(state)
        |> neighbour_support.listing(neighbour_support.many(25))
      },
      named(neighbour_support.friend_name),
      homed(found(ignored: False)),
      #(43, neighbour_support.friend_name),
    ),
    Row(
      "the inviter's list holds 25",
      holding(neighbour_support.many(25)),
      named(neighbour_support.friend_name),
      homed(found(ignored: False)),
      #(11, ""),
    ),
    Row(
      "a list of 24 is not full, and the player is not online",
      holding(neighbour_support.many(24)),
      named(neighbour_support.friend_name),
      AfterRegistry,
      #(4, neighbour_support.friend_name),
    ),
    Row(
      "the store is away",
      unchanged,
      named(neighbour_support.friend_name),
      AfterStore(character_ask.Answered(store.Unavailable)),
      #(1, ""),
    ),
  ]
  list.each(rows, fn(row) {
    let #(asking, first) =
      neighbour_support.step(
        state: row.change(resident),
        rules:,
        message: row.asked(rules),
      )
    assert neighbour_support.settled(first) as row.why
    let last = case row.stage {
      AtOnce -> {
        assert neighbour_support.finds(first) == [] as row.why
        first
      }
      AfterStore(outcome:) -> {
        assert list.length(neighbour_support.finds(first)) == 1 as row.why
        neighbour_support.outcome(state: asking, rules:, outcome:).1
      }
      AfterRegistry -> {
        let #(looking, found) =
          neighbour_support.home_answered(
            state: asking,
            rules:,
            answer: found(ignored: False),
          )
        assert list.contains(
          found,
          character_out.LooksUpInvited(
            name: neighbour_support.friend_name,
            target: neighbour_support.friend_id,
          ),
        )
          as row.why
        neighbour_support.step(
          state: looking,
          rules:,
          message: character_message.InvitedPresence(
            name: neighbour_support.friend_name,
            target: neighbour_support.friend_id,
            online: False,
          ),
        ).1
      }
    }
    assert neighbour_support.results(last) == [row.expected] as row.why
    assert neighbour_support.tells(last) == [] as row.why
  })
  // An online player is told the invite, and the inviter is told nothing.
  let #(_, outs) =
    neighbour_support.step(
      state: resident,
      rules:,
      message: character_message.InvitedPresence(
        name: neighbour_support.friend_name,
        target: neighbour_support.friend_id,
        online: True,
      ),
    )
  assert neighbour_support.results(outs) == []
  assert neighbour_support.tells(outs)
    == [
      neighbour_support.telling(
        resident,
        Invite(name: neighbour_support.friend_name),
      ),
    ]
}

pub fn the_invited_player_holds_one_invite_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(resident, rules) = neighbour_support.a_resident()
  let own = neighbour_support.own_id(resident)
  let invite = Invite(name: neighbour_support.own_name)
  // An invite names no faction, and neighbours may be of either (official patch notes 1.6.2).
  let dominion =
    State(
      ..resident,
      loaded: world_entry_support.character(class: 4, faction: 167, level: 3),
    )
  let #(holding, outs) =
    neighbour_support.told(state: dominion, rules:, news: invite)
  assert neighbour_support.holds(holding) == Some(neighbour_support.friend_id)
  assert neighbour_support.shown(outs)
    == [
      NeighbourInvited(
        realm_id: rules.realm_id,
        character_id: neighbour_support.friend_id,
        name: neighbour_support.friend_name,
      ),
    ]
  assert neighbour_support.timers(outs)
    == [StartDeadlineTimer(after_ms: 60_000)]
  assert neighbour_support.tells(outs) == []
  let refusals = [
    #("a second invite is refused while one is held", holding, 19),
    #(
      "a character whose list holds 25 is refused",
      neighbour_support.listing(resident, neighbour_support.many(25)),
      11,
    ),
  ]
  list.each(refusals, fn(row) {
    let #(why, state, code) = row
    let #(after, outs) = neighbour_support.told(state:, rules:, news: invite)
    assert neighbour_support.tells(outs)
      == [
        neighbour_support.telling(
          state,
          Refused(code:, name: neighbour_support.own_name),
        ),
      ]
      as why
    assert neighbour_support.holds(after) == neighbour_support.holds(state)
      as why
    assert neighbour_support.shown(outs) == [] as why
    assert neighbour_support.timers(outs) == [] as why
  })
  // A connection that plays another character answers that the player is not online.
  let #(after, outs) =
    neighbour_support.told_for(
      state: resident,
      rules:,
      to: own + 1,
      news: invite,
    )
  assert neighbour_support.tells(outs)
    == [
      Tell(
        to: neighbour_support.friend_id,
        from: Sender(character_id: own + 1, name: neighbour_support.own_name),
        news: Refused(code: 4, name: neighbour_support.own_name),
      ),
    ]
  assert neighbour_support.holds(after) == None
  assert neighbour_support.shown(outs) == []
}

fn answers(state: State, rules: Rules, accept: Int) -> #(State, List(Out)) {
  own_status_support.asked(
    state:,
    rules:,
    asked: neighbour_support.answer(accept:),
  )
}

fn camps(state: State, rules: Rules) -> #(State, List(Out)) {
  neighbour_support.step(
    state:,
    rules:,
    message: character_message.Save(then: after_save.Camped),
  )
}

pub fn an_answer_ends_the_invite_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(resident, rules) = neighbour_support.a_resident()
  let own = neighbour_support.own_id(resident)
  let holding = neighbour_support.invited(resident)
  // Accepted: the store is asked for both rows, and only its answer is told.
  let #(asking, outs) = answers(holding, rules, 1)
  assert neighbour_support.settled(outs)
  assert neighbour_support.writes(outs)
    == [
      store.AcceptNeighbour(
        account_id: rules.account_id,
        character_id: resident.character_id,
        session_epoch: resident.saves.session_epoch,
        inviter: store.character_id(neighbour_support.friend_id),
        limit: 25,
      ),
    ]
  assert neighbour_support.timers(outs) == [CancelDeadlineTimer]
  assert neighbour_support.results(outs) == []
  assert neighbour_support.holds(asking) == None
  let #(accepted, outs) =
    neighbour_support.written(
      state: asking,
      rules:,
      answer: store.NeighbourAccepted(
        neighbour: store.HeldNeighbour(
          card: neighbour_support.friend_card(),
          level: neighbour_level.Normal,
        ),
        their_level: neighbour_level.Normal,
      ),
    )
  assert neighbour_support.results(outs) == [#(16, "")]
    as "the accepter is told with an empty name"
  assert neighbour_support.changes(outs)
    == [
      #(
        neighbour_change.Added,
        neighbour_support.friend_id,
        neighbour_level.Normal,
      ),
    ]
  assert accepted.neighbouring.neighbours == [neighbour_support.friend()]
  let assert [
    Tell(
      to: told_id,
      from: Sender(character_id: from, name: from_name),
      news: Accepted(card:, level: neighbour_level.Normal),
    ),
  ] = neighbour_support.tells(outs)
    as "the inviter is told the accept, with the accepter's row"
  assert #(told_id, from, from_name)
    == #(neighbour_support.friend_id, own, neighbour_support.own_name)
  assert #(card.character_id, card.name, card.level)
    == #(resident.character_id, neighbour_support.own_name, 3)
  // The inviter adds the accepter and is told its name.
  let #(added, outs) =
    neighbour_support.told(
      state: resident,
      rules:,
      news: Accepted(
        card: neighbour_support.friend_card(),
        level: neighbour_level.Normal,
      ),
    )
  assert neighbour_support.results(outs)
    == [#(16, neighbour_support.friend_name)]
  assert neighbour_support.changes(outs)
    == [
      #(
        neighbour_change.Added,
        neighbour_support.friend_id,
        neighbour_level.Normal,
      ),
    ]
  assert added.neighbouring.neighbours == [neighbour_support.friend()]
  // The other ends.
  let ends = [
    #(
      "declined: the empty name to the one who declined",
      answers(holding, rules, 0),
      [#(13, "")],
      [neighbour_support.telling(resident, Declined)],
      [CancelDeadlineTimer],
    ),
    #(
      "60 seconds: both are told, and the fired timer runs no more",
      neighbour_support.timed_out(state: holding, rules:),
      [#(12, "")],
      [neighbour_support.telling(resident, Expired)],
      [],
    ),
    #(
      "a camp: the invited player is told nothing",
      camps(holding, rules),
      [],
      [neighbour_support.telling(resident, Expired)],
      [CancelDeadlineTimer],
    ),
  ]
  list.each(ends, fn(row) {
    let #(why, #(state, outs), results, tells, timers) = row
    assert neighbour_support.results(outs) == results as why
    assert neighbour_support.tells(outs) == tells as why
    assert neighbour_support.timers(outs) == timers as why
    assert neighbour_support.holds(state) == None as why
    assert neighbour_support.writes(outs) == [] as why
  })
  // An answer with no invite held.
  let #(_, outs) = answers(resident, rules, 1)
  assert neighbour_support.results(outs) == [#(9, "")]
  assert neighbour_support.writes(outs) == []
  // A tell for another character of the same connection is dropped.
  let #(after, outs) =
    neighbour_support.told_for(
      state: holding,
      rules:,
      to: own + 1,
      news: Declined,
    )
  assert neighbour_support.results(outs) == []
  assert neighbour_support.tells(outs) == []
  assert neighbour_support.holds(after) == Some(neighbour_support.friend_id)
  // Both invited each other: the accept the other made ends the invite held from it.
  let #(crossed, outs) =
    neighbour_support.told(
      state: holding,
      rules:,
      news: Accepted(
        card: neighbour_support.friend_card(),
        level: neighbour_level.Normal,
      ),
    )
  assert neighbour_support.results(outs)
    == [#(16, neighbour_support.friend_name), #(16, "")]
  assert neighbour_support.timers(outs) == [CancelDeadlineTimer]
  assert neighbour_support.holds(crossed) == None
}

/// The camp carried on to character select: the unit's report, the store's answer to its save,
/// the map's `Left` and the unit's end.
fn leaves_for_character_select(
  camping: State,
  rules: Rules,
  unit: unit_state.State,
) -> #(State, List(Out)) {
  let assert Some(character.Pulling(request:, ..)) = camping.pulling
  let answered = fn(outcome) { character_message.Answered(outcome:) }
  driver.steps(state: camping, rules:, messages: [
    character_message.Reported(
      from: unit.address,
      request:,
      report: unit_report.Report(
        revision: 1,
        place: unit.entered_at,
        health: Some(90),
      ),
    ),
    answered(
      character_ask.Answered(answer: store.ForMove(answer: store.PlaceSaved)),
    ),
    answered(character_ask.Mapped(answer: map_message.Left)),
    driver.unit_ended(unit.address),
  ])
}

pub fn after_each_end_the_next_invite_is_held_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(resident, unit, rules) = visit_support.a_resident()
  let invite = Invite(name: neighbour_support.own_name)
  let #(holding, _) =
    neighbour_support.told(state: resident, rules:, news: invite)
  let ends = [
    #("accept", answers(holding, rules, 1)),
    #("decline", answers(holding, rules, 0)),
    #("60 seconds", neighbour_support.timed_out(state: holding, rules:)),
  ]
  list.each(ends, fn(row) {
    let #(why, #(state, _)) = row
    // The accept's ask is answered before the next invite reaches the character.
    let #(state, _) = case state.asking {
      Some(_) ->
        neighbour_support.written(state:, rules:, answer: store.NeighbourGone)
      None -> #(state, [])
    }
    let #(next, outs) = neighbour_support.told(state:, rules:, news: invite)
    assert neighbour_support.holds(next) == Some(neighbour_support.friend_id)
      as why
    assert neighbour_support.timers(outs)
      == [StartDeadlineTimer(after_ms: 60_000)]
      as why
  })
  let #(camped, outs) = camps(holding, rules)
  assert neighbour_support.holds(camped) == None
  assert neighbour_support.timers(outs) == [CancelDeadlineTimer]
  // A tell that was on its way as the camp began is taken while the camp saves. The unit's
  // leave ends that invite too: nothing else cancels its timer.
  let #(camping, _) = camps(resident, rules)
  let #(late, _) = neighbour_support.told(state: camping, rules:, news: invite)
  assert neighbour_support.holds(late) == Some(neighbour_support.friend_id)
  let #(left, outs) = leaves_for_character_select(late, rules, unit)
  assert neighbour_support.holds(left) == None
  assert neighbour_support.timers(outs) == [CancelDeadlineTimer]
  assert neighbour_support.tells(outs)
    == [neighbour_support.telling(resident, Expired)]
  // A join that no map takes: the connection ends the invite the character carried.
  let effects =
    connection_character.neighbour_invite_left(
      neighbouring: holding.neighbouring,
      own: Sender(
        character_id: neighbour_support.own_id(holding),
        name: neighbour_support.own_name,
      ),
    )
  assert list.contains(effects, OwnEffect(CancelTimer(timer: TimerId(31))))
    as "a failed entry cancels timer 31"
}

pub fn an_invite_outlives_a_map_change_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(resident, unit, _) = visit_support.a_resident()
  let holding =
    neighbour_support.invited(resident)
    |> neighbour_support.listing([neighbour_support.friend()])
  let #(moved, _, _) =
    world_entry_support.rejoined_at(
      character: holding,
      entered: unit,
      landing: world_entry_support.landing_place(),
    )
  assert moved.neighbouring == holding.neighbouring
  assert !list.contains(
    connection_state.stay_timers_cancelled(),
    OwnEffect(CancelTimer(timer: TimerId(31))),
  )
    as "a map change or a pause leaves the invite's timer running"
}

pub fn a_refused_accept_makes_no_neighbour_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(resident, rules) = neighbour_support.a_resident()
  let #(asking, _) = answers(neighbour_support.invited(resident), rules, 1)
  let written = fn(answer) {
    character_ask.Answered(store.ForNeighbours(answer))
  }
  let rows = [
    #(
      "the accepter's list is full",
      written(store.NeighbourListFull(role: store.Accepter)),
      [#(11, "")],
      [],
    ),
    #(
      "the inviter's list is full, and the inviter is told",
      written(store.NeighbourListFull(role: store.Inviter)),
      [#(11, neighbour_support.friend_name)],
      [neighbour_support.telling(resident, Refused(code: 11, name: ""))],
    ),
    #(
      "the inviter was deleted",
      written(store.NeighbourGone),
      [#(6, neighbour_support.friend_name)],
      [],
    ),
    #(
      "a later login holds the character",
      written(store.NeighbourNotHeld),
      [],
      [],
    ),
  ]
  list.each(rows, fn(row) {
    let #(why, outcome, results, tells) = row
    let #(after, outs) =
      neighbour_support.outcome(state: asking, rules:, outcome:)
    assert neighbour_support.results(outs) == results as why
    assert neighbour_support.tells(outs) == tells as why
    assert neighbour_support.changes(outs) == [] as why
    assert after.neighbouring.neighbours == [] as why
    assert !neighbour_support.ends(outs) as why
  })
  let #(_, outs) =
    neighbour_support.outcome(
      state: asking,
      rules:,
      outcome: character_ask.Answered(store.Unavailable),
    )
  assert neighbour_support.ends(outs)
    as "a store away at an accept ends the connection"
  assert neighbour_support.results(outs) == []
}
