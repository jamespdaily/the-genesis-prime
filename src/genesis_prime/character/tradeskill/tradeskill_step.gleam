//// The character's tradeskills: the learn of a tradeskill or a recipe, the talents and the
//// hobbies.
////
//// ```
////   Learn(from, schematic) ─▶ Ask(Learning) when the table has the recipe and the set lacks it;
////        its answer: Learned ─▶ the set, one 0x085F and Copy(Items); NotHeld and
////        SchematicRefused ─▶ a log line (genesis_prime/character/tradeskill/schematic_book)
////   Forwarded(seq, Talent, facts) ─▶ a finish cast that runs, or talents.pick or talents.reset
////        refuses ─▶ a log line, Settled with the tradeskill's present 0x0860; allowed ─▶
////        Ask(ChangingTalents), its answer: stored ─▶ Settled with the tradeskill's 0x0860 (a reset:
////        then the currency's 0x0919), the 0x084C of every pick's bonuses and, for a circuit craft
////        held, its 0x0854; anything else ─▶ a log line, Settled with no frame
////        (genesis_prime/character/tradeskill/talents)
////   a step that raised the level past a hobby's (`store/hobby`: Runecrafting at 15) ─▶ owed, and
////        at the end of the input: Ask(Tradeskilling), its answer: one 0x0860 and the unit's tiers
//// ```

import genesis_prime/character/achievement_earn
import genesis_prime/character/achievement_stands
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, Log}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step.{Told}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/interaction
import genesis_prime/character/item/currency
import genesis_prime/character/item/holding_step
import genesis_prime/character/item/item_step
import genesis_prime/character/item/supply_satchel
import genesis_prime/character/quest/quest_progress_step
import genesis_prime/character/tradeskill/grid_craft
import genesis_prime/character/tradeskill/schematic_book
import genesis_prime/character/tradeskill/talents
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/character/tradeskill/tradeskill_trainer
import genesis_prime/data/message/schematic_learned
import genesis_prime/data/table/id.{type TradeskillId}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now, LogDebug, LogWarning}
import genesis_prime/platform/store/hobby
import genesis_prime/platform/store/store
import genesis_prime/shared/tradeskill/talent_bonus
import genesis_prime/shared/unit/copy.{TradeskillsChanged}
import genesis_prime/shared/unit/unit_facts
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, Some}
import gleam/set

/// The answer to an ask of this feature (`character_ask.TradeskillReading`).
pub fn answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  reading reading: character_ask.TradeskillReading,
) -> #(State, List(Out)) {
  case reading {
    character_ask.ReadLearning(messages:, answer:) ->
      learn_answered(state:, rules:, messages:, by: TaughtByPlayer, answer:)
    character_ask.ReadLearningReward(messages:, answer:) ->
      learn_answered(
        state:,
        rules:,
        messages:,
        by: TaughtByReward(now_filetime: now.filetime),
        answer:,
      )
    character_ask.ReadTradeskilling(changes:, facts:, seq:, answer:) ->
      tradeskill_answered(state:, rules:, now:, facts:, changes:, seq:, answer:)
    character_ask.ReadChangingTalents(request:, seq:, answer:) ->
      talents_answered(state:, rules:, request:, seq:, answer:)
  }
}

/// The state that owes the hobbies a step's level-up unlocked (`hobby.lacked`): the end of the
/// input asks the store for them (`hobbies_reconciled`), as an ask is not the unit's event's to
/// make. Those the character lacked before the rise are the load's to give.
pub fn hobbies_unlocked(before before: Int, state state: State) -> State {
  use <- bool.guard(when: state.loaded.level == before, return: state)
  let held = state.tradeskills
  let lacked_before = hobby.lacked(held:, level: before)
  let unlocked =
    hobby.lacked(held:, level: state.loaded.level)
    |> list.filter(fn(entry) { !list.contains(lacked_before, entry) })
  State(..state, hobbies_owed: list.append(state.hobbies_owed, unlocked))
}

