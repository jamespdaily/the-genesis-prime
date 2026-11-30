//// How a map's send to a unit becomes the message its host takes, and how the host's fence
//// treats a message for an earlier address (`genesis_prime/server.map_message`,
//// `genesis_prime/game/connection` `unit_sent`). Expected values are the part 3c shape of
//// issue 1483: a message names the address it was sent to, and a connection takes only
//// a message for its player's own address.

import connection_rule_support as rule_support
import game_connection_support as support
import genesis_prime/connection/exchange.{FromGame} as connection_exchange
import genesis_prime/game/connection as game_connection
import genesis_prime/map/message.{Left} as map_message
import genesis_prime/message/item_visual.{ItemVisual}
import genesis_prime/server
import genesis_prime/shared/chat_channel
import genesis_prime/shared/chat_tell
import genesis_prime/shared/effect_kind
import genesis_prime/shared/kill_credit.{Credit}
import genesis_prime/shared/strike_tell
import genesis_prime/shared/unit_news.{Appeared, LookChanged, PeerNews, Removed}
import genesis_prime/step.{EndedBeforeAnswer, NotRunning, OwnEvent, Woken}
import genesis_prime/store.{Character}
import genesis_prime/table/id.{ClassId, Creature2Id, Faction2Id}
import genesis_prime/unit/exchange.{
  ForUnit, FromMap, SentByFoe, SentByKill, SentByLine, SentByMap, SentByMove,
  SentByPeer,
}
import genesis_prime/world_map/generation
import genesis_prime/world_map/unit_address.{type UnitAddress}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import map_player_support as players
import map_support
import owned_test
import vendor_support

/// One kind of what a map sends to a unit, with the message the host takes it as for an
/// address.
fn kinds() -> List(#(String, map_message.Outgoing)) {
  let key =
    strike_tell.Key(
      cast_id: 1,
      occasion: strike_tell.AtGo(phase: 0),
      unit_id: 5,
    )
  [
    #("a notice", map_message.Noticed(notice: map_message.Gone(unit_id: 9))),
    #(
      "news",
      map_message.Relayed(
        delivered: map_message.News(news: PeerNews(unit_id: 9, news: Removed)),
      ),
    ),
    #(
      "a fight tell",
      map_message.Relayed(
        delivered: map_message.Tell(
          payload: map_message.Fight(told: strike_tell.Released(unit_id: 9)),
        ),
      ),
    ),
    #(
      "an answer",
      map_message.Relayed(
        delivered: map_message.Tell(
          payload: map_message.Struck(answered: strike_tell.Answered(
            key:,
            outcome: strike_tell.Deflected(gates_passed: []),
          )),
        ),
      ),
    ),
    #(
      "a kill credit",
      map_message.Relayed(
        delivered: map_message.Tell(
          payload: map_message.KillCredit(credit: Credit(
            unit_id: 9,
            creature_id: Creature2Id(1),
            faction_id: Faction2Id(0),
            level: 1,
          )),
        ),
      ),
    ),
    #(
      "a landing",
      map_message.Relayed(
        delivered: map_message.Landed(landing: players.answer(
          cast_id: 5,
          unit_id: 2,
        )),
      ),
    ),
    #(
      "a chat line",
      map_message.Relayed(
        delivered: map_message.Said(said: players.said_by(
          connection: 1,
          text: "Hi",
        )),
      ),
    ),
  ]
}

/// The address a message was sent to, as the host's message names it.
fn named(message: exchange.Message) -> Result(UnitAddress, Nil) {
  case message {
    ForUnit(address:, ..) -> Ok(address)
    _ -> Error(Nil)
  }
}

pub fn a_delivered_message_names_the_address_it_was_sent_to_for_each_kind_test() -> Nil {
  use <- owned_test.run(5000)
  let first = map_support.address(number: 1)
  let second = map_support.address(number: 2)
  list.each(kinds(), fn(row) {
    let #(kind, outgoing) = row
    // A process that is a member of two groups: each message names its own `to`.
    assert server.map_message(to: step.Unit(first), outgoing:)
      |> result.try(named)
      == Ok(first)
      as { kind <> ": sent to the first address, the message names it" }
    assert server.map_message(to: step.Unit(second), outgoing:)
      |> result.try(named)
      == Ok(second)
      as { kind <> ": sent to the second address, the message names that one" }
    assert server.map_message(
        to: step.Connection(step.ConnectionId(1)),
        outgoing:,
      )
      == Error(Nil)
      as { kind <> ": a send to a connection is no unit's message" }
  })
}

/// One kind of what a connection is sent (`StaySent`): its name, the messages sent first for
/// the player's present address to show what the kind acts on, and the message.
type Kind {
  Kind(name: String, first: List(exchange.StaySent), sent: exchange.StaySent)
}

