//// A character's side of a player trade against the trades service's rule, with no process
//// (`support/trade_desk_support`): what each client is written for an invite, its answer, its
//// cancel and its end. The client's part is what the frames mean to it: a 0x193 replaces any
//// trade record it holds, and only a 0x196 with the end flag frees the record
//// (`opcode.0x193`, `0x1403a6fa0`).
//// - `P2PTrading.P2PTradeResultCode`: 0 ErrorInitiating, 1 PlayerLogOut, 2 PlayerCanceled, 3
////   PlayerAcceptedInvite, 4 PlayerDeclinedInvite, 5 MissingPlayer, 16 TargetBusy, 17
////   TargetNotAllowedToTrade, 18 InviteFailedNoTrading. [client]
//// - `0x1403ada10`: two players may trade while each is within 6.0 m of the other, less both
////   hit radii, and neither rides, fights or is dead. [client]
//// - The server's own choices: an invite waits 30 s, then ends for both with 2; a failed
////   range or an own state that bars a trade ends with 0, the client naming no code for it (a
////   marked guess). [repo]

import genesis_prime/character/character
import genesis_prime/character/character_out
import genesis_prime/character/character_settings
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/character/trade/trade
import genesis_prime/data/message/client_request
import genesis_prime/data/message/trade_accept.{TradeAccept}
import genesis_prime/data/message/trade_asked as asked
import genesis_prime/data/message/trade_cancel.{TradeCancel}
import genesis_prime/data/message/trade_decline.{TradeDecline}
import genesis_prime/data/message/trade_invite.{TradeInvite}
import genesis_prime/data/message/trade_result
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/trades/trades_rule
import genesis_prime/shared/player/after_save
import genesis_prime/shared/trade/trade_tell
import genesis_prime/shared/unit/unit_facts
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import map/map_support
import support/character_rule_driver_support as driver
import support/facts_support
import support/game_connection_support
import support/place_support
import support/trade_desk_support.{type Desk, type Person, Person, Result, Shown} as desk
import tools/owned_test

const ann = desk.ann

const bo = desk.bo

const cy = desk.cy

/// Ann's invite to Bo, shown to Bo, with what was written forgotten.
fn shown() -> Desk {
  desk.desk()
  |> desk.invite(from: ann, to: bo)
  |> desk.deliver
  |> desk.forget
}

/// Ann and Bo in a trade Bo accepted, with what was written forgotten.
fn open() -> Desk {
  shown()
  |> desk.ask(number: bo, asked: asked.TradeAccept(TradeAccept))
  |> desk.deliver
  |> desk.forget
}

pub fn an_invite_to_a_unit_that_is_no_player_in_sight_ends_with_missing_player_test() -> Nil {
  use <- owned_test.run(5000)
  // A unit no picture holds, and the player's own unit.
  list.each([999, desk.unit_id(ann)], fn(partner_unit_id) {
    let played =
      desk.desk()
      |> desk.ask(
        number: ann,
        asked: asked.TradeInvite(TradeInvite(partner_unit_id:)),
      )
    assert desk.everyone(played) == #([Result(5, 1)], [], [])
    assert desk.quiet(played)
  })
}

/// Bo moved to `metres` from Ann between the centres of their hit circles.
fn apart(metres: Float) -> fn(Person) -> Person {
  fn(person) { Person(..person, place: place_support.east_of_live(metres)) }
}

pub fn an_invite_past_six_metres_between_the_hit_circles_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  // 6.0 m and two radii of `place_support.player_hit_radius`, 1.2 m, are 8.4 m.
  let #(beyond, within) = #(8.5, 8.3)
  let refused =
    desk.desk()
    |> desk.with_person(number: bo, change: apart(beyond))
    |> desk.invite(from: ann, to: bo)
    |> desk.deliver
  assert desk.everyone(refused) == #([Result(0, 1)], [], [])

  let invited =
    desk.desk()
    |> desk.with_person(number: bo, change: apart(within))
    |> desk.invite(from: ann, to: bo)
    |> desk.deliver
  assert desk.everyone(invited) == #([], [Shown(desk.unit_id(ann))], [])
}

