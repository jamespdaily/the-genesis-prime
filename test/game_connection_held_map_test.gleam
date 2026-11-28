//// What the game connection does with a message a map sends it (a kill's credit, a
//// creature's strike) or a timer that fires (the save, quest reset and quest deadline
//// timers) while the connection waits on the store, in a buy, a sale, a turn-in, an
//// item move, a summon or the periodic place save (`genesis_prime/game/connection`),
//// and what a firing does while the player leaves the map. Expected values come from
//// these places.
//// - The stay rule of `experience_flow_test`: a credit told for a stay other than the
////   connection's current one is dropped.
//// - The frames of a buy, a sale and a turn-in are the ones their own tests state
////   (`interaction_test`, `game_connection_quest_turn_in_test`); the kill's frames are
////   `game_connection_objective_test`'s: `opcode.0x1ac` the experience, then
////   `opcode.0x361` the objective's progress and `opcode.0x35c` the quest's state.
//// - A level 1 Engineer's health is 736 and its shield 450; the Beast's 12 Physical
////   strike takes the shield to 448 and the health to 735
////   (`game_connection_fight_test`).
//// - Failure table: a connection whose ask is not answered in time ends with
////   `opcode.0x36a` reason 8 and holds nothing more to take.
//// - The timers: the save timer is 60,000 ms (`movement.save_period_ms`); quest 1872 with
////   a time limit of 60,000 ms entered at 1,000 ms is due at 61,000 ms, and its botch is
////   0x35C {quest 1872, state 4, objective 0} (`game_connection_quest_deadline_test`); the
////   reset of Monday 2025-04-28 10:00 UTC is 0x362 with time 1,745,834,400 and the daily
////   bit (`game_connection_quest_log_test`). A timer that fires in a status outside the
////   world still ends the connection with an error line (`game_connection_save_test`).

import character_tables
import client_tables
import connection_rule_support as support
import departures_support
import experience_support
import fixture_tables
import game_client
import game_connection_dev_command_support as dev_support
import game_connection_support as connection_support
import genesis_prime/account_session.{Claimed}
import genesis_prime/client_connection.{
  type Answer, type Message, type Request, FromMap, FromSessions, FromStore,
  SentByKill,
}
import genesis_prime/game/connection as game_connection
import genesis_prime/game/connection/state as connection_state
import genesis_prime/game/departures
import genesis_prime/map/message.{Join, Left} as map_message
import genesis_prime/message/bit_stream
import genesis_prime/message/client_control_granted.{ClientControlGranted}
import genesis_prime/message/currency_changed.{CurrencyChanged}
import genesis_prime/message/currency_gained.{CurrencyGained}
import genesis_prime/message/disconnect_reason.{LostUserServer}
import genesis_prime/message/enter_world
import genesis_prime/message/experience_gained.{
  type ExperienceGained, ExperienceGained,
}
import genesis_prime/message/float32
import genesis_prime/message/item_place
import genesis_prime/message/movement_rotation.{MovementRotation}
import genesis_prime/message/player_health.{PlayerHealth}
import genesis_prime/message/quest_accept.{QuestAccept}
import genesis_prime/message/quest_periodic_reset.{QuestPeriodicReset}
import genesis_prime/message/quest_state.{QuestState}
import genesis_prime/message/relayed_movement
import genesis_prime/message/send_chat_line.{SendChatLine}
import genesis_prime/message/unit_position_command.{UnitPositionCommand}
import genesis_prime/shared/effect_kind
import genesis_prime/shared/heal_parts.{Split}
import genesis_prime/shared/kill_credit.{Credit}
import genesis_prime/shared/player_change
import genesis_prime/shared/proc_event
import genesis_prime/shared/spell_plan
import genesis_prime/shared/strike_tell.{HealsLanded, PlayerAnswered}
import genesis_prime/shared/unit_casts
import genesis_prime/shared/unit_news
import genesis_prime/shared/unit_properties
import genesis_prime/step.{
  type ConnectionEvent, type Event, OwnEffect, OwnEvent, StartTimer, TimerFired,
  TimerId, WatchEnded, WatchId,
}
import genesis_prime/store.{HeldItem, ItemsSaved, NewStack}
import genesis_prime/table/id.{
  Creature2Id, Faction2Id, Item2Id, Spell4BaseId, Spell4EffectsId, Spell4Id,
  UnitProperty2Id,
}
import genesis_prime/world_map/map_id.{MapId}
import genesis_prime/world_map/unit_address.{type UnitAddress}
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import map_support
import owned_test
import planted_table.{Integer}
import quest_support
import quest_turn_in_support
import quest_walker_support
import unitest
import vendor_support

const beast = 73_464

/// The credit of the Beast (Creature2 73464, level 1, no faction) as unit `unit_id`,
/// told to the unit `address`.
fn kill_of(
  unit_id unit_id: Int,
  address address: UnitAddress,
) -> Event(ConnectionEvent(Message, Answer)) {
  connection_support.for_unit(
    address:,
    sent: SentByKill(Credit(
      unit_id:,
      creature_id: Creature2Id(beast),
      faction_id: Faction2Id(0),
      level: 1,
    )),
  )
}

/// The units the 0x1ac frames of a step name as the source of the experience, in order.
fn kill_sources(taken taken: step.ConnectionStep(Request)) -> List(Int) {
  list.map(experience_support.gains(taken:), fn(gained) {
    gained.source_unit_id
  })
}

/// The client's 0x035D for quest `quest_id` and no reward choice.
fn turn_in_of(quest_id quest_id: Int) -> BitArray {
  connection_support.world_message(
    message_id: 0x035D,
    body: quest_turn_in_support.body(scene: quest_turn_in_support.scene(
      quest_id:,
    )),
  )
}

/// Dorian Walker (Creature2 74812), friendly and in reach of the player, with his
/// window open.
fn at_the_vendor(state state: game_connection.State) -> game_connection.State {
  vendor_support.at_the_vendor(state:)
}

/// The player holds 5 of Item2 20791 (guid 500) and 100 credits at Dorian Walker, and
/// sells 2: the connection waits on the store.
fn selling() -> #(game_connection.State, step.ConnectionStep(Request)) {
  connection_support.sale_requested(
    state: at_the_vendor(
      state: connection_support.in_world_stocking_holding(
        vendors: vendor_support.stocking(creature_ids: [74_812]),
        credits: 100,
        items: [
          HeldItem(
            item_guid: 500,
            item2_id: Item2Id(20_791),
            location: 1,
            bag_index: 0,
            stack_count: 5,
            words: store.ItemWords(
              random_stats: 0,
              charges: 0,
              item_flags: 0,
              expires_at_unix_ms: None,
            ),
          ),
        ],
      ),
    ),
    place: item_place.ItemPlace(location: 1, bag_index: 0),
    quantity: 2,
  )
}

/// The store's answer to the sale: 102 credits are held, the 2 items sold.
fn sale_saved() -> step.Outcome(Answer) {
  step.Answer(
    FromStore(
      store.ForItems(
        store.Sold(amount: 102, words: [
          store.SoldWord(
            item_guid: 500,
            words: store.ItemWords(
              random_stats: 0,
              charges: 0,
              item_flags: 0,
              expires_at_unix_ms: None,
            ),
          ),
        ]),
      ),
    ),
  )
}

