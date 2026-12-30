//// The guilds service's rule (`genesis_prime/platform/guilds/guilds_rule`): presence, settle,
//// the roster and what each failure of the store leads to. The times are the guesses the rule
//// states (5 s for the ask, the retry and a request's age; parts of 100 members). The result
//// codes are the client's `GuildResult` (`guild_result`), and a days value of 0.0 is a member
//// in the world, a negative one a member that left (`0x140580d70`).

import genesis_prime/data/message/guild_result
import genesis_prime/platform/guilds/guild_change
import genesis_prime/platform/guilds/guilds_rule.{
  type Delivery, Absent, Change, ChangeRequest, CharacterGone, Counted, Done,
  Earned, GuildAdded, GuildGone, InfluenceChanged, InfoChanged, Member,
  MemberChanged, MemberGone, MessageChanged, Notice, RanksChanged, Roster,
  RosterPart, RosterRequest, Standing, Unsettled,
}
import genesis_prime/platform/step/step.{type EndKind, OwnEvent}
import genesis_prime/platform/store/store.{GuildId}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import support/guilds_rule_support as support
import tools/owned_test

const guild = 7

/// The end of a roster request of the guild of these tests.
fn roster_done(result: Option(guild_result.GuildResult)) -> Delivery {
  Done(
    ends: RosterRequest,
    guild: GuildId(guild),
    name: "",
    result:,
    rank_index: 0,
  )
}

/// The character `number` of the guild of these tests, of two members.
fn of_the_guild(number: Int, rank rank: Int) -> store.CharacterStanding {
  support.in_guild(
    number,
    standing: support.standing(number, guild:, rank:, members: 2),
  )
}

/// Members 1 and 2 of the guild, both in the world, and the watch on each.
fn two_online() -> #(guilds_rule.State, step.WatchId, step.WatchId) {
  let #(state, _, first) =
    support.present(
      state: support.new(),
      ms: 0,
      number: 1,
      standing: of_the_guild(1, rank: 0),
    )
  let #(state, _, second) =
    support.present(
      state:,
      ms: 1,
      number: 2,
      standing: of_the_guild(2, rank: 9),
    )
  #(state, first, second)
}

/// What a step tells of another member's presence: whether its record says it is in the
/// world, the online count and the notice.
fn presence(
  deliveries: List(Delivery),
) -> #(store.CharacterId, Float, Int, guild_result.GuildResult, String) {
  let assert [
    MemberChanged(member:, online_count:, ..),
    Notice(result:, name:, ..),
  ] = deliveries
    as "the member's record, then the notice"
  #(
    member.row.character_id,
    member.last_online_days,
    online_count,
    result,
    name,
  )
}

pub fn guild_rule_enter_marks_the_member_online_test() -> Nil {
  use <- owned_test.run(5000)
  let first = support.enter(state: support.new(), ms: 0, number: 1)
  let assert [#(watch, target)] = support.watches(first)
    as "the connection is watched"
  assert target == step.Connection(support.connection(1))
  assert support.settling(first) == [1] && support.sent(first) == []
    as "the character is settled before it is told anything"
  let done =
    support.answered(
      state: first.state,
      ms: 1,
      ask: support.ask_id(first),
      outcome: support.settled([of_the_guild(1, rank: 0)]),
    )
  let assert [
    #(1, 1, Standing(guilds: [Counted(guild: standing, online_count: 1)], ..)),
  ] = support.sent(done)
    as "the standing, with the one member online"
  assert standing.guild_id == GuildId(guild)

  let again = support.enter(state: done.state, ms: 2, number: 1)
  assert support.watches(again) == [] && support.unwatched(again) == []
    as "a second entry on the same connection keeps the one watch"

  let #(state, _, _) =
    support.present(
      state: done.state,
      ms: 3,
      number: 2,
      standing: of_the_guild(2, rank: 9),
    )
  let moved =
    support.at(
      state:,
      ms: 4,
      event: support.from(
        on: 9,
        number: 1,
        command: guilds_rule.Enter(
          level: 12,
          path: 1,
          arrived: False,
          enter_number: 2,
        ),
      ),
    )
  assert support.unwatched(moved) == [watch]
    as "a new connection takes the place of the old one"
  let assert [#(_, target)] = support.watches(moved) as "and is watched"
  assert target == step.Connection(support.connection(9))

  // The other member hears of an entry: the record in the world, then the notice.
  let #(state, _, _) =
    support.present(
      state: support.new(),
      ms: 0,
      number: 1,
      standing: of_the_guild(1, rank: 0),
    )
  let #(_, joined, _) =
    support.present(
      state:,
      ms: 1,
      number: 2,
      standing: of_the_guild(2, rank: 9),
    )
  assert presence(support.sent_to(joined, number: 1))
    == #(support.character(2), 0.0, 2, guild_result.MemberOnline, "Member2")
}

pub fn guild_rule_old_connection_exit_keeps_the_newer_one_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _, old) =
    support.present(
      state: support.new(),
      ms: 0,
      number: 1,
      standing: of_the_guild(1, rank: 0),
    )
  let moved = support.enter_on(state:, ms: 1, on: 9, number: 1)
  let done =
    support.answered(
      state: moved.state,
      ms: 2,
      ask: support.ask_id(moved),
      outcome: support.settled([of_the_guild(1, rank: 0)]),
    )
  let gone =
    support.ended(state: done.state, ms: 3, watch: old, end: step.Crashed)
  assert gone.effects == [] && gone.ask == None
    as "the old watch's end changes nothing"
  list.each([Absent, Roster(guild: GuildId(guild), sent_ms: 3)], fn(command) {
    let late =
      support.at(
        state: gone.state,
        ms: 3,
        event: support.from(on: 1, number: 1, command:),
      )
    assert support.sent(late) == [] && late.ask == None
      as "what the old connection says is dropped"
  })

  // Connection numbers only rise, so a lower one's entry is one taken late.
  let stale = support.enter_on(state: gone.state, ms: 4, on: 1, number: 1)
  assert support.watches(stale) == []
    && support.unwatched(stale) == []
    && support.sent(stale) == []
    && stale.ask == None
    as "a late entry of the old connection does not take the place"

  // With a settle that failed in between, the owed standing goes to the newer connection.
  let entered = support.enter(state: support.new(), ms: 0, number: 1)
  let failed =
    support.answered(
      state: entered.state,
      ms: 1,
      ask: support.ask_id(entered),
      outcome: step.NotRunning,
    )
  let assert [#(timer, _)] = support.timers(failed)
  let newer = support.enter_on(state: failed.state, ms: 2, on: 9, number: 1)
  let older = support.enter_on(state: newer.state, ms: 3, on: 1, number: 1)
  let retried = support.fired(state: older.state, ms: 5001, timer:)
  let healed =
    support.answered(
      state: retried.state,
      ms: 5002,
      ask: support.ask_id(retried),
      outcome: support.settled([of_the_guild(1, rank: 0)]),
    )
  let assert [#(9, 1, Standing(..))] = support.sent(healed)
    as "to the newer connection"
  Nil
}

/// The service after each character 1 to `count` entered on its own connection with no timer
/// fired yet, and the steps.
fn entered_unsettled(
  count count: Int,
) -> #(guilds_rule.State, List(support.Stepped)) {
  let #(state, steps) =
    int.range(
      from: 1,
      to: count + 1,
      with: #(support.new(), []),
      run: fn(so_far, number) {
        let told =
          support.at(
            state: so_far.0,
            ms: 0,
            event: support.from(
              on: number,
              number:,
              command: guilds_rule.Enter(
                level: 12,
                path: 1,
                arrived: True,
                enter_number: 1,
              ),
            ),
          )
        #(told.state, [told, ..so_far.1])
      },
    )
  #(state, list.reverse(steps))
}

pub fn guild_rule_entries_in_the_mailbox_are_settled_by_one_ask_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, steps) = entered_unsettled(count: 500)
  assert list.all(steps, fn(told) { told.ask == None })
    as "an entry asks nothing itself"
  let assert [#(timer, 0)] = list.flat_map(steps, support.timers)
    as "the first entry starts the one timer"
  let asked = support.fired(state:, ms: 1, timer:)
  assert list.length(support.settling(asked)) == 500 as "one ask for all"

  // One that camped and one whose connection ended are owed nothing.
  let #(state, steps) = entered_unsettled(count: 3)
  let assert [_, second, _] = steps
  let assert [#(watch, _)] = support.watches(second)
  let assert [#(timer, 0)] = list.flat_map(steps, support.timers)
  let camped =
    support.at(
      state:,
      ms: 1,
      event: support.from(on: 1, number: 1, command: Absent),
    )
  let ended =
    support.ended(state: camped.state, ms: 2, watch:, end: step.Crashed)
  let asked = support.fired(state: ended.state, ms: 3, timer:)
  assert support.settling(asked) == [3]
}

pub fn guild_rule_connection_end_sends_member_offline_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _, second) = two_online()
  let gone = support.ended(state:, ms: 10, watch: second, end: step.Crashed)
  let #(who, days, online, result, name) =
    presence(support.sent_to(gone, number: 1))
  assert who == support.character(2)
    && days <. 0.0
    && online == 1
    && result == guild_result.MemberOffline
    && name == "Member2"
  assert list.length(support.sent(gone)) == 2 as "nothing to the one that left"

  let stopped: EndKind = step.Stopped
  let quiet = support.ended(state:, ms: 10, watch: second, end: stopped)
  assert support.sent(quiet) == [] as "a stopping server sends nothing"

  let camped =
    support.at(
      state:,
      ms: 10,
      event: support.from(on: 2, number: 2, command: Absent),
    )
  assert support.unwatched(camped) == [second]
  let #(_, days, _, result, _) = presence(support.sent_to(camped, number: 1))
  assert days <. 0.0 && result == guild_result.MemberOffline
    as "a camp tells the others the same"
}