pub fn an_invite_is_refused_while_either_side_is_dead_fighting_or_riding_test() -> Nil {
  use <- owned_test.run(5000)
  let states: List(#(String, fn(Person) -> Person)) = [
    #("dead", fn(person) { Person(..person, dead: True) }),
    #("fighting", fn(person) { Person(..person, in_combat: True) }),
    #("riding", fn(person) { Person(..person, riding: True) }),
  ]
  list.each(states, fn(row) {
    let #(name, change) = row
    let own =
      desk.desk()
      |> desk.with_person(number: ann, change:)
      |> desk.invite(from: ann, to: bo)
      |> desk.deliver
    assert desk.everyone(own) == #([Result(0, 1)], [], [])
      as { "the inviter is " <> name }

    let partners =
      desk.desk()
      |> desk.with_person(number: bo, change:)
      |> desk.invite(from: ann, to: bo)
      |> desk.deliver
    assert desk.everyone(partners) == #([Result(17, 1)], [], [])
      as { "the invited player is " <> name }
  })
}

pub fn an_invite_to_a_player_in_a_trade_is_busy_and_leaves_that_trade_alone_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([bo, ann], fn(taken) {
    let played =
      shown()
      |> desk.invite(from: cy, to: taken)
      |> desk.deliver
    assert desk.everyone(played) == #([], [], [Result(16, 1)])

    let accepted =
      played
      |> desk.forget
      |> desk.ask(number: bo, asked: asked.TradeAccept(TradeAccept))
      |> desk.deliver
    assert desk.everyone(accepted) == #([Result(3, 0)], [Result(3, 0)], [])
  })
}

pub fn two_players_who_invite_each_other_at_once_get_one_trade_test() -> Nil {
  use <- owned_test.run(5000)
  // Who asks first, then what Ann and Bo are written, and who of the two may accept.
  let rows = [
    #(ann, bo, #([], [Shown(desk.unit_id(ann))], []), bo),
    #(bo, ann, #([Shown(desk.unit_id(bo))], [], []), ann),
  ]
  list.each(rows, fn(row) {
    let #(first, second, written, invited) = row
    let played =
      desk.desk()
      |> desk.invite(from: first, to: second)
      |> desk.invite(from: second, to: first)
      |> desk.deliver
    assert desk.everyone(played) == written

    let accepted =
      played
      |> desk.forget
      |> desk.ask(number: invited, asked: asked.TradeAccept(TradeAccept))
      |> desk.deliver
    assert desk.everyone(accepted) == #([Result(3, 0)], [Result(3, 0)], [])
  })
}

pub fn a_late_refusal_of_an_older_invite_does_not_free_the_new_one_test() -> Nil {
  use <- owned_test.run(5000)
  // Cy ignores Bo, whose invite is still on its way to Cy when Ann's reaches Bo.
  let played =
    desk.desk()
    |> desk.with_person(number: cy, change: fn(person) {
      Person(..person, ignored: [bo])
    })
    |> desk.invite(from: bo, to: cy)
    |> desk.deliver_except(held: cy)
    |> desk.invite(from: ann, to: bo)
    |> desk.deliver_except(held: cy)
    |> desk.deliver
  assert desk.everyone(played) == #([], [Shown(desk.unit_id(ann))], [])

  let accepted =
    played
    |> desk.forget
    |> desk.ask(number: bo, asked: asked.TradeAccept(TradeAccept))
    |> desk.deliver
  assert desk.everyone(accepted) == #([Result(3, 0)], [Result(3, 0)], [])
}

pub fn the_partner_is_told_of_an_invite_only_once_the_service_holds_it_test() -> Nil {
  use <- owned_test.run(5000)
  // Whom Bo ignores, what each client is written once Ann's tell reaches the service, and what
  // Bo's 0x18c then writes.
  let rows = [
    #(
      "Bo may trade",
      [],
      #([], [Shown(desk.unit_id(ann))], []),
      #([Result(3, 0)], [Result(3, 0)], []),
    ),
    #("Bo ignores Ann", [ann], #([Result(17, 1)], [], []), #([], [], [])),
  ]
  list.each(rows, fn(row) {
    let #(name, ignored, written, accepted) = row
    let played =
      desk.desk()
      |> desk.with_person(number: bo, change: fn(person) {
        Person(..person, ignored:)
      })
      |> desk.invite(from: ann, to: bo)
      |> desk.deliver_except_tells(from: ann)
      |> desk.deliver
    assert desk.everyone(played) == written as name

    let answered =
      played
      |> desk.forget
      |> desk.ask(number: bo, asked: asked.TradeAccept(TradeAccept))
      |> desk.deliver
    assert desk.everyone(answered) == accepted as name
  })
}

