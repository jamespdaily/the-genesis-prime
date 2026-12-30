//// The player's own status in the friends window: the state (available, away, busy or
//// invisible), the automatic replies, the display name, the public note and the two boxes that
//// refuse requests; and the two other switches of the character's flags word, the guild
//// holomark's and the one that ignores duel requests. The client's requests are checked,
//// answered and, but for the duel switch, saved. The pick of the guild or circle on the
//// nameplate is saved here too, and the guild feature checks it and shows it
//// (genesis_prime/character/guild/guild). A pure rule: the
//// character's rule carries the effects out, asks the store for a save and hands the answer
//// back to `saved`. The chat marks the player's lines with the state and answers a whisper with
//// `reply`, and the friend invite rule reads the block.
////
//// ```
//// 0x03A7 ─▶ asked ─▶ 0x03AA at once, and a save when the value to keep changes
//// 0x03B7 ─▶       ─▶ the texts held; a save only while busy
//// 0x039B, 0x03AC, 0x00B8, 0x039E, 0x010C ─▶ a refusal, the answer of an unchanged value, or a save
//// store's answer ─▶ saved ─▶ 0x039C, 0x03AD, 0x00FE, or what puts the old value back
//// 0x0170 ─▶ asked ─▶ held for the play, answered with 0x00FE
//// play ─▶ play_frames ─▶ 0x03A6, and 0x00FE when the flags word is not 0
//// ```
////
//// - The state asked is always the one confirmed, ahead of any save: a client told another asks
////   again every 800 ms (`opcode.0x3a7`, `0x1405e1540`). State 4 is one it was not told yet, so
////   it takes the server's (`0x1405dd5a0.start_state`).
//// - Away is held for the play and never saved, as the client sets it by itself after 5 minutes
////   without input and ends it at the next input (a marked reading of the client's idle timer).
//// - A 0x03B7 is saved only while busy: the client sends its own texts, the defaults when none
////   were typed, before the first change of state of each play (`0x1405df560`).
//// - The bounds are the client's text rules 7, 18 and 20 (`0x1403e0b60.account_rules`), with its
////   results for a refused name (33), reply (37) and note (33) (`0x1405df280`, `0x1405df1b0`).
//// - The flags word holds the block (bit 1), the wish to ignore duel requests (bit 3,
////   `opcode.0x170`) and the guild holomark's four bits
////   (`genesis_prime/shared/guild/holomark`): the other bits are switches the server does not
////   handle, sent as 0 (a marked reading). The client applies none of them itself, so a change
////   is answered with the word.
//// - The duel wish is not saved (a server choice): the client sends its setting again at each
////   load of its interface.
//// - The display name is unique without regard to case (a marked guess).

import genesis_prime/character/friendship/friendship
import genesis_prime/data/gap
import genesis_prime/data/message/account_display_name.{AccountDisplayName}
import genesis_prime/data/message/account_presence.{AccountPresence}
import genesis_prime/data/message/account_privacy_flags.{AccountPrivacyFlags}
import genesis_prime/data/message/account_public_note.{AccountPublicNote}
import genesis_prime/data/message/account_set_auto_replies.{
  type AccountSetAutoReplies,
}
import genesis_prime/data/message/account_set_display_name.{
  type AccountSetDisplayName,
}
import genesis_prime/data/message/account_set_ignore_strangers.{
  type AccountSetIgnoreStrangers,
}
import genesis_prime/data/message/account_set_presence.{type AccountSetPresence}
import genesis_prime/data/message/account_set_public_note.{
  type AccountSetPublicNote,
}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/character_flags.{CharacterFlags}
import genesis_prime/data/message/friendship_presence.{
  type FriendshipPresence, Available, Away, Busy, Invisible, Other,
}
import genesis_prime/data/message/friendship_set_lock.{type FriendshipSetLock}
import genesis_prime/data/message/friendship_status.{FriendshipStatus}
import genesis_prime/data/message/holomark_visibility.{type HolomarkVisibility}
import genesis_prime/data/text_rule
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type LogLevel, LogWarning}
import genesis_prime/platform/store/store.{
  type AccountId, type AccountSocial, type CharacterId, type GuildId,
  type OwnStatus, type SessionEpoch, AccountSocial, OwnStatus,
}
import genesis_prime/shared/guild/holomark
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}

/// The results of 0x03C4 the client's texts give (`lua.FriendshipLib.FriendshipResult`).
const invalid_name = 33

const invalid_reply = 37

