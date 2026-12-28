//// The character's chat and custom channels: what each feature reads of the character and what
//// its decisions become, those held behind a pending level included.

import genesis_prime/character/barrier.{type Release}
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{
  type Out, AskMap, Channelled, Chatted, RunCommand, ToLink,
}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step.{AsCarried, AsFrame, AsLine}
import genesis_prime/character/chat/chat
import genesis_prime/character/chat/custom_channels
import genesis_prime/character/chat/dev_command
import genesis_prime/character/friendship/account_status
import genesis_prime/character/friendship/own_status
import genesis_prime/character/group/group
import genesis_prime/character/group/group_step
import genesis_prime/character/guild/guild
import genesis_prime/character/who_step
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/platform/channels/channel_rule
import genesis_prime/platform/channels/channels_rule
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/platform/store/store
import genesis_prime/platform/who_index
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/chat/chat_tell
import genesis_prime/shared/unit/copy
import gleam/bool
import gleam/list
import gleam/option.{None, Some}

/// The line of a whisper as this client can show it: the account whisper channel names an
/// account friend, so one from a character the client was not told as one reads as an ordinary
/// whisper.
fn shown_to_the_client(
  state state: State,
  speaker speaker: chat_tell.Speaker,
  line line: chat_tell.Line,
) -> chat_tell.Line {
  let unknown =
    line.channel_type == chat_channel.AccountWhisper
    && !account_status.shows_character(
      state: state.account_status,
      character_id: speaker.character_id,
    )
  case unknown {
    True -> chat_tell.Line(..line, channel_type: chat_channel.Whisper)
    False -> line
  }
}

/// The chat's answer to what the client asked of it: an account whisper to a character the
/// client was told for an account friend is one to that character.
fn chat_taken(
  state state: State,
  rules rules: Rules,
  asked asked: chat.Asked,
) -> #(chat.Chat, List(chat.Effect)) {
  let as_asked = fn() {
    chat.take(
      chat: state.chat,
      asked:,
      realm_name: rules.realm_name,
      connection: rules.connection,
      tables: rules.tables,
      dev_commands: rules.dev_commands,
      items: state.items,
    )
  }
  case asked {
    chat.WhisperAsked(whisper:) if whisper.account == 1 ->
      case
        account_status.shows_name(
          state: state.account_status,
          name: whisper.target_name,
        )
      {
        True ->
          chat.take_account_friend_whisper(
            chat: state.chat,
            whisper:,
            realm_name: rules.realm_name,
            connection: rules.connection,
            tables: rules.tables,
            items: state.items,
          )
        False -> as_asked()
      }
    chat.WhisperAsked(..) | chat.LineAsked(..) -> as_asked()
  }
}

/// What the custom channels feature reads of this character.
pub fn channel_player(
  state state: State,
  rules rules: Rules,
) -> custom_channels.Player {
  custom_channels.Player(
    connection: rules.connection,
    character_id: state.character_id,
    name: state.loaded.name,
  )
}

/// The custom channels feature's new state and what it decided, as outs in the order made.
pub fn channels_decided(
  state state: State,
  decided decided: #(custom_channels.State, List(custom_channels.Effect)),
) -> #(State, List(Out)) {
  let #(channels, effects) = decided
  character_step.in_order(
    state: State(..state, channels:),
    parts: list.map(effects, fn(effect) {
      case effect {
        custom_channels.Log(level:, text:) -> AsLine(level:, text:)
        custom_channels.Send(frame:) -> AsFrame(frame:)
        custom_channels.Shell(effect:) -> AsCarried(Channelled(effect:))
      }
    }),
  )
}

/// The chat's new state and what it decided, as outs in the order made: a write is the
/// character's own frame, a line for the map goes to the unit, a command is the last out for the
/// host to run, and the rest is the chat's effects for the host to carry out. While a level is
/// unapplied the whole decision is held (`barrier.own_decision`) and decided when it is
/// applied, except a decision that runs a command, which is decided now with its frames held:
/// the host's step of an `Applied` takes no command and no ask.
pub fn chat_decided(
  state state: State,
  chat chat: chat.Chat,
  effects effects: List(chat.Effect),
) -> #(State, List(Out)) {
  let state = State(..state, chat:)
  case barrier.own_decision(barrier: state.barrier, effects:) {
    #(barrier, []) -> #(State(..state, barrier:), [])
    #(_, [_, ..]) -> chat_decided_now(state:, effects:)
  }
}

