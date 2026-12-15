//// Rows of the decisions that tests of the combined connection rule in
//// `game_connection_quest_log_test`, `experience_points_test`, `experience_flow_test`,
//// `experience_book_test`, `game_connection_tutorial_test`, `game_connection_quest_deadline_test`,
//// `game_connection_limited_action_set_test` and `world_entry_quest_log_test` made, each at the
//// rule that decides it: the character's rule, the world entry and the unit's copy. Expected
//// values come from these places.
//// - `opcode.0x362` and 0x140611e30: the periodic reset is the latest reset time and the periods
////   that reset since the time the client was told (1 daily, 2 weekly, 4 monthly, 8 yearly); a
////   time the client holds is never sent again. The reset instants are the server's choice
////   (daily 10:00 UTC, weekly Tuesday, monthly and yearly at the first daily reset of the month
////   and year); the times were read off a calendar: Monday 2025-04-28 10:00 is 1745834400,
////   Tuesday 2025-04-29 is 1745920800, Wednesday 2025-04-30 is 1746007200, Thursday 2025-05-01 is
////   1746093600, Wednesday 2025-12-31 is 1767175200 and Thursday 2026-01-01 is 1767261600. The
////   tests' entry is Thursday 2025-04-24 20:26:40 UTC, so its next reset is 48,800,000 ms away.
//// - `opcode.0x111.ability_level_up` and `opcode.0x1a0`: a rise adds each ability its level grants
////   by a 0x0111 of location 4 whose bag index is the slot a press names (the slot after the bag
////   the old level held), with one 0x01A0 book entry of the bases and the alternates they name;
////   `XpPerLevel.minXpForLevel` puts level 4 at 2860, level 5 at 4320 and level 6 at 6280.
////   `SpellLevel.spell4Id.no_prerequisite` gives the rows and bases of `ability_book_test`: the
////   Spellslinger's Runic Healing (1155, Spell4Base 23012, Spell4 38507) has no plan
////   (`spell_plan.unplanned`), the others named here do, Fissure (614, Spell4Base 26038) among
////   them.
//// - `opcode.0x7fc`: a press of a bag slot whose base has no plan is refused with result 4, the
////   unknown spell (`0x14039a040`); `0x1403bb040`: the client's own availability check reads the
////   unit's level.
//// - `opcode.0x169`: the points to spend, then the total; `XpPerLevel.abilityPointsPerLevel` is
////   0 for IDs 1 to 9 and 1 for IDs 10 to 50, so the total is 0 up to level 9, 1 at 10, 2 at 11
////   and 41 at 50. A rise that leaves the total as it was sends nothing, and a gain over several
////   levels sends one frame, of the last level; the points to spend are the total less the
////   points the held tiers cost.

import character/ability/ability_points_support
import character/ability/limited_action_set_support as limited
import character/quest/quest_turn_in_support
import character/quest/tutorial_support
import character/world_entry_support
import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{
  type Out, type Rules, StartsQuestResetTimer, ToLink, ToUnit,
}
import genesis_prime/character/experience.{
  Credited, GainSent, LevelRose, Progress,
}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/quest_log
import genesis_prime/character/world_entry
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/player_character_state
import genesis_prime/data/message/quest_abandon.{QuestAbandon}
import genesis_prime/data/message/quest_accept.{QuestAccept}
import genesis_prime/data/message/quest_log as quest_log_message
import genesis_prime/data/message/quest_periodic_reset.{
  type QuestPeriodicReset, QuestPeriodicReset,
}
import genesis_prime/data/message/quest_state
import genesis_prime/data/message/unit_properties_changed
import genesis_prime/data/message/unit_property.{type UnitProperty}
import genesis_prime/data/table/id.{
  Creature2Id, Faction2Id, Item2Id, Spell4BaseId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/unit_address
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{LogWarning, Now}
import genesis_prime/platform/store/store
import genesis_prime/shared/combat/kill_credit.{Credit}
import genesis_prime/shared/deadline_timer
import genesis_prime/shared/player/after_save
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/unit/copy.{LevelChanged, LevelKind}
import genesis_prime/shared/unit/faction_level
import genesis_prime/shared/unit/player_unit
import genesis_prime/shared/unit/unit_facts
import genesis_prime/shared/unit/unit_news
import genesis_prime/shared/unit/unit_report
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/exchange
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out as unit_out
import genesis_prime/unit/player/copy as connection_copy
import genesis_prime/unit/player/prerequisite_player
import genesis_prime/unit/spell/casting
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import map/map_support
import shared/creature/spawn_support
import shared/spell/ability_book_support as book_support
import support/character_intent_support
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/fixture_tables
import support/game_connection_support
import support/message_support
import support/place_support
import support/quest_support
import support/unit_support
import tools/owned_test
import unit/cast/cast_support

/// The frames a step's outs write to the client: those for the link, those that settle the
/// client's intent, and those a copy for the unit carries to write first and after the level.
fn written(outs: List(Out)) -> List(Frame) {
  list.flat_map(outs, fn(out) {
    case out {
      ToLink(link_message.Frames(frames:)) -> frames
      ToLink(link_message.Settled(frames:, ..)) -> frames
      ToUnit(unit_message.Copy(
        before:,
        change: LevelChanged(after_stat:, ..),
        ..,
      )) -> list.append(before, after_stat)
      ToUnit(unit_message.Copy(before:, ..)) -> before
      _ -> []
    }
  })
}

/// The messages in order, each taken at its own time (FILETIME ticks after the tests' entry),
/// and the outs of the last.
fn stepped(
  state state: State,
  rules rules: Rules,
  messages messages: List(#(Int, character_message.Message)),
) -> #(State, List(Out)) {
  list.fold(messages, #(state, []), fn(so_far, timed) {
    character_rule.step(
      state: so_far.0,
      rules:,
      now: Now(
        monotonic_ms: 0,
        filetime: world_entry_support.now().filetime + timed.0,
      ),
      message: timed.1,
    )
  })
}

// ---- the quest reset timer ----

/// The 0x362 messages the outs write, decoded.
fn resets_sent(outs outs: List(Out)) -> List(QuestPeriodicReset) {
  written(outs)
  |> list.filter(fn(frame: Frame) {
    frame.message_id == quest_periodic_reset.message_id
  })
  |> list.map(fn(frame: Frame) {
    let assert Ok(message) = quest_periodic_reset.decode(frame.body)
      as "0x362 decodes"
    message
  })
}

/// FILETIME ticks (100 ns) from the tests' entry, Thursday 2025-04-24 20:26:40 UTC, to a
/// calendar time in Unix seconds.
fn after_the_entry(unix_seconds unix_seconds: Int) -> Int {
  { unix_seconds - 1_745_526_400 } * 10_000_000
}

pub fn quest_log_rows_1_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let fired = character_message.Timer(timer: character_message.QuestResetTimer)
  // The time fired (Unix seconds), whether it follows the row before it, the resets sent and the
  // wait of the timer started, with why.
  let rows = [
    #(
      1_745_526_400,
      False,
      [],
      48_800_000,
      "at the time of the entry (the Holocrypt's rejoin the same day) no reset has passed since the client was told: the timer starts for Friday 2025-04-25 10:00 UTC",
    ),
    #(
      1_745_578_800,
      False,
      [QuestPeriodicReset(reset_time: 1_745_575_200, periods: 1)],
      82_800_000,
      "opcode.0x362: a rejoin after Friday 10:00 is told the daily reset that passed during the transfer with the daily bit, and the timer waits for Saturday 2025-04-26 10:00 UTC, 23 hours on",
    ),
    #(
      1_745_571_600,
      False,
      [],
      3_600_000,
      "an hour before the first reset: nothing resets, so none is sent (0x140611e30: a reset time the client holds does nothing) and the timer starts again for the hour left",
    ),
    #(
      1_745_834_400,
      False,
      [QuestPeriodicReset(reset_time: 1_745_834_400, periods: 1)],
      86_400_000,
      "four daily resets passed unseen: one message with the latest time and the daily bit (0x140489aa0)",
    ),
    #(
      1_745_920_800,
      False,
      [QuestPeriodicReset(reset_time: 1_745_920_800, periods: 3)],
      86_400_000,
      "Tuesday is a daily and the weekly reset: bits 1 and 2 in one message",
    ),
    #(
      1_745_920_800,
      True,
      [],
      86_400_000,
      "a second firing at the same time has nothing new: the reset is sent once",
    ),
    #(
      1_746_010_800,
      False,
      [QuestPeriodicReset(reset_time: 1_746_007_200, periods: 3)],
      82_800_000,
      "a late timer after the Wednesday's daily and the Tuesday's weekly reset: one message of the latest reset with both bits, the next 23 hours on",
    ),
    #(
      1_746_093_600,
      False,
      [QuestPeriodicReset(reset_time: 1_746_093_600, periods: 7)],
      86_400_000,
      "the first daily reset of May is also the monthly reset: the daily, weekly and monthly bits since the entry",
    ),
    #(
      1_767_175_200,
      False,
      [QuestPeriodicReset(reset_time: 1_767_175_200, periods: 7)],
      86_400_000,
      "a daily, a weekly and a monthly reset since the entry, and no yearly one",
    ),
    #(
      1_767_261_600,
      True,
      [QuestPeriodicReset(reset_time: 1_767_261_600, periods: 13)],
      86_400_000,
      "after the row before, the first daily reset of 2026: the daily bit 1, the monthly bit 4 and the yearly bit 8, no weekly one",
    ),
  ]
  list.fold(rows, entered.character, fn(before, row) {
    let #(at, follows, resets, wait, why) = row
    let from = case follows {
      True -> before
      False -> entered.character
    }
    let #(after, outs) =
      stepped(state: from, rules:, messages: [
        #(after_the_entry(unix_seconds: at), fired),
      ])
    assert resets_sent(outs:) == resets as why
    assert list.contains(outs, StartsQuestResetTimer(after_ms: wait)) as why
    after
  })
  Nil
}