const name_taken = 39

/// The client's text rule 7 takes an automatic reply of 1 to 499 units, and rule 20 a public
/// note of 0 to 128 (`0x1403e0b60.account_rules`).
const reply_units = 499

const note_units = 128

/// The client's text rule 18 takes a display name of 3 to 32 letters and digits.
const name_least = 3

const name_most = 32

/// Bit 1 of the character's flags: friend requests are blocked (`opcode.0xfe`).
const requests_blocked_bit = 2

/// Bit 3 of the character's flags: duel requests are ignored (`opcode.0x170`).
const duels_ignored_bit = 8

/// Bit 1 of the account's privacy flags: requests of strangers are ignored (`opcode.0x3a5`).
const strangers_ignored_bit = 2

/// What the player's status leaves to build.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Own status",
      missing: "group, guild and channel lists still show a player who ignores the reader or is invisible, and an invisible player still gets invites to groups, guilds, trades, homes, neighbours and friendships",
    ),
    gap.Entry(
      area: "Own status",
      missing: "a character info answered from the store, as a friend's card at login is and any info of a character that is neither friend nor neighbour, holds the last save of that character, so a player who hides while in the world reads as offline but last online a short time ago",
    ),
    gap.Entry(
      area: "Own status",
      missing: "the stored automatic replies reach no client: each play of the client starts with its default replies and no friendship message can give it the stored ones",
    ),
    gap.Entry(
      area: "Own status",
      missing: "the client's word filter is not applied to the display name, the public note or the automatic replies",
    ),
    gap.Entry(
      area: "Own status",
      missing: "party lines carry no mark of the speaker's state",
    ),
    gap.Entry(
      area: "Own status",
      missing: "no stranger sees the display name, the public note or the box for strangers: the name and the note are shown to account friends and in an invite's list alone, and the box refuses the account friend invites of strangers",
    ),
    gap.Entry(
      area: "Own status",
      missing: "the server's choices, marked guesses: a display name is unique without regard to case, the state busy or invisible is kept over a login, a whisper to a player who ignores the sender fails as one to a player who is not there, with no automatic reply, a friend's whisper does not reach an invisible player either, a friend request from a sender the target ignores is answered as one to an offline player, and a block of friend requests ends no invite already held",
    ),
  ]
}

/// What is stored, as last saved, and what is only of this play.
pub type State {
  State(
    stored: OwnStatus,
    presence: FriendshipPresence,
    away_reply: Option(String),
    busy_reply: Option(String),
    /// The player turned duel requests off (0x170). It is not saved.
    ignores_duels: Bool,
  )
}

/// What the client asked of the player's own status.
pub type Asked {
  /// 0x03A7.
  SetsPresence(message: AccountSetPresence)
  /// 0x03B7.
  SetsReplies(message: AccountSetAutoReplies)
  /// 0x039B.
  SetsDisplayName(message: AccountSetDisplayName)
  /// 0x03AC.
  SetsPublicNote(message: AccountSetPublicNote)
  /// 0x039E.
  SetsIgnoreStrangers(message: AccountSetIgnoreStrangers)
  /// 0x00B8.
  SetsLock(message: FriendshipSetLock)
  /// 0x010C.
  SetsHolomark(message: HolomarkVisibility)
  /// 0x0170.
  SetsIgnoreDuels(ignores: Bool)
}

/// A save the rule asks, named by the value it changes.
pub type Write {
  WritesPresence(social: AccountSocial)
  WritesDisplayName(social: AccountSocial)
  WritesPublicNote(social: AccountSocial)
  WritesStrangers(social: AccountSocial)
  WritesBlock(blocked: Bool)
  WritesHolomark(choice: store.HolomarkChoice)
  /// The guild or circle picked for the nameplate.
  WritesNameplate(guild: GuildId)
}

/// What the rule carries out, in order.
pub type Effect {
  Send(frame: Frame)
  Log(level: LogLevel, text: String)
  Save(write: Write)
}

/// The status of a play, from what the store holds.
pub fn loaded(stored stored: OwnStatus) -> State {
  State(
    stored:,
    presence: stored.social.presence,
    away_reply: None,
    busy_reply: stored.social.busy_reply,
    ignores_duels: False,
  )
}