/// A kind of each of the `StaySent` messages a connection takes, for a player that is unit
/// `unit_id` and, if `key` is given, has that cast open on the Beast 40: each is one the
/// player takes at its present address, with a state or an effect to show for it.
fn sent_of_each_kind(
  run run: Int,
  unit_id unit_id: Int,
  key key: Option(strike_tell.Key),
) -> List(Kind) {
  let appeared =
    SentByPeer(PeerNews(
      unit_id: 9,
      news: Appeared(
        unit: support.another_unit(),
        generation: generation.first(),
      ),
    ))
  let shown = [appeared]
  let assert OwnEvent(Woken(ForUnit(sent: strike, ..))) =
    support.a_beast_strike(unit_id)
    as "a strike is a creature's message for a unit"
  let answers = case key {
    Some(key) -> {
      let assert OwnEvent(Woken(ForUnit(sent: answered, ..))) =
        support.landed(key:)
        as "an answer is a creature's message for a unit"
      [Kind("an answer", [], answered)]
    }
    None -> []
  }
  list.append(answers, [
    Kind(
      "a notice",
      [],
      SentByMap(map_message.SeenBy(
        by: map_support.address(number: 3),
        unit_id: support.viewer_unit_id(3),
        generation: support.viewer_sight(3),
      )),
    ),
    Kind("news of a unit", [], appeared),
    Kind(
      "news of a removal",
      shown,
      SentByPeer(PeerNews(unit_id: 9, news: Removed)),
    ),
    Kind(
      "news of an ally's cast",
      shown,
      SentByPeer(PeerNews(
        unit_id: 9,
        news: support.held_cast_started(cast_id: 2_147_497_985, caster: 7),
      )),
    ),
    Kind(
      "news of a look",
      shown,
      SentByPeer(PeerNews(
        unit_id: 9,
        news: LookChanged(item_visuals: [
          ItemVisual(slot: 64, display_id: 7221, item_color_set_id: 0, dye: 0),
        ]),
      )),
    ),
    Kind(
      "a move",
      shown,
      SentByMove(support.moving(
        unit_id: 9,
        generation: generation.first(),
        server_time_ms: 1,
        commands: support.moved_unit_commands(),
      )),
    ),
    Kind(
      "a line",
      [],
      SentByLine(chat_tell.Said(
        speaker: chat_tell.Speaker(
          realm_id: 1,
          character_id: 7,
          name: "Zed Other",
          faction_id: 167,
          unit_id: 9,
          map: support.camp_map(),
          incarnation: run,
        ),
        line: chat_tell.Line(
          channel_type: chat_channel.Say,
          channel_id: 0,
          text: [0x48, 0x69],
          formats: [],
        ),
      )),
    ),
    Kind("a threat", [], SentByFoe(strike_tell.Threatened(unit_id: 7, life: 3))),
    Kind(
      "a release",
      [SentByFoe(strike_tell.Threatened(unit_id: 7, life: 3))],
      SentByFoe(strike_tell.Released(unit_id: 7)),
    ),
    Kind("a strike", [], strike),
    Kind(
      "a kill",
      [],
      SentByKill(Credit(
        unit_id: 9,
        creature_id: Creature2Id(73_464),
        faction_id: Faction2Id(0),
        level: 1,
      )),
    ),
    Kind(
      "a player's tell",
      [],
      support.a_player_strike(from: 3, cast_id: 100, outgoing: 1.0, heals: [
        #(effect_kind.Health, 40),
      ]),
    ),
    Kind(
      "a notice of an object",
      [],
      SentByMap(map_message.ObjectsSeen(units: [support.object_unit(21)])),
    ),
    Kind(
      "a notice that an object is gone",
      [SentByMap(map_message.ObjectsSeen(units: [support.object_unit(20)]))],
      SentByMap(map_message.ObjectsUnseen(unit_ids: [20])),
    ),
  ])
}

/// Each of `kind`'s first messages fed to `state` as sent to `address`.
fn after_the_first(
  state state: game_connection.State,
  address address: UnitAddress,
  kind kind: Kind,
) -> game_connection.State {
  list.fold(kind.first, state, fn(state, sent) {
    support.feed(state, support.for_unit(address, sent)).0
  })
}

/// A player in the world after one stay, as a Medic: the state it is in, the address of its
/// stay before and of this one, its unit id and the cast it has open, if any.
type Moment {
  Moment(
    name: String,
    state: game_connection.State,
    before: UnitAddress,
    present: UnitAddress,
    run: Int,
    unit_id: Int,
    key: Option(strike_tell.Key),
  )
}