/// The unit's copy of the tradeskill tiers after a step that changed them: a tradeskill learned
/// or dropped, or experience that reached a tier.
pub fn tiers_copied(
  before before: List(store.HeldTradeskill),
  state state: State,
  rules rules: Rules,
) -> #(State, List(Out)) {
  use <- bool.guard(when: state.tradeskills == before, return: #(state, []))
  let tiers =
    tradeskill_book.tiers(book: state.tradeskills, tables: rules.tables)
  use <- bool.guard(
    when: tradeskill_book.tiers(book: before, tables: rules.tables) == tiers,
    return: #(state, []),
  )
  let #(state, out, _) =
    character_step.copy_sent(
      state:,
      change: TradeskillsChanged(tiers:),
      before: [],
    )
  #(state, [out])
}

/// The character is taught a recipe, by its unit or as an achievement's reward (`kind` makes the
/// ask of either): one the table has no row for or the character holds
/// asks nothing and writes nothing, any other is saved by the store first and told on its answer
/// (`learn_answered`).
pub fn learn_taken(
  state state: State,
  rules rules: Rules,
  tradeskill_schematic2_ids tradeskill_schematic2_ids: List(Int),
  asking kind: fn(List(schematic_learned.SchematicLearned)) ->
    character_ask.Kind,
) -> #(State, List(Out)) {
  let taught =
    schematic_book.taught(
      known: state.schematics,
      tables: rules.tables,
      recipes: tradeskill_schematic2_ids,
      places: item_step.places_of(state:),
    )
  let dropped = case taught.dropped {
    [] -> []
    _ -> [
      Log(
        level: LogWarning,
        text: "a learn of a recipe was dropped: "
          <> schematic_book.dropped_text(dropped: taught.dropped),
      ),
    ]
  }
  case taught.told, taught.dropped {
    [_, ..], _ -> {
      let #(state, asked) =
        character_step.asks_store(
          state:,
          request: store.Schematics(store.LearnSchematic(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            tradeskill_schematic2_ids: schematic_book.ids(messages: taught.told),
          )),
          kind: kind(taught.told),
        )
      #(state, list.append(dropped, asked))
    }
    [], [_, ..] -> #(state, dropped)
    [], [] -> #(state, [
      Log(
        level: LogDebug,
        text: "a learn of "
          <> schematic_book.named(recipes: tradeskill_schematic2_ids)
          <> ", which the character holds, was dropped",
      ),
    ])
  }
}

/// Who taught a recipe: the player (an item, a trainer, a grid craft), or an achievement that
/// rewards it, learned at `now_filetime`. A reward's tick is one no player asked for, so it goes
/// with the judging, which lets the player play on when its save gets no answer.
pub type Teacher {
  TaughtByPlayer
  TaughtByReward(now_filetime: Int)
}

/// The state that owes a judging of the saved state: from `now_filetime`, unless one is owed or
/// unanswered already, which keeps its own moment (a play's rows are complete from the play).
fn judging_owed(state state: State, now_filetime now_filetime: Int) -> State {
  let played_filetime = case state.stands {
    character.StandsOwed(played_filetime:)
    | character.StandsAsked(played_filetime:) -> played_filetime
    character.StandsJudged -> now_filetime
  }
  State(..state, stands: character.StandsOwed(played_filetime:))
}

/// The store answered a learn. Each recipe told is added to the set and told in one 0x085F,
/// because the client holds only a recipe this login told it and the set lacked it
/// (`schematic_book`); the unit is given the set in one items copy. A learn the player made tells
/// its recipe whether the store added it or held it already; a list of rewards tells the ids the
/// save added. A recipe the set lacked and a slot names ticks: one the player taught is owed to
/// the achievements (`achievements_owed_by`), and a reward's owes the judging of the saved state
/// (`Teacher`). A character another login holds, or an id the database refused, changes nothing,
/// tells nothing and owes nothing, and play goes on.
pub fn learn_answered(
  state state: State,
  rules rules: Rules,
  messages messages: List(schematic_learned.SchematicLearned),
  by by: Teacher,
  answer answer: store.SchematicsAnswer,
) -> #(State, List(Out)) {
  let named = schematic_book.named(recipes: schematic_book.ids(messages:))
  case answer {
    store.Learned(added:) -> {
      let #(told, logs) = case by, added {
        TaughtByPlayer, [] -> #(messages, [
          character_step.already_stored_log(
            named:,
            earlier: "the character learned it before, and the answer was not seen",
          ),
        ])
        TaughtByPlayer, _ -> #(messages, [])
        TaughtByReward(..), _ -> #(
          list.filter(messages, fn(message) {
            list.contains(added, message.tradeskill_schematic2_id)
          }),
          [],
        )
      }
      recipes_told(state:, rules:, messages: told, by:, logs:)
    }
    // A later login refuses every save that follows, so no other reward recipe is asked.
    store.NotHeld -> #(State(..state, recipes_owed: []), [
      character_step.not_held_log(
        named: "the learn of " <> named,
        holder: "a later login",
      ),
    ])
    store.SchematicRefused(constraint:) -> #(state, [
      character_step.refused_log(named:, constraint:, undone: "learned"),
    ])
  }
}

