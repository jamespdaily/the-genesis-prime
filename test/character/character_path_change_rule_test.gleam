//// How the character's rule takes the client's 0x06B2, the change of the active path in the
//// path window (`character_rule`, `path_window`), and how the store's answer ends it. Expected
//// values come from these places.
//// - `opcode.0x6b2`, `opcode.0x6b3` and the sender 0x14056f650: a refusal is one 0x06B3 with a
////   nonzero code (0x3F in combat, 1 for the active path, 0xA5 for a locked path, 0xA6 for a
////   running cooldown, 0xA4 when the flag asks for the fee and the tokens fall short), and a
////   saved change is 0x06B3(0). The fee is 10 tokens and the cooldown 1,800 seconds
////   (`path_window_test`).
//// - `opcode.0x6bc` and `0x14056e070`: the 0x06BC after a change names the new path, the mask
////   and the experience on each path as they were, and the days since the change (0.0 at the
////   moment of the change). The path log follows it, as at the world entry: 0x06B4, the new
////   path's episode in the zone (0x06B5) and 0x06BF.
//// - `opcode.0x967`: the new token total is a 0x0967 of type 9 with both bonus words 0.
//// - Marked guess: the saved change writes 0x06B3, then the 0x0967 of a paid change, then the
////   0x06BC and the path log (the client does not settle the order).
//// - The combat fact is the one the unit read in the step that forwarded the request, so two
////   requests are each decided by their own.
//// - A store answer that saved nothing, or a refusal of the database, ends the connection with
////   the state kept (`character_ask`), because no frame repairs a stale client.
//// - The character's own readers of its path follow a saved change in the same step
////   (`the_characters_own_readers_follow_the_new_path_after_a_change_test`): Prerequisite type 52
////   compares the player's path with its value (`Prerequisite.prerequisiteTypeId.52`,
////   `0x14049fd50`), and `!pathxp` adds to the column of the active path (`opcode.0x6bc`: the four
////   totals are in path order).

import character/world_entry_support
import genesis_prime/character/account_currency
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, Ask, Log}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/message as character_message
import genesis_prime/character/path_mission
import genesis_prime/character/path_window.{Change}
import genesis_prime/data/message/disconnect_reason
import genesis_prime/data/message/path_episode_progress
import genesis_prime/data/message/path_mission_progress.{PathMissionProgress}
import genesis_prime/data/table/id.{PrerequisiteId, Quest2Id}
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/data/table/quest2
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/player/after_save
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/unit/copy
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set
import map/map_support
import root/unit_take_support
import support/character_rule_driver_support as driver
import support/character_tables
import support/path_change_support as support
import support/path_unlock_support as unlock_support
import support/quest_request_support
import support/quest_support
import tools/owned_test

/// The experience the player holds on each of the four paths: four words that no change touches.
fn experience() -> store.PathExperience {
  store.PathExperience(soldier: 11, settler: 22, scientist: 33, explorer: 44)
}

/// The player's character as a player of `path` holding the paths of `mask`, `tokens` Service
/// Tokens (none: no token row) and `changed_at` as the time of its last change.
fn holding_of(
  player player: driver.Player,
  path path: Int,
  mask mask: Int,
  tokens tokens: Option(Int),
  changed_at changed_at: Option(Int),
) -> State {
  State(
    ..player.character,
    loaded: store.Character(..player.character.loaded, path:),
    unlocked_paths: mask,
    path_changed_at: changed_at,
    path_experience: experience(),
    account_currencies: account_currency.from_held(case tokens {
      Some(amount) -> [
        store.HeldAccountCurrency(
          account_currency_type_id: unlock_support.service_token,
          amount:,
        ),
      ]
      None -> []
    }),
  )
}

/// A medic of level 3 as a player of `path` holding the paths of `mask`, `tokens` Service
/// Tokens (none: no token row) and `changed_at` as the time of its last change.
fn holding(
  path path: Int,
  mask mask: Int,
  tokens tokens: Option(Int),
  changed_at changed_at: Option(Int),
) -> #(State, Rules) {
  let #(player, rules) = driver.a_medic_at(level: 3)
  #(holding_of(player:, path:, mask:, tokens:, changed_at:), rules)
}

