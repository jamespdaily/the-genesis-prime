//// The game connection's rule (`genesis_prime/connection/connection`), run as the
//// pure function it is: inputs in, new state and effects out, with the
//// client's messages built by `game_client`. These tests cover the camp.

import bots/game_client
import character/world_entry_support
import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/chat/custom_channels
import genesis_prime/character/guild/guild
import genesis_prime/connection/state.{Settings} as connection_state
import genesis_prime/data/table/id.{Spell4EffectsId, Spell4Id}
import genesis_prime/map/message.{Left} as map_message
import genesis_prime/platform/channels/channels_rule
import genesis_prime/platform/game_settings.{GameSettings}
import genesis_prime/platform/groups/groups_rule
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/socket/exchange.{AskStore, FromGame, FromStore} as _
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/platform/step/step.{
  CancelTimer, EndedBeforeAnswer, LogError, NotRunning, OwnEffect, StartTimer,
  TimerId, Unwatch, WatchId,
}
import genesis_prime/platform/store/store.{
  AccountId, CharacterLoaded, ForSelect, ForWorld, ListCharacters, Listed,
  Select,
}
import genesis_prime/shared/spell/lasting
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/unit/unit_casts
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/exchange.{FromMap}
import genesis_prime/unit/state as unit_state
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import support/character_support
import support/connection_rule_support as support
import support/game_connection_support
import support/unit_driver
import tools/owned_test
import unit/cast/cast_support

// ---- the camp ----
//
// Expected values come from the Client trace of the camp step and the facts it
// names: opcode.0xbf and opcode.0xc0 (the client's two camp messages, each
// inside 0x038C, 0xC0 sent at most once per camp and, for a Quit, at any time
// after the 0x92), opcode.0x92 and vector.opcode.0x92.body (the countdown, the
// cancel bit and the signature bonuses, 285 bytes),
// opcode.0x92.countdown_source and opcode.0x92.countdown_range (the length is
// the server's, under 60 s), lua.ExitWindow.OnPlayerCampCancel (a cancelling
// 0x92 is answered with another 0xBF 0, so the server sends none),
// opcode.0x594 and vector.opcode.0x594.body (the byte 01 is the bit set and
// reason 0), opcode.0x594.character_select (the client sends 0x7E0 only and the
// server answers it as at login), opcode.0x594.world_teardown (0x7EA and 0x549
// may follow) and opcode.0x262 (a unit id the client has seen is refused). The
// order of the save, the leave and 0x594, what each failure does and the
// shell's order for a close are the Design artifact's sequence and failure
// table.

/// The body of the 0x92 for a countdown with the cancel bit clear and every
/// bonus 0: the countdown in 32 bits, then 2248 zero bits (the cancel bit, the
/// 32-bit experience and elder points and the 34 amounts of 64 bits), which
/// pad the 2273 bits to the 285 bytes of vector.opcode.0x92.body.
fn countdown_body(countdown_ms: Int) -> BitArray {
  <<countdown_ms:size(32)-little, 0:size(2248)>>
}

// Kept: the host copies the game settings' camp countdown
// into the unit's rules (`connection_state`), which no rule test sees; the
// frame the countdown makes is pinned by link_rows_l1_test.
pub fn the_countdown_in_0x92_is_the_one_in_the_game_settings_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each([0, 1, 59_999], fn(countdown_ms) {
    let game =
      GameSettings(
        ..game_connection_support.settings().game,
        camp_countdown_ms: countdown_ms,
      )
    let fresh =
      game_connection_support.accepted(
        Settings(..game_connection_support.settings(), game:),
      ).0
    let #(state, _) =
      game_connection_support.entered_from(
        game_connection_support.in_select_from(fresh),
        game_connection_support.world_character(),
      )
    let #(_, taken) =
      game_connection_support.read(
        state,
        game_connection_support.camp_request_message(True),
      )
    let assert [Frame(message_id: 0x0092, body:)] =
      game_connection_support.heard(taken, game_connection_support.keyed())
    assert body == countdown_body(countdown_ms)
      as "opcode.0x92.countdown_range: the settings' time in ms, under 60 s, whatever it is"
  })
}