/// What the client's request leaves.
pub fn asked(
  state state: State,
  asked asked: Asked,
  account_id account_id: Int,
) -> #(State, List(Effect)) {
  case asked {
    SetsPresence(message:) ->
      presence_asked(state:, presence: message.presence, account_id:)
    SetsReplies(message:) ->
      replies_asked(state:, away: message.away_reply, busy: message.busy_reply)
    SetsDisplayName(message:) ->
      name_asked(state:, name: message.name, account_id:)
    SetsPublicNote(message:) ->
      note_asked(state:, note: message.note, account_id:)
    SetsIgnoreStrangers(message:) ->
      strangers_asked(state:, ignores: message.ignore_strangers == 1)
    SetsLock(message:) -> lock_asked(state:, blocked: message.blocked == 1)
    SetsHolomark(message:) -> holomark_asked(state:, choice: choice_of(message))
    SetsIgnoreDuels(ignores:) -> {
      let state = State(..state, ignores_duels: ignores)
      #(state, [flags_sent(state:)])
    }
  }
}

/// The state asked is held and confirmed at once; a number the client's Lua does not name is
/// answered with the state held, which state 4 takes, and 5 to 7 are logged.
fn presence_asked(
  state state: State,
  presence presence: FriendshipPresence,
  account_id account_id: Int,
) -> #(State, List(Effect)) {
  case presence {
    Available | Away | Busy | Invisible -> {
      let state = State(..state, presence:)
      #(state, [presence_sent(state:, account_id:), ..kept(state:)])
    }
    Other(number) if number == not_told_yet -> #(state, [
      presence_sent(state:, account_id:),
    ])
    Other(number) -> #(state, [
      Log(
        level: LogWarning,
        text: "the client asked for the presence state "
          <> int.to_string(number)
          <> ", which its own code never sets",
      ),
      presence_sent(state:, account_id:),
    ])
  }
}

/// The state the client holds before the server told it one (`0x1405dd5a0.start_state`).
const not_told_yet = 4

/// The save the state held asks, when the row it makes differs from the stored one: busy keeps
/// its reply, available and invisible drop it, and away is never saved.
fn kept(state state: State) -> List(Effect) {
  let social = state.stored.social
  let wanted = case state.presence {
    Busy ->
      AccountSocial(..social, presence: Busy, busy_reply: state.busy_reply)
    Available | Invisible ->
      AccountSocial(..social, presence: state.presence, busy_reply: None)
    Away | Other(_) -> social
  }
  case wanted == social {
    True -> []
    False -> [Save(write: WritesPresence(social: wanted))]
  }
}

/// Both texts are held for the play, or neither: a text rule 7 refuses is told 37.
fn replies_asked(
  state state: State,
  away away: String,
  busy busy: String,
) -> #(State, List(Effect)) {
  case list.find([away, busy], fn(text) { !reply_fits(text) }) {
    Ok(refused) -> #(state, [refused_with(text: refused, result: invalid_reply)])
    Error(Nil) -> {
      let state = State(..state, away_reply: Some(away), busy_reply: Some(busy))
      case state.presence {
        Busy -> #(state, kept(state:))
        Available | Away | Invisible | Other(_) -> #(state, [])
      }
    }
  }
}

fn reply_fits(text: String) -> Bool {
  text_rule.fits(text:, least: 1, most: reply_units, line_breaks_allowed: False)
}

fn name_asked(
  state state: State,
  name name: String,
  account_id account_id: Int,
) -> #(State, List(Effect)) {
  let social = state.stored.social
  let fits =
    text_rule.letters_and_digits_fit(name:, least: name_least, most: name_most)
  case fits, social.display_name == Some(name) {
    False, _ -> #(state, [refused_with(text: name, result: invalid_name)])
    True, True -> #(state, [name_sent(name:, account_id:)])
    True, False -> #(state, [
      Save(write: WritesDisplayName(
        social: AccountSocial(..social, display_name: Some(name)),
      )),
    ])
  }
}

fn note_asked(
  state state: State,
  note note: String,
  account_id account_id: Int,
) -> #(State, List(Effect)) {
  let social = state.stored.social
  let fits =
    text_rule.fits(
      text: note,
      least: 0,
      most: note_units,
      line_breaks_allowed: False,
    )
  case fits, social.public_note == note {
    False, _ -> #(state, [refused_with(text: note, result: invalid_name)])
    True, True -> #(state, [note_sent(note:, account_id:)])
    True, False -> #(state, [
      Save(write: WritesPublicNote(
        social: AccountSocial(..social, public_note: note),
      )),
    ])
  }
}