pub fn guild_rule_settle_sends_each_owed_character_its_standing_test() -> Nil {
  use <- owned_test.run(5000)
  // A character in no guild.
  let entered = support.enter(state: support.new(), ms: 0, number: 1)
  let done =
    support.answered(
      state: entered.state,
      ms: 1,
      ask: support.ask_id(entered),
      // A standing for a character that has not entered is sent to nobody.
      outcome: support.settled([support.in_none(1), of_the_guild(5, rank: 9)]),
    )
  assert support.sent(done) == [#(1, 1, Standing(guilds: [], enter_number: 1))]

  // One that waited to join and is a member now.
  let again = support.enter(state: done.state, ms: 2, number: 1)
  assert support.settling(again) == [1] as "each entry is settled"
  let joined =
    support.answered(
      state: again.state,
      ms: 3,
      ask: support.ask_id(again),
      outcome: support.settled([of_the_guild(1, rank: 9)]),
    )
  let assert [Standing(guilds: [Counted(guild: first, ..)], ..)] =
    support.sent_to(joined, number: 1)
  assert first.member.rank_index == 9

  // Its rank changed.
  let third = support.enter(state: joined.state, ms: 4, number: 1)
  let ranked =
    support.answered(
      state: third.state,
      ms: 5,
      ask: support.ask_id(third),
      outcome: support.settled([of_the_guild(1, rank: 1)]),
    )
  let assert [
    Standing(guilds: [Counted(guild: second, ..)], ..),
    MemberChanged(..),
  ] = support.sent_to(ranked, number: 1)
    as "a member known before also takes its own record"
  assert second.member.rank_index == 1

  // It was removed.
  let fourth = support.enter(state: ranked.state, ms: 6, number: 1)
  let removed =
    support.answered(
      state: fourth.state,
      ms: 7,
      ask: support.ask_id(fourth),
      outcome: support.settled([support.in_none(1)]),
    )
  assert support.sent_to(removed, number: 1)
    == [Standing(guilds: [], enter_number: 1)]
}

pub fn guild_rule_failed_settle_keeps_them_owed_and_refuses_changes_test() -> Nil {
  use <- owned_test.run(5000)
  let failures = [
    step.Answer(store.Unavailable),
    step.NotRunning,
    step.NoAnswerInTime,
    step.EndedBeforeAnswer,
  ]
  list.each(failures, fn(failure) {
    let entered = support.enter(state: support.new(), ms: 0, number: 1)
    let failed =
      support.answered(
        state: entered.state,
        ms: 1,
        ask: support.ask_id(entered),
        outcome: failure,
      )
    assert support.sent(failed) == [#(1, 1, Unsettled)]
    let assert [#(timer, 5000)] = support.timers(failed)
      as "the retry timer, 5 s"

    let second = support.enter(state: failed.state, ms: 2, number: 2)
    assert second.ask == None as "an entry meanwhile asks nothing"
    assert support.sent(second) == [#(2, 2, Unsettled)]

    let roster =
      support.at(
        state: second.state,
        ms: 3,
        event: support.from(
          on: 1,
          number: 1,
          command: Roster(guild: GuildId(guild), sent_ms: 3),
        ),
      )
    assert roster.ask == None
    assert support.sent(roster)
      == [#(1, 1, roster_done(Some(guild_result.UnableToProcess)))]

    let retried = support.fired(state: roster.state, ms: 5001, timer:)
    assert support.settling(retried) == [1, 2] as "both are still owed"
    let healed =
      support.answered(
        state: retried.state,
        ms: 5002,
        ask: support.ask_id(retried),
        outcome: support.settled([support.in_none(1), support.in_none(2)]),
      )
    assert list.length(support.sent(healed)) == 2
    let next = support.enter(state: healed.state, ms: 5003, number: 3)
    assert support.settling(next) == [3] as "nothing is owed any more"
  })
}

/// Member 1 in the world, having asked for its roster at `ms`, sent at `sent_ms`.
fn asking_roster(ms ms: Int, sent_ms sent_ms: Int) -> support.Stepped {
  let #(state, _, _) =
    support.present(
      state: support.new(),
      ms: 0,
      number: 1,
      standing: of_the_guild(1, rank: 0),
    )
  support.at(
    state:,
    ms:,
    event: support.from(
      on: 1,
      number: 1,
      command: Roster(guild: GuildId(guild), sent_ms:),
    ),
  )
}

pub fn guild_rule_store_not_running_answers_unable_to_process_test() -> Nil {
  use <- owned_test.run(5000)
  let failures = [
    step.Answer(store.Unavailable),
    step.NotRunning,
    step.NoAnswerInTime,
    step.EndedBeforeAnswer,
  ]
  list.each(failures, fn(failure) {
    let asked = asking_roster(ms: 1, sent_ms: 1)
    let failed =
      support.answered(
        state: asked.state,
        ms: 2,
        ask: support.ask_id(asked),
        outcome: failure,
      )
    assert support.sent(failed)
      == [#(1, 1, roster_done(Some(guild_result.UnableToProcess)))]
    assert support.timers(failed) == [] && failed.ask == None
      as "a read writes nothing, so nothing is settled"
  })
}

pub fn guild_rule_change_waiting_too_long_is_refused_without_a_store_ask_test() -> Nil {
  use <- owned_test.run(5000)
  let late = asking_roster(ms: 5001, sent_ms: 0)
  assert late.ask == None
  assert support.sent(late)
    == [#(1, 1, roster_done(Some(guild_result.UnableToProcess)))]
  let in_time = asking_roster(ms: 5000, sent_ms: 0)
  let assert Some(step.Ask(request: store.Guilds(store.ReadGuildRoster(id)), ..)) =
    in_time.ask
    as "a request 5 s old is still taken"
  assert id == GuildId(guild)
}

pub fn guild_rule_roster_goes_in_parts_done_on_the_last_test() -> Nil {
  use <- owned_test.run(5000)
  let asked = asking_roster(ms: 1, sent_ms: 1)
  let members =
    int.range(from: 1, to: 251, with: [], run: fn(rows, number) {
      [support.member(number, rank: 9), ..rows]
    })
    |> list.reverse
  let read =
    support.answered(
      state: asked.state,
      ms: 2,
      ask: support.ask_id(asked),
      outcome: step.Answer(store.ForGuilds(store.GuildRosterRead(members))),
    )
  let assert [
    RosterPart(members: first, done: False, ..),
    RosterPart(members: second, done: False, ..),
    RosterPart(members: third, done: True, ..),
    Done(ends: RosterRequest, result: None, ..),
  ] = support.sent_to(read, number: 1)
    as "three parts, done on the last, then the request is over"
  assert #(list.length(first), list.length(second), list.length(third))
    == #(100, 100, 50)
  let assert [own, other, ..] = first
  assert own.last_online_days == 0.0 as "the asker is in the world"
  assert other.last_online_days <. 0.0 as "the others are not"

  list.each(
    [
      #(1, 8, guild_result.NotInThatGuild),
      #(2, guild, guild_result.NotInThatGuild),
    ],
    fn(row) {
      let #(number, id, refusal) = row
      let #(state, _, _) =
        support.present(
          state: support.new(),
          ms: 0,
          number:,
          standing: case number {
            1 -> of_the_guild(1, rank: 0)
            _ -> support.in_none(number)
          },
        )
      let refused =
        support.at(
          state:,
          ms: 1,
          event: support.from(
            on: number,
            number:,
            command: Roster(guild: GuildId(id), sent_ms: 1),
          ),
        )
      assert refused.ask == None
      assert support.sent(refused)
        == [
          #(
            number,
            number,
            Done(
              ends: RosterRequest,
              guild: GuildId(id),
              name: "",
              result: Some(refusal),
              rank_index: 0,
            ),
          ),
        ]
    },
  )
}

pub fn guild_rule_deleted_member_is_removed_for_the_others_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _, _) = two_online()
  let gone_from = fn(id) {
    support.at(
      state:,
      ms: 10,
      event: OwnEvent(
        step.Told(CharacterGone(
          guild: GuildId(id),
          character: support.character(3),
        )),
      ),
    )
  }
  let told = gone_from(guild)
  let assert Some(step.Ask(
    request: store.Guilds(store.CountGuildMembers(counted_guild)),
    ..,
  )) = told.ask
    as "the store is asked for the count it has now"
  assert counted_guild == GuildId(guild) && support.sent(told) == []
  let answered_with = fn(outcome) {
    support.answered(
      state: told.state,
      ms: 11,
      ask: support.ask_id(told),
      outcome:,
    )
  }
  let gone =
    answered_with(step.Answer(store.ForGuilds(store.GuildMembersCounted(2))))
  let removed =
    MemberGone(
      guild: GuildId(guild),
      member: support.character(3),
      member_count: 2,
      online_count: 2,
    )
  assert support.sent_to(gone, number: 1) == [removed]
    && support.sent_to(gone, number: 2) == [removed]
  assert gone.ask == None
  assert support.sent(answered_with(step.NoAnswerInTime)) == []
    as "with no certain count nobody is told"
  assert gone_from(8).ask == None
    as "a guild with no member in the world asks nothing"
}

type Told =
  step.Event(step.ServiceEvent(guilds_rule.Message, store.Answer))

/// What the character `number` tells on its own connection.
fn entry(
  number number: Int,
  level level: Int,
  arrived arrived: Bool,
  enter_number enter_number: Int,
) -> Told {
  support.from(
    on: number,
    number:,
    command: guilds_rule.Enter(level:, path: 1, arrived:, enter_number:),
  )
}

/// The settle of the entries `entries`, told in order before the timer fires, answered with
/// `standings`.
fn settled_after(
  state state: guilds_rule.State,
  entries entries: List(Told),
  standings standings: List(store.CharacterStanding),
) -> support.Stepped {
  let #(state, steps) =
    list.fold(entries, #(state, []), fn(so_far, event) {
      let told = support.at(state: so_far.0, ms: 10, event:)
      #(told.state, [told, ..so_far.1])
    })
  let assert [#(timer, 0)] = list.flat_map(steps, support.timers)
    as "one timer settles the entries"
  let asked = support.fired(state:, ms: 11, timer:)
  support.answered(
    state: asked.state,
    ms: 12,
    ask: support.ask_id(asked),
    outcome: support.settled(standings),
  )
}

pub fn guild_rule_a_restart_tells_no_member_that_another_came_online_test() -> Nil {
  use <- owned_test.run(5000)
  // The service holds nobody: each connection watches again and enters, and none arrives.
  let member = fn(number) {
    support.in_guild(
      number,
      standing: support.standing(number, guild:, rank: 9, members: 3),
    )
  }
  let done =
    settled_after(
      state: support.new(),
      entries: list.map([1, 2, 3], entry(_, 12, False, 2)),
      standings: list.map([1, 2, 3], member),
    )
  let assert [
    #(1, 1, Standing(guilds: [Counted(online_count: 3, ..)], ..)),
    #(2, 2, Standing(guilds: [Counted(online_count: 3, ..)], ..)),
    #(3, 3, Standing(guilds: [Counted(online_count: 3, ..)], ..)),
  ] = support.sent(done)
    as "each its standing and nothing else"
  Nil
}

pub fn guild_rule_arrivals_are_told_once_to_each_member_known_before_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _, _) = two_online()
  let done =
    settled_after(
      state:,
      entries: list.map([3, 4], entry(_, 12, True, 1)),
      standings: [of_the_guild(3, rank: 9), of_the_guild(4, rank: 9)],
    )
  list.each([1, 2], fn(number) {
    let assert [
      MemberChanged(..),
      Notice(result: guild_result.MemberOnline, name: "Member3", ..),
      MemberChanged(..),
      Notice(result: guild_result.MemberOnline, name: "Member4", ..),
    ] = support.sent_to(done, number:)
      as "the record and the notice of each, once"
  })
  list.each([3, 4], fn(number) {
    let assert [Standing(guilds: [Counted(online_count: 4, ..)], ..)] =
      support.sent_to(done, number:)
      as "one first answered by the settle takes its standing alone"
  })
}

/// Whether member 1 hears that member 3 came online.
fn hears_online(done: support.Stepped) -> Bool {
  list.any(support.sent_to(done, number: 1), fn(delivery) {
    case delivery {
      Notice(result: guild_result.MemberOnline, ..) -> True
      _ -> False
    }
  })
}

pub fn guild_rule_an_arrival_is_kept_until_a_settle_answers_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _, _) = two_online()
  let third = [of_the_guild(3, rank: 9)]
  let on = fn(connection, arrived, enter_number) {
    support.from(
      on: connection,
      number: 3,
      command: guilds_rule.Enter(level: 12, path: 1, arrived:, enter_number:),
    )
  }
  list.each(
    [
      #([on(3, True, 1), on(3, False, 2)], True, "a level up while it waits"),
      #([on(3, True, 1), on(9, False, 2)], True, "a newer connection"),
      #([on(3, False, 1), on(3, False, 2)], False, "no entry of the two"),
    ],
    fn(row) {
      let #(entries, heard, why) = row
      let done = settled_after(state:, entries:, standings: third)
      assert hears_online(done) == heard as why
      let assert [Standing(enter_number: 2, ..)] =
        support.sent_to(done, number: 3)
        as "the standing answers the last Enter"
    },
  )

  // A settle that failed keeps the arrival for the retry.
  let entered = support.at(state:, ms: 10, event: on(3, True, 1))
  let assert [#(timer, 0)] = support.timers(entered)
  let asked = support.fired(state: entered.state, ms: 11, timer:)
  let failed =
    support.answered(
      state: asked.state,
      ms: 12,
      ask: support.ask_id(asked),
      outcome: step.NotRunning,
    )
  let assert [#(timer, _)] = support.timers(failed)
  let retried = support.fired(state: failed.state, ms: 5012, timer:)
  let healed =
    support.answered(
      state: retried.state,
      ms: 5013,
      ask: support.ask_id(retried),
      outcome: support.settled(third),
    )
  assert hears_online(healed) as "the retry's answer tells of the arrival"

  // An arrival answered with no guild is spent: a later join is no arrival.
  let none =
    settled_after(state:, entries: [on(3, True, 1)], standings: [
      support.in_none(3),
    ])
  let joined =
    settled_after(
      state: none.state,
      entries: [on(3, False, 2)],
      standings: third,
    )
  assert !hears_online(joined) as "it was in the world already"
}

pub fn guild_rule_a_known_member_takes_its_own_record_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _, _) = two_online()
  let done =
    settled_after(state:, entries: [entry(1, 13, False, 2)], standings: [
      of_the_guild(1, rank: 0),
    ])
  let assert [Standing(..), MemberChanged(member: own, ..)] =
    support.sent_to(done, number: 1)
    as "its own roster row takes the new level"
  assert own.row.character_id == support.character(1) && own.row.level == 13
  let assert [MemberChanged(member: seen, ..)] =
    support.sent_to(done, number: 2)
  assert seen.row.level == 13
}

