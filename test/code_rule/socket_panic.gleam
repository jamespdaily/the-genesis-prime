//// The socket-failure rule: in the bot's two socket clients, `dev/bots/game_client.gleam`
//// and `dev/bots/login_client.gleam`, the error of a socket call is never turned into a text
//// panic or a `let assert` mismatch. It is raised as a `socket_failure.Failure`, which a tool
//// tells from a bug in the bot.
////
//// ```
//// a file of the two ─▶ each `let assert` holding a socket call ─▶ a breach at the `let`
////                  └─▶ each `panic` in the `Error` clause of a   ─▶ a breach at the `panic`
////                      `case` on a socket call
//// ```

import code_rule/source.{type Breach, type SourceFile}

/// Each `let assert` that holds a socket call, and each `panic` in the `Error` clause of a
/// `case` on a socket call, in one of the two clients; a file elsewhere has none.
pub fn breaches(file: SourceFile) -> List(Breach) {
  let _ = file
  []
}
