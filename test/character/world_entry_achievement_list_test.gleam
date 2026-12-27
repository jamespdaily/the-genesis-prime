//// The list of the character's achievement entries that a play sends the client (0x00AE,
//// `achievement_book.list`). Expected values come from these places.
//// - `opcode.0xae`, reader `0x14008c4d0`: the message holds a count and that many entries
////   (an Achievement id, two 32-bit words and a 64-bit completion time), and the client writes each
////   one. It reads the count whatever it is, so a character with no entry is sent a list of count 0.
//// - `0x140643f00`, which the 0xAE handler calls for each entry, makes an entry only when the
////   Achievement table has the id's row, so an entry of an id with no row is not worth sending.
//// - `opcode.0x25e`: the 0x25E seeds the client's empty entries, and 0xAE overwrites them (the fact's
////   gap: whether 0xAE goes before or after the seeding is not read). Marked choices of the
////   server: the list is sent right after the 0x25E, so the entries it overwrites exist; a play
////   only, as the 0x25E and the 0x856 are (a Holocrypt join in the same game object sends no
////   second copy); and in achievement id order, the order the store loads, which the client
////   does not need.
//// - The committed rows (`table_rows -- Achievement`): 342 is a counter (type 12, value 1), 1059 a
////   checklist (type 6) and 7203 the highest id (type 9). The table holds no row for the ids 1, 2,
////   3 and 7204.

import character/world_entry_support as support
import genesis_prime/character/achievement_earn
import genesis_prime/character/character
import genesis_prime/character/world_entry
import genesis_prime/data/message/achievement_entry.{AchievementEntry}
import genesis_prime/data/message/achievement_list.{AchievementList}
import genesis_prime/data/table/achievement
import genesis_prime/data/table/id.{AchievementId}
import genesis_prime/platform/store/store.{HeldAchievement}
import genesis_prime/shared/player/achievement_book
import genesis_prime/unit/state as unit_state
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import support/character_tables
import support/fixture_tables
import support/planted_table.{Integer}
import tools/coverage/gaps
import tools/owned_test
import unitest

const message_0x00ae = 0x00AE

const message_0x025e = 0x025E

/// A filetime of late 2026, past 2^32.
const completed_at = 134_410_736_000_000_000

/// The effects of a play of a level 3 Medic whom the store holds these entries for, in order, and
/// the player and unit the play builds.
fn play(
  held held: List(store.HeldAchievement),
) -> #(List(world_entry.Effect), character.State, unit_state.State) {
  support.entry_with_achievements(
    tables: character_tables.shared(),
    character: support.character(class: 4, faction: 166, level: 3),
    achievements: held,
  )
}

pub fn the_achievements_list_follows_the_player_stats_frame_in_a_play_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(effects, _, _) = play(held: [HeldAchievement(342, 3, 0, 0)])
  let frames = support.frames_of(effects:)
  assert list.length(support.achievement_lists(frames:)) == 1
    as "a play sends one 0xAE"
  let ids = list.map(frames, fn(frame) { frame.message_id })
  assert list.drop_while(ids, fn(id) { id != message_0x025e }) |> list.take(2)
    == [message_0x025e, message_0x00ae]
    as "the list is the frame right after the 0x25E, which seeds the entries the list overwrites"
}

pub fn a_rejoin_sends_no_achievements_list_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(effects, played, entered) = play(held: [HeldAchievement(342, 3, 0, 0)])
  assert list.length(
      support.achievement_lists(frames: support.frames_of(effects:)),
    )
    == 1
    as "the play of the same character sends its list, so the rejoin's none is the rule's"
  let rejoin = support.rejoining_from(character: played, entered:)
  assert support.achievement_lists(frames: rejoin) == []
    as "a join from inside the world, on the same game object, keeps the entries the client holds"
}

pub fn a_character_with_no_rows_gets_a_list_with_count_zero_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(effects, _, _) = play(held: [])
  let frames = support.frames_of(effects:)
  assert support.only_frame(frames:, message_id: message_0x00ae).body
    == <<0:size(32)>>
    as "the body is the 32-bit count 0 and no entry"
  assert support.achievement_lists(frames:) == [AchievementList(entries: [])]
    as "the codec reads it as an empty list"
}

