//// The write of the look file: the record goes to a temporary sibling and is renamed onto the
//// file, so a reader never sees a cut file.

import simplifile.{type FileError}

/// Writes `text` as the whole content of `file`.
pub fn write(file _file: String, text _text: String) -> Result(Nil, FileError) {
  Error(simplifile.Unknown("look_file.write is not built yet"))
}