// Kept: the timers cancelled, the ask's deadline and the
// watch dropped around the camp's save, leave and 0x594 are the host's effects;
// the save, the leave and the 0x594 are pinned by character_rule_test
// the_leave_and_join_rows and link_rows_l1_test.
pub fn message_0xc0_cancels_the_save_timer_saves_the_place_asks_the_map_run_to_let_the_player_leave_then_writes_0x594_with_the_byte_01_in_that_order_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) = game_connection_support.saving_the_camp()
  assert support.effects_of(taken)
    == [
      OwnEffect(step.LeaveGroup(step.CharacterNamed("ab cd"))),
      OwnEffect(step.LeaveGroup(game_connection_support.zone_group(4961))),
      OwnEffect(step.LeaveGroup(step.RealmChannel(33))),
      OwnEffect(CancelTimer(TimerId(2))),
      OwnEffect(CancelTimer(TimerId(10))),
      OwnEffect(CancelTimer(TimerId(11))),
      OwnEffect(CancelTimer(TimerId(13))),
      OwnEffect(CancelTimer(TimerId(17))),
      OwnEffect(CancelTimer(connection_state.challenge_timer)),
      OwnEffect(CancelTimer(TimerId(18))),
      OwnEffect(CancelTimer(TimerId(23))),
      OwnEffect(CancelTimer(TimerId(25))),
      OwnEffect(CancelTimer(TimerId(27))),
      OwnEffect(CancelTimer(TimerId(28))),
      OwnEffect(CancelTimer(TimerId(30))),
      game_connection_support.groups_told(
        groups_rule.Absent(game_connection_support.groups_identity()),
      ),
      Unwatch(game_connection_support.groups_watch),
      game_connection_support.guilds_told(guilds_rule.Absent),
      Unwatch(guild.service_watch),
      game_connection_support.channels_told(
        number: 1,
        command: channels_rule.Absent,
      ),
      Unwatch(custom_channels.service_watch),
      OwnEffect(StartTimer(
        connection_state.report_deadline_timer(request: 1),
        game_connection_support.settings().ask_deadline_ms,
      )),
      OwnEffect(CancelTimer(connection_state.report_deadline_timer(request: 1))),
    ]
    as "the player leaves its chat groups, and the 60 s save timer, the quest reset timer, the quest deadline timer, the item expiry timer, the loot holder timer, the challenge timer, the who list's resend timer, the mail timer and the commodity exchange's timer are cancelled before the save, so none fires while the player leaves; the groups, guilds and channels services are told in that order that the character is gone and each watch is dropped; the pull of the unit's report starts its deadline, and the unit's report cancels it"
  assert game_connection_support.ask_request(taken)
    == game_connection_support.save_asked(
      1,
      game_connection_support.entry_place(),
    )
    as "the place is saved first"
  assert support.writes(taken) == []
  let #(state, taken) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: game_connection_support.place_saved(),
    )
  assert game_connection_support.ask_request(taken)
    == game_connection_support.leave_asked()
    as "then the map's run that took the player is asked to take it out"
  let assert Some(ask) = support.asked(taken)
  assert ask.deadline_ms == support.now_ms + 4000
    as "the settings' ask deadline from the time of the input"
  assert support.writes(taken) == []
    as "nothing is written before the leave is answered: the client can pick a character only after 0x594, so a play never meets a save still out"
  let #(_, taken) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: step.Answer(FromGame(FromMap(Left))),
    )
  assert game_connection_support.heard(taken, game_connection_support.keyed())
    == [Frame(message_id: 0x0594, body: <<1>>)]
    as "vector.opcode.0x594.body: the byte 01 is the bit set and reason 0, which returns to character select"
  assert support.asked(taken) == None && !support.stops(taken)
  assert list.first(support.effects_of(taken)) == Ok(Unwatch(WatchId(2)))
    as "the watch on the unit is dropped before 0x0594 is written: the unit has sent its last message"
  assert support.logs(taken) == []
}