/// The Medic after a camp and its entry again, in its second unit, with a cast pressed on
/// the Beast 40 (its key), and the state of its camp, in character select.
fn medic_after_a_camp() -> #(
  game_connection.State,
  game_connection.State,
  strike_tell.Key,
) {
  let medic = Character(..support.world_character(), class_id: ClassId(4))
  let #(first, _) =
    support.feed(support.medic_in_world(), support.beast_appears(unit_id: 40))
  let camped = support.camp_from(first)
  let #(again, _) = support.entered_again_from(camped, medic)
  let #(again, _) =
    support.feed(
      again,
      support.in_second_unit(support.beast_appears(unit_id: 40)),
    )
  let #(again, pressed) =
    support.press_paralytic_surge(state: again, client_cast_id: 1)
  let assert [#(40, key)] = support.strikes_told(pressed)
    as "the cast on the Beast tells its strike"
  #(camped, again, key)
}

/// The stays after which a message of the stay before can still arrive, each with the
/// player's second unit: a camp and a play again (in the same run of the map), the
/// Holocrypt's join, and a join in a run that restarted: it gives the player the number
/// 5 and the unit id 5 of its first unit again, and only the run tells the two addresses
/// apart. The first run's Joined and the second's are the same number: a change of map
/// between two runs that both issue number 5 changes nothing a connection counts.
fn moments() -> List(Moment) {
  let #(_, again, key) = medic_after_a_camp()
  let #(holocrypt, joined) = support.at_the_holocrypt()
  assert support.player_in(joined).unit_id == 6
  let next_run = support.incarnation + 1
  let #(restarted, rejoined) =
    support.at_the_holocrypt_in(support.map_run_with_four_players(next_run))
  assert support.player_in(rejoined).unit_id == support.own_unit_id
  let later = map_support.address_for(incarnation: next_run, number: 5, rank: 1)
  assert unit_address.number(address: later)
    == unit_address.number(address: support.own_address())
    as "both runs issue the same number"
  assert later != support.own_address()
    as "the addresses differ: the run is part of the address"
  [
    Moment(
      name: "a camp and a play again",
      state: again,
      before: support.own_address(),
      present: support.own_address_again(),
      run: support.incarnation,
      unit_id: 6,
      key: Some(key),
    ),
    Moment(
      name: "the Holocrypt's join",
      state: holocrypt,
      before: support.own_address(),
      present: support.own_address_again(),
      run: support.incarnation,
      unit_id: 6,
      key: None,
    ),
    Moment(
      name: "a join in a run that restarted and gave the same number and unit id",
      state: restarted,
      before: support.own_address(),
      present: later,
      run: next_run,
      unit_id: support.own_unit_id,
      key: None,
    ),
  ]
}

pub fn a_message_for_an_earlier_address_reaches_no_unit_for_each_kind_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(camped, _, key) = medic_after_a_camp()
  let kinds =
    sent_of_each_kind(run: support.incarnation, unit_id: 6, key: Some(key))
  // In the world after `Joined`, whichever stay it follows: each kind sent to the address
  // before leaves the connection as it was, and the same kind sent to its present address
  // does not.
  list.each(moments(), fn(moment) {
    let kinds =
      sent_of_each_kind(
        run: moment.run,
        unit_id: moment.unit_id,
        key: moment.key,
      )
    list.each(kinds, fn(kind) {
      let prepared =
        after_the_first(state: moment.state, address: moment.present, kind:)
      let #(own_state, own) =
        support.feed(prepared, support.for_unit(moment.present, kind.sent))
      assert own_state != prepared || rule_support.effects_of(own) != []
        as {
          moment.name
          <> ", "
          <> kind.name
          <> ": control: sent to the present address it changes something"
        }
      let #(after, taken) =
        support.feed(prepared, support.for_unit(moment.before, kind.sent))
      assert rule_support.effects_of(taken) == [] && after == prepared
        as {
          moment.name
          <> ", "
          <> kind.name
          <> ": sent to the address before, nothing is sent and nothing changes"
        }
    })
  })
  // In character select after a camp, or after the leave was answered by a map that had
  // ended: the player is in no unit, and nothing waits for the unit that comes.
  list.each(
    [step.Answer(FromGame(FromMap(Left))), NotRunning, EndedBeforeAnswer],
    fn(outcome) {
      let #(selecting, _) = case outcome {
        step.Answer(_) -> #(camped, Nil)
        _ -> {
          let #(state, taken) = support.leaving_the_map()
          #(support.answer(state:, taken:, outcome:).0, Nil)
        }
      }
      list.each(kinds, fn(kind) {
        let #(after, taken) =
          support.feed(
            selecting,
            support.for_unit(support.own_address(), kind.sent),
          )
        assert rule_support.effects_of(taken) == [] && after == selecting
          as {
            kind.name
            <> ": in character select, a message for the unit before is dropped"
          }
      })
    },
  )
  // While the join after the camp waits for the map the shell takes no delivery: each kind
  // sent to the earlier address waits behind the ask and is taken after the answer, where the
  // first block's fence drops it, and the answer is as it is with no message.
  let #(waiting, joining) =
    support.joining_from(
      support.camp_from(support.medic_in_world()),
      support.world_character(),
    )
  let answer_of =
    support.mapped(map_state: support.map_after_a_stay(), taken: joining).1
  let #(_, baseline) =
    support.answer(
      state: waiting,
      taken: joining,
      outcome: step.Answer(FromGame(FromMap(answer_of))),
    )
  list.each(kinds, fn(kind) {
    let #(_, taken) =
      support.taken_after(
        answered: support.answer(
          state: waiting,
          taken: joining,
          outcome: step.Answer(FromGame(FromMap(answer_of))),
        ),
        arrived: [
          fn(state) {
            support.feed(
              state,
              support.for_unit(support.own_address(), kind.sent),
            )
          },
        ],
      )
    assert rule_support.effects_of(taken) == rule_support.effects_of(baseline)
      as {
        kind.name
        <> ": sent for the earlier address while the join waited, it changes nothing the answer does"
      }
  })
  let #(entered, _) =
    support.answer(
      state: waiting,
      taken: joining,
      outcome: step.Answer(FromGame(FromMap(answer_of))),
    )
  let #(_, taken) =
    support.feed(
      entered,
      support.in_second_unit(support.event_of(support.Appears)),
    )
  assert support.written_ids(taken) == [0x0262]
    as "control: a message for the address Joined gave is taken"
  // While a sale waits for the store the shell takes what the map sends after the answer: a
  // message for another address is dropped then, and one for the player's own is taken.
  let #(selling, sale) = vendor_support.selling()
  let sold = vendor_support.sale_saved()
  list.each(
    sent_of_each_kind(
      run: support.incarnation,
      unit_id: support.own_unit_id,
      key: None,
    ),
    fn(kind) {
      // The kind's first messages and then the one under test, all sent while the sale is out.
      let first =
        list.map(kind.first, fn(sent) {
          fn(state) {
            support.feed(state, support.for_unit(support.own_address(), sent))
          }
        })
      let arriving_with = fn(address) {
        support.taken_after(
          answered: support.answer(state: selling, taken: sale, outcome: sold),
          arrived: list.append(first, [
            fn(state) {
              support.feed(state, support.for_unit(address, kind.sent))
            },
          ]),
        ).1
      }
      let baseline =
        support.taken_after(
          answered: support.answer(state: selling, taken: sale, outcome: sold),
          arrived: first,
        ).1
      assert rule_support.effects_of(arriving_with(support.viewer_address(2)))
        == rule_support.effects_of(baseline)
        as {
          kind.name
          <> ": arriving during a sale for another address, it changes nothing when taken"
        }
      assert rule_support.effects_of(arriving_with(support.own_address()))
        != rule_support.effects_of(baseline)
        as {
          kind.name
          <> ": control: arriving during a sale for its own address, it changes what the answer does"
        }
    },
  )
}