/// The recipes `messages` are added to the set, owed to the achievements (`Teacher`) and told,
/// with one items copy for them all.
fn recipes_told(
  state state: State,
  rules rules: Rules,
  messages messages: List(schematic_learned.SchematicLearned),
  by by: Teacher,
  logs logs: List(Out),
) -> #(State, List(Out)) {
  use <- bool.guard(when: list.is_empty(messages), return: #(state, logs))
  let ids = schematic_book.ids(messages:)
  let subjects =
    list.filter(ids, fn(id) { !set.contains(state.schematics, id) })
    |> list.map(achievement_earn.Schematic)
  let taught =
    State(..state, schematics: list.fold(ids, state.schematics, set.insert))
  let owed = case by {
    TaughtByPlayer ->
      character_step.achievements_owed_by(state: taught, rules:, subjects:)
    TaughtByReward(now_filetime:) ->
      case
        list.any(subjects, fn(subject) {
          achievement_earn.names(tables: rules.tables, subject:)
        })
      {
        True -> judging_owed(state: taught, now_filetime:)
        False -> taught
      }
  }
  let #(state, written) =
    character_step.writing(
      state: owed,
      frames: list.map(messages, fn(message) { schematic_book.frame(message:) }),
    )
  let #(state, copied, _) =
    holding_step.items_copied(state:, items: state.items, before: [])
  #(state, list.flatten([logs, written, copied]))
}

/// The client's 0x0857: a learn from no open trainer window or for a tradeskill the window does
/// not list, a learn the client's window never offers, or of an entry the book holds active,
/// settles the intent at once with no frame; an accepted learn or swap asks the store to save its
/// entries. The book, the client's 0x0860 and the intent wait for the answer, so a second click is
/// judged against the book that answer leaves (`tradeskill_answered`).
pub fn tradeskill_taken(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  learn learn: TradeskillId,
  replaced replaced: Option(TradeskillId),
) -> #(State, List(Out)) {
  let named = "the learn of the tradeskill " <> int.to_string(learn.value)
  case
    tradeskill_trainer.admits(
      opened: interaction.trainer_of(window: state.window),
      learn:,
    )
  {
    Error(not_taken) ->
      tradeskill_refused(
        state:,
        seq:,
        named:,
        words: tradeskill_trainer.refusal_words(reason: not_taken),
        frames: [],
      )
    Ok(Nil) ->
      case
        tradeskill_book.learn(
          book: state.tradeskills,
          tables: rules.tables,
          tradeskill_id: learn,
          replaced:,
        )
      {
        tradeskill_book.Learned(changes:, ..) ->
          tradeskills_asked(state:, rules:, changes:, facts:, seq: Some(seq))
        tradeskill_book.AlreadyActive ->
          character_step.intent_settled(
            state:,
            seq:,
            before: [
              Log(
                level: LogDebug,
                text: named
                  <> " changed nothing: the character holds it as an active entry",
              ),
            ],
            frames: [],
            told: character_step.quiet,
            copied: [],
          )
        tradeskill_book.Refused(reason:) ->
          tradeskill_refused(
            state:,
            seq:,
            named:,
            words: tradeskill_book.refusal_words(reason:),
            frames: [],
          )
      }
  }
}

