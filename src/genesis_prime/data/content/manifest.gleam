//// What a content load read, as the digests a recording's header holds, so a
//// replay of the session loads the same content or refuses.

import genesis_prime/data/table/loader/store.{type Key}
import gleam/option.{type Option, None}

/// What the load read: the spawn file's digest and row count, the digest of
/// the spawn rows, the digest of the ground files.
pub type Manifest {
  Manifest(
    spawn_sha256: String,
    spawn_rows: Int,
    rows_sha256: String,
    ground_sha256: String,
  )
}

/// Writes the manifest under the key, once.
pub fn put(key _key: Key, manifest _manifest: Option(Manifest)) -> Nil {
  Nil
}

/// The manifest the load put under the key.
pub fn of(key _key: Key) -> Option(Manifest) {
  None
}

/// Whether the text is a SHA-256: 64 lower-case hex digits.
pub fn is_sha256(text _text: String) -> Bool {
  False
}