fn change_request(
  state state: State,
  rules rules: Rules,
  change change: path_window.Change,
) -> store.Request {
  store.Items(store.ChangePath(
    account_id: rules.account_id,
    character_id: state.character_id,
    session_epoch: state.saves.session_epoch,
    held_path: change.held_path,
    path_after: change.path_after,
    unlocked_paths: change.unlocked_paths,
    held_changed_at: change.held_changed_at,
    changed_at_after: change.changed_at_after,
    account_currency_type_id: unlock_support.service_token,
    fee: change.fee,
    held: change.held,
    after: change.after,
  ))
}

/// The request for `path` at the clock of the entries, out of the fight unless `in_combat`.
fn requested(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  path path: Int,
  pays pays: Bool,
  in_combat in_combat: Bool,
) -> #(State, List(Out)) {
  support.requested(
    state:,
    rules:,
    now: support.after(later_ms: 0),
    seq:,
    path:,
    pays:,
    in_combat:,
    place: support.zone_of_episodes(),
  )
}

/// The path, the mask, the time and the tokens as they were.
fn assert_unchanged(
  after after: State,
  before before: State,
  why why: String,
) -> Nil {
  assert after.loaded.path == before.loaded.path
    as { why <> ": the path is as it was" }
  assert after.unlocked_paths == before.unlocked_paths
    as { why <> ": the mask is as it was" }
  assert after.path_changed_at == before.path_changed_at
    as { why <> ": the time of the last change is as it was" }
  assert unlock_support.tokens_of(state: after)
    == unlock_support.tokens_of(state: before)
    as { why <> ": the tokens are as they were" }
  assert after.asking == None as { why <> ": no ask is pending" }
}

pub fn a_path_change_sends_the_frames_the_decision_calls_for_and_asks_the_store_only_when_allowed_test() -> Nil {
  use <- owned_test.run(60_000)
  let entry = support.entry_time()
  // Each refusal is exactly one nonzero 0x06B3, no 0x0967, no 0x06BC and no ask, and the state
  // is as it was. The player is of path 3, holds paths 0, 2 and 3, and changed 1 ms ago in the
  // rows of a running cooldown.
  list.each(
    [
      #(3, False, True, None, Some(100), 0x3F, "in combat, with the same path"),
      #(1, False, True, None, Some(100), 0x3F, "in combat, with a locked path"),
      #(
        2,
        False,
        True,
        Some(entry - 1),
        Some(100),
        0x3F,
        "in combat, with a running cooldown",
      ),
      #(3, True, False, None, Some(100), 1, "out of combat, the active path"),
      #(1, True, False, None, Some(100), 0xA5, "out of combat, a locked path"),
      #(
        2,
        False,
        False,
        Some(entry - 1),
        Some(100),
        0xA6,
        "a running cooldown, the flag clear",
      ),
      #(
        2,
        True,
        False,
        Some(entry - 1),
        Some(9),
        0xA4,
        "a running cooldown, the flag set, 9 tokens",
      ),
      #(
        2,
        True,
        False,
        Some(entry - 1),
        None,
        0xA4,
        "a running cooldown, the flag set, no token row",
      ),
    ],
    fn(row) {
      let #(path, pays, in_combat, changed_at, tokens, code, why) = row
      let #(state, rules) = holding(path: 3, mask: 0b1101, tokens:, changed_at:)
      let #(after, outs) =
        requested(state:, rules:, seq: 4, path:, pays:, in_combat:)
      assert unlock_support.settled(outs:)
        == [#(4, [support.result_frame(result: code)])]
        as {
          why
          <> ": one 0x06B3 with the code settles the intent, with no 0x0967 and no 0x06BC"
        }
      assert driver.link_frames(outs:) == []
        as { why <> ": nothing else is written" }
      assert unlock_support.asked(outs:) == []
        as { why <> ": the store is not asked" }
      assert_unchanged(after:, before: state, why:)
    },
  )
  // A path from 4 to 7 is ignored: no frame, no ask, one log line.
  let #(state, rules) =
    holding(path: 3, mask: 0b1101, tokens: Some(100), changed_at: None)
  let #(ignored, outs) =
    requested(state:, rules:, seq: 1, path: 5, pays: False, in_combat: False)
  assert unlock_support.asked(outs:) == []
    as "a path above 3 does not ask the store"
  assert list.flat_map(unlock_support.settled(outs:), fn(one) { one.1 }) == []
    as "a path above 3 gets no frame"
  assert driver.logs(outs:) != [] as "a path above 3 is logged"
  assert_unchanged(after: ignored, before: state, why: "a path above 3")
  a_paid_change_asks_then_writes_the_frames_in_order()
  a_free_change_asks_with_no_fee_and_writes_no_total()
  an_unsaved_change_ends_the_connection_with_the_state_kept()
  two_requests_are_each_decided_on_their_own()
}