/// The frames of the sale's answer (`interaction_test`).
const sale_frames = [0x0919, 0x00DD, 0x017F, 0x00BA]

/// A connection with quest 1857 accepted, whose objective (type 2, count 1) names the
/// Beast, with 100 credits and no items, `then` given it in the world.
fn with_the_beast_quest(then then: fn(game_connection.State) -> Nil) -> Nil {
  use tables <- fixture_tables.changed(table: "QuestObjective", id: 1961, with: [
    #("data", Integer(beast)),
  ])
  let fresh =
    connection_support.accepted(
      connection_state.Settings(
        ..connection_support.settings(),
        tables:,
        vendors: vendor_support.stocking(creature_ids: [74_812]),
      ),
    ).0
  then(
    connection_support.entered_stocking_with_quests(
      in_character_select: connection_support.in_select_from(fresh),
      credits: 100,
      items: [],
      quests: [quest_support.accepted(quest_id: 1857, progress: [0])],
    ),
  )
}

/// That connection buys Item2 14838 at Dorian Walker for 67 of its 100 credits: the
/// connection waits on the store.
fn buying(
  then then: fn(game_connection.State, step.ConnectionStep(Request)) -> Nil,
) -> Nil {
  use state <- with_the_beast_quest
  let #(state, taken) =
    connection_support.purchase_requested(
      state: at_the_vendor(state:),
      unique_id: 2,
      quantity: 1,
    )
  then(state, taken)
}

/// The store's answer to the buy: 33 credits are held, the stack of Item2 14838 made.
fn buy_saved() -> step.Outcome(Answer) {
  step.Answer(
    FromStore(
      store.ForItems(
        store.Bought(amount: 33, made: [
          HeldItem(
            item_guid: 900,
            item2_id: Item2Id(14_838),
            location: 1,
            bag_index: 0,
            stack_count: 1,
            words: store.ItemWords(
              random_stats: 0,
              charges: 0,
              item_flags: 0,
              expires_at_unix_ms: None,
            ),
          ),
        ]),
      ),
    ),
  )
}

pub fn a_kill_during_a_buy_counts_once_the_buy_is_answered_test() -> Nil {
  use <- owned_test.run(10_000)
  use state, taken <- buying
  let #(state, held) =
    connection_support.feed(
      state:,
      event: kill_of(
        unit_id: experience_support.creature_unit_id,
        address: connection_support.own_address(),
      ),
    )
  assert connection_support.written_ids(held) == []
    as "nothing is written before the store has saved the buy"
  let #(_, answered) =
    connection_support.answer(state:, taken:, outcome: buy_saved())
  let ids = connection_support.written_ids(answered)
  assert list.drop_while(ids, fn(id) { id != 0x0111 })
    == [0x0111, 0x01AC, 0x0361, 0x035C]
    as "the buy's own frames, then the kill's: the experience, then objective 0 of quest 1857 at 1 of 1 and the quest Achieved"
  assert kill_sources(taken: answered) == [experience_support.creature_unit_id]
    as "one experience, for the unit that was killed"
}

pub fn a_creature_strike_during_a_turn_in_is_taken_after_the_answer_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 5859 gives Item2 81917 and 29661, 152 experience (level 1 stays) and 145 credits.
  use tables <- quest_turn_in_support.with_changes(changes: [
    quest_turn_in_support.receiving(5859),
  ])
  let state =
    quest_walker_support.in_world_with_walker(tables:, quests: [
      quest_turn_in_support.achieved(quest_id: 5859),
    ])
  let #(state, taken) =
    connection_support.read(state:, bytes: turn_in_of(quest_id: 5859))
  let assert client_connection.AskStore(store.Items(store.TurnInQuest(
    placed:,
    ..,
  ))) = connection_support.ask_request(taken)
    as "the accepted turn-in is the store's ask"
  let #(state, held) =
    connection_support.feed(
      state:,
      event: connection_support.a_beast_strike(connection_support.own_unit_id),
    )
  assert connection_support.written_ids(held) == []
    as "the strike is not taken before the store has answered"
  let made =
    list.index_map(placed, fn(one, index) {
      let assert [
        NewStack(
          location:,
          bag_index:,
          stack_count:,
          words: store.ItemWords(
            random_stats: 0,
            charges:,
            item_flags: 0,
            expires_at_unix_ms: None,
          ),
        ),
      ] = one.make
        as "one stack of each"
      HeldItem(
        item_guid: 900 + index,
        item2_id: one.item2_id,
        location:,
        bag_index:,
        stack_count:,
        words: store.ItemWords(
          random_stats: 0,
          charges:,
          item_flags: 0,
          expires_at_unix_ms: None,
        ),
      )
    })
  let #(_, answered) =
    connection_support.answer(
      state:,
      taken:,
      outcome: step.Answer(
        FromStore(store.ForItems(store.TurnedIn(credits: 145, made:))),
      ),
    )
  assert connection_support.written_ids(answered)
    == [0x0111, 0x0111, 0x01AC, 0x0919, 0x00DD, 0x035C, 0x0938, 0x092F]
    as "the turn-in's frames, the quest's state last, then the strike's: the shield and the health"
  let frames = connection_support.written(taken: answered)
  let assert Ok(health) = list.last(frames)
  assert player_health.decode(health.body)
    == Ok(PlayerHealth(
      unit_id: connection_support.own_unit_id,
      health: 735,
      reason_mask: 0,
    ))
    as "the player's health falls from 736 by the 1 the strike takes after its shield"
}

/// What caster `from` tells the player of Spell4Effects 203798's modifier on property 161
/// (multiplier 0.86f, `table_rows -- Spell4Effects 203798`), or the end of it.
fn a_change_told(
  from from: Int,
  ends ends: Bool,
) -> step.Event(
  step.ConnectionEvent(client_connection.Message, client_connection.Answer),
) {
  let source =
    unit_properties.Source(cast_id: 100, effect_id: Spell4EffectsId(203_798))
  let assert Ok(multiplier) = float32.of_column(1_062_836_634)
    as "dataBits02 of row 203798 is a finite float"
  connection_support.for_unit(
    address: connection_support.own_address(),
    sent: client_connection.SentByPlayer(
      tell: client_connection.Change(case ends {
        True ->
          player_change.PlayerChangeEnds(
            from: map_support.address(number: from),
            source:,
          )
        False ->
          player_change.PlayerChangeStarts(
            from: map_support.address(number: from),
            source:,
            change: player_change.Applies(
              player_change.Property(unit_properties.Change(
                property: UnitProperty2Id(161),
                mode: 3,
                multiplier:,
                flat: 0.0,
                per_level: 0.0,
              )),
            ),
            sight: player_change.EndsWhenUnseen,
            spell4_id: Spell4Id(54_806),
            effect: unit_casts.HeldEffect(
              effect_id: source.effect_id,
              starts_ms: 0,
              ends: unit_casts.EndsAt(ms: 10_000),
            ),
          )
      }),
    ),
  )
}