/// The ask of the store to save the entries `changes`, for the client's intent `seq` when a
/// learn made them and for none when a level-up gave them.
pub fn tradeskills_asked(
  state state: State,
  rules rules: Rules,
  changes changes: List(store.HeldTradeskill),
  facts facts: unit_facts.Facts,
  seq seq: Option(Int),
) -> #(State, List(Out)) {
  character_step.asks_store(
    state:,
    request: store.Tradeskills(store.SaveTradeskills(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      changes:,
    )),
    kind: character_ask.Tradeskilling(changes:, facts:, seq:),
  )
}

/// A learn or a change of talents that is not taken: one log line (a warning the first time its
/// key is met on the connection, a debug line after), and the intent settles at once with
/// `frames`.
fn tradeskill_refused(
  state state: State,
  seq seq: Int,
  named named: String,
  words words: tradeskill_book.RefusalWords,
  frames frames: List(Frame),
) -> #(State, List(Out)) {
  let #(level, logged) =
    interaction.log_level(key: words.key, logged: state.logged)
  character_step.intent_settled(
    state: State(..state, logged:),
    seq:,
    before: [Log(level:, text: named <> " is refused: " <> words.text)],
    frames:,
    told: character_step.quiet,
    copied: [],
  )
}

/// The client's 0x084E or 0x0858, judged by `talents.pick` or `talents.reset`: a change the
/// client would not send changes nothing, is logged and is answered with the tradeskill's present
/// 0x0860, and any other is asked of the store. The answer corrects a client that shows older
/// picks: a craft's 0x0860 goes by the unit and can reach the client after that of a pick or a
/// reset made since.
pub fn talent_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  asked asked: intent_character.TalentAsked,
) -> #(State, List(Out)) {
  let ask = fn(request) {
    character_step.asks_store(
      state:,
      request: store.Talents(request),
      kind: character_ask.ChangingTalents(request:, seq:),
    )
  }
  let #(change, changed) = case asked {
    intent_character.TalentPick(tradeskill_id:, ..) -> #("pick", tradeskill_id)
    intent_character.TalentReset(tradeskill_id:) -> #("reset", tradeskill_id)
  }
  let refused = fn(words) {
    tradeskill_refused(
      state:,
      seq:,
      named: "the talent "
        <> change
        <> " of the tradeskill "
        <> int.to_string(changed.value),
      words:,
      frames: profession_told(state:, rules:, tradeskill_id: changed.value),
    )
  }
  use <- bool.lazy_guard(
    when: option.is_some(state.grid_craft.finishing),
    return: fn() { refused(talents.finishing_words()) },
  )
  case asked {
    intent_character.TalentPick(tradeskill_id:, tier_index:, bonus_id:) ->
      case
        talents.pick(
          book: state.tradeskills,
          talents: talents_of(state:, rules:),
          tables: rules.tables,
          tradeskill_id: tradeskill_id.value,
          tier_index:,
          bonus_id:,
        )
      {
        Error(reason) -> refused(talents.pick_words(reason:))
        Ok(pick) ->
          ask(store.PickTalent(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            pick:,
          ))
      }
    intent_character.TalentReset(tradeskill_id:) ->
      case
        talents.reset(
          book: state.tradeskills,
          picks: state.talent_picks,
          currencies: state.currencies,
          tables: rules.tables,
          tradeskill_id: tradeskill_id.value,
        )
      {
        Error(reason) -> refused(talents.reset_words(reason:))
        Ok(talents.Reset(tradeskill_id:, picks:, price:)) ->
          ask(store.ResetTalents(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            tradeskill_id:,
            picks:,
            price:,
          ))
      }
  }
}

