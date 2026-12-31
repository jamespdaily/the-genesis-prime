//// The creature_set table's load (`genesis_prime/root/content/creature_set`,
//// `genesis_prime/shared/creature/creature_set`), on the client's committed rows and a
//// migrated database. Expected values come from these places.
//// - QuestObjective 7898 (quest 5347) counts the units of TargetGroup 2351, a type 9 group
////   that holds the set 22680, and QuestObjective 17983 (quest 9426) those of TargetGroup
////   9166, a type 11 group over 9165, a type 9 group that holds 60157 (`TargetGroup.type.9`).
////   QuestObjectives 14171 and 14538 (quests 7896 and 8040, type 32) have the reward pane
////   7090, a type 9 group whose first word is 50243.
////   The fixture holds both groups and every seeded creature, so the load's own check runs
////   here as it runs at the server's start.
//// - A content table keeps its `source` and no text that says why (migration 0053). The set
////   of every row is the server's own pick, since the client holds none, so a row's source
////   marks where its creature came from: a retail record of the objective's creature or the
////   server's choice.

import genesis_prime/root/content/creature_set as content_creature_set
import genesis_prime/shared/creature/creature_set
import gleam/dict
import gleam/list
import support/content_support
import support/database_support
import support/fixture_tables
import tools/owned_test

pub fn the_set_rows_load_into_their_term_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let assert Ok(rows) =
    content_creature_set.rows(db: content_support.connect(database:))
    as "the query ran"
  assert rows != [] as "the migration seeds rows"
  let assert Ok(sets) =
    creature_set.select(rows:, tables: fixture_tables.shared())
    as "the migrated rows are rows of the client's Creature2 table with sets a type 9 word holds"
  assert dict.size(sets.by_creature) == list.length(rows)
    as "every row is taken, each creature once"
  assert creature_set.value_of(sets:, creature2_id: 23_302) == 22_680
    as "a creature of QuestObjective 7898 reads back with the set TargetGroup 2351 holds"
  assert creature_set.value_of(sets:, creature2_id: 23_589) == 60_157
    as "a creature of QuestObjective 17983 reads back with the set TargetGroup 9165 holds"
  assert list.map([34_846, 31_523, 31_524, 31_525, 31_526], fn(creature) {
      creature_set.value_of(sets:, creature2_id: creature)
    })
    == [25_575, 30_923, 30_923, 30_924, 30_924]
    as "the creatures of the talk goals 8895, 11515 and 11516 read back with the sets TargetGroups 2787, 3665 and 3666 hold"
  list.each([56_489, 56_490, 38_079, 38_082, 38_083], fn(creature) {
    assert creature_set.value_of(sets:, creature2_id: creature) == 50_243
      as "a creature of QuestObjectives 14171 and 14538 reads back with the first set TargetGroup 7090 holds"
  })
  assert content_support.count(
      database:,
      sql: "select count(*) from creature_set where source not in ('retail_record', 'client', 'server_choice')",
    )
    == 0
    as "each row's source is a retail record, the client's text or the server's choice"
  assert content_support.psql(
      database:,
      sql: "select source || ' ' || count(*) from creature_set group by source order by source",
    )
    == "client 3\nretail_record 21\nserver_choice 8"
    as "the two creatures of QuestObjective 7898 and the chanter of 8895 are the client's text, the eight of 17983 the server's choice, and the other twenty-one Jabbithole's names"
  assert content_support.psql(
      database:,
      sql: "select column_name from information_schema.columns where table_schema = 'content' and table_name = 'creature_set' order by ordinal_position",
    )
    == "creature_id\nset_id\nsource"
    as "a row holds its creature, its set and its source and no other text"
}
