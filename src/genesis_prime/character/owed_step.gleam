//// What the server owes the player and takes at the end of an input: a quest to complete, a
//// won event's pay, hobbies, titles, recipes and the achievements queued.
////
//// ```
////   Completing(facts) ─▶ the next quest the server owes the player completed: Draw, then Ask;
////        with none owed, the next drop a kill owes: Draw(4) for its pick, Drawn ─▶ the picked item is
////        put in the holder and sent to the client (a loot notify and a pickup unit)
//// ```
////
//// - **A won public event's pay** is owed here (`State.events_won`, from the unit's
////   `EventEnded`) and taken at the end of an input after the quests, one event an ask, saved and
////   told as a turn-in's rewards are (genesis_prime/character/public_event_pay).

import genesis_prime/character/achievement_stands
import genesis_prime/character/achievement_step
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, Log}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step
import genesis_prime/character/experience.{Progress}
import genesis_prime/character/guild/guild
import genesis_prime/character/path_step
import genesis_prime/character/public_event_pay
import genesis_prime/character/quest/quest_step
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/character/residence/home_step
import genesis_prime/character/title_step
import genesis_prime/character/tradeskill/tradeskill_step
import genesis_prime/platform/step/step.{type Now, LogWarning}
import genesis_prime/shared/unit/unit_facts
import gleam/int
import gleam/list
import gleam/option.{None, Some}

/// The server's completion of the next quest it owes the player, taken at the end of an input
/// that goes on with the player in the world: a refusal is logged once and the next is taken; one
/// the rule accepts asks the store like a turn-in.
pub fn completing(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  case state.completing, state.asking, state.rolling {
    [quest_id, ..rest], None, None -> {
      let state = State(..state, completing: rest)
      let tables = rules.tables
      let wearer = character_step.wearer_of(state:, rules:, place: facts.place)
      case
        quest_turn_in.completed_by_server(
          quest_id:,
          asker: character_step.asker_from(state:, wearer:),
          progress: Progress(
            experience: state.experience,
            level: state.loaded.level,
            rest_experience: state.rest_experience,
          ),
          currencies: state.currencies,
          standings: state.standings,
          tradeskills: state.tradeskills,
          bonus: guild.bonus(
            state: state.guild,
            tables: rules.tables,
            now_unix_ms: step.unix_milliseconds(now:),
          ),
          wearer:,
          tables:,
          unix_seconds: step.unix_seconds_of(now:),
          unix_ms: step.unix_milliseconds(now:),
          logged: state.logged,
        )
      {
        quest_turn_in.Refused(effects:, logged:) -> {
          let #(logs, frames) = character_step.trade_effects(effects:)
          let #(state, written) =
            character_step.writing(state: State(..state, logged:), frames:)
          let #(state, more) = completing(state:, rules:, now:, facts:)
          #(state, list.flatten([logs, written, more]))
        }
        quest_turn_in.Asks(turn_in:, effects:, logged:) ->
          quest_step.start_turn_in(
            state: State(..state, logged:),
            rules:,
            now:,
            turn_in:,
            effects:,
            facts:,
            seq: None,
          )
      }
    }
    [], None, None ->
      case state.events_won {
        [won, ..rest] ->
          event_paid(
            state: State(..state, events_won: rest),
            rules:,
            now:,
            won:,
            facts:,
          )
        [] ->
          case character.owes_home(state:) {
            True ->
              home_step.settle_asked(
                state: State(..state, home_asked: True),
                rules:,
                asker: character_ask.HousingQuest,
              )
            False -> hobbies_reconciled(state:, rules:, now:, facts:)
          }
      }
    _, _, _ -> #(state, [])
  }
}

/// The pay of a won public event asked of the store as a turn-in is: one transaction, so the
/// character is paid it whole or not at all, and once, since it has left the queue. A pay the
/// store does not save is not asked again.
fn event_paid(
  state state: State,
  rules rules: Rules,
  now now: Now,
  won won: character.Won,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  quest_step.start_turn_in(
    state:,
    rules:,
    now:,
    turn_in: public_event_pay.turn_in(
      event_id: won.event_id,
      reward: won.reward,
      log: state.quests,
      progress: Progress(
        experience: state.experience,
        level: state.loaded.level,
        rest_experience: state.rest_experience,
      ),
      currencies: state.currencies,
      bonus: guild.bonus(
        state: state.guild,
        tables: rules.tables,
        now_unix_ms: step.unix_milliseconds(now:),
      ),
      tables: rules.tables,
    ),
    effects: [],
    facts:,
    seq: None,
  )
}

/// The hobbies a level-up gave (`State.hobbies_owed`), asked of the store in one save before
/// the titles. They are taken off as they are asked: a save the store did not make is made again
/// by the next play's load.
fn hobbies_reconciled(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  case state.hobbies_owed {
    [] -> titles_reconciled(state:, rules:, now:, facts:)
    changes ->
      tradeskill_step.tradeskills_asked(
        state: State(..state, hobbies_owed: []),
        rules:,
        changes:,
        facts:,
        seq: None,
      )
  }
}

