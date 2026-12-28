//// The duels of a map as a pure rule (genesis_prime/map/duel). Expected values come from
//// these places.
//// - The reasons are the client's, `enum.DuelFailure`, and which refusal wins when two hold
////   follows bezgelor's order; a target whose client still loads is invalid (12) as a
////   server choice, since such a client has no unit of its own (`opcode.0x896`).
//// - Only the player asked holds a challenge it can decline (`0x140701180`).
//// - A challenge lasts 30 s and reaches 40 m with height left out: bezgelor's values, taken
////   as marked guesses.
//// - The end reasons are the client's (`opcode.0x894`): 4 declined, 5 cancelled, and any
////   other a forfeit: 2 for a give-up and 3 for a duellist that dies, leaves or enters a
////   Sanctuary, a split taken from bezgelor.
//// - The countdown is GameFormula 896's `dataint0`, 5000 ms. Messages 0x893 and 0x895 and the
////   reasons 4 and 5 go to the two alone (`0x1403ed371`, `0x1403de240`).

import genesis_prime/data/message/duel_end_reason.{
  type DuelEndReason, Cancelled, Declined, Forfeit, ForfeitByLeaving,
}
import genesis_prime/data/message/duel_failure.{
  AlreadyDueling, Dead, InCombat, InvalidTarget, NotAllowedHere,
  NotAllowedWhereTargetIs, OtherFaction, RequestPending, TargetAlreadyDueling,
  TargetDead, TargetInCombat, TargetRequestPending, TooFar,
}
import genesis_prime/map/duel.{
  type Duellist, type Duels, type Effect, type Input, Accepted, Announce, Asked,
  Declined as DeclineAsked, Died, Due, Duellist, Forfeited, Left, Moved,
  NoChallenge, NoDuel, Tell,
}
import genesis_prime/map/message as map_message
import gleam/list
import gleam/option.{type Option, None, Some}
import map/map_support
import support/fixture_tables
import support/place_support
import tools/owned_test

/// The player `number`, unit `number` times ten, a living Dominion player at `x`, `y`, `z`
/// whose client is loaded, outside any Sanctuary.
fn at(number: Int, x x: Float, y y: Float, z z: Float) -> Duellist {
  Duellist(
    address: map_support.address(number:),
    unit_id: number * 10,
    faction_id: 166,
    place: place_support.at(world_id: 3460, world_zone_id: 137, x:, y:, z:),
    alive: True,
    loaded: True,
    sanctuary: False,
  )
}

fn player(number: Int) -> Duellist {
  at(number, x: 0.0, y: 0.0, z: 0.0)
}

fn ask(challenger: Duellist, target: Option(Duellist)) -> Input {
  Asked(challenger:, target:, in_combat: False, target_in_combat: False)
}