// Kept: the watch and the save timer a play starts again, and
// the entry the host builds, are the host's; the map's new unit id is the
// map's.
pub fn after_a_camp_a_play_request_enters_the_world_again_as_a_new_unit_with_the_map_watched_and_the_save_timer_started_again_test() -> Nil {
  use <- owned_test.run(10_000)
  // The real map rule answers every ask: the first join, the leave, the second.
  let #(state, taken) = game_connection_support.joining()
  let #(map_state, joined) =
    game_connection_support.mapped(
      map_state: game_connection_support.map_with_four_players(),
      taken:,
    )
  let #(state, taken) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: step.Answer(FromGame(FromMap(joined))),
    )
  let first_unit = game_connection_support.player_in(taken).unit_id
  let #(state, _) =
    game_connection_support.read(
      state,
      game_connection_support.camp_request_message(True),
    )
  let #(state, taken) =
    game_connection_support.read(
      state,
      game_connection_support.camp_finished_message(),
    )
  let #(state, taken) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: game_connection_support.place_saved(),
    )
  let #(map_state, left) = game_connection_support.mapped(map_state:, taken:)
  assert left == Left as "the map took the player out"
  let #(state, taken) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: step.Answer(FromGame(FromMap(left))),
    )
  assert game_connection_support.written_ids(taken) == [0x0594]
  let #(state, taken) =
    game_connection_support.read(state, game_connection_support.select_start())
  let #(state, _) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: step.Answer(FromStore(ForSelect(Listed([], [])))),
    )
  let #(state, taken) = game_connection_support.playing_from(state, 42)
  let #(state, taken) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: step.Answer(
        FromStore(
          ForWorld(CharacterLoaded(
            game_connection_support.world_character(),
            character_support.epoch(1),
            None,
            None,
            world_entry_support.novice_items(
              character: game_connection_support.world_character(),
            ),
            [],
            [],
            [],
            action_sets: limited_action_set.rows(
              saved: limited_action_set.none(),
            ),
            reputations: [],
            schematics: [],
            reward_tracks: [],
            bind_point_id: 0,
            account_currencies: [],
            tradeskills: [],
            current_craft: None,
            hidden_centres: [],
            achievements: [],
            path_missions: [],
            path_rewards: [],
            titles: [],
            materials: [],
            daily_login: store.no_daily_login,
            taxi_nodes: [],
            generic_unlocks: [],
            account_items: [],
            account_entitlements: [],
            own_status: store.no_own_status,
            friendships: [],
            friend_cards: [],
            neighbours: [],
            residence: None,
            decor: [],
            rest_experience: 0,
            path_experience: character_support.no_path_experience,
            unlocked_paths: character_support.only_its_own_path(
              character: game_connection_support.world_character(),
            ),
            path_changed_at: None,
            saved_at_unix_ms: world_entry_support.saved_at_entry(),
            return_place: None,
            copy: None,
          )),
        ),
      ),
    )
  let #(_, joined_again) = game_connection_support.mapped(map_state:, taken:)
  let #(state, taken) =
    game_connection_support.answer(
      state:,
      taken:,
      outcome: step.Answer(FromGame(FromMap(joined_again))),
    )
  assert game_client.without_passive_cast(
      ids: game_connection_support.written_ids(taken),
    )
    == game_connection_support.entry_ids_with_no_tradeskill()
    as "the same messages as at the first entry"
  assert game_connection_support.player_in(taken).unit_id != first_unit
    && game_connection_support.player_in(taken).unit_id == 6
    as "opcode.0x262: the client refuses a unit id it has seen, so the play is a new unit: the map's next id after the five it gave"
  assert support.watches(taken)
    == [
      #(WatchId(2), step.Unit(game_connection_support.own_address_again())),
      #(game_connection_support.groups_watch, step.Groups),
      #(guild.service_watch, step.Guilds),
      #(custom_channels.service_watch, step.Channels),
    ]
    as "the new unit, the groups, guilds and channels services are watched, each under the same watch id the leave dropped"
  assert list.contains(
    support.effects_of(taken),
    OwnEffect(StartTimer(TimerId(2), 60_000)),
  )
    as "the save timer starts again"
  let #(_, taken) =
    game_connection_support.read(
      state,
      game_connection_support.camp_finished_message(),
    )
  assert list.length(support.logs_of(step: taken, level: LogError)) == 1
    as "the new life has no camp: a 0xC0 at once is refused"
}