pub fn an_invite_that_ends_before_the_service_holds_it_is_never_told_test() -> Nil {
  use <- owned_test.run(5000)
  // What ends Ann's invite before the service's answer to it reaches her, the result she is
  // written, with the end flag, and what comes before she invites again.
  let stays = fn(played) { played }
  let rows: List(#(String, fn(Desk) -> Desk, Int, fn(Desk) -> Desk)) = [
    #(
      "Ann cancels",
      fn(invited) {
        invited
        |> desk.deliver_except(held: ann)
        |> desk.ask(number: ann, asked: asked.TradeCancel(TradeCancel))
      },
      2,
      stays,
    ),
    #(
      "Ann leaves the world",
      fn(invited) {
        invited
        |> desk.deliver_except(held: ann)
        |> desk.leaves_world(number: ann)
      },
      1,
      desk.enters_world(_, number: ann),
    ),
    #(
      "the service ends",
      fn(invited) {
        invited
        |> desk.deliver_except_tells(from: ann)
        |> desk.service_restarts
      },
      13,
      stays,
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, ends, code, before_again) = row
    let played =
      desk.desk()
      |> desk.invite(from: ann, to: bo)
      |> ends
      |> desk.deliver
    assert desk.everyone(played) == #([Result(code, 1)], [], []) as name
    assert !desk.posted_to(played, number: bo) as name
    assert desk.timer_lengths(played) == [] as name

    let again =
      played
      |> before_again
      |> desk.forget
      |> desk.invite(from: ann, to: bo)
      |> desk.deliver
    assert desk.everyone(again) == #([], [Shown(desk.unit_id(ann))], []) as name
  })
}

pub fn an_invite_from_an_ignored_player_is_not_shown_test() -> Nil {
  use <- owned_test.run(5000)
  let played =
    desk.desk()
    |> desk.with_person(number: bo, change: fn(person) {
      Person(..person, ignored: [ann])
    })
    |> desk.invite(from: ann, to: bo)
    |> desk.deliver
  assert desk.everyone(played) == #([Result(17, 1)], [], [])
}

pub fn an_accept_tells_both_sides_test() -> Nil {
  use <- owned_test.run(5000)
  let played =
    desk.desk()
    |> desk.invite(from: ann, to: bo)
    |> desk.deliver
    |> desk.ask(number: bo, asked: asked.TradeAccept(TradeAccept))
    |> desk.deliver
  assert desk.everyone(played)
    == #([Result(3, 0)], [Shown(desk.unit_id(ann)), Result(3, 0)], [])
}

pub fn a_decline_frees_both_clients_test() -> Nil {
  use <- owned_test.run(5000)
  let played =
    shown()
    |> desk.ask(number: bo, asked: asked.TradeDecline(TradeDecline))
    |> desk.deliver
  assert desk.everyone(played) == #([Result(4, 1)], [Result(18, 1)], [])

  let again =
    played
    |> desk.forget
    |> desk.invite(from: cy, to: bo)
    |> desk.deliver
  assert desk.everyone(again) == #([], [Shown(desk.unit_id(cy))], [])
}

pub fn an_unanswered_invite_ends_for_both_after_its_time_test() -> Nil {
  use <- owned_test.run(5000)
  let waiting = shown()
  assert desk.timer_lengths(waiting) == [30_000]
  let ended = waiting |> desk.time_passes |> desk.deliver
  assert desk.everyone(ended) == #([Result(2, 1)], [Result(2, 1)], [])
  assert desk.timer_lengths(ended) == []
  let again =
    ended
    |> desk.forget
    |> desk.invite(from: cy, to: bo)
    |> desk.deliver
  assert desk.everyone(again) == #([], [Shown(desk.unit_id(cy))], [])

  // An invite whose partner's connection never takes it ends for the inviter.
  let unheard =
    desk.desk()
    |> desk.invite(from: ann, to: cy)
    |> desk.deliver_except(held: cy)
    |> desk.time_passes
    |> desk.deliver_except(held: cy)
  assert desk.everyone(unheard) == #([Result(2, 1)], [], [])
}

pub fn a_cancel_from_either_side_frees_both_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([ann, bo], fn(canceller) {
    list.each([shown(), open()], fn(traded) {
      let played =
        traded
        |> desk.ask(number: canceller, asked: asked.TradeCancel(TradeCancel))
        |> desk.deliver
      assert desk.everyone(played) == #([Result(2, 1)], [Result(2, 1)], [])
      assert desk.timer_lengths(played) == []
    })
  })
}

