//// A guild invite that reaches a connection with no character in the world
//// (`genesis_prime/connection/connection`): its sender holds its one request until it is
//// answered, so the connection answers that the character is unknown.

import genesis_prime/data/message/guild_result
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/step/step.{
  ConnectionId, OwnEffect, OwnEvent, Woken,
}
import genesis_prime/platform/store/store.{GuildId}
import genesis_prime/shared/guild/guild_tell
import genesis_prime/unit/exchange
import gleam/list
import support/connection_rule_support as rule_support
import support/game_connection_support as support
import tools/owned_test

pub fn guild_invite_to_a_connection_with_no_character_is_refused_test() -> Nil {
  use <- owned_test.run(20_000)
  let invitation =
    guild_tell.Invitation(
      from: ConnectionId(9),
      watch: 4,
      inviter: store.character_id(1),
      inviter_name: "Zed Qu",
      guild: GuildId(7),
      guild_name: "Guild7",
      faction_id: 167,
    )
  let tell = guild_tell.Invite(invitation:, invitee: "Abe Cd")
  list.each(
    [
      #("at character select", support.in_select()),
      #("still loading", support.joining().0),
    ],
    fn(row) {
      let #(name, state) = row
      let #(_, taken) =
        support.feed(
          state:,
          event: OwnEvent(Woken(exchange.SentByGuildPeer(tell:))),
        )
      let told =
        list.filter_map(rule_support.effects_of(taken), fn(effect) {
          case effect {
            OwnEffect(step.Tell(
              to: step.Connection(to),
              request: connection_exchange.AskGame(exchange.TellGuildPeer(tell)),
            )) -> Ok(#(to, tell))
            _ -> Error(Nil)
          }
        })
      assert told
        == [
          #(
            ConnectionId(9),
            guild_tell.Refused(
              watch: 4,
              inviter: store.character_id(1),
              invitee: "Abe Cd",
              result: guild_result.UnknownCharacter,
            ),
          ),
        ]
        as name
    },
  )
}
