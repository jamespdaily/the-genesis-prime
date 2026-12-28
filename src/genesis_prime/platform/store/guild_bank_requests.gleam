//// The items of a guild's bank in the store: a tab's content, and the one transaction of an
//// item move. Every write to a guild's items runs under that guild's row lock, so the items
//// need no lock of their own (`guild_requests` takes it, after the writer's row and the
//// asker's character row, and reads the facts `guild_change.decide` judges).
////
//// A move is written by more than one statement, and each names the row it changes as it was
//// read: one that changes nothing rolls all of them back. The bank's rows are written before
//// the bag's.

import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/guilds/guild_bank_change.{
  type Write, Free, Joins, PutIn, Swaps, TakeOut, Within,
}
import genesis_prime/platform/store/item_rows
import genesis_prime/platform/store/service_writer
import genesis_prime/platform/store/sql
import genesis_prime/platform/store/store.{type HeldItem, HeldItem, ItemWords}
import genesis_prime/platform/store/unit_of_work.{
  type Pool, type RolledBack, Failed, Refused, Unexpected, Unreachable,
}
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import pog

/// The keys that let one slot hold one item (migrations 0019 and 0157): a move that meets one
/// found its slot taken.
const one_in_a_bag_slot = "character_item_one_per_slot"

const one_in_a_bank_slot = "guild_bank_item_one_in_a_slot"

/// What the tabs `tabs` of the guild's bank hold, by tab and slot.
pub fn load_items(
  connection: pog.Connection,
  guild_id: Int,
  tabs: List(Int),
) -> Result(List(HeldItem), pog.QueryError) {
  use found <- result.map(sql.load_guild_bank_items(connection, guild_id, tabs))
  list.map(found.rows, item_of)
}

fn item_of(row: sql.LoadGuildBankItemsRow) -> HeldItem {
  HeldItem(
    item_guid: row.item_guid,
    item2_id: Item2Id(row.item2_id),
    location: store.bank_location(row.tab),
    bag_index: row.slot,
    stack_count: row.stack_count,
    words: ItemWords(
      random_stats: row.random_stats,
      charges: row.charges,
      item_flags: row.item_flags,
      expires_at_unix_ms: None,
      refund: None,
      durability_lost: row.durability_lost,
      crafted: item_rows.crafted(
        core_item2_id: row.core_item2_id,
        property_ids: row.property_ids,
        charges: row.socket_charges,
        charge_step: row.charge_step,
        split: row.split,
        crafter_character_id: row.crafter_character_id,
      ),
      runes: item_rows.runes(
        slot_word: row.rune_slot_word,
        rune_item_ids: row.rune_item_ids,
      ),
    ),
  )
}

/// One item move, fenced by the writer's `epoch` of the service `service`, in one transaction
/// that rolls back when a row it changes is not as it was read: `GuildStackNotHeld`. `lock`
/// takes the character's row and then reads and judges: `Error` of the result it gives is the
/// refusal. A slot found taken by another writer is refused too.
pub fn move(
  pool pool: Pool,
  service service: String,
  epoch epoch: Int,
  actor actor: Int,
  guild_id guild_id: Int,
  judged judged: fn(pog.Connection) ->
    Result(Result(Write, GuildResult), pog.QueryError),
) -> Result(store.GuildsAnswer, Nil) {
  let work = fn(connection) {
    use judgement <- result.try(judged(connection) |> result.map_error(Failed))
    case judgement {
      Error(refusal) -> Ok(store.GuildChangeRefused(refusal))
      Ok(write) ->
        written(connection, actor, guild_id, write)
        |> result.map(store.GuildChanged)
    }
  }
  let attempted =
    unit_of_work.attempt_transaction(fn() {
      service_writer.fenced_transaction(pool:, service:, epoch:, work:)
    })
  case attempted {
    Ok([service_writer.Stale]) -> Ok(store.StaleWriter)
    Ok([service_writer.Ran(answer)]) -> Ok(answer)
    Ok([]) -> Ok(store.GuildStackNotHeld)
    Ok(_) -> panic as "a fenced write gives one answer"
    Error(Unreachable) -> Error(Nil)
    Error(Refused(constraint:, ..)) if constraint == one_in_a_bag_slot ->
      Ok(store.GuildChangeRefused(guild_result.CannotWithdrawBankItem))
    Error(Refused(constraint:, ..)) if constraint == one_in_a_bank_slot ->
      Ok(store.GuildChangeRefused(guild_result.CannotDepositBankItem))
    Error(Refused(error:, ..)) | Error(Unexpected(error:)) ->
      unit_of_work.exit_with(error)
  }
}

