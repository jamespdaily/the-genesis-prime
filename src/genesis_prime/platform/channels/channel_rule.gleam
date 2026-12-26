//// The custom chat channel rule: a join, a leave, a member list and the changes of a member or
//// of the password of a channel of type 18, decided as a pure function. `request` plans what the
//// asker's client sent, and `settle` turns what the store answered into the tells. The channels service runs it
//// (genesis_prime/platform/channels/channels_rule).

import genesis_prime/data/ascii
import genesis_prime/data/gap
import genesis_prime/data/message/chat_channel_action.{type ChatChannelAction}
import genesis_prime/data/message/chat_channel_result.{type ChatChannelResult}
import genesis_prime/data/text_rule
import genesis_prime/platform/store/store.{type CharacterId, type ChatAnswer}
import gleam/bool
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string

/// The client's type of a custom channel: the id of its ChatChannel row.
pub const custom_channel_type = 18

/// The character that asks, with the name the group's tells show.
pub type Asker {
  Asker(character_id: CharacterId, name: String)
}

/// What the client sent: the type, and either the name, the password and the command number
/// asked for (0 for none), or the channel id.
pub type Request {
  Join(channel_type: Int, name: String, password: String, number: Int)
  Leave(channel_type: Int, channel_id: Int)
  ListMembers(channel_type: Int, channel_id: Int)
  Kick(channel_type: Int, channel_id: Int, name: String)
  PassOwner(channel_type: Int, channel_id: Int, name: String)
  SetModerator(channel_type: Int, channel_id: Int, name: String, on: Bool)
  SetMute(channel_type: Int, channel_id: Int, name: String, on: Bool)
  SetPassword(channel_type: Int, channel_id: Int, password: String)
}

/// What the rule does with a request.
pub type Planned {
  Refuse(tells: List(Tell))
  Unhandled(channel_type: Int)
  Ask(request: store.ChatRequest, pending: Pending)
}

/// What the rule keeps while the store answers.
pub type Pending {
  Pending(asker: Asker, wait: Wait)
}

pub type Wait {
  Joining(name: String)
  Leaving(channel_id: Int)
  Listing(channel_id: Int)
  Changing(channel_id: Int, change: Change)
}

/// A change of a channel or of one of its members, with the member's name as typed. A password
/// change keeps only whether it removes the password, never the password.
pub type Change {
  Kicking(name: String)
  Passing(name: String)
  Moderating(name: String, on: Bool)
  Muting(name: String, on: Bool)
  Passwording(removes: Bool)
}

/// One member as the list shows it.
pub type Listed {
  Listed(name: String, flags: Int)
}

/// What a client is told.
pub type Message {
  Joined(channel_id: Int, name: String, flags: Int, number: Int)
  JoinFailed(name: String, result: Int)
  Left(channel_id: Int, reason: Int)
  Action(channel_id: Int, actor: String, acted_on: String, action: Int)
  Flag(channel_id: Int, flags: Int)
  Members(channel_id: Int, members: List(Listed), trailing_bit: Int)
  /// The asker's change is stored.
  Changed
  ChangeRefused(channel_id: Int, result: Int)
}

/// Who is told.
pub type Recipient {
  ToAsker
  ChannelGroup(channel_type: Int, channel_id: Int)
  /// The character, when it is in the world.
  ToCharacter(character: CharacterId)
}

pub type Tell {
  Tell(to: Recipient, message: Message)
}

/// The tells of an answer, and the error the shell logs when the answer is one the request
/// cannot get.
pub type Settled {
  Settled(tells: List(Tell), error: Option(String))
}

/// The most letters or digits of a channel name the client's text rule 10 allows
/// (`InitTextRules 0x1403e0b60`: the bound 0x15 is exclusive).
const name_most = 20

/// The most UTF-16 units of a channel password the client's text rule 13 allows (the same bound).
const password_most = 20

/// The reason of a left message the client reads as neither kicked nor banned.
pub const left_plainly = 0

