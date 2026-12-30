//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// What the client asks of the feature `flight_purchase`: one variant for each
//// message whose entry in `schema.toml` names the feature.

import genesis_prime/data/message/flight_purchase_request.{
  type FlightPurchaseRequest,
}

/// A message the feature takes, with what it says.
pub type FlightPurchaseAsked {
  /// 0x00FF: the client buys a taxi flight or takes a shuttle: the ids of the
  /// TaxiRoute rows of the route chain from the vendor's node to the
  /// destination in flying order, in the order the client's own cheapest-path
  /// search found them; it carries no price and no node id, so the server
  /// checks the chain and charges its own price.
  FlightPurchaseRequest(message: FlightPurchaseRequest)
}