pub fn a_cancel_or_decline_with_no_trade_changes_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  // The client sends 0x18f as its window loads and every frame a partner is invalid, and both
  // as the crafting window closes (trading.lua:135, 489-497).
  let cancelled =
    shown()
    |> desk.ask(number: ann, asked: asked.TradeCancel(TradeCancel))
    |> desk.deliver
  assert desk.everyone(cancelled) == #([Result(2, 1)], [Result(2, 1)], [])
    as "the trade that was there is over"
  let ended = desk.forget(cancelled)
  list.each([desk.desk(), ended], fn(idle) {
    list.each(
      [
        asked.TradeCancel(TradeCancel),
        asked.TradeDecline(TradeDecline),
        asked.TradeAccept(TradeAccept),
      ],
      fn(asked) {
        let played = desk.ask(idle, number: ann, asked:)
        assert desk.everyone(played) == #([], [], [])
        assert desk.quiet(played)
      },
    )
  })
}

/// What the rule has the connection carry out for the trade feature.
fn carried(outs: List(character_out.Out)) -> List(trade.ShellEffect) {
  list.filter_map(outs, fn(out) {
    case out {
      character_out.Traded(effect:) -> Ok(effect)
      _ -> Error(Nil)
    }
  })
}

/// Whether the rule told another player's connection of a trade.
fn tells_partner(outs: List(character_out.Out)) -> Bool {
  list.any(carried(outs), fn(effect) {
    case effect {
      trade.TellPartner(..) -> True
      _ -> False
    }
  })
}

/// Facts that hold Bo's unit, unit id 102, where the player stands.
fn facts_beside_bo() -> unit_facts.Facts {
  let facts = facts_support.at(dict.new(), now_ms: 0)
  let partner =
    unit_facts.AnotherPlayer(
      address: Some(map_support.address(number: bo)),
      place: Some(facts.place),
      hit_radius: place_support.player_hit_radius,
      faction_id: 166,
    )
  unit_facts.Facts(
    ..facts,
    units: dict.from_list([#(desk.unit_id(bo), partner)]),
  )
}

/// The client's 0x192 naming Bo's unit, as the player's unit forwards it.
fn invites_bo() -> character_message.Message {
  character_message.Forwarded(
    seq: 1,
    intent: intent_character.AfterUnit(
      client_request.Trade(asked.TradeInvite(TradeInvite(desk.unit_id(bo)))),
    ),
    facts: facts_beside_bo(),
  )
}

/// The two ways a character leaves the world while its player plays on: what ends the stay of
/// the character whose unit is `unit`.
fn leaving(unit: UnitAddress) -> List(#(String, character_message.Message)) {
  [
    #("a camp", character_message.Save(then: after_save.Camped)),
    #(
      "a map change",
      character_message.MapChange(
        from: unit,
        move: character_message.Move(
          place: place_support.live_character_place(),
          health: None,
          told: None,
          kind: character_message.Ordered,
        ),
      ),
    ),
  ]
}

/// The character's rule after its client invited the player at the unit 102, who stands where
/// it does, and the service answered that it holds the invite: the character and its rules.
fn inviting() -> #(character.State, character_settings.Rules) {
  let #(player, rules) = driver.a_medic_at(level: 3)
  let #(invited, outs) =
    driver.steps(state: player.character, rules:, messages: [invites_bo()])
  let assert [invite] =
    list.filter_map(carried(outs), fn(effect) {
      case effect {
        trade.TellTrades(
          message: trades_rule.Message(
            command: trades_rule.Inviting(invite:),
            ..,
          ),
          ..,
        ) -> Ok(invite)
        _ -> Error(Nil)
      }
    })
    as "the service is told of the invite"
  assert !tells_partner(outs) as "the service has not answered"
  let #(held, outs) =
    driver.steps(state: invited, rules:, messages: [
      character_message.TradeDelivered(trades_rule.Registered(invite:)),
    ])
  assert tells_partner(outs) as "the partner is told of the invite"
  #(held, rules)
}

