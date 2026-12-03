//// What a content load read, as the digests a recording's header holds, so a
//// replay of the session loads the same content or refuses.
////
//// ```
//// content.load ─▶ the spawn file's import record (read before and after the rows)
////              ─▶ the rows it read ─▶ their digest
////              ─▶ the route rows it read ─▶ their digest
////              ─▶ the ground it read ─▶ its digest
////              ─▶ put(key, manifest)
//// the sitting ─▶ of(key) ─▶ the game header's content
//// the replay ─▶ loads its own content ─▶ of(key) ─▶ compared with the header's
//// ```
////
//// - **The spawn file** is `spawn.tsv` of the world database as the import tool
////   recorded it in `content_import`: its SHA-256 and row count. A database with
////   no such record has no manifest.
//// - **The rows** are every row of the spawn table as the load's query returned
////   it (the file's rows and the server's own), so a row edited after the import
////   shows.
//// - **The routes** are every row of the `spawn_route` table as the load's query
////   returned it, so a replay over other routes (another speed, mode or spline for
////   a creature) is refused.
//// - **The ground** is the files of the terrain folder the load read.

import genesis_prime/data/table/loader/store.{type Key}
import gleam/list
import gleam/option.{type Option}
import gleam/string

/// What the load read: the spawn file's digest and row count, the digest of
/// the spawn rows, the digest of the route rows, the digest of the ground files.
pub type Manifest {
  Manifest(
    spawn_sha256: String,
    spawn_rows: Int,
    rows_sha256: String,
    routes_sha256: String,
    ground_sha256: String,
  )
}

/// Why a manifest cannot be one.
pub type Invalid {
  /// A digest that is not 64 lower-case hex digits.
  NotASha256(field: String)
  /// A row count below 0.
  NegativeRowCount
}

/// The table name of the manifest in a term.
const table = "content_manifest"

/// Writes the manifest under the key, once: `None` when the database holds no
/// import record of the spawn file.
pub fn put(key key: Key, manifest manifest: Option(Manifest)) -> Nil {
  store.put_content(key:, table:, id: 0, value: manifest)
}

/// The manifest the load put under the key. The load puts the term before the
/// tree starts, so a reader that finds none is a bug and crashes.
pub fn of(key key: Key) -> Option(Manifest) {
  store.content(key:, table:, id: 0)
}

/// Whether the text is a SHA-256 as the server writes it: 64 lower-case hex digits.
pub fn is_sha256(text text: String) -> Bool {
  string.length(text) == 64
  && list.all(string.to_graphemes(text), fn(digit) {
    string.contains("0123456789abcdef", digit)
  })
}

/// Why a manifest is not one, or `Ok` when every digest is a SHA-256 and the row
/// count is not negative.
pub fn check(manifest manifest: Manifest) -> Result(Nil, Invalid) {
  let digests = [
    #("spawn_sha256", manifest.spawn_sha256),
    #("rows_sha256", manifest.rows_sha256),
    #("routes_sha256", manifest.routes_sha256),
    #("ground_sha256", manifest.ground_sha256),
  ]
  case list.find(digests, fn(digest) { !is_sha256(digest.1) }) {
    Ok(#(field, _)) -> Error(NotASha256(field:))
    Error(Nil) ->
      case manifest.spawn_rows < 0 {
        True -> Error(NegativeRowCount)
        False -> Ok(Nil)
      }
  }
}

/// A sentence that says why a manifest is not one.
pub fn describe(invalid invalid: Invalid) -> String {
  case invalid {
    NotASha256(field:) -> field <> " is not a SHA-256: 64 lower-case hex digits"
    NegativeRowCount -> "the spawn row count is below 0: a row count from 0"
  }
}
