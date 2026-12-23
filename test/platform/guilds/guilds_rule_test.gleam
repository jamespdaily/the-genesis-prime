//// The guilds service's rule (`genesis_prime/platform/guilds/guilds_rule`): presence, settle,
//// the roster and what each failure of the store leads to. The times are the guesses the rule
//// states (5 s for the ask, the retry and a request's age; parts of 100 members). The result
//// codes are the client's `GuildResult` (`guild_result`), and a days value of 0.0 is a member
//// in the world, a negative one a member that left (`0x140580d70`).

import genesis_prime/data/message/guild_result
import genesis_prime/platform/guilds/guilds_rule.{
  type Delivery, Absent, CharacterGone, Done, MemberChanged, MemberGone, Notice,
  Roster, RosterPart, Standing, Unsettled,
}
import genesis_prime/platform/step/step.{type EndKind, OwnEvent}
import genesis_prime/platform/store/store.{GuildId}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import support/guilds_rule_support as support
import tools/owned_test

const guild = 7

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
  let assert [#(1, 1, Standing(guild: Some(standing), online_count: 1))] =
    support.sent(done)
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
        command: guilds_rule.Enter(level: 12, sent_ms: 4),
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
              command: guilds_rule.Enter(level: 12, sent_ms: 0),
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
  assert support.sent(done) == [#(1, 1, Standing(guild: None, online_count: 0))]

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
  let assert [Standing(guild: Some(first), ..)] =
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
  let assert [Standing(guild: Some(second), ..)] =
    support.sent_to(ranked, number: 1)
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
    == [Standing(guild: None, online_count: 0)]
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
      == [#(1, 1, Done(Some(guild_result.UnableToProcess)))]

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
      == [#(1, 1, Done(Some(guild_result.UnableToProcess)))]
    assert support.timers(failed) == [] && failed.ask == None
      as "a read writes nothing, so nothing is settled"
  })
}

pub fn guild_rule_change_waiting_too_long_is_refused_without_a_store_ask_test() -> Nil {
  use <- owned_test.run(5000)
  let late = asking_roster(ms: 5001, sent_ms: 0)
  assert late.ask == None
  assert support.sent(late)
    == [#(1, 1, Done(Some(guild_result.UnableToProcess)))]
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
    Done(None),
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
      #(2, guild, guild_result.NotInAGuild),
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
      assert support.sent(refused) == [#(number, number, Done(Some(refusal)))]
    },
  )
}

pub fn guild_offline_days_are_negative_and_never_zero_test() -> Nil {
  use <- owned_test.run(5000)
  let day = 86_400_000
  assert guilds_rule.offline_days(last_saved_ms: 0, now_ms: day) == -1.0
  assert guilds_rule.offline_days(last_saved_ms: 0, now_ms: day / 2) == -0.5
  list.each([#(day, day), #(day + 5000, day)], fn(row) {
    let #(last_saved_ms, now_ms) = row
    assert guilds_rule.offline_days(last_saved_ms:, now_ms:) <. 0.0
      as "a member that left this moment is still not in the world"
  })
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