/// A change with the flag set inside the cooldown asks with the held values and the new ones,
/// sends nothing before the answer, and writes the frames of the table in order at the answer.
fn a_paid_change_asks_then_writes_the_frames_in_order() -> Nil {
  let entry = support.entry_time()
  let #(state, rules) =
    holding(
      path: 3,
      mask: 0b1101,
      tokens: Some(100),
      changed_at: Some(entry - 1_000_000),
    )
  let change =
    Change(
      held_path: 3,
      path_after: 2,
      unlocked_paths: 0b1101,
      held_changed_at: Some(entry - 1_000_000),
      changed_at_after: entry,
      fee: 10,
      held: 100,
      after: 90,
    )
  let #(asking, outs) =
    requested(state:, rules:, seq: 1, path: 2, pays: True, in_combat: False)
  assert unlock_support.asked(outs:)
    == [change_request(state:, rules:, change:)]
    as "the ask holds the account, the character, the epoch, the held values and the new ones"
  assert list.any(outs, fn(out) {
    case out {
      Ask(kind: character_ask.Changing(change: kind_change, seq: 1, place:), ..) ->
        kind_change == change && place == support.zone_of_episodes()
      _ -> False
    }
  })
    as "the ask's kind carries the change, the intent's number and the place"
  assert unlock_support.settled(outs:) == []
    as "nothing settles the intent before the answer"
  assert driver.link_frames(outs:) == []
    as "nothing is written before the answer"
  assert asking.unlocked_paths == state.unlocked_paths
    as "the mask is as it was before the answer"
  assert asking.asking != None as "the ask is pending until the answer"
  assert asking.loaded.path == 3 as "the path changes only at the answer"
  assert asking.path_changed_at == Some(entry - 1_000_000)
    as "the time changes only at the answer"
  assert unlock_support.tokens_of(state: asking) == 100
    as "the tokens change only at the answer"
  // The saved answer: 0x06B3(0), the new total, the 0x06BC of the new path, then the path log.
  let #(saved, outs) =
    unlock_support.answered_and_applied(
      state: asking,
      rules:,
      answer: store.CurrencySet(amount: 90),
    )
  let log =
    support.log_frames(
      state: saved,
      rules:,
      path: 2,
      place: support.zone_of_episodes(),
    )
  assert list.map(log, fn(frame) { frame.message_id })
    == [0x06B4, 0x06B5, 0x06BF]
    as "the zone has one episode of path 2: the clear, the episode and the current one"
  assert unlock_support.settled(outs:)
    == [
      #(
        1,
        list.flatten([
          [
            support.result_frame(result: 0),
            unlock_support.total_frame(total: 90),
            support.path_frame(
              path: 2,
              experience: experience(),
              mask: 0b1101,
              days: 0.0,
            ),
          ],
          log,
        ]),
      ),
    ]
    as "the saved change writes 0x06B3(0), 0x0967, 0x06BC with the new path and 0.0 days, then 0x06B4, 0x06B5 and 0x06BF"
  assert unlock_support.asked(outs:) == [] as "a saved change asks nothing more"
  assert saved.loaded.path == 2 as "the path is replaced"
  assert saved.path_changed_at == Some(entry) as "the time is replaced"
  assert saved.unlocked_paths == 0b1101 as "the mask is as it was"
  assert saved.path_experience == experience()
    as "the experience on each path is as it was"
  assert unlock_support.tokens_of(state: saved) == 90
    as "the snapshot holds the total the store saved"
  assert saved.asking == None as "the ask is over"
}

