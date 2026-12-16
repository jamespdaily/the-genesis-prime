//// World entry on the game connection (genesis_prime/connection/connection): the
//// character starts it when the link tells it to (`Start`, genesis_prime/character/
//// message), and the connection waits in `Waiting(Entering)` for the store's answer,
//// then the map's (genesis_prime/connection/world `entry_answered`).

import genesis_prime/character/world_entry
import genesis_prime/connection/effects as connection_effects
import genesis_prime/connection/state.{
  type EntryFrom, type Session, Entering, FromCharacterSelect, Session, Waiting,
}
import genesis_prime/data/message/play_character.{type PlayCharacter}
import genesis_prime/platform/hand_off.{type Holder}
import genesis_prime/platform/step/step.{
  type ConnectionEffect, type Effect, type Now,
}
import genesis_prime/unit/exchange.{type Request}
import gleam/list

/// The link's `Start`: world entry takes the client's 0x07DD for `holder`'s
/// account and asks the store for the character.
pub fn started(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  request request: PlayCharacter,
) -> exchange.Handled(Session) {
  let session =
    Session(..session, plays: session.plays + 1, starts: session.starts + 1)
  let #(entry, effects) =
    world_entry.take(
      account_id: holder.account_id,
      request:,
      now_unix_ms: step.unix_milliseconds(now:),
    )
  entering_world(
    session:,
    now:,
    holder:,
    entry:,
    from: FromCharacterSelect,
    effects:,
    written: [],
  )
}

/// World entry's effects carried out after the effects `written`, with the
/// connection waiting in `Waiting(Entering)` for the answer to its ask.
pub fn entering_world(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entry entry: world_entry.State,
  from from: EntryFrom,
  effects effects: List(world_entry.Effect),
  written written: List(Effect(ConnectionEffect(Request))),
) -> exchange.Handled(Session) {
  connection_effects.carry_out(
    session: Session(
      ..session,
      status: Waiting(holder:, on: Entering(entry:, from:)),
    ),
    now:,
    effects: list.map(effects, connection_effects.from_entry),
    written:,
  )
}
