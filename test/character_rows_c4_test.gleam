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
//// - `opcode.0x169`: the points to spend, then the total; `XpPerLevel.abilityPointsPerLevel` is
////   0 for IDs 1 to 9 and 1 for IDs 10 to 50, so the total is 0 up to level 9, 1 at 10, 2 at 11
////   and 41 at 50. A rise that leaves the total as it was sends nothing, and a gain over several
////   levels sends one frame, of the last level; the points to spend are the total less the
////   points the held tiers cost.

import ability_points_support
import cast_support
import character_rule_driver_support as driver
import character_tables
import genesis_prime/character/message as character_message
import genesis_prime/connection/frame.{type Frame}
import genesis_prime/game/character.{type State}
import genesis_prime/game/character_rule.{
  type Out, type Rules, StartsQuestResetTimer, ToLink, ToUnit,
}
import genesis_prime/game/experience.{Credited, GainSent, LevelRose, Progress}
import genesis_prime/link/message as link_message
import genesis_prime/message/quest_periodic_reset.{
  type QuestPeriodicReset, QuestPeriodicReset,
}
import genesis_prime/shared/copy.{LevelChanged, LevelKind}
import genesis_prime/step.{Now}
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{None, Some}
import limited_action_set_support as limited
import message_support
import owned_test
import quest_support
import world_entry_support

/// The frames a step's outs write to the client: those for the link, and those a copy for the
/// unit carries to write first and after the level.
fn written(outs: List(Out)) -> List(Frame) {
  list.flat_map(outs, fn(out) {
    case out {
      ToLink(link_message.Frames(frames:)) -> frames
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
      progress: Progress(experience: 3000, level:),
      effects: case rose {
        True -> [GainSent(gain: 5, kind: 2, unit_id: 7), LevelRose(level:)]
        False -> [GainSent(gain: 5, kind: 2, unit_id: 7)]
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
