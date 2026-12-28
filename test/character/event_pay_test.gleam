//// What a won public event pays a player's character: experience and money as a quest of its
//// level would (Quest2Difficulty, XpPerLevel and GameFormula 530 of the client's tables), more
//// for a better medal. That a medal pays as the quest of a difficulty is the project's guess
//// (bezgelor's `public_event/rewards.ex`).

import character/event_pay_support as pay
import character/quest/dorian_support
import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/character_frame
import genesis_prime/character/character_out
import genesis_prime/character/item/currency
import genesis_prime/character/message as character_message
import genesis_prime/data/table/id.{PublicEventId}
import genesis_prime/data/world/event_medal.{
  Bronze, Gold, NoMedal, Reward, Script, Silver, Speed, Unranked,
}
import genesis_prime/platform/step/step.{LogError, LogWarning}
import genesis_prime/platform/store/store
import gleam/int
import gleam/list
import gleam/string
import support/character_rule_driver_support as driver
import support/character_tables
import support/guilds_rule_support as guilds
import tools/owned_test

/// CombatFloater.CodeEnumExpReason 17, PublicEvent (the record `CombatFloater.CodeEnumExpReason`).
const event_reason = 17

pub fn an_events_pay_is_a_quests_pay_test() -> Nil {
  use <- owned_test.run(60_000)
  // Level, medal and reward type, the experience gained and the copper.
  let rows = [
    #(10, Speed, NoMedal, 268, 213),
    #(10, Speed, Bronze, 537, 851),
    #(10, Unranked, NoMedal, 537, 851),
    #(10, Speed, Silver, 805, 1277),
    #(10, Speed, Gold, 1074, 2128),
    #(25, Speed, NoMedal, 3077, 1247),
    #(25, Speed, Bronze, 6155, 4989),
    #(25, Speed, Silver, 9232, 7484),
    #(25, Speed, Gold, 12_310, 12_473),
    // The highest level earns no experience.
    #(50, Speed, NoMedal, 0, 4753),
    #(50, Unranked, NoMedal, 0, 19_011),
    #(50, Speed, Silver, 0, 28_517),
    #(50, Speed, Gold, 0, 47_528),
  ]
  use _, row, number <- list.index_fold(rows, Nil)
  let #(level, kind, tier, experience, copper) = row
  let #(player, rules) = pay.a_player(level:)
  let before = player.character
  let #(state, request) =
    pay.paid(state: before, rules:, unit: player.unit, kind:, tier:)
  let assert store.TurnInQuest(
    experience: saved,
    credits_held:,
    credits_after:,
    placed: [],
    reputations: [],
    ..,
  ) = request
    as "the pay is saved as a turn-in's rewards are"
  let what = "row " <> int.to_string(number)
  assert saved - before.experience == experience as what
  assert credits_held == currency.credits(currencies: before.currencies) as what
  assert credits_after - credits_held == copper as what
  let #(_, frames) =
    dorian_support.after(
      state:,
      rules:,
      message: dorian_support.answered_with(
        answer: store.TurnedIn(
          credits: credits_after,
          made: [],
          account_currencies: [],
        ),
      ),
    )
  let gained = list.filter(frames, fn(frame) { frame.message_id == 0x01AC })
  case experience {
    0 -> {
      assert gained == [] as what
    }
    _ -> {
      assert gained
        == [
          character_frame.experience_gained_frame(
            gain: experience,
            rest: 0,
            kind: event_reason,
            unit_id: 0,
          ),
        ]
        as what
    }
  }
}

pub fn a_failed_event_pays_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(player, rules) = pay.a_player(level: 10)
  let before = player.character
  let #(state, outs) =
    driver.steps(state: before, rules:, messages: [
      pay.ended(unit: player.unit, won: False, kind: Speed, tier: NoMedal),
    ])
  assert outs == []
  assert !character.owes_completion(state:)
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [pay.completing()])
  assert outs == []
  assert state.experience == before.experience
  // The same character is paid for one it wins.
  let #(_, request) =
    pay.paid(state:, rules:, unit: player.unit, kind: Speed, tier: Gold)
  let assert store.TurnInQuest(experience: saved, ..) = request
  assert saved - before.experience == 1074
}

pub fn a_pay_waits_for_the_ask_before_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(player, rules) = pay.a_player(level: 10)
  let #(state, first) =
    pay.paid(
      state: player.character,
      rules:,
      unit: player.unit,
      kind: Speed,
      tier: Gold,
    )
  let assert store.TurnInQuest(experience: after_first, credits_after:, ..) =
    first
  // A second event ends while the first pay is out.
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [
      pay.ended(unit: player.unit, won: True, kind: Speed, tier: Bronze),
      pay.completing(),
    ])
  assert outs == [] as "nothing is asked while an ask is out"
  assert character.owes_completion(state:)
  let #(state, _) =
    dorian_support.after(
      state:,
      rules:,
      message: dorian_support.answered_with(
        answer: store.TurnedIn(
          credits: credits_after,
          made: [],
          account_currencies: [],
        ),
      ),
    )
  let #(_, outs) = driver.steps(state:, rules:, messages: [pay.completing()])
  let assert store.TurnInQuest(experience:, credits_held:, ..) =
    pay.asked(outs:)
  assert experience == after_first + 537
  assert credits_held == credits_after
}

