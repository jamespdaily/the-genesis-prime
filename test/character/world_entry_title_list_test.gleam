//// The list of the character's owned titles that a play sends the client (0x018B,
//// `title_grant.entries`). Expected values come from these places.
//// - `opcode.0x18b`, handler `0x140615f20`: the message holds a count and that many entries (a
////   title id of 14 bits, a revoked bit, a scheduled bit and 32 bits of remaining time); the
////   client empties its owned-title set and writes each entry, skipping an entry whose title has
////   no CharacterTitle row (`opcode.0x18b.remaining_unit`).
//// - `opcode.0x18b.set_lifetime`: the client's set starts empty at each play and the join from
////   inside the world (the Holocrypt's 0xAD) keeps it, so a character with no title needs no
////   frame and a join needs none either.
//// - `0x1403d6d10` (`IsOwnedTitleHeld`): an entry of a row with a lifetime is held only until its
////   remaining time ends, and the store keeps no remaining time, so such a row is left out. The
////   committed rows (`table_rows -- CharacterTitle`): titles 1, 2 and 3 have no lifetime, titles
////   4, 5, 6, 7, 8, 11 to 15 and 46 have one, and the table holds no row for the ids 441 and up.
//// - `opcode.0x18b.entry_order`: where 0x18B goes among the frames of the entry changes nothing
////   the player sees. Marked choice of the server: right after the 0xAE list.

import character/world_entry_support as support
import genesis_prime/character/character
import genesis_prime/character/world_entry
import genesis_prime/data/message/owned_title_entry.{OwnedTitleEntry}
import genesis_prime/platform/store/store.{HeldTitle}
import genesis_prime/unit/state as unit_state
import gleam/list
import gleam/string
import support/achievement_support.{Listed}
import support/achievement_title_support as titled
import support/character_tables
import tools/owned_test

const message_0x00ae = 0x00AE

const message_0x018b = 0x018B

/// The effects of a play of a level 3 Medic whom the store holds these titles for, in order, and
/// the player and unit the play builds.
fn play(
  held held: List(store.HeldTitle),
) -> #(List(world_entry.Effect), character.State, unit_state.State) {
  support.entry_with_titles(
    tables: character_tables.shared(),
    character: support.character(class: 4, faction: 166, level: 3),
    titles: held,
  )
}

pub fn the_owned_titles_list_follows_the_achievements_list_in_a_play_and_is_left_out_when_empty_or_at_a_join_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(effects, played, entered) =
    play(held: [
      HeldTitle(title_id: 1, revoked: False, received_unix_seconds: 0),
      HeldTitle(title_id: 2, revoked: True, received_unix_seconds: 0),
    ])
  let frames = support.frames_of(effects:)
  assert support.owned_title_lists(frames:)
    |> list.map(fn(message) { message.entries })
    == [
      [
        OwnedTitleEntry(
          title_id: 1,
          revoked: 0,
          scheduled: 0,
          remaining_time: 0,
        ),
        OwnedTitleEntry(
          title_id: 2,
          revoked: 1,
          scheduled: 0,
          remaining_time: 0,
        ),
      ],
    ]
    as "a play sends one 0x18B with the two titles in id order, the revoked bit as saved, and the scheduled bit and remaining time 0 of a row with no lifetime"
  let ids = list.map(frames, fn(frame) { frame.message_id })
  assert list.drop_while(ids, fn(id) { id != message_0x00ae })
    |> list.take(2)
    == [message_0x00ae, message_0x018b]
    as "the list is the frame right after the achievements list"
  assert world_entry.warnings_of(effects:) == []
    as "a title with a row and no lifetime is left out of nothing, so nothing is logged"
  let rejoin = support.rejoining_effects(character: played, entered:)
  assert support.owned_title_lists(frames: support.frames_of(effects: rejoin))
    == []
    as "a join from inside the world keeps the set the client holds, so it sends no list"
  assert world_entry.warnings_of(effects: rejoin) == [] as "and logs nothing"
  let #(none, _, _) = play(held: [])
  assert support.owned_title_lists(frames: support.frames_of(effects: none))
    == []
    as "a character with no title is sent no 0x18B: the client's set is empty at a play, so a count of 0 would add nothing"
  assert world_entry.warnings_of(effects: none) == []
  // Titles the table cannot send: 4 and 46 are rows with a lifetime (120 and 600 seconds), 441
  // has no row.
  let #(effects, played, entered) =
    play(held: [
      HeldTitle(title_id: 1, revoked: False, received_unix_seconds: 0),
      HeldTitle(title_id: 4, revoked: False, received_unix_seconds: 0),
      HeldTitle(title_id: 46, revoked: False, received_unix_seconds: 0),
      HeldTitle(title_id: 3, revoked: False, received_unix_seconds: 0),
      HeldTitle(title_id: 441, revoked: False, received_unix_seconds: 0),
    ])
  let sent =
    support.owned_title_lists(frames: support.frames_of(effects:))
    |> list.map(fn(message) { message.entries })
  assert sent
    == [
      [
        OwnedTitleEntry(
          title_id: 1,
          revoked: 0,
          scheduled: 0,
          remaining_time: 0,
        ),
        OwnedTitleEntry(
          title_id: 3,
          revoked: 0,
          scheduled: 0,
          remaining_time: 0,
        ),
      ],
    ]
    as "the entry of title 4 and of title 46 (rows with a lifetime of 120 and 600 seconds) and of title 441 (no row) is not sent, the others are, in the saved order"
  let warnings = world_entry.warnings_of(effects:)
  assert list.length(warnings) == 3 as "one line for each title left out"
  let line_for = fn(id, reason) {
    list.filter(warnings, fn(text) {
      string.contains(text, " " <> id <> " ") && string.contains(text, reason)
    })
    |> list.length
  }
  assert line_for("4", "lifetime") == 1
    as "title 4 is logged with its reason, a lifetime"
  assert line_for("46", "lifetime") == 1 as "so is title 46"
  assert line_for("441", "no CharacterTitle row") == 1
    as "title 441 is logged with its reason, no row"
  let all_out =
    play(held: [
      HeldTitle(title_id: 5, revoked: False, received_unix_seconds: 0),
      HeldTitle(title_id: 441, revoked: False, received_unix_seconds: 0),
    ])
  assert support.owned_title_lists(frames: support.frames_of(effects: all_out.0))
    == []
    as "when every saved title is left out no frame is sent, not a list of count 0"
  assert list.length(world_entry.warnings_of(effects: all_out.0)) == 2
    as "and each is logged"
  let rejoin = support.rejoining_effects(character: played, entered:)
  assert world_entry.warnings_of(effects: rejoin) == []
    as "a join logs no title: it sends none"
}

