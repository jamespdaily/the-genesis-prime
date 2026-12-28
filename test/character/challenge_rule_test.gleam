//// The character's rule for the Challenge log: the list of a zone's challenges, the start of
//// one, its counts, tiers and end, and the choices it refuses (`character_rule.step` on a zone
//// the client reports, a kill and `ChallengeChosen`, over the shared fixture tables, which hold
//// the client's Challenge and ChallengeTier tables whole). Expected values come from these
//// places.
//// - `opcode.0xc7`, `challenge.log` and `challenge.record`: the log lists the challenges of the
////   records message the server sent, a record replaces or adds the challenge's entry, and a
////   percent challenge (type 0, no flag 0x40 or 0x100, a goal above 1) reads its count as
////   `objective_percent`, the count over the last tier's goal.
//// - `opcode.0xc6`: kind 1 activated, 3 abandoned, 4 ended by time, 5 ended by leaving the area,
////   8 completed and 9 tier achieved, the last two with the 0-based index of the tier as the
////   value; kind 13 on an id with no row clears the records.
//// - Fixture rows: Challenge 220 is Combat, no flags, zone 137, restricted to zone 141 (a child
////   of 137), unlimited (-1), target TargetGroup 2345 (type 11 of the groups 2390, 2391 and
////   7973; 2390 lists Creature2 22499), tiers 442, 443 and 444 counting 4, 9 and 16, reward
////   track 23. Challenge 178 has flags 32, 182 is type 1, 187 type 2, 213 type 5, 546 type 7
////   and 329 has a tier that counts 0: each is in zone 137 and outside the first scope.
//// Marked guesses (bezgelor's challenge.ex, a lead and no more): the time limit of 300000 ms,
//// the record's duration on every record, a count as one 0xC7 of the changed record, and a
//// start with no cooldown and no check of the start location.

import genesis_prime/character/character.{type State}
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/challenge_choice
import genesis_prime/data/message/challenge_event
import genesis_prime/data/message/challenge_record.{type ChallengeRecord}
import genesis_prime/data/message/challenge_records
import genesis_prime/data/message/reward_track_update
import genesis_prime/data/table/challenge as challenge_table
import genesis_prime/data/table/challenge_tier
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{ChallengeTierId, GameFormulaId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/int
import gleam/list
import gleam/result
import support/character_rule_driver_support as driver
import support/character_tables
import support/fixture_tables
import support/message_support
import support/number_support
import support/planted_table.{Integer}
import tools/owned_test

/// The challenge of the tests, and the zone it is restricted to and the zone it is listed in.
const challenge = 220

const restriction_zone = 141

const listing_zone = 137

/// A zone with a WorldZone row and no challenge in it or in its parents: the log lists nothing there.
const start_zone = 12

/// Creature2 22499 is in TargetGroup 2390, a group of 2345, the target of challenge 220.
const target_creature = 22_499

/// A creature that is in none of the target groups of the first scope's challenges in the zone.
const other_creature = 73_492

const activate = 1

const abandon = 2

const accept_share = 14

const reject_share = 15

const records_id = 0x00C7

const event_id = 0x00C6

const reward_track_id = 0x07CD

/// The time limit the server picks (marked guess), in milliseconds.
const time_limit_ms = 300_000

/// The frames of the outs with this message id.
fn frames_with(outs outs: List(Out), id id: Int) -> List(Frame) {
  list.filter(driver.link_frames(outs:), fn(frame) { frame.message_id == id })
}

/// Every record the 0xC7 frames of the outs carry, in order.
fn records_of(outs outs: List(Out)) -> List(ChallengeRecord) {
  frames_with(outs:, id: records_id)
  |> list.flat_map(fn(frame) {
    let assert Ok(sent) = challenge_records.decode(frame.body)
      as "a 0xC7 the server sent decodes"
    sent.records
  })
}

/// Each 0xC6 of the outs as its challenge id, kind and value, in order.
fn events_of(outs outs: List(Out)) -> List(#(Int, Int, Int)) {
  frames_with(outs:, id: event_id)
  |> list.map(fn(frame) {
    let assert Ok(sent) = challenge_event.decode(frame.body)
      as "a 0xC6 the server sent decodes"
    #(sent.challenge_id, sent.kind, sent.value)
  })
}

/// Each message as its own step, the state each leaves the next: the outs of every step.
fn each_step(
  state state: State,
  rules rules: Rules,
  messages messages: List(character_message.Message),
) -> #(State, List(List(Out))) {
  list.fold(messages, #(state, []), fn(so_far, message) {
    let #(state, outs) =
      driver.steps(state: so_far.0, rules:, messages: [message])
    #(state, list.append(so_far.1, [outs]))
  })
}

