//// A character's saved checklist is in the client's achievement list after a relog, through the real
//// store. Expected values come from these places.
//// - The client's list holds only what a 0xAE told it (`opcode.0xae`, reader `0x14008c4d0`): the
////   next login's load gives the store's rows back, and the play sends them in one 0xAE, an entry
////   with the achievement id, word A, word B and the completion time as saved.
//// - A checklist keeps its bits 0 to 31 in word A and 32 to 63 in word B (`opcode.0xae`); the client
////   counts the set bits of both words (`0x14048c3d0`), so the row keeps bit 31 of word B
////   (0x80000000) and the play sends it back in word B.
//// - TradeskillAchievementReward row 162 rewards recipe 2954 for achievement 1471, and the client
////   adds a recipe to its list for each 0x85F (`0x1405e4cd0`), so a recipe is told once.
//// - Achievement 1059 is a checklist row of the client's table (type 6, `table_rows -- Achievement`)
////   which the committed rows hold.
//// - The save here is the store's own request, made the stored character's own by
////   `through_the_store`. A counted row (type 2 of value 3) keeps its count in word A with the time 0
////   (`GetNumCompleted` 0x14048c3d0), and the next event continues from the word the load gives.

import bots/bot_frames
import character/character_loot_support as loot
import character/world_entry_support
import connection/game_connection_dev_command_store_support as store_support
import genesis_prime/character/achievement_earn
import genesis_prime/character/character
import genesis_prime/character/character_ask
import genesis_prime/character/character_out
import genesis_prime/character/character_settings
import genesis_prime/character/message as character_message
import genesis_prime/data/message/achievement_entry.{AchievementEntry}
import genesis_prime/data/message/schematic_learned
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{
  Achievements, AchievementsSaved, ForAchievements, ForSchematics,
  ForTradeskills, HeldAchievement, HeldTradeskill, SaveAchievements,
  TradeskillsSaved,
}
import gleam/list
import platform/store/account_store_support
import support/achievement_support
import support/character_rule_driver_support as driver
import support/character_support
import support/character_tables
import support/quest_plan_support
import tools/owned_test

pub fn a_saved_checklist_is_in_the_client_list_after_a_relog_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let checklist =
    HeldAchievement(
      achievement_id: 1059,
      word_a: 0x00000005,
      word_b: 0x80000000,
      completed_filetime: 0,
    )
  // The first login: the store saves the checklist.
  let answer =
    store_support.through_the_store(
      stored:,
      request: Achievements(
        SaveAchievements(
          account_id: stored.account,
          character_id: stored.character_id,
          session_epoch: character_support.epoch(number: 1),
          changes: [checklist],
        ),
      ),
    )
  assert answer == ForAchievements(AchievementsSaved)
    as "the store saves the entry"
  // The relog: the next login's load gives the row back, and the play sends it in a 0xAE.
  assert store_support.achievements_found(stored:) == [checklist]
    as "the next login's load holds the entry the store saved"
  let #(effects, _) =
    world_entry_support.entry_after_the_stored_load(
      tables: character_tables.shared(),
      answer: store_support.found(stored:),
    )
  let assert [listing] =
    world_entry_support.achievement_lists(frames: world_entry_support.frames_of(
      effects:,
    ))
    as "the play sends one 0xAE"
  assert listing.entries
    == [
      AchievementEntry(
        achievement_id: 1059,
        word_a: 0x00000005,
        word_b: 0x80000000,
        completed_filetime: 0,
      ),
    ]
    as "the list holds the checklist with bit 31 of word B, as saved"
  account_store_support.stop(stored.store)
}