/// Members 1 and 2 of the guild and character 3 in none, all in the world.
fn two_and_one() -> guilds_rule.State {
  let #(state, _, _) = two_online()
  let #(state, _, _) =
    support.present(state:, ms: 2, number: 3, standing: support.in_none(3))
  state
}

/// The character `number` asks the change at `ms`, having sent it at `sent_ms`.
fn asks(
  state state: guilds_rule.State,
  number number: Int,
  change change: store.GuildChange,
  sent_ms sent_ms: Int,
  ms ms: Int,
) -> support.Stepped {
  support.at(
    state:,
    ms:,
    event: support.from(
      on: number,
      number:,
      command: Change(
        change:,
        guild_name: "Guild7",
        account_id: store.AccountId(number),
        session_epoch: support.session_epoch(),
        sent_ms:,
      ),
    ),
  )
}

fn store_answers(
  stepped stepped: support.Stepped,
  answer answer: store.GuildsAnswer,
) -> support.Stepped {
  support.answered(
    state: stepped.state,
    ms: 11,
    ask: support.ask_id(stepped),
    outcome: step.Answer(store.ForGuilds(answer)),
  )
}

/// The end of the change the actor had out, one that names no rank.
fn change_done(
  name: String,
  result: Option(guild_result.GuildResult),
) -> Delivery {
  rank_change_done(name, result, rank: 0)
}

/// The end of the change the actor had out about the rank slot `rank`.
fn rank_change_done(
  name: String,
  result: Option(guild_result.GuildResult),
  rank rank_index: Int,
) -> Delivery {
  Done(ends: ChangeRequest, guild: GuildId(guild), name:, result:, rank_index:)
}

fn said(result: guild_result.GuildResult, name: String, rank: Int) -> Delivery {
  Notice(guild: GuildId(guild), result:, name:, rank_index: rank)
}

/// What the service sends one that is in the guild of these tests no more.
const gone_from_guild = GuildGone(guild: GuildId(guild))

/// The four changes of these tests: who asks each and what, the store's answer to it, the
/// characters it may have touched and the name its end shows.
fn changes() -> List(
  #(String, Int, store.GuildChange, store.GuildChangeDone, List(Int), String),
) {
  let joined = support.standing(3, guild:, rank: 9, members: 3)
  let second = support.member(2, rank: 9)
  [
    #(
      "join",
      3,
      store.Join(guild: GuildId(guild), inviter: support.character(1)),
      store.MemberJoined(joined),
      [1, 2, 3],
      "Guild7",
    ),
    #(
      "kick",
      1,
      store.Kick(guild: GuildId(guild), name: "Member2"),
      store.MemberKicked(second, member_count: 1),
      [1, 2],
      "Member2",
    ),
    #(
      "leave",
      2,
      store.Leave(guild: GuildId(guild)),
      store.MemberLeft(second, member_count: 1),
      [1, 2],
      "Guild7",
    ),
    #(
      "disband",
      1,
      store.Disband(guild: GuildId(guild)),
      store.Disbanded(mailed: False),
      [1, 2],
      "Guild7",
    ),
  ]
}

/// What each of the characters 1, 2 and 3 is sent once the store has committed the change.
fn committed(change: String) -> List(List(Delivery)) {
  let third =
    MemberChanged(
      guild: GuildId(guild),
      member: Member(row: support.member(3, rank: 9), last_online_days: 0.0),
      member_count: 3,
      online_count: 3,
    )
  let second_gone =
    MemberGone(
      guild: GuildId(guild),
      member: support.character(2),
      member_count: 1,
      online_count: 1,
    )
  let disbanded = [
    said(guild_result.GuildDisbanded, "Guild7", 0),
    gone_from_guild,
  ]
  case change {
    "join" -> {
      let joined = [third, said(guild_result.InviteAccepted, "Member3", 9)]
      [
        joined,
        joined,
        [
          GuildAdded(
            guild: support.standing(3, guild:, rank: 9, members: 3),
            online_count: 3,
          ),
          change_done("Guild7", Some(guild_result.YouJoined)),
        ],
      ]
    }
    "kick" -> [
      [
        second_gone,
        said(guild_result.KickedMember, "Member2", 9),
        change_done("Member2", None),
      ],
      [said(guild_result.KickedYou, "Guild7", 0), gone_from_guild],
      [],
    ]
    "leave" -> [
      [second_gone, said(guild_result.MemberQuit, "Member2", 9)],
      [gone_from_guild, change_done("Guild7", Some(guild_result.YouQuit))],
      [],
    ]
    "disband" -> [
      list.append(disbanded, [change_done("Guild7", None)]),
      disbanded,
      [],
    ]
    _ -> panic as "a change of these tests"
  }
}

pub fn guild_rule_notices_follow_the_committed_answer_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(changes(), fn(row) {
    let #(name, actor, change, done, _, _) = row
    let asked =
      asks(state: two_and_one(), number: actor, change:, sent_ms: 10, ms: 10)
    assert support.sent(asked) == [] as name
    let assert Some(step.Ask(request:, ..)) = asked.ask as name
    assert request
      == store.Guilds(store.ChangeGuild(
        epoch: 1,
        account_id: store.AccountId(actor),
        character_id: support.character(actor),
        session_epoch: support.session_epoch(),
        change:,
      ))
      as name
    let answered =
      store_answers(stepped: asked, answer: store.GuildChanged(done))
    assert list.map([1, 2, 3], support.sent_to(answered, number: _))
      == committed(name)
      as name
    assert answered.ask == None as name
  })
}