// ---- the ability points a level rise sends ----

/// A kill's gain of 5 that takes the player to `level`, with the rise when `rose`.
fn credited_to(level level: Int, rose rose: Bool) -> character_message.Message {
  character_message.Credited(
    credited: Credited(
      progress: Progress(experience: 3000, level:, rest_experience: 0),
      effects: case rose {
        True -> [
          GainSent(gain: 5, rest: 0, kind: 2, unit_id: 7),
          LevelRose(level:),
        ]
        False -> [GainSent(gain: 5, rest: 0, kind: 2, unit_id: 7)]
      },
    ),
  )
}

pub fn experience_points_rows_1_test() -> Nil {
  use <- owned_test.run(60_000)
  // class, from level, to level, tiers bought before (Spell4Base, tier), the points sent as
  // (to spend, total), why
  let rows = [
    #(4, 1, 2, [], [], "Medic 1 to 2: both levels hold 0"),
    #(4, 8, 9, [], [], "Medic 8 to 9: both levels hold 0"),
    #(4, 9, 10, [], [#(1, 1)], "Medic 9 to 10: ID 10 gives the first point"),
    #(
      7,
      9,
      10,
      [],
      [#(1, 1)],
      "Spellslinger 9 to 10: the class does not change the total",
    ),
    #(4, 10, 11, [], [#(2, 2)], "Medic 10 to 11: ID 11 gives one more"),
    #(
      4,
      8,
      11,
      [],
      [#(2, 2)],
      "Medic 8 to 11: one frame of the last level's total in one gain",
    ),
    #(
      7,
      10,
      11,
      [#(27_638, 2)],
      [#(1, 2)],
      "Spellslinger 10 to 11 with Quick Draw at tier 2: the new total less the point spent on it",
    ),
    #(4, 49, 50, [], [#(41, 41)], "Medic 49 to 50: the last of IDs 10 to 50"),
  ]
  list.each(rows, fn(row) {
    let #(class_id, from, to, tiers, points, why) = row
    let #(entered, rules) = driver.a_character_of(class_id:, level: from)
    let state = case tiers {
      [] -> entered.character
      changes -> {
        let #(saved, _) =
          limited.taken(
            saved: entered.character.action_sets,
            level: from,
            body: limited.body_with(
              ids: limited.class_bar,
              set: 0,
              tier_changes: changes,
              amp_ids: [],
            ),
          )
        character.State(..entered.character, action_sets: saved)
      }
    }
    let #(_, outs) =
      stepped(state:, rules:, messages: [
        #(0, credited_to(level: to, rose: True)),
      ])
    let assert [ToUnit(unit_message.Copy(change: LevelChanged(level:, ..), ..))] =
      outs
      as why
    assert level == to as why
    assert ability_points_support.points_in(frames: written(outs)) == points
      as why
  })
  // The second gain compares with the level the last gain left, 10, not the one the player
  // entered at, 9: a kill that makes no rise writes only its experience, and the rise to 11
  // sends its points though the first rise did.
  let #(entered, rules) = driver.a_character_of(class_id: 4, level: 9)
  let unit = entered.unit.address
  let #(first, outs) =
    stepped(state: entered.character, rules:, messages: [
      #(0, credited_to(level: 10, rose: True)),
    ])
  assert ability_points_support.points_in(frames: written(outs)) == [#(1, 1)]
    as "the rise to 10 sends the first point"
  let #(first, _) =
    stepped(state: first, rules:, messages: [
      #(0, character_message.Applied(from: unit, kind: LevelKind, revision: 1)),
    ])
  let #(same_level, outs) =
    stepped(state: first, rules:, messages: [
      #(0, credited_to(level: 10, rose: False)),
    ])
  assert driver.written_ids(outs:) == [0x01AC]
    as "a kill that makes no rise writes only its experience"
  let #(_, outs) =
    stepped(state: same_level, rules:, messages: [
      #(0, credited_to(level: 11, rose: True)),
    ])
  assert ability_points_support.points_in(frames: written(outs)) == [#(2, 2)]
    as "the rise from 10 to 11 sends its points after the level, though the first rise already did: it compares with the level the last gain left"
}

// ---- the quest log the Holocrypt's join does not send again ----

/// 0x176 {Spell4 40471, kind 2, objective 13884, add 1}: the button of quest 7618's open cast
/// objective.
fn button_body() -> BitArray {
  message_support.packed([#(18, 40_471), #(3, 2), #(32, 13_884), #(1, 1)])
}

pub fn world_entry_quest_log_rows_1_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let character =
    world_entry_support.character(class: 2, faction: 166, level: 1)
  // The quests the player holds, and what the join sends of them.
  let rows = [
    #(
      [quest_support.accepted(quest_id: quest_support.daily, progress: [1])],
      None,
      "a log with an accepted quest",
    ),
    #(
      [quest_support.accepted(quest_id: 7618, progress: [0])],
      Some(button_body()),
      "quest 7618's objective 13884 is a type 11 cast of Spell4 40471, open: the join gives its button again, because the 0xAD of the join empties the client's shortcuts (0x1403ba4a0)",
    ),
  ]
  list.each(rows, fn(row) {
    let #(quests, button, why) = row
    let #(_, played, entered) =
      world_entry_support.entry_at_played(
        tables:,
        character:,
        items: [],
        quests:,
        now: world_entry_support.now(),
      )
    let frames = world_entry_support.rejoining_from(character: played, entered:)
    let ids = cast_support.ids(frames:)
    assert !list.contains(ids, 0x035F)
      as {
        why
        <> ": quest_log.process_wide, the client keeps its quest log across the join, so a second 0x35F would add to it again"
      }
    case button {
      Some(body) -> {
        assert world_entry_support.only_frame(frames:, message_id: 0x0176).body
          == body
          as why
      }
      None -> {
        assert !list.contains(ids, 0x0176) as why
      }
    }
  })
}

// ---- a kill's experience across a camp and a second entry ----

/// A kill of the Beast (Creature2 73464, level 1) the unit at `from` tells the character.
fn killed_by(from from: unit_address.UnitAddress) -> character_message.Message {
  character_message.Event(
    from:,
    facts: facts_support.none(),
    event: character_message.Killed(credit: Credit(
      unit_id: 7,
      creature_id: Creature2Id(73_464),
      faction_id: Faction2Id(0),
      level: 1,
      place: place_support.live_character_place(),
      corpse_for_ms: 60_000,
    )),
  )
}

/// The asks among the outs.
fn asks(outs outs: List(Out)) -> List(Out) {
  list.filter(outs, fn(out) {
    case out {
      character_rule.Ask(..) -> True
      _ -> False
    }
  })
}

pub fn experience_flow_rows_1_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_medic_at(level: 1)
  let unit = entered.unit.address
  // 650 experience at level 1: a kill of 5 reaches 655, the least experience of level 2
  // (XpPerLevel.minXpForLevel).
  let at_650 = character.State(..entered.character, experience: 650)
  let report =
    unit_report.Report(
      revision: 1,
      place: entered.unit.entered_at,
      health: Some(100),
    )
  // The stay rule: a kill told by the unit of the present stay is a gain (the amount is the
  // formula of `experience_test`: round(100 x 0.25 x 0.2 x 1) = 5 for a level 1 player and a
  // level 1 Beast); one told by the unit of an earlier stay, or by the unit a camp is leaving,
  // changes nothing.
  let #(gained, outs) =
    stepped(state: at_650, rules:, messages: [#(0, killed_by(from: unit))])
  assert cast_support.ids(frames: written(outs)) == [0x01AC]
    as "the kill of the present stay's unit gives its experience"
  assert gained.experience == 655
  let earlier = map_support.address(number: 99)
  let #(unchanged, outs) =
    stepped(state: at_650, rules:, messages: [#(0, killed_by(from: earlier))])
  assert cast_support.ids(frames: written(outs)) == [] && unchanged == at_650
    as "a credit of an earlier stay's unit writes nothing and changes nothing"
  let #(camping, _) =
    stepped(state: at_650, rules:, messages: [
      #(0, character_message.Save(then: after_save.Camped)),
    ])
  let assert Some(character.Pulling(request:, ..)) = camping.pulling
    as "the camp pulls the unit's report"
  let #(saving, asked) =
    stepped(state: camping, rules:, messages: [
      #(0, character_message.Reported(from: unit, request:, report:)),
    ])
  assert list.length(asks(outs: asked)) == 1 as "the camp's report is saved"
  let #(camped, _) =
    stepped(state: saving, rules:, messages: [
      #(
        0,
        character_message.Answered(
          outcome: character_ask.Answered(answer: store.ForMove(
            answer: store.PlaceSaved,
          )),
        ),
      ),
    ])
  let #(after, outs) =
    stepped(state: camped, rules:, messages: [#(0, killed_by(from: unit))])
  assert cast_support.ids(frames: written(outs)) == [] && after == camped
    as "a credit for a player who left writes nothing and changes nothing"
  // The camp's save keeps the experience and the level the kill made, which the next entry
  // reads: the 0x25E of an entry carries the experience it is given (`opcode.0x25e`).
  let #(risen, _) =
    stepped(state: at_650, rules:, messages: [
      #(
        0,
        character_message.Credited(
          credited: Credited(
            progress: Progress(experience: 655, level: 2, rest_experience: 0),
            effects: [
              GainSent(gain: 5, rest: 0, kind: 2, unit_id: 7),
              LevelRose(level: 2),
            ],
          ),
        ),
      ),
    ])
  let #(pulling, _) =
    stepped(state: risen, rules:, messages: [
      #(0, character_message.Save(then: after_save.Camped)),
    ])
  let assert Some(character.Pulling(request:, ..)) = pulling.pulling
    as "the camp pulls the unit's report"
  let #(_, saving) =
    stepped(state: pulling, rules:, messages: [
      #(0, character_message.Reported(from: unit, request:, report:)),
    ])
  let assert [
    character_rule.Ask(
      request: store.Move(store.SavePlace(experience:, level:, ..)),
      ..,
    ),
  ] = asks(outs: saving)
    as "the camp asks the store to save the place"
  assert #(experience, level) == #(655, 2)
    as "the camp's save asks the store to keep the experience and the level the kill made"
  let tables = character_tables.shared()
  let character =
    world_entry_support.character(class: 4, faction: 166, level: 2)
  let assert #(_, world_entry.Join(state:, ..)) =
    world_entry_support.loaded_holding(
      tables:,
      character:,
      items: [],
      saved_experience: Some(655),
      quests: [],
    )
    as "the store's answer leads to the join"
  let played =
    world_entry_support.played_in(joined: world_entry_support.joined_state(
      state:,
      tables:,
      character:,
      place: world_entry_support.join_place(),
      now: world_entry_support.now(),
    ))
  let assert [sent] =
    game_connection_support.decoded(
      world_entry_support.frames_of(effects: played.effects),
      player_character_state.message_id,
      player_character_state.decode,
    )
    as "the second entry sends its one 0x25E"
  assert sent.experience == 655
    as "opcode.0x25e: the 0x25E carries the experience the camp saved"
}

// ---- the properties a level rise moves ----

/// The Engineer of the given level that enters the world holding these items and a rise to
/// `to`: the properties of the 0x93A its unit writes when it takes the character's level copy,
/// and the news its viewers are told.
fn properties_of_a_rise(
  level level: Int,
  items items: List(store.HeldItem),
  to to: Int,
) -> #(List(List(UnitProperty)), List(unit_news.News)) {
  let tables = character_tables.shared()
  let character = world_entry_support.character(class: 2, faction: 166, level:)
  let #(_, played, entered) =
    world_entry_support.entry_at_played(
      tables:,
      character:,
      items:,
      quests: [],
      now: world_entry_support.now(),
    )
  let rules = world_entry_support.character_rules(character: played, tables:)
  let #(_, outs) =
    stepped(state: played, rules:, messages: [
      #(
        0,
        character_message.Credited(
          credited: Credited(
            progress: Progress(experience: 3000, level: to, rest_experience: 0),
            effects: [
              GainSent(gain: 5, rest: 0, kind: 2, unit_id: 7),
              LevelRose(level: to),
            ],
          ),
        ),
      ),
    ])
  let assert [
    ToUnit(unit_message.Copy(
      revision:,
      change: LevelChanged(..) as change,
      before:,
      ..,
    )),
  ] = outs
    as "the rise is one level copy"
  let assert Ok(done) =
    connection_copy.applied(
      entered:,
      unit_settings: world_entry_support.unit_settings(),
      now: world_entry_support.now(),
      revision:,
      change:,
      before:,
    )
    as "the unit takes the copy"
  let written =
    game_connection_support.decoded(
      unit_out.frames(outs: done.outs),
      unit_properties_changed.message_id,
      unit_properties_changed.decode,
    )
  let told =
    list.filter_map(done.outs, fn(out) {
      case out {
        unit_out.TellMap(connection_exchange.AskGame(exchange.TellBroadcast(
          news:,
          ..,
        ))) -> Ok(news.news)
        _ -> Error(Nil)
      }
    })
  #(list.map(written, fn(message) { message.properties }), told)
}

pub fn level_rows_1_test() -> Nil {
  use <- owned_test.run(60_000)
  // The Engineer's Base Health (property 7) is the CreatureLevel row of its level plus its worn
  // items': rows 1 and 2 give 135.97 and 216.533 (`table_rows -- CreatureLevel 1 2`,
  // unitPropertyValue07), and the Novice set's 600 makes 817 (816.533 rounded) at level 2.
  let #(written, told) =
    properties_of_a_rise(
      level: 1,
      items: world_entry_support.novice_items(
        character: world_entry_support.character(
          class: 2,
          faction: 166,
          level: 1,
        ),
      ),
      to: 2,
    )
  let base_health = game_connection_support.property(id: 7, number: 817.0)
  assert written == [[base_health]]
    as "0x93a {7 = 817}, and nothing else: only the level's property moves"
  assert list.contains(
    told,
    unit_news.PropertiesChanged(properties: [base_health]),
  )
    as "the map is told the same entry, to relay to each viewer"
  // Item2 27106 is a level-scaled heavy armor chest (flags bit 3) worn in the chest slot over
  // the Novice set without its chest, by a level 3 player who rises to level 4 (XpPerLevel
  // .minXpForLevel 2860). The 0x93a holds every property the level moved: Base Health, the
  // armor's budget property 34 and its Assault Rating and Armor, each at level 4. Base Health
  // is CreatureLevel row 4's 569.698, the Novice set without the chest's 450 and the armor's
  // 300, rounded: 1320. The armor's values at level 4 are the emulator run `scaled_fill.py
  // 27106 4 4 0 0 0 0 0 0` (FillItemInfo 0x1404445d0, then BuildItemProperties 0x14040c310 with
  // the scaling words 0 and 1 set to 4): 34 = 111.25, Assault Rating 18.0 over the set's
  // 194.0625, Armor 125.0 over its 187.5, Base Health 300.0.
  let character =
    world_entry_support.character(class: 2, faction: 166, level: 3)
  let worn =
    list.filter(world_entry_support.novice_items(character:), fn(item) {
      item.bag_index != 0
    })
  let #(written, _) =
    properties_of_a_rise(
      level: 3,
      items: [
        store.HeldItem(
          item_guid: 9,
          item2_id: Item2Id(fixture_tables.root(table: "Item2", id: 27_106)),
          location: 0,
          bag_index: 0,
          stack_count: 1,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
            refund: None,
          ),
        ),
        ..worn
      ],
      to: 4,
    )
  assert written
    == [
      [
        game_connection_support.property(id: 7, number: 1320.0),
        game_connection_support.property(id: 34, number: 111.25),
        game_connection_support.property(id: 35, number: 212.0625),
        game_connection_support.property(id: 42, number: 312.5),
      ],
    ]
    as "0x93a: Base Health, the budget property, the Assault Rating and the Armor of the level-scaled chest at level 4, and nothing else"
}

// ---- the ability book on a level rise ----

/// The abilities a rise of a character of the class from `from` to `to` grants, as the frames
/// the level copy carries after the level.
fn granted_by_a_rise(
  class_id class_id: Int,
  from from: Int,
  to to: Int,
) -> List(Frame) {
  let #(entered, rules) = driver.a_character_of(class_id:, level: from)
  let #(_, outs) =
    stepped(state: entered.character, rules:, messages: [
      #(0, credited_to(level: to, rose: True)),
    ])
  written(outs)
}

/// The press of the bag slot by the player the entry builds at the class and level, on the
/// committed rows: the results the cast rule refuses it with and the ids of the frames it writes.
fn pressed_at_entry(
  class_id class_id: Int,
  level level: Int,
  bag_index bag_index: Int,
) -> #(List(Int), List(Int)) {
  let #(_, _, entered) = world_entry_support.entering_played(class_id:, level:)
  let caster = casting.caster_of(tables: character_tables.shared(), entered:)
  let #(_, effects) =
    cast_support.pressed_in(
      plans: unit_settings.held_plans(
        unit_settings: world_entry_support.unit_settings(),
        entered:,
      ),
      state: cast_state.new(),
      caster:,
      bag_index:,
      target: 0,
      at: 1000,
    )
  #(
    cast_support.refusal_results(effects:),
    cast_support.ids(frames: cast_support.writes(effects:)),
  )
}