/// What the barrier let go, with the chat decisions it held decided now, after the frames and the
/// `Settled`, in the order the client made them.
pub fn released_with_chat(
  state state: State,
  release release: Release,
) -> #(State, List(Out)) {
  let #(barrier, decisions) = barrier.decisions_released(barrier: state.barrier)
  list.fold(
    decisions,
    #(State(..state, barrier:), character_step.released(release:)),
    fn(so_far, effects) {
      let #(state, outs) = so_far
      let #(state, decided) = chat_decided_now(state:, effects:)
      #(state, list.append(outs, decided))
    },
  )
}

/// A chat decision carried out now: see `chat_decided`.
fn chat_decided_now(
  state state: State,
  effects effects: List(chat.Effect),
) -> #(State, List(Out)) {
  let #(barrier, outs) =
    list.fold(effects, #(state.barrier, []), fn(so_far, effect) {
      let #(barrier, outs) = so_far
      case effect {
        chat.Send(frame:) -> {
          let #(barrier, now) = barrier.own_frames(barrier:, frames: [frame])
          case now {
            [] -> #(barrier, outs)
            frames -> #(barrier, [ToLink(link_message.Frames(frames:)), ..outs])
          }
        }
        chat.TellSay(said:) -> #(barrier, [
          character_step.tells_map(
            state:,
            told: map_message.Say(from: state.unit, said:),
          ),
          ..outs
        ])
        chat.RunCommand(command:) -> #(barrier, [RunCommand(command:), ..outs])
        chat.Tell(..)
        | chat.TellWatched(..)
        | chat.UnknownZone(..)
        | chat.Watch(..)
        | chat.Unwatch(..)
        | chat.JoinGroup(..)
        | chat.LeaveGroup(..)
        | chat.Unhandled(..)
        | chat.SaysToParty(..)
        | chat.SaysToGuild(..)
        | chat.SaysToCustom(..) -> #(barrier, [Chatted(effect:), ..outs])
      }
    })
  let state = State(..state, barrier:)
  case outs {
    [RunCommand(command: dev_command.Summon(creature2_id:, level:)), ..before] -> {
      let kind = character_ask.Summoning(creature2_id:, level:)
      #(
        State(..state, asking: Some(kind)),
        list.append(list.reverse(before), [
          AskMap(
            message: map_message.Summon(
              unit: state.unit,
              creature_id: creature2_id,
              level:, lasts_ms: None),
            kind:,
          ),
        ]),
      )
    }
    _ -> #(state, list.reverse(outs))
  }
}

/// What the connection does with a tell when it holds no player in the world: a whisper is
/// answered `NotHeard`, any other tell is dropped. A player who hides from a whisper's sender
/// answers it the same way, so that the sender cannot tell the two apart.
pub fn without_player(tell tell: chat_tell.Tell) -> List(Out) {
  case tell {
    chat_tell.Whisper(whisper:, from:, ..) -> [
      Chatted(effect: chat.Tell(
        to: step.Connection(from),
        tell: chat_tell.NotHeard(whisper:),
      )),
    ]
    chat_tell.ZoneLine(..)
    | chat_tell.RealmLine(..)
    | chat_tell.GuildLine(..)
    | chat_tell.Heard(..)
    | chat_tell.MailWaiting
    | chat_tell.OrderFilled(..)
    | chat_tell.Auctioned(..)
    | chat_tell.NotHeard(..) -> []
  }
}

/// The client asked something of the chat. A line to the party, a guild or a custom channel is
/// decided by the feature that holds it.
pub fn chatted(
  state state: State,
  rules rules: Rules,
  now now: Now,
  asked asked: chat.Asked,
) -> #(State, List(Out)) {
  let #(chat, effects) = chat_taken(state:, rules:, asked:)
  case effects {
    // The group is read now, not after a level's wait (`barrier.own_decision`), so a line
    // never goes to a group joined after it was typed.
    [chat.SaysToParty(line:)] ->
      group_step.group_decided(
        state: State(..state, chat:),
        decided: group.says(
          group: state.group,
          connection: rules.connection,
          now_ms: now.monotonic_ms,
          line:,
        ),
      )
    // The guild is read now too, as the group is.
    [chat.SaysToGuild(line:)] -> {
      let verdict =
        guild.may_say(
          state: state.guild,
          channel_type: line.line.channel_type,
          channel_id: line.line.channel_id,
        )
      let effects = chat.guild_answered(chat:, line:, verdict:)
      chat_decided(state:, chat:, effects:)
    }
    // And the custom channels held.
    [chat.SaysToCustom(line:)] -> {
      let #(channels, verdict) =
        custom_channels.may_say(
          state: state.channels,
          channel_id: line.line.channel_id,
          now_ms: now.monotonic_ms,
        )
      let effects = chat.custom_answered(chat:, line:, verdict:)
      chat_decided(state: State(..state, channels:), chat:, effects:)
    }
    _ -> chat_decided(state:, chat:, effects:)
  }
}