/// The duels after the inputs, each taken at the time beside it.
fn after(duels: Duels, inputs: List(#(Int, Input))) -> Duels {
  list.fold(inputs, duels, fn(duels, input) {
    duel.step(duels:, input: input.1, now_ms: input.0).0
  })
}

/// The duels with player 1's challenge of player 2 made at 1000.
fn challenged() -> Duels {
  after(duel.new(), [#(1000, ask(player(1), Some(player(2))))])
}

fn refused(
  challenger: Duellist,
  reason: duel_failure.DuelFailure,
) -> List(Effect) {
  [Tell(to: challenger.address, news: map_message.DuelFailed(reason:))]
}

fn challenge(challenger: Duellist, opponent: Duellist) -> Effect {
  Announce(
    first: challenger.address,
    second: opponent.address,
    news: map_message.DuelChallenged(
      challenger_unit_id: challenger.unit_id,
      opponent_unit_id: opponent.unit_id,
    ),
  )
}

/// Both players told that player 1's challenge of player 2 is over.
fn over(reason: duel_end_reason.DuelEndReason) -> List(Effect) {
  let news =
    map_message.DuelEnded(winner_unit_id: 10, loser_unit_id: 20, reason:)
  [Tell(to: player(1).address, news:), Tell(to: player(2).address, news:)]
}

pub fn a_challenge_is_refused_with_the_clients_reason_test() -> Nil {
  use <- owned_test.run(5000)
  let me = player(1)
  let them = player(2)
  let dead = Duellist(..me, alive: False)
  let sheltered = Duellist(..me, sanctuary: True)
  let exile = Duellist(..them, faction_id: 167)
  let loading = Duellist(..them, loaded: False)
  let far = at(2, x: 41.0, y: 0.0, z: 0.0)
  let plain = ask(me, Some(them))
  let asked_by_three = [#(0, ask(player(3), Some(me)))]
  let three_asked = [#(0, ask(me, Some(player(3))))]
  let target_asked = [#(0, ask(player(3), Some(them)))]
  let target_asking = [#(0, ask(them, Some(player(3))))]
  list.each(
    [
      #([], ask(dead, Some(them)), Dead, "the asker is dead"),
      #([], ask(me, None), InvalidTarget, "no target, or one that is no player"),
      #([], ask(me, Some(me)), InvalidTarget, "itself"),
      #([], ask(me, Some(loading)), InvalidTarget, "the target still loads"),
      #(asked_by_three, plain, RequestPending, "the asker is asked already"),
      #(three_asked, plain, RequestPending, "the asker asks already"),
      #(target_asked, plain, TargetRequestPending, "the target is asked"),
      #(target_asking, plain, TargetRequestPending, "the target asks"),
      #(
        [],
        ask(me, Some(Duellist(..them, alive: False))),
        TargetDead,
        "the target is dead",
      ),
      #([], ask(sheltered, Some(them)), NotAllowedHere, "a Sanctuary"),
      #(
        [],
        ask(me, Some(Duellist(..them, sanctuary: True))),
        NotAllowedWhereTargetIs,
        "the target in a Sanctuary",
      ),
      #([], ask(me, Some(exile)), OtherFaction, "the other faction"),
      #(
        [],
        Asked(me, Some(them), in_combat: True, target_in_combat: False),
        InCombat,
        "the asker fights",
      ),
      #(
        [],
        Asked(me, Some(them), in_combat: False, target_in_combat: True),
        TargetInCombat,
        "the target fights",
      ),
      #([], ask(me, Some(far)), TooFar, "41 m away"),
      #([], ask(dead, None), Dead, "dead before the target"),
      #(
        [],
        ask(sheltered, Some(loading)),
        InvalidTarget,
        "the target before the zone",
      ),
      #(
        three_asked,
        ask(me, Some(Duellist(..them, alive: False))),
        RequestPending,
        "the asker's request before the target's death",
      ),
      #(
        [],
        ask(me, Some(Duellist(..far, faction_id: 167))),
        OtherFaction,
        "the faction before the range",
      ),
    ],
    fn(row) {
      let #(before, input, reason, why) = row
      let duels = after(duel.new(), before)
      let #(next, effects) = duel.step(duels:, input:, now_ms: 100)
      assert effects == refused(input_challenger(input), reason) as why
      assert next == duels as why
    },
  )
  let #(next, effects) = duel.step(duels: duel.new(), input: plain, now_ms: 100)
  assert effects == [challenge(me, them)] as "nothing refuses it"
  assert duel.next_deadline(next) == Some(30_100)
}

/// The asker of an ask.
fn input_challenger(input: Input) -> Duellist {
  let assert Asked(challenger:, ..) = input
  challenger
}