pub fn map_messages_held_while_the_store_works_are_taken_in_arrival_order_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) = selling()
  let #(state, _) =
    connection_support.feed(
      state:,
      event: kill_of(unit_id: 8, address: connection_support.own_address()),
    )
  let #(state, _) =
    connection_support.feed(
      state:,
      event: kill_of(unit_id: 7, address: connection_support.own_address()),
    )
  let #(state, _) =
    connection_support.feed(
      state:,
      event: connection_support.a_beast_strike(connection_support.own_unit_id),
    )
  let #(state, held) =
    connection_support.feed(
      state:,
      event: connection_support.for_unit(
        address: connection_support.own_address(),
        sent: connection_support.a_player_strike(
          from: 3,
          cast_id: 100,
          outgoing: 1.0,
          heals: [#(effect_kind.Shield, 10), #(effect_kind.Health, 40)],
        ),
      ),
    )
  assert connection_support.player_answers(held) == []
    as "a heal another player told is held with the rest: it is not applied nor answered before the store has answered"
  // Caster 3 comes into sight, tells a change and ends it, all while the store works.
  let #(state, held_change) =
    list.fold(
      [
        connection_support.sent_by_the_map(map_message.SeenBy(
          by: connection_support.viewer_address(3),
          unit_id: connection_support.viewer_unit_id(3),
          generation: connection_support.viewer_sight(3),
        )),
        a_change_told(from: 3, ends: False),
        a_change_told(from: 3, ends: True),
      ],
      #(state, []),
      fn(so_far, event) {
        let #(state, taken) = so_far
        let #(state, one) = connection_support.feed(state:, event:)
        #(state, list.append(taken, [one]))
      },
    )
  assert list.all(held_change, fn(taken) {
    connection_support.written_ids(taken) == []
  })
    as "a change another player told is held with the rest: nothing is written before the store has answered"
  let #(_, answered) =
    connection_support.answer(state:, taken:, outcome: sale_saved())
  assert connection_support.written_ids(answered)
    == list.append(sale_frames, [
      0x01AC,
      0x01AC,
      0x0938,
      0x092F,
      0x0938,
      0x092F,
      0x093A,
      0x093A,
    ])
    as "the sale's frames, then one experience for each kill, the Beast's strike (shield, health), the heal's (shield, health), and last the held change's start and its end (a 0x93a each: the player ends holding nothing)"
  assert kill_sources(taken: answered) == [8, 7]
    as "the kill of unit 8 came first, so its experience is written first"
  let assert [#(3, PlayerAnswered(outcome: HealsLanded(heals:), ..))] =
    connection_support.player_answers(answered)
    as "the heal is answered once, to its caster, when taken"
  assert list.map(heals, fn(heal) { heal.split })
    == [
      Split(amount: 10, shield: 2, health: 0, overheal: 8),
      Split(amount: 40, shield: 0, health: 1, overheal: 39),
    ]
    as "taken after the Beast's strike, so on the 448 shield and 735 health it left"
}

pub fn a_held_message_for_another_stay_is_dropped_when_taken_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) = selling()
  let #(state, _) =
    connection_support.feed(
      state:,
      event: kill_of(unit_id: 8, address: connection_support.viewer_address(2)),
    )
  let #(state, _) =
    connection_support.feed(
      state:,
      event: kill_of(unit_id: 7, address: connection_support.own_address()),
    )
  let #(_, answered) =
    connection_support.answer(state:, taken:, outcome: sale_saved())
  assert kill_sources(taken: answered) == [7]
    as "the kill told for another stay of the player counts for nothing, the one of the present stay does"
  // An ally's event reaches a caster that holds a Proc row on that ally by the same fence: the
  // Spellslinger's Healing Salve holds row 86457 on the ally, unit 9 of connection 3.
  use <- unitest.guard(client_tables.present())
  let #(caster, _) =
    connection_support.spellslinger_holding_a_salve_on_the_ally()
  let blow_for = fn(address) {
    connection_support.for_unit(
      address:,
      sent: client_connection.SentByPlayer(
        tell: client_connection.Event(
          event: strike_tell.PlayerEvent(unit_id: 9, events: [
            proc_event.Event(
              trigger: spell_plan.TakesDamage,
              other_unit: Some(31),
              spell: Some(proc_event.EventSpell(
                spell4_id: Spell4Id(5649),
                spell4_base_id: Spell4BaseId(4947),
                groups: [],
                school: 1,
              )),
              holder: None,
            ),
          ]),
        ),
      ),
    )
  }
  let #(_, taken) =
    connection_support.at(
      state: caster,
      ms: 4000,
      event: blow_for(connection_support.own_address()),
    )
  assert connection_support.started_spells(frames: connection_support.written(
      taken:,
    ))
    == [39_127]
    as "the event for the caster's stay fires the row: Healing Salve's heal 39127 starts"
  let #(_, taken) =
    connection_support.at(
      state: caster,
      ms: 4000,
      event: blow_for(connection_support.viewer_address(2)),
    )
  assert connection_support.written_ids(taken) == []
    as "the event for another stay of the caster is dropped: the row fires nothing and nothing is written"
  let #(_, taken) =
    connection_support.at(
      state: connection_support.in_select(),
      ms: 4000,
      event: blow_for(connection_support.own_address()),
    )
  assert connection_support.written_ids(taken) == []
    as "an event that arrives while the caster is not in the world is dropped"
}

pub fn a_connection_that_ends_while_holding_map_messages_takes_none_test() -> Nil {
  use <- owned_test.run(10_000)
  let state =
    quest_walker_support.in_world_with_walker(
      tables: character_tables.shared(),
      quests: [quest_turn_in_support.achieved(quest_id: 10_520)],
    )
  let #(state, taken) =
    connection_support.read(state:, bytes: turn_in_of(quest_id: 10_520))
  let #(state, _) =
    connection_support.feed(
      state:,
      event: kill_of(unit_id: 7, address: connection_support.own_address()),
    )
  let #(state, _) =
    connection_support.feed(
      state:,
      event: connection_support.a_beast_strike(connection_support.own_unit_id),
    )
  let #(_, answered) =
    connection_support.answer(state:, taken:, outcome: step.NoAnswerInTime)
  assert list.length(support.logs_of(step: answered, level: step.LogError)) == 1
    as "a turn-in whose outcome is unknown is an error line"
  assert connection_support.written_ids(answered) == [0x036A]
    as "no frame but the disconnect notice: nothing held is taken"
  assert support.asked(answered) == None
    as "no save follows: the turn-in's own may still commit"
  assert connection_support.disconnect(answered, connection_support.keyed())
    == LostUserServer
    as "0x036A reason 8"
}