pub fn experience_book_rows_1_test() -> Nil {
  use <- owned_test.run(60_000)
  // The Medic's second rise, 4 to 5, grants only the level it crosses: SpellLevel 1087 is the
  // level 5 row and goes in slot 6, the slot after the first rise's (SpellLevel 614, slot 5,
  // after the three abilities, the innate and the Recall Ability item), and nothing the first
  // rise sent is sent again.
  let #(entered, rules) = driver.a_character_of(class_id: 4, level: 3)
  let #(first, outs) =
    stepped(state: entered.character, rules:, messages: [
      #(0, credited_to(level: 4, rose: True)),
    ])
  assert list.map(book_support.added_in(frames: written(outs)), fn(added) {
      #(added.bag_index, added.base)
    })
    == [#(5, 26_038)]
    as "the first rise grants SpellLevel 614's base at slot 5"
  let #(first, _) =
    stepped(state: first, rules:, messages: [
      #(
        0,
        character_message.Applied(
          from: entered.unit.address,
          kind: LevelKind,
          revision: 1,
        ),
      ),
    ])
  let #(_, outs) =
    stepped(state: first, rules:, messages: [
      #(0, credited_to(level: 5, rose: True)),
    ])
  let frames = written(outs)
  assert cast_support.ids(frames:) == [0x01AC, 0x0111, 0x01A0]
    as "one ability and one book entry for the one level crossed"
  assert list.map(book_support.added_in(frames:), fn(added) {
      #(added.bag_index, added.base)
    })
    == [#(6, 25_692)]
    as "SpellLevel 1087 is the level 5 row and goes in slot 6"
  assert book_support.tiers_in(frames:)
    == book_support.tiers_of(bases: [25_692])
    as "nothing the first rise sent is sent again"
  // The Medic's 5 to 6 gives 25530 at slot 7 (SpellLevel 1191, Mending Probes), 25579 at
  // slot 8 (1194, Crisis Wave) and 38210 at slot 9 (1221, Emission), each with a plan. The
  // Spellslinger's 5 to 6 gives 23012 (SpellLevel 1155, Runic Healing, Spell4 38507), which
  // has none: its Spell4 row 70180 holds a VitalModifier of vital 9, which the plan does not
  // read. The table says the player holds it, so it is granted, and its press is refused
  // unknown (opcode.0x7fc, result 4).
  let frames = granted_by_a_rise(class_id: 4, from: 5, to: 6)
  assert list.map(book_support.added_in(frames:), fn(added) { added.bag_index })
    == [7, 8, 9]
    as "all three are granted"
  assert book_support.tiers_in(frames:)
    == book_support.tiers_of(bases: [25_530, 25_579, 38_210])
    as "and their book entry is sent"
  list.each([7, 8, 9], fn(bag_index) {
    let #(refused, started) =
      pressed_at_entry(class_id: 4, level: 6, bag_index:)
    assert refused == []
      as "opcode.0x7fc: the press of a granted ability that has a plan is not refused unknown"
    assert list.contains(started, 0x07FD)
      as "opcode.0x7fd: the press starts its cast"
  })
  let runic_healing =
    list.find(
      book_support.added_in(frames: granted_by_a_rise(
        class_id: 7,
        from: 5,
        to: 6,
      )),
      fn(added) { added.base == 23_012 },
    )
  let assert Ok(runic_healing) = runic_healing
    as "the 5 to 6 rise grants Runic Healing, Spell4Base 23012"
  assert pressed_at_entry(
      class_id: 7,
      level: 6,
      bag_index: runic_healing.bag_index,
    ).0
    == [4]
    as "opcode.0x7fc: Runic Healing is granted, since the table says the player holds it, and its press has no plan, so it is refused unknown (result 4)"
  // The new ability is in the caster's bag and the ability-known prerequisite's book in the
  // same session: the Spellslinger's slot 5 holds nothing at level 3 and SpellLevel 1012's base
  // after the rise to 4, with the alternate Spell4 34756 names, base 54909, in the book.
  let tables = character_tables.shared()
  let held = fn(level) {
    let #(_, entered) =
      world_entry_support.entry(
        tables:,
        character: world_entry_support.character(class: 7, faction: 166, level:),
      )
    #(
      casting.caster_of(tables:, entered:),
      prerequisite_player.checker_of(entered:),
    )
  }
  let #(before, before_checker) = held(3)
  let #(after, after_checker) = held(4)
  assert list.drop(before.abilities, 5) == []
    as "before the rise the bag holds the three abilities, the innate and the Recall Ability item"
  assert list.drop(after.abilities, 5) == [Spell4BaseId(20_718)]
    as "after it, the level 4 ability is at bag index 5 (SpellLevel 1012)"
  assert !list.contains(before.book, Spell4BaseId(20_718))
    && !list.contains(before_checker.book, Spell4BaseId(20_718))
    as "the book held neither the base nor its alternate before"
  assert list.contains(after.book, Spell4BaseId(20_718))
    && list.contains(after.book, Spell4BaseId(54_909))
    && list.contains(after_checker.book, Spell4BaseId(20_718))
    as "the cast rule's book holds the base and its alternate, and the ability-known prerequisite's holds the base"
  assert pressed_at_entry(class_id: 7, level: 3, bag_index: 5).0 == [4]
    as "opcode.0x7fc: slot 5 holds nothing at level 3, so the press is refused unknown"
  let #(refused, started) =
    pressed_at_entry(class_id: 7, level: 4, bag_index: 5)
  assert refused == [] && list.contains(started, 0x07FD)
    as "opcode.0x7fd: after the rise the press at slot 5 starts the plan-built cast"
}