pub fn guild_rule_refusal_goes_only_to_the_actor_test() -> Nil {
  use <- owned_test.run(10_000)
  let kick = store.Kick(guild: GuildId(guild), name: "Member2")
  let refusal = guild_result.CannotKickHigherOrEqualRankedMember
  let asked =
    asks(state: two_and_one(), number: 1, change: kick, sent_ms: 10, ms: 10)
  let refused =
    store_answers(stepped: asked, answer: store.GuildChangeRefused(refusal))
  assert support.sent(refused)
    == [#(1, 1, change_done("Member2", Some(refusal)))]
    as "a refusal of the store"
  assert refused.ask == None

  // The end of a change of a rank names its slot: the client words its refusal to delete a
  // required rank with that rank's name (`GuildAlerts.lua` 281).
  let delete = store.RemoveRank(guild: GuildId(guild), rank_index: 1)
  let required = guild_result.CannotDeleteDefaultRanks
  let undeleted =
    asks(state: two_and_one(), number: 1, change: delete, sent_ms: 10, ms: 10)
    |> store_answers(answer: store.GuildChangeRefused(required))
  assert support.sent(undeleted)
    == [#(1, 1, rank_change_done("Guild7", Some(required), rank: 1))]
    as "a refused delete of the second rank"

  let not_running =
    support.answered(
      state: asked.state,
      ms: 11,
      ask: support.ask_id(asked),
      outcome: step.NotRunning,
    )
  assert support.sent(not_running)
    == [#(1, 1, change_done("Member2", Some(guild_result.UnableToProcess)))]
    as "nothing was sent to the store, so nobody is owed"
  assert not_running.ask == None

  // Refused before the store.
  let leave = store.Leave(guild: GuildId(guild))
  let join = store.Join(guild: GuildId(guild), inviter: support.character(1))
  let entered =
    support.at(
      state: support.new(),
      ms: 0,
      event: support.from(
        on: 3,
        number: 3,
        command: guilds_rule.Enter(
          level: 12,
          path: 1,
          arrived: True,
          enter_number: 1,
        ),
      ),
    )
  let failed = {
    let settling = support.enter(state: two_and_one(), ms: 5, number: 4)
    support.answered(
      state: settling.state,
      ms: 6,
      ask: support.ask_id(settling),
      outcome: step.NoAnswerInTime,
    ).state
  }
  list.each(
    [
      #("late", two_and_one(), 2, leave, 6000, guild_result.UnableToProcess),
      #("no guild", two_and_one(), 3, leave, 10, guild_result.NotInThatGuild),
      #(
        "another guild",
        two_and_one(),
        2,
        store.Leave(guild: GuildId(8)),
        10,
        guild_result.NotInThatGuild,
      ),
      #(
        "before the first settle",
        entered.state,
        3,
        join,
        10,
        guild_result.UnableToProcess,
      ),
      #("a settle failed", failed, 3, join, 10, guild_result.UnableToProcess),
    ],
    fn(row) {
      let #(name, state, number, change, ms, result) = row
      let refused = asks(state:, number:, change:, sent_ms: 0, ms:)
      let guild_of = change.guild
      assert support.sent(refused)
        == [
          #(
            number,
            number,
            Done(
              ends: ChangeRequest,
              guild: guild_of,
              name: "Guild7",
              result: Some(result),
              rank_index: 0,
            ),
          ),
        ]
        as name
      assert refused.ask == None as name
    },
  )

  // The store reads whether a joiner has a guild.
  let member =
    asks(state: two_and_one(), number: 2, change: join, sent_ms: 10, ms: 10)
  assert member.ask != None && support.sent(member) == []
}

/// The ends of requests among what a step sends.
fn ends(stepped: support.Stepped) -> List(#(Int, Delivery)) {
  list.filter_map(support.sent(stepped), fn(sent) {
    case sent {
      #(_, to, Done(..) as done) -> Ok(#(to, done))
      _ -> Error(Nil)
    }
  })
}

pub fn guild_rule_unknown_commit_owes_the_actor_and_online_members_test() -> Nil {
  use <- owned_test.run(10_000)
  let outcomes = [
    #("unavailable", step.Answer(store.Unavailable)),
    #("ended before its answer", step.EndedBeforeAnswer),
    #("no answer in time", step.NoAnswerInTime),
    #("a stale writer", step.Answer(store.ForGuilds(store.StaleWriter))),
  ]
  list.each(changes(), fn(row) {
    let #(change_name, actor, change, _, touched, shown) = row
    list.each(outcomes, fn(row) {
      let #(outcome_name, outcome) = row
      let name = change_name <> ", " <> outcome_name
      let asked =
        asks(state: two_and_one(), number: actor, change:, sent_ms: 10, ms: 10)
      let doubted =
        support.answered(
          state: asked.state,
          ms: 11,
          ask: support.ask_id(asked),
          outcome:,
        )
      list.each([1, 2, 3], fn(number) {
        assert support.sent_to(doubted, number:)
          == case list.contains(touched, number) {
            True -> [Unsettled]
            False -> []
          }
          as name
      })
      assert support.settling(doubted) == touched as name

      let standings =
        list.map(touched, fn(number) {
          case number {
            3 -> support.in_none(3)
            1 -> of_the_guild(1, rank: 0)
            _ -> of_the_guild(2, rank: 9)
          }
        })
      let settled =
        support.answered(
          state: doubted.state,
          ms: 12,
          ask: support.ask_id(doubted),
          outcome: support.settled(standings),
        )
      assert ends(settled) == [#(actor, change_done(shown, None))] as name
      list.each(touched, fn(number) {
        assert list.count(support.sent_to(settled, number:), fn(delivery) {
            case delivery {
              Standing(..) -> True
              _ -> False
            }
          })
          == 1
          as name
      })

      let unsettled =
        support.answered(
          state: doubted.state,
          ms: 12,
          ask: support.ask_id(doubted),
          outcome: step.NoAnswerInTime,
        )
      assert ends(unsettled)
        == [
          #(actor, change_done(shown, Some(guild_result.UnableToProcess))),
        ]
        as name
      let assert [#(timer, 5000)] = support.timers(unsettled) as name
      let retried = support.fired(state: unsettled.state, ms: 5012, timer:)
      let after =
        support.answered(
          state: retried.state,
          ms: 5013,
          ask: support.ask_id(retried),
          outcome: support.settled(standings),
        )
      assert ends(after) == [] as name
    })
  })
}

pub fn guild_rule_failed_settle_after_doubt_leaves_only_the_retry_test() -> Nil {
  use <- owned_test.run(5000)
  // Character 3 levels, so the timer of 0 ms runs behind a change already in the mailbox.
  let levelled =
    support.at(
      state: two_and_one(),
      ms: 10,
      event: support.from(
        on: 3,
        number: 3,
        command: guilds_rule.Enter(
          level: 13,
          path: 1,
          arrived: False,
          enter_number: 2,
        ),
      ),
    )
  let assert [#(due, 0)] = support.timers(levelled)
  let asked =
    asks(
      state: levelled.state,
      number: 2,
      change: store.Leave(guild: GuildId(guild)),
      sent_ms: 10,
      ms: 10,
    )
  let unanswered = fn(stepped: support.Stepped) {
    support.answered(
      state: stepped.state,
      ms: 11,
      ask: support.ask_id(stepped),
      outcome: step.NoAnswerInTime,
    )
  }
  let failed = unanswered(unanswered(asked))
  let assert [#(_, 5000)] = support.timers(failed) as "the retry timer"
  let fired = support.fired(state: failed.state, ms: 12, timer: due)
  assert fired.ask == None && support.sent(fired) == []
    as "only the retry timer asks the store again"
}

pub fn guild_rule_settle_after_doubt_sends_each_member_one_standing_test() -> Nil {
  use <- owned_test.run(30_000)
  let numbers =
    int.range(from: 500, to: 0, with: [], run: fn(all, number) {
      [number, ..all]
    })
  let #(state, timer) =
    list.fold(numbers, #(support.new(), []), fn(done, number) {
      let entered =
        support.at(
          state: done.0,
          ms: 0,
          event: support.from(
            on: number,
            number:,
            command: guilds_rule.Enter(
              level: 12,
              path: 1,
              arrived: True,
              enter_number: 1,
            ),
          ),
        )
      #(entered.state, list.append(done.1, support.timers(entered)))
    })
  let assert [#(timer, 0)] = timer as "one settle answers every entry"
  let standings =
    list.map(numbers, fn(number) {
      let rank = case number {
        1 -> 0
        _ -> 9
      }
      support.in_guild(
        number,
        standing: support.standing(number, guild:, rank:, members: 500),
      )
    })
  let settling = support.fired(state:, ms: 1, timer:)
  let present =
    support.answered(
      state: settling.state,
      ms: 2,
      ask: support.ask_id(settling),
      outcome: support.settled(standings),
    )
  let asked =
    asks(
      state: present.state,
      number: 2,
      change: store.Leave(guild: GuildId(guild)),
      sent_ms: 10,
      ms: 10,
    )
  let doubted =
    support.answered(
      state: asked.state,
      ms: 11,
      ask: support.ask_id(asked),
      outcome: step.NoAnswerInTime,
    )
  let settled =
    support.answered(
      state: doubted.state,
      ms: 12,
      ask: support.ask_id(doubted),
      outcome: support.settled(standings),
    )
  assert list.length(support.sent(settled)) == 501
    as "a standing to each and the actor's end, no record to every member"
  assert list.count(support.sent(settled), fn(sent) {
      case sent {
        #(_, _, Standing(..)) -> True
        _ -> False
      }
    })
    == 500
}

// ---- ranks and texts ----

/// Every delivery a step sends the two members online.
fn both_read(stepped: support.Stepped) -> List(List(Delivery)) {
  list.map([1, 2], support.sent_to(stepped, number: _))
}

/// The record of the member `number` at `rank`, in the world, with the guild's two members
/// online.
fn record_of(number: Int, rank rank: Int) -> Delivery {
  MemberChanged(
    guild: GuildId(guild),
    member: Member(row: support.member(number, rank:), last_online_days: 0.0),
    member_count: 2,
    online_count: 2,
  )
}

pub fn guild_rule_rank_move_sends_the_record_to_the_moved_member_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _, second_watch) = two_online()
  let rows = [
    #(
      "promote",
      store.Promote(guild: GuildId(guild), name: "Member2"),
      [support.member(2, rank: 1)],
      [record_of(2, rank: 1)],
      said(guild_result.PromotedMember, "Member2", 1),
    ),
    #(
      "demote",
      store.Demote(guild: GuildId(guild), name: "Member2"),
      [support.member(2, rank: 9)],
      [record_of(2, rank: 9)],
      said(guild_result.DemotedMember, "Member2", 9),
    ),
    #(
      "make leader",
      store.MakeLeader(guild: GuildId(guild), name: "Member2", data: 1),
      [support.member(2, rank: 0), support.member(1, rank: 1)],
      [record_of(2, rank: 0), record_of(1, rank: 1)],
      said(guild_result.PromotedToGuildMaster, "Member2", 0),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, change, members, records, notice) = row
    let assert [named, ..others] = members
    let done =
      asks(state:, number: 1, change:, sent_ms: 10, ms: 10)
      |> store_answers(
        answer: store.GuildChanged(store.MembersChanged(named:, others:)),
      )
    let told = list.append(records, [notice])
    assert both_read(done)
      == [list.append(told, [change_done("Member2", None)]), told]
      as name
  })

  // The service holds the rank it was told, so a later record of the member carries it.
  let promoted =
    asks(
      state:,
      number: 1,
      change: store.Promote(guild: GuildId(guild), name: "Member2"),
      sent_ms: 10,
      ms: 10,
    )
    |> store_answers(
      answer: store.GuildChanged(
        store.MembersChanged(support.member(2, rank: 1), []),
      ),
    )
  let left =
    support.ended(
      state: promoted.state,
      ms: 12,
      watch: second_watch,
      end: step.Crashed,
    )
  let assert [MemberChanged(member:, ..), Notice(rank_index:, ..)] =
    support.sent_to(left, number: 1)
    as "the member is offline to the other"
  assert #(member.row.rank_index, rank_index) == #(1, 1)

  // A member who is not in the world is recorded as offline.
  let done =
    asks(
      state:,
      number: 1,
      change: store.Promote(guild: GuildId(guild), name: "Member4"),
      sent_ms: 10,
      ms: 10,
    )
    |> store_answers(
      answer: store.GuildChanged(
        store.MembersChanged(support.member(4, rank: 5), []),
      ),
    )
  let assert [MemberChanged(member:, ..), _] = support.sent_to(done, number: 2)
    as "the record and the notice"
  assert member.last_online_days <. 0.0
}