pub fn a_kill_during_the_periodic_save_counts_once_the_save_is_answered_test() -> Nil {
  use <- owned_test.run(10_000)
  use state <- with_the_beast_quest
  let #(state, taken) =
    connection_support.feed(
      state:,
      event: step.OwnEvent(step.TimerFired(connection_state.save_timer)),
    )
  let assert client_connection.AskStore(store.Move(store.SavePlace(..))) =
    connection_support.ask_request(taken)
    as "the save timer asks the store to save the place"
  let #(state, held) =
    connection_support.feed(
      state:,
      event: kill_of(
        unit_id: experience_support.creature_unit_id,
        address: connection_support.own_address(),
      ),
    )
  assert connection_support.written_ids(held) == []
    as "nothing is written before the store has saved the place"
  let #(_, answered) =
    connection_support.answer(
      state:,
      taken:,
      outcome: connection_support.place_saved(),
    )
  assert connection_support.written_ids(answered) == [0x01AC, 0x0361, 0x035C]
    as "the kill's experience, then objective 0 of quest 1857 at 1 of 1 and the quest Achieved"
  assert kill_sources(taken: answered) == [experience_support.creature_unit_id]
    as "one experience, for the unit that was killed"
}

pub fn a_held_kill_that_achieves_a_quest_leaves_the_next_held_message_for_the_completion_answer_test() -> Nil {
  use <- owned_test.run(10_000)
  // Quest 1857 (no creature receives it) is Achieved by the kill of unit 7, held during the
  // buy; the kill of unit 8 is held behind it. The server completes the quest right after
  // the first kill is taken, so the second waits for the completion's answer.
  use state, taken <- buying
  let #(state, _) =
    connection_support.feed(
      state:,
      event: kill_of(
        unit_id: experience_support.creature_unit_id,
        address: connection_support.own_address(),
      ),
    )
  let #(state, _) =
    connection_support.feed(
      state:,
      event: kill_of(unit_id: 8, address: connection_support.own_address()),
    )
  let #(state, bought) =
    connection_support.answer(state:, taken:, outcome: buy_saved())
  assert list.drop_while(connection_support.written_ids(bought), fn(id) {
      id != 0x0111
    })
    == [0x0111, 0x01AC, 0x0361, 0x035C]
    as "the buy's frames and the first kill's; the second kill is not taken while the completion waits"
  assert kill_sources(taken: bought) == [experience_support.creature_unit_id]
  let assert client_connection.AskStore(store.Items(store.TurnInQuest(
    quests:,
    credits_held:,
    credits_after:,
    ..,
  ))) = connection_support.ask_request(bought)
    as "the quest no creature receives is completed by the server: the store is asked"
  assert list.map(quests, fn(row) {
      #(row.quest_id, quest_support.state_of(row))
    })
    == [#(1857, 3)]
    as "the log is saved with the quest Completed"
  assert credits_held == 33
    as "the credits the buy left, which the completion's answer adds to"
  let #(_, completed) =
    connection_support.answer(
      state:,
      taken: bought,
      outcome: step.Answer(
        FromStore(
          store.ForItems(store.TurnedIn(credits: credits_after, made: [])),
        ),
      ),
    )
  let ids = connection_support.written_ids(completed)
  assert list.drop(ids, list.length(ids) - 2) == [0x035C, 0x01AC]
    as "the completion's frames end with the quest's state, then the held kill is taken"
  assert list.last(kill_sources(taken: completed)) == Ok(8)
    as "the experience of the second kill is the last frame"
}

// ---- timers that fire while the connection waits ----

/// A FILETIME of 2025-04-28 10:00:00 UTC, a Monday: a daily reset, passed since the
/// tests' connection entered on the Friday before.
const monday_10 = 133_903_080_000_000_000

/// 0x35C {quest 1872, state 4, objective 0}.
const botched_1872 = <<0x50, 0x07, 0x02, 0, 0, 0, 0, 0, 0, 0>>

/// Whether the step leaves the connection open: nothing stops it and no error is logged.
fn stays_open(taken taken: step.ConnectionStep(Request)) -> Bool {
  !support.stops(taken)
  && support.logs_of(step: taken, level: step.LogError) == []
}

/// The save timer started again, in the step's effects.
fn restarts_the_save_timer(taken taken: step.ConnectionStep(Request)) -> Bool {
  list.contains(
    support.effects_of(taken),
    OwnEffect(StartTimer(connection_state.save_timer, 60_000)),
  )
}

/// The connection after the ask of `taken` was answered with `outcome` at `ms`.
fn answered_at(
  state state: game_connection.State,
  taken taken: step.ConnectionStep(Request),
  outcome outcome: step.Outcome(Answer),
  ms ms: Int,
) -> #(game_connection.State, step.ConnectionStep(Request)) {
  let assert Some(ask) = support.asked(taken) as "the step ends in an ask"
  connection_support.at(
    state:,
    ms:,
    event: OwnEvent(step.Answered(ask: ask.ask, outcome:)),
  )
}

/// The Exile of `selling` with quest 1872 (time limit 60,000 ms, a full timer) in its
/// log, selling 2 of its 5 of Item2 20791 at Dorian Walker: the connection waits on the
/// store.
fn selling_with_a_timed_quest(
  then then: fn(game_connection.State, step.ConnectionStep(Request)) -> Nil,
) -> Nil {
  use tables <- quest_support.with_time_limits(limits: [#(1872, 60_000)])
  let fresh =
    connection_support.accepted(
      connection_state.Settings(
        ..connection_support.settings(),
        tables:,
        vendors: vendor_support.stocking(creature_ids: [74_812]),
      ),
    ).0
  let #(state, taken) =
    connection_support.sale_requested(
      state: at_the_vendor(
        state: connection_support.entered_stocking_with_quests(
          in_character_select: connection_support.in_select_from(fresh),
          credits: 100,
          items: [
            HeldItem(
              item_guid: 500,
              item2_id: Item2Id(20_791),
              location: 1,
              bag_index: 0,
              stack_count: 5,
              words: store.ItemWords(
                random_stats: 0,
                charges: 0,
                item_flags: 0,
                expires_at_unix_ms: None,
              ),
            ),
          ],
          quests: [quest_support.timed(1872, progress: [], quest_ms_left: 0)],
        ),
      ),
      place: item_place.ItemPlace(location: 1, bag_index: 0),
      quantity: 2,
    )
  then(state, taken)
}

/// The player holds 5 of Item2 20791 in inventory slot 0 and no other item, and moves
/// them to slot 1: the connection waits on the store.
fn moving_an_item() -> #(game_connection.State, step.ConnectionStep(Request)) {
  connection_support.read(
    state: connection_support.entered_with_items_and_quests(
      items: [
        HeldItem(
          item_guid: 500,
          item2_id: Item2Id(20_791),
          location: 1,
          bag_index: 0,
          stack_count: 5,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
          ),
        ),
      ],
      quests: [],
    ),
    bytes: connection_support.item_moved_message(
      from: item_place.ItemPlace(location: 1, bag_index: 0),
      to: item_place.ItemPlace(location: 1, bag_index: 1),
    ),
  )
}

/// The development connection after the player said `!summon 75048`: the map is
/// asked.
fn summoning() -> #(game_connection.State, step.ConnectionStep(Request)) {
  let assert Ok(body) =
    send_chat_line.encode(SendChatLine(
      channel_type: 4,
      channel_id: 0,
      text: bit_stream.utf16_units("!summon 75048"),
      formats: [],
      chat_message_id: 1,
    ))
    as "a chat line fits the message"
  connection_support.read(
    state: connection_support.in_world_with_dev_commands(),
    bytes: connection_support.world_message(
      message_id: send_chat_line.message_id,
      body:,
    ),
  )
}