/// The store answered a change of the picked talents. A pick stored, or already stored, is kept
/// and told in the tradeskill's 0x0860. A reset drops the tradeskill's picks and tells its
/// 0x0860 and then the currency's 0x0919, in that order because the talent window redraws at
/// the currency change (`TradeskillTalents.lua`). Anything else changes nothing and tells
/// nothing, and play goes on.
pub fn talents_answered(
  state state: State,
  rules rules: Rules,
  request request: store.TalentsRequest,
  seq seq: Int,
  answer answer: store.TalentsAnswer,
) -> #(State, List(Out)) {
  let settled = fn(state, logs, frames) {
    character_step.intent_settled(
      state:,
      seq:,
      before: logs,
      frames:,
      told: character_step.quiet,
      copied: [],
    )
  }
  let picked = fn(pick: store.HeldTalent, logs) {
    let state = State(..state, talent_picks: [pick, ..state.talent_picks])
    settled(
      state,
      logs,
      list.append(
        profession_told(state:, rules:, tradeskill_id: pick.tradeskill_id),
        bonuses_told(state:, rules:),
      ),
    )
  }
  let named = talents.save_named(request:)
  let unchanged = fn(why) {
    settled(
      state,
      [Log(level: LogWarning, text: named <> " changed nothing: " <> why)],
      [],
    )
  }
  case request, answer {
    store.PickTalent(pick:, ..), store.TalentPicked -> picked(pick, [])
    store.PickTalent(pick:, ..), store.TalentAlreadyPicked ->
      picked(pick, [
        character_step.already_stored_log(
          named:,
          earlier: "an earlier save whose answer was not seen wrote it",
        ),
      ])
    store.PickTalent(..), store.TalentTierTaken ->
      unchanged("the store holds another pick in the tier")
    store.ResetTalents(tradeskill_id:, price:, ..), store.TalentsReset(amount:)
    -> {
      let state =
        State(
          ..state,
          talent_picks: list.filter(state.talent_picks, fn(pick) {
            pick.tradeskill_id != tradeskill_id
          }),
          currencies: currency.with_amount(
            currencies: state.currencies,
            currency_type_id: price.currency_type_id,
            total: amount,
          ),
        )
      settled(
        state,
        [],
        list.flatten([
          profession_told(state:, rules:, tradeskill_id:),
          [
            currency.changed_frame(
              currency_type_id: price.currency_type_id,
              total: amount,
            ),
          ],
          bonuses_told(state:, rules:),
        ]),
      )
    }
    store.ResetTalents(..), store.TalentsNotReset ->
      unchanged("the store holds other picks or another amount")
    _, store.TalentsNotHeld ->
      settled(
        state,
        [character_step.not_held_log(named:, holder: "a later login")],
        [],
      )
    _, store.TalentsRefused(constraint:) ->
      settled(
        state,
        [character_step.refused_log(named:, constraint:, undone: "saved")],
        [],
      )
    store.PickTalent(..), store.TalentsReset(..)
    | store.PickTalent(..), store.TalentsNotReset
    | store.ResetTalents(..), store.TalentPicked
    | store.ResetTalents(..), store.TalentAlreadyPicked
    | store.ResetTalents(..), store.TalentTierTaken
    -> panic as "the store answers a talent request with an answer of its kind"
  }
}

/// The store answered a tradeskill save: entries stored, or already stored, are written to the
/// book and told in one 0x0860 each, in the order of the changes, because the client holds only
/// an entry this login told it; the frames ride in the settled intent, or are written when a
/// level-up asked (no intent), followed by what the new
/// book counts for the quests (the 0x361 and 0x35C of `settled_by`). A character another login
/// holds, or an entry the database refused, changes nothing and tells nothing, and play goes on.
pub fn tradeskill_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  changes changes: List(store.HeldTradeskill),
  seq seq: Option(Int),
  answer answer: store.TradeskillsAnswer,
) -> #(State, List(Out)) {
  let named = tradeskill_book.save_named(changes:)
  let told = fn(logs) {
    let #(state, joined) =
      holding_step.auto_recipes_joined(
        state: State(
          ..state,
          tradeskills: tradeskill_book.applied(
            book: state.tradeskills,
            changes:,
          ),
        ),
        rules:,
      )
    let #(state, copy, waits) = case joined {
      True -> holding_step.items_copied(state:, items: state.items, before: [])
      False -> #(state, [], [])
    }
    let state = tiers_owed(state:, rules:, changes:)
    let #(state, settled) =
      quest_progress_step.settled_by(state:, rules:, now:, facts:)
    character_step.settled_or_written(
      state:,
      seq:,
      before: list.append(logs, copy),
      frames: list.append(
        profession_frames(state:, rules:, entries: changes),
        settled.frames,
      ),
      told: Told(..settled, frames: []),
      copied: waits,
    )
  }
  let nothing_told = fn(log) {
    character_step.settled_or_written(
      state:,
      seq:,
      before: [log],
      frames: [],
      told: character_step.quiet,
      copied: [],
    )
  }
  case answer {
    store.TradeskillsSaved -> told([])
    store.TradeskillsAlreadyStored ->
      told([
        character_step.already_stored_log(
          named:,
          earlier: "an earlier save whose answer was not seen wrote it",
        ),
      ])
    store.TradeskillsNotHeld ->
      nothing_told(character_step.not_held_log(named:, holder: "a later login"))
    store.TradeskillsRefused(constraint:) ->
      nothing_told(character_step.refused_log(
        named:,
        constraint:,
        undone: "saved",
      ))
  }
}

