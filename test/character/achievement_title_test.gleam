//// The title an earned achievement grants (`achievement_earn.titles_of`, `character_rule`
//// `achievements_answered` and `titles_answered`, `title_grant.decide`). Expected values come
//// from these places.
//// - `Achievement.characterTitleId` (the column's name in the client's table): the achievement
////   names the CharacterTitle it grants. The client has no rule that grants it: the only places
////   that insert into its owned-title set are the 0x18A and 0x18B handlers (0x1403d61d0), so
////   that the server grants the title when the achievement completes is a marked guess.
//// - `opcode.0x18a`, handler 0x1403ca390: the title is added to the client's set at this
////   message, with already owned 0 for a title it did not hold, so one grant sends one 0x18A and
////   nothing else; the earn's own 0x00AF carries the achievement.
//// - A title the character holds, revoked or not, is an owned one (`title_grant.decide`): the
////   earn neither asks the store nor sends a second 0x18A.
//// - A guild's achievement row (flags bit 4) is not an entry the client holds
////   (`achievement_book.is_listed`), so it grants nothing.
//// - The real tables: 228 Achievement rows name a title, 2 of them guild rows.

import character/character_loot_support as loot
import character/world_entry_support
import genesis_prime/character/achievement_earn.{TitleSource, Titled}
import genesis_prime/character/character
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{type Rules}
import genesis_prime/data/message/owned_title_update.{OwnedTitleUpdate}
import genesis_prime/data/table/achievement
import genesis_prime/data/table/character_title
import genesis_prime/data/table/id.{CharacterTitleId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{HeldTitle, TitleNotHeld, TitleSaved}
import genesis_prime/shared/player/achievement_book
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import support/achievement_support.{Listed}
import support/achievement_title_support as titled
import support/character_rule_driver_support as driver
import support/client_tables
import tools/owned_test
import unitest

const frame_0xaf = 0x00AF

const frame_0x18a = 0x018A

/// The title 1 has no lifetime and no schedule in the client's table.
const title = 1

fn entered_at() -> Int {
  world_entry_support.saved_at_entry() / 1000
}

pub fn an_earned_achievement_grants_its_title_once_and_sends_0x18a_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- titled.with_titles(
    listed: [
      titled.of_creature(id: titled.first, creature: titled.bot),
      titled.of_creature(id: titled.second, creature: titled.dagun),
    ],
    titled: [#(titled.first, title), #(titled.second, title)],
  )
  // The kill completes the first achievement: its save is answered, then the title is asked.
  let #(state, rules, outs) =
    titled.earned(tables:, titles: [], creatures: [titled.bot])
  assert driver.written_ids(outs) == [frame_0xaf]
    as "opcode.0xaf: the achievement is told at the answer; the title is not sent before the store holds it"
  assert titled.title_asks(outs:)
    == [titled.title_ask(state:, rules:, title_id: title, then: [])]
    as "one ask saves the title, with the time of the earn, the account, the character and the epoch of the login"
  assert state.asking == Some(character_ask_of(title_id: title, then: []))
    as "the ask waits for its answer"
  assert state.titles == [] as "the title is the character's only at the answer"
  // The store saves it.
  let #(granted, sent) =
    driver.steps(state:, rules:, messages: [
      titled.a_titles_answer(answer: TitleSaved),
    ])
  assert granted.titles
    == [
      HeldTitle(
        title_id: title,
        revoked: False,
        received_unix_seconds: entered_at(),
      ),
    ]
    as "the set gains the title, not revoked, received at the earn"
  assert granted.asking == None as "and the ask is over"
  assert driver.written_ids(sent) == [frame_0x18a]
    as "opcode.0x18a: the one message that adds the entry, and no system line"
  assert world_entry_support.owned_title_updates(frames: driver.link_frames(
      outs: sent,
    ))
    == [OwnedTitleUpdate(title_id: title, already_owned: 0, revoked: 0)]
    as "already owned 0 is the client's 'You have earned the title'; revoked 0"
  assert driver.logs(sent) == [] as "a grant that took logs nothing"
  assert !driver.asks_or_ends(sent) as "and nothing more is asked"
  // A second achievement that names the same title, earned later.
  let #(second, _, second_outs) =
    titled.earned(tables:, titles: granted.titles, creatures: [titled.dagun])
  assert driver.written_ids(second_outs) == [frame_0xaf]
    as "the second achievement is told, and no 0x18A follows"
  assert titled.title_asks(outs: second_outs) == []
    as "a title the character holds is not asked of the store again"
  assert second.titles == granted.titles && second.asking == None
    as "and the held titles do not change"
  assert driver.logs(second_outs) == [] as "nothing is logged"
  // A title the character holds revoked. The client's 0x18A add path would clear the revoked
  // word of an entry it holds, so that the earn leaves the title revoked and sends nothing is
  // the server's own marked guess.
  let revoked = [
    HeldTitle(title_id: title, revoked: True, received_unix_seconds: 5),
  ]
  let #(kept, _, kept_outs) =
    titled.earned(tables:, titles: revoked, creatures: [titled.bot])
  assert driver.written_ids(kept_outs) == [frame_0xaf]
    as "a revoked title is held: the earn tells its achievement and sends no 0x18A"
  assert titled.title_asks(outs: kept_outs) == [] && kept.titles == revoked
    as "and it is not asked again, so it stays revoked"
  // Both achievements in one input: the one title is asked once.
  let #(both, both_rules, both_outs) =
    titled.earned(tables:, titles: [], creatures: [titled.bot, titled.dagun])
  assert titled.title_asks(outs: both_outs)
    == [
      titled.title_ask(
        state: both,
        rules: both_rules,
        title_id: title,
        then: [],
      ),
    ]
    as "two achievements of one input that name one title ask for it once"
}

fn character_ask_of(
  title_id title_id: Int,
  then then: List(Int),
) -> character_ask.Kind {
  character_ask.SavingTitle(
    title_id:,
    received_unix_seconds: entered_at(),
    source: character_ask.ByAchievement(then:),
  )
}

pub fn a_missing_title_row_and_a_guild_row_grant_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let missing = 9999
  use tables <- titled.with_titles(
    listed: [
      titled.of_creature(id: titled.first, creature: titled.bot),
      titled.of_creature(id: titled.second, creature: titled.dagun),
      Listed(
        ..titled.of_creature(id: titled.third, creature: titled.beast),
        flags: 4,
      ),
    ],
    titled: [
      #(titled.first, missing),
      #(titled.second, title),
      #(titled.third, title),
    ],
  )
  // The decision, on entries the changes of an earn hold.
  let changes = [
    achievement_support.met(id: titled.first),
    achievement_support.met(id: titled.second),
    achievement_support.met(id: titled.third),
    achievement_support.ticked(id: 20_004, word_a: 1),
  ]
  assert achievement_earn.titles_of(tables:, owned: [], changes:)
    == Titled(
      grants: [TitleSource(achievement_id: titled.second, title_id: title)],
      missing: [TitleSource(achievement_id: titled.first, title_id: missing)],
    )
    as "the missing row is named, the guild row is not granted, and a part-way entry names nothing"
  // The rule: one warning names the title and the achievement, and the title is not asked.
  let #(state, _, outs) =
    titled.earned(tables:, titles: [], creatures: [titled.bot])
  assert driver.warnings(outs)
    == [
      "the achievement 20001 names the title 9999, which no CharacterTitle row holds; no title was granted",
    ]
    as "one warning names the missing row once"
  assert titled.title_asks(outs:) == [] as "and no title is asked"
  assert state.asking == None && state.titles == []
    as "nothing is asked and nothing is held"
  assert driver.written_ids(outs) == [frame_0xaf]
    as "the achievement is told without a title"
  // The guild row: the earn does not tick it, so no ask follows a kill of its creature.
  let #(guild, _, guild_outs) =
    titled.earned(tables:, titles: [], creatures: [titled.beast])
  assert titled.title_asks(outs: guild_outs) == []
    && guild.titles == []
    && !list.any(driver.logs(outs: guild_outs), fn(line) {
      string.contains(line.1, "title")
    })
    as "a guild achievement grants nothing and logs nothing about a title"
}