/// The reason of a left message the client reads as kicked.
pub const left_kicked = 1

/// The flag bits of a member in the joined, flag and member-list messages (`opcode.0x1bc`,
/// `opcode.0x1b7`, `opcode.0x1c0`).
const flag_owner = 1

const flag_moderator = 2

/// Muted is 4 by a marked guess: the client stops a send for 4 and for 8 alike, so the word
/// never has bit 8.
const flag_muted = 4

/// The trailing bit of the member list message: the client never reads it and no value of it
/// changes what the player sees (`opcode.0x1c0`), so 0 is a marked safe value.
const trailing_bit = 0

/// Plans what the client's request needs. A type other than 18 is not this rule's. A name that
/// text rule 10 refuses (1 to 20 letters or digits, no space) is told as a bad name and a
/// password that text rule 13 refuses (more than 20 UTF-16 units, or a refused unit) as an
/// invalid password text, neither asked of the store. A change that names a member by a name
/// text rule 0 refuses is told as an invalid character name and not asked: the client sends none
/// but the empty one of /chmutechannel (`0x1404072b0`), which the server does not build. Every
/// write names the writer `epoch` of the service that asks.
pub fn request(
  asker asker: Asker,
  request request: Request,
  epoch epoch: Int,
) -> Planned {
  use <- bool.guard(
    when: request.channel_type != custom_channel_type,
    return: Unhandled(request.channel_type),
  )
  let character_id = asker.character_id
  case request {
    Join(name:, password:, number:, ..) ->
      plan_join(asker:, name:, password:, number:, epoch:)
    Leave(channel_id:, ..) ->
      Ask(
        request: store.LeaveChatChannel(epoch:, character_id:, channel_id:),
        pending: Pending(asker:, wait: Leaving(channel_id:)),
      )
    ListMembers(channel_id:, ..) ->
      Ask(
        request: store.ListChatMembers(channel_id:, asker: character_id),
        pending: Pending(asker:, wait: Listing(channel_id:)),
      )
    Kick(channel_id:, name:, ..) ->
      plan_change(
        asker:,
        channel_id:,
        name:,
        change: Kicking(name:),
        request: store.KickChatMember(
          epoch:,
          character_id:,
          channel_id:,
          target: name,
        ),
      )
    PassOwner(channel_id:, name:, ..) ->
      plan_change(
        asker:,
        channel_id:,
        name:,
        change: Passing(name:),
        request: store.PassChatOwner(
          epoch:,
          character_id:,
          channel_id:,
          target: name,
        ),
      )
    SetModerator(channel_id:, name:, on:, ..) ->
      plan_change(
        asker:,
        channel_id:,
        name:,
        change: Moderating(name:, on:),
        request: store.SetChatModerator(
          epoch:,
          character_id:,
          channel_id:,
          target: name,
          moderator: on,
        ),
      )
    SetMute(channel_id:, name:, on:, ..) ->
      plan_change(
        asker:,
        channel_id:,
        name:,
        change: Muting(name:, on:),
        request: store.SetChatMute(
          epoch:,
          character_id:,
          channel_id:,
          target: name,
          muted: on,
        ),
      )
    SetPassword(channel_id:, password:, ..) ->
      case fits_rule_13(password:) {
        False ->
          refuse_change(
            channel_id:,
            result: chat_channel_result.InvalidPasswordText,
          )
        True ->
          Ask(
            request: store.SetChatPassword(
              epoch:,
              character_id:,
              channel_id:,
              password: password_of(password),
            ),
            pending: Pending(
              asker:,
              wait: Changing(
                channel_id:,
                change: Passwording(removes: password == ""),
              ),
            ),
          )
      }
  }
}

/// A change that names a member, asked when text rule 0 allows the name.
fn plan_change(
  asker asker: Asker,
  channel_id channel_id: Int,
  name name: String,
  change change: Change,
  request request: store.ChatRequest,
) -> Planned {
  case text_rule.character_name_fits(name) {
    False ->
      refuse_change(
        channel_id:,
        result: chat_channel_result.InvalidCharacterName,
      )
    True ->
      Ask(
        request:,
        pending: Pending(asker:, wait: Changing(channel_id:, change:)),
      )
  }
}

