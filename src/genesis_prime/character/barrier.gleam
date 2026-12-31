//// The character's side of the barrier: what
//// keeps a client intent unsettled until the unit has applied each copy it changed, and what
//// holds the character's own frames while a level is not yet applied. A pure rule over
//// `Barrier`, which `character/character`'s `State` holds.
////
//// ```
//// Forwarded(seq, intent) ─▶ intent_decided(seq, waits, frames)
////     no wait and no Level unapplied ─▶ Release(Settled(seq, frames))        at once
////     else                           ─▶ unsettled until each Wait is Applied, then Settled
//// Level sent ─▶ level_wait = its revision ─▶ every later frame of the character is held
//// Applied(kind, revision) ─▶ revision is at least the wait (the character checked the sender)
////     ─▶ the wait is done; the held frames go out oldest first, then the Settled
//// ```
////
//// - **The unit is the one that applied.** The character keeps the attached unit's address
////   (`character.State.unit`) and drops a message from another before it reaches here.
//// - **An `Applied` at or above a wait's revision ends it**: the unit applies a kind's copies in
////   revision order and never lowers its revision, so a later one says the earlier one was applied.
//// - **A new unit ends every wait.** It is made with the character's revisions, so what was sent to
////   the unit that left is in its start (`reattached`); a late `Applied` of the old unit is dropped
////   by the address, whichever of the two comes first. The `before` frames of a copy the old unit
////   never applied go out with the release, so the client still gets the answer to its request:
////   they ride in the copy, and a copy to a unit that left is lost with them.
//// - **One intent is unsettled at a time**: the link holds the client's next frame until `Settled`.
//// - **Held frames keep their order** and go out before the `Settled` that follows the `Applied`.
//// - **A chat decision is held whole** while a level is unapplied (`own_decision`): its 0x1c2, the line
////   it tells the map and its tells wait together, so the speaker never gets the map's relay of a
////   line before the client's own accept of it. The decisions are decided when the level is
////   applied, after the held frames, in the order the client made them. A decision that runs a
////   command is the exception: the command is run at once, since the host takes a command or the
////   ask it makes only as the last out of a chat line's step and not at an `Applied`, and only
////   its frames are held (`own_frames`).

import genesis_prime/character/chat/chat
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/unit/copy.{
  type Kind, type Revisions, AchievementsKind, BarsKind, BodyKind, GearKind,
  GroupKind, GuildKind, ItemsKind, LevelKind, PathKind, PvpFlagKind, QuestsKind,
  TitleKind, TradeskillsKind,
}
import gleam/list
import gleam/option.{type Option, None, Some}

/// What the character holds for the barrier.
pub type Barrier {
  Barrier(
    /// The last revision sent of each kind.
    sent: Revisions,
    /// The client intent the link waits on, if any.
    unsettled: Option(Unsettled),
    /// The revision of the last `Level` sent, until the unit applies it.
    level_wait: Option(Int),
    /// The frames the character made since that `Level`, oldest first.
    held: List(Frame),
    /// The chat decisions made since that `Level`, oldest first, which the character decides
    /// again when the level is applied.
    held_chat: List(List(chat.Effect)),
  )
}

/// A decided client intent that waits for the unit.
pub type Unsettled {
  Unsettled(seq: Int, waiting: List(Wait), frames: List(Frame))
}

/// The unit's application of one kind at a revision, which an intent waits for, and the frames
/// the copy carried for the unit to write first.
pub type Wait {
  Wait(kind: Kind, revision: Int, before: List(Frame))
}

/// What a step of the barrier lets go: the frames to write now, oldest first, and the `Settled`
/// that follows them when the intent is met.
pub type Release {
  Release(frames: List(Frame), settled: Option(Settled))
}

/// The end of one client intent: its number and the frames after the unit's burst.
pub type Settled {
  Settled(seq: Int, frames: List(Frame))
}

/// The barrier of a character whose unit was made with `revisions`.
pub fn new(revisions revisions: Revisions) -> Barrier {
  Barrier(
    sent: revisions,
    unsettled: option.None,
    level_wait: option.None,
    held: [],
    held_chat: [],
  )
}

/// The next revision of `kind`, which the copy the character is about to send carries. A
/// `LevelKind` revision also holds the character's frames until the unit applies it. Only a
/// `LevelKind` revision sets the level wait; a copy of any other kind holds the client's next
/// frame only through the intent that waits on it (`intent_decided`), and a level wait set
/// earlier still holds frames.
pub fn sent(barrier barrier: Barrier, kind kind: Kind) -> #(Barrier, Int) {
  let revision = copy.revision_of(barrier.sent, kind) + 1
  let sent = copy.with_revision(barrier.sent, kind, revision)
  let level_wait = case kind {
    LevelKind -> Some(revision)
    BarsKind
    | QuestsKind
    | ItemsKind
    | GearKind
    | PathKind
    | TitleKind
    | BodyKind
    | GuildKind
    | TradeskillsKind
    | GroupKind
    | AchievementsKind
    | PvpFlagKind -> barrier.level_wait
  }
  #(Barrier(..barrier, sent:, level_wait:), revision)
}