/// The connection whose 0xBE bought one of Dorian Walker's lots with 100 credits held:
/// it waits on the store.
/// The player's `!currency` line: the connection waits on the store.
fn granting() -> #(game_connection.State, step.ConnectionStep(Request)) {
  let #(state, taken) =
    dev_support.said(
      state: dev_support.in_world_holding_currencies(currencies: []),
      text: "!currency 1 5000",
    )
  assert connection_support.ask_request(taken)
    == dev_support.currency_asked(currency_type_id: 1, held: 0, after: 5000)
    as "the connection waits on the store"
  #(state, taken)
}

fn buying_plainly() -> #(game_connection.State, step.ConnectionStep(Request)) {
  connection_support.purchase_requested(
    state: at_the_vendor(
      state: connection_support.in_world_stocking_holding_credits(
        vendors: vendor_support.stocking(creature_ids: [74_812]),
        credits: 100,
      ),
    ),
    unique_id: 2,
    quantity: 1,
  )
}

/// The player's turn-in of quest 5859 at Dorian Walker: the connection waits on the
/// store.
fn turning_in(
  then then: fn(game_connection.State, step.ConnectionStep(Request)) -> Nil,
) -> Nil {
  use tables <- quest_turn_in_support.with_changes(changes: [
    quest_turn_in_support.receiving(5859),
  ])
  let #(state, taken) =
    connection_support.read(
      state: quest_walker_support.in_world_with_walker(tables:, quests: [
        quest_turn_in_support.achieved(quest_id: 5859),
      ]),
      bytes: turn_in_of(quest_id: 5859),
    )
  then(state, taken)
}

/// Fails unless the step ends in the store's ask to save the player's place.
fn expect_the_place_save_asked(
  taken taken: step.ConnectionStep(Request),
) -> Nil {
  let assert client_connection.AskStore(store.Move(store.SavePlace(..))) =
    connection_support.ask_request(taken)
    as "the step ends in the store's ask to save the place"
  Nil
}

/// Fails unless the step ends in the map's ask to join.
fn expect_the_join_asked(taken taken: step.ConnectionStep(Request)) -> Nil {
  let assert client_connection.AskMap(message: Join(..), ..) =
    connection_support.ask_request(taken)
    as "the step ends in the map's ask to join"
  Nil
}

pub fn a_save_timer_firing_while_a_buy_waits_saves_the_place_once_the_buy_is_answered_test() -> Nil {
  use <- owned_test.run(10_000)
  use state, taken <- buying
  let #(state, fired) =
    connection_support.fired_at(
      state:,
      timer: connection_state.save_timer,
      ms: 2000,
    )
  assert stays_open(taken: fired)
    as "a timer of the in-world play that fires during the buy does not end the connection"
  assert support.asked(fired) == None
    && connection_support.written_ids(fired) == []
    as "nothing is asked or written before the store has answered the buy"
  let #(_, answered) =
    connection_support.answer(state:, taken:, outcome: buy_saved())
  // The place's save the timer was due to ask follows the buy's answer.
  expect_the_place_save_asked(taken: answered)
  assert restarts_the_save_timer(taken: answered)
    as "the save timer, which fired, starts again with the save"
}

pub fn a_save_timer_firing_while_a_turn_in_waits_keeps_the_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  use state, taken <- turning_in
  let #(state, fired) =
    connection_support.fired_at(
      state:,
      timer: connection_state.save_timer,
      ms: 2000,
    )
  assert stays_open(taken: fired)
    as "a save timer that fires during the turn-in does not end the connection"
  assert support.asked(fired) == None
    as "no second save is asked: the turn-in's own request saves the place"
  assert restarts_the_save_timer(taken: fired)
    as "the save timer that fired starts again at once"
  let #(_, answered) =
    connection_support.answer(
      state:,
      taken:,
      outcome: connection_support.turn_in_saved(taken:),
    )
  assert stays_open(taken: answered) && support.asked(answered) == None
    as "the answer returns the player to the world with nothing more to save"
  assert !restarts_the_save_timer(taken: answered)
    as "the timer already runs, so it is not started a second time"
}

pub fn a_quest_deadline_passing_while_a_sale_waits_botches_the_quest_once_the_sale_is_answered_test() -> Nil {
  use <- owned_test.run(10_000)
  use state, taken <- selling_with_a_timed_quest
  let #(state, fired) =
    connection_support.fired_at(
      state:,
      timer: connection_state.quest_deadline_timer,
      ms: 61_000,
    )
  assert stays_open(taken: fired)
    as "the deadline timer that fires during the sale does not end the connection"
  assert connection_support.quest_states(taken: fired) == []
    && support.asked(fired) == None
    as "the botch waits for the store's answer to the sale"
  let #(_, answered) =
    answered_at(state:, taken:, outcome: sale_saved(), ms: 61_000)
  assert connection_support.quest_states(taken: answered) == [botched_1872]
    as "quest 1872's time ran out at 61,000 ms: the client is told Botched once"
  // The botch is saved.
  expect_the_place_save_asked(taken: answered)
}

pub fn a_quest_reset_firing_while_an_item_move_waits_sends_the_reset_once_the_move_is_answered_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) = moving_an_item()
  let #(state, fired) =
    connection_support.feed_at(
      state:,
      filetime: monday_10,
      event: OwnEvent(TimerFired(connection_state.quest_reset_timer)),
    )
  assert stays_open(taken: fired) && connection_support.written_ids(fired) == []
    as "the reset timer that fires during the move does not end the connection and writes nothing yet"
  let assert Some(ask) = support.asked(taken) as "the move asks the store"
  let #(_, answered) =
    connection_support.feed_at(
      state:,
      filetime: monday_10,
      event: OwnEvent(step.Answered(
        ask: ask.ask,
        outcome: step.Answer(FromStore(store.ForItems(ItemsSaved))),
      )),
    )
  let resets =
    connection_support.written(taken: answered)
    |> list.filter(fn(frame) { frame.message_id == 0x0362 })
    |> list.map(fn(frame) {
      let assert Ok(message) = quest_periodic_reset.decode(frame.body)
        as "0x362 decodes"
      message
    })
  assert resets == [QuestPeriodicReset(reset_time: 1_745_834_400, periods: 1)]
    as "the Monday's daily reset is sent once, after the move's answer"
  assert list.contains(
    support.effects_of(answered),
    OwnEffect(StartTimer(connection_state.quest_reset_timer, 86_400_000)),
  )
    as "the reset timer starts again for the next day's reset"
}

pub fn a_save_timer_firing_while_a_departure_leaves_the_map_keeps_the_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, leaving) = connection_support.holocrypt_chosen()
  assert connection_support.ask_request(leaving)
    == connection_support.leave_asked()
  let #(state, fired) =
    connection_support.fired_at(
      state:,
      timer: connection_state.save_timer,
      ms: 2000,
    )
  assert stays_open(taken: fired) && support.asked(fired) == None
    as "a save timer that fires after the stay's timers were cancelled ends nothing"
  let #(_, joining) =
    connection_support.answer(
      state:,
      taken: leaving,
      outcome: step.Answer(FromMap(Left)),
    )
  // The leave's answer goes on to the join.
  expect_the_join_asked(taken: joining)
}