fn refuse_change(
  channel_id channel_id: Int,
  result result: ChatChannelResult,
) -> Planned {
  Refuse(tells: [Tell(ToAsker, change_refused(channel_id:, result:))])
}

fn change_refused(
  channel_id channel_id: Int,
  result result: ChatChannelResult,
) -> Message {
  ChangeRefused(channel_id:, result: chat_channel_result.to_value(result))
}

fn join_failed(name name: String, result result: ChatChannelResult) -> Message {
  JoinFailed(name:, result: chat_channel_result.to_value(result))
}

/// An empty text is no password: the client's default password texts are empty.
fn password_of(text: String) -> Option(String) {
  case text {
    "" -> None
    _ -> Some(text)
  }
}

fn plan_join(
  asker asker: Asker,
  name name: String,
  password password: String,
  number number: Int,
  epoch epoch: Int,
) -> Planned {
  case fits_rule_10(name:), fits_rule_13(password:) {
    // The client's own check refuses a bad name first, so it never states one of its own.
    False, _ -> refuse_join(name:, result: chat_channel_result.BadName)
    True, False ->
      refuse_join(name:, result: chat_channel_result.InvalidPasswordText)
    True, True ->
      Ask(
        request: store.JoinChatChannel(
          epoch:,
          character_id: asker.character_id,
          name:,
          password: password_of(password),
          number:,
        ),
        pending: Pending(asker:, wait: Joining(name:)),
      )
  }
}

fn refuse_join(name name: String, result result: ChatChannelResult) -> Planned {
  Refuse(tells: [Tell(ToAsker, join_failed(name:, result:))])
}

/// Whether a name follows text rule 10: 1 to 20 characters, each a digit, a letter of A to Z or
/// a to z or one of the client's listed letters (flags 0x30: no space, only letters and digits).
fn fits_rule_10(name name: String) -> Bool {
  let characters = string.to_graphemes(name)
  let count = list.length(characters)
  count >= 1
  && count <= name_most
  && list.all(characters, fn(character) {
    ascii.is_digit(character) || ascii.is_text_rule_letter(character)
  })
}

/// Whether a password follows text rule 13: 0 to 20 UTF-16 units, none refused, spaces allowed
/// and no line break (`0x1403e0b60.rule_13`, flag 0x80 allows empty).
fn fits_rule_13(password password: String) -> Bool {
  text_rule.fits(
    text: password,
    least: 0,
    most: password_most,
    line_breaks_allowed: False,
  )
}

/// Turns the store's answer into the tells and, for an answer the request cannot get, the error
/// the shell logs.
pub fn settle(answer answer: ChatAnswer, pending pending: Pending) -> Settled {
  let Pending(asker:, wait:) = pending
  case wait {
    Joining(name: typed) -> settle_join(answer:, typed:)
    Leaving(channel_id:) -> settle_leave(answer:, asker:, channel_id:)
    Listing(channel_id:) -> settle_list(answer:, asker:, channel_id:)
    Changing(channel_id:, change:) ->
      settle_change(answer:, asker:, channel_id:, change:)
  }
}

fn told(message message: Message) -> Settled {
  Settled(tells: [Tell(ToAsker, message)], error: None)
}

/// The answer a request of this kind cannot get: nothing is told, and the shell logs the error,
/// which names the answer.
fn unexpected(request request: String, answer answer: ChatAnswer) -> Settled {
  Settled(
    tells: [],
    error: Some(
      "a chat "
      <> request
      <> " got the answer "
      <> answer_kind(answer)
      <> ", which its statements never give",
    ),
  )
}