/// The titles the character is owed (`State.titles_owed`: those the load found missing, those
/// a turn-in's achievements name and those the path's rewards give), taken after the quests:
/// the first is asked of the store as an earn's title is, with the same epoch fence, and the
/// others follow its answers. The server's choice: the title is repaired at the next play,
/// not saved in the transaction of the achievement, so that a title lost between the two saves
/// (a lost answer, a crash, a logout) is granted when its achievement is next loaded. A title
/// the character owns by then, or whose row is gone, is skipped; when none is asked the input
/// goes on to the reward recipes.
fn titles_reconciled(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  case state.titles_owed {
    [] -> recipes_reconciled(state:, rules:, now:, facts:)
    owed -> {
      let #(state, asked) =
        title_step.titles_asked(
          state: State(..state, titles_owed: []),
          rules:,
          titles: owed,
          received_unix_seconds: step.unix_seconds_of(now:),
        )
      case asked {
        [] -> recipes_reconciled(state:, rules:, now:, facts:)
        _ -> #(state, asked)
      }
    }
  }
}

/// The recipes owed to the character, all asked in one save before anything else is made of the
/// end of the input. They are taken off the queue as they are asked, so each is tried once: a list
/// the store did not take is owed again at the next play (`world_entry`). One the character holds
/// or that has no row asks nothing (`learn_taken`). When none is asked the input goes on to the
/// achievements.
fn recipes_reconciled(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  case state.recipes_owed {
    [] -> achievements_started(state:, rules:, now:, facts:)
    recipes -> {
      let #(state, outs) =
        tradeskill_step.learn_taken(
          state: State(..state, recipes_owed: []),
          rules:,
          tradeskill_schematic2_ids: recipes,
          asking: character_ask.LearningReward,
        )
      case state.asking {
        Some(_) -> #(state, outs)
        None -> {
          let #(state, more) =
            achievements_started(state:, rules:, now:, facts:)
          #(state, list.append(outs, more))
        }
      }
    }
  }
}

/// The judging of the saved state (`achievement_stands`), then what the events of the input
/// ticked, taken after the quests, the titles and the reward recipes and before the drops. The
/// judging is a save of its own that no player asked for: a play owes it, a reward recipe that a
/// slot names owes it (the queue of recipes is drained first, so one judging holds them all), and
/// an event asks it again while its answer never came (`character.StandsAsked`). The events wait
/// for its answer, then go in one batch asked of the store as one save, so each answer sends one
/// 0x00AF. A batch that changes nothing goes on in the same step.
fn achievements_started(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  case state.stands, state.achievements_owed {
    character.StandsOwed(played_filetime:), _
    | character.StandsAsked(played_filetime:), [_, ..]
    -> {
      let judged = State(..state, stands: character.StandsJudged)
      let #(judged, outs) =
        achievement_step.achievements_asked(
          state: judged,
          rules:,
          facts:,
          now_filetime: played_filetime,
          subjects: achievement_stands.subjects(state:, tables: rules.tables),
          kind: character_ask.JudgingAchievements,
        )
      case judged.asking {
        Some(_) -> #(
          State(..judged, stands: character.StandsAsked(played_filetime:)),
          outs,
        )
        None -> {
          let #(state, more) =
            achievements_started(state: judged, rules:, now:, facts:)
          #(state, list.append(outs, more))
        }
      }
    }
    _, [] -> path_step.path_missions_started(state:, rules:, now:, facts:)
    character.StandsJudged, [_, ..] as owed -> {
      let #(state, outs) =
        achievement_step.achievements_asked(
          state: State(..state, achievements_owed: []),
          rules:,
          facts:,
          now_filetime: now.filetime,
          subjects: owed,
          kind: character_ask.SavingAchievements,
        )
      case state.asking {
        Some(_) -> #(state, outs)
        None -> {
          let #(state, started) =
            path_step.path_missions_started(state:, rules:, now:, facts:)
          #(state, list.append(outs, started))
        }
      }
    }
  }
}

/// A save of the server's own that the next play owes again got no answer: one warning, and the
/// titles and recipes still owed wait for that play too, so a store that is away is not asked at
/// each input. While a judging has no answer (`character.StandsAsked`) the subjects owed to the
/// achievements are dropped as well: the next boundary would otherwise ask the judging again at
/// once, for as long as the store is away. The next event asks it.
pub fn owed_again(
  state state: State,
  text text: String,
) -> #(State, List(Out)) {
  let #(achievements_owed, dropped) = case state.stands {
    character.StandsAsked(..) -> #(
      [],
      "; "
        <> int.to_string(list.length(state.achievements_owed))
        <> " subjects owed to the achievements are dropped",
    )
    character.StandsOwed(..) | character.StandsJudged -> #(
      state.achievements_owed,
      "",
    )
  }
  #(State(..state, titles_owed: [], recipes_owed: [], achievements_owed:), [
    Log(
      level: LogWarning,
      text: text <> "; the next play owes it again" <> dropped,
    ),
  ])
}