pub fn saved_rows_with_an_id_not_in_the_table_are_left_out_of_the_list_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let absent = [1, 2, 3, 7204]
  list.each(absent, fn(absent_id) {
    assert achievement.get(tables:, id: AchievementId(absent_id)) == Error(Nil)
      as "the table names no row for the ids the test saves beside the real ones"
  })
  let held = [
    HeldAchievement(1, 1, 0, 0),
    HeldAchievement(342, 3, 0, 0),
    HeldAchievement(2, 0, 0, completed_at),
    HeldAchievement(7204, 9, 9, 0),
    HeldAchievement(1059, 5, 0, 0),
    HeldAchievement(3, 0, 1, 0),
  ]
  let #(effects, _, _) = play(held:)
  let assert [listing] =
    support.achievement_lists(frames: support.frames_of(effects:))
    as "the play sends one 0xAE"
  assert list.map(listing.entries, fn(entry) { entry.achievement_id })
    == [342, 1059]
    as "only the two ids with a row in the Achievement table are listed"
}

pub fn achievement_book_list_leaves_out_guild_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  // Achievement row 1059 is the checklist of the committed rows; flags 4 makes it a guild row, the
  // bit the client reads to add its points to the guild's (`opcode.0xae`).
  use tables <- fixture_tables.changed(table: "Achievement", id: 1059, with: [
    #("flags", Integer(4)),
  ])
  let assert Ok(guild_row) = achievement.get(tables:, id: AchievementId(1059))
    as "the changed tables hold row 1059"
  assert guild_row.flags == 4 as "row 1059 is a guild row in these tables"
  let held = [HeldAchievement(342, 3, 0, 0), HeldAchievement(1059, 5, 0, 0)]
  let #(effects, _, _) =
    support.entry_with_achievements(
      tables:,
      character: support.character(class: 4, faction: 166, level: 3),
      achievements: held,
    )
  let assert [listing] =
    support.achievement_lists(frames: support.frames_of(effects:))
    as "the play sends one 0xAE"
  assert list.map(listing.entries, fn(entry) { entry.achievement_id }) == [342]
    as "the saved guild row is not in the list, the other row is"
  assert list.map(achievement_book.list(tables:, held:).entries, fn(entry) {
      entry.achievement_id
    })
    == [342]
    as "the list the rule builds leaves it out as well"
}

pub fn entries_are_sent_in_achievement_id_order_test() -> Nil {
  use <- owned_test.run(60_000)
  let held = [
    HeldAchievement(7203, 1, 0, completed_at),
    HeldAchievement(1059, 0xFFFFFFFF, 0x80000000, 0),
    HeldAchievement(342, 3, 0, 0),
  ]
  let #(effects, _, _) = play(held:)
  let assert [listing] =
    support.achievement_lists(frames: support.frames_of(effects:))
    as "the play sends one 0xAE"
  assert listing.entries
    == [
      AchievementEntry(
        achievement_id: 342,
        word_a: 3,
        word_b: 0,
        completed_filetime: 0,
      ),
      AchievementEntry(
        achievement_id: 1059,
        word_a: 0xFFFFFFFF,
        word_b: 0x80000000,
        completed_filetime: 0,
      ),
      AchievementEntry(
        achievement_id: 7203,
        word_a: 1,
        word_b: 0,
        completed_filetime: completed_at,
      ),
    ]
    as "the entries are in id order, each with its words and time as saved"
}

