//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `duel`: one variant for each message
//// whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/duel_accept.{type DuelAccept}
import genesis_prime/data/message/duel_decline.{type DuelDecline}
import genesis_prime/data/message/duel_forfeit.{type DuelForfeit}
import genesis_prime/data/message/duel_request.{type DuelRequest}

/// A message the feature takes, with what it says.
pub type DuelAsked {
  /// 0x00EC: the client's challenge to a duel; its body is empty, so the
  /// opponent is the player's target.
  DuelRequest(message: DuelRequest)
  /// 0x00E9: the client's no to the challenge made to its player; its body is
  /// empty.
  DuelDecline(message: DuelDecline)
  /// 0x00E8: the client's yes to the challenge made to its player; its body is
  /// empty.
  DuelAccept(message: DuelAccept)
  /// 0x00EA: the client gives up the duel in progress; its body is empty.
  DuelForfeit(message: DuelForfeit)
}