/// What a saved craft or gather does to the satchel and the book: the state, which owes the tier
/// the experience reached to the achievements, whether that tier joined a recipe, and the 0x860
/// when the experience moved.
pub fn earned(
  state state: State,
  rules rules: Rules,
  entry entry: store.HeldTradeskill,
  experience_after experience_after: Int,
  satchel satchel: List(store.MaterialChange),
) -> #(State, Bool, List(Frame)) {
  let gained = store.HeldTradeskill(..entry, experience: experience_after)
  let state =
    State(
      ..state,
      materials: supply_satchel.after(held: state.materials, changes: satchel),
      tradeskills: tradeskill_book.applied(book: state.tradeskills, changes: [
        gained,
      ]),
    )
  let #(state, joined) = holding_step.auto_recipes_joined(state:, rules:)
  case experience_after == entry.experience {
    True -> #(state, joined, [])
    False -> #(
      tiers_owed(state:, rules:, changes: [gained]),
      joined,
      profession_frames(state:, rules:, entries: [gained]),
    )
  }
}

/// What the profession records say of the character's talents.
fn talents_of(
  state state: State,
  rules rules: Rules,
) -> tradeskill_book.Talents {
  talents.of(
    achievements: state.achievements,
    picks: state.talent_picks,
    tables: rules.tables,
  )
}

/// What follows a change of the picks: the client's whole list of bonuses, an empty one too,
/// and for a circuit craft held its 0x0854 again, on which the craft window redraws the limits
/// the bonuses change (0x084C alone redraws nothing).
fn bonuses_told(state state: State, rules rules: Rules) -> List(Frame) {
  [
    talent_bonus.frame(bonuses: bonuses_of(state:, rules:)),
    ..grid_craft.redrawn(current: state.grid_craft.current)
  ]
}

/// The bonuses of the talents the state holds.
pub fn bonuses_of(
  state state: State,
  rules rules: Rules,
) -> talent_bonus.Bonuses {
  talent_bonus.of(picks: state.talent_picks, tables: rules.tables)
}

/// One 0x0860 for each of the entries, with the talents the state holds.
pub fn profession_frames(
  state state: State,
  rules rules: Rules,
  entries entries: List(store.HeldTradeskill),
) -> List(Frame) {
  // Most achievement saves raise no point, so the talents are worked out only for a frame.
  use <- bool.guard(when: list.is_empty(entries), return: [])
  let talents = talents_of(state:, rules:)
  list.map(entries, fn(entry) { tradeskill_book.frame(entry:, talents:) })
}

/// The 0x0860 of the tradeskill as the state holds it, none for one the character does not hold.
fn profession_told(
  state state: State,
  rules rules: Rules,
  tradeskill_id tradeskill_id: Int,
) -> List(Frame) {
  profession_frames(
    state:,
    rules:,
    entries: list.filter(state.tradeskills, fn(entry) {
      entry.tradeskill_id == tradeskill_id
    }),
  )
}

/// The state that owes the achievements the tiers the tradeskills of `changes` hold.
fn tiers_owed(
  state state: State,
  rules rules: Rules,
  changes changes: List(store.HeldTradeskill),
) -> State {
  character_step.achievements_owed_by(
    state:,
    rules:,
    subjects: achievement_stands.tiers_reached(
      book: state.tradeskills,
      changes:,
      tables: rules.tables,
    ),
  )
}

/// The unit's learn of one schematic.
pub fn learn_asked(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  tradeskill_schematic2_id tradeskill_schematic2_id: Int,
) -> #(State, List(Out)) {
  learn_taken(
    state:,
    rules:,
    tradeskill_schematic2_ids: [tradeskill_schematic2_id],
    asking: character_ask.Learning,
  )
}