// ---- the tutorial chain ----

/// The player the map's answer puts in the world when the character stands at `place` and the
/// store holds these quests, with the tutorial chain of the client's tables.
fn entering_with_the_chain(
  tables tables: table_store.Tables,
  place place: start_place.Place,
  quests quests: List(store.QuestRow),
) -> world_entry_support.Played {
  let character =
    store.Character(
      ..world_entry_support.character(
        class: 2,
        faction: faction_level.exile_faction,
        level: 1,
      ),
      place: Some(place),
    )
  let assert #(_, world_entry.Join(state:, ..)) =
    world_entry_support.loaded_holding(
      tables:,
      character:,
      items: [],
      saved_experience: None,
      quests:,
    )
    as "the store's answer leads to the join"
  let unit =
    unit_support.novice_unit(tables:, character:, place:, unit_id: 1, body: [])
  let assert Ok(joined) =
    world_entry.joined(
      state:,
      answer: map_message.Joined(
        unit: player_unit.create(unit:, realm_id: 1),
        loadout: player_unit.loadout(unit:),
        address: map_support.address(number: 1),
        incarnation: 1,
        clock_origin_ms: 0,
      ),
      realm_id: 1,
      next_whisper: 1,
      numbers: spawn_support.numbers,
      chain: tutorial_support.chain(),
      arrival_objectives: set.new(),
      scripts: objective.no_rows(),
      held_objectives: set.new(),
      tables:,
      origin: world_entry_support.origin(),
      now: world_entry_support.now(),
    )
    as "the map's answer to the join is the one world entry asked for"
  world_entry_support.played_in(joined:)
}

/// Every 0x35C among the frames, in order, as (quest, state).
fn states_written(frames frames: List(Frame)) -> List(#(Int, Int)) {
  game_connection_support.decoded(
    frames,
    quest_state.message_id,
    quest_state.decode,
  )
  |> list.map(fn(state) { #(state.quest_id, state.state) })
}

/// The quest ids the 0x35F among the frames holds as active.
fn active_in_log(frames frames: List(Frame)) -> List(Int) {
  let assert [log] =
    game_connection_support.decoded(
      frames,
      quest_log_message.message_id,
      quest_log_message.decode,
    )
    as "one 0x35F"
  list.map(log.active, fn(quest) { quest.quest_id })
}

/// The quest rows the character's next save keeps, as (quest, state).
fn saved_states(played played: character.State) -> List(#(Int, Int)) {
  list.map(quest_log.rows(log: played.quests, now_ms: 0), fn(row) {
    #(row.quest_id, quest_support.state_of(row))
  })
}

/// The frames the server's completion of the quests a character owes writes: the rule asks
/// the store, which saves it, and the answer is written.
fn completed_by_the_server(
  played played: world_entry_support.Played,
  tables tables: table_store.Tables,
) -> #(character.State, List(Frame)) {
  let rules =
    character_rule.Rules(
      ..world_entry_support.character_rules(
        character: played.character,
        tables:,
      ),
      quests: character_rule.QuestRules(
        ..world_entry_support.quest_rules(),
        tutorial_chain: tutorial_support.chain(),
      ),
    )
  let facts = facts_support.none()
  let #(asking, outs) =
    stepped(state: played.character, rules:, messages: [
      #(0, character_message.Completing(facts:)),
    ])
  let #(asking, outs) = case outs {
    [character_rule.Draw(count:)] -> {
      let bits = count * 8
      stepped(state: asking, rules:, messages: [
        #(0, character_message.Drawn(entropy: <<0:size(bits)>>)),
      ])
    }
    _ -> #(asking, outs)
  }
  let assert [
    character_rule.Ask(request: store.Items(store.TurnInQuest(..)), ..),
  ] = outs
    as "the server's completion asks the store like a turn-in"
  let #(done, outs) =
    stepped(state: asking, rules:, messages: [
      #(
        0,
        character_message.Answered(
          outcome: character_ask.Answered(
            answer: store.ForItems(
              answer: store.TurnedIn(
                credits: 0,
                made: [],
                account_currencies: [],
              ),
            ),
          ),
        ),
      ),
    ])
  #(done, written(outs))
}