/// A change out of the cooldown asks with fee 0 and the held total twice, and the saved answer
/// has no 0x0967.
fn a_free_change_asks_with_no_fee_and_writes_no_total() -> Nil {
  let entry = support.entry_time()
  let #(state, rules) =
    holding(path: 3, mask: 0b1101, tokens: Some(100), changed_at: None)
  let change =
    Change(
      held_path: 3,
      path_after: 0,
      unlocked_paths: 0b1101,
      held_changed_at: None,
      changed_at_after: entry,
      fee: 0,
      held: 100,
      after: 100,
    )
  // The flag set after the cooldown ran out is free as well (marked guess).
  list.each([False, True], fn(pays) {
    let #(asking, outs) =
      requested(state:, rules:, seq: 2, path: 0, pays:, in_combat: False)
    assert unlock_support.asked(outs:)
      == [change_request(state:, rules:, change:)]
      as "a change with no cooldown asks with fee 0 and the held total as the total after"
    assert unlock_support.settled(outs:) == []
      as "nothing settles the intent before the answer"
    let #(saved, outs) =
      unlock_support.answered_and_applied(
        state: asking,
        rules:,
        answer: store.ItemsSaved,
      )
    assert unlock_support.settled(outs:)
      == [
        #(
          2,
          list.flatten([
            [
              support.result_frame(result: 0),
              support.path_frame(
                path: 0,
                experience: experience(),
                mask: 0b1101,
                days: 0.0,
              ),
            ],
            support.log_frames(
              state: saved,
              rules:,
              path: 0,
              place: support.zone_of_episodes(),
            ),
          ]),
        ),
      ]
      as "the saved free change writes 0x06B3(0) and the 0x06BC, and no 0x0967"
    assert saved.loaded.path == 0 as "the path is replaced"
    assert saved.path_changed_at == Some(entry) as "the time is replaced"
    assert unlock_support.tokens_of(state: saved) == 100
      as "the tokens are as they were"
  })
}

/// A store answer that saved nothing, a refusal of the database, or an answer of the other kind
/// than the change asked for ends the connection with the path, the time and the tokens kept and
/// tells the unit nothing. A free change (fee 0) saves its items only, and a paid change saves the
/// account's currency as well (`CurrencySet`), so the answer of one is not the answer of the other.
fn an_unsaved_change_ends_the_connection_with_the_state_kept() -> Nil {
  let entry = support.entry_time()
  let paid_at = Some(entry - 1_000_000)
  list.each(
    [
      #(
        None,
        False,
        store.ItemsNotSaved,
        "the held state or the login was not the saved one",
      ),
      #(
        None,
        False,
        store.SaveRefused(constraint: "c"),
        "a check of the database refused the value",
      ),
      #(
        None,
        False,
        store.CurrencySet(amount: 100),
        "a free change, answered with a total",
      ),
      #(
        paid_at,
        True,
        store.ItemsSaved,
        "a paid change, answered with items only",
      ),
    ],
    fn(row) {
      let #(changed_at, pays, answer, why) = row
      let #(state, rules) =
        holding(path: 3, mask: 0b1101, tokens: Some(100), changed_at:)
      let #(asking, _) =
        requested(state:, rules:, seq: 1, path: 2, pays:, in_combat: False)
      let #(after, outs) =
        unlock_support.answered(state: asking, rules:, answer:)
      assert driver.ends(outs:) as { why <> ": the connection ends" }
      assert unlock_support.settled(outs:) == []
        as { why <> ": no frame settles the intent" }
      assert driver.link_frames(outs:) == []
        as { why <> ": nothing is written" }
      assert unlock_support.copies_sent(outs:) == []
        as { why <> ": the unit is told nothing" }
      assert_unchanged(after:, before: state, why:)
    },
  )
}