/// One message as one step: the state it leaves and its outs.
fn one_step(
  state state: State,
  rules rules: Rules,
  message message: character_message.Message,
) -> #(State, List(Out)) {
  let #(state, steps) = each_step(state:, rules:, messages: [message])
  let assert [outs] = steps
  #(state, outs)
}

fn chosen(challenge_id: Int, choice: Int) -> character_message.Message {
  character_message.ChallengeChosen(challenge_id:, choice:)
}

/// The goals of a row's tiers, from the table.
fn goals(
  tables tables: table_store.Tables,
  row row: challenge_table.Challenge,
) -> List(Int) {
  [row.challenge_tier_id00, row.challenge_tier_id01, row.challenge_tier_id02]
  |> list.filter(fn(tier_id) { tier_id != 0 })
  |> list.map(fn(tier_id) {
    let assert Ok(tier) =
      challenge_tier.get(tables:, id: ChallengeTierId(tier_id))
    tier.count
  })
}

/// The ids of the rows the first scope plays in the zones, counted from the table: Combat, no
/// flags and every tier above 0.
fn in_scope_in(
  tables tables: table_store.Tables,
  zones zones: List(Int),
) -> List(Int) {
  challenge_table.all(tables)
  |> list.filter(fn(row) {
    row.challenge_type_enum == 0
    && row.challenge_flags == 0
    && list.contains(zones, row.world_zone_id)
    && list.all(goals(tables:, row:), fn(goal) { goal > 0 })
  })
  |> list.map(fn(row) { row.id })
}

fn third(of goals: List(Int)) -> Int {
  list.drop(goals, 2) |> list.first |> result.unwrap(0)
}

/// The ids of the challenge's own frames among those a step writes: the zone's and the
/// terrain's frames are other rules' and are left out.
fn challenge_frames(outs outs: List(Out)) -> List(Int) {
  driver.written_ids(outs:)
  |> list.filter(fn(id) {
    id == records_id || id == event_id || id == reward_track_id
  })
}

pub fn the_challenge_log_lists_the_zones_challenges_the_way_the_client_reads_them_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let #(entered, rules) = driver.a_player_in(tables:, level: 3, quests: [])
  let from = entered.unit.address
  let expected = in_scope_in(tables:, zones: [restriction_zone, listing_zone])
  assert list.contains(expected, challenge)
    as "challenge 220 is in the first scope and in zone 137, a parent of the zone the player enters"
  let #(listed, outs) =
    driver.steps(state: entered.character, rules:, messages: [
      driver.a_zone_changed(world_zone_id: restriction_zone, from:),
    ])
  assert challenge_frames(outs:) == [records_id]
    as "entering zone 141 sends one 0xC7: the zone and its parent are the zones the log groups by"
  let records = records_of(outs:)
  assert list.map(records, fn(record) { record.challenge_id }) == expected
    as "the records are the first scope's challenges of zones 141 and 137, in id order, and none of the rows outside it (flags, types 1, 2, 5 and 7, a tier that counts 0)"
  let assert Ok(row) =
    challenge_table.get(tables:, id: id.ChallengeId(challenge))
  let assert Ok(record) =
    list.find(records, fn(record) { record.challenge_id == challenge })
  let goals = goals(tables:, row:)
  assert goals == [4, 9, 16]
  assert record.challenge_type == 0
  assert #(record.unlocked, record.active, record.in_cooldown, record.left_area)
    == #(1, 0, 0, 0)
    as "a listed challenge is unlocked and not active"
  assert #(record.current_count, record.tiers_achieved, record.completion_count)
    == #(0, 0, 0)
  assert record.tier_goal == 4
    as "the goal of the tier being worked on is the first tier's count"
  assert #(
      record.first_tier_goal,
      record.second_tier_goal,
      record.third_tier_goal,
    )
    == #(4, 9, third(goals))
    as "the three tier goals are the ChallengeTier counts"
  assert record.active_remaining_ms == 0
  assert record.active_duration_ms == time_limit_ms
    as "the record carries the time limit the server picks, a marked guess"
  // The same zone again lists nothing: the client holds the list.
  let #(listed, outs) =
    driver.steps(state: listed, rules:, messages: [
      driver.a_terrain_ready(world_zone_id: restriction_zone, from:),
    ])
  assert challenge_frames(outs:) == []
    as "the terrain of the zone the log already lists sends no challenge frame"
  // A zone with no challenge clears the list the client holds.
  let #(_, outs) =
    driver.steps(state: listed, rules:, messages: [
      driver.a_zone_changed(world_zone_id: start_zone, from:),
    ])
  assert events_of(outs:) == [#(0, 13, 0)]
    as "leaving for a zone with none sends kind 13 on id 0, which has no row, and the client empties its records"
  assert challenge_frames(outs:) == [event_id]
  // An empty zone lists none.
  let #(_, outs) =
    driver.steps(state: entered.character, rules:, messages: [
      driver.a_zone_changed(world_zone_id: start_zone, from:),
    ])
  assert challenge_frames(outs:) == []
    as "a zone with no challenge sends no 0xC7, and no kind 13 as the client holds none"
}