pub fn guild_rule_two_changes_reach_members_in_commit_order_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _, _) = two_online()
  let change = fn(state, number, asked, written) {
    let done =
      asks(state:, number:, change: asked, sent_ms: 10, ms: 10)
      |> store_answers(answer: store.GuildChanged(written))
    #(done.state, both_read(done))
  }
  let message = fn(text) {
    store.SetMessageOfTheDay(guild: GuildId(guild), text:)
  }
  let told_message = fn(text) { MessageChanged(guild: GuildId(guild), text:) }
  let #(state, first) =
    change(state, 1, message("first"), store.MessageWritten("first"))
  let #(state, second) =
    change(state, 2, message("second"), store.MessageWritten("second"))
  // The client keeps the last one it reads (0x14057d9f0).
  assert first
    == [
      [told_message("first"), change_done("Guild7", None)],
      [told_message("first")],
    ]
  assert second
    == [
      [told_message("second")],
      [told_message("second"), change_done("Guild7", None)],
    ]
  let #(state, info) =
    change(
      state,
      1,
      store.SetInfo(guild: GuildId(guild), text: "Be kind."),
      store.InfoWritten("Be kind."),
    )
  let told_info = InfoChanged(guild: GuildId(guild), text: "Be kind.")
  assert info == [[told_info, change_done("Guild7", None)], [told_info]]

  // A change of the ranks: the notice goes first, while the client still holds the old names
  // (GuildAlerts.lua reads the rank's name from them), then the ten ranks.
  let ranks = [
    store.GuildRank(
      rank_index: 0,
      name: "Lead",
      permissions: 0,
      bank: guild_change.no_bank,
    ),
  ]
  let rows = [
    #(
      "add",
      store.AddRank(guild: GuildId(guild), rank_index: 2, name: "Scout"),
      said(guild_result.RankCreated, "Scout", 2),
      "Scout",
      2,
    ),
    #(
      "modify",
      store.ModifyRank(guild: GuildId(guild), rank_index: 1, word: 0x801),
      said(guild_result.RankModified, "Guild7", 1),
      "Guild7",
      1,
    ),
    #(
      "rename",
      store.RenameRank(guild: GuildId(guild), rank_index: 9, name: "Recruit"),
      said(guild_result.RankRenamed, "Recruit", 9),
      "Recruit",
      9,
    ),
    #(
      "remove",
      store.RemoveRank(guild: GuildId(guild), rank_index: 2),
      said(guild_result.RankDeleted, "Guild7", 2),
      "Guild7",
      2,
    ),
  ]
  let _state =
    list.fold(rows, state, fn(state, row) {
      let #(name, asked, notice, shown, rank) = row
      let #(state, read) = change(state, 1, asked, store.RanksChanged(ranks))
      let told = [notice, RanksChanged(guild: GuildId(guild), ranks:)]
      let ended = rank_change_done(shown, None, rank:)
      assert read == [list.append(told, [ended]), told] as name
      state
    })
  Nil
}

// ---- the bank ----

const bank_use_60 = store.BankUse(..store.no_bank_use, money_taken: 60)

/// The character `number` asks on the connection `on`, at `ms`, to move `amount` with the bank,
/// with `left_ms` left before it stops waiting.
fn bank_asks(
  state state: guilds_rule.State,
  on on: Int,
  number number: Int,
  amount amount: Int,
  left_ms left_ms: Int,
  ms ms: Int,
) -> support.Stepped {
  support.at(
    state:,
    ms:,
    event: OwnEvent(step.Asked(
      caller: step.CallerId(number),
      message: guilds_rule.FromCharacter(
        connection: support.connection(on),
        character: support.character(number),
        command: guilds_rule.BankMoney(
          guild: GuildId(guild),
          amount:,
          held: 1000,
          cap: 0x7FFFFFFFFFFFFFFF,
          account_id: store.AccountId(number),
          session_epoch: support.session_epoch(),
          answer_by_ms: ms + left_ms,
        ),
      ),
    )),
  )
}

/// What a step answers its askers: the caller, the character and the answer.
fn replies(
  stepped: support.Stepped,
) -> List(#(Int, store.CharacterId, guilds_rule.BankAnswer)) {
  list.filter_map(stepped.effects, fn(effect) {
    case effect {
      step.OwnEffect(step.Reply(
        caller: step.CallerId(caller),
        answer: guilds_rule.Addressed(
          to:,
          delivery: guilds_rule.BankAnswered(answer:),
        ),
      )) -> Ok(#(caller, to, answer))
      _ -> Error(Nil)
    }
  })
}

fn refused_bank(number: Int) {
  #(
    number,
    support.character(number),
    guilds_rule.Refused(guild_result.UnableToProcess),
  )
}

pub fn guild_rule_bank_ask_is_answered_and_members_are_told_in_commit_order_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _, _) = two_online()
  let first =
    bank_asks(state:, on: 1, number: 1, amount: -100, left_ms: 5000, ms: 10)
  let assert Some(step.Ask(
    request: store.Guilds(store.ChangeGuild(change:, ..)),
    ..,
  )) = first.ask
    as "the first ask is of the store"
  assert change
    == store.MoveMoney(
      guild: GuildId(guild),
      amount: -100,
      held: 1000,
      cap: 0x7FFFFFFFFFFFFFFF,
    )
  assert replies(first) == [] && support.sent(first) == []
    as "nothing is told before the store answers"

  let written = fn(asked: support.Stepped, purse, bank_money, own_use) {
    store_answers(
      stepped: asked,
      answer: store.GuildChanged(store.MoneyMoved(purse:, bank_money:, own_use:)),
    )
  }
  let unused = store.no_bank_use
  let done = written(first, 900, 100, unused)
  assert replies(done) == [#(1, support.character(1), guilds_rule.Moved(900))]
  let second =
    bank_asks(
      state: done.state,
      on: 2,
      number: 2,
      amount: 60,
      left_ms: 5000,
      ms: 12,
    )
  let later = written(second, 1060, 40, bank_use_60)
  assert replies(later) == [#(2, support.character(2), guilds_rule.Moved(1060))]
  let funds = fn(money) {
    guilds_rule.FundsChanged(guild: GuildId(guild), money:)
  }
  let used = fn(bank_use) {
    guilds_rule.BankUseChanged(guild: GuildId(guild), bank_use:)
  }
  list.each(
    [
      #(1, [funds(100), used(unused), funds(40)]),
      #(2, [funds(100), funds(40), used(bank_use_60)]),
    ],
    fn(row) {
      let #(number, deliveries) = row
      assert list.append(
          support.sent_to(done, number:),
          support.sent_to(later, number:),
        )
        == deliveries
        as "each member reads the two sums in commit order, and its own use"
    },
  )

  let stranger =
    bank_asks(
      state: later.state,
      on: 9,
      number: 1,
      amount: -1,
      left_ms: 5000,
      ms: 14,
    )
  assert stranger.ask == None as "no store ask for another connection"
  assert replies(stranger) == [refused_bank(1)]
}

pub fn guild_rule_bank_ask_too_late_writes_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _, _) = two_online()
  let late =
    bank_asks(state:, on: 1, number: 1, amount: -100, left_ms: 1499, ms: 10)
  assert late.ask == None as "a store ask with too little time left"
  assert replies(late) == [refused_bank(1)]
  let in_time =
    bank_asks(state:, on: 1, number: 1, amount: -100, left_ms: 1500, ms: 10)
  let assert Some(step.Ask(deadline_ms:, ..)) = in_time.ask
    as "1,500 ms is enough"
  assert deadline_ms == 1510 as "the store gets what remains, and no more"
  assert replies(in_time) == []
}

