//// The end of an input that saves the achievements a kill ticked, on the game connection and then
//// over the real store. Expected values come from these places.
//// - `opcode.0xaf`, reader `0x14008c590`: the 0xAF carries the entries whose words changed, each
////   with its whole new words, and the client's list holds only what a 0xAE or a 0xAF told it
////   (`opcode.0xae`, reader `0x14008c4d0`), so the next play's 0xAE is what a relog shows.
//// - `0x14048c320`: a type 5 slot's creature is the object the client names, so a kill of it ticks
////   the slot; that a kill is what ticks it is the server's marked guess. The slot's bit is its
////   place in the list, so the one slot of the achievement here is bit 0 and a kill of its creature
////   leaves word A 1 and, the checklist being whole, the completion time.
//// - The kill is a message of the creature's unit, and an event of a unit may not ask
////   (`connection/character.written`), so the batch is asked at the end of the input
////   (`connection/character.completing`), when the input goes on with the player in the world: not
////   for a player whose Sessions ended (`Session.paused`: the claim is out and the world's asks
////   wait for it), not with no player, and not for an input that has asked or ended already.
//// - A drop whose pick the bags cannot take makes no ask of the store (the draw's entropy is
////   answered inside the step, `character_loot_test`), so the batch is the input's one ask and
////   the loot's own ask never leaves it waiting for an input that does not come.
//// - The time on a completed change is the FILETIME of the input that drains the owed kills
////   (`game_connection_support.filetime`, the tests' clock), a marked choice of the server.
//// - The connection's own character is not the stored character, so the ask is made the stored
////   character's own (`through_the_store`).

