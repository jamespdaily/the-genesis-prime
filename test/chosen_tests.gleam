//// The folder one run of several named test files reads its tests from.

/// Why no folder was made: the named file is not there.
pub type Refusal {
  NoSuchFile(name: String)
}

/// The folder of links to `files` (each `test/...gleam`, resolved against
/// `root`), made under `into`; a file that is not there is a `NoSuchFile`
/// naming it.
pub fn directory(
  files _files: List(String),
  root _root: String,
  into _base: String,
) -> Result(String, Refusal) {
  Error(NoSuchFile(name: ""))
}