/// The name of an answer as the log shows it: the variant, and a refusal's or constraint's own
/// name; a joined channel's or a list's rows are left out.
fn answer_kind(answer answer: ChatAnswer) -> String {
  case answer {
    store.ChatJoined(..) -> "ChatJoined"
    store.ChatDone -> "ChatDone"
    store.ChatLeft(..) -> "ChatLeft"
    store.ChatKicked(..) -> "ChatKicked"
    store.ChatPassed(..) -> "ChatPassed"
    store.ChatMemberChanged(..) -> "ChatMemberChanged"
    store.ChatRefused(refusal:) -> "ChatRefused " <> refusal_name(refusal:)
    store.ChatConstraintRefused(constraint:) ->
      "ChatConstraintRefused " <> constraint
    store.ChatMemberships(..) -> "ChatMemberships"
    store.ChatMembers(..) -> "ChatMembers"
    store.ChatSettled(..) -> "ChatSettled"
    store.ChatStale -> "ChatStale"
  }
}

fn refusal_name(refusal refusal: store.ChatRefusal) -> String {
  case refusal {
    store.ChatChannelDoesNotExist -> "ChatChannelDoesNotExist"
    store.WrongChatPassword -> "WrongChatPassword"
    store.ChatNoPermission -> "ChatNoPermission"
    store.AlreadyChatMember -> "AlreadyChatMember"
    store.NotChatMember -> "NotChatMember"
    store.InvalidChatTarget -> "InvalidChatTarget"
    store.TooManyChatChannels -> "TooManyChatChannels"
  }
}

fn settle_join(answer answer: ChatAnswer, typed typed: String) -> Settled {
  case answer {
    store.ChatJoined(membership:) ->
      told(Joined(
        channel_id: membership.channel_id,
        name: membership.name,
        flags: membership_flags(membership),
        number: membership.number,
      ))
    store.ChatRefused(refusal:) ->
      case refusal {
        store.WrongChatPassword ->
          told(join_failed(name: typed, result: chat_channel_result.BadPassword))
        store.AlreadyChatMember ->
          told(join_failed(
            name: typed,
            result: chat_channel_result.AlreadyMember,
          ))
        store.TooManyChatChannels ->
          told(join_failed(
            name: typed,
            result: chat_channel_result.TooManyCustomChannels,
          ))
        store.ChatChannelDoesNotExist
        | store.ChatNoPermission
        | store.NotChatMember
        | store.InvalidChatTarget -> unexpected(request: "join", answer:)
      }
    // The table's checks that a join can break, by name (migration 0092).
    store.ChatConstraintRefused(constraint:) ->
      case constraint {
        "character_chat_channel_name_fits" ->
          told(join_failed(name: typed, result: chat_channel_result.BadName))
        "character_chat_channel_password_fits" ->
          told(join_failed(
            name: typed,
            result: chat_channel_result.InvalidPasswordText,
          ))
        _ -> unexpected(request: "join", answer:)
      }
    store.ChatDone
    | store.ChatKicked(..)
    | store.ChatPassed(..)
    | store.ChatMemberChanged(..)
    | store.ChatLeft(..)
    | store.ChatMemberships(..)
    | store.ChatMembers(..)
    | store.ChatSettled(..)
    | store.ChatStale -> unexpected(request: "join", answer:)
  }
}

fn settle_leave(
  answer answer: ChatAnswer,
  asker asker: Asker,
  channel_id channel_id: Int,
) -> Settled {
  let left = Tell(ToAsker, Left(channel_id:, reason: left_plainly))
  case answer {
    store.ChatLeft(new_owner: None) -> Settled(tells: [left], error: None)
    store.ChatLeft(new_owner: Some(owner)) ->
      Settled(
        tells: [
          left,
          action_line(
            channel_id:,
            actor: asker.name,
            acted_on: owner.name,
            action: chat_channel_action.PassOwner,
          ),
          member_flag(channel_id:, member: owner),
        ],
        error: None,
      )
    store.ChatRefused(refusal:) ->
      case refusal {
        store.ChatChannelDoesNotExist | store.NotChatMember ->
          Settled(tells: [left], error: None)
        store.WrongChatPassword
        | store.ChatNoPermission
        | store.AlreadyChatMember
        | store.InvalidChatTarget
        | store.TooManyChatChannels -> unexpected(request: "leave", answer:)
      }
    store.ChatDone
    | store.ChatKicked(..)
    | store.ChatPassed(..)
    | store.ChatMemberChanged(..)
    | store.ChatJoined(..)
    | store.ChatConstraintRefused(..)
    | store.ChatMemberships(..)
    | store.ChatMembers(..)
    | store.ChatSettled(..)
    | store.ChatStale -> unexpected(request: "leave", answer:)
  }
}

