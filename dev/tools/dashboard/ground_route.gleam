//// The answer to a request for an asset's ground picture: the request's own
//// process asks the cache and builds the answer, so `web.handle` stays a pure
//// router.

import gleam/erlang/process.{type Name}
import gleam/http/response.{type Response}
import tools/dashboard/ground_cache

/// The answer for the picture of `asset`: the PNG, or a 404 with no body when
/// the cache has no picture, gives no answer within `deadline_ms` or is not
/// running.
pub fn serve(
  cache _cache: Name(ground_cache.Message),
  asset _asset: String,
  deadline_ms _deadline_ms: Int,
) -> Response(BitArray) {
  panic as "the answer for a ground picture"
}