pub fn the_range_leaves_height_out_test() -> Nil {
  use <- owned_test.run(5000)
  let me = player(1)
  list.each(
    [
      #(at(2, x: 40.0, y: 0.0, z: 0.0), True, "40 m"),
      #(at(2, x: 24.0, y: 0.0, z: 32.0), True, "40 m across both axes"),
      #(at(2, x: 41.0, y: 0.0, z: 0.0), False, "41 m"),
      #(at(2, x: 0.0, y: 0.0, z: 41.0), False, "41 m along z"),
      #(at(2, x: 40.0, y: 30.0, z: 0.0), True, "30 m above, 50 m in space"),
    ],
    fn(row) {
      let #(them, taken, why) = row
      let #(_, effects) =
        duel.step(duels: duel.new(), input: ask(me, Some(them)), now_ms: 0)
      let expected = case taken {
        True -> [challenge(me, them)]
        False -> refused(me, TooFar)
      }
      assert effects == expected as why
    },
  )
}

pub fn only_the_player_asked_can_decline_test() -> Nil {
  use <- owned_test.run(5000)
  let duels = challenged()
  list.each(
    [
      #(1, 10, "the challenger"),
      #(3, 10, "a third player"),
      #(2, 30, "the player asked, of another challenger"),
    ],
    fn(row) {
      let #(number, named, why) = row
      let from = player(number).address
      let #(next, effects) =
        duel.step(
          duels:,
          input: DeclineAsked(from:, challenger_unit_id: named),
          now_ms: 2000,
        )
      assert effects == [NoChallenge(from:)] as why
      assert next == duels as why
    },
  )
  let #(next, effects) =
    duel.step(
      duels:,
      input: DeclineAsked(from: player(2).address, challenger_unit_id: 10),
      now_ms: 2000,
    )
  assert effects == over(Declined)
  assert duel.next_deadline(next) == None
}