/// The client holds its own box already (`0x14070e5d0`), so only a save that fails is told.
fn strangers_asked(
  state state: State,
  ignores ignores: Bool,
) -> #(State, List(Effect)) {
  let social = state.stored.social
  use <- bool.guard(
    when: social.ignores_strangers == ignores,
    return: #(state, []),
  )
  #(state, [
    Save(write: WritesStrangers(
      social: AccountSocial(..social, ignores_strangers: ignores),
    )),
  ])
}

fn lock_asked(
  state state: State,
  blocked blocked: Bool,
) -> #(State, List(Effect)) {
  flags_asked(
    state:,
    held: state.stored.friend_requests_blocked == blocked,
    write: WritesBlock(blocked:),
  )
}

/// The client's 0x010C: the four flags it now wants. It sends the message only when they differ
/// from the ones it holds (`0x1403cc480`), and applies none itself.
fn holomark_asked(
  state state: State,
  choice choice: store.HolomarkChoice,
) -> #(State, List(Effect)) {
  flags_asked(
    state:,
    held: state.stored.holomark == choice,
    write: WritesHolomark(choice:),
  )
}

/// A change of a value the flags word carries: one already `held` is answered with the word at
/// once, any other is saved.
fn flags_asked(
  state state: State,
  held held: Bool,
  write write: Write,
) -> #(State, List(Effect)) {
  case held {
    True -> #(state, [flags_sent(state:)])
    False -> #(state, [Save(write:)])
  }
}

fn choice_of(message: HolomarkVisibility) -> store.HolomarkChoice {
  store.HolomarkChoice(
    left_hidden: message.hide_left == 1,
    right_hidden: message.hide_right == 1,
    back_hidden: message.hide_back == 1,
    near: message.near == 1,
  )
}

/// What the store's answer to a save leaves: a saved value is held as stored and told; one that
/// was not saved leaves the stored value, and the client's box is put back where it holds one.
pub fn saved(
  state state: State,
  write write: Write,
  answer answer: store.OwnStatusAnswer,
  account_id account_id: Int,
) -> #(State, List(Effect)) {
  case answer {
    store.OwnStatusSaved -> stored(state:, write:, account_id:)
    store.DisplayNameTaken ->
      case write {
        WritesDisplayName(social: AccountSocial(display_name: Some(name), ..)) -> #(
          state,
          [refused_with(text: name, result: name_taken)],
        )
        WritesDisplayName(..)
        | WritesPresence(..)
        | WritesPublicNote(..)
        | WritesStrangers(..)
        | WritesBlock(..)
        | WritesHolomark(..)
        | WritesNameplate(..) ->
          not_saved(state:, write:, why: "the display name is taken")
      }
    store.OwnStatusNotHeld ->
      not_saved(state:, write:, why: "another login holds the character")
    store.OwnStatusRefused(constraint:) ->
      not_saved(state:, write:, why: "the database refused it: " <> constraint)
  }
}

fn stored(
  state state: State,
  write write: Write,
  account_id account_id: Int,
) -> #(State, List(Effect)) {
  let with = fn(social) {
    State(..state, stored: OwnStatus(..state.stored, social:))
  }
  case write {
    WritesPresence(social:) | WritesStrangers(social:) -> #(with(social), [])
    WritesDisplayName(social:) -> #(with(social), case social.display_name {
      Some(name) -> [name_sent(name:, account_id:)]
      None -> []
    })
    WritesPublicNote(social:) -> #(with(social), [
      note_sent(note: social.public_note, account_id:),
    ])
    WritesBlock(blocked:) ->
      flags_stored(
        state,
        OwnStatus(..state.stored, friend_requests_blocked: blocked),
      )
    WritesHolomark(choice:) ->
      flags_stored(state, OwnStatus(..state.stored, holomark: choice))
    // The guild feature tells the client and the unit.
    WritesNameplate(guild:) -> #(
      State(
        ..state,
        stored: OwnStatus(..state.stored, nameplate_guild: Some(guild)),
      ),
      [],
    )
  }
}

fn not_saved(
  state state: State,
  write write: Write,
  why why: String,
) -> #(State, List(Effect)) {
  let back = case write {
    WritesBlock(..) | WritesHolomark(..) -> [flags_sent(state:)]
    WritesStrangers(..) -> [
      Send(frame: privacy_flags(state.stored.social.ignores_strangers)),
    ]
    WritesPresence(..)
    | WritesDisplayName(..)
    | WritesPublicNote(..)
    | WritesNameplate(..) -> []
  }
  #(state, [
    Log(level: LogWarning, text: "the own status was not saved: " <> why),
    ..back
  ])
}

