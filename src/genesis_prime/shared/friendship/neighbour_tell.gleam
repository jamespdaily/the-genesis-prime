//// What one character tells another about a neighbour link, by the other's name, with no answer
//// awaited: a one-shot watch on the name, the tell, the end of the watch, in one step
//// (genesis_prime/character/residence/neighbours `Tell`). A tell names the character it is for,
//// since a connection outlives its character: a process that plays another one drops it, and
//// answers an `Invite` with `Refused`. It rides in `friend_tell.Tell`, so it travels the way
//// the friend invites' tells do.
////
//// ```
//// inviter   ── Invite ─────────────────────────▶ invited
//// invited   ── Refused | Accepted | Declined | Expired ──▶ inviter
//// either    ── Removed ────────────────────────▶ the neighbour it evicted
//// ```

import genesis_prime/data/message/neighbour_level.{type NeighbourLevel}
import genesis_prime/platform/store/store

/// The character that tells: its id and its name, which a reply goes to.
pub type Sender {
  Sender(character_id: Int, name: String)
}

/// A tell for the character `to`, from `from`.
pub type Tell {
  Tell(to: Int, from: Sender, news: News)
}

pub type News {
  /// `from` invites the character, whose name is `name`, to be its neighbour.
  Invite(name: String)
  /// The invite ends with this HousingResult code, shown with `name`.
  Refused(code: Int, name: String)
  /// `from` accepted and the store holds the link: `card` is `from` as the character table
  /// keeps it, and `level` what the told character's home gives it.
  Accepted(card: store.CharacterInfo, level: NeighbourLevel)
  /// `from` declined the invite.
  Declined
  /// The invite ran out, or the invited player left with it unanswered.
  Expired
  /// `from` evicted the character.
  Removed
}