pub fn guild_rule_bank_ask_with_an_unknown_answer_unsettles_the_members_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _, _) = two_online()
  list.each(
    [
      #("unavailable", step.Answer(store.Unavailable)),
      #("ended before its answer", step.EndedBeforeAnswer),
      #("no answer in time", step.NoAnswerInTime),
      #("a stale writer", step.Answer(store.ForGuilds(store.StaleWriter))),
    ],
    fn(row) {
      let #(name, outcome) = row
      let asked =
        bank_asks(state:, on: 1, number: 1, amount: 60, left_ms: 5000, ms: 10)
      let doubted =
        support.answered(
          state: asked.state,
          ms: 11,
          ask: support.ask_id(asked),
          outcome:,
        )
      assert replies(doubted)
        == [#(1, support.character(1), guilds_rule.Unknown)]
        as name
      assert support.sent_to(doubted, number: 2) == [Unsettled] as name
      assert support.settling(doubted) == [1, 2] as name

      let ranks = [
        store.GuildRank(
          rank_index: 9,
          name: "Member",
          permissions: 0x800,
          bank: store.RankBank(
            tab_rights: 8,
            money_limit: 100,
            repair_limit: 50,
          ),
        ),
      ]
      let held = fn(number, rank) {
        support.in_guild(
          number,
          standing: store.GuildStanding(
            ..support.standing(number, guild:, rank:, members: 2),
            ranks:,
            bank_money: 940,
            bank_use: bank_use_60,
          ),
        )
      }
      let settled =
        support.answered(
          state: doubted.state,
          ms: 12,
          ask: support.ask_id(doubted),
          outcome: support.settled([held(1, 0), held(2, 9)]),
        )
      assert replies(settled) == [] && ends(settled) == [] as name
      let assert [Standing(guilds: [Counted(guild: standing, ..)], ..)] =
        support.sent_to(settled, number: 2)
        |> list.filter(fn(delivery) {
          case delivery {
            Standing(..) -> True
            _ -> False
          }
        })
        as name
      assert #(standing.bank_money, standing.bank_use, standing.ranks)
        == #(940, bank_use_60, ranks)
        as name
    },
  )
}

/// The character `number`, on its own connection, telling at `ms` a kill that paid it
/// `experience`, of a group of the characters `group`.
fn earns(
  state state: guilds_rule.State,
  ms ms: Int,
  number number: Int,
  experience experience: Int,
  group group: List(Int),
) -> support.Stepped {
  let group = list.map(group, support.character)
  support.at(
    state:,
    ms:,
    event: support.from(
      on: number,
      number:,
      // The kill tests put members 1 and 2 in the guild 7, 3 and 4 in 8, and 5 and 6 in 9.
      command: Earned(
        experience:,
        group:,
        guild: GuildId(guild + { number - 1 } / 2),
      ),
    ),
  )
}