pub fn every_real_titled_achievement_names_a_character_title_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let titled_rows =
    list.filter(achievement.all(tables), fn(row) { row.character_title_id != 0 })
  assert list.length(titled_rows) == 228
    as "Achievement.characterTitleId: 228 rows name a title"
  list.each(titled_rows, fn(row) {
    assert result.is_ok(character_title.get(
      tables:,
      id: CharacterTitleId(row.character_title_id),
    ))
      as "every row names a CharacterTitle row"
  })
  let listed =
    list.filter(titled_rows, fn(row) { achievement_book.is_listed(row:) })
  assert list.length(listed) == 226
    as "226 of them are not a guild's, which is what a grant can follow"
  // Every one completed at once: the decision names each title once, a guild's row none.
  let Titled(grants:, missing:) =
    achievement_earn.titles_of(
      tables:,
      owned: [],
      changes: list.map(titled_rows, fn(row) {
        achievement_support.met(id: row.id)
      }),
    )
  assert missing == [] as "no real achievement names a title the table lacks"
  assert list.map(grants, fn(source) { source.title_id })
    == list.unique(list.map(listed, fn(row) { row.character_title_id }))
    as "one grant for each title the listed rows name, in ascending achievement id"
  assert list.length(grants) == 192
    as "the 226 rows name 192 different titles: several achievements share one"
  // What the granted titles' rows hold: no spell to activate and no lifetime, so a grant that
  // sends the title and nothing else leaves nothing undone, and none of the 11 lifetime titles is
  // an achievement's.
  let rows =
    list.map(grants, fn(source) {
      let assert Ok(row) =
        character_title.get(tables:, id: CharacterTitleId(source.title_id))
      row
    })
  assert list.filter(rows, fn(row) { row.spell4_id_activate != 0 }) == []
    as "no granted title's row holds a spell to activate (spell4IdActivate)"
  assert list.filter(rows, fn(row) { row.life_time_seconds != 0 }) == []
    as "no granted title's row holds a lifetime"
}

