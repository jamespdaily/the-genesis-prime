//// The custom chat channel rule: a join, a leave and a member list of a channel of type 18,
//// decided as a pure function. `request` plans what the asker's client sent, and `settle` turns
//// what the store answered into the tells.

import genesis_prime/data/gap
import genesis_prime/platform/step/step.{type ConnectionId}
import genesis_prime/platform/store/store.{type CharacterId, type ChatAnswer}
import gleam/dict.{type Dict}
import gleam/option.{type Option, None}

/// The client's type of a custom channel: the id of its ChatChannel row.
pub const custom_channel_type = 18

/// The character that asks, with the name the group's tells show.
pub type Asker {
  Asker(character_id: CharacterId, name: String)
}

/// What the client sent: the type, and the name and password or the channel id.
pub type Request {
  Join(channel_type: Int, name: String, password: String)
  Leave(channel_type: Int, channel_id: Int)
  ListMembers(channel_type: Int, channel_id: Int)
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
}

/// One member as the list shows it.
pub type Listed {
  Listed(name: String, flags: Int)
}

/// What a client is told.
pub type Message {
  Joined(channel_id: Int, name: String, flags: Int)
  JoinFailed(name: String, result: Int)
  Left(channel_id: Int, reason: Int)
  Action(channel_id: Int, actor: String, acted_on: String, action: Int)
  Flag(channel_id: Int, flags: Int)
  Members(channel_id: Int, members: List(Listed), trailing_bit: Int)
}

/// Who is told.
pub type Recipient {
  ToAsker
  ChannelGroup(channel_type: Int, channel_id: Int)
  ToConnection(connection: ConnectionId)
}

pub type Tell {
  Tell(to: Recipient, message: Message)
}

/// The tells of an answer, and the error the shell logs when the answer is one the request
/// cannot get.
pub type Settled {
  Settled(tells: List(Tell), error: Option(String))
}

pub fn request(asker _asker: Asker, request _request: Request) -> Planned {
  Unhandled(channel_type: -1)
}

pub fn settle(
  answer _answer: ChatAnswer,
  pending _pending: Pending,
  online _online: Dict(CharacterId, ConnectionId),
) -> Settled {
  Settled(tells: [], error: None)
}

pub fn flag_word(
  owner _owner: Bool,
  moderator _moderator: Bool,
  muted _muted: Bool,
) -> Int {
  -1
}

pub fn gaps() -> List(gap.Entry) {
  []
}