pub fn each_in_world_wait_takes_each_timer_without_ending_the_connection_test() -> Nil {
  use <- owned_test.run(30_000)
  use turning_state, _ <- turning_in
  let waits = [
    #("a summon", summoning().0),
    #("an item move", moving_an_item().0),
    #("a buy", buying_plainly().0),
    #("a sale", selling().0),
    #("a currency set", granting().0),
    #("a turn-in", turning_state),
    #(
      "the periodic save",
      connection_support.fired_at(
        state: connection_support.in_world(),
        timer: connection_state.save_timer,
        ms: 2000,
      ).0,
    ),
    #("a camp's save", connection_support.saving_the_camp().0),
    #("a leave of the map", connection_support.leaving_the_map().0),
    #("a departure's leave", connection_support.holocrypt_chosen().0),
  ]
  list.each(waits, fn(wait) {
    let #(name, state) = wait
    list.each(
      [
        connection_state.save_timer,
        connection_state.quest_reset_timer,
        connection_state.quest_deadline_timer,
      ],
      fn(timer) {
        let #(_, fired) = connection_support.fired_at(state:, timer:, ms: 2000)
        assert stays_open(taken: fired) as name
      },
    )
  })
}

// ---- a firing held behind an effect that starts or cancels its timer ----

/// The player's life rule's shield timer, as the regeneration tests name it
/// (`game_connection_regeneration_test`: the connection's free ids 8 and 9).
const shield_timer = TimerId(9)

/// The player's life rule's health timer.
const health_timer = TimerId(8)

/// How many times the step starts `timer`.
fn starts_of(
  taken taken: step.ConnectionStep(Request),
  timer timer: step.TimerId,
) -> Int {
  list.count(support.timers_started(taken), fn(started) { started == timer })
}

pub fn a_shield_tick_held_behind_a_blow_starts_the_shield_timer_once_test() -> Nil {
  use <- owned_test.run(10_000)
  // The first blow takes the shield below its maximum and starts the shield timer
  // (`game_connection_regeneration_test`).
  let #(state, first) =
    connection_support.feed(
      state: connection_support.in_world(),
      event: connection_support.a_beast_strike(connection_support.own_unit_id),
    )
  assert starts_of(taken: first, timer: shield_timer) == 1
    as "the blow starts the shield timer"
  let #(state, saving) =
    connection_support.fired_at(
      state:,
      timer: connection_state.save_timer,
      ms: 2000,
    )
  expect_the_place_save_asked(taken: saving)
  // A second blow of 1000 (156 of it on the shield, as `game_connection_regeneration_test`
  // reads it) comes in the wait and then the shield timer, started by the first blow,
  // fires: the blow is held first and restarts the shield timer when taken, and the
  // tick (67 of 450, short of the maximum) would start it a second time.
  let #(state, _) =
    connection_support.feed(
      state:,
      event: connection_support.a_creatures_blow(
        unit_id: connection_support.own_unit_id,
        damage_type: 1,
        damage: 1000,
      ),
    )
  let #(state, fired) =
    connection_support.fired_at(state:, timer: shield_timer, ms: 2100)
  assert stays_open(taken: fired) && support.timers_started(fired) == []
    as "the firing is held, not taken, in the save's wait"
  let #(_, answered) =
    connection_support.answer(
      state:,
      taken: saving,
      outcome: connection_support.place_saved(),
    )
  assert stays_open(taken: answered)
  assert starts_of(taken: answered, timer: shield_timer) == 1
    as "the held blow starts the shield timer again; the firing it superseded is dropped, not taken to start it a second time"
}

/// The Exile holding Bon Voyage after its talk that answered the Northern Wilds
/// terminal's window with its yes, so the departures timer is due, and then bought at
/// Dorian Walker: the connection waits on the store. Creature2 73606 and its activate
/// spell's Spell4Base 20650 are `game_connection_departures_test`'s.
fn buying_with_a_departure_due() -> #(
  game_connection.State,
  step.ConnectionStep(Request),
) {
  let fresh =
    connection_support.accepted(
      connection_state.Settings(
        ..connection_support.settings(),
        vendors: vendor_support.stocking(creature_ids: [74_812]),
      ),
    ).0
  let state =
    departures_support.seeing(
      state: connection_support.entered_stocking_with_quests(
        in_character_select: connection_support.in_select_from(fresh),
        credits: 100,
        items: [],
        quests: [departures_support.after_the_talk(quest_id: 10_528)],
      ),
      creature_id: 73_606,
    )
  let #(state, yes) = departures_support.yes(state:, spell4_base_id: 20_650)
  assert departures_support.started_timers(taken: yes)
    == [#(departures.timer, 0)]
    as "the yes starts the departures timer"
  connection_support.purchase_requested(
    state: at_the_vendor(state:),
    unique_id: 2,
    quantity: 1,
  )
}

pub fn a_departure_due_during_a_buy_leaves_once_the_store_answers_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) = buying_with_a_departure_due()
  let #(state, fired) =
    connection_support.fired_at(state:, timer: departures.timer, ms: 2000)
  assert stays_open(taken: fired)
    && support.asked(fired) == None
    && support.timers_started(fired) == []
    as "the departure waits for the store's answer, with no timer started to ask again"
  let #(state, answered) =
    connection_support.answer(state:, taken:, outcome: buy_saved())
  assert connection_support.ask_request(answered)
    == connection_support.leave_asked()
    as "the buy's answer returns the player to the world and the leave of the tutorial's map begins"
  let #(_, joining) =
    connection_support.answer(
      state:,
      taken: answered,
      outcome: step.Answer(FromMap(Left)),
    )
  let #(map_id, _, _) = departures_support.join_of(taken: joining)
  assert map_id == MapId(world_id: 426, instance: 0)
    as "the join is the Northern Wilds', not the Holocrypt's"
}

pub fn a_departure_and_a_save_held_in_a_buy_start_the_save_timer_once_after_the_join_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, taken) = buying_with_a_departure_due()
  let #(state, _) =
    connection_support.fired_at(state:, timer: departures.timer, ms: 2000)
  let #(state, _) =
    connection_support.fired_at(
      state:,
      timer: connection_state.save_timer,
      ms: 2100,
    )
  let #(state, leaving) =
    connection_support.answer(state:, taken:, outcome: buy_saved())
  assert connection_support.ask_request(leaving)
    == connection_support.leave_asked()
  assert !list.contains(
    support.timers_started(leaving),
    connection_state.save_timer,
  )
    as "the leave stops the save timer, whose firing was held, and starts none"
  let #(state, joining) =
    connection_support.answer(
      state:,
      taken: leaving,
      outcome: step.Answer(FromMap(Left)),
    )
  let #(_, joined) = departures_support.joined_at(state:, joining:, world: 426)
  assert stays_open(taken: joined) && support.asked(joined) == None
    as "the held save firing was of the stay that ended: no place is saved for it"
  assert starts_of(taken: joined, timer: connection_state.save_timer) == 1
    as "the join starts the save timer, once"
}