const second_title = 2

const ninth_title = 9

/// Runs the body on tables where the first achievement names title 1, the second title 2, a
/// fourth title 9, a guild's third title 3 and a fifth a title no row holds.
fn naming_titles(body body: fn(table_store.Tables) -> a) -> a {
  titled.with_titles(
    listed: [
      titled.of_creature(id: titled.first, creature: titled.bot),
      titled.of_creature(id: titled.second, creature: titled.dagun),
      Listed(
        ..titled.of_creature(id: titled.third, creature: titled.beast),
        flags: 4,
      ),
      titled.of_creature(id: 20_004, creature: titled.bot),
      titled.of_creature(id: 20_005, creature: titled.dagun),
    ],
    titled: [
      #(titled.first, title),
      #(titled.second, second_title),
      #(titled.third, 3),
      #(20_004, ninth_title),
      #(20_005, 9999),
    ],
    body:,
  )
}

pub fn a_completed_achievement_whose_title_the_character_lacks_is_granted_at_the_first_end_of_an_input_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- naming_titles
  let #(state, rules) =
    titled.loaded(
      tables:,
      achievements: [
        achievement_support.met(id: titled.first),
        achievement_support.met(id: titled.second),
      ],
      titles: [],
    )
  assert state.titles_owed == [title, second_title]
    as "the play owes both titles, in ascending achievement id"
  assert character.owes_completion(state:)
    as "the connection fires the end of an input for what is owed"
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [loot.end_of_input()])
  assert titled.title_asks(outs:)
    == [titled.title_ask(state:, rules:, title_id: title, then: [second_title])]
    as "the first title is asked with the epoch of the login as the fence, the second behind it"
  assert state.titles_owed == [] as "and nothing is owed again"
  // The store saves the first: it is sent at once and the second is asked.
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [
      titled.a_titles_answer(answer: TitleSaved),
    ])
  assert driver.written_ids(outs) == [frame_0x18a]
    as "opcode.0x18a: the first title is sent, nothing else"
  assert titled.title_asks(outs:)
    == [titled.title_ask(state:, rules:, title_id: second_title, then: [])]
    as "the second title is asked"
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [
      titled.a_titles_answer(answer: TitleSaved),
    ])
  assert driver.written_ids(outs) == [frame_0x18a] as "the second title is sent"
  assert list.map(state.titles, fn(held) { held.title_id })
    == [title, second_title]
    as "the character holds both"
  assert state.asking == None && driver.logs(outs) == []
    as "the ask is over and nothing is logged"
}