// Kept: the watch on the map dropped when the leave finds no
// run is the host's effect; the leave's own outcomes are rows of
// character_rule_test the_leave_and_join_rows.
pub fn a_leave_answered_not_running_or_ended_before_its_answer_still_writes_0x594_and_returns_to_character_select_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each([NotRunning, EndedBeforeAnswer], fn(outcome) {
    let #(state, taken) = game_connection_support.leaving_the_map()
    let #(state, taken) =
      game_connection_support.answer(state:, taken:, outcome:)
    assert game_connection_support.written_ids(taken) == [0x0594]
      as "the map run that held the player is gone, and its player with it: the leave is done"
    assert list.contains(support.effects_of(taken), Unwatch(WatchId(2)))
      as "the watch on the map is dropped, with an end already queued behind the ask"
    assert !support.stops(taken)
    let #(_, taken) =
      game_connection_support.read(
        state,
        game_connection_support.select_start(),
      )
    assert game_connection_support.ask_request(taken)
      == AskStore(Select(ListCharacters(AccountId(7))))
      as "the client is in character select: its 0x07E0 asks the store"
  })
}

// Kept: the order of the host's effects
// (`effects.world_left`) ahead of the save's ask.
/// A camp of a player whose casts hold a modifier and a view on the Beast 40 (life 3): the
/// connection tells the creature each end through the map, in the step that starts the save
/// and so ahead of the save's ask and of the `Leave` ask that follows it (the camp's own
/// order, `effects.world_left`), because a creature hears about a player from the map alone
/// and the map takes the connection's tells in its order. A control the casts landed is not
/// the connection's to end at a camp: it tells no `ControlsEnd`, and the control stands until
/// its own timer. The test guards the camp's order: it fails when the camp's ends leave
/// `effects.world_left`.
pub fn a_camp_tells_the_creatures_the_ends_of_its_holdings_in_the_step_that_starts_its_save_before_any_ask_test() -> Nil {
  use <- owned_test.run(10_000)
  let source = unit_properties.Source(cast_id: 6, effect_id: Spell4EffectsId(1))
  // A cast of the player's that landed a state on the Beast 40 (life 3), held until 9000.
  let stunning =
    cast_state.Lingering(
      spell: cast_support.exempt(),
      root: Spell4Id(7),
      started_ms: 100,
      primary_target: 40,
      nodes: dict.from_list([
        #(
          40,
          lasting.Node(
            unit_id: 40,
            count: 1,
            life: lasting.EndsAt(ms: 9000),
            effects: [],
            armed_ms: 100,
            held_until_ms: Some(lasts.EndsAtMs(ms: 9000)),
            struck: Some(lasting.StruckCreature(life: 3)),
          ),
        ),
      ]),
      ticking: dict.new(),
      handed_down: None,
      named_creature: None,
      fired: False,
      placed: None,
    )
  let holding = fn(entered: unit_state.State) {
    unit_state.State(
      ..entered,
      cast: cast_state.State(
        ..entered.cast,
        lingering: dict.from_list([#(7, stunning)]),
        creature_told: dict.from_list([
          #(
            #(5, 40),
            cast_state.Told(
              life: 3,
              target: unit_casts.ViewTarget(unit_id: 40, count: 1, effects: []),
            ),
          ),
        ]),
        on_units: dict.from_list([
          #(source.cast_id, [
            cast_state.HeldOnCreature(creature: cast_state.OnCreature(
              unit_id: 40,
              life: 3,
              source:,
            )),
          ]),
        ]),
      ),
    )
  }
  let playing =
    unit_driver.with_unit(
      state: game_connection_support.in_world(),
      change: holding,
    )
  let #(camping, _) =
    game_connection_support.read(
      state: playing,
      bytes: game_connection_support.camp_request_message(True),
    )
  let #(_, taken) =
    game_connection_support.read(
      state: camping,
      bytes: game_connection_support.camp_finished_message(),
    )
  let assert Some(ask) = support.asked(taken)
    as "the camp's step ends in the save's ask"
  let tells = game_connection_support.creature_tells(taken)
  assert !list.any(tells, fn(tell) {
    case tell.2 {
      map_message.ControlsEnd(..) -> True
      _ -> False
    }
  })
    as "the camp tells no end of a control: it stands until its own timer"
  assert tells == [#(40, 3, map_message.ModifierEnds(source:))]
    as "the modifier's end is an effect of the step that asks for the save, which the shell carries out before the ask; the planted node lists no effect with a life, so the unit's first input (the camp's request) already ended the ledger's view, and the view's end at a camp is the row of a real cast in `game_connection_lasting_test` (a camp's end tells the Beast the view ended, before the save is asked)"
  let assert AskStore(store.Move(store.SavePlace(..))) = ask.request
    as "the ask the step ends in is the place's save, the first of the camp's asks"
  Nil
}