/// The request that saves `write` for the login that holds the character.
pub fn request(
  write write: Write,
  account_id account_id: AccountId,
  character_id character_id: CharacterId,
  session_epoch session_epoch: SessionEpoch,
) -> store.Request {
  store.OwnStatusWrite(case write {
    WritesPresence(social:)
    | WritesDisplayName(social:)
    | WritesPublicNote(social:)
    | WritesStrangers(social:) ->
      store.SaveAccountSocial(
        account_id:,
        character_id:,
        session_epoch:,
        social:,
      )
    WritesBlock(blocked:) ->
      store.SaveFriendRequestsBlocked(
        account_id:,
        character_id:,
        session_epoch:,
        blocked:,
      )
    WritesHolomark(choice:) ->
      store.SaveHolomarkChoice(
        account_id:,
        character_id:,
        session_epoch:,
        choice:,
      )
    WritesNameplate(guild:) ->
      store.SaveNameplateGuild(
        account_id:,
        character_id:,
        session_epoch:,
        guild:,
      )
  })
}

/// The frames of the player's own status for a play: its 0x03A6, and the flags word when it is
/// not 0, as each play of the client starts it at 0 (`opcode.0xfe.start`).
pub fn play_frames(state state: State) -> List(Frame) {
  let social = state.stored.social
  let status =
    Frame(
      message_id: friendship_status.message_id,
      body: bit_stream.must(
        FriendshipStatus(
          public_note: social.public_note,
          display_name: option.unwrap(social.display_name, ""),
          presence: social.presence,
          ignore_stranger_invites: bit(social.ignores_strangers),
        ),
        friendship_status.encode,
      ),
    )
  case flags_word(state) {
    0 -> [status]
    _ -> [status, flags(state)]
  }
}

/// The text the player answers a whisper with by itself: the reply of the state it holds, when
/// that state is away or busy and a text is held.
pub fn reply(state state: State) -> Option(String) {
  case state.presence {
    Away -> state.away_reply
    Busy -> state.busy_reply
    Available | Invisible | Other(_) -> None
  }
}

/// A yes or no as the 1-bit value a message holds it in.
fn bit(yes: Bool) -> Int {
  use <- bool.guard(when: yes, return: 1)
  0
}

fn presence_sent(state state: State, account_id account_id: Int) -> Effect {
  Send(Frame(
    message_id: account_presence.message_id,
    body: bit_stream.must(
      AccountPresence(account_id:, presence: state.presence),
      account_presence.encode,
    ),
  ))
}

fn name_sent(name name: String, account_id account_id: Int) -> Effect {
  Send(Frame(
    message_id: account_display_name.message_id,
    body: bit_stream.must(
      AccountDisplayName(account_id:, name:),
      account_display_name.encode,
    ),
  ))
}

fn note_sent(note note: String, account_id account_id: Int) -> Effect {
  Send(Frame(
    message_id: account_public_note.message_id,
    body: bit_stream.must(
      AccountPublicNote(account_id:, note:),
      account_public_note.encode,
    ),
  ))
}

/// The character's flags word (`opcode.0xfe`): the block, the duel wish and the holomark's
/// four bits.
fn flags_word(state: State) -> Int {
  bit(state.stored.friend_requests_blocked)
  * requests_blocked_bit
  + bit(state.ignores_duels)
  * duels_ignored_bit
  + holomark.flags(state.stored.holomark)
}

fn flags(state: State) -> Frame {
  Frame(
    message_id: character_flags.message_id,
    body: bit_stream.must(
      CharacterFlags(flags: flags_word(state)),
      character_flags.encode,
    ),
  )
}

fn flags_sent(state state: State) -> Effect {
  Send(frame: flags(state))
}

/// The stored value with a changed flags word, and the word the client is told.
fn flags_stored(state: State, stored: OwnStatus) -> #(State, List(Effect)) {
  let state = State(..state, stored:)
  #(state, [flags_sent(state:)])
}

fn privacy_flags(ignores_strangers: Bool) -> Frame {
  let word = case ignores_strangers {
    True -> strangers_ignored_bit
    False -> 0
  }
  Frame(
    message_id: account_privacy_flags.message_id,
    body: bit_stream.must(
      AccountPrivacyFlags(flags: word),
      account_privacy_flags.encode,
    ),
  )
}

fn refused_with(text text: String, result result: Int) -> Effect {
  Send(frame: friendship.result_frame_of(name: text, result:))
}