pub fn the_earliest_request_ends_first_test() -> Nil {
  use <- owned_test.run(5000)
  let duels = after(challenged(), [#(5000, ask(player(3), Some(player(4))))])
  assert duel.next_deadline(duels) == Some(31_000)
  let #(next, effects) = duel.step(duels:, input: Due, now_ms: 31_000)
  assert effects == over(Cancelled) as "the later request still waits"
  assert duel.next_deadline(next) == Some(35_000)
}

pub fn an_answer_for_an_earlier_request_changes_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let duels =
    after(challenged(), [
      #(31_000, Due),
      #(32_000, ask(player(3), Some(player(2)))),
    ])
  let from = player(2).address
  let #(next, effects) =
    duel.step(
      duels:,
      input: DeclineAsked(from:, challenger_unit_id: 10),
      now_ms: 32_500,
    )
  assert effects == [NoChallenge(from:)]
  assert next == duels
  assert duel.next_deadline(next) == Some(62_000)
}

pub fn a_request_ends_after_thirty_seconds_test() -> Nil {
  use <- owned_test.run(5000)
  let duels = challenged()
  assert duel.next_deadline(duels) == Some(31_000)
  let #(early, effects) = duel.step(duels:, input: Due, now_ms: 30_999)
  assert effects == []
  assert early == duels
  let #(ended, effects) = duel.step(duels:, input: Due, now_ms: 31_000)
  assert effects == over(Cancelled)
  assert duel.next_deadline(ended) == None
  let from = player(2).address
  let #(_, effects) =
    duel.step(
      duels: ended,
      input: DeclineAsked(from:, challenger_unit_id: 10),
      now_ms: 31_000,
    )
  assert effects == [NoChallenge(from:)]

  // The no first: the end of the 30 s finds nothing.
  let declined =
    after(duels, [#(30_999, DeclineAsked(from:, challenger_unit_id: 10))])
  let #(_, effects) = duel.step(duels: declined, input: Due, now_ms: 31_000)
  assert effects == []
}

pub fn a_request_ends_once_with_its_reason_test() -> Nil {
  use <- owned_test.run(5000)
  let one = player(1).address
  let two = player(2).address
  let sheltered = fn(number) { Duellist(..player(number), sanctuary: True) }
  list.each(
    [
      #(DeclineAsked(from: two, challenger_unit_id: 10), Declined),
      #(Died(player: one), Cancelled),
      #(Died(player: two), Cancelled),
      #(Left(player: one), Cancelled),
      #(Left(player: two), Cancelled),
      #(Moved(player: sheltered(2)), Declined),
      #(Moved(player: sheltered(1)), Cancelled),
    ],
    fn(row) {
      let #(input, reason) = row
      let #(ended, effects) =
        duel.step(duels: challenged(), input:, now_ms: 2000)
      assert effects == over(reason)
      assert duel.next_deadline(ended) == None
      let #(_, again) = duel.step(duels: ended, input:, now_ms: 2001)
      assert list.filter(again, fn(effect) {
          case effect {
            NoChallenge(..) | NoDuel(..) -> False
            Tell(..) | Announce(..) -> True
          }
        })
        == []
    },
  )
  let #(next, effects) =
    duel.step(
      duels: challenged(),
      input: Moved(player: player(2)),
      now_ms: 2000,
    )
  assert effects == [] as "a move outside a Sanctuary ends nothing"
  assert next == challenged()
}

pub fn two_requests_at_once_make_one_test() -> Nil {
  use <- owned_test.run(5000)
  let #(next, effects) =
    duel.step(
      duels: challenged(),
      input: ask(player(2), Some(player(1))),
      now_ms: 1000,
    )
  assert effects == refused(player(2), RequestPending)
  assert next == challenged() as "the first taken stands"
}

/// The yes of the player `number` to the unit `named`.
fn yes(number: Int, named named: Int) -> Input {
  Accepted(
    from: player(number).address,
    challenger_unit_id: named,
    countdown_ms: 5000,
  )
}

/// Player 1's challenge of player 2, accepted at 2000: it counts down until 7000.
fn counting() -> Duels {
  after(challenged(), [#(2000, yes(2, 10))])
}

/// The same duel started at 7000.
fn started() -> Duels {
  after(counting(), [#(7000, Due)])
}

/// Both players told the same news, as the challenge's two are.
fn both(news: map_message.DuelNews) -> List(Effect) {
  [Tell(to: player(1).address, news:), Tell(to: player(2).address, news:)]
}

pub fn an_accept_counts_down_five_seconds_and_starts_test() -> Nil {
  use <- owned_test.run(60_000)
  assert duel.countdown_ms(tables: fixture_tables.shared()) == 5000
    as "GameFormula 896"
  let duels = challenged()
  list.each(
    [
      #(1, 10, "the challenger"),
      #(3, 10, "a third player"),
      #(2, 30, "the player asked, of another challenger"),
    ],
    fn(row) {
      let #(number, named, why) = row
      let #(next, effects) =
        duel.step(duels:, input: yes(number, named), now_ms: 2000)
      assert effects == [NoChallenge(from: player(number).address)] as why
      assert next == duels as why
    },
  )

  let #(counted, effects) = duel.step(duels:, input: yes(2, 10), now_ms: 2000)
  assert effects
    == both(map_message.DuelCountsDown(
      challenger_unit_id: 10,
      opponent_unit_id: 20,
    ))
  assert duel.next_deadline(counted) == Some(7000)

  let #(early, effects) = duel.step(duels: counted, input: Due, now_ms: 6999)
  assert effects == []
  assert early == counted
  let #(running, effects) = duel.step(duels: counted, input: Due, now_ms: 7000)
  assert effects
    == both(map_message.DuelStarted(
      challenger_unit_id: 10,
      opponent_unit_id: 20,
    ))
  assert duel.next_deadline(running) == None as "a started duel has no time"

  // The countdown and the duel count as a duel for the refusals 5 and 6, and take no
  // second answer.
  let from = player(2).address
  list.each([counted, running], fn(duels) {
    let #(_, effects) =
      duel.step(duels:, input: ask(player(1), Some(player(3))), now_ms: 8000)
    assert effects == refused(player(1), AlreadyDueling)
    let #(_, effects) =
      duel.step(duels:, input: ask(player(3), Some(player(1))), now_ms: 8000)
    assert effects == refused(player(3), TargetAlreadyDueling)
    list.each(
      [yes(2, 10), DeclineAsked(from:, challenger_unit_id: 10)],
      fn(input) {
        let #(next, effects) = duel.step(duels:, input:, now_ms: 8000)
        assert effects == [NoChallenge(from:)]
        assert next == duels
      },
    )
  })

  // The yes and the end of the 30 s: whichever is taken first.
  let #(expired, _) = duel.step(duels:, input: Due, now_ms: 31_000)
  let #(_, effects) =
    duel.step(duels: expired, input: yes(2, 10), now_ms: 31_000)
  assert effects == [NoChallenge(from:)]
  let late = after(duels, [#(30_999, yes(2, 10))])
  let #(_, effects) = duel.step(duels: late, input: Due, now_ms: 31_000)
  assert effects == [] as "an accepted challenge does not run out"
}

/// The one effect of a started duel's end: told to both and to whoever sees both.
fn lost(loser: Int, reason: DuelEndReason) -> List(Effect) {
  [
    Announce(
      first: player(1).address,
      second: player(2).address,
      news: map_message.DuelEnded(
        winner_unit_id: { 3 - loser } * 10,
        loser_unit_id: loser * 10,
        reason:,
      ),
    ),
  ]
}

/// That `input` ends the duel `duels` with `expected`, and a second cause changes nothing.
fn ends_once(
  duels: Duels,
  input: Input,
  expected: List(Effect),
  why: String,
) -> Nil {
  let #(over, effects) = duel.step(duels:, input:, now_ms: 9000)
  assert effects == expected as why
  assert duel.next_deadline(over) == None as why
  list.each(
    [input, Forfeited(from: player(1).address), Left(player: player(2).address)],
    fn(second) {
      let #(next, effects) = duel.step(duels: over, input: second, now_ms: 9001)
      assert next == over as why
      assert list.filter(effects, fn(effect) {
          case effect {
            NoChallenge(..) | NoDuel(..) -> False
            Tell(..) | Announce(..) -> True
          }
        })
        == []
        as why
    },
  )
}

pub fn a_duel_ends_once_with_its_reason_test() -> Nil {
  use <- owned_test.run(5000)
  let one = player(1).address
  let two = player(2).address
  let sheltered = fn(number) { Duellist(..player(number), sanctuary: True) }
  let causes = fn(number) {
    let address = player(number).address
    [
      Died(player: address),
      Left(player: address),
      Moved(player: sheltered(number)),
    ]
  }

  // In the countdown each is a cancel, told to the two alone.
  list.each(list.append(causes(1), causes(2)), fn(input) {
    ends_once(counting(), input, over(Cancelled), "in the countdown")
  })

  // After the start a give-up is 2 and each other cause 3, its player the loser.
  ends_once(started(), Forfeited(from: one), lost(1, Forfeit), "1 gives up")
  ends_once(started(), Forfeited(from: two), lost(2, Forfeit), "2 gives up")
  list.each([1, 2], fn(number) {
    list.each(causes(number), fn(input) {
      ends_once(started(), input, lost(number, ForfeitByLeaving), "after start")
    })
  })

  // A give-up before the start changes nothing: the client never sends it.
  list.each([challenged(), counting(), duel.new()], fn(duels) {
    let #(next, effects) =
      duel.step(duels:, input: Forfeited(from: one), now_ms: 3000)
    assert effects == [NoDuel(from: one)]
    assert next == duels
  })
  let #(next, effects) =
    duel.step(duels: started(), input: Moved(player: player(2)), now_ms: 9000)
  assert effects == [] as "a move outside a Sanctuary ends nothing"
  assert next == started()
}