import character/character_loot_support as loot
import character/experience_support
import character/quest/quest_turn_in_support
import character/world_entry_support
import connection/game_connection_dev_command_store_support as store_support
import genesis_prime/character/achievement_earn
import genesis_prime/character/character
import genesis_prime/character/message as character_message
import genesis_prime/connection/character as connection_character
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state.{
  type Session, Asked, InWorld, NotPlaying, Session, Waiting,
} as connection_state
import genesis_prime/data/message/achievement_entry.{AchievementEntry}
import genesis_prime/data/message/achievement_update.{AchievementUpdate}
import genesis_prime/data/table/id.{Creature2Id, Faction2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/exchange.{Asking, Continue, Done} as _
import genesis_prime/platform/step/step.{
  type ConnectionStep, OwnEvent, TimerFired, TimerId, WatchEnded, WatchId,
}
import genesis_prime/platform/store/store.{type HeldAchievement}
import genesis_prime/shared/combat/kill_credit.{Credit}
import genesis_prime/shared/creature/creature_drop.{type DropLists}
import genesis_prime/unit/exchange.{SentByKill}
import gleam/list
import gleam/option.{None, Some}
import platform/store/account_store_support
import support/achievement_support.{type Listed}
import support/connection_rule_support as support
import support/game_connection_support as connection_support
import tools/owned_test

/// The Virtual Battle Beast, the creature of the achievement and of the drop.
const beast = 73_464

/// The stimpack, the item the beast drops.
const stimpack = 14_838

/// The type 5 achievement of the tests: one slot, the beast, so one kill completes it.
fn listed() -> List(Listed) {
  [achievement_support.creature_listing(id: 20_001, creatures: [beast])]
}

/// The entry one kill of the beast leaves, at the tests' clock.
fn the_completed_entry() -> HeldAchievement {
  achievement_support.held(
    id: 20_001,
    word_a: 1,
    completed: connection_support.filetime,
  )
}

/// The kill of the beast the connection's player is credited with.
fn the_kill() -> step.Event(
  step.ConnectionEvent(exchange.Message, exchange.Answer),
) {
  connection_support.for_unit(
    address: connection_support.own_address(),
    sent: SentByKill(Credit(
      unit_id: experience_support.creature_unit_id,
      creature_id: Creature2Id(beast),
      faction_id: Faction2Id(0),
      level: 1,
    )),
  )
}

/// A connection in the world, an Exile of the fixture's tables with `listed()` added, holding
/// these items and these drop lists.
fn in_the_world(
  tables tables: table_store.Tables,
  drops drops: DropLists,
  items items: List(store.HeldItem),
) -> game_connection.State {
  let fresh =
    connection_support.accepted(
      connection_state.Settings(
        ..connection_support.settings(),
        tables:,
        drops:,
      ),
    ).0
  connection_support.entered_stocking_with_quests(
    in_character_select: connection_support.in_select_from(fresh),
    credits: 0,
    items:,
    quests: [],
  )
}

/// Sixteen stacks of Item2 179, which fill the bags with the novice set.
fn full_bags() -> List(store.HeldItem) {
  list.index_map(list.repeat(Nil, 16), fn(_, index) {
    quest_turn_in_support.in_bag(
      guid: 700 + index,
      item2_id: 179,
      index:,
      count: 1,
    )
  })
}

/// The changes of the achievement save the step ends in; none when the step asks nothing, and any
/// other ask is a mistake of the test.
fn saved_in(
  taken taken: ConnectionStep(exchange.Request),
) -> List(HeldAchievement) {
  case support.asked(taken) {
    None -> []
    Some(ask) -> changes_of(ask:)
  }
}

/// The changes of an ask of the store to save achievements.
fn changes_of(ask ask: step.Ask(exchange.Request)) -> List(HeldAchievement) {
  let assert store.Achievements(store.SaveAchievements(changes:, ..)) =
    store_support.store_request(request: ask.request)
    as "the ask is the store's save of achievements"
  changes
}

/// A kill of a creature with a drop and a full bag makes no ask of the store of its own, so the
/// first end of input asks the batch, and no second input is given.
pub fn a_kill_whose_loot_makes_no_ask_still_asks_the_batch_in_the_same_input_test() -> Nil {
  use <- owned_test.run(120_000)
  use tables <- achievement_support.with_listed(listed: listed())
  let state =
    in_the_world(
      tables:,
      drops: loot.lists_for(creature: beast, items: [#(stimpack, 3)]),
      items: full_bags(),
    )
  let #(_, taken) = connection_support.feed(state:, event: the_kill())
  assert saved_in(taken) == [the_completed_entry()]
    as "the one input of the kill ends in the ask of the batch: the loot made none before it"
  Nil
}

/// A player in the world with `owed` kills, in a session over `tables`, paused or not.
fn playing(tables tables: table_store.Tables, paused paused: Bool) -> Session {
  let session =
    connection_support.session_in(status: InWorld(
      holder: connection_support.holder(),
      character: owing(),
      unit: connection_support.the_unit(),
    ))
  Session(
    ..session,
    paused:,
    settings: connection_state.Settings(..session.settings, tables:),
  )
}

/// The player's character owing the credit of one kill of the beast.
fn owing() -> character.State {
  character.State(..world_entry_support.a_character(), achievements_owed: [
    achievement_earn.Creature(beast),
  ])
}

/// The creatures the session's character owes the credit of.
fn owed_by(session session: Session) -> List(achievement_earn.Subject) {
  let assert Some(character) = connection_state.character_of(session.status)
    as "the session holds the player"
  character.achievements_owed
}

/// The probes the session's character has out to the unit, the triggers that wait for its facts.
fn probing_of(session session: Session) -> List(character.Probing) {
  let assert Some(character) = connection_state.character_of(session.status)
    as "the session holds the player"
  character.probing
}

/// The session of an input that goes on and wrote the one thing the trigger's firing writes, the
/// probe to the unit.
fn probed_by(
  handled handled: exchange.Handled(Session),
  what what: String,
) -> Session {
  case handled {
    Continue(session:, effects: [_]) -> session
    Continue(..) | Asking(..) | Done(..) -> panic as what
  }
}

/// The session and ask of an input that asks, as the end of the input leaves it.
fn asked_by(
  handled handled: exchange.Handled(Session),
  what what: String,
) -> #(Session, step.Ask(exchange.Request)) {
  case handled {
    Asking(session:, effects: [], ask:) -> #(session, ask)
    Asking(..) | Continue(..) | Done(..) -> panic as what
  }
}

/// The session of an input that goes on and wrote nothing.
fn continued_by(
  handled handled: exchange.Handled(Session),
  what what: String,
) -> Session {
  case handled {
    Continue(session:, effects: []) -> session
    Continue(..) | Asking(..) | Done(..) -> panic as what
  }
}

/// The session of an input that ended and wrote nothing.
fn ended_by(
  handled handled: exchange.Handled(Session),
  what what: String,
) -> Session {
  case handled {
    Done(session:, effects: []) -> session
    Done(..) | Asking(..) | Continue(..) -> panic as what
  }
}

/// The end of an input drains the owed kills only when the input goes on with a present player:
/// the rows of the connection's `completing`, then a kill that waited for a pause to end.
pub fn the_drain_fires_only_for_a_present_player_who_continues_test() -> Nil {
  use <- owned_test.run(120_000)
  use tables <- achievement_support.with_listed(listed: listed())
  let now = world_entry_support.now()
  // A present player, the input going on: the unit is asked for the facts the drain reads, and
  // the kill stays owed until they come (the rows below that feed the whole loop read the ask).
  let fired =
    probed_by(
      handled: connection_character.completing(
        handled: Continue(playing(tables:, paused: False), []),
        now:,
      ),
      what: "a present player whose input goes on fires the completion's probe",
    )
  assert probing_of(session: fired)
    == [
      character.Probing(probe: 1, trigger: character_message.OwedCompletion),
    ]
    as "the probe waits for the completion"
  assert owed_by(session: fired) == [achievement_earn.Creature(beast)]
    as "the kill stays owed until the unit's facts come"
  // A paused player: the world's asks wait for the claim, so nothing is taken.
  let paused =
    continued_by(
      handled: connection_character.completing(
        handled: Continue(playing(tables:, paused: True), []),
        now:,
      ),
      what: "a paused player's input goes on and asks nothing",
    )
  assert owed_by(session: paused) == [achievement_earn.Creature(beast)]
    as "the kill stays owed"
  assert probing_of(session: paused) == [] as "and no probe is sent"
  // No player: nothing is owed and nothing is taken.
  let none = connection_support.session_in(status: NotPlaying)
  let unchanged =
    continued_by(
      handled: connection_character.completing(
        handled: Continue(none, []),
        now:,
      ),
      what: "an input with no player in the world asks nothing",
    )
  assert connection_state.character_of(unchanged.status) == None
    as "and holds no player"
  // An input that asked already: the ask is its own and the kill stays owed. The session is the
  // one of an ask in flight, which the end of an input may not stand on
  // (`connection_state.standing` panics for it), so a drain here would crash.
  let #(_, taken) =
    connection_support.feed(
      state: in_the_world(tables:, drops: creature_drop.none(), items: []),
      event: the_kill(),
    )
  let assert Some(ask) = support.asked(taken)
    as "the kill's input asks the batch: an ask for the waiting session to hold"
  let waiting =
    Session(
      ..playing(tables:, paused: False),
      status: Waiting(
        holder: connection_support.holder(),
        on: Asked(character: owing(), unit: connection_support.the_unit()),
      ),
    )
  let #(still_waiting, same) =
    asked_by(
      handled: connection_character.completing(
        handled: Asking(waiting, [], ask),
        now:,
      ),
      what: "an input that asked is left as it asked",
    )
  assert same == ask as "with the ask it made"
  assert owed_by(session: still_waiting) == [achievement_earn.Creature(beast)]
    as "and the kill stays owed"
  assert probing_of(session: still_waiting) == [] as "and no probe is sent"
  // An input that ended the connection: nothing more is asked.
  let ended =
    ended_by(
      handled: connection_character.completing(
        handled: Done(playing(tables:, paused: False), []),
        now:,
      ),
      what: "an input that ended is left as it ended",
    )
  assert owed_by(session: ended) == [achievement_earn.Creature(beast)]
    as "and the kill stays owed"
  assert probing_of(session: ended) == [] as "and no probe is sent"
  // A kill credited while the player is paused is owed until the pause ends, and the input that
  // ends it drains it.
  let state = in_the_world(tables:, drops: creature_drop.none(), items: [])
  let #(paused_state, _) =
    connection_support.feed(state:, event: WatchEnded(WatchId(1)))
  let #(paused_state, killed) =
    connection_support.feed(state: paused_state, event: the_kill())
  assert support.asked(killed) == None
    as "a kill credited while the player is paused asks nothing"
  let #(paused_state, claiming) =
    connection_support.feed(
      state: paused_state,
      event: OwnEvent(TimerFired(TimerId(1))),
    )
  let #(_, resumed) =
    connection_support.claimed(state: paused_state, taken: claiming)
  assert saved_in(resumed) == [the_completed_entry()]
    as "the claim answered, the end of that input asks the batch the kill owed"
  Nil
}

/// A kill ticks the achievement, the store saves it once, the client is written one 0xAF after the
/// answer, and the next play's 0xAE lists the saved entry with the words the 0xAF sent.
pub fn a_kill_sends_one_0xaf_and_the_saved_row_is_in_the_next_plays_0xae_test() -> Nil {
  use <- owned_test.run(120_000)
  use tables <- achievement_support.with_listed(listed: listed())
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let state = in_the_world(tables:, drops: creature_drop.none(), items: [])
  let #(state, taken) = connection_support.feed(state:, event: the_kill())
  assert saved_in(taken) == [the_completed_entry()]
    as "the end of the kill's input asks the store once, with the one change"
  assert world_entry_support.achievement_updates(
      frames: connection_support.written(taken),
    )
    == []
    as "nothing is written before the store has answered"
  let #(_, answered) =
    connection_support.answer(
      state:,
      taken:,
      outcome: store_support.stored_answer(stored:, taken:),
    )
  assert world_entry_support.achievement_updates(
      frames: connection_support.written(answered),
    )
    == [
      AchievementUpdate(remove: 0, entries: [
        AchievementEntry(
          achievement_id: 20_001,
          word_a: 1,
          word_b: 0,
          completed_filetime: connection_support.filetime,
        ),
      ]),
    ]
    as "the answer writes one 0xAF with the entry as saved"
  assert store_support.achievements_found(stored:) == [the_completed_entry()]
    as "the next login's load holds the row the store saved"
  assert store_support.next_plays_achievement_entries(tables:, stored:)
    == [
      AchievementEntry(
        achievement_id: 20_001,
        word_a: 1,
        word_b: 0,
        completed_filetime: connection_support.filetime,
      ),
    ]
    as "the next play's 0xAE lists the same entry"
  account_store_support.stop(stored.store)
}
