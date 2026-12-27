//// What the craft tests share of the real store: a character's satchel and tradeskill made
//// through the store's own requests, and the rows a craft test on the whole server seeds and
//// reads.

import genesis_prime/character/item/currency
import genesis_prime/character/vendor/vendor_purchase.{Asks}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store.{
  ForItems, ForTradeskills, HeldTradeskill, TradeskillsSaved,
}
import gleam/dynamic/decode
import gleam/list
import gleam/set
import platform/store/account_store_support.{type Stored}
import pog
import support/character_tables

/// Fills the stored character's satchel with `satchel`, by a drop that costs nothing and leaves
/// `currencies` as they are, and makes `tradeskill` active with no experience, both under the
/// login of `epoch`.
pub fn with_materials(
  stored stored: Stored,
  epoch epoch: store.SessionEpoch,
  currencies currencies: List(store.HeldCurrency),
  satchel satchel: List(store.MaterialChange),
  tradeskill tradeskill: Int,
) -> Nil {
  let tables = character_tables.shared()
  let assert Ok(Asks(purchase:, ..)) =
    vendor_purchase.looted(
      item2_id: Item2Id(1039),
      count: 1,
      materials: [],
      items: [],
      currencies: currency.from_held(held: currencies),
      tables:,
      now_unix_ms: 1_745_526_400_000,
      logged: set.new(),
    )
    as "the bags have room for the drop"
  let purchase =
    vendor_purchase.Purchase(
      ..vendor_purchase.rolled(purchase:, tables:, entropy: <<>>),
      satchel:,
      grow: [],
      make: [],
    )
  let assert ForItems(store.Bought(..)) =
    account_store_support.ask(
      store: stored.store,
      request: vendor_purchase.request(
        purchase:,
        account_id: stored.account,
        character_id: stored.character_id,
        session_epoch: epoch,
      ),
    )
    as "the satchel is filled"
  assert account_store_support.ask(
      store: stored.store,
      request: store.Tradeskills(
        store.SaveTradeskills(
          account_id: stored.account,
          character_id: stored.character_id,
          session_epoch: epoch,
          changes: [
            HeldTradeskill(
              tradeskill_id: tradeskill,
              experience: 0,
              active: True,
            ),
          ],
        ),
      ),
    )
    == ForTradeskills(TradeskillsSaved)
    as "the tradeskill is saved"
  Nil
}

/// Asks the stored character's store for a step of a grid or a circuit craft.
pub fn craft(
  stored stored: Stored,
  request request: store.GridCraftRequest,
) -> store.GridCraftAnswer {
  let assert store.ForGridCraft(answer) =
    account_store_support.ask(
      store: stored.store,
      request: store.GridCraft(request:),
    )
    as "a craft request is answered for the craft"
  answer
}

/// Runs a statement that seeds one row, its parameters integers.
pub fn seed(
  pool pool: pog.Connection,
  sql sql: String,
  params params: List(Int),
) -> Nil {
  let assert Ok(_) =
    list.fold(params, pog.query(sql), fn(query, param) {
      pog.parameter(query, pog.int(param))
    })
    |> pog.execute(pool)
    as "the seed row was stored"
  Nil
}

/// The rows of the character's bags: Item2 and count, by place.
pub fn bags(
  pool pool: pog.Connection,
  character character: Int,
) -> List(#(Int, Int)) {
  pairs(
    pool:,
    character:,
    sql: "select item2_id, stack_count from character_item where character_id = $1 and location = 1 order by bag_index",
  )
}

/// The counts of the character's satchel above 0, by material.
pub fn satchel(
  pool pool: pog.Connection,
  character character: Int,
) -> List(#(Int, Int)) {
  pairs(
    pool:,
    character:,
    sql: "select material_id, count from character_supply_satchel where character_id = $1 and count > 0 order by 1",
  )
}

/// The rows of two integers that `sql` gives for the character `$1`.
pub fn pairs(
  pool pool: pog.Connection,
  character character: Int,
  sql sql: String,
) -> List(#(Int, Int)) {
  let assert Ok(returned) =
    pog.query(sql)
    |> pog.parameter(pog.int(character))
    |> pog.returning({
      use first <- decode.field(0, decode.int)
      use second <- decode.field(1, decode.int)
      decode.success(#(first, second))
    })
    |> pog.execute(pool)
    as "the rows were read"
  returned.rows
}
