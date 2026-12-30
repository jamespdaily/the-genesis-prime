//// The chat channel types the server decides on. A channel's type on the wire
//// is the id of its ChatChannel row (ChatChannel.flags); every other row is
//// `Other`, whose flags the rule reads from the table (genesis_prime/character/chat/chat).

import genesis_prime/data/gap
import gleam/int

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
  /// Row 15: said to the members of the speaker's guild.
  Guild
  /// Row 16: said to the guild's members whose rank reads officer chat.
  GuildOfficer
  /// Row 17: said to the members of one of the speaker's circles.
  Society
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
  /// Row 18: a channel players make and join by name, told to its members.
  Custom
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
    15 -> Guild
    16 -> GuildOfficer
    17 -> Society
    18 -> Custom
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
    Guild -> 15
    GuildOfficer -> 16
    Society -> 17
    Nexus -> 33
    Custom -> 18
    Support -> 19
    Instance -> 32
    AccountWhisper -> 34
    Other(id:) -> id
  }
}

/// The ChatChannel row flags, each as the client's code reads it
/// (`ChatChannel.flags`): bits 0x1, 0x2, 0x20, 0x40, 0x200 and 0x800 are read by
/// no code the server follows, so no function here reads them.
///
/// Whether the client may send on the channel (0x4, `0x140401cbb`).
pub fn may_send(flags flags: Int) -> Bool {
  int.bitwise_and(flags, 0x4) != 0
}

/// Whether the client makes the channel itself at start with id 0: 0x8 set and
/// 0x80 clear (`0x140404fb1`).
pub fn made_by_the_client(flags flags: Int) -> Bool {
  int.bitwise_and(flags, 0x8) != 0 && !joined_by_the_server(flags)
}

/// Whether only the server joins and leaves the channel (0x1bc, 0x1bf; 0x80,
/// `0x1404039f0`, `0x140403c80`).
pub fn joined_by_the_server(flags flags: Int) -> Bool {
  int.bitwise_and(flags, 0x80) != 0
}

/// Whether the client names the channel after the zone 0x1da gave (0x400,
/// `opcode.0x1da`).
pub fn named_after_the_zone(flags flags: Int) -> Bool {
  int.bitwise_and(flags, 0x400) != 0
}

/// Whether a line on the channel shows a chat bubble over the speaker (0x10).
pub fn shows_a_bubble(flags flags: Int) -> Bool {
  int.bitwise_and(flags, 0x10) != 0
}

/// Whether the channel raises no ChatMessage or ChatResult event (0x100).
pub fn raises_no_message(flags flags: Int) -> Bool {
  int.bitwise_and(flags, 0x100) != 0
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
  /// Said to the members of the speaker's group, through the groups service.
  Grouped
  /// Said to the members of the speaker's guild whose view shows the channel.
  Guilded
  /// Said to the members of a custom channel the speaker holds.
  Membership
  /// The client may not send on it; only the server writes it.
  ServerOnly
  /// Not served here, for the reason.
  Gap(reason: String)
}

/// The outcome of a row, by its id; an id with no outcome is an error.
pub fn outcome(row_id row_id: Int) -> Result(Outcome, Nil) {
  case row_id {
    4 | 5 | 8 -> Ok(Local)
    6 | 34 -> Ok(Whispered)
    9 | 10 | 11 -> Ok(Joined(scope: ZoneScope))
    33 -> Ok(Joined(scope: RealmScope))
    1 | 2 | 3 | 20 | 21 | 22 | 23 | 24 | 25 | 26 | 27 | 31 -> Ok(ServerOnly)
    7 -> Ok(Grouped)
    15 | 16 -> Ok(Guilded)
    17 -> Ok(Gap(reason: "a circle's chat is not built"))
    47 -> Ok(Gap(reason: "no community exists"))
    29 | 30 -> Ok(Gap(reason: "no war party exists"))
    19 | 32 ->
      Ok(Gap(reason: "the client may send on it and the server builds none"))
    18 -> Ok(Membership)
    12 | 13 | 14 | 28 ->
      Ok(Gap(
        reason: "the client cannot send on it (flag 0x4 is unset) and the server's join does not make it (flag 0x80 is unset); what flag 0x40 does is not read",
      ))
    43 | 44 | 45 | 46 ->
      Ok(Gap(reason: "no rule picks the language rows a player joins"))
    _ -> Error(Nil)
  }
}

/// The channels the server joins at world entry, in row order.
pub fn joined() -> List(ChannelType) {
  [Zone, ZonePvP, Trade, Nexus]
}

/// What the channels leave undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    chat(
      "The scope of ZonePvP, Trade and Nexus is a guess: the client's code settles no one's, so a line on ZonePvP or Trade reaches every player of the speaker's map run under the same top zone, as a Zone line does, and a line on Nexus reaches every player of the realm, which bezgelor's realm-wide Nexus is the lead for.",
    ),
    chat(
      "Society and Community are held by the client and the server joins no player to one, so a line on either is refused as a channel the player does not hold, until the guild step builds them.",
    ),
    chat(
      "WarParty and WarPartyOfficer are held by the client and the server joins no player to one, so a line on either is refused as a channel the player does not hold, until the war party step builds them.",
    ),
    chat(
      "The language rows ZoneGerman, ZoneFrench, NexusGerman and NexusFrench are joined by no one, because the client's code names no rule that picks a player's language rows, so a line on one is refused as a channel the player does not hold.",
    ),
    chat(
      "LFG, Class and GuildRecruit cannot be sent on by the client (flag 0x4 is unset) and the server's join does not make them (flag 0x80 is unset), so a line on one is refused as a channel the player does not hold; what flag 0x40 does is not read.",
    ),
    chat(
      "Support and Instance are channels the client may send on; the server builds none, so a line on either is refused for lack of permission and logged as unhandled.",
    ),
    chat(
      "A custom channel cannot be invited to, moderated or given a password: the client's invite, kick, pass owner, moderator, mute and password requests (0x1BD, 0x1CD, 0x1CE, 0x1CF and 0x1D0) are logged as unhandled and left unanswered.",
    ),
    chat(
      "ActionEmote cannot be sent on by the client (flag 0x4 is unset) and the server's join does not make it (flag 0x80 is unset), so a line on it is refused as a channel the player does not hold; what flag 0x40 does is not read.",
    ),
    chat(
      "Only a type 9 item link is rewritten for its readers, as a type 8 link carrying the speaker's item record (a whisper and a line on Say, Yell, Emote, Party, Guild, GuildOfficer, Realm or Zone). A link of another type (item id, quest id, article id, navigation point) is told as the speaker sent it, and what a reader's client shows for it is not read.",
    ),
  ]
}

fn chat(missing: String) -> gap.Entry {
  gap.Entry(area: "Chat channels", missing:)
}
