//// Crafting talents on the whole server: a pick (0x084E) and a reset (0x0858) over a real
//// socket and a real database. Expected values come from these places.
//// - `opcode.0x84e` and `opcode.0x858`: three 32-bit words for a pick (tradeskill, tier index,
////   bonus) and one for a reset.
//// - `opcode.0x860`: the profession record the login list 0x0856 and the 0x0860 carry holds the
////   talent points and ten picked bonus ids by tier index.
//// - Achievements 6675 and 6676 give Weaponsmith (1) 1 and 2 points; its first tier unlocks at 3
////   points, holds the bonus 359 and costs 100 Crafting Vouchers (currency 4, 0x0919 kind 3).
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client
import genesis_prime/data/message/currency_changed
import genesis_prime/data/message/profession_entry.{type ProfessionEntry}
import genesis_prime/data/message/professions_list
import genesis_prime/data/message/tradeskill_talent_pick.{TradeskillTalentPick}
import genesis_prime/data/message/tradeskill_talent_reset.{TradeskillTalentReset}
import genesis_prime/data/message/tradeskill_update
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/dynamic/decode
import gleam/list
import pog
import support/driven_time
import support/game_wire_support.{await_settled, read_settled, send_play}
import support/login_support
import tools/owned_test

fn run(pool pool: pog.Connection, sql sql: String, values values: List(Int)) {
  let assert Ok(_) =
    list.fold(values, pog.query(sql), fn(query, value) {
      pog.parameter(query, pog.int(value))
    })
    |> pog.execute(pool)
    as "the statement ran"
  Nil
}

/// The bonus ids the table holds for the character, in tier order.
fn stored(
  pool pool: pog.Connection,
  character_id character_id: Int,
) -> List(Int) {
  let row = {
    use bonus_id <- decode.field(0, decode.int)
    decode.success(bonus_id)
  }
  let assert Ok(found) =
    pog.query(
      "select bonus_id from character_tradeskill_talent where character_id = $1 order by tier_index",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning(row)
    |> pog.execute(pool)
    as "the rows are read"
  found.rows
}

/// Weaponsmith's talent points and first tier's pick in a record.
fn said(records records: List(ProfessionEntry)) -> List(#(Int, Int)) {
  list.filter_map(records, fn(record) {
    case record.tradeskill_id, record.talent_bonus_ids {
      1, <<first:little-size(32), _rest:bytes>> ->
        Ok(#(record.talent_points, first))
      _, _ -> Error(Nil)
    }
  })
}

fn updates(frames frames: List(Frame)) -> List(#(Int, Int)) {
  said(
    records: list.map(
      bot_frames.decoded(
        frames,
        tradeskill_update.message_id,
        tradeskill_update.decode,
      ),
      fn(update) { update.entry },
    ),
  )
}

/// Plays the character: what its login list says of Weaponsmith, and the bytes not read.
fn enters(
  time time: driven_time.Time,
  game game: game_client.Game,
  character character: Int,
) -> #(List(#(Int, Int)), BitArray) {
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let #(settled, have) = read_settled(time:, game:, have:)
  let assert [listed] =
    bot_frames.decoded(
      list.append(entry, settled),
      professions_list.message_id,
      professions_list.decode,
    )
    as "one login list"
  #(said(records: listed.professions), have)
}

fn pick(game game: game_client.Game) -> Nil {
  let assert Ok(body) =
    tradeskill_talent_pick.encode(TradeskillTalentPick(
      tradeskill_id: 1,
      tier_index: 0,
      bonus_id: 359,
    ))
    as "the 0x084E encodes"
  game_client.send_world(
    game:,
    message_id: tradeskill_talent_pick.message_id,
    body:,
  )
}

fn await(
  time time: driven_time.Time,
  game game: game_client.Game,
  have have: BitArray,
  message_id message_id: Int,
) -> #(List(Frame), BitArray) {
  await_settled(
    time:,
    game:,
    have:,
    what: "the answer's frame",
    found: fn(frames) {
      list.any(frames, fn(frame) { frame.message_id == message_id })
    },
  )
}

// Whole server: two new client messages and a new order across the connection, the character and the store
pub fn a_player_picks_talents_and_resets_them_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 10,
    )
  run(
    pool:,
    sql: "insert into character_tradeskill (character_id, tradeskill_id, experience, active) values ($1, 1, 0, true)",
    values: [character],
  )
  list.each([6675, 6676], fn(achievement) {
    run(
      pool:,
      sql: "insert into character_achievement (character_id, achievement_id, word_a, word_b, completed_filetime) values ($1, $2, 1, 0, 133000000000000000)",
      values: [character, achievement],
    )
  })
  run(
    pool:,
    sql: "insert into character_currency (character_id, currency_type_id, amount) values ($1, 4, 500)",
    values: [character],
  )
  let #(listed, have) = enters(time:, game:, character:)
  assert listed == [#(3, 0)] as "the login list: three points, nothing picked"

  pick(game:)
  let #(frames, have) =
    await(time:, game:, have:, message_id: tradeskill_update.message_id)
  assert updates(frames:) == [#(3, 359)] as "the pick is told"
  assert stored(pool:, character_id: character) == [359] as "and saved"

  let assert Ok(body) =
    tradeskill_talent_reset.encode(TradeskillTalentReset(tradeskill_id: 1))
    as "the 0x0858 encodes"
  game_client.send_world(
    game:,
    message_id: tradeskill_talent_reset.message_id,
    body:,
  )
  let #(frames, have) =
    await(time:, game:, have:, message_id: currency_changed.message_id)
  assert updates(frames:) == [#(3, 0)] as "the record says the pick is gone"
  assert list.map(
      bot_frames.decoded(
        frames,
        currency_changed.message_id,
        currency_changed.decode,
      ),
      fn(changed) { #(changed.kind, changed.total) },
    )
    == [#(3, 400)]
    as "and the vouchers are 100 fewer"
  assert stored(pool:, character_id: character) == []

  pick(game:)
  let #(frames, _) =
    await(time:, game:, have:, message_id: tradeskill_update.message_id)
  assert updates(frames:) == [#(3, 359)] as "picked again"
  game_client.close(game:)
  login_support.await_no_game_connection(started)
  let again =
    game_wire_support.connected_again(
      started:,
      port: login_support.ports(started).game_port,
      number: 1,
      character_id: character,
    )
  let #(listed, _) = enters(time:, game: again, character:)
  assert listed == [#(3, 359)] as "the next login tells the points and the pick"
  game_client.close(game: again)
  login_support.stop(started)
}