fn settle_list(
  answer answer: ChatAnswer,
  asker asker: Asker,
  channel_id channel_id: Int,
) -> Settled {
  case answer {
    store.ChatMembers(members:) ->
      case
        list.any(members, fn(member) {
          member.character_id == asker.character_id
        })
      {
        False -> told(Left(channel_id:, reason: left_plainly))
        True ->
          told(Members(
            channel_id:,
            members: members
              |> list.reverse
              |> list.map(fn(member) {
                Listed(name: member.name, flags: member_flags(member))
              }),
            trailing_bit:,
          ))
      }
    store.ChatJoined(..)
    | store.ChatDone
    | store.ChatKicked(..)
    | store.ChatPassed(..)
    | store.ChatMemberChanged(..)
    | store.ChatLeft(..)
    | store.ChatRefused(..)
    | store.ChatConstraintRefused(..)
    | store.ChatMemberships(..)
    | store.ChatSettled(..)
    | store.ChatStale -> unexpected(request: "list", answer:)
  }
}

/// The line the channel's members are told.
fn action_line(
  channel_id channel_id: Int,
  actor actor: String,
  acted_on acted_on: String,
  action action: ChatChannelAction,
) -> Tell {
  Tell(
    ChannelGroup(channel_type: custom_channel_type, channel_id:),
    Action(
      channel_id:,
      actor:,
      acted_on:,
      action: chat_channel_action.to_value(action),
    ),
  )
}

/// The member's own flag word, told to it.
fn member_flag(
  channel_id channel_id: Int,
  member member: store.ChatMember,
) -> Tell {
  Tell(
    ToCharacter(member.character_id),
    Flag(channel_id:, flags: member_flags(member)),
  )
}