pub fn a_play_owes_the_title_of_each_completed_achievement_the_character_lacks_and_a_join_keeps_what_is_owed_test() -> Nil {
  use <- owned_test.run(60_000)
  // Achievement 1 names title 1 (held, revoked), 2 title 2, a guild's 3 title 3, 4 title 9, 5 a
  // title no row holds, and 6 title 2 again.
  use tables <- titled.with_titles(
    listed: [
      titled.of_creature(id: titled.first, creature: titled.bot),
      titled.of_creature(id: titled.second, creature: titled.dagun),
      Listed(
        ..titled.of_creature(id: titled.third, creature: titled.beast),
        flags: 4,
      ),
      titled.of_creature(id: 20_004, creature: titled.bot),
      titled.of_creature(id: 20_005, creature: titled.dagun),
      titled.of_creature(id: 20_006, creature: titled.beast),
    ],
    titled: [
      #(titled.first, 1),
      #(titled.second, 2),
      #(titled.third, 3),
      #(20_004, 9),
      #(20_005, 9999),
      #(20_006, 2),
    ],
  )
  let character = support.character(class: 4, faction: 166, level: 3)
  let play = fn(achievements) {
    support.entry_with_achievements_and_titles(
      tables:,
      character:,
      achievements:,
      titles: [
        HeldTitle(title_id: 1, revoked: True, received_unix_seconds: 5),
      ],
    )
  }
  let #(effects, played, entered) =
    play([
      achievement_support.met(id: titled.first),
      achievement_support.met(id: titled.second),
      achievement_support.met(id: titled.third),
      achievement_support.met(id: 20_004),
      achievement_support.met(id: 20_005),
      achievement_support.met(id: 20_006),
    ])
  assert played.titles_owed == [2, 9]
    as "a play owes a title a completed listed achievement names that the character lacks and a row holds, once each, in ascending achievement id: not the held (revoked) title 1, the guild's 3 or the title no row holds"
  assert support.owned_title_lists(frames: support.frames_of(effects:))
    |> list.map(fn(message) { message.entries })
    == [
      [
        OwnedTitleEntry(
          title_id: 1,
          revoked: 1,
          scheduled: 0,
          remaining_time: 0,
        ),
      ],
    ]
    as "the 0x18B list holds the saved titles only: an owed title is sent in 0x18A when it is saved"
  let #(rejoined, _, _) = support.rejoined(character: played, entered:)
  assert rejoined.titles_owed == [2, 9]
    as "a join from inside the world keeps what the character still owes"
  let drained = character.State(..played, titles_owed: [])
  let #(rejoined, _, _) = support.rejoined(character: drained, entered:)
  assert rejoined.titles_owed == []
    as "and does not owe what the play's end of an input has taken: a login owes it once"
  // Achievements part way, or none, owe nothing.
  let #(_, none, _) =
    play([
      achievement_support.ticked(id: titled.second, word_a: 1),
      achievement_support.met(id: titled.third),
    ])
  assert none.titles_owed == []
    as "an unfinished achievement and a guild's owe nothing"
}