pub fn the_achievement_gap_lines_name_the_types_the_rule_table_lacks_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let entered = achievement_book.gaps()
  let printed = list.map(gaps.registry(), fn(entry) { entry.missing })
  // The first line names exactly the types the rule table counts.
  let assert Ok(types_line) =
    list.find(entered, fn(entry) {
      string.starts_with(
        entry.missing,
        "achievement progress of every type but",
      )
    })
    as "a line says which types are earned"
  let assert [named, ..] = string.split(types_line.missing, ": no rule earns")
    as "the line names the types before it says what is missing"
  assert list.filter_map(string.split(named, " ("), fn(piece) {
      string.split(piece, " ") |> list.last |> result.try(int.parse)
    })
    == achievement_earn.counted_types()
    as "the line names every type the rule table counts, and no other"
  let rows = [
    #("achievement progress of every type but", "3 (a counter of the quests"),
    #("achievement progress of every type but", "15 (a counter of the uses"),
    #("achievement progress of every type but", "35 (a counter of crafts"),
    #("achievement progress of every type but", "37 (a tradeskill tier"),
    #("achievement progress of every type but", "40 (a checklist of items"),
    #("achievement progress of every type but", "45 (a counter of the quests"),
    #("achievement progress of every type but", "76 (a counter of crafts"),
    #("achievement progress of every type but", "82 (a counter of the uses"),
    #("type 37 progress of an inactive tradeskill", "is not judged"),
    #("type 35 progress of the 25 rows", "name no item"),
    #(
      "achievement progress of every type but",
      "44 (a checklist of recipes, ticked by the character learning one)",
    ),
    #(
      "achievement progress of every type but",
      "1 (a counter of kills, completed by the one kill of a creature)",
    ),
    #(
      "achievement progress of every type but",
      "7 (a checklist of achievements, ticked by one of them completing in the same batch)",
    ),
    #(
      "achievement progress of every type but",
      "9 (a checklist of items, ticked by the character gaining one)",
    ),
    #(
      "achievement progress of every type but",
      "80 (a checklist of items, ticked by the character consuming one)",
    ),
    #(
      "type 1, type 2 and type 5 progress of a kill owed for quests only",
      "gets nothing",
    ),
    #("type 8 and type 16 progress of a group", "gets nothing"),
    #(
      "progress of types 1, 2, 5, 7, 8, 9, 15, 16, 35, 37, 40, 42, 44, 54, 72, 76, 80, 82, 104 and 113 that a crash",
      "repeats nothing",
    ),
    #("achievement progress of every type but", "57 (a public event won"),
    #(
      "achievement progress of every type but",
      "62 (a counter of the completed path missions of the character's path)",
    ),
    #(
      "achievement progress of every type but",
      "63 (a counter of the completed path missions of one mission type)",
    ),
    #(
      "achievement progress of every type but",
      "72 (a counter of challenges completed)",
    ),
    #(
      "achievement progress of every type but",
      "101 (a checklist of taxi nodes",
    ),
    #(
      "achievement progress of every type but",
      "104 (a checklist of emotes used at creatures)",
    ),
    #("achievement progress of every type but", "106 (a guild joined)"),
    #("achievement progress of every type but", "107 (a group joined)"),
    #("achievement progress of every type but", "108 (a friend added)"),
    #("achievement progress of every type but", "109 (a neighbour gained)"),
    #(
      "achievement progress of every type but",
      "113 (a counter of decor bought)",
    ),
    #(
      "achievement progress of every type but",
      "130 (a counter of contracts of one level)",
    ),
    #(
      "achievement progress of every type but",
      "131 (a counter of PvE or PvP contracts)",
    ),
    #("achievement progress of every type but", "133 (a counter of contracts)"),
    #("type 57 progress of a medal", "objectIdAlt 2 or 3"),
    #("type 57 progress of a dungeon", "nothing tells the character"),
    #("type 57 progress in play", "starts no such event"),
    #("type 57 progress of the 13 rows", "Prerequisite 39296"),
    #("type 62 and type 63 progress in play", "a Settler or a Scientist"),
    #("type 63 progress of Achievements 2904 and 2905", "condition type 67"),
    #(
      "type 104 progress in play",
      "5384, 5385, 5386, 6094, 6229, 6230 and 6231",
    ),
    #("type 106 progress of a circle", "Achievement 4884"),
    #("types 130, 131 and 133 count a contract", "a stand-in"),
    #("types 130, 131 and 133 count a contract", "6072 and 6075"),
    #("type 1 progress of Achievement 2606", "no kill of its creature ticks it"),
    #("type 2 progress of the 2 rows", "Achievements 1457 and 2676"),
    #("type 2 progress of the 2 rows", "name no TargetGroup"),
    #("type 2 progress of a zone entered", "no TargetGroup holds a zone"),
    #(
      "type 2 progress in play",
      "76 of the 292 type 2 rows that name a TargetGroup",
    ),
    #(
      "type 2 progress of a creature used",
      "counts no type 2 row (a marked guess: all 90 retail texts",
    ),
    #(
      "type 42 progress of a standing that fell below the row's level",
      "is not made up",
    ),
    #("type 75 progress of the 3 rows", "no single event of credits earned"),
    #(
      "type 1 progress in play",
      "86 of the 95 creatures the type 1 rows name have no spawn row",
    ),
    #(
      "type 5 progress of the 5 rows behind the world prime level",
      "Achievements 7181, 7182, 7183, 7184 and 7186",
    ),
    #(
      "type 5 progress of the 5 rows behind the world prime level",
      "the 32 rows behind an or of type 193 and another condition",
    ),
    #(
      "type 7 progress of the 41 checklist rows of 5 achievements that list a guild achievement",
      "4 of the 5 are guild rows themselves",
    ),
    #(
      "type 7 progress of the 41 checklist rows of 5 achievements that list a guild achievement",
      "Achievement 7194, is a listed meta that lists 6 guild achievements, so it can never complete",
    ),
    #(
      "type 9 and type 80 slots that the client's item cache leaves out",
      "which Item2 rows the loader refuses is not read",
    ),
    #(
      "type 7 progress of the 2 checklist rows of objectId 0",
      "Achievements 1813 and 1814",
    ),
    #(
      "type 9 progress of the 1 row that names no Item2 row",
      "Achievement 3375",
    ),
    #(
      "type 80 progress of the 4 rows of objectId 0",
      "Achievements 2619 and 6958",
    ),
    #(
      "type 80 progress of an item given away, sold or deleted",
      "the pairing of a use with consuming is a marked guess",
    ),
    #(
      "type 9 progress of an item gained and gone",
      "a play judges only the items the character then holds",
    ),
    #("effect 92", "no cast plays it"),
    #("type 5 progress in play", "so a kill of them cannot happen in play"),
    #("type 16 progress in play", "offers no spell click"),
    #(
      "type 16 progress of Achievement 2618",
      "no use of its creatures ticks it",
    ),
    #("type 8 progress of zones 1301 and 1327", "no WorldLocation2 row"),
    #("296 guild achievements", "the guild's and not the player's"),
  ]
  assert !list.any(entered, fn(entry) {
    string.contains(entry.missing, "not backfilled")
  })
    as "no line says that what a character did earlier is never counted"
  assert !list.any(entered, fn(entry) {
    string.contains(entry.missing, "has no crafting")
  })
    as "no line says that the server lacks crafting"
  list.each(rows, fn(row) {
    let #(subject, reason) = row
    let assert Ok(entry) =
      list.find(entered, fn(entry) {
        string.contains(entry.missing, subject)
        && string.contains(entry.missing, reason)
      })
      as {
        "achievement_book.gaps() names "
        <> subject
        <> " with its reason: "
        <> reason
      }
    assert entry.area == "Achievements"
      as "the entry is under the achievements' area"
    assert list.contains(printed, entry.missing)
      as { subject <> ": the coverage measure prints it" }
  })
}