/// The Exile with quest 1857 (kill the Beast once, 60,000 ms) and quest 1872 (120,000 ms)
/// both accepted with full timers, at Dorian Walker, who receives 1857 so that the server
/// does not complete it when achieved, buying: the connection waits on the store. Entered
/// at 1,000 ms, 1857 is due at 61,000 ms and 1872 at 121,000 ms.
fn buying_with_two_timed_quests(
  then then: fn(game_connection.State, step.ConnectionStep(Request)) -> Nil,
) -> Nil {
  use tables <- quest_turn_in_support.with_changes(changes: [
    #("Quest2", 1857, [#("maxTimeAllowedMS", Integer(60_000))]),
    #("Quest2", 1872, [#("maxTimeAllowedMS", Integer(120_000))]),
    #("QuestObjective", 1961, [#("data", Integer(beast))]),
    quest_turn_in_support.receiving(1857),
  ])
  let fresh =
    connection_support.accepted(
      connection_state.Settings(
        ..connection_support.settings(),
        tables:,
        vendors: vendor_support.stocking(creature_ids: [74_812]),
      ),
    ).0
  let #(state, taken) =
    connection_support.purchase_requested(
      state: at_the_vendor(
        state: connection_support.entered_stocking_with_quests(
          in_character_select: connection_support.in_select_from(fresh),
          credits: 100,
          items: [],
          quests: [
            quest_support.timed(1857, progress: [0], quest_ms_left: 0),
            quest_support.timed(1872, progress: [], quest_ms_left: 0),
          ],
        ),
      ),
      unique_id: 2,
      quantity: 1,
    )
  then(state, taken)
}

pub fn a_deadline_held_behind_a_kill_credit_starts_the_deadline_timer_once_test() -> Nil {
  use <- owned_test.run(10_000)
  use state, taken <- buying_with_two_timed_quests
  let #(state, _) =
    connection_support.feed(
      state:,
      event: kill_of(
        unit_id: experience_support.creature_unit_id,
        address: connection_support.own_address(),
      ),
    )
  let #(state, fired) =
    connection_support.fired_at(
      state:,
      timer: connection_state.quest_deadline_timer,
      ms: 61_000,
    )
  assert stays_open(taken: fired) && support.timers_started(fired) == []
    as "the firing of 1857's deadline is held behind the kill's credit"
  let #(_, answered) =
    answered_at(state:, taken:, outcome: buy_saved(), ms: 61_000)
  assert stays_open(taken: answered)
  assert list.length(connection_support.quest_states(taken: answered)) == 1
    as "the kill Achieves 1857, which is not botched: the one state is its own"
  assert starts_of(
      taken: answered,
      timer: connection_state.quest_deadline_timer,
    )
    == 1
    as "the kill moves the deadline to 1872's; the firing for 1857's is dropped, not taken to start the timer a second time"
}

pub fn a_regeneration_firing_while_the_session_is_claimed_again_runs_once_the_claim_is_answered_test() -> Nil {
  use <- owned_test.run(10_000)
  // The player enters with 700 of its 736 health, so its health timer runs
  // (`game_connection_regeneration_test`).
  let #(state, _) =
    connection_support.entered_saved(
      in_character_select: connection_support.in_select(),
      character: connection_support.world_character(),
      saved_health: Some(700),
    )
  // Sessions ends (watch 1 is the rule's watch on it) and the claim timer (timer 1)
  // fires: the connection claims its account again with the player in the world.
  let #(state, _) =
    connection_support.feed(state:, event: WatchEnded(WatchId(1)))
  let #(state, claim) =
    connection_support.fired_at(state:, timer: TimerId(1), ms: 5100)
  let #(state, fired) =
    connection_support.fired_at(state:, timer: health_timer, ms: 5200)
  assert stays_open(taken: fired)
    && connection_support.written_ids(fired) == []
    && support.timers_started(fired) == []
    as "the health timer's firing is held while the claim's ask is out"
  let #(_, claimed) =
    connection_support.answer(
      state:,
      taken: claim,
      outcome: step.Answer(FromSessions(Claimed)),
    )
  assert connection_support.written_ids(claimed) == [0x092F]
    as "the held tick is taken once the claim is answered: the player's health is written"
  assert starts_of(taken: claimed, timer: health_timer) == 1
    as "the health timer starts again for the next tick: the regeneration is not left marked running with no timer"
}

/// The gain a development command sends: 0x1ac of kind 1, Cheat, from no unit.
fn cheat_gain(experience experience: Int) -> ExperienceGained {
  ExperienceGained(
    experience:,
    rest_experience_used: 0,
    bonus_experience: 0,
    source_kind: 1,
    source_unit_id: 0,
  )
}

