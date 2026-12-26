//// What the tests of the two markets, the commodity exchange and the auction house, share: the
//// frames a market's rule sends, and on the whole server the unit of the creature whose window
//// a player opens and the read of the letter that brings goods or money.

import bots/game_client
import bots/market_bot
import genesis_prime/character/market/commodity
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import support/driven_time
import support/game_wire_support

/// The frames these effects send, in order.
pub fn sent_frames(effects effects: List(commodity.Effect)) -> List(Frame) {
  list.filter_map(effects, fn(effect) {
    case effect {
      commodity.Send(frame:) -> Ok(frame)
      _ -> Error(Nil)
    }
  })
}

/// The unit id of the one creature of this Creature2 row among those the frames create.
pub fn creature_unit(
  frames frames: List(Frame),
  creature_id creature_id: Int,
) -> Int {
  let assert [unit] =
    game_client.creatures_created_in(frames:)
    |> list.filter(fn(creature) { creature.creature_id == creature_id })
    as "opcode.0x262: the entry creates the creature"
  unit.unit_id
}

/// The frames seen with, when they hold no mail, those of the settled read, which holds one.
pub fn mailed(
  time: driven_time.Time,
  game: game_client.Game,
  have: BitArray,
  seen: List(Frame),
) -> #(List(Frame), BitArray) {
  case market_bot.answer_in(frames: seen).mails {
    [] -> {
      let #(frames, have) =
        game_wire_support.await_settled(
          time:,
          game:,
          have:,
          what: "the letter",
          found: fn(frames) { market_bot.answer_in(frames:).mails != [] },
        )
      #(list.append(seen, frames), have)
    }
    _ -> #(seen, have)
  }
}