/// Two requests in one read are each decided against the state and the combat fact of their
/// own.
fn two_requests_are_each_decided_on_their_own() -> Nil {
  let entry = support.entry_time()
  // The first change is saved, then a second request for the same path is the active path (1),
  // one for another path is a running cooldown (0xA6), and one made 1,800,000 ms later asks with
  // the new path and the time the first change saved.
  let #(state, rules) =
    holding(path: 3, mask: 0b1101, tokens: Some(100), changed_at: None)
  let #(asking, _) =
    requested(state:, rules:, seq: 1, path: 2, pays: False, in_combat: False)
  let #(saved, _) =
    unlock_support.answered_and_applied(
      state: asking,
      rules:,
      answer: store.ItemsSaved,
    )
  assert saved.loaded.path == 2
  let #(again, outs) =
    requested(
      state: saved,
      rules:,
      seq: 2,
      path: 2,
      pays: False,
      in_combat: False,
    )
  assert unlock_support.settled(outs:)
    == [#(2, [support.result_frame(result: 1)])]
    as "a click twice: the second finds the path active"
  assert unlock_support.asked(outs:) == []
  assert_unchanged(after: again, before: saved, why: "the same path twice")
  let #(cooling, outs) =
    requested(
      state: saved,
      rules:,
      seq: 3,
      path: 0,
      pays: False,
      in_combat: False,
    )
  assert unlock_support.settled(outs:)
    == [#(3, [support.result_frame(result: 0xA6)])]
    as "another path straight after: the cooldown runs"
  assert_unchanged(after: cooling, before: saved, why: "inside the cooldown")
  let #(_, outs) =
    support.requested(
      state: saved,
      rules:,
      now: support.after(later_ms: 1_800_000),
      seq: 4,
      path: 0,
      pays: False,
      in_combat: False,
      place: support.zone_of_episodes(),
    )
  assert unlock_support.asked(outs:)
    == [
      change_request(
        state: saved,
        rules:,
        change: Change(
          held_path: 2,
          path_after: 0,
          unlocked_paths: 0b1101,
          held_changed_at: Some(entry),
          changed_at_after: entry + 1_800_000,
          fee: 0,
          held: 100,
          after: 100,
        ),
      ),
    ]
    as "after 1,800,000 ms the ask holds the path and the time the first change saved"
  // Each request is decided by the combat fact forwarded with it: in a fight, then not, then in
  // a fight again.
  let #(state, rules) =
    holding(path: 3, mask: 0b1101, tokens: Some(100), changed_at: None)
  let #(fought, outs) =
    requested(state:, rules:, seq: 1, path: 2, pays: False, in_combat: True)
  assert unlock_support.settled(outs:)
    == [#(1, [support.result_frame(result: 0x3F)])]
    as "the first request met a fight"
  let #(asking, outs) =
    requested(
      state: fought,
      rules:,
      seq: 2,
      path: 2,
      pays: False,
      in_combat: False,
    )
  assert unlock_support.asked(outs:) != []
    as "the second request met no fight, whatever the first met"
  let #(saved, _) =
    unlock_support.answered_and_applied(
      state: asking,
      rules:,
      answer: store.ItemsSaved,
    )
  let #(_, outs) =
    requested(
      state: saved,
      rules:,
      seq: 3,
      path: 3,
      pays: False,
      in_combat: True,
    )
  assert unlock_support.settled(outs:)
    == [#(3, [support.result_frame(result: 0x3F)])]
    as "the third request met a fight, and the combat comes before the same path"
}

/// The player's character holding path 3, the paths 0, 2 and 3, 100 tokens and no change yet, and
/// the change to path 2 the store saved: the character after its answer, the outs of it and the
/// unit as it was.
fn saved_change_to_the_scientist() -> #(State, List(Out), driver.Player, Rules) {
  let #(player, rules) = driver.a_medic_at(level: 3)
  let state =
    holding_of(
      player:,
      path: 3,
      mask: 0b1101,
      tokens: Some(100),
      changed_at: None,
    )
  let #(asking, _) =
    requested(state:, rules:, seq: 1, path: 2, pays: False, in_combat: False)
  let #(saved, outs) =
    unlock_support.answered(state: asking, rules:, answer: store.ItemsSaved)
  #(saved, outs, player, rules)
}

pub fn a_cast_after_a_path_change_is_decided_against_the_new_path_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(saved, outs, player, rules) = saved_change_to_the_scientist()
  let gate = support.gate_of(path: 2)
  assert support.pressed_for(unit: player.unit, gate:) == [151]
    as "before the change the unit holds the path it entered on (3), which fails the path 2 gate"
  // The answer sends the unit the new path and holds the frames until the unit has taken it.
  assert unlock_support.settled(outs:) == []
    as "the frames wait for the unit, so the client's next frame cannot reach a unit on the old path"
  let assert [
    unit_message.Copy(revision: 1, change: copy.PathChanged(path: 2), ..) as message,
  ] = unlock_support.copies_sent(outs:)
    as "one copy of the new path, the first of its kind"
  let #(unit, unit_outs) =
    support.copy_taken(
      unit: player.unit,
      unit_settings: unit_take_support.the_unit_settings(),
      message:,
    )
  assert support.applied_by(outs: unit_outs) == [#(copy.PathKind, 1)]
    as "the unit answers the copy with Applied"
  assert support.pressed_for(unit:, gate:) == []
    as "a press after the copy is decided against the new path"
  // The character releases the frames at the unit's Applied, and not before.
  let #(_, released) = driver.applied_each(state: saved, rules:, outs:)
  let assert [#(1, [first, ..])] = unlock_support.settled(outs: released)
    as "the intent settles at Applied, with the frames of the change"
  assert first == support.result_frame(result: 0)
}

pub fn a_unit_that_ends_before_the_path_copy_leaves_the_saved_path_for_the_next_login_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(saved, outs, _, rules) = saved_change_to_the_scientist()
  assert unlock_support.settled(outs:) == []
    as "the frames wait for the copy's Applied"
  assert list.length(unlock_support.copies_sent(outs:)) == 1
    as "the copy is sent"
  assert saved.loaded.path == 2 as "the character holds the saved path"
  // The unit ends before it takes the copy: the character saves its place and leaves. The frames
  // are not released, and the copy is not settled by anything but the next login loading the path.
  let #(lost, lost_outs) =
    driver.steps(state: saved, rules:, messages: [
      character_message.UnitLost(from: saved.unit),
    ])
  assert unlock_support.settled(outs: lost_outs) == []
    as "a lost unit settles nothing"
  let assert [Log(level: LogWarning, ..), Ask(request: store.Move(..), kind:)] =
    lost_outs
    as "a warning, then the place is saved"
  assert kind
    == character_ask.SavingPlace(
      then: after_save.Leaving(notice: Some(disconnect_reason.LostUserServer)),
    )
  assert lost.loaded.path == 2 as "the path stays the saved one"
  // The other recovery: a new unit attaches, made with the revisions the character sent, and the
  // barrier releases what it held (`barrier.reattached`), not a login.
  let #(_, attached_outs) =
    character_rule.attached(
      state: State(..saved, unit: map_support.address(number: 100)),
    )
  assert list.map(unlock_support.settled(outs: attached_outs), fn(one) { one.0 })
    == [1]
    as "a new unit attached releases the held intent"
  // The next login, from the character the rule holds: that the store saved it is the proof of
  // `game_connection_path_change_store_test`. The unit starts on the saved path, at the
  // revision it starts every copy at.
  let #(_, next) =
    world_entry_support.entry(
      tables: character_tables.shared(),
      character: saved.loaded,
    )
  assert next.copies.path == 2 as "the next login loads the saved path"
  assert next.copies.revisions.path == 0
}

/// The Explorer quest the tables put behind a path: Quest2 4645, whose Prerequisite 2967 holds one
/// condition of type 52, the player's path equal to 3, and whose giver is Creature2 17035.
const explorer_quest = 4645

const explorer_quest_giver = 17_035

/// The quest the character must have completed before the explorer quest (`preq_quest0`).
const explorer_quest_before = 4639

/// The state after the player changed to `path` and the store saved it.
fn changed_to(state state: State, rules rules: Rules, path path: Int) -> State {
  let #(asking, _) =
    requested(state:, rules:, seq: 1, path:, pays: False, in_combat: False)
  let #(saved, _) =
    unlock_support.answered_and_applied(
      state: asking,
      rules:,
      answer: store.ItemsSaved,
    )
  assert saved.loaded.path == path as "the change was saved"
  saved
}

pub fn the_characters_own_readers_follow_the_new_path_after_a_change_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  // The rows: the quest's prerequisite is one condition of type 52 on the path 3.
  let assert Ok(quest) = quest2.get(tables:, id: Quest2Id(explorer_quest))
    as "the tables hold Quest2 4645"
  let assert Ok(row) =
    prerequisite_table.get(tables:, id: PrerequisiteId(quest.prerequisite_id))
    as "the quest's Prerequisite row is in the tables"
  let assert [#(52, _, _, 3)] = prerequisite.kept_conditions(row:)
    as "the quest's prerequisite is one condition of type 52 with the value 3 (the Explorer)"
  let #(player, rules) =
    driver.a_player_in(tables:, level: 20, quests: [
      quest_support.completed(quest_id: explorer_quest_before, at: 1),
    ])
  // The player holds the Explorer path (3) and the Scientist path (2).
  let explorer = State(..player.character, unlocked_paths: 0b1100)
  assert explorer.loaded.path == 3 as "the tests' character is an Explorer"
  let accepted = fn(state) {
    quest_request_support.accepts(
      state:,
      rules:,
      quest_id: explorer_quest,
      creature_id: explorer_quest_giver,
    )
  }
  assert accepted(explorer) == #(True, [])
    as "an Explorer is offered the quest behind the path 3"
  let scientist = changed_to(state: explorer, rules:, path: 2)
  assert quest_request_support.refused_by_the_prerequisite(accepted: accepted(
    scientist,
  ))
    as "after the change to the Scientist path the same quest is refused by check 12"
  // The reverse: a Scientist is refused, and the change to the Explorer path offers it.
  assert quest_request_support.refused_by_the_prerequisite(accepted: accepted(
    State(..explorer, loaded: store.Character(..explorer.loaded, path: 2)),
  ))
    as "a Scientist is refused the quest behind the path 3"
  assert accepted(changed_to(
      state: State(
        ..explorer,
        loaded: store.Character(..explorer.loaded, path: 2),
      ),
      rules:,
      path: 3,
    ))
    == #(True, [])
    as "after the change to the Explorer path the quest is offered"
  // `!pathxp` adds to the column of the active path: after the change to the Scientist path the
  // scientist column grows and the explorer column does not.
  let #(gained, _) =
    character_rule.step(
      state: scientist,
      rules:,
      now: support.after(later_ms: 0),
      message: character_message.PathExperienceAdd(amount: 100),
    )
  assert gained.path_experience.scientist
    == scientist.path_experience.scientist + 100
    as "the Scientist column holds the gain"
  assert gained.path_experience.explorer == scientist.path_experience.explorer
    as "the Explorer column is as it was"
  assert gained.path_experience.soldier == scientist.path_experience.soldier
  assert gained.path_experience.settler == scientist.path_experience.settler
}

pub fn a_path_change_sends_the_new_paths_stored_progress_test() -> Nil {
  use <- owned_test.run(60_000)
  // Episode 227 (World 1387, WorldZone 1304) is the Scientist's; the player holds a row for
  // its mission 1262 from the last time on that path.
  let #(state, rules) =
    holding(path: 3, mask: 0b1101, tokens: Some(100), changed_at: None)
  let state =
    State(
      ..state,
      path_book: path_mission.Book(
        rows: [
          store.HeldPathMission(
            path_mission_id: 1262,
            completed: True,
            objective_word: 4,
            state_word: 1,
          ),
        ],
        held: set.new(),
        current: None,
        owed: [],
      ),
    )
  let #(asking, _) =
    requested(state:, rules:, seq: 1, path: 2, pays: False, in_combat: False)
  let #(saved, outs) =
    unlock_support.answered_and_applied(
      state: asking,
      rules:,
      answer: store.ItemsSaved,
    )
  let assert [#(1, frames)] = unlock_support.settled(outs:)
    as "the change settles its one intent"
  let assert [body] =
    list.filter_map(frames, fn(frame) {
      case frame.message_id == 0x06B5 {
        True -> Ok(frame.body)
        False -> Error(Nil)
      }
    })
    as "the zone has one episode of path 2"
  let assert Ok(episode) = path_episode_progress.decode(body)
  let assert [first, ..rest] = episode.missions
  assert first
    == PathMissionProgress(
      path_mission_id: 1262,
      completed: 1,
      objective_word: 4,
      state_word: 1,
    )
    as "the mission goes out with its stored progress"
  assert list.all(rest, fn(mission) {
    mission.completed == 0
    && mission.objective_word == 0
    && mission.state_word == 0
  })
    as "the missions with no row go out empty"
  assert saved.path_book.held == set.from_list([227])
    as "the client holds the new path's episode"
}
