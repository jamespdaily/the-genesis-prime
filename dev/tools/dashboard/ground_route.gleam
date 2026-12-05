//// The answer to a request for an asset's ground picture: the request's own
//// process asks the cache and builds the answer, so `web.handle` stays a pure
//// router.
////
//// - A picture is a 200 `image/png`. A picture that cannot be had (the cache
////   has none, gives no answer within the deadline, or is not running) is a 404
////   with no body, so the answer names no path of this Mac; the log line names
////   the asset and the reason.
//// - Both answers carry the sealed headers (`web.sealed`) and no cookie.

import genesis_prime/platform/step/runtime
import genesis_prime/platform/step/step
import gleam/erlang/process.{type Name}
import gleam/http/response.{type Response}
import tools/dashboard/ground_cache
import tools/dashboard/web

/// The answer for the picture of `asset`: the PNG, or a 404 with no body when
/// the cache has no picture, gives no answer within `deadline_ms` or is not
/// running.
pub fn serve(
  cache cache: Name(ground_cache.Message),
  asset asset: String,
  deadline_ms deadline_ms: Int,
) -> Response(BitArray) {
  case ground_cache.picture_of(cache:, asset:, deadline_ms:) {
    Ok(file) -> web.sealed(web.content("image/png", file))
    Error(failure) -> {
      runtime.log(
        step.LogWarning,
        "the dashboard has no ground picture of "
          <> asset
          <> ": "
          <> ground_cache.describe(failure),
        step.no_one,
      )
      web.sealed(web.not_found())
    }
  }
}
