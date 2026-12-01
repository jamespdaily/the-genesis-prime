//// The refusals of the intent readers and the owners they name: the one
//// vocabulary of `genesis_prime/connection/intent`, which holds the one list that
//// gives each message of the client its owner, and of the intent modules of the
//// link, the unit and the character (`link`, `unit`, `character`).

import genesis_prime/platform/socket/client_refusal.{type Undecoded}
import genesis_prime/platform/socket/frame.{type FrameError}

/// Who takes a message of the client.
pub type Owner {
  /// The link's own: the hello's reply, character select, the request to play,
  /// the carrier of the world's messages and the reports taken and dropped.
  Link
  /// The player's unit: what moves, camps, casts, dashes and chooses.
  Unit
  /// The player's character: chat, quests, items and the vendor.
  Character
  /// Read by the connection's wire before any intent: no intent module takes it.
  Wire
}

/// Why a body is not an intent of the owner asked.
pub type Refusal {
  /// A body the client's own reader would refuse.
  NotDecoded(undecoded: Undecoded)
  /// A message the owner does not take: another owner's, or none the client
  /// sends.
  NotTheOwners(owner: Owner, message_id: Int)
  /// A 0x025C that holds no whole frame.
  CarrierHoldsNoFrame(error: FrameError)
  /// A 0x025C that holds another message than 0x025B.
  CarrierHolds(message_id: Int)
}

/// A sentence that says what the client sent that is refused, for the log.
pub fn describe(refusal refusal: Refusal) -> String {
  case refusal {
    NotDecoded(undecoded:) -> client_refusal.describe_undecoded(undecoded:)
    NotTheOwners(owner:, message_id:) ->
      frame.message_text(message_id:)
      <> " is not a message of the "
      <> case owner {
        Link -> "link"
        Unit -> "unit"
        Character -> "character"
        Wire -> "wire"
      }
    CarrierHoldsNoFrame(error:) ->
      "0x025C holds no whole frame: " <> frame.describe(error)
    CarrierHolds(message_id:) ->
      "0x025C holds " <> frame.message_text(message_id:) <> ", not 0x025B"
  }
}