/// A part-way count of a counted row is saved, comes back in the 0xAE as saved and the next kill
/// continues it: word A of a type 2 row of value 3 held at 2 is completed by one more.
pub fn a_part_way_count_is_saved_loaded_and_continued_by_the_next_kill_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed_and_added(
    added: [
      achievement_support.AddedGroup(
        target_group_id: 30_001,
        type_id: 1,
        words: [73_464],
      ),
    ],
    listed: [
      achievement_support.group_listing(id: 20_001, group: 30_001, value: 3),
    ],
  )
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let counted = achievement_support.ticked(id: 20_001, word_a: 2)
  let answer =
    store_support.through_the_store(
      stored:,
      request: Achievements(
        SaveAchievements(
          account_id: stored.account,
          character_id: stored.character_id,
          session_epoch: character_support.epoch(number: 1),
          changes: [counted],
        ),
      ),
    )
  assert answer == ForAchievements(AchievementsSaved)
    as "the store saves the part-way count"
  let found = store_support.achievements_found(stored:)
  assert found == [counted] as "the next login's load holds word A 2 as saved"
  let #(effects, _) =
    world_entry_support.entry_after_the_stored_load(
      tables:,
      answer: store_support.found(stored:),
    )
  let assert [listing] =
    world_entry_support.achievement_lists(frames: world_entry_support.frames_of(
      effects:,
    ))
    as "the play sends one 0xAE"
  assert listing.entries
    == [
      AchievementEntry(
        achievement_id: 20_001,
        word_a: 2,
        word_b: 0,
        completed_filetime: 0,
      ),
    ]
    as "the list holds word A 2 as saved, with no time"
  let kill =
    achievement_earn.KilledUnit(unit: quest_plan_support.unit_of(
      tables:,
      creature: 73_464,
    ))
  assert achievement_support.earn_by(
      tables:,
      held: found,
      subjects: [kill],
      asker: achievement_support.exile(level: 10),
    ).changes
    == [achievement_support.completed(id: 20_001, word_a: 3)]
    as "the next kill continues the count to 3 and completes the row"
  account_store_support.stop(stored.store)
}

/// A store's answer as the rule's message.
fn answered(answer answer: store.Answer) -> character_message.Message {
  character_message.Answered(outcome: character_ask.Answered(answer:))
}

/// The rule's ends of input with each ask answered by the real store, until it asks nothing: the
/// state it ends in, every frame it wrote and every request it made of the store.
fn until_idle(
  stored stored: account_store_support.Stored,
  state state: character.State,
  rules rules: character_settings.Rules,
  frames frames: List(Frame),
  requests requests: List(store.Request),
) -> #(character.State, List(Frame), List(store.Request)) {
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [loot.end_of_input()])
  let frames = list.append(frames, driver.all_frames(outs:))
  let asked =
    list.find_map(outs, fn(out) {
      case out {
        character_out.Ask(request:, ..) -> Ok(request)
        _ -> Error(Nil)
      }
    })
  case asked {
    Error(Nil) -> #(state, frames, requests)
    Ok(request) -> {
      let #(state, outs) =
        driver.steps(state:, rules:, messages: [
          answered(store_support.through_the_store(stored:, request:)),
        ])
      until_idle(
        stored:,
        state:,
        rules:,
        frames: list.append(frames, driver.all_frames(outs:)),
        requests: list.append(requests, [request]),
      )
    }
  }
}

/// What the stored character's next play lists and, run to idle, sends.
type Play {
  Play(
    /// The recipes of its 0x856.
    listed_recipes: List(Int),
    /// The achievements of its 0xAE.
    listed: List(Int),
    /// The achievements of the 0xAF frames after the entry.
    updated: List(Int),
    /// The recipes of the 0x85F frames after the entry.
    taught: List(Int),
    /// The list of each learn the play asked of the store.
    asked: List(List(Int)),
  )
}

fn played(
  tables tables: table_store.Tables,
  stored stored: account_store_support.Stored,
) -> Play {
  let #(effects, entered) =
    world_entry_support.entry_after_the_stored_load(
      tables:,
      answer: store_support.found(stored:),
    )
  let entry_frames = world_entry_support.frames_of(effects:)
  let rules = world_entry_support.character_rules(character: entered, tables:)
  let #(_, frames, requests) =
    until_idle(stored:, state: entered, rules:, frames: [], requests: [])
  let assert [listing] =
    world_entry_support.achievement_lists(frames: entry_frames)
    as "the play sends one 0xAE"
  Play(
    asked: list.filter_map(requests, fn(request) {
      case request {
        store.Schematics(store.LearnSchematic(tradeskill_schematic2_ids:, ..)) ->
          Ok(tradeskill_schematic2_ids)
        _ -> Error(Nil)
      }
    }),
    listed_recipes: world_entry_support.professions_lists(frames: entry_frames)
      |> list.flat_map(fn(list) { list.learned_schematic2_ids }),
    listed: list.map(listing.entries, fn(entry) { entry.achievement_id }),
    updated: world_entry_support.achievement_updates(frames:)
      |> list.flat_map(fn(update) { update.entries })
      |> list.map(fn(entry) { entry.achievement_id }),
    taught: bot_frames.decoded(
      frames,
      schematic_learned.message_id,
      schematic_learned.decode,
    )
      |> list.map(fn(message) { message.tradeskill_schematic2_id }),
  )
}