pub fn a_refused_pay_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each answer that saves nothing, with the level its one line is written at.
  let rows = [
    #("a later login", store.ItemsNotSaved, LogWarning),
    #(
      "a check of the store",
      store.SaveRefused(constraint: "character_currency_amount_is_in_range"),
      LogError,
    ),
  ]
  list.each(rows, fn(row) {
    let #(why, answer, level) = row
    let #(player, rules) = pay.a_player(level: 10)
    let before = player.character
    let #(state, _) =
      pay.paid(
        state: before,
        rules:,
        unit: player.unit,
        kind: Speed,
        tier: Gold,
      )
    let #(state, outs) =
      driver.steps(state:, rules:, messages: [
        dorian_support.answered_with(answer:),
      ])
    let assert [character_out.Log(level: logged, text:)] = outs
      as { why <> ": one line and nothing else" }
    assert logged == level as why
    assert string.contains(text, "public event 262") as why
    assert state.experience == before.experience as why
    assert state.currencies == before.currencies as why
    let #(_, outs) = driver.steps(state:, rules:, messages: [pay.completing()])
    assert outs == [] as { why <> ": the pay is not asked again" }
  })
  // A store that is away may still be saving: the play ends, as for every turn-in, and the
  // character has not taken the pay.
  list.each(driver.no_answers(), fn(row) {
    let #(why, outcome) = row
    let #(player, rules) = pay.a_player(level: 10)
    let before = player.character
    let #(state, _) =
      pay.paid(
        state: before,
        rules:,
        unit: player.unit,
        kind: Speed,
        tier: Gold,
      )
    let #(state, outs) =
      driver.steps(state:, rules:, messages: [
        character_message.Answered(outcome:),
      ])
    assert driver.ends(outs:) as why
    assert state.experience == before.experience as why
    assert state.currencies == before.currencies as why
  })
}

pub fn a_pay_still_owed_outlives_a_join_from_inside_the_world_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, played, entered) =
    world_entry_support.entry_with_titles(
      tables: character_tables.shared(),
      character: world_entry_support.character(class: 4, faction: 166, level: 3),
      titles: [],
    )
  let won =
    character.Won(
      event_id: PublicEventId(262),
      reward: Reward(kind: Speed, tier: Gold),
    )
  let owing = character.State(..played, events_won: [won])
  let #(rejoined, _, _) =
    world_entry_support.rejoined(character: owing, entered:)
  assert rejoined.events_won == [won]
}

/// A dungeon's medal pays as a quest of difficulty 2, 3, 4 or 5 for no medal, bronze, silver
/// or gold, as a world event's does (a guess): the rows of `an_events_pay_is_a_quests_pay_test`
/// for level 10.
pub fn a_won_dungeon_pays_by_its_medal_test() -> Nil {
  use <- owned_test.run(60_000)
  // The medal, whether the guild has its experience perk (GuildPerk 6, ten in a hundred), the
  // experience gained and the copper.
  let rows = [
    #(NoMedal, [], 268, 213),
    #(Bronze, [], 537, 851),
    #(Silver, [], 805, 1277),
    #(Gold, [], 1074, 2128),
    #(Gold, [6], 1181, 2128),
  ]
  let until_ms =
    step.unix_milliseconds(now: world_entry_support.now()) + 86_400_000
  list.each(rows, fn(row) {
    let #(tier, perks, experience, copper) = row
    let #(player, rules) = pay.a_player(level: 10)
    let before =
      character.State(
        ..player.character,
        guild: guilds.view_with_perks(perks:, until_ms:),
      )
    let #(_, request) =
      pay.paid(state: before, rules:, unit: player.unit, kind: Script, tier:)
    let assert store.TurnInQuest(
      experience: saved,
      credits_held:,
      credits_after:,
      ..,
    ) = request
    assert #(tier, saved - before.experience, credits_after - credits_held)
      == #(tier, experience, copper)
  })
  // A lost run pays nothing.
  let #(player, rules) = pay.a_player(level: 10)
  let #(state, outs) =
    driver.steps(state: player.character, rules:, messages: [
      pay.ended(unit: player.unit, won: False, kind: Script, tier: NoMedal),
      pay.completing(),
    ])
  assert outs == []
  assert !character.owes_completion(state:)
}

/// Stormtalon's Lair's medal achievements (2455 bronze, 2267 silver, 2269 gold, all of
/// PublicEvent 145) ask for level 17 to 23 (Prerequisite 29883), the level at the win: the pay
/// of the win may raise it. That a better medal earns the ones below it is a guess.
pub fn a_dungeon_medal_earns_its_achievement_and_those_below_test() -> Nil {
  use <- owned_test.run(60_000)
  let lair = [2267, 2269, 2455]
  list.each(
    [
      #("gold", 20, 0, Gold, [2267, 2269, 2455]),
      #("silver", 20, 0, Silver, [2267, 2455]),
      #("bronze", 20, 0, Bronze, [2455]),
      #("no medal", 20, 0, NoMedal, []),
      #("gold above the dungeon's levels", 50, 0, Gold, []),
      // One experience point short of level 24.
      #("gold whose pay reaches level 24", 23, 1, Gold, [2267, 2269, 2455]),
    ],
    fn(row) {
      let #(why, level, short_of_next, tier, earned) = row
      let #(player, rules) = pay.a_player(level:)
      let experience = case short_of_next {
        0 -> player.character.experience
        short -> {
          let #(next, _) = pay.a_player(level: level + 1)
          next.character.experience - short
        }
      }
      let #(_, outs) =
        driver.steps(
          state: character.State(..player.character, experience:),
          rules:,
          messages: [
            pay.ended_in(
              event_id: 145,
              unit: player.unit,
              won: True,
              kind: Script,
              tier:,
            ),
            pay.completing(),
          ],
        )
      let assert store.TurnInQuest(achievements:, ..) = pay.asked(outs:)
      let completed =
        list.filter_map(achievements, fn(entry) {
          case list.contains(lair, entry.achievement_id) {
            True -> Ok(entry.achievement_id)
            False -> Error(Nil)
          }
        })
        |> list.sort(int.compare)
      assert #(why, completed) == #(why, earned)
    },
  )
}
