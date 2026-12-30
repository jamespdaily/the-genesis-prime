//// The character's achievements: the save of what the subjects owed tick, and what its answer
//// leaves.
////
//// - **The achievements of a kill, a zone, a use and a level** are owed too (`event_step`:
////   `killed_in_full`, `zones_owed_by`), and no process waits for them: the creature a kill's credit names (as a creature and as the unit a
////   TargetGroup holds), the zone a report names with the zones above it (`top_zone.chain`),
////   the creature a use of its own counts (the same two ways) and the level a rise reaches are
////   queued
////   (`State.achievements_owed`), each only when a slot names it, and the end of the input takes
////   the queue after the quests and before the drops, when no ask is out and no draw is being
////   answered (`Completing`). The tick is one batch for every subject owed against the entries
////   held (`achievement_earn.earned_by`); a batch that changes nothing goes on to the drops, and
////   a change asks the store to save the entries (`SavingAchievements`), whose answer sets the
////   held list and sends one 0x00AF (`achievement_book.update_frames`), then asks for the titles the
////   completed achievements name, one at a time (`SavingTitle`, `achievement_earn.titles_of`); a play
////   asks the same way, at its first end of an input, for the titles its loaded achievements name that
////   the character lacks (`owed_step.titles_reconciled`). Marked
////   guesses: a kill
////   earns a type 5 achievement for each player it is owed to in full and none for a quest-only
////   credit; a zone report
////   earns a type 8 one for the zone and each zone above it; a use earns a type 16 one only
////   when the player's own use of the creature made it, never a use by an item, and never the
////   quest advance that carries a use. The completion's time is
////   the draining input's FILETIME.
//// - **A judging of the saved state** (`achievement_stands`, `JudgingAchievements`) goes before
////   the events' batch: a play owes one, and so does a reward recipe a slot names. No answer to it
////   ends nothing; the next event asks it again (`owed_step.achievements_started`).

import genesis_prime/character/achievement_earn
import genesis_prime/character/achievement_stands
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, Log}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step
import genesis_prime/character/interaction
import genesis_prime/character/title_step
import genesis_prime/character/tradeskill/talents
import genesis_prime/character/tradeskill/tradeskill_step
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/platform/store/store
import genesis_prime/shared/player/achievement_book
import genesis_prime/shared/unit/copy.{AchievementsChanged}
import genesis_prime/shared/unit/unit_facts
import gleam/bool
import gleam/int
import gleam/list
import gleam/set.{type Set}

/// The answer to an ask of this feature (`character_ask.AchievementReading`).
pub fn answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  reading reading: character_ask.AchievementReading,
) -> #(State, List(Out)) {
  let character_ask.ReadSavingAchievements(changes:, answer:) = reading
  achievements_answered(state:, rules:, now:, changes:, answer:)
}

/// The state with the recipes that the completed achievements among `changes` reward and the
/// character lacks added to those it is owed, each once.
pub fn recipes_queued(
  state state: State,
  rules rules: Rules,
  changes changes: List(store.HeldAchievement),
) -> State {
  let rewarded =
    achievement_earn.rewards_of(
      tables: rules.tables,
      known: state.schematics,
      changes:,
    )
  State(
    ..state,
    recipes_owed: list.unique(list.append(state.recipes_owed, rewarded)),
  )
}

/// What the saved state proves, for a turn-in's save while the judging's own save has no answer
/// (`character.StandsAsked`), and nothing otherwise.
pub fn judged_again(
  state state: State,
  rules rules: Rules,
) -> List(achievement_earn.Subject) {
  case state.stands {
    character.StandsAsked(..) ->
      achievement_stands.subjects(state:, tables: rules.tables)
    character.StandsOwed(..) | character.StandsJudged -> []
  }
}

/// The unit's copy of the achievement entries a step changed, each whole and as the client
/// holds it (`achievement_book.list`): after a save the store answered, a turn-in's among them.
pub fn entries_copied(
  before before: List(store.HeldAchievement),
  state state: State,
  rules rules: Rules,
) -> #(State, List(Out)) {
  use <- bool.guard(when: state.achievements == before, return: #(state, []))
  let held = set.from_list(before)
  let changed =
    list.filter(state.achievements, fn(entry) { !set.contains(held, entry) })
  case achievement_book.list(tables: rules.tables, held: changed).entries {
    [] -> #(state, [])
    entries -> {
      let #(state, out, _) =
        character_step.copy_sent(
          state:,
          change: AchievementsChanged(entries:),
          before: [],
        )
      #(state, [out])
    }
  }
}