pub fn a_connection_takes_its_address_from_joined_and_drops_a_message_for_another_that_waited_for_the_join_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(waiting, joining) = support.joining()
  let answer = support.map_answer(joining)
  let entered_with = fn(event) {
    let #(_, taken) =
      support.taken_after(
        answered: support.answer(
          state: waiting,
          taken: joining,
          outcome: step.Answer(
            connection_exchange.FromGame(exchange.FromMap(answer)),
          ),
        ),
        arrived: [fn(state) { support.feed(state, event) }],
      )
    support.written_ids(taken)
  }
  let #(_, baseline) =
    support.answer(
      state: waiting,
      taken: joining,
      outcome: step.Answer(
        connection_exchange.FromGame(exchange.FromMap(answer)),
      ),
    )
  let for_another_address =
    entered_with(support.for_unit(
      support.viewer_address(3),
      SentByPeer(PeerNews(unit_id: 9, news: Removed)),
    ))
  let for_a_later_number =
    entered_with(support.in_unit(
      count: 2,
      event: support.event_of(support.Appears),
    ))
  assert for_another_address == support.written_ids(baseline)
    as "a message for an address Joined did not give changes nothing the answer writes: nothing is written beyond the burst"
  assert for_a_later_number == support.written_ids(baseline)
    as "a message for the next number of the connection, one Joined did not give, is dropped the same way"
}