/// A guild's line is shown only while the guild feature's view shows its channel.
pub fn guild_line_told(
  state state: State,
  rules rules: Rules,
  now now: Now,
  line line: chat_tell.Line,
  tell tell: chat_tell.Tell,
) -> #(State, List(Out)) {
  use <- bool.guard(
    when: !guild.hears(
      state: state.guild,
      channel_type: line.channel_type,
      channel_id: line.channel_id,
    ),
    return: #(state, []),
  )
  chat_told(state:, rules:, now:, tell:)
}

/// A custom channel's line is shown only while the channel is held.
pub fn realm_line_told(
  state state: State,
  rules rules: Rules,
  now now: Now,
  line line: chat_tell.Line,
  tell tell: chat_tell.Tell,
) -> #(State, List(Out)) {
  use <- bool.guard(
    when: line.channel_type == chat_channel.Custom
      && !custom_channels.hears(
      state: state.channels,
      channel_id: line.channel_id,
    ),
    return: #(state, []),
  )
  chat_told(state:, rules:, now:, tell:)
}

/// A whisper to a player who hides from its sender is not heard, so the sender reads what it
/// reads of a player who is not there (`opcode.0x1d9.text`, a marked guess); one's own whisper
/// is heard. A target that hears it answers it by itself while away or busy.
pub fn whisper_told(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
  whisper whisper: Int,
  speaker speaker: chat_tell.Speaker,
  from from: step.ConnectionId,
  line line: chat_tell.Line,
) -> #(State, List(Out)) {
  use <- bool.guard(
    when: who_index.hidden_from(
      asker: speaker.character_id,
      character_id: store.character_id_number(id: state.character_id),
      hides: who_step.hides(state:),
    ),
    return: #(
      state,
      without_player(tell: chat_tell.Whisper(whisper:, speaker:, from:, line:)),
    ),
  )
  let #(chat, effects) =
    chat.told_answering(
      chat: state.chat,
      tell: chat_tell.Whisper(
        whisper:,
        speaker:,
        from:,
        line: shown_to_the_client(state:, speaker:, line:),
      ),
      reply: own_status.reply(state: state.status),
    )
  chat_decided(state:, chat:, effects:)
}

/// What another connection told this one, decided by the chat.
pub fn chat_told(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
  tell tell: chat_tell.Tell,
) -> #(State, List(Out)) {
  let #(chat, effects) = chat.told(chat: state.chat, tell:)
  chat_decided(state:, chat:, effects:)
}

/// The unit applied a copy: what the barrier held for it goes out.
pub fn barrier_applied(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
  kind kind: copy.Kind,
  revision revision: Int,
) -> #(State, List(Out)) {
  let #(barrier, release) =
    barrier.applied(barrier: state.barrier, kind:, revision:)
  released_with_chat(state: State(..state, barrier:), release:)
}

/// The player entered the world: the custom channels are watched.
pub fn channels_entered(
  state state: State,
  rules rules: Rules,
  now _now: Now,
) -> #(State, List(Out)) {
  channels_decided(
    state:,
    decided: custom_channels.entered(
      state: state.channels,
      player: channel_player(state:, rules:),
    ),
  )
}

/// The client's request of its custom channels, which a leaving player's is dropped without.
pub fn channel_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  request request: channel_rule.Request,
) -> #(State, List(Out)) {
  case state.leaving {
    Some(_) ->
      character_step.dropped(
        state:,
        what: "a channel request of a leaving player",
      )
    None ->
      channels_decided(
        state:,
        decided: custom_channels.asked(
          state: state.channels,
          player: channel_player(state:, rules:),
          request:,
          now_ms: now.monotonic_ms,
        ),
      )
  }
}

/// The channels service's delivery.
pub fn channel_delivered(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  addressed addressed: channels_rule.Addressed,
) -> #(State, List(Out)) {
  channels_decided(
    state:,
    decided: custom_channels.delivered(
      state: state.channels,
      player: channel_player(state:, rules:),
      addressed:,
    ),
  )
}

/// The wait to watch the channels service again ran out.
pub fn channel_retry_fired(
  state state: State,
  rules rules: Rules,
  now _now: Now,
) -> #(State, List(Out)) {
  channels_decided(
    state:,
    decided: custom_channels.retry_due(
      state: state.channels,
      player: channel_player(state:, rules:),
    ),
  )
}