/// The result code and end flag of each 0x196 among what the rule wrote.
fn written_results(outs: List(character_out.Out)) -> List(#(Int, Int)) {
  game_connection_support.decoded(
    driver.all_frames(outs:),
    trade_result.message_id,
    trade_result.decode,
  )
  |> list.map(fn(sent) { #(sent.result, sent.ended) })
}

pub fn a_camp_or_a_map_change_ends_the_trade_for_the_partner_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(invited, rules) = inviting()
  list.each(leaving(invited.unit), fn(row) {
    let #(name, message) = row
    let #(_, outs) = driver.steps(state: invited, rules:, messages: [message])
    assert written_results(outs) == [#(1, 1)]
      as { name <> " ends the client's own record" }
    assert list.any(carried(outs), fn(effect) {
      case effect {
        trade.TellTrades(
          message: trades_rule.Message(command: trades_rule.Leave, ..),
          ..,
        ) -> True
        _ -> False
      }
    })
      as { name <> " tells the service the character left" }
  })

  list.each([shown(), open()], fn(traded) {
    let played =
      traded
      |> desk.leaves_world(number: ann)
      |> desk.deliver
    assert desk.everyone(played) == #([Result(1, 1)], [Result(1, 1)], [])
    assert desk.timer_lengths(played) == []
  })
}

pub fn a_player_who_left_the_world_takes_no_trade_message_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(player, rules) = driver.a_medic_at(level: 3)
  let unit = player.character.unit
  let invite = trades_rule.InviteRef(map_support.address(number: bo), 1)
  // What reaches the character once it has left, and the results its client is then written,
  // each with the end flag: the client made a record as it sent its own 0x192.
  let rows = [
    #(
      "a Show",
      character_message.TradeDelivered(trades_rule.Show(
        invite:,
        to: unit,
        inviter_unit_id: desk.unit_id(bo),
      )),
      [],
    ),
    #(
      "a peer's invite",
      character_message.Event(
        from: unit,
        facts: facts_beside_bo(),
        event: character_message.TradeTold(trade_tell.Invite(
          invite:,
          inviter_unit_id: desk.unit_id(bo),
          inviter_character_id: bo,
        )),
      ),
      [],
    ),
    #("the client's own 0x192", invites_bo(), [#(1, 1)]),
  ]
  list.each(leaving(unit), fn(way) {
    let #(way, message) = way
    let #(left, _) =
      driver.steps(state: player.character, rules:, messages: [message])
    list.each(rows, fn(row) {
      let #(name, message, results) = row
      let name = name <> " after " <> way
      let #(_, outs) = driver.steps(state: left, rules:, messages: [message])
      assert written_results(outs) == results as name
      assert list.length(driver.all_frames(outs:)) == list.length(results)
        as name
      assert carried(outs) == [] as name
    })
  })

  // Bo leaves while what he tells the service waits, so the service shows him Ann's invite
  // before it learns that he left.
  let played =
    desk.desk()
    |> desk.invite(from: ann, to: bo)
    |> desk.deliver_except_tells(from: bo)
    |> desk.leaves_world(number: bo)
    |> desk.deliver
  assert desk.everyone(played) == #([Result(1, 1)], [], [])
}

pub fn an_invite_its_senders_client_no_longer_holds_is_never_shown_test() -> Nil {
  use <- owned_test.run(5000)
  // Ann's invite is still on its way to Cy when Bo's is shown to Ann, whose client then holds
  // Bo's record in place of its own, and declines it.
  let played =
    desk.desk()
    |> desk.invite(from: ann, to: cy)
    |> desk.deliver_except(held: cy)
    |> desk.invite(from: bo, to: ann)
    |> desk.deliver_except(held: cy)
    |> desk.ask(number: ann, asked: asked.TradeDecline(TradeDecline))
    |> desk.deliver_except(held: cy)
  assert desk.timer_lengths(played) == []
  let reached =
    played
    |> desk.forget
    |> desk.deliver
  assert desk.everyone(reached) == #([], [], [])

  let again =
    reached
    |> desk.ask(number: cy, asked: asked.TradeAccept(TradeAccept))
    |> desk.deliver
    |> desk.forget
    |> desk.invite(from: ann, to: bo)
    |> desk.deliver
  assert desk.everyone(again) == #([], [Shown(desk.unit_id(ann))], [])
  let cancelled =
    again
    |> desk.forget
    |> desk.ask(number: ann, asked: asked.TradeCancel(TradeCancel))
    |> desk.deliver
  assert desk.everyone(cancelled) == #([Result(2, 1)], [Result(2, 1)], [])
}

pub fn an_invite_sent_while_a_record_is_held_leaves_that_trade_alone_test() -> Nil {
  use <- owned_test.run(5000)
  let played =
    shown()
    |> desk.invite(from: bo, to: cy)
    |> desk.deliver
  assert desk.everyone(played) == #([], [], [])

  let accepted =
    played
    |> desk.ask(number: bo, asked: asked.TradeAccept(TradeAccept))
    |> desk.deliver
  assert desk.everyone(accepted) == #([Result(3, 0)], [Result(3, 0)], [])
}
