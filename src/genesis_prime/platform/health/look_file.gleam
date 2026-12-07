//// The write of the look file: the record goes to a fixed temporary sibling of the file and is
//// renamed onto it, so a reader on the host sees the last whole record or the new whole one,
//// never a cut file (a rename replaces the name in one step; measured on the sitting folder's
//// own mount: 400 renames, no cut, short, mixed or missing read, where 400 in-place writes
//// were cut in most reads).
////
//// ```
//// write(file, text) ─▶ simplifile.write(file <> ".tmp", text) ─▶ rename(file <> ".tmp", file)
//// ```
////
//// - The sibling's name is fixed, so a write killed in the middle leaves a file that the next
////   write opens with truncation and replaces, and the folder never holds more than the file
////   and its sibling.
//// - Either call can fail (the folder is gone, a directory is at the sibling's or the file's
////   path): the error is returned, nothing is raised, and `file` is not touched by a failed
////   write of the sibling. A sibling left by a failed rename is replaced by the next write.
//// - It runs in the calling process and starts no process.

import gleam/result
import simplifile.{type FileError}

/// Writes `text` as the whole content of `file`, through the sibling `file <> ".tmp"`.
pub fn write(file file: String, text text: String) -> Result(Nil, FileError) {
  let sibling = file <> ".tmp"
  use Nil <- result.try(simplifile.write(sibling, text))
  simplifile.rename(sibling, file)
}
