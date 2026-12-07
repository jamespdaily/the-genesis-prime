//// What a tradeskill trainer's window lists (`tradeskill_trainer.listed`), for the value of its
//// Creature2 row's `tradeSkillIdTrainer`. Expected values come from these places.
//// - `0x14065efc0` (the client's list of a trainer's tradeskills): a value of -1 walks the
////   Tradeskill table by row index and keeps the rows whose flags have neither the value 1
////   (hobby) nor 16 (learned at once), so the window lists them in the table's row order
////   (`0x14065efc0.order`); a positive value lists that one id.
//// - The Tradeskill rows (`table_rows -- Tradeskill`): 1, 12 to 18 and 21 have flags with
////   neither bit; 2 has 9, 19 has 3, 20 has 19 and 22 has 16.
//// - The client reads no value below -1 (no row of the tables holds one), so the server lists
////   nothing for one (marked guess).

import genesis_prime/character/tradeskill/tradeskill_trainer
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{TradeskillId}
import genesis_prime/data/table/tradeskill
import gleam/int
import gleam/list
import support/character_tables
import support/client_tables
import tools/owned_test
import unitest

fn ids(ids ids: List(Int)) -> List(id.TradeskillId) {
  list.map(ids, TradeskillId)
}

pub fn a_tradeskill_trainer_lists_what_the_clients_function_lists_in_the_tables_row_order_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  list.each(
    [
      #(
        -1,
        [1, 12, 13, 14, 15, 16, 17, 18, 21],
        "-1 lists the rows with neither flag, in the table's row order",
      ),
      #(17, [17], "a positive value lists that one tradeskill"),
      #(
        2,
        [2],
        "a positive value lists that tradeskill whatever its flags (2 has flags 9)",
      ),
      #(0, [], "0 is no trainer: it lists nothing"),
      #(-2, [], "a value below -1 lists nothing (marked guess)"),
      #(99, [], "a value with no Tradeskill row lists nothing"),
    ],
    fn(row) {
      let #(column, expected, why) = row
      assert tradeskill_trainer.listed(tables:, trainer_column: column)
        == ids(ids: expected)
        as why
    },
  )
  let all = tradeskill_trainer.listed(tables:, trainer_column: -1)
  list.each([2, 19, 20, 22], fn(unlisted) {
    assert !list.contains(all, TradeskillId(unlisted))
      as {
        "the tradeskill "
        <> int.to_string(unlisted)
        <> " has a flag of a hobby or of a learned-at-once tradeskill, so -1 does not list it"
      }
  })
}

pub fn every_tradeskill_trainer_row_lists_tradeskills_that_have_rows_and_every_unlisted_row_names_a_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let trainers =
    list.filter(creature2.all(tables), fn(row) {
      row.trade_skill_id_trainer != 0
    })
  assert trainers != []
    as "the tables hold creatures that are tradeskill trainers"
  list.each(trainers, fn(row) {
    let column = row.trade_skill_id_trainer
    let named = "Creature2 " <> int.to_string(row.id) <> ": "
    assert column >= -1
      as {
        named
        <> "no row's column is below -1, which the server lists nothing for"
      }
    let listed = tradeskill_trainer.listed(tables:, trainer_column: column)
    assert listed != []
      as { named <> "a trainer lists at least one tradeskill" }
    list.each(listed, fn(id) {
      assert tradeskill.get(tables:, id:) != Error(Nil)
        as { named <> "each tradeskill it lists has a Tradeskill row" }
    })
  })
  let all = tradeskill_trainer.listed(tables:, trainer_column: -1)
  list.each(tradeskill.all(tables), fn(row) {
    let taught =
      int.bitwise_and(row.flags, 1) == 0 && int.bitwise_and(row.flags, 16) == 0
    assert list.contains(all, TradeskillId(row.id)) == taught
      as {
        "the tradeskill "
        <> int.to_string(row.id)
        <> " (flags "
        <> int.to_string(row.flags)
        <> ") is listed by -1 exactly when it has neither the hobby flag nor the learned-at-once flag"
      }
  })
  let order = list.map(all, fn(listed) { listed.value })
  assert order == list.sort(order, int.compare)
    as "the list is in the table's row order, which is the id order"
}
