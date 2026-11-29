//// The parsed game tables of a test VM, saved once on this machine and
//// loaded by the next VM.

import genesis_prime/table/loader/store

/// The folder the saved tables are kept in, outside the repository.
pub fn directory() -> String {
  panic as "the saved table cache is not written yet"
}

/// The digest of the compiled code of the modules a load reaches, starting from
/// `roots` (module names as the VM knows them).
pub fn code_digest(roots roots: List(String)) -> String {
  let _ = roots
  panic as "the saved table cache is not written yet"
}

/// The tables `build` gives, from the file saved under `name` in `directory` when
/// that file was saved for this `key`; otherwise `build` runs and its tables are
/// saved for the next call.
pub fn load(
  name name: String,
  in directory: String,
  key key: List(String),
  build build: fn() -> store.Tables,
) -> store.Tables {
  let _ = #(name, directory, key)
  build()
}
