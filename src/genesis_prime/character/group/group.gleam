//// A character's side of its group (genesis_prime/platform/groups/groups_rule): what its
//// connection holds to write the group frames, and to close them when the service is lost.
////
//// ```
//// enter the world ──▶ Watch(Groups) = Up, tell Present
//// Up ── the watch ends Crashed ──▶ clear the client's view, Down(retry)
//// Down ── the retry timer ──▶ Up, tell Present
//// Up ── the watch ends Stopped ──▶ nothing (the server is stopping)
//// ```
////
//// A map change and a map crash keep all of it; a camp clears it.

import genesis_prime/platform/groups/groups_rule.{type GroupId, type InviteId}
import genesis_prime/platform/step/step.{type TimerId, type WatchId}
import gleam/option.{type Option}

/// The watch on the groups service: open, or lost with the timer that opens a new one.
pub type ServiceWatch {
  Up(watch: WatchId)
  Down(retry: TimerId)
}

/// The invite the client shows: its number and the inviter's name, which the 0x41d that closes
/// it carries.
pub type OpenInvite {
  OpenInvite(invite: InviteId, inviter: String)
}

/// Which of the two tells to another player's connection was sent.
pub type Asking {
  Inviting
  AskingToJoin
}

/// A tell to the connection of the player `name`, under the watch `watch`: a watch that ends
/// shows that no player holds the name.
pub type PeerTell {
  PeerTell(watch: WatchId, name: String, asking: Asking)
}

/// The group the client shows, the invite it shows, the watch on the service and the tells to
/// other connections.
pub type State {
  State(
    service: ServiceWatch,
    group: Option(GroupId),
    invite: Option(OpenInvite),
    told: List(PeerTell),
  )
}