/// The tells of an answer to a change. The members are told before the member it changed, so
/// that a kicked player reads the line while it still holds the channel (`0x140403e00`), and the
/// asker's request ends last.
fn settle_change(
  answer answer: ChatAnswer,
  asker asker: Asker,
  channel_id channel_id: Int,
  change change: Change,
) -> Settled {
  let line = fn(acted_on, action) {
    action_line(channel_id:, actor: asker.name, acted_on:, action:)
  }
  let done = fn(tells) {
    Settled(tells: list.append(tells, [Tell(ToAsker, Changed)]), error: None)
  }
  let changed = fn(target: store.ChatMember, action) {
    done([line(target.name, action), member_flag(channel_id:, member: target)])
  }
  case change, answer {
    Kicking(..), store.ChatKicked(target:, new_owner:) -> {
      let kicked =
        Tell(
          ToCharacter(target.character_id),
          Left(channel_id:, reason: left_kicked),
        )
      // A kick of the owner also tells the members who has the channel, and the new owner its
      // flags.
      let #(passed, flagged) = case new_owner {
        None -> #([], [])
        Some(owner) -> #(
          [
            action_line(
              channel_id:,
              actor: target.name,
              acted_on: owner.name,
              action: chat_channel_action.PassOwner,
            ),
          ],
          [member_flag(channel_id:, member: owner)],
        )
      }
      done(
        list.flatten([
          [line(target.name, chat_channel_action.Kicked)],
          passed,
          [kicked],
          flagged,
        ]),
      )
    }
    Passing(..), store.ChatPassed(target:, asker_muted:) ->
      done([
        line(target.name, chat_channel_action.PassOwner),
        member_flag(channel_id:, member: target),
        Tell(
          ToCharacter(asker.character_id),
          Flag(
            channel_id:,
            flags: flag_word(owner: False, moderator: False, muted: asker_muted),
          ),
        ),
      ])
    Moderating(on:, ..), store.ChatMemberChanged(target:) ->
      changed(target, case on {
        True -> chat_channel_action.AddModerator
        False -> chat_channel_action.RemoveModerator
      })
    Muting(on:, ..), store.ChatMemberChanged(target:) ->
      changed(target, case on {
        True -> chat_channel_action.Muted
        False -> chat_channel_action.Unmuted
      })
    Passwording(removes:), store.ChatDone -> {
      let action = case removes {
        True -> chat_channel_action.RemovePassword
        False -> chat_channel_action.AddPassword
      }
      done([line("", action)])
    }
    _, store.ChatRefused(refusal:) ->
      case refusal, change {
        store.ChatChannelDoesNotExist, _ ->
          told(change_refused(
            channel_id:,
            result: chat_channel_result.DoesntExist,
          ))
        store.ChatNoPermission, _ ->
          told(change_refused(
            channel_id:,
            result: chat_channel_result.NoPermissions,
          ))
        store.NotChatMember, _ ->
          told(change_refused(
            channel_id:,
            result: chat_channel_result.NotMember,
          ))
        store.InvalidChatTarget, Kicking(..)
        | store.InvalidChatTarget, Passing(..)
        | store.InvalidChatTarget, Moderating(..)
        | store.InvalidChatTarget, Muting(..)
        ->
          told(change_refused(
            channel_id:,
            result: chat_channel_result.InvalidCharacterName,
          ))
        store.InvalidChatTarget, Passwording(..)
        | store.WrongChatPassword, _
        | store.AlreadyChatMember, _
        | store.TooManyChatChannels, _
        -> unexpected(request: "change", answer:)
      }
    Passwording(..), store.ChatConstraintRefused(constraint:) ->
      case constraint {
        "character_chat_channel_password_fits" ->
          told(change_refused(
            channel_id:,
            result: chat_channel_result.InvalidPasswordText,
          ))
        _ -> unexpected(request: "change", answer:)
      }
    Kicking(..), store.ChatDone
    | Kicking(..), store.ChatPassed(..)
    | Kicking(..), store.ChatMemberChanged(..)
    | Passing(..), store.ChatDone
    | Passing(..), store.ChatKicked(..)
    | Passing(..), store.ChatMemberChanged(..)
    | Moderating(..), store.ChatDone
    | Moderating(..), store.ChatKicked(..)
    | Moderating(..), store.ChatPassed(..)
    | Muting(..), store.ChatDone
    | Muting(..), store.ChatKicked(..)
    | Muting(..), store.ChatPassed(..)
    | Passwording(..), store.ChatKicked(..)
    | Passwording(..), store.ChatPassed(..)
    | Passwording(..), store.ChatMemberChanged(..)
    | Kicking(..), store.ChatConstraintRefused(..)
    | Passing(..), store.ChatConstraintRefused(..)
    | Moderating(..), store.ChatConstraintRefused(..)
    | Muting(..), store.ChatConstraintRefused(..)
    | _, store.ChatJoined(..)
    | _, store.ChatLeft(..)
    | _, store.ChatMemberships(..)
    | _, store.ChatMembers(..)
    | _, store.ChatSettled(..)
    | _, store.ChatStale
    -> unexpected(request: "change", answer:)
  }
}

/// The flag word of a member as the client reads it.
pub fn flag_word(
  owner owner: Bool,
  moderator moderator: Bool,
  muted muted: Bool,
) -> Int {
  bit(owner, flag_owner)
  + bit(moderator, flag_moderator)
  + bit(muted, flag_muted)
}

