//// The who index: the rule of the service that keeps one row for each character in the
//// world, and watches the connection that holds it. A connection tells it that its player
//// entered the world (`Enter`) or left it (`Exit`); the index tells the who table the change
//// (`Put`, `Remove`), and the table is what a /who request reads (genesis_prime/platform/who_table).
////
//// ```
//// Enter(row)         ─▶ [Unwatch(old)] [Watch(new)] Put(row)   (Watch only for a new connection)
//// Exit(id, conn)     ─▶ Unwatch(w) Remove(id)                  (only if the row is conn's)
//// WatchEnded(w)      ─▶ Remove(id)                             (only if w is a held row's watch)
//// Started            ─▶ Watch each held row                    (the rows a restart took from the table)
//// ```
////
//// The rows are the index's state and the table's content both: the table is written only from
//// here, so a restart of the index reads the table's rows back as `new`'s `held` and watches
//// them again at `Started`; a held row whose connection is gone ends the watch at once and is
//// removed. This is the rule of a service that makes no ask (genesis_prime/platform/service/shell);
//// an input its shell never gives is a bug and ends the process.

import genesis_prime/platform/step/step.{
  type ConnectionId, type QuietServiceInput, type QuietServiceRule,
  type QuietServiceStep,
}

/// One row of the who list: the character, the connection whose player it is, and what the list
/// shows of the player. The index never reads `player`, which the server fixes to the who rule's
/// `WhoPlayer` (genesis_prime/shared/chat/who): a platform module may not import a shared one.
pub type WhoRow(player) {
  WhoRow(character_id: Int, connection: ConnectionId, player: player)
}

/// What a connection tells the index.
pub type Message(player) {
  /// The connection's player entered the world: its row is the player's, replacing any row
  /// the character already had.
  Enter(row: WhoRow(player))
  /// The connection's player left the world; the row goes only if that connection holds it.
  Exit(character_id: Int, connection: ConnectionId)
}

/// What the index tells the who table.
pub type Outgoing(player) {
  /// Keep the row, replacing the character's.
  Put(row: WhoRow(player))
  /// Drop the character's row.
  Remove(character_id: Int)
}

/// The rows held and the watch of each row's connection.
pub opaque type State(player) {
  State(rows: List(WhoRow(player)))
}

/// The rule, made from the rows the who table held when the index started.
pub fn rule(
  held _held: List(WhoRow(player)),
) -> QuietServiceRule(
  List(WhoRow(player)),
  State(player),
  Message(player),
  Outgoing(player),
) {
  panic as "the who index's rule is not built"
}

/// The state that holds `held`, a watch of each row's connection assigned in rising character id.
pub fn new(held held: List(WhoRow(player))) -> State(player) {
  State(rows: held)
}

/// One input in, the new state and what the shell must do out.
pub fn step(
  state _state: State(player),
  input _input: QuietServiceInput(Message(player)),
) -> #(State(player), QuietServiceStep(Outgoing(player))) {
  panic as "the who index's step is not built"
}
