//// What the code rules read from the Gleam project file, and from the build's
//// manifest: the allow-lists under `[tools.code_rules]`, the licences, and the
//// packages the build holds.

import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import tom

/// The strings in the list at `path` in the text of a Gleam project file. A
/// list that is absent is empty, so nothing is allowed.
pub fn strings(
  project_file project_file: String,
  path path: List(String),
) -> List(String) {
  list.map(entries(project_file:, path:), fn(entry) {
    let assert Ok(text) = tom.as_string(entry)
      as { "an entry of " <> string.join(path, ".") <> " is not a string" }
    text
  })
}

/// A package of `manifest.toml`: its name, the build tools it is built with,
/// the name of its OTP application (`otp_app`), which an Erlang package's
/// application file is named after, and the folder it is read from when it is
/// a copy in this project (`path`, a package with `source = "local"`; the
/// manifest gives such a package no `otp_app`, so it is named as the package).
pub type ManifestPackage {
  ManifestPackage(
    name: String,
    build_tools: List(String),
    otp_app: String,
    path: Option(String),
  )
}

/// Every package in the text of `manifest.toml`.
pub fn manifest_packages(manifest: String) -> List(ManifestPackage) {
  let assert Ok(parsed) = tom.parse(manifest) as "the manifest does not parse"
  let assert Ok(packages) = tom.get_array(parsed, ["packages"])
    as "the manifest lists no packages"
  list.map(packages, fn(package) {
    let assert Ok(table) = tom.as_table(package)
      as "a manifest package is not a table"
    let assert Ok(name) = tom.get_string(table, ["name"])
      as "a manifest package has no name"
    let assert Ok(build_tools) = tom.get_array(table, ["build_tools"])
      as "a manifest package has no build tools"
    let path = option.from_result(tom.get_string(table, ["path"]))
    let otp_app = case path {
      Some(_) -> name
      None -> {
        let assert Ok(otp_app) = tom.get_string(table, ["otp_app"])
          as "a manifest package has no otp_app"
        otp_app
      }
    }
    ManifestPackage(
      name:,
      build_tools: list.map(build_tools, fn(tool) {
        let assert Ok(tool) = tom.as_string(tool)
          as "a build tool is not a string"
        tool
      }),
      otp_app:,
      path:,
    )
  })
}

/// The `module` of each `{ module, reason }` table in one list under
/// `[tools.code_rules]`. A list that is absent is empty.
pub fn modules(
  project_file project_file: String,
  key key: String,
) -> List(String) {
  list.map(
    entries(project_file:, path: ["tools", "code_rules", key]),
    fn(entry) {
      let assert Ok(table) = tom.as_table(entry)
        as { "an entry of " <> key <> " is not a table" }
      let assert Ok(module) = tom.get_string(table, ["module"])
        as { "an entry of " <> key <> " has no module" }
      module
    },
  )
}

/// The entries of the list at `path`; a list that is absent is empty.
pub fn entries(
  project_file project_file: String,
  path path: List(String),
) -> List(tom.Toml) {
  let assert Ok(parsed) = tom.parse(project_file)
    as "the project file does not parse"
  case tom.get_array(parsed, path) {
    Ok(entries) -> entries
    Error(tom.NotFound(..)) -> []
    Error(tom.WrongType(..)) ->
      panic as { string.join(path, ".") <> " is not a list" }
  }
}