fn bit(set set: Bool, value value: Int) -> Int {
  use <- bool.guard(when: !set, return: 0)
  value
}

/// The flag word of a character's place in a channel.
pub fn membership_flags(membership membership: store.ChatMembership) -> Int {
  flag_word(
    owner: membership.is_owner,
    moderator: membership.is_moderator,
    muted: membership.is_muted,
  )
}

/// The flag word of a member of a channel's list.
pub fn member_flags(member member: store.ChatMember) -> Int {
  flag_word(
    owner: member.is_owner,
    moderator: member.is_moderator,
    muted: member.is_muted,
  )
}

pub fn gaps() -> List(gap.Entry) {
  [
    channel(
      "The client's join form also applies its Strict word filter to a channel name, and the server applies only text rule 10, so a name the filter would refuse is made, which is a guess.",
    ),
    channel(
      "A character's joins, leaves, member lists and changes of a channel are limited to ten at once, ten unanswered joins and then one a second: a join or a change over that, or one the channels service cannot take or takes too late, is refused as Throttled, and a leave or a list over it does nothing. The client prints a refused change as too many messages sent, and a refused join as its undefined-message line since it has no join text for that result. The client states no rate, so the limit is a guess.",
    ),
    channel(
      "A character's lines on its custom channels are limited to ten at once and then one a second over all of them, and one more is refused as Throttled: the client states no rate, so the limit is a guess.",
    ),
    channel(
      "A character is in at most 20 custom channels, and a member list shows the 1,000 members who joined first and the asker: the client states neither number, so both are guesses.",
    ),
    channel(
      "The members of a channel are not told of a change, or that ownership passed, when the write's end was unknown or the service ended before telling them.",
    ),
    channel(
      "Members in the world learn that a channel's owner was deleted at character select only at their next entry.",
    ),
    channel(
      "Characters of both factions share a custom channel, since a channel is found by its name alone: no evidence was found for or against it, so it is a guess.",
    ),
    channel(
      "The client may give a channel another command number than the one the server asks for, when an add-on holds that command, and it reports no number back.",
    ),
    channel(
      "The server answers a join, leave, member list or change of a channel type other than 18 with nothing and logs it as unhandled, so a leave of a zone, trade or nexus channel and a /join Trade do nothing.",
    ),
    channel(
      "The client does not say what a refused leave or list is answered with, so the server tells the asker it left the channel, as a plain leave (reason 0), which is a guess.",
    ),
    channel(
      "The client adds each name of a member list at the front, so the server sends the list in reverse join order to show the first joined first, which is a guess.",
    ),
    channel(
      "The refused join message carries no channel id and the client has no rule for the name in it, so the server tells the name as typed, not the stored spelling of an existing channel, which is a guess.",
    ),
    channel(
      "The client stops a send for the flag bits 4 and 8 alike and does not say which of them the player's own word in the joined message (0x1bc) and the flag message (0x1b7) means as muted, so the server sends 4 there, which is a guess; the member list (0x1c0) states 4.",
    ),
    channel(
      "The client's /chmutechannel, which by its name silences or frees a whole channel (0x1404072b0), is answered with the client's invalid character name result and changes nothing: the client does not say who may still speak then, so it is not built.",
    ),
    channel(
      "Who may kick, silence, make a moderator, pass the ownership or set a password is not in the client, so the server takes bezgelor's rules as a guess: a moderator may kick or silence the channel's owner.",
    ),
    channel(
      "A player who is silenced on a channel can leave it and join it again to speak, since the leave forgets the silence, which is a guess.",
    ),
    channel(
      "An owner who was silenced stays silenced, and since no one may change their own place only a moderator can lift it, which is a guess.",
    ),
    channel(
      "A change that names the asker, or whose name is empty or not one a character can have, is answered with the client's invalid character name result: the client states no result for either, so it is a guess.",
    ),
  ]
}

fn channel(missing: String) -> gap.Entry {
  gap.Entry(area: "Custom chat channels", missing:)
}