pub fn the_gap_lines_say_type_44_is_earned_and_state_what_it_leaves_out_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let entered = achievement_book.gaps()
  let printed = list.map(gaps.registry(), fn(entry) { entry.missing })
  let assert Ok(first) =
    list.find(entered, fn(entry) {
      string.starts_with(
        entry.missing,
        "achievement progress of every type but",
      )
    })
    as "the first line names the types that are earned"
  assert string.contains(
    first.missing,
    "75 (credits earned) is not earned, as no single event counts it",
  )
    as "type 75 is named as not earned"
  assert !string.contains(first.missing, "type 44 is not earned")
    as "type 44 is earned, so the first line does not say it is not"
  list.each(
    [
      "1 (a counter of kills, completed by the one kill of a creature)",
      "5 (a checklist of creatures, ticked by a kill)",
      "6 (a checklist of quests)",
      "8 (a checklist of zones, ticked by a report of the zone or of a zone inside it)",
      "16 (a checklist of creatures, ticked by the player's own use of one, a click)",
      "44 (a checklist of recipes, ticked by the character learning one)",
      "7 (a checklist of achievements, ticked by one of them completing in the same batch)",
      "9 (a checklist of items, ticked by the character gaining one)",
      "80 (a checklist of items, ticked by the character consuming one)",
      "2 (a counter of creatures a TargetGroup holds, killed)",
      "54 (the character's level)",
      "42 (the character's reputation level with a faction)",
    ],
    fn(earned) {
      assert string.contains(first.missing, earned)
        as { "the first line names the earned type " <> earned }
    },
  )
  list.each(
    [
      #(
        "progress of types 1, 2, 5, 7, 8, 9, 15, 16, 35, 37, 40, 42, 44, 54, 72, 76, 80, 82, 104 and 113 that a crash",
        "a save the store refuses is not tried again",
      ),
      #(
        "progress of types 1, 2, 5, 7, 8, 9, 15, 16, 35, 37, 40, 42, 44, 54, 72, 76, 80, 82, 104 and 113 that a crash",
        "the next play judges again what the saved state still proves",
      ),
      #("type 44 progress of the 24 rows", "exactly 1"),
      #("type 44 progress of a recipe", "no item teaches"),
    ],
    fn(row) {
      let #(subject, reason) = row
      let assert Ok(entry) =
        list.find(entered, fn(entry) {
          string.contains(entry.missing, subject)
          && string.contains(entry.missing, reason)
        })
        as {
          "achievement_book.gaps() names "
          <> subject
          <> " with its reason: "
          <> reason
        }
      assert entry.area == "Achievements"
        as "the entry is under the achievements' area"
      assert list.contains(printed, entry.missing)
        as { subject <> ": the coverage measure prints it" }
    },
  )
  assert gaps.breaches(entries: entered) == []
    as "a gap line says what is missing, not when it changed, and no entry is blank or listed twice"
}