/// Writes the move: the items, then the day's count of a withdrawal and the line of the tab's
/// log for an item that went in or out.
fn written(
  connection: pog.Connection,
  actor: Int,
  guild_id: Int,
  write: Write,
) -> Result(store.GuildChangeDone, RolledBack) {
  use new_guid <- result.try(items(connection, actor, guild_id, write))
  use own_use <- result.try(case write {
    TakeOut(bank:, ..) ->
      sql.add_guild_bank_items_taken(
        connection,
        guild_id,
        actor,
        guild_bank_change.tab_of(bank),
      )
      |> unit_of_work.changed
      |> result.map(fn(row) {
        Some(store.BankUse(
          money_taken: row.money_taken,
          repair_spent: row.repair_spent,
          items_taken: row.items_taken,
        ))
      })
    PutIn(..) | Within(..) -> Ok(None)
  })
  use _ <- result.map(case guild_bank_change.logged(write) {
    Error(Nil) -> Ok(Nil)
    Ok(line) ->
      sql.add_guild_bank_log(
        connection,
        guild_id,
        line.tab,
        store.bank_move_number(line.kind),
        actor,
        line.count,
        line.item2_id.value,
      )
      |> result.replace(Nil)
      |> result.map_error(Failed)
  })
  let effects = guild_bank_change.effects(write:, new_guid:)
  store.ItemsMoved(bag: effects.bag, bank: effects.bank, own_use:)
}