/// A stored character of tradeskill 16 whose achievement 1471 (reward row 162: recipe 2954) is
/// saved complete, with or without the recipe saved.
fn stored_rewarded(recipe_saved recipe_saved: Bool) {
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let ids = fn() {
    #(stored.account, stored.character_id, character_support.epoch(number: 1))
  }
  let #(account_id, character_id, session_epoch) = ids()
  let assert ForTradeskills(TradeskillsSaved) =
    store_support.through_the_store(
      stored:,
      request: store.Tradeskills(
        store.SaveTradeskills(
          account_id:,
          character_id:,
          session_epoch:,
          changes: [
            HeldTradeskill(tradeskill_id: 16, experience: 0, active: True),
          ],
        ),
      ),
    )
  let assert ForAchievements(AchievementsSaved) =
    store_support.through_the_store(
      stored:,
      request: Achievements(
        SaveAchievements(account_id:, character_id:, session_epoch:, changes: [
          achievement_support.held(id: 1471, word_a: 3, completed: 1000),
        ]),
      ),
    )
  case recipe_saved {
    False -> Nil
    True -> {
      let assert ForSchematics(store.Learned(added: [1256, 2954])) =
        store_support.through_the_store(
          stored:,
          request: store.Schematics(
            store.LearnSchematic(
              account_id:,
              character_id:,
              session_epoch:,
              tradeskill_schematic2_ids: [2954, 1256],
            ),
          ),
        )
      Nil
    }
  }
  stored
}

pub fn a_reload_after_a_lost_answer_or_a_lost_save_pays_once_test() -> Nil {
  use <- owned_test.run(60_000)
  // A second reward row for 1471, so that the play owes a list of two recipes.
  use tables <- achievement_support.with_rewards(listed: [], rewards: [
    #(1471, [1256]),
  ])
  let times = fn(play: Play, recipe) {
    list.count(play.listed_recipes, fn(listed) { listed == recipe })
  }
  // The list's save committed: each is in the list and told no second time.
  let committed = stored_rewarded(recipe_saved: True)
  let play = played(tables:, stored: committed)
  assert times(play, 2954) == 1
    && times(play, 1256) == 1
    && play.taught == []
    && play.asked == []
    as "committed recipes are listed once, none is asked again and no 0x85F follows"
  assert list.contains(play.listed, 1471) && !list.contains(play.updated, 1471)
    as "a committed achievement is in the 0xAE and in no 0xAF"
  // The play judges what the saved state proves, the tradeskill's first tier, and saves it.
  assert list.count(play.updated, fn(id) { id == 1470 }) == 1
    && !list.contains(play.listed, 1470)
    as "an achievement the play judges is told in one 0xAF"
  let next = played(tables:, stored: committed)
  assert list.contains(next.listed, 1470) && !list.contains(next.updated, 1470)
    as "and the next play lists it in the 0xAE and tells no 0xAF"
  account_store_support.stop(committed.store)
  // The list's save did not commit: the play teaches it.
  let lost = stored_rewarded(recipe_saved: False)
  let play = played(tables:, stored: lost)
  assert times(play, 2954) == 0 && play.asked == [[2954, 1256]]
    as "recipes lost before their save are asked at the play in one save"
  assert play.taught == [2954, 1256] as "and each is told in one 0x85F"
  let again = played(tables:, stored: lost)
  assert times(again, 2954) == 1
    && times(again, 1256) == 1
    && again.taught == []
    && again.asked == []
    as "and the play after it lists them once and tells nothing"
  account_store_support.stop(lost.store)
}