pub fn level_by_command_reaches_the_client_as_the_gain_and_the_level_stat_test() -> Nil {
  use <- owned_test.run(60_000)
  let state =
    dev_support.entered_among_watchers(class_id: 4, level: 3, experience: 1800)
  let #(_, taken) = dev_support.said(state:, text: "!level 4")
  assert experience_support.gains(taken:) == [cheat_gain(experience: 1060)]
    as "opcode.0x1ac: XpPerLevel level 4 starts at 2860, 1060 above the 1800 held"
  assert experience_support.level_writes(taken:)
    == [#(connection_support.own_unit_id, 4)]
    as "opcode.0x938: stat 10 of the player's own unit is the new level"
  assert list.contains(
    connection_support.news_broadcast(taken),
    unit_news.Level(level: 4),
  )
    as "each connection the map named as a watcher is told the level, to write the same 0x938 under the unit it shows"
}

pub fn an_xp_command_in_two_steps_reaches_the_level_at_its_minimum_test() -> Nil {
  use <- owned_test.run(60_000)
  let state =
    dev_support.entered_among_watchers(class_id: 4, level: 3, experience: 1800)
  let #(state, below) = dev_support.said(state:, text: "!xp 2859")
  assert experience_support.gains(taken: below)
    == [cheat_gain(experience: 1059)]
    as "2859 is one short of level 4's 2860 (XpPerLevel)"
  assert experience_support.level_writes(taken: below) == []
    as "no level is written below level 4's minimum"
  assert connection_support.news_broadcast(below) == []
    as "no watcher is told a level"
  let #(_, reached) = dev_support.said(state:, text: "!xp 2860")
  assert experience_support.gains(taken: reached) == [cheat_gain(experience: 1)]
    as "the one experience that reaches 2860"
  assert experience_support.level_writes(taken: reached)
    == [#(connection_support.own_unit_id, 4)]
    as "level 4 at its minimum"
  assert list.contains(
    connection_support.news_broadcast(reached),
    unit_news.Level(level: 4),
  )
    as "a watcher is told the level"
}

pub fn a_currency_command_sets_the_total_the_client_reads_test() -> Nil {
  use <- owned_test.run(60_000)
  let state = dev_support.in_world_holding_currencies(currencies: [])
  let #(state, taken) = dev_support.said(state:, text: "!currency 1 5000")
  let #(_, answered) =
    connection_support.answer(
      state:,
      taken:,
      outcome: dev_support.currency_set(amount: 5000),
    )
  let frames =
    connection_support.heard(
      taken: answered,
      cipher: connection_support.keyed(),
    )
  assert connection_support.decoded(
      frames,
      currency_changed.message_id,
      currency_changed.decode,
    )
    == [CurrencyChanged(kind: 0, total: 5000, field_3: 0, field_4: 0)]
    as "opcode.0x919: credits are kind 0, and the total is the new amount held"
  assert connection_support.decoded(
      frames,
      currency_gained.message_id,
      currency_gained.decode,
    )
    == [CurrencyGained(currency_type_id: 1, amount: 5000, signature_amount: 0)]
    as "opcode.0xdd.with_0x919: one 0xdd of the gain beside the 0x919 that sets the total"
  assert list.map(frames, fn(frame) { frame.message_id })
    == [0x0919, 0x00DD, 0x01C8]
    as "the total, then its gain, then the command's line"
}

pub fn go_in_the_same_world_moves_the_unit_the_client_sees_test() -> Nil {
  use <- owned_test.run(60_000)
  let state =
    dev_support.entered_among_watchers(class_id: 4, level: 3, experience: 1800)
  let #(_, taken) = dev_support.said(state:, text: "!go 3460 5967 100 -50 200")
  let at_the_place =
    UnitPositionCommand(
      x: float32.to_bits(100.0),
      y: float32.to_bits(-50.0),
      z: float32.to_bits(200.0),
      blends: 0,
    )
  let sights =
    dev_support.sights_the_map_gave(class_id: 4, level: 3, experience: 1800)
  // The four watchers are the map's units 1 to 4 (connections 2 to 5): `move_tells` and the
  // sights name each by its address number.
  list.each([1, 2, 3, 4], fn(viewer) {
    assert list.any(connection_support.move_tells(taken:), fn(tell) {
      tell.0 == viewer
      && tell.1.unit_id == connection_support.own_unit_id
      && list.key_find(sights, viewer) == Ok(tell.1.generation)
      && tell.1.server_time_ms == 1000
      && tell.1.commands
      == [
        relayed_movement.Position(at_the_place),
        relayed_movement.Rotation(MovementRotation(
          yaw: 0,
          pitch: 0,
          roll: 0,
          blends: 0,
        )),
      ]
    })
      as "opcode.0x638: each watcher is sent the unit's move to the commanded position, at the facing the player has, so its client places the unit there"
  })
  let assert [granted] =
    connection_support.decoded(
      connection_support.written(taken:),
      0x0636,
      client_control_granted.decode,
    )
    as "the player's client reads one 0x636"
  assert granted
    == ClientControlGranted(
      echo_value: 1,
      reset_movement: 1,
      unit_id: connection_support.own_unit_id,
    )
    as "opcode.0x636: the echo is the first move number, with control given back to the player's own unit"
}

/// 0x035B of the dialog's place (location 300, bag index 0xFFFFFFFF) for this quest.
fn accept_message(quest_id quest_id: Int) -> BitArray {
  let assert Ok(body) =
    quest_accept.encode(QuestAccept(
      item: item_place.ItemPlace(location: 300, bag_index: 0xFFFFFFFF),
      quest_id:,
    ))
    as "the request fits its fields"
  connection_support.world_message(message_id: quest_accept.message_id, body:)
}

pub fn quest_done_lets_the_player_accept_the_quest_that_needs_it_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest2 5918 (preq_level 10, questPlayerFactionEnum 1 for the Dominion player, preq_quest0
  // 5972) is given by Creature2 26200 (`questIdGiven00`), shown to the level 10 player in reach.
  let state =
    connection_support.feed(
      state: dev_support.in_world_holding_quests(level: 10, quests: []),
      event: quest_walker_support.creature_appears(creature_id: 26_200),
    ).0
  let #(state, refused) =
    connection_support.read(state, accept_message(quest_id: 5918))
  assert connection_support.quest_states(taken: refused) == []
    as "opcode.0x35c: the accept of 5918 is refused, and nothing is told"
  assert list.any(support.logs(refused), fn(line) {
    string.contains(line.text, "refuses with code 8")
  })
    as "0x140552550 check 6: the refusal is the prerequisite quests, code 8"
  let #(state, _) = dev_support.said(state:, text: "!quest 5972 done")
  let #(_, accepted) =
    connection_support.read(state, accept_message(quest_id: 5918))
  assert connection_support.decoded(
      connection_support.written(taken: accepted),
      quest_state.message_id,
      quest_state.decode,
    )
    == [QuestState(quest_id: 5918, state: 1, objective_id: 0)]
    as "opcode.0x35c: with 5972 done the accept is answered in state 1"
}

pub fn go_to_another_world_enters_it_and_the_first_maps_watcher_sees_the_unit_leave_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, first_map) =
    dev_support.entered_among_watchers_in_a_map(
      class_id: 4,
      level: 3,
      experience: 1800,
    )
  let #(state, leaving) = dev_support.said(state:, text: "!go 8300")
  assert connection_support.news_broadcast(leaving) == []
    as "each watcher of the first map is told nothing by the leaving connection: the unit's 0x355 is the first map's PlayerUnseen when it takes the leave"
  let #(first_map, left, held) =
    connection_support.mapped_logging(map_state: first_map, taken: leaving)
  assert left == Left as "the first map answers the leave"
  assert held == [] as "the first map held the player: its leave logs no error"
  let #(_, _, held) =
    connection_support.mapped_logging(map_state: first_map, taken: leaving)
  assert list.length(held) == 1
    as "the first map no longer holds the player: a second leave logs an error"
  let #(state, joining) =
    connection_support.answer(
      state:,
      taken: leaving,
      outcome: step.Answer(FromMap(left)),
    )
  let second_map =
    connection_support.map_of_world_with_four_players(
      map: MapId(world_id: 870, instance: 0),
      run: 5,
    )
  let #(second_map, joined, logs) =
    connection_support.mapped_logging(map_state: second_map, taken: joining)
  assert logs == [] as "the second map takes the join without a line"
  let #(state, burst) =
    connection_support.answer(
      state:,
      taken: joining,
      outcome: step.Answer(FromMap(joined)),
    )
  let frames = connection_support.written(taken: burst)
  let assert [entered] =
    connection_support.decoded(
      frames,
      enter_world.message_id,
      enter_world.decode,
    )
    as "the client reads one 0xAD"
  assert entered.world_id == 870 as "opcode.0xad: the client loads World 870"
  assert game_client.unit_create_player_in(frames:).unit_id
    == connection_support.own_unit_id
    as "0x262: the player's unit is the second map's fifth, after its four others"
  // The player's leave from the second map names its address there, which the second map
  // issued: the first map's address is no unit of that run.
  let #(_, leaving_again) =
    dev_support.said(state:, text: "!go 3460 5967 100 -50 200")
  let #(_, _, logs) =
    connection_support.mapped_logging(
      map_state: second_map,
      taken: leaving_again,
    )
  assert logs == []
    as "the second map holds the player under its new address: its leave logs no error"
}