/// Moves the rows of the write, and gives the guid of the part of a stack it made, or 0.
fn items(
  connection: pog.Connection,
  actor: Int,
  guild_id: Int,
  write: Write,
) -> Result(Int, RolledBack) {
  let part = guild_bank_change.makes_part(write)
  case write {
    PutIn(bag:, count:, into: Free(place)) if part -> {
      use made <- result.try(add_to_bank(
        connection,
        guild_id,
        place,
        bag,
        count,
        // Bit 3 of the flags: no refund is kept in a bank (`guild_bank_change`).
        deposited: True,
      ))
      use _ <- result.map(take_from_bag(connection, actor, bag, count))
      made
    }
    PutIn(bag:, count: _, into: Free(place)) -> {
      use _ <- result.map(
        sql.deposit_guild_bank_stack(
          connection,
          actor,
          bag.item_guid,
          bag.bag_index,
          bag.item2_id.value,
          bag.stack_count,
          bag.words.random_stats,
          bag.words.item_flags,
          guild_id,
          place.tab,
          place.slot,
        )
        |> unit_of_work.changed,
      )
      0
    }
    PutIn(bag:, count:, into: Joins(stack)) -> {
      use _ <- result.try(grow_in_bank(connection, guild_id, stack, count))
      use _ <- result.map(take_from_bag(connection, actor, bag, count))
      0
    }
    PutIn(into: Swaps(_), ..) -> panic as "a swap is of two stacks of the bank"
    TakeOut(bank:, count:, bag_index:, onto: None) if part -> {
      use _ <- result.try(take_from_bank(connection, guild_id, bank, count))
      sql.add_bag_item(
        connection,
        actor,
        bag_index,
        bank.item2_id.value,
        count,
        bank.words.random_stats,
        bank.words.charges,
        bank.words.item_flags,
        bank.words.durability_lost,
      )
      |> unit_of_work.changed
      |> result.map(fn(row) { row.item_guid })
    }
    TakeOut(bank:, bag_index:, onto: None, ..) -> {
      use _ <- result.map(
        sql.withdraw_guild_bank_stack(
          connection,
          actor,
          guild_id,
          bank.item_guid,
          bag_index,
        )
        |> unit_of_work.changed,
      )
      0
    }
    TakeOut(bank:, count:, onto: Some(stack), ..) -> {
      use _ <- result.try(take_from_bank(connection, guild_id, bank, count))
      use _ <- result.map(
        sql.grow_bag_stack(
          connection,
          actor,
          stack.item_guid,
          stack.bag_index,
          stack.item2_id.value,
          stack.stack_count,
          stack.words.random_stats,
          stack.words.item_flags,
          count,
        )
        |> unit_of_work.changed,
      )
      0
    }
    Within(bank:, count:, into: Free(place)) if part -> {
      use _ <- result.try(take_from_bank(connection, guild_id, bank, count))
      add_to_bank(connection, guild_id, place, bank, count, deposited: False)
    }
    Within(bank:, into: Free(place), ..) -> {
      use _ <- result.map(placed(connection, guild_id, [#(bank, place)]))
      0
    }
    Within(bank:, count:, into: Joins(stack)) -> {
      use _ <- result.try(take_from_bank(connection, guild_id, bank, count))
      use _ <- result.map(grow_in_bank(connection, guild_id, stack, count))
      0
    }
    Within(bank:, into: Swaps(other), ..) -> {
      use _ <- result.map(
        placed(connection, guild_id, [
          #(bank, guild_bank_change.place_of(other)),
          #(other, guild_bank_change.place_of(bank)),
        ]),
      )
      0
    }
  }
}

/// A new row of the bank for `count` of the stack `item`, and its guid.
fn add_to_bank(
  connection: pog.Connection,
  guild_id: Int,
  place: store.BankPlace,
  item: HeldItem,
  count: Int,
  deposited deposited: Bool,
) -> Result(Int, RolledBack) {
  let flags = case deposited {
    True -> guild_bank_change.deposited_flags(item.words.item_flags)
    False -> item.words.item_flags
  }
  sql.add_guild_bank_item(
    connection,
    guild_id,
    place.tab,
    place.slot,
    item.item2_id.value,
    count,
    item.words.random_stats,
    item.words.charges,
    flags,
    item.words.durability_lost,
  )
  |> unit_of_work.changed
  |> result.map(fn(row) { row.item_guid })
}

fn take_from_bag(
  connection: pog.Connection,
  actor: Int,
  bag: HeldItem,
  count: Int,
) {
  sql.take_bag_stack(
    connection,
    actor,
    bag.item_guid,
    bag.bag_index,
    bag.item2_id.value,
    bag.stack_count,
    bag.words.random_stats,
    bag.words.item_flags,
    count,
  )
  |> unit_of_work.changed
}

fn take_from_bank(
  connection: pog.Connection,
  guild_id: Int,
  item: HeldItem,
  count: Int,
) {
  sql.take_guild_bank_stack(connection, guild_id, item.item_guid, count)
  |> unit_of_work.changed
}

fn grow_in_bank(
  connection: pog.Connection,
  guild_id: Int,
  item: HeldItem,
  count: Int,
) {
  sql.grow_guild_bank_stack(connection, guild_id, item.item_guid, count)
  |> unit_of_work.changed
}

/// Puts each stack in its new place, in one statement.
fn placed(
  connection: pog.Connection,
  guild_id: Int,
  moves: List(#(HeldItem, store.BankPlace)),
) -> Result(Nil, RolledBack) {
  let moved =
    sql.place_guild_bank_items(
      connection,
      guild_id,
      list.map(moves, fn(move) { { move.0 }.item_guid }),
      list.map(moves, fn(move) { { move.1 }.tab }),
      list.map(moves, fn(move) { { move.1 }.slot }),
    )
  case moved {
    Ok(pog.Returned(rows:, ..)) ->
      case list.length(rows) == list.length(moves) {
        True -> Ok(Nil)
        False -> Error(unit_of_work.Unchanged)
      }
    Error(error) -> Error(Failed(error))
  }
}

/// Writes the disband's mail: a letter for every ten stacks, the money with the first, to the
/// character `leader`, each with the body `body`.
pub fn mail_the_bank(
  connection: pog.Connection,
  guild_id: Int,
  leader: Int,
  body: String,
  money: Int,
  items: List(HeldItem),
) -> Result(Nil, pog.QueryError) {
  guild_bank_change.letters(items:, money:)
  |> list.try_each(fn(letter) {
    let #(credits, stacks) = letter
    use sent <- result.try(sql.send_exchange_letter(
      connection,
      leader,
      body,
      credits,
      store.guild_bank_letter_kind,
    ))
    case sent.rows, stacks {
      _, [] -> Ok(Nil)
      [row], _ ->
        sql.move_guild_bank_items_to_mail(
          connection,
          guild_id,
          list.map(stacks, fn(item) { item.item_guid }),
          row.mail_id,
        )
        |> result.replace(Nil)
      _, _ -> panic as "a letter has its mail id"
    }
  })
}
