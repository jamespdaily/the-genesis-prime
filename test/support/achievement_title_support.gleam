//// Achievements that name a title (`Achievement.characterTitleId`), earned by kills, for the
//// tests of the grant that follows an earn (`achievement_title_test`, `character_title_rule_test`).
//// The rows are the fixture's with type 5 achievements added, each of one creature, each naming a
//// title.

import character/character_loot_support as loot
import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask.{
  Answered, ByAchievement, SavingTitle,
}
import genesis_prime/character/character_out.{type Out, Ask}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/message as character_message
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store
import gleam/list
import support/achievement_support.{type Listed}
import support/character_rule_driver_support as driver
import support/fixture_tables
import support/planted_table.{Integer}

/// A creature of the fixture that a type 5 achievement below names.
pub const bot = 24_099

/// A second creature of the fixture, for a second achievement.
pub const dagun = 73_465

/// A third creature of the fixture, for a third achievement.
pub const beast = 73_464

/// The first of the achievements below: one slot, the creature `bot`.
pub const first = 20_001

/// The second: one slot, the creature `dagun`.
pub const second = 20_002

/// The third: one slot, the creature `beast`.
pub const third = 20_003

/// The achievement `id` of one creature, one kill completes it.
pub fn of_creature(id id: Int, creature creature: Int) -> Listed {
  achievement_support.creature_listing(id:, creatures: [creature])
}

/// Runs the body on the fixture's tables with these achievements added, each naming the title it
/// is paired with in `titled` (an achievement id and a CharacterTitle id).
pub fn with_titles(
  listed listed: List(Listed),
  titled titled: List(#(Int, Int)),
  body body: fn(table_store.Tables) -> a,
) -> a {
  let rows =
    achievement_support.listed_rows(rows: fixture_tables.rows(), listed:)
  let assert Ok(rows) =
    fixture_tables.change_all(
      rows:,
      edits: list.map(titled, fn(pair) {
        #("Achievement", pair.0, [#("characterTitleId", Integer(pair.1))])
      }),
    )
    as "the added Achievement rows take a characterTitleId"
  fixture_tables.on_rows(rows:, reaching: [], body:)
}

/// A level 10 Dominion character the store holds these achievement entries and titles for, at a
/// play: the state the entry builds and the rules over the tables.
pub fn loaded(
  tables tables: table_store.Tables,
  achievements achievements: List(store.HeldAchievement),
  titles titles: List(store.HeldTitle),
) -> #(State, Rules) {
  let character =
    world_entry_support.character(
      class: 1,
      faction: driver.player_faction,
      level: 10,
    )
  let #(_, played, _) =
    world_entry_support.entry_with_achievements_and_titles(
      tables:,
      character:,
      achievements:,
      titles:,
    )
  #(
    world_entry_support.judged(state: played),
    world_entry_support.character_rules(character: played, tables:),
  )
}

/// A character that holds `titles` and kills `creatures` in one input, up to the store's answer to
/// the save of the achievements those kills complete (saved): the state it is in, the rules and
/// what the rule did with that answer.
pub fn earned(
  tables tables: table_store.Tables,
  titles titles: List(store.HeldTitle),
  creatures creatures: List(Int),
) -> #(State, Rules, List(Out)) {
  let #(entered, state, rules) =
    driver.a_player_holding_achievements(tables:, held: [])
  let #(state, _) =
    driver.steps(
      state: State(..state, titles:),
      rules:,
      messages: list.append(
        list.map(creatures, fn(creature) {
          driver.a_kill_of(creature:, from: entered.unit.address)
        }),
        [loot.end_of_input()],
      ),
    )
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [
      driver.an_achievements_answer(answer: store.AchievementsSaved),
    ])
  #(state, rules, outs)
}

/// The store's answer to the save of a title.
pub fn a_titles_answer(
  answer answer: store.TitlesAnswer,
) -> character_message.Message {
  character_message.Answered(
    outcome: Answered(answer: store.ForTitles(answer:)),
  )
}

/// The ask the character makes for the grant of the title `title_id` that an earn owes, with
/// `then` the titles of the same earn that wait behind it.
pub fn title_ask(
  state state: State,
  rules rules: Rules,
  title_id title_id: Int,
  then then: List(Int),
) -> Out {
  let received_unix_seconds = world_entry_support.saved_at_entry() / 1000
  Ask(
    request: store.Titles(store.SaveTitle(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      title_id:,
      received_unix_seconds:,
    )),
    kind: SavingTitle(
      title_id:,
      received_unix_seconds:,
      source: ByAchievement(then:),
    ),
  )
}

/// The asks among the outs that save a title.
pub fn title_asks(outs outs: List(Out)) -> List(Out) {
  list.filter(outs, fn(out) {
    case out {
      Ask(kind: SavingTitle(..), ..) -> True
      _ -> False
    }
  })
}