/// These members of these guilds in the world, each character with its guild.
fn in_the_world(members: List(#(Int, Int))) -> guilds_rule.State {
  list.fold(members, support.new(), fn(state, member) {
    let #(number, of) = member
    let standing =
      support.in_guild(
        number,
        standing: support.standing(number, guild: of, rank: 9, members: 3),
      )
    let #(state, _, _) = support.present(state:, ms: number, number:, standing:)
    state
  })
}

/// The experience of each guild that the step asks the store to add, by guild id.
fn batched(stepped: support.Stepped) -> List(#(Int, Int)) {
  let assert Some(step.Ask(
    request: store.Guilds(store.AddGuildInfluence(experience:, ..)),
    ..,
  )) = stepped.ask
    as "the step ends in one batch of influence"
  list.map(experience, fn(sum) {
    let #(GuildId(of), total) = sum
    #(of, total)
  })
  |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
}

fn added(guilds: List(#(Int, Int, Int))) -> store.GuildsAnswer {
  store.GuildInfluenceAdded(
    list.map(guilds, fn(one) {
      store.GuildInfluence(
        guild_id: GuildId(one.0),
        influence: one.1,
        bonus_used: one.2,
      )
    }),
    [],
  )
}

pub fn guild_rule_a_kill_counts_only_with_a_guildmate_in_the_group_test() -> Nil {
  use <- owned_test.run(5000)
  let alone_online = in_the_world([#(1, guild)])
  let with_stranger = in_the_world([#(1, guild), #(3, 8)])
  let with_mate = in_the_world([#(1, guild), #(2, guild)])
  // Member 1 moved to a later connection, so its first is old.
  let moved = {
    let entered = support.enter_on(state: with_mate, ms: 3, on: 9, number: 1)
    support.answered(
      state: entered.state,
      ms: 4,
      ask: support.ask_id(entered),
      outcome: support.settled([of_the_guild(1, rank: 9)]),
    ).state
  }
  // Member 1 has entered, and no settle has answered for it.
  let unsettled =
    support.at(
      state: in_the_world([#(2, guild)]),
      ms: 3,
      event: support.from(
        on: 1,
        number: 1,
        command: guilds_rule.Enter(
          level: 12,
          path: 1,
          arrived: True,
          enter_number: 1,
        ),
      ),
    ).state
  list.each(
    [
      #("alone", alone_online, [1]),
      #("with a stranger", with_stranger, [1, 3]),
      #("with a guildmate out of the world", alone_online, [1, 2]),
      #("from an old connection", moved, [1, 2]),
      #("before it is settled", unsettled, [1, 2]),
    ],
    fn(one) {
      let #(name, state, group) = one
      let told = earns(state:, ms: 10, number: 1, experience: 3750, group:)
      assert support.timers(told) == [] as name
      assert told.ask == None as name
      assert support.sent(told) == [] as name
    },
  )

  let told =
    earns(state: with_mate, ms: 10, number: 1, experience: 3750, group: [1, 2])
  assert told.ask == None as "the kill is summed, not yet written"
  let assert [#(timer, 10_000)] = support.timers(told)
    as "the batch's timer, 10 s"
  let fired = support.fired(state: told.state, ms: 10_010, timer:)
  assert batched(fired) == [#(guild, 3750)]
}

pub fn guild_rule_kills_of_many_guilds_make_one_store_ask_test() -> Nil {
  use <- owned_test.run(5000)
  let state =
    in_the_world([#(1, 7), #(2, 7), #(3, 8), #(4, 8), #(5, 9), #(6, 9)])
  let first = earns(state:, ms: 10, number: 1, experience: 3750, group: [1, 2])
  let assert [#(timer, 10_000)] = support.timers(first)
    as "the first kill starts the batch's timer"
  let second =
    earns(state: first.state, ms: 11, number: 3, experience: 1000, group: [3, 4])
  let third =
    earns(state: second.state, ms: 12, number: 5, experience: 500, group: [5, 6])
  let fourth =
    earns(state: third.state, ms: 13, number: 2, experience: 250, group: [1, 2])
  list.each([second, third, fourth], fn(told) {
    assert support.timers(told) == [] as "one timer for the batch"
    assert told.ask == None
  })

  let fired = support.fired(state: fourth.state, ms: 10_010, timer:)
  assert batched(fired) == [#(7, 4000), #(8, 1000), #(9, 500)]
  let answer = added([#(7, 400, 400), #(8, 100, 100), #(9, 50, 50)])
  let done = store_answers(stepped: fired, answer:)
  list.each(
    [
      #(1, 7, 400),
      #(2, 7, 400),
      #(3, 8, 100),
      #(4, 8, 100),
      #(5, 9, 50),
      #(6, 9, 50),
    ],
    fn(one) {
      let #(number, of, influence) = one
      assert support.sent_to(done, number:)
        == [InfluenceChanged(GuildId(of), influence, influence)]
    },
  )
}

pub fn guild_rule_a_batch_with_an_unknown_answer_is_not_sent_again_test() -> Nil {
  use <- owned_test.run(5000)
  let state = in_the_world([#(1, guild), #(2, guild)])
  let told = earns(state:, ms: 10, number: 1, experience: 3750, group: [1, 2])
  let assert [#(timer, _)] = support.timers(told) as "the batch's timer"
  let fired = support.fired(state: told.state, ms: 20, timer:)
  let unknown =
    support.answered(
      state: fired.state,
      ms: 30,
      ask: support.ask_id(fired),
      outcome: step.NoAnswerInTime,
    )
  assert unknown.ask == None as "never asked again"
  assert support.sent(unknown) == [] as "nobody is unsettled"
  assert support.timers(unknown) == []

  let next =
    earns(state: unknown.state, ms: 40, number: 1, experience: 1000, group: [
      1, 2,
    ])
  let assert [#(timer, _)] = support.timers(next) as "a new batch"
  let fired = support.fired(state: next.state, ms: 50, timer:)
  assert batched(fired) == [#(guild, 1000)]
  let healed =
    store_answers(stepped: fired, answer: added([#(guild, 100, 100)]))
  assert support.sent_to(healed, number: 2)
    == [InfluenceChanged(GuildId(guild), 100, 100)]

  // A settle fails: the sums wait for it.
  let entered = support.enter(state: healed.state, ms: 60, number: 3)
  let failed =
    support.answered(
      state: entered.state,
      ms: 61,
      ask: support.ask_id(entered),
      outcome: step.NoAnswerInTime,
    )
  let assert [#(retry, 5000)] = support.timers(failed) as "the retry timer"
  let waiting =
    earns(state: failed.state, ms: 62, number: 1, experience: 500, group: [1, 2])
  let assert [#(timer, _)] = support.timers(waiting) as "the batch's timer"
  let early = support.fired(state: waiting.state, ms: 70, timer:)
  assert early.ask == None as "nothing is asked while the settle has failed"
  let assert [#(timer, 10_000)] = support.timers(early) as "the timer again"
  let retried = support.fired(state: early.state, ms: 5100, timer: retry)
  let settled =
    support.answered(
      state: retried.state,
      ms: 5101,
      ask: support.ask_id(retried),
      outcome: support.settled([support.in_none(3)]),
    )
  let late = support.fired(state: settled.state, ms: 10_100, timer:)
  assert batched(late) == [#(guild, 500)]
}

pub fn guild_rule_a_batch_that_was_not_written_is_asked_again_test() -> Nil {
  use <- owned_test.run(5000)
  let state = in_the_world([#(1, guild), #(2, guild)])
  let told = earns(state:, ms: 10, number: 1, experience: 3750, group: [1, 2])
  let assert [#(timer, _)] = support.timers(told) as "the batch's timer"
  let fired = support.fired(state: told.state, ms: 20, timer:)
  let answered = fn(outcome) {
    support.answered(
      state: fired.state,
      ms: 30,
      ask: support.ask_id(fired),
      outcome:,
    )
  }
  let again = fn(state, timer) {
    let more = earns(state:, ms: 40, number: 1, experience: 1000, group: [1, 2])
    assert support.timers(more) == [] as "the timer runs already"
    batched(support.fired(state: more.state, ms: 10_030, timer:))
  }

  let away = answered(step.NotRunning)
  assert away.ask == None && support.sent(away) == []
  let assert [#(timer, 10_000)] = support.timers(away) as "the timer again"
  assert again(away.state, timer) == [#(guild, 4750)] as "no store took the ask"

  // A later settle raised the epoch: the service takes the new one first.
  let stale = answered(step.Answer(store.ForGuilds(store.StaleWriter)))
  assert support.settling(stale) == [] && support.sent(stale) == []
  let assert [#(timer, 10_000)] = support.timers(stale) as "the timer again"
  let settled =
    support.answered(
      state: stale.state,
      ms: 31,
      ask: support.ask_id(stale),
      outcome: support.settled([]),
    )
  assert again(settled.state, timer) == [#(guild, 4750)]
}

pub fn guild_rule_a_disband_drops_the_waiting_sum_test() -> Nil {
  use <- owned_test.run(5000)
  let state = in_the_world([#(1, 7), #(2, 7), #(3, 8), #(4, 8)])
  let first = earns(state:, ms: 10, number: 1, experience: 3750, group: [1, 2])
  let assert [#(timer, _)] = support.timers(first) as "the batch's timer"
  let first = tax_paid(state: first.state, ms: 10, on: 1, of: 7)
  let second =
    earns(state: first.state, ms: 11, number: 3, experience: 1000, group: [3, 4])
  let asked =
    asks(
      state: second.state,
      number: 1,
      change: store.Disband(guild: GuildId(7)),
      sent_ms: 12,
      ms: 12,
    )
  let gone =
    store_answers(
      stepped: asked,
      answer: store.GuildChanged(store.Disbanded(mailed: False)),
    )
  let fired = support.fired(state: gone.state, ms: 10_010, timer:)
  let assert Some(step.Ask(
    request: store.Guilds(store.AddGuildInfluence(taxed: [], ..)),
    ..,
  )) = fired.ask
    as "nor is the bank of the guild that is gone read"
  assert batched(fired) == [#(8, 1000)]
}

// ---- the taxed guilds of a batch ----

/// The connection `on` telling at `ms` that a looted tax of the character 1 went to `of`'s bank.
fn tax_paid(
  state state: guilds_rule.State,
  ms ms: Int,
  on on: Int,
  of of: Int,
) -> support.Stepped {
  let command = guilds_rule.TaxPaid(guild: GuildId(of))
  support.at(state:, ms:, event: support.from(on:, number: 1, command:))
}

/// The guilds whose bank the step asks the store to read, by guild id.
fn taxed(stepped: support.Stepped) -> List(Int) {
  let assert Some(step.Ask(
    request: store.Guilds(store.AddGuildInfluence(experience: [], taxed:, ..)),
    ..,
  )) = stepped.ask
    as "the step ends in one batch that adds no influence"
  list.map(taxed, fn(guild) {
    let GuildId(of) = guild
    of
  })
  |> list.sort(int.compare)
}

pub fn guild_rule_taxed_banks_are_read_once_and_told_to_the_members_test() -> Nil {
  use <- owned_test.run(5000)
  let state = in_the_world([#(1, 7), #(2, 7), #(3, 8)])
  let first = tax_paid(state:, ms: 10, on: 1, of: 7)
  let assert [#(timer, 10_000)] = support.timers(first)
    as "the batch's timer, 10 s"
  assert first.ask == None
  let again = tax_paid(state: first.state, ms: 11, on: 1, of: 7)
  // The looter's connection has ended: the bank changed all the same.
  let gone = tax_paid(state: again.state, ms: 12, on: 9, of: 8)
  assert support.timers(again) == [] && support.timers(gone) == []

  let fired = support.fired(state: gone.state, ms: 10_010, timer:)
  assert taxed(fired) == [7, 8] as "each guild once"
  let told =
    store_answers(
      stepped: fired,
      answer: store.GuildInfluenceAdded(guilds: [], banks: [
        #(GuildId(7), 50),
        #(GuildId(8), 5),
      ]),
    )
  let seven = [guilds_rule.FundsChanged(guild: GuildId(7), money: 50)]
  let eight = [guilds_rule.FundsChanged(guild: GuildId(8), money: 5)]
  assert support.sent_to(told, number: 1) == seven
    && support.sent_to(told, number: 2) == seven
    && support.sent_to(told, number: 3) == eight
}

/// A read that certainly did not happen is asked again. One nobody knows the end of is dropped,
/// and the next tax asks a new one: no credit is lost, for the loot's own transaction wrote it.
pub fn guild_rule_a_taxed_batch_that_failed_is_asked_again_only_when_unwritten_test() -> Nil {
  use <- owned_test.run(5000)
  let told = tax_paid(state: in_the_world([#(1, 7)]), ms: 10, on: 1, of: 7)
  let assert [#(timer, _)] = support.timers(told) as "the batch's timer"
  let fired = support.fired(state: told.state, ms: 20, timer:)
  let answered = fn(outcome) {
    support.answered(
      state: fired.state,
      ms: 30,
      ask: support.ask_id(fired),
      outcome:,
    )
  }
  let away = answered(step.NotRunning)
  let assert [#(timer, 10_000)] = support.timers(away) as "the timer again"
  assert taxed(support.fired(state: away.state, ms: 10_030, timer:)) == [7]

  let stale = answered(step.Answer(store.ForGuilds(store.StaleWriter)))
  let assert [#(timer, 10_000)] = support.timers(stale) as "the timer again"
  let settled =
    support.answered(
      state: stale.state,
      ms: 31,
      ask: support.ask_id(stale),
      outcome: support.settled([]),
    )
  assert taxed(support.fired(state: settled.state, ms: 10_030, timer:)) == [7]

  let dropped = answered(step.NoAnswerInTime)
  assert dropped.ask == None && support.timers(dropped) == []
  assert support.sent(dropped) == [] as "nobody is unsettled"
  let next = tax_paid(state: dropped.state, ms: 40, on: 1, of: 7)
  let assert [#(timer, _)] = support.timers(next) as "a new batch"
  assert taxed(support.fired(state: next.state, ms: 50, timer:)) == [7]
}

// ---- the bank's items ----

/// The character 1 asks to move an item inside the bank.
fn item_asks(state: guilds_rule.State, ms ms: Int) -> support.Stepped {
  support.at(
    state:,
    ms:,
    event: OwnEvent(step.Asked(
      caller: step.CallerId(1),
      message: guilds_rule.FromCharacter(
        connection: support.connection(1),
        character: support.character(1),
        command: guilds_rule.BankItem(
          guild: GuildId(guild),
          move: an_item_move(),
          limits: store.BankItemLimits(stack: 10, daily: [1, 2, 5, 10, 25, 50]),
          account_id: store.AccountId(1),
          session_epoch: support.session_epoch(),
          answer_by_ms: ms + 5000,
        ),
      ),
    )),
  )
}

fn an_item_move() -> store.BankItemMove {
  store.WithinBank(
    item_guid: 4,
    from: store.BankPlace(tab: 0, slot: 0),
    to: store.BankPlace(tab: 0, slot: 1),
    count: 0,
    onto_guid: None,
  )
}

pub fn guild_rule_tab_content_and_changes_come_in_order_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _, _) = two_online()
  let moved = fn(asked: support.Stepped, news) {
    let assert Some(step.Ask(
      request: store.Guilds(store.ChangeGuild(
        change: store.MoveItem(move:, ..),
        ..,
      )),
      ..,
    )) = asked.ask
      as "the move is asked of the store"
    assert move == an_item_move()
    store_answers(
      stepped: asked,
      answer: store.GuildChanged(store.ItemsMoved(
        bag: [],
        bank: news,
        own_use: None,
      )),
    )
  }
  let changed = fn(news) {
    guilds_rule.BankItemsChanged(guild: GuildId(guild), news:)
  }
  let before = [store.BankRemoved(tab: 0, item_guid: 3)]
  let after = [store.BankCounted(tab: 0, item_guid: 4, count: 2)]
  let first = moved(item_asks(state, ms: 10), before)
  assert replies(first)
    == [#(1, support.character(1), guilds_rule.ItemMoved([]))]

  let reading =
    support.at(
      state: first.state,
      ms: 11,
      event: support.from(
        on: 2,
        number: 2,
        command: guilds_rule.BankTab(guild: GuildId(guild), tab: 0, sent_ms: 11),
      ),
    )
  let assert Some(step.Ask(request:, ..)) = reading.ask
    as "the tab is read of the store"
  assert request == store.Guilds(store.ReadGuildBankTab(GuildId(guild), 0))
  assert support.sent_to(reading, number: 2) == []
  let read = store_answers(stepped: reading, answer: store.GuildBankTabRead([]))
  let last = moved(item_asks(read.state, ms: 12), after)

  assert list.flat_map([first, read, last], support.sent_to(_, number: 2))
    == [
      changed(before),
      guilds_rule.TabRead(guild: GuildId(guild), tab: 0, read: Ok([])),
      changed(after),
    ]
    as "a change before the read is told before the content, a later one after"
  assert support.sent_to(first, number: 1) == [changed(before)]
    as "the asker is told the news too"
}

// ---- a guild and a circle ----

const circle = 100

/// The character `number` in the guild of these tests and in the circle, of two members each.
fn in_both(number: Int, rank rank: Int) -> store.CharacterStanding {
  support.in_guilds(number, standings: [
    support.standing(number, guild:, rank:, members: 2),
    support.circle(number, guild: circle, rank:, members: 2),
  ])
}

/// Members 1 and 2 of both, in the world, and the watch on the second.
fn two_in_both() -> #(guilds_rule.State, step.WatchId) {
  let #(state, _, _) =
    support.present(
      state: support.new(),
      ms: 0,
      number: 1,
      standing: in_both(1, rank: 0),
    )
  let #(state, _, second) =
    support.present(state:, ms: 1, number: 2, standing: in_both(2, rank: 9))
  #(state, second)
}

/// The guild each delivery of a change or of a member's presence names.
fn about(deliveries: List(Delivery)) -> List(Int) {
  list.map(deliveries, fn(delivery) {
    let GuildId(of) = case delivery {
      MemberChanged(guild:, ..)
      | MemberGone(guild:, ..)
      | Notice(guild:, ..)
      | Done(guild:, ..)
      | GuildGone(guild:) -> guild
      _ -> GuildId(0)
    }
    of
  })
  |> list.unique
  |> list.sort(int.compare)
}

pub fn guild_rule_a_member_of_two_hears_each_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, second) = two_in_both()
  let ids = GuildId(circle)
  let in_circle = fn(actor, change, done) {
    asks(state:, number: actor, change:, sent_ms: 10, ms: 10)
    |> store_answers(answer: store.GuildChanged(done))
  }
  // What the other hears of the member 2 going offline after a change of the circle.
  let offline_after = fn(changed: support.Stepped) {
    support.ended(
      state: changed.state,
      ms: 20,
      watch: second,
      end: step.Crashed,
    )
    |> support.sent_to(number: 1)
    |> about
  }

  let promoted =
    in_circle(
      1,
      store.Promote(guild: ids, name: "Member2"),
      store.MembersChanged(named: support.member(2, rank: 1), others: []),
    )
  assert about(support.sent_to(promoted, number: 2)) == [circle]
    && about(support.sent_to(promoted, number: 1)) == [circle]
    as "a rank change of the circle alone"
  assert offline_after(promoted) == [guild, circle]
    as "offline is told in each guild shared"

  let left =
    in_circle(
      2,
      store.Leave(guild: ids),
      store.MemberLeft(support.member(2, rank: 9), member_count: 1),
    )
  assert list.contains(support.sent_to(left, number: 2), GuildGone(ids))
  assert about(support.sent_to(left, number: 1)) == [circle]
  assert offline_after(left) == [guild] as "the guild stays after a leave"

  let kicked =
    in_circle(
      1,
      store.Kick(guild: ids, name: "Member2"),
      store.MemberKicked(support.member(2, rank: 9), member_count: 1),
    )
  assert list.contains(support.sent_to(kicked, number: 2), GuildGone(ids))
  assert about(support.sent_to(kicked, number: 2)) == [circle]
  assert offline_after(kicked) == [guild] as "the guild stays after a kick"

  let disbanded =
    in_circle(1, store.Disband(guild: ids), store.Disbanded(mailed: False))
  list.each([1, 2], fn(number) {
    assert list.contains(support.sent_to(disbanded, number:), GuildGone(ids))
    assert about(support.sent_to(disbanded, number:)) == [circle]
  })
  assert offline_after(disbanded) == [guild]
    as "the guild stays after a disband"

  // A circle just founded: the character tells that it is in the world, and asks the roster
  // before the settle; and one asks for a circle it is not in.
  let #(state, _, _) =
    support.present(
      state: support.new(),
      ms: 0,
      number: 1,
      standing: of_the_guild(1, rank: 0),
    )
  let roster = fn(state, ms) {
    support.at(
      state:,
      ms:,
      event: support.from(
        on: 1,
        number: 1,
        command: Roster(guild: ids, sent_ms: ms),
      ),
    )
  }
  let entered = support.at(state:, ms: 10, event: entry(1, 12, False, 2))
  let owed = roster(entered.state, 11)
  let refused = fn(result) {
    Done(
      ends: RosterRequest,
      guild: ids,
      name: "",
      result: Some(result),
      rank_index: 0,
    )
  }
  assert support.sent_to(owed, number: 1)
    == [refused(guild_result.UnableToProcess)]
    as "the service cannot say before the settle"
  let assert [#(timer, 0)] = support.timers(entered)
  let asked = support.fired(state: owed.state, ms: 12, timer:)
  let settled =
    support.answered(
      state: asked.state,
      ms: 13,
      ask: support.ask_id(asked),
      outcome: support.settled([of_the_guild(1, rank: 0)]),
    )
  assert support.sent_to(roster(settled.state, 14), number: 1)
    == [refused(guild_result.NotInThatGuild)]
    as "not in that circle"
}

/// The character `number` in the circle and then in the guild, as the store lists them.
fn circle_first(number: Int) -> store.CharacterStanding {
  support.in_guilds(number, standings: [
    support.circle(number, guild: circle, rank: 9, members: 3),
    support.standing(number, guild:, rank: 9, members: 2),
  ])
}

/// The character `number` in the circle alone.
fn circle_only(number: Int) -> store.CharacterStanding {
  support.in_guilds(number, standings: [
    support.circle(number, guild: circle, rank: 9, members: 3),
  ])
}

/// The level and path of each member's record among the deliveries, with its guild.
fn records(deliveries: List(Delivery)) -> List(#(Int, Int, Int, Int)) {
  list.filter_map(deliveries, fn(delivery) {
    case delivery {
      MemberChanged(guild: GuildId(of), member:, ..) ->
        Ok(#(
          of,
          store.character_id_number(member.row.character_id),
          member.row.level,
          member.row.path,
        ))
      _ -> Error(Nil)
    }
  })
  |> list.sort(fn(a, b) {
    int.compare(a.0, b.0) |> order.break_tie(int.compare(a.1, b.1))
  })
}

pub fn guild_rule_a_settle_sends_every_guild_with_its_own_count_test() -> Nil {
  use <- owned_test.run(10_000)
  // After a restart: the service holds nobody, and none arrives. Characters 1 and 2 are in
  // the circle and the guild, 3 in the circle alone.
  let standings = [circle_first(1), circle_first(2), circle_only(3)]
  let restarted =
    settled_after(
      state: support.new(),
      entries: list.map([1, 2, 3], entry(_, 12, False, 2)),
      standings:,
    )
  let assert [
    Standing(
      guilds: [
        Counted(guild: first, online_count: 3),
        Counted(guild: second, online_count: 2),
      ],
      ..,
    ),
  ] = support.sent_to(restarted, number: 1)
    as "each guild with its own count, in the order of the store's rows"
  assert first.guild_id == GuildId(circle) && second.guild_id == GuildId(guild)
  assert list.length(support.sent(restarted)) == 3 as "no record to anyone"

  // A change of the circle whose answer was lost.
  let doubted =
    asks(
      state: restarted.state,
      number: 1,
      change: store.AddRank(guild: GuildId(circle), rank_index: 2, name: "New"),
      sent_ms: 20,
      ms: 20,
    )
  let doubted =
    support.answered(
      state: doubted.state,
      ms: 21,
      ask: support.ask_id(doubted),
      outcome: step.NoAnswerInTime,
    )
  assert support.settling(doubted) == [1, 2, 3]
  let healed =
    support.answered(
      state: doubted.state,
      ms: 22,
      ask: support.ask_id(doubted),
      outcome: support.settled(standings),
    )
  list.each([1, 2, 3], fn(number) {
    assert records(support.sent_to(healed, number:)) == [] as "no record"
    assert list.count(support.sent_to(healed, number:), fn(delivery) {
        case delivery {
          Standing(..) -> True
          _ -> False
        }
      })
      == 1
      as "one standing each"
  })

  // The member 1 tells an Enter of its own, with the store's row as it was.
  let again = fn(level, path, enter_number) {
    let told =
      support.at(
        state: healed.state,
        ms: 30,
        event: support.from(
          on: 1,
          number: 1,
          command: guilds_rule.Enter(
            level:,
            path:,
            arrived: False,
            enter_number:,
          ),
        ),
      )
    let assert [#(timer, 0)] = support.timers(told)
    let asked = support.fired(state: told.state, ms: 31, timer:)
    support.answered(
      state: asked.state,
      ms: 32,
      ask: support.ask_id(asked),
      outcome: support.settled([circle_first(1)]),
    )
  }
  let nothing_new = again(12, 1, 3)
  assert records(
      list.flat_map([1, 2, 3], support.sent_to(nothing_new, number: _)),
    )
    == []
    as "as after a founding"
  list.each([#(13, 1, "a new level"), #(12, 2, "a new path")], fn(row) {
    let #(level, path, why) = row
    let changed = again(level, path, 4)
    assert records(support.sent_to(changed, number: 2))
      == [#(guild, 1, level, path), #(circle, 1, level, path)]
      as why
    assert records(support.sent_to(changed, number: 3))
      == [#(circle, 1, level, path)]
      as why
  })

  let later =
    settled_after(
      state: healed.state,
      entries: [entry(4, 12, False, 2)],
      standings: [circle_only(4)],
    )
  list.each([1, 2, 3], fn(number) {
    assert records(support.sent_to(later, number:)) == [#(circle, 4, 12, 1)]
      as "one the service did not hold"
  })
}

pub fn guild_rule_a_kill_pays_the_guild_and_no_circle_test() -> Nil {
  use <- owned_test.run(5000)
  // Members 1 and 2 share the circle alone; 1 and 3 share the guild.
  let in_circle_and = fn(number, of) {
    support.in_guilds(number, standings: [
      support.circle(number, guild: circle, rank: 9, members: 2),
      support.standing(number, guild: of, rank: 9, members: 2),
    ])
  }
  let state =
    list.fold(
      [
        #(1, in_circle_and(1, guild)),
        #(2, in_circle_and(2, 8)),
        #(3, of_the_guild(3, rank: 9)),
      ],
      support.new(),
      fn(state, member) {
        let #(number, standing) = member
        let #(state, _, _) =
          support.present(state:, ms: number, number:, standing:)
        state
      },
    )
  let shared = earns(state:, ms: 10, number: 1, experience: 3750, group: [1, 2])
  assert support.timers(shared) == [] && shared.ask == None
    as "a circle earns nothing"
  let mates = earns(state:, ms: 10, number: 1, experience: 3750, group: [1, 3])
  let assert [#(timer, 10_000)] = support.timers(mates)
  let fired = support.fired(state: mates.state, ms: 10_010, timer:)
  assert batched(fired) == [#(guild, 3750)] as "the guild does"
}