pub fn a_title_held_a_missing_row_and_a_guild_row_grant_nothing_at_load_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- naming_titles
  let #(state, rules) =
    titled.loaded(
      tables:,
      achievements: [
        achievement_support.met(id: titled.first),
        achievement_support.met(id: titled.third),
        achievement_support.ticked(id: 20_004, word_a: 0),
        achievement_support.met(id: 20_005),
      ],
      titles: [
        HeldTitle(title_id: title, revoked: True, received_unix_seconds: 5),
      ],
    )
  assert state.titles_owed == []
    as "a title held (revoked too), a guild's row, a part-way entry and a row the table lacks owe nothing"
  assert !character.owes_completion(state:) as "so nothing is fired"
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [loot.end_of_input()])
  assert titled.title_asks(outs:) == [] && state.asking == None
    as "no title is asked"
  assert driver.logs(outs) == [] as "and nothing is logged"
  assert state.titles
    == [HeldTitle(title_id: title, revoked: True, received_unix_seconds: 5)]
    as "the held title is as it was, revoked"
  // The same character with one title it lacks: only that title is asked.
  let #(state, rules) =
    titled.loaded(
      tables:,
      achievements: [
        achievement_support.met(id: titled.first),
        achievement_support.met(id: titled.third),
        achievement_support.met(id: 20_004),
        achievement_support.met(id: 20_005),
      ],
      titles: [
        HeldTitle(title_id: title, revoked: True, received_unix_seconds: 5),
      ],
    )
  assert state.titles_owed == [ninth_title]
    as "the title 9 is the only one the character lacks and a row holds"
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [loot.end_of_input()])
  assert titled.title_asks(outs:)
    == [titled.title_ask(state:, rules:, title_id: ninth_title, then: [])]
    as "it is asked alone"
}

pub fn a_title_the_load_owes_is_asked_once_in_a_login_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- naming_titles
  let #(state, rules) =
    titled.loaded(
      tables:,
      achievements: [
        achievement_support.met(id: titled.first),
        achievement_support.met(id: titled.second),
      ],
      titles: [],
    )
  let #(asked, _) =
    driver.steps(state:, rules:, messages: [loot.end_of_input()])
  assert asked.asking != None as "the first end of an input asks"
  // Another end of the input while the ask is out asks nothing.
  let #(waiting, outs) =
    driver.steps(state: asked, rules:, messages: [loot.end_of_input()])
  assert titled.title_asks(outs:) == [] && waiting.asking == asked.asking
    as "no second ask is made while the first is out"
  // The store holds the character for a later login: nothing is saved, and the title is not
  // asked again in this login.
  let #(refused, outs) =
    driver.steps(state: waiting, rules:, messages: [
      titled.a_titles_answer(answer: TitleNotHeld),
    ])
  assert driver.warnings(outs)
    == [
      "the grant of the title 1 changed nothing: a later login holds the character",
    ]
    as "the refusal is logged"
  assert refused.titles == [] && refused.asking == None
    as "nothing is held and the ask is over"
  assert !character.owes_completion(state: refused)
    as "nothing is owed again in this login: the next login owes it"
  let #(_, outs) =
    driver.steps(state: refused, rules:, messages: [loot.end_of_input()])
  assert titled.title_asks(outs:) == []
    as "a later end of an input asks nothing"
}