/// The client intent `seq` is decided: `waits` are the copies it changed and `frames` are the
/// frames it writes after the unit's burst. It settles at once with no wait and no level
/// unapplied; otherwise when the last `Applied` comes.
pub fn intent_decided(
  barrier barrier: Barrier,
  seq seq: Int,
  waits waits: List(Wait),
  frames frames: List(Frame),
) -> #(Barrier, Release) {
  case waits, barrier.level_wait {
    [], None -> #(
      barrier,
      Release(frames: [], settled: Some(Settled(seq:, frames:))),
    )
    _, _ -> #(
      Barrier(
        ..barrier,
        unsettled: Some(Unsettled(seq:, waiting: waits, frames:)),
      ),
      Release(frames: [], settled: None),
    )
  }
}

/// Frames the character writes with no intent behind them: the frames to write now, none
/// while a level is unapplied (they are held until its `Applied`).
pub fn own_frames(
  barrier barrier: Barrier,
  frames frames: List(Frame),
) -> #(Barrier, List(Frame)) {
  case barrier.level_wait {
    None -> #(barrier, frames)
    Some(_) -> #(
      Barrier(..barrier, held: list.append(barrier.held, frames)),
      [],
    )
  }
}

/// A chat decision of the character: the decision to carry out now, none while a level is
/// unapplied (it is held whole until the level's `Applied`), except a decision that runs a
/// command, which is carried out now with its frames held.
pub fn own_decision(
  barrier barrier: Barrier,
  effects effects: List(chat.Effect),
) -> #(Barrier, List(List(chat.Effect))) {
  case barrier.level_wait, runs_a_command(effects:) {
    None, _ | Some(_), True -> #(barrier, [effects])
    Some(_), False -> #(
      Barrier(..barrier, held_chat: list.append(barrier.held_chat, [effects])),
      [],
    )
  }
}

fn runs_a_command(effects effects: List(chat.Effect)) -> Bool {
  list.any(effects, fn(effect) {
    case effect {
      chat.RunCommand(..) -> True
      chat.Send(..)
      | chat.TellSay(..)
      | chat.Tell(..)
      | chat.TellWatched(..)
      | chat.UnknownZone(..)
      | chat.Watch(..)
      | chat.Unwatch(..)
      | chat.JoinGroup(..)
      | chat.LeaveGroup(..)
      | chat.Unhandled(..)
      | chat.SaysToParty(..)
      | chat.SaysToGuild(..)
      | chat.SaysToCustom(..) -> False
    }
  })
}

/// The chat decisions held while a level was unapplied, once none is: they are decided now, after
/// the frames the barrier released, in the order the client made them.
pub fn decisions_released(
  barrier barrier: Barrier,
) -> #(Barrier, List(List(chat.Effect))) {
  case barrier.level_wait {
    Some(_) -> #(barrier, [])
    None -> #(Barrier(..barrier, held_chat: []), barrier.held_chat)
  }
}

/// The attached unit applied `kind` at `revision`.
pub fn applied(
  barrier barrier: Barrier,
  kind kind: Kind,
  revision revision: Int,
) -> #(Barrier, Release) {
  let level_wait = case kind == LevelKind, barrier.level_wait {
    True, Some(waited) if revision >= waited -> None
    True, Some(_) | True, None | False, Some(_) | False, None ->
      barrier.level_wait
  }
  let unsettled =
    option.map(barrier.unsettled, fn(unsettled) {
      Unsettled(
        ..unsettled,
        waiting: list.filter(unsettled.waiting, fn(wait) {
          !{ wait.kind == kind && revision >= wait.revision }
        }),
      )
    })
  released(barrier: Barrier(..barrier, level_wait:, unsettled:), lost: [])
}

/// The map attached a new unit, made with `revisions`: every wait on the unit that left is met
/// by the new unit's start.
pub fn reattached(
  barrier barrier: Barrier,
  revisions revisions: Revisions,
) -> #(Barrier, Release) {
  let lost = case barrier.unsettled {
    Some(unsettled) ->
      list.flat_map(unsettled.waiting, fn(wait) { wait.before })
    None -> []
  }
  released(
    barrier: Barrier(
      ..barrier,
      sent: revisions,
      level_wait: None,
      unsettled: option.map(barrier.unsettled, fn(unsettled) {
        Unsettled(..unsettled, waiting: [])
      }),
    ),
    lost:,
  )
}

/// What the barrier lets go once its waits are as they are: with no level unapplied, the
/// frames held (after the `lost` frames of copies that never reached a unit) and, when the
/// intent waits for nothing, its `Settled`.
fn released(
  barrier barrier: Barrier,
  lost lost: List(Frame),
) -> #(Barrier, Release) {
  case barrier.level_wait {
    Some(_) -> #(barrier, Release(frames: [], settled: None))
    None -> {
      let frames = list.append(lost, barrier.held)
      case barrier.unsettled {
        Some(Unsettled(seq:, waiting: [], frames: after)) -> #(
          Barrier(..barrier, unsettled: None, held: []),
          Release(frames:, settled: Some(Settled(seq:, frames: after))),
        )
        Some(Unsettled(..)) | None -> #(
          Barrier(..barrier, held: []),
          Release(frames:, settled: None),
        )
      }
    }
  }
}
