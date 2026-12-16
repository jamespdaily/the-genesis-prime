//// The chat channel types the server decides on. A channel's type on the wire
//// is the id of its ChatChannel row (ChatChannel.flags); every other row is
//// `Other`, whose flags the rule reads from the table (genesis_prime/character/chat/chat).

import genesis_prime/data/gap

/// A chat channel type, as the ChatChannel table numbers it. The client makes
/// Say, Yell, Emote, Whisper and AccountWhisper itself, each with id 0, and
/// joins Zone only when the server sends 0x1bc (`ChatChannel.flags`,
/// `0x140404ee0`).
pub type ChannelType {
  /// Row 4: said to the players who see the speaker.
  Say
  /// Row 5: as Say, on its own channel.
  Yell
  /// Row 6: a line to one character by name.
  Whisper
  /// Row 7: the client holds it; no group exists to say it to.
  Party
  /// Row 8: as Say, on its own channel.
  Emote
  /// Row 9: said to the players of the same map run under the same top zone.
  Zone
  /// Row 10: a joined channel, told to the whole top zone as Zone is.
  ZonePvP
  /// Row 11: a joined channel, told to the whole top zone as Zone is.
  Trade
  /// Row 33: a joined channel, told to every player of the realm.
  Nexus
  /// Row 19: the client holds it and may send on it; the server builds none.
  Support
  /// Row 32: the client holds it and may send on it; the server builds none.
  Instance
  /// Row 34: a whisper to an account friend, which the client sends as 0x1d4
  /// with its account bit set.
  AccountWhisper
  /// Any other row, by its id.
  Other(id: Int)
}

/// The channel type of a ChatChannel row id.
pub fn from_id(id id: Int) -> ChannelType {
  case id {
    4 -> Say
    5 -> Yell
    6 -> Whisper
    7 -> Party
    8 -> Emote
    9 -> Zone
    10 -> ZonePvP
    11 -> Trade
    33 -> Nexus
    19 -> Support
    32 -> Instance
    34 -> AccountWhisper
    other -> Other(id: other)
  }
}

/// The ChatChannel row id of a channel type, which is its type on the wire.
pub fn id(channel_type channel_type: ChannelType) -> Int {
  case channel_type {
    Say -> 4
    Yell -> 5
    Whisper -> 6
    Party -> 7
    Emote -> 8
    Zone -> 9
    ZonePvP -> 10
    Trade -> 11
    Nexus -> 33
    Support -> 19
    Instance -> 32
    AccountWhisper -> 34
    Other(id:) -> id
  }
}

/// The ChatChannel row flags, each as the client's code reads it
/// (`ChatChannel.flags`).
pub fn may_send(flags flags: Int) -> Bool {
  let _ = flags
  False
}

/// Whether the client makes the channel itself at start with id 0.
pub fn made_by_the_client(flags flags: Int) -> Bool {
  let _ = flags
  False
}

/// Whether only the server joins and leaves the channel (0x1bc, 0x1bf).
pub fn joined_by_the_server(flags flags: Int) -> Bool {
  let _ = flags
  False
}

/// Whether the client names the channel after the zone 0x1da gave.
pub fn named_after_the_zone(flags flags: Int) -> Bool {
  let _ = flags
  False
}

/// Whether a line on the channel shows a chat bubble over the speaker.
pub fn shows_a_bubble(flags flags: Int) -> Bool {
  let _ = flags
  False
}

/// Whether the channel raises no ChatMessage or ChatResult event.
pub fn raises_no_message(flags flags: Int) -> Bool {
  let _ = flags
  False
}

/// Whom a line on a joined channel reaches.
pub type Scope {
  /// The players of the same map run under the same top zone.
  ZoneScope
  /// Every player of the realm.
  RealmScope
}

/// What the server does with a ChatChannel row.
pub type Outcome {
  /// Said, yelled or emoted to the players who see the speaker.
  Local
  /// A whisper to one character by name.
  Whispered
  /// Joined at world entry; a line is told to the scope.
  Joined(scope: Scope)
  /// The client may not send on it; only the server writes it.
  ServerOnly
  /// Not served here, for the reason.
  Gap(reason: String)
}

/// The outcome of a row, by its id; an id with no outcome is an error.
pub fn outcome(row_id row_id: Int) -> Result(Outcome, Nil) {
  let _ = row_id
  Error(Nil)
}

/// The channels the server joins at world entry, in row order.
pub fn joined() -> List(ChannelType) {
  []
}

/// What the channels leave undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  []
}
