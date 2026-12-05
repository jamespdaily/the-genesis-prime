//// The health-file rule: the health modules reach the file system only through
//// `simplifile.write`, which runs in the calling process (a raw write on a dirty IO thread),
//// so a blocked file never holds the node's file server. Every other file call goes through
//// the file server, and measured with the file server held, `read_file_info`,
//// `filelib:ensure_path` and `file:rename` blocked while a raw write did not.
////
//// ```
//// a file of the health folder ─▶ a `simplifile` function but `write`, or an Erlang
////                                `file`, `filelib` or `prim_file` function ─▶ a breach
//// ```

import code_rule/source.{type Breach, type SourceFile}

/// The folder the rule judges.
pub const folder = "src/genesis_prime/platform/health/"

/// The Erlang modules whose functions go through the file server.
pub const erlang_modules = ["file", "filelib", "prim_file"]

/// The one `simplifile` function the health modules may use.
pub const allowed = "write"

/// The breaches of one file of the health folder. Not read yet: it finds none.
pub fn breaches(file _file: SourceFile) -> List(Breach) {
  []
}
