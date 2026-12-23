//// A guild invite that reaches a connection (`genesis_prime/connection/connection`). At
//// character select the connection answers that the character is unknown, since the sender
//// holds its one request until it is answered. In the world the invite's timer reaches the
//// character that holds it.

import bots/bot_frames
import genesis_prime/data/message/guild_result
import genesis_prime/data/message/guild_result_notice
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/step/step.{
  type ConnectionId, type ConnectionStep, ConnectionId, OwnEffect, OwnEvent,
  TimerFired, Woken,
}
import genesis_prime/platform/store/store.{GuildId}
import genesis_prime/shared/guild/guild_tell.{type Tell}
import genesis_prime/unit/exchange
import gleam/list
import gleam/option.{None}
import support/connection_rule_support as rule_support
import support/game_connection_support as support
import tools/owned_test

/// An invite of character 1, whose connection is 9, to the character named `invitee`.
fn invite(invitee: String) -> Tell {
  let invitation =
    guild_tell.Invitation(
      from: ConnectionId(9),
      watch: 4,
      inviter: store.character_id(1),
      inviter_name: "Zed Qu",
      guild: GuildId(7),
      guild_name: "Guild7",
      faction_id: support.world_character().faction_id,
    )
  guild_tell.Invite(invitation:, invitee:)
}

/// What the step tells the connections of other players about an invite.
fn tells_of(
  taken: ConnectionStep(exchange.Request),
) -> List(#(ConnectionId, Tell)) {
  list.filter_map(rule_support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(step.Tell(
        to: step.Connection(to),
        request: connection_exchange.AskGame(exchange.TellGuildPeer(tell)),
      )) -> Ok(#(to, tell))
      _ -> Error(Nil)
    }
  })
}

pub fn guild_invite_timer_reaches_the_character_that_holds_it_test() -> Nil {
  use <- owned_test.run(20_000)
  let player = support.world_character()
  let #(settled, _) =
    support.feed(
      state: support.in_world(),
      event: OwnEvent(
        Woken(
          exchange.SentByGuilds(guilds_rule.Addressed(
            to: player.character_id,
            delivery: guilds_rule.Standing(
              guild: None,
              online_count: 0,
              enter_number: 1,
            ),
          )),
        ),
      ),
    )
  let #(holding, held) =
    support.feed(
      state: settled,
      event: OwnEvent(
        Woken(exchange.SentByGuildPeer(tell: invite(player.name))),
      ),
    )
  let assert [#(timer, 120_000)] = support.timers_started(taken: held)
    as "an invite is held for 120 s"
  let #(_, ended) =
    support.feed(state: holding, event: OwnEvent(TimerFired(timer:)))
  let assert [notice] =
    bot_frames.decoded(
      support.written(taken: ended),
      guild_result_notice.message_id,
      guild_result_notice.decode,
    )
    as "the client's window closes on result 15 (0x140583a20)"
  assert notice.result == guild_result.PendingInviteExpired
    && notice.name == "Guild7"
  assert tells_of(ended)
    == [
      #(
        ConnectionId(9),
        guild_tell.Expired(
          inviter: store.character_id(1),
          invitee: player.name,
          guild: GuildId(7),
        ),
      ),
    ]
}

pub fn guild_invite_to_a_connection_with_no_character_is_refused_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(_, taken) =
    support.feed(
      state: support.in_select(),
      event: OwnEvent(Woken(exchange.SentByGuildPeer(tell: invite("Abe Cd")))),
    )
  assert tells_of(taken)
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
}