pub fn tutorial_rows_1_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let training = world_entry_support.join_place()
  // WorldLocation2 8223 (the Crimson Isle terminal's landing of the departures): World 870, a
  // world that is not World 3460.
  let elsewhere =
    place_support.at(world_id: 870, world_zone_id: 1236, x: 1.0, y: 2.0, z: 3.0)
  // opcode.0x35c.add_unaccepted: the server adds a quest no giver starts with 0x35c {quest,
  // 1, 0}, which the client takes with no dialog. 0x35f replaces the whole log, so the grant
  // follows it (opcode.0x35f.entry_order). Quest2 10513 and 10527 are giver-less quests of
  // the Exile (questPlayerFactionEnum 0), 10513 first and 10527 once 10513 is completed.
  let played = entering_with_the_chain(tables:, place: training, quests: [])
  let frames = world_entry_support.frames_of(effects: played.effects)
  assert list.filter(cast_support.ids(frames:), fn(id) {
      id == 0x035F || id == 0x035C
    })
    == [0x035F, 0x035C]
    as "opcode.0x35f.entry_order: the log, then the one grant after it"
  assert active_in_log(frames:) == []
    as "the log the client is told holds no quest: 10513 follows it"
  assert states_written(frames:) == [#(10_513, 1)]
    as "opcode.0x35c.add_unaccepted: 10513, the Exile's first tutorial quest, in state 1"
  assert saved_states(played: played.character) == [#(10_513, 1)]
    as "the grant is on the log the next save keeps: the quest Accepted"
  let relog =
    entering_with_the_chain(
      tables:,
      place: training,
      quests: quest_log.rows(log: played.character.quests, now_ms: 0),
    )
  let frames = world_entry_support.frames_of(effects: relog.effects)
  assert active_in_log(frames:) == [10_513] as "a relog's 0x35F holds 10513"
  assert states_written(frames:) == [] as "a relog gives no second copy"
  // Only an entry into World 3460 gives the first tutorial quest.
  let away = entering_with_the_chain(tables:, place: elsewhere, quests: [])
  let frames = world_entry_support.frames_of(effects: away.effects)
  assert list.contains(cast_support.ids(frames:), 0x035F)
    as "the entry tells the client its log"
  assert states_written(frames:) == []
    as "only an entry into World 3460 gives the first tutorial quest"
  // 10513 is Completed and 10527 is held by no row: it is given at the entry.
  let next =
    entering_with_the_chain(tables:, place: training, quests: [
      quest_support.completed(quest_id: 10_513, at: 1_700_000_000),
    ])
  assert states_written(frames: world_entry_support.frames_of(
      effects: next.effects,
    ))
    == [#(10_527, 1)]
    as "a relog after a completion with no grant gives the next"
  // 10513 is saved Achieved, as a player leaves it whose last objective is done and whose
  // connection ended before the server completed it; no creature receives it. The entry gives
  // nothing and the server completes it: 10513 Completed, then 10527 given at once.
  let owed =
    entering_with_the_chain(tables:, place: training, quests: [
      quest_turn_in_support.achieved(quest_id: 10_513),
    ])
  assert states_written(frames: world_entry_support.frames_of(
      effects: owed.effects,
    ))
    == []
    as "10513 is held: the entry gives nothing and owes the server's completion"
  assert owed.character.completing == [10_513]
    as "the character owes the server's completion of 10513"
  let #(completed, frames) = completed_by_the_server(played: owed, tables:)
  assert states_written(frames:) == [#(10_513, 3), #(10_527, 1)]
    as "10513 Completed, then 10527 given at once"
  assert saved_states(played: completed) == [#(10_513, 3), #(10_527, 1)]
    as "the next save holds 10513 Completed and 10527 Accepted"
  // Quest 5859 is Achieved in the saved log and no creature receives it (the edit below), so
  // the server completes it. The Exile is outside World 3460, so the entry gave no tutorial
  // quest: the one thing that stops the first from being due after the completion is that
  // 5859 is not a quest of the chain.
  use tables <- quest_turn_in_support.with_changes(changes: [
    quest_turn_in_support.unreceived_5859(),
  ])
  let outside =
    entering_with_the_chain(tables:, place: elsewhere, quests: [
      quest_turn_in_support.achieved(quest_id: 5859),
    ])
  assert states_written(frames: world_entry_support.frames_of(
      effects: outside.effects,
    ))
    == []
    as "the entry gives no tutorial quest outside World 3460 and owes the server's completion"
  let #(_, frames) = completed_by_the_server(played: outside, tables:)
  assert states_written(frames:) == [#(5859, 3)]
    as "opcode.0x35c: 5859 Completed, and no state 1 after it"
}

// ---- the innate at the Holocrypt's join ----

pub fn innate_rows_1_test() -> Nil {
  use <- owned_test.run(60_000)
  // A camp or the Holocrypt drops the passive, so the next join starts it again, with the
  // innate's item and 0x19F sent as at a play: the join's burst holds 0x19F, and the unit it
  // builds wants the class's passive among its standing spells (Class.spell4IdInnateAbilityPassive00:
  // the Warrior's is Spell4 44926, of Spell4Base 29035).
  let tables = character_tables.shared()
  let #(_, played, entered) =
    world_entry_support.entering_played(class_id: 1, level: 1)
  let #(_, rejoined, effects) =
    world_entry_support.rejoined(character: played, entered:)
  assert list.contains(
    cast_support.ids(frames: world_entry_support.frames_of(effects:)),
    0x019F,
  )
    as "the join sends 0x19F again"
  let wanted =
    casting.wanted_of(
      entered: rejoined,
      tables:,
      plans: unit_settings.held_plans(
        unit_settings: world_entry_support.unit_settings(),
        entered: rejoined,
      ),
    )
  assert list.map(wanted.standing, fn(standing) {
      standing.spell.spell4_base_id.value
    })
    == [29_035]
    as "the rejoined player wants the Warrior's passive, so the unit starts it again"
}

// ---- the ability builder's save ----

/// The facts of the player's own unit with this life.
fn facts_of_a_player(
  dead dead: Bool,
  in_combat in_combat: Bool,
) -> unit_facts.Facts {
  unit_facts.Facts(
    ..facts_support.none(),
    life: unit_facts.OwnLife(dead:, in_combat:, saved_health: 100),
  )
}

/// The client's 0xB1 with this body, as the unit forwards it with the player's facts.
fn builder_save(
  body body: BitArray,
  facts facts: unit_facts.Facts,
) -> character_message.Message {
  character_message.Forwarded(
    seq: 1,
    intent: intent_character.ActionSetSaved(
      save: character_intent_support.action_set_save(body:),
    ),
    facts:,
  )
}

/// The result of the 0x019D a 0xB1 of this body is answered with, the player being alive and out
/// of combat unless said.
fn result_of(
  state state: State,
  rules rules: Rules,
  body body: BitArray,
  facts facts: unit_facts.Facts,
) -> Int {
  let #(_, outs) =
    stepped(state:, rules:, messages: [#(0, builder_save(body:, facts:))])
  limited.the_action_set(frames: written(outs)).result
}

/// The player of the scene.
fn tiered_or(
  what what: String,
  entered entered: driver.Player,
  tiered tiered: driver.Player,
) -> driver.Player {
  case what {
    "a saved bar" -> entered
    _ -> tiered
  }
}

/// The store's ask among the outs of a save the character took the unit's report for.
fn saved_action_sets(
  state state: State,
  rules rules: Rules,
  player player: driver.Player,
  begin begin: character_message.Message,
) -> store.ActionSets {
  let unit = player.unit.address
  let #(pulling, _) = stepped(state:, rules:, messages: [#(0, begin)])
  let report =
    unit_report.Report(
      revision: 1,
      place: player.unit.entered_at,
      health: Some(100),
    )
  let #(_, outs) = case pulling.pulling {
    Some(character.Pulling(request:, ..)) ->
      stepped(state: pulling, rules:, messages: [
        #(0, character_message.Reported(from: unit, request:, report:)),
      ])
    None -> #(pulling, [])
  }
  let assert [
    character_rule.Ask(
      request: store.Move(store.SavePlace(action_sets:, ..)),
      ..,
    ),
  ] = asks(outs:)
    as "the save asks the store to keep the place with the sets"
  action_sets
}

pub fn action_set_rows_1_test() -> Nil {
  use <- owned_test.run(60_000)
  let refused =
    limited.body(ids: [0, 0, 0, 0, 20_718, 0, 0, 0, 0, 0, 0, 0], set: 0)
  let alive = facts_of_a_player(dead: False, in_combat: False)
  // 0x1407580e0: the client refuses a save of a dead player (27) and one in combat (30) itself
  // and never sends them; slot 4 opens at level 5, so the body is refused 2 at level 4. The
  // character reads the player's life from the facts of its unit and its level from its own
  // state, so a level the session raised is read as it stands.
  let #(entered, rules) =
    driver.a_character_of(class_id: limited.spellslinger, level: 4)
  assert result_of(
      state: entered.character,
      rules:,
      body: refused,
      facts: alive,
    )
    == 2
    as "slot 4 opens at level 5"
  assert result_of(
      state: entered.character,
      rules:,
      body: limited.hex(limited.save_a),
      facts: facts_of_a_player(dead: True, in_combat: False),
    )
    == 27
    as "a dead player: the character reads the player's life from the unit's facts"
  assert result_of(
      state: entered.character,
      rules:,
      body: limited.hex(limited.save_a),
      facts: facts_of_a_player(dead: False, in_combat: True),
    )
    == 30
    as "a player in combat"
  // A player of level 3 who rises to level 4 in the session: the same save is refused and then
  // taken.
  let #(at_three, rules_three) =
    driver.a_character_of(class_id: limited.spellslinger, level: 3)
  assert result_of(
      state: at_three.character,
      rules: rules_three,
      body: limited.hex(limited.save_a),
      facts: alive,
    )
    == 2
    as "at level 3 slot 3 is not open"
  let #(risen, _) =
    stepped(state: at_three.character, rules: rules_three, messages: [
      #(0, credited_to(level: 4, rose: True)),
      #(
        0,
        character_message.Applied(
          from: at_three.unit.address,
          kind: LevelKind,
          revision: 1,
        ),
      ),
    ])
  assert result_of(
      state: risen,
      rules: rules_three,
      body: limited.hex(limited.save_a),
      facts: alive,
    )
    == 1
    as "after the rise slot 3 is open: the character reads the level it holds"
  // A Stalker of level 9 picks AMP 770 (cost 1): the level gives no power, so the pick is refused
  // 31 with the held list sent again; after the rise to level 10 (7 power, GameFormula 942) the
  // same body is accepted.
  let pick = limited.amps_body(class_id: 5, amp_ids: [770])
  let #(stalker, rules_stalker) = driver.a_character_of(class_id: 5, level: 9)
  let #(_, outs) =
    stepped(state: stalker.character, rules: rules_stalker, messages: [
      #(0, builder_save(body: pick, facts: alive)),
    ])
  assert limited.the_action_set(frames: written(outs)).result == 31
    as "the total power at level 9 is 0"
  assert limited.amp_lists_in(frames: written(outs)) == [#(0, [])]
    as "nothing is held, so the list is empty"
  let #(stalker_risen, _) =
    stepped(state: stalker.character, rules: rules_stalker, messages: [
      #(0, credited_to(level: 10, rose: True)),
      #(
        0,
        character_message.Applied(
          from: stalker.unit.address,
          kind: LevelKind,
          revision: 1,
        ),
      ),
    ])
  let #(_, outs) =
    stepped(state: stalker_risen, rules: rules_stalker, messages: [
      #(0, builder_save(body: pick, facts: alive)),
    ])
  assert limited.the_action_set(frames: written(outs)).result == 1
    as "after the rise the level gives 7 power: the character reads its level"
  assert limited.amp_lists_in(frames: written(outs)) == [#(0, [770])]
  // Every save of the place carries the sets the character holds: a saved bar, a bar and a
  // tier, a bar and four AMPs, and what the player never saved (the class's own bar is the
  // default, so no row; no tier, no AMP).
  let ends = [
    #(
      "the 60 s timer",
      character_message.Timer(timer: character_message.SaveTimer),
    ),
    #("the camp", character_message.Save(then: after_save.Camped)),
  ]
  let #(tiered, tiered_rules) =
    driver.a_character_of(class_id: limited.spellslinger, level: 10)
  let scenes = [
    #(
      "a saved bar",
      entered.character,
      rules,
      limited.hex(limited.save_a),
      limited.with_rows(
        slots: limited.rows_of(set: 0, ids: limited.ids_a),
        tiers: [],
        amps: [],
      ),
    ),
    #(
      "a saved bar and a tier",
      tiered.character,
      tiered_rules,
      limited.tiering([#(27_638, 2)]),
      store.ActionSets(
        slots: limited.rows_of(set: 0, ids: limited.ids_a),
        tiers: [
          store.AbilityTierRow(action_set: 0, spell4_base_id: 27_638, tier: 2),
        ],
        amps: [],
      ),
    ),
  ]
  list.each(scenes, fn(scene) {
    let #(what, state, scene_rules, body, expected) = scene
    let #(saved, _) =
      stepped(state:, rules: scene_rules, messages: [
        #(0, builder_save(body:, facts: alive)),
      ])
    list.each(ends, fn(end) {
      let #(why, begin) = end
      assert saved_action_sets(
          state: saved,
          rules: scene_rules,
          player: tiered_or(what, entered, tiered),
          begin:,
        )
        == expected
        as { what <> ", " <> why }
    })
  })
  // A player who saved nothing saves no row (the class's bar stays the default), no tier row
  // and no AMP row.
  assert saved_action_sets(
      state: tiered.character,
      rules: tiered_rules,
      player: tiered,
      begin: character_message.Timer(timer: character_message.SaveTimer),
    )
    == limited_action_set.rows(saved: limited_action_set.none())
    as "a player who saved nothing saves no row"
  // A tier returned to 1 is no row: the next save carries the bar and an empty tier list, which
  // deletes the stored row.
  let #(tier_saved, _) =
    stepped(state: tiered.character, rules: tiered_rules, messages: [
      #(0, builder_save(body: limited.tiering([#(27_638, 2)]), facts: alive)),
    ])
  let #(returned, _) =
    stepped(state: tier_saved, rules: tiered_rules, messages: [
      #(0, builder_save(body: limited.tiering([#(27_638, 1)]), facts: alive)),
    ])
  assert saved_action_sets(
      state: returned,
      rules: tiered_rules,
      player: tiered,
      begin: character_message.Timer(timer: character_message.SaveTimer),
    )
    == limited.with_rows(
      slots: limited.rows_of(set: 0, ids: limited.ids_a),
      tiers: [],
      amps: [],
    )
    as "a tier returned to 1 is no row: the next save carries the bar and an empty tier list"
  // A refusal leaves the rows as they were: the next save carries the rows of the set before it.
  let #(after_a, _) =
    stepped(state: entered.character, rules:, messages: [
      #(0, builder_save(body: limited.hex(limited.save_a), facts: alive)),
    ])
  let #(after_refusal, _) =
    stepped(state: after_a, rules:, messages: [
      #(0, builder_save(body: refused, facts: alive)),
    ])
  assert saved_action_sets(
      state: after_refusal,
      rules:,
      player: entered,
      begin: character_message.Timer(timer: character_message.SaveTimer),
    )
    == limited.with_rows(
      slots: limited.rows_of(set: 0, ids: limited.ids_a),
      tiers: [],
      amps: [],
    )
    as "a refused save leaves what the next place save carries unchanged"
  let #(from_nothing, _) =
    stepped(state: entered.character, rules:, messages: [
      #(0, builder_save(body: refused, facts: alive)),
    ])
  assert saved_action_sets(
      state: from_nothing,
      rules:,
      player: entered,
      begin: character_message.Timer(timer: character_message.SaveTimer),
    )
    == limited_action_set.rows(saved: limited_action_set.none())
    as "a refusal from no saved set leaves no rows to save"
}

// ---- what the unit does with the bars a save changed ----

/// The unit of a character of the class and level after it takes the copy of the bars the
/// 0xB1 of this body makes, the frames it writes with the copy's own, and the lines it logs.
fn unit_after_a_builder_save(
  class_id class_id: Int,
  level level: Int,
  body body: BitArray,
) -> #(unit_state.State, List(Frame), List(Frame), List(String), Bool) {
  let #(entered, rules) = driver.a_character_of(class_id:, level:)
  let #(_, outs) =
    stepped(state: entered.character, rules:, messages: [
      #(
        0,
        builder_save(
          body:,
          facts: facts_of_a_player(dead: False, in_combat: False),
        ),
      ),
    ])
  let assert [ToUnit(unit_message.Copy(revision:, change:, before:, ..))] = outs
    as "the save changes the bars: one copy"
  let unit_settings = world_entry_support.unit_settings()
  let now = world_entry_support.now()
  // The unit starts its standing spells at the entry, before any save.
  let #(standing_at_entry, _) =
    casting.standing_changed(entered: entered.unit, unit_settings:, now:)
  let assert Ok(done) =
    connection_copy.applied(
      entered: standing_at_entry,
      unit_settings:,
      now:,
      revision:,
      change:,
      before:,
    )
    as "the unit takes the copy"
  let #(unit, standing) =
    casting.standing_changed(entered: done.state, unit_settings:, now:)
  #(
    unit,
    before,
    unit_out.frames(outs: standing),
    list.filter_map(standing, fn(out) {
      case out {
        unit_out.Log(level: LogWarning, text:) -> Ok(text)
        _ -> Error(Nil)
      }
    }),
    done.standing,
  )
}

pub fn action_set_copy_rows_1_test() -> Nil {
  use <- owned_test.run(60_000)
  // A level 10 Stalker picks the chain of category 3 and its tier 1 AMP 863 (7 of 7 power): AMP
  // 770, 771, 772 and 863 name Spell4 56845, 56846, 56847 and 59436 (`EldanAugmentation`). The
  // spells start after the answer, in AMP id order, and 59436's Proxy (Spell4Effects 208250)
  // starts 79230 on the caster; none starts before the answer.
  let #(_, answer, standing, _, follows) =
    unit_after_a_builder_save(
      class_id: 5,
      level: 10,
      body: limited.amps_body(class_id: 5, amp_ids: [770, 771, 772, 863]),
    )
  assert follows as "the picked AMPs change the standing spells"
  assert game_connection_support.started_spells(frames: answer) == []
    as "none starts before the answer"
  assert game_connection_support.started_spells(frames: standing)
    == [56_845, 56_846, 56_847, 59_436, 79_230]
    as "then the spells of the picked AMPs start, in AMP id order"
  // A level 10 Esper (class 3) picks the chain of category 1 and AMP 440, whose spell 41594 the
  // plans leave out (GainAimNotRead): the pick is kept, the chain's spells start and one warning
  // names the spell.
  let #(_, _, standing, warnings, _) =
    unit_after_a_builder_save(
      class_id: 3,
      level: 10,
      body: limited.amps_body(class_id: 3, amp_ids: [447, 448, 449, 440]),
    )
  assert game_connection_support.started_spells(frames: standing)
    == [59_198, 59_199, 59_200]
    as "the three spells of the chain stand, 447, 448 and 449's"
  assert list.count(warnings, string.contains(_, "41594")) == 1
    as "the spell the plans leave out is warned about once"
  // Paralytic Surge's tiers 1 and 2 are Spell4 42352 and 51979 (`table_rows -- Spell4
  // spell4BaseIdBaseSpell=26543`): the unit that took the save of tier 2 (a Medic of level 10 has
  // 1 point; tier 2 needs level 10 and costs 1) casts the held tier's row.
  let tier_of_the_surge = fn(unit: unit_state.State) {
    let assert Ok(spell) =
      spell_plan.in_plans(
        plans: unit_settings.held_plans(
          unit_settings: world_entry_support.unit_settings(),
          entered: unit,
        ),
        base: Spell4BaseId(26_543),
      )
      as "Paralytic Surge is planned"
    spell.spell4_id.value
  }
  let #(entered, _) = driver.a_character_of(class_id: 4, level: 10)
  assert tier_of_the_surge(entered.unit) == 42_352
    as "the player holds tier 1: the press starts tier 1's row"
  let #(unit, _, _, _, follows) =
    unit_after_a_builder_save(
      class_id: 4,
      level: 10,
      body: limited.body_with(
        ids: [38_201, 16_322, 26_543, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        set: 0,
        tier_changes: [#(26_543, 2)],
        amp_ids: [],
      ),
    )
  assert !follows as "a tier changes no standing spell"
  assert tier_of_the_surge(unit) == 51_979
    as "the press after buying tier 2 starts the held tier's row 51979, not tier 1's 42352"
}

// ---- the quest deadline timer ----

/// The messages in order at a monotonic time (the clock the deadlines run on), and the outs of
/// the last.
fn stepped_ms(
  state state: State,
  rules rules: Rules,
  at ms: Int,
  messages messages: List(character_message.Message),
) -> #(State, List(Out)) {
  list.fold(messages, #(state, []), fn(so_far, message) {
    character_rule.step(
      state: so_far.0,
      rules:,
      now: Now(monotonic_ms: ms, filetime: world_entry_support.now().filetime),
      message:,
    )
  })
}

/// The moves of the quest deadline timer the outs make, in order.
fn deadline_moves(outs outs: List(Out)) -> List(deadline_timer.DeadlineTimer) {
  list.filter_map(outs, fn(out) {
    case out {
      character_rule.MovesDeadline(timer: character_rule.OfQuests, move:) ->
        Ok(move)
      _ -> Error(Nil)
    }
  })
}

/// The 0x35C states the outs write, as (quest, state).
fn states_of(outs outs: List(Out)) -> List(#(Int, Int)) {
  states_written(frames: written(outs))
}

/// What the unit's report after `state` pulled it leads to: the character asking the store to
/// save the place, and the quest rows it carries.
fn saving_after(
  state state: State,
  rules rules: Rules,
  player player: driver.Player,
  at ms: Int,
) -> #(State, List(store.QuestRow)) {
  let assert Some(character.Pulling(request:, ..)) = state.pulling
    as "the step pulls the unit's report"
  let #(saving, outs) =
    stepped_ms(state:, rules:, at: ms, messages: [
      character_message.Reported(
        from: player.unit.address,
        request:,
        report: unit_report.Report(
          revision: 1,
          place: player.unit.entered_at,
          health: Some(100),
        ),
      ),
    ])
  let assert [
    character_rule.Ask(request: store.Move(store.SavePlace(quests:, ..)), ..),
  ] = asks(outs:)
    as "the report is saved"
  #(saving, quests)
}

/// The quest rows the periodic save at a time asks the store to keep.
fn quests_of_the_save_at(
  state state: State,
  rules rules: Rules,
  player player: driver.Player,
  at ms: Int,
) -> List(store.QuestRow) {
  let #(pulling, _) =
    stepped_ms(state:, rules:, at: ms, messages: [
      character_message.Timer(timer: character_message.SaveTimer),
    ])
  saving_after(state: pulling, rules:, player:, at: ms).1
}

/// The save of a place the step pulled, answered: the character goes on taking the player's
/// messages.
fn after_the_save_answered(
  state state: State,
  rules rules: Rules,
  player player: driver.Player,
  at ms: Int,
) -> State {
  let #(saving, _) = saving_after(state:, rules:, player:, at: ms)
  stepped_ms(state: saving, rules:, at: ms, messages: [
    character_message.Answered(
      outcome: character_ask.Answered(answer: store.ForMove(
        answer: store.PlaceSaved,
      )),
    ),
  ]).0
}

fn abandoned(quest_id quest_id: Int) -> character_message.Message {
  let assert Ok(body) = quest_abandon.encode(QuestAbandon(quest_id:))
    as "a quest id fits the message"
  quest_forwarded(message_id: quest_abandon.message_id, body:)
}

/// The player's accept of quest 1872 from the communicator, a dialog accept: location 300 and
/// bag index -1 (`opcode.0x35b`).
fn accepts_1872() -> character_message.Message {
  let assert Ok(body) =
    quest_accept.encode(QuestAccept(
      item: ItemPlace(location: 300, bag_index: 4_294_967_295),
      quest_id: 1872,
    ))
    as "the dialog's accept fits the message"
  quest_forwarded(message_id: quest_accept.message_id, body:)
}

fn quest_forwarded(
  message_id message_id: Int,
  body body: BitArray,
) -> character_message.Message {
  character_message.Forwarded(
    seq: 1,
    intent: intent_character.Quest(asked: character_intent_support.quest(
      message_id:,
      body:,
    )),
    facts: facts_support.none(),
  )
}

/// The `0x35F` the entry writes: the quest ids with their milliseconds left.
fn ms_left_sent(frames frames: List(Frame)) -> List(#(Int, Int)) {
  let assert [log] =
    game_connection_support.decoded(
      frames,
      quest_log_message.message_id,
      quest_log_message.decode,
    )
    as "one 0x35F"
  list.map(log.active, fn(active) { #(active.quest_id, active.quest_ms_left) })
}

/// The timer the quest log starts for the character at the entry's clock (0 ms): its next
/// deadline.
fn timer_at_the_entry(
  player player: driver.Player,
) -> List(deadline_timer.DeadlineTimer) {
  timer_started_for(log: player.character.quests)
}

fn timer_started_for(
  log log: quest_log.QuestLog,
) -> List(deadline_timer.DeadlineTimer) {
  deadline_timer.moved(
    before: None,
    after: quest_log.next_deadline(log:),
    now_ms: 0,
  )
}

/// The frames of the entry of a character holding these quests and the character it builds.
fn entry_on(
  tables tables: table_store.Tables,
  quests quests: List(store.QuestRow),
) -> #(List(Frame), State) {
  let #(effects, played, _) =
    world_entry_support.entry_at_played(
      tables:,
      character: world_entry_support.character(class: 1, faction: 166, level: 1),
      items: [],
      quests:,
      now: world_entry_support.now(),
    )
  #(world_entry_support.frames_of(effects:), played)
}

pub fn quest_deadline_rows_1_test() -> Nil {
  use <- owned_test.run(60_000)
  // `Quest2.maxTimeAllowedMS` (milliseconds; the client's table has 14 timed quests and the
  // fixture none, so quests 1872 and 1806 are given a limit of 60,000 and 120,000 ms): a quest
  // with a limit is timed. The client shows the countdown and sends nothing at zero
  // (`opcode.0x35c`), so the server sends the Botched state, 4. Every deadline is the time of
  // the entry or accept plus the milliseconds left: 1872 with a full timer entered at 0 ms is
  // due at 60,000 ms, and 1806 with 90,000 ms left at 90,000 ms.
  use tables <- quest_support.with_time_limits(limits: [
    #(1872, 60_000),
    #(1806, 120_000),
  ])
  let in_the_world = fn(quests) {
    let #(player, rules) = driver.a_player_in(tables:, level: 1, quests:)
    #(player, rules)
  }
  let fire =
    character_message.Timer(timer: character_message.QuestDeadlineTimer)
  // A timed quest is botched at its deadline: an early firing starts the timer again for what is
  // left, on time 1872 is botched and the timer moves to 1806, late both are botched in quest id
  // order and no timer is left.
  let #(player, rules) =
    in_the_world([
      quest_support.timed(1872, progress: [], quest_ms_left: 0),
      quest_support.timed(1806, progress: [0], quest_ms_left: 90_000),
    ])
  assert timer_at_the_entry(player:)
    == [deadline_timer.StartDeadlineTimer(after_ms: 60_000)]
    as "the entry starts the timer for the earliest deadline: 1872's full 60,000 ms"
  let #(early, outs) =
    stepped_ms(state: player.character, rules:, at: 40_000, messages: [fire])
  assert states_of(outs) == [] as "a quest before its deadline is not botched"
  assert deadline_moves(outs)
    == [deadline_timer.StartDeadlineTimer(after_ms: 20_000)]
    as "an early firing starts the timer again for the 20,000 ms left"
  assert asks(outs:) == [] && early.pulling == None
    as "an early firing saves nothing"
  let #(botched, outs) =
    stepped_ms(state: early, rules:, at: 60_000, messages: [fire])
  assert states_of(outs) == [#(1872, 4)]
    as "0x35C tells the client 1872 is Botched, and only 1872"
  assert deadline_moves(outs)
    == [deadline_timer.StartDeadlineTimer(after_ms: 30_000)]
    as "the timer starts again for 1806, 90,000 ms - 60,000 ms"
  assert saving_after(state: botched, rules:, player:, at: 60_000).1
    == [
      quest_support.timed(1806, progress: [0], quest_ms_left: 30_000),
      quest_support.known(1872, 4),
    ]
    as "the botch is saved at once: 1872 held Botched with no active entry, 1806 with 30,000 ms left"
  let #(_, outs) =
    stepped_ms(state: player.character, rules:, at: 200_000, messages: [fire])
  assert states_of(outs) == [#(1806, 4), #(1872, 4)]
    as "every entry past its deadline is botched in one step, one 0x35C each"
  assert deadline_moves(outs) == []
    as "no timed quest is left, so no timer starts"
  // The deadline timer follows the earliest timed quest. Accepting the quest with the earlier
  // deadline cancels the timer and starts it for that one: 1872 accepted at 10,000 ms is due at
  // 70,000 ms, before 1806 at 120,000 ms.
  let #(player, rules) =
    in_the_world([
      quest_support.known(1872, 5),
      quest_support.timed(1806, progress: [0], quest_ms_left: 0),
    ])
  assert timer_at_the_entry(player:)
    == [deadline_timer.StartDeadlineTimer(after_ms: 120_000)]
    as "the entry starts the timer for 1806's full 120,000 ms"
  let #(accepted, outs) =
    stepped_ms(state: player.character, rules:, at: 10_000, messages: [
      accepts_1872(),
    ])
  assert deadline_moves(outs)
    == [
      deadline_timer.CancelDeadlineTimer,
      deadline_timer.StartDeadlineTimer(after_ms: 60_000),
    ]
    as "a running timer is cancelled before it starts again, so the id is never started twice"
  let #(botched, outs) =
    stepped_ms(state: accepted, rules:, at: 70_000, messages: [fire])
  assert states_of(outs) == [#(1872, 4)] as "the botch of the earliest"
  assert deadline_moves(outs)
    == [deadline_timer.StartDeadlineTimer(after_ms: 50_000)]
    as "the timer that fired is not running, so it starts for 120,000 ms - 70,000 ms"
  let answered =
    after_the_save_answered(state: botched, rules:, player:, at: 70_000)
  let #(_, outs) =
    stepped_ms(state: answered, rules:, at: 80_000, messages: [
      abandoned(quest_id: 1806),
    ])
  assert deadline_moves(outs) == [deadline_timer.CancelDeadlineTimer]
    as "abandoning the last timed quest cancels the timer"
  // With no timer running, an accept starts one and cancels nothing.
  let #(alone, alone_rules) = in_the_world([quest_support.known(1872, 5)])
  assert timer_at_the_entry(player: alone) == []
    as "no timed quest, so the entry starts no deadline timer"
  let #(_, outs) =
    stepped_ms(
      state: alone.character,
      rules: alone_rules,
      at: 10_000,
      messages: [
        accepts_1872(),
      ],
    )
  assert deadline_moves(outs)
    == [deadline_timer.StartDeadlineTimer(after_ms: 60_000)]
    as "the first timed quest starts the timer, with nothing to cancel"
  // Abandoning a quest that is not the earliest leaves the timer alone, and abandoning the
  // earliest moves it to the next.
  let #(both, both_rules) =
    in_the_world([
      quest_support.timed(1872, progress: [], quest_ms_left: 0),
      quest_support.timed(1806, progress: [0], quest_ms_left: 0),
    ])
  let #(_, outs) =
    stepped_ms(state: both.character, rules: both_rules, at: 5000, messages: [
      abandoned(quest_id: 1806),
    ])
  assert deadline_moves(outs) == []
    as "1806's deadline is not the earliest, so the timer keeps its time"
  let #(_, outs) =
    stepped_ms(state: both.character, rules: both_rules, at: 5000, messages: [
      abandoned(quest_id: 1872),
    ])
  assert deadline_moves(outs)
    == [
      deadline_timer.CancelDeadlineTimer,
      deadline_timer.StartDeadlineTimer(after_ms: 115_000),
    ]
    as "the timer moves to 1806: 120,000 ms - 5000 ms"
  // A timed quest saves its time left and never zero (`opcode.0x35f`, `0x1406118a0`: a
  // `quest_ms_left` of 0 shows a full timer).
  let #(timed, timed_rules) =
    in_the_world([quest_support.timed(1872, progress: [], quest_ms_left: 0)])
  assert quests_of_the_save_at(
      state: timed.character,
      rules: timed_rules,
      player: timed,
      at: 20_000,
    )
    == [quest_support.timed(1872, progress: [], quest_ms_left: 40_000)]
    as "the periodic save writes the time left, 60,000 ms - 20,000 ms"
  assert quests_of_the_save_at(
      state: timed.character,
      rules: timed_rules,
      player: timed,
      at: 60_000,
    )
    == [quest_support.timed(1872, progress: [], quest_ms_left: 1)]
    as "opcode.0x35f: 0 means a full timer, so a quest at its deadline is saved with 1 ms left"
  // A timed quest resumes from its saved time left: the timer runs for it and the client is
  // sent it; a saved 0 is a full timer; a quest with no limit has no timer.
  let #(frames, resumed) =
    entry_on(tables:, quests: [
      quest_support.timed(1872, progress: [], quest_ms_left: 30_000),
    ])
  assert timer_started_for(log: resumed.quests)
    == [deadline_timer.StartDeadlineTimer(after_ms: 30_000)]
    as "the entry starts the timer for the 30,000 ms saved"
  assert ms_left_sent(frames:) == [#(1872, 30_000)]
    as "0x35F carries the time left"
  let #(frames, full) =
    entry_on(tables:, quests: [
      quest_support.timed(1872, progress: [], quest_ms_left: 0),
    ])
  assert timer_started_for(log: full.quests)
    == [deadline_timer.StartDeadlineTimer(after_ms: 60_000)]
    as "a saved 0 shows the client a full timer, so the server's runs for the full 60,000 ms"
  assert ms_left_sent(frames:) == [#(1872, 0)]
    as "0x35F carries the 0 the client reads as a full timer"
  let #(_, unlimited) =
    entry_on(tables:, quests: [
      quest_support.timed(2417, progress: [], quest_ms_left: 0),
    ])
  assert timer_started_for(log: unlimited.quests) == []
    as "Quest2 2417 has no maxTimeAllowedMS, so no timer runs"
  // A quest that is achieved is not botched at its deadline and shows no countdown
  // (QuestTracker.lua 775-782): 1872 is achieved with a full timer and 1806 accepted with
  // 90,000 ms left; both are saved with their time left, and only the accepted one is botched.
  let achieved = fn(quest_id, ms_left) {
    let assert store.ActiveRow(active:, ..) =
      quest_support.timed(quest_id, progress: [], quest_ms_left: ms_left)
      as "a timed quest is an active row"
    store.ActiveRow(quest_id:, state: store.Achieved, active:)
  }
  let #(held, held_rules) =
    in_the_world([
      achieved(1872, 0),
      quest_support.timed(1806, progress: [0], quest_ms_left: 90_000),
    ])
  assert timer_at_the_entry(player: held)
    == [deadline_timer.StartDeadlineTimer(after_ms: 90_000)]
    as "the timer is for the accepted quest alone"
  assert quests_of_the_save_at(
      state: held.character,
      rules: held_rules,
      player: held,
      at: 20_000,
    )
    == [
      quest_support.timed(1806, progress: [0], quest_ms_left: 70_000),
      achieved(1872, 40_000),
    ]
    as "the periodic save writes the time left of each, 60,000 ms and 90,000 ms - 20,000 ms"
  let #(late, outs) =
    stepped_ms(state: held.character, rules: held_rules, at: 200_000, messages: [
      fire,
    ])
  assert states_of(outs) == [#(1806, 4)]
    as "a quest that is achieved is not botched when its time runs out"
  assert saving_after(state: late, rules: held_rules, player: held, at: 200_000).1
    == [store.KnownRow(quest_id: 1806, state: store.Botched), achieved(1872, 1)]
    as "the achieved quest stays, with 1 ms left (0 would show a full timer)"
}

pub fn quest_objective_deadline_rows_1_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest 2911 has no limit of its own; its one objective, QuestObjective 3677, has 60,000 ms
  // (`QuestObjective.maxTimeAllowedMS`), so the fixture's rows are the real ones.
  use tables <- quest_support.with_time_limits(limits: [])
  let started =
    quest_support.with_objective_time(
      2911,
      progress: [0],
      done_mask: 0,
      objective_ms_left: [0],
    )
  let #(player, rules) =
    driver.a_player_in(tables:, level: 1, quests: [started])
  assert timer_at_the_entry(player:)
    == [deadline_timer.StartDeadlineTimer(after_ms: 60_000)]
    as "the entry starts the timer for the objective's full 60,000 ms (0x1406118a0: a saved 0 is a full timer)"
  // The time runs out at 60,000 ms: the quest is Botched, saved at once, and no timer is left.
  let #(botched, outs) =
    stepped_ms(state: player.character, rules:, at: 60_000, messages: [
      character_message.Timer(timer: character_message.QuestDeadlineTimer),
    ])
  assert states_of(outs) == [#(2911, 4)]
    as "0x35C tells the client 2911 is Botched"
  assert saving_after(state: botched, rules:, player:, at: 60_000).1
    == [quest_support.known(2911, 4)]
    as "the botch is saved: the quest held Botched with no active entry"
  assert deadline_moves(outs) == [] as "no deadline is left, so no timer starts"
  // The periodic save at 20,000 ms writes the objective's time left, and a relog resumes it.
  let saved_midway =
    quest_support.with_objective_time(
      2911,
      progress: [0],
      done_mask: 0,
      objective_ms_left: [40_000],
    )
  assert quests_of_the_save_at(
      state: player.character,
      rules:,
      player:,
      at: 20_000,
    )
    == [saved_midway]
    as "the periodic save writes the objective's time left, 60,000 ms - 20,000 ms"
  let #(_, relog) = entry_on(tables:, quests: [saved_midway])
  assert timer_started_for(log: relog.quests)
    == [deadline_timer.StartDeadlineTimer(after_ms: 40_000)]
    as "the entry starts the timer for the 40,000 ms saved"
  let #(_, stays) = entry_on(tables:, quests: [quest_support.known(2911, 4)])
  assert timer_started_for(log: stays.quests) == []
    as "a Botched quest has no deadline after a relog"
}