/// The save of the entries these subjects change, as the ask `kind` makes, or none when they
/// change nothing: those they complete are complete from `now_filetime`.
pub fn achievements_asked(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
  now_filetime now_filetime: Int,
  subjects subjects: List(achievement_earn.Subject),
  kind kind: fn(List(store.HeldAchievement)) -> character_ask.Kind,
) -> #(State, List(Out)) {
  let earned =
    achievement_earn.earned_by(
      tables: rules.tables,
      held: state.achievements,
      subjects:,
      asker: character_step.asker_of(state:, rules:, place: facts.place),
      now_filetime:,
    )
  let #(logs, logged) = achievements_unread(state:, earned:)
  let state = State(..state, logged:)
  case earned.changes {
    [] -> #(state, logs)
    changes -> {
      let #(state, asked) =
        character_step.asks_store(
          state:,
          request: store.Achievements(store.SaveAchievements(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            changes:,
          )),
          kind: kind(changes),
        )
      #(state, list.append(logs, asked))
    }
  }
}

/// The store answered a save of achievements, of what events ticked or of a judging: entries
/// stored, or already stored, are written to the held list and told in one 0x00AF holding every
/// change, because the client holds only an entry this login told it. A character another login
/// holds, or an entry the database refused, changes nothing and tells nothing, and play goes on.
/// The entries told that complete an achievement naming a title the character does not own ask the
/// store for it (`achievement_earn.titles_of`, `titles_answered`); one that names a title with no
/// row is logged, once for the title. The recipes they reward are owed (`recipes_reconciled`).
pub fn achievements_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  changes changes: List(store.HeldAchievement),
  answer answer: store.AchievementsAnswer,
) -> #(State, List(Out)) {
  let state = State(..state, stands: character.StandsJudged)
  let named = achievement_book.save_named(changes:)
  let told = fn(logs) {
    let earned =
      State(
        ..state,
        achievements: achievement_earn.applied(
          held: state.achievements,
          changes:,
        ),
      )
    // The points a completed achievement gives are told by its tradeskill's 0x0860.
    let raised =
      talents.owed(
        book: earned.tradeskills,
        changes: [],
        achieved: changes,
        tables: rules.tables,
      )
    let #(state, written) =
      character_step.writing(
        state: recipes_queued(state: earned, rules:, changes:),
        frames: list.append(
          achievement_book.update_frames(changes:),
          tradeskill_step.profession_frames(
            state: earned,
            rules:,
            entries: raised,
          ),
        ),
      )
    let titled =
      achievement_earn.titles_of(
        tables: rules.tables,
        owned: state.titles,
        changes:,
      )
    let #(state, asked) =
      title_step.titles_asked(
        state:,
        rules:,
        titles: list.map(titled.grants, fn(source) { source.title_id }),
        received_unix_seconds: step.unix_seconds_of(now:),
      )
    #(
      state,
      list.flatten([
        logs,
        written,
        title_step.missing_title_logs(titled:),
        asked,
      ]),
    )
  }
  case answer {
    store.AchievementsSaved -> told([])
    store.AchievementsAlreadyStored ->
      told([
        character_step.already_stored_log(
          named:,
          earlier: "an earlier save whose answer was not seen wrote it",
        ),
      ])
    store.AchievementsNotHeld -> #(state, [
      character_step.not_held_log(named:, holder: "a later login"),
    ])
    store.AchievementsRefused(constraint:) -> #(state, [
      character_step.refused_log(named:, constraint:, undone: "saved"),
    ])
  }
}

/// A log line for each tick the gate held back because it could not read a prerequisite: a
/// warning the first time its prerequisite is met on the connection, a debug line after.
pub fn achievements_unread(
  state state: State,
  earned earned: achievement_earn.Earned,
) -> #(List(Out), Set(String)) {
  list.fold(earned.unread, #([], state.logged), fn(so_far, unread) {
    let #(logs, logged) = so_far
    let #(level, logged) =
      interaction.log_level(
        key: "achievement prerequisite "
          <> int.to_string(unread.prerequisite_id),
        logged:,
      )
    #(
      list.append(logs, [Log(level:, text: achievement_earn.describe(unread:))]),
      logged,
    )
  })
}