pub fn a_challenge_counts_its_tiers_and_ends_with_one_result_and_one_reward_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let #(entered, rules) = driver.a_player_in(tables:, level: 3, quests: [])
  let from = entered.unit.address
  let kill = driver.a_kill_of(creature: target_creature, from:)
  let #(started, _) =
    each_step(state: entered.character, rules:, messages: [
      driver.a_zone_changed(world_zone_id: restriction_zone, from:),
    ])
  let #(started, start) =
    one_step(state: started, rules:, message: chosen(challenge, activate))
  assert challenge_frames(outs: start) == [records_id, event_id]
    as "a start sends the active record, then kind 1"
  let assert [record] = records_of(outs: start)
  assert #(record.challenge_id, record.active, record.unlocked)
    == #(challenge, 1, 1)
  assert record.active_remaining_ms == time_limit_ms
  assert events_of(outs: start) == [#(challenge, 1, 0)]
  // Sixteen kills: the goals of the three tiers are 4, 9 and 16.
  let #(finished, steps) =
    each_step(state: started, rules:, messages: list.repeat(kill, 16))
  let counts =
    list.map(steps, fn(outs) {
      list.map(records_of(outs:), fn(record) {
        #(record.current_count, record.objective_percent, record.tiers_achieved)
      })
    })
  assert list.take(counts, 1) == [[#(1, 6, 0)]]
    as "the first kill sends the record with count 1 of 16, 6 percent"
  assert list.flatten(counts) |> list.map(fn(count) { count.0 })
    == number_support.counting(from: 1, count: 16)
    as "each kill of the target group counts once and sends one record"
  let events = list.map(steps, fn(outs) { events_of(outs:) })
  let at = fn(kill_number) {
    let assert Ok(events) = list.drop(events, kill_number - 1) |> list.first
    events
  }
  assert at(3) == []
  assert at(4) == [#(challenge, 9, 0)]
    as "the fourth kill reaches tier 1 of goal 4: kind 9 with the 0-based index 0"
  assert at(9) == [#(challenge, 9, 1)]
    as "the ninth kill reaches the tier of goal 9"
  assert at(16) == [#(challenge, 8, 2)]
    as "the sixteenth kill completes the challenge: kind 8 with the index of the last tier"
  let rewards =
    list.map(steps, fn(outs) {
      list.length(frames_with(outs:, id: reward_track_id))
    })
  assert list.take(rewards, 15) == list.repeat(0, 15)
    as "no reward before the completion"
  assert list.drop(rewards, 15) == [1]
    as "the reward track 23 is sent once, with the completion"
  let assert Ok(last) = list.last(steps)
  assert reward_points(outs: last) == [formula_points(tables:, tiers: 3)]
    as "the completion adds the three tiers' integers of GameFormula 1268"
  // After the end a kill of the target counts for nothing.
  let #(_, after) = one_step(state: finished, rules:, message: kill)
  assert frames_with(outs: after, id: records_id) == []
    as "a kill after the end counts for no challenge"
  assert frames_with(outs: after, id: reward_track_id) == []
  // A kill of another creature counts for nothing.
  let #(_, other) =
    one_step(
      state: started,
      rules:,
      message: driver.a_kill_of(creature: other_creature, from:),
    )
  assert frames_with(outs: other, id: records_id) == []
    as "a creature outside the target group does not count"
  // An abandon ends it with no result and no reward; the counts are kept by no one.
  let #(counting, _) = each_step(state: started, rules:, messages: [kill, kill])
  let #(_, gave_up) =
    one_step(state: counting, rules:, message: chosen(challenge, abandon))
  assert events_of(outs: gave_up) == [#(challenge, 3, 0)]
  assert frames_with(outs: gave_up, id: reward_track_id) == []
  // The time limit ends it with kind 4, no reward and one result; a second firing sends nothing.
  let timer = character_message.Timer(timer: character_message.ChallengeTimer)
  let #(timed, ended) =
    driver.steps_at(state: counting, rules:, ms: time_limit_ms, messages: [
      timer,
    ])
  assert events_of(outs: ended) == [#(challenge, 4, 0)]
    as "the time limit ends the challenge with kind 4"
  assert frames_with(outs: ended, id: reward_track_id) == []
    as "a challenge ended by time gives no reward"
  let #(_, twice) =
    driver.steps_at(state: timed, rules:, ms: time_limit_ms, messages: [timer])
  assert challenge_frames(outs: twice) == []
    as "a second firing of the timer sends nothing: one result"
}

/// The reward entry of the 0x07CD the outs hold: its points.
fn reward_points(outs outs: List(Out)) -> List(Int) {
  frames_with(outs:, id: reward_track_id)
  |> list.map(fn(frame) {
    let assert Ok(sent) = reward_track_update.decode(frame.body)
      as "a 0x07CD the server sent decodes"
    sent.entry.points
  })
}

/// The points of GameFormula 1268's first `tiers` integers: the first, second and third
/// integers are the points of the first, second and third tier (a marked guess, bezgelor's
/// reading).
fn formula_points(tables tables: table_store.Tables, tiers tiers: Int) -> Int {
  let assert Ok(formula) = game_formula.get(tables:, id: GameFormulaId(1268))
  list.take([formula.dataint0, formula.dataint01, formula.dataint02], tiers)
  |> int.sum
}

// An end sends the challenge's record first, with active 0 (0x14048ded0 clears the type's active
// slot only on a record with active 0; the 0xC6 cases 3, 4 and 5 end in 0x14048d7a0, which removes
// only the tracker), and 0x14048e2b0 cases 4 and 5 read the record's tiers achieved (word 0x20: 0
// plays the fail sound, else the completed sound and the tier name at the index of word 0x24).
pub fn a_challenge_that_ends_clears_the_clients_active_flag_with_a_record_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let #(entered, rules) = driver.a_player_in(tables:, level: 3, quests: [])
  let from = entered.unit.address
  let kill = driver.a_kill_of(creature: target_creature, from:)
  let #(started, _) =
    each_step(state: entered.character, rules:, messages: [
      driver.a_zone_changed(world_zone_id: restriction_zone, from:),
      chosen(challenge, activate),
    ])
  let #(counting, _) = each_step(state: started, rules:, messages: [kill, kill])
  let ends = [
    #("an abandon", chosen(challenge, abandon), 0, [#(challenge, 3, 0)]),
    #(
      "the time limit",
      character_message.Timer(timer: character_message.ChallengeTimer),
      time_limit_ms,
      [#(challenge, 4, 0)],
    ),
    #(
      "a leave of the area",
      driver.a_zone_changed(world_zone_id: start_zone, from:),
      0,
      [#(challenge, 5, 0), #(0, 13, 0)],
    ),
  ]
  list.each(ends, fn(end) {
    let #(name, message, ms, events) = end
    let #(after, outs) =
      driver.steps_at(state: counting, rules:, ms:, messages: [message])
    let assert [record] = records_of(outs:)
      as { name <> " sends the challenge's record" }
    assert #(record.challenge_id, record.active, record.tiers_achieved)
      == #(challenge, 0, 0)
      as {
        name
        <> " sends the record with active 0, which clears the client's active slot, and no tier"
      }
    assert events_of(outs:) == events as { name <> " sends its 0xC6 kind" }
    assert list.take(challenge_frames(outs:), 2) == [records_id, event_id]
      as { name <> " sends the record before the event" }
    assert frames_with(outs:, id: reward_track_id) == []
      as { name <> " with no tier reached gives no reward" }
    // The challenge can be started again from the log.
    let #(_, again) =
      driver.steps(state: after, rules:, messages: [
        driver.a_zone_changed(world_zone_id: restriction_zone, from:),
        chosen(challenge, activate),
      ])
    assert list.contains(challenge_frames(outs: again), event_id)
      as { name <> " leaves no challenge active: a start is answered" }
  })
}

pub fn a_challenge_ended_after_a_tier_by_time_or_by_leaving_shows_a_success_and_rewards_the_tiers_reached_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let #(entered, rules) = driver.a_player_in(tables:, level: 3, quests: [])
  let from = entered.unit.address
  let kill = driver.a_kill_of(creature: target_creature, from:)
  let #(started, _) =
    each_step(state: entered.character, rules:, messages: [
      driver.a_zone_changed(world_zone_id: restriction_zone, from:),
      chosen(challenge, activate),
    ])
  let timer = character_message.Timer(timer: character_message.ChallengeTimer)
  let leave = driver.a_zone_changed(world_zone_id: start_zone, from:)
  // The goals are 4, 9 and 16: four kills reach tier 1 and nine reach tier 2.
  list.each([#(4, 1), #(9, 2)], fn(case_) {
    let #(kills, tiers) = case_
    let #(counting, _) =
      each_step(state: started, rules:, messages: list.repeat(kill, kills))
    let #(_, by_time) =
      driver.steps_at(state: counting, rules:, ms: time_limit_ms, messages: [
        timer,
      ])
    let #(_, by_leaving) =
      driver.steps(state: counting, rules:, messages: [leave])
    list.each(
      [#("the time limit", by_time, 4), #("a leave", by_leaving, 5)],
      fn(end) {
        let #(name, outs, kind) = end
        let name = name <> " after " <> int.to_string(tiers) <> " tier(s)"
        let assert [record] = records_of(outs:)
          as { name <> " sends one record" }
        assert #(
            record.active,
            record.tiers_achieved,
            record.current_count,
            record.last_reward_tier,
            record.completion_count,
          )
          == #(0, tiers, kills, tiers - 1, 1)
          as {
            name
            <> ": the record shows the tiers reached, so the client plays the completed sound and names the tier at index "
            <> int.to_string(tiers - 1)
            <> " (0x14048e2b0 cases 4 and 5), and counts one completion"
          }
        assert list.take(events_of(outs:), 1) == [#(challenge, kind, 0)]
        assert list.take(challenge_frames(outs:), 3)
          == [records_id, event_id, reward_track_id]
          as { name <> ": the record, the end, then the reward track" }
        assert reward_points(outs:) == [formula_points(tables:, tiers:)]
          as {
            name
            <> " rewards the tiers reached, each tier's integer of GameFormula 1268"
          }
      },
    )
  })
}

pub fn a_challenge_choice_out_of_zone_over_its_limit_or_malformed_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let #(entered, rules) = driver.a_player_in(tables:, level: 3, quests: [])
  let from = entered.unit.address
  let silent = fn(outs) {
    challenge_frames(outs:) == []
    && !driver.breaks(outs:)
    && !driver.ends(outs:)
  }
  // Out of the zone: not listed where the player is, and not in the restriction zone.
  let #(_, outs) =
    driver.steps(state: entered.character, rules:, messages: [
      chosen(challenge, activate),
    ])
  assert silent(outs)
    as "a start of a challenge the player's zone does not list gets no frame, and the connection goes on"
  let #(in_parent, _) =
    driver.steps(state: entered.character, rules:, messages: [
      driver.a_zone_changed(world_zone_id: listing_zone, from:),
    ])
  let #(_, outs) =
    driver.steps(state: in_parent, rules:, messages: [
      chosen(challenge, activate),
    ])
  assert silent(outs)
    as "a start in zone 137, which lists the challenge but is not its restriction zone 141, gets no frame"
  // A challenge outside the first scope is never listed, so its start is refused.
  let #(listed, _) =
    driver.steps(state: entered.character, rules:, messages: [
      driver.a_zone_changed(world_zone_id: restriction_zone, from:),
    ])
  let #(_, outs) =
    driver.steps(state: listed, rules:, messages: [chosen(182, activate)])
  assert silent(outs)
    as "a start of challenge 182, of type 1 and so never listed, gets no frame"
  // Another challenge is active: zone 36 lists several first-scope challenges restricted to it.
  let #(in_zone_36, _) =
    driver.steps(state: entered.character, rules:, messages: [
      driver.a_zone_changed(world_zone_id: 36, from:),
    ])
  let assert [first, second, ..] =
    in_scope_in(tables:, zones: [36])
    |> list.filter(fn(id) {
      let assert Ok(row) = challenge_table.get(tables:, id: id.ChallengeId(id))
      row.world_zone_id_restriction == 36
    })
  let #(active, _) =
    driver.steps(state: in_zone_36, rules:, messages: [
      chosen(first, activate),
    ])
  let #(_, outs) =
    driver.steps(state: active, rules:, messages: [chosen(second, activate)])
  assert silent(outs)
    as "a start while another challenge is active gets no frame"
  // Over its limit: completionCount 1 and one kill for each tier.
  fixture_tables.changes(
    edits: [
      #("Challenge", challenge, [#("completionCount", Integer(1))]),
      #("ChallengeTier", 442, [#("count", Integer(1))]),
      #("ChallengeTier", 443, [#("count", Integer(1))]),
      #("ChallengeTier", 444, [#("count", Integer(1))]),
    ],
    body: fn(tables) {
      let #(entered, rules) = driver.a_player_in(tables:, level: 3, quests: [])
      let from = entered.unit.address
      let #(done, steps) =
        each_step(state: entered.character, rules:, messages: [
          driver.a_zone_changed(world_zone_id: restriction_zone, from:),
          chosen(challenge, activate),
          driver.a_kill_of(creature: target_creature, from:),
        ])
      let assert [_, _, last] = steps
      assert events_of(outs: last)
        == [#(challenge, 9, 0), #(challenge, 9, 1), #(challenge, 8, 2)]
        as "one kill reaches all three tiers of count 1: kind 9 for two, then kind 8"
      let #(_, outs) =
        driver.steps(state: done, rules:, messages: [
          chosen(challenge, activate),
        ])
      assert silent(outs)
        as "a challenge of completionCount 1 that was completed once is not started again"
    },
  )
  // Malformed: no row, a choice the server never gets.
  let malformed = fn(message) {
    let #(_, outs) = driver.steps(state: listed, rules:, messages: [message])
    driver.breaks(outs:) && challenge_frames(outs:) == []
  }
  assert malformed(chosen(16_000, activate))
    as "a challenge id with no row ends the connection"
  assert malformed(chosen(challenge, 3))
    as "a choice other than 1, 2, 14 and 15 ends the connection"
  // An answer to a share: the client's own AcceptSharedChallenge 0x140711ea0 and
  // RejectSharedChallenge 0x140711f10 send it for any nonzero id from Lua, whether or not a share
  // is pending and whether or not the id has a row, so the server gets no frame and keeps the
  // connection.
  list.each([challenge, 16_000], fn(id) {
    list.each([accept_share, reject_share], fn(answer) {
      let #(_, outs) =
        driver.steps(state: listed, rules:, messages: [chosen(id, answer)])
      assert silent(outs)
        as "an answer to a share the server never sent gets no frame, and the connection goes on"
    })
  })
  // The codec refuses a nonzero value, which the client never sends.
  let body =
    message_support.packed([#(14, challenge), #(5, activate), #(32, 1)])
  assert challenge_choice.decode(body)
    == Error(bit_stream.UnexpectedValue("value", 1))
    as "a choice with a nonzero value is bytes the client's own writer never makes"
  Nil
}
