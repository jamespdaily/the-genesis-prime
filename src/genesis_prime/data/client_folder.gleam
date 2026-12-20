//// The folder of the client's extracted files, which the server and its tools read, and the
//// home folder the others default under: `GENESIS_CLIENT_FILES_DIR`, else `client-files`
//// under the home folder. The home folder is `GENESIS_HOME`, else `.genesis-prime` under the
//// user's home, else `.genesis-prime` in the working folder.

import envoy

/// The home folder from the two environment variables that name it: `GENESIS_HOME`, else
/// `.genesis-prime` under `HOME`, else `.genesis-prime`.
pub fn home_from(
  genesis_home genesis_home: Result(String, Nil),
  user_home user_home: Result(String, Nil),
) -> String {
  case genesis_home, user_home {
    Ok(home), _ -> home
    Error(Nil), Ok(home) -> home <> "/.genesis-prime"
    Error(Nil), Error(Nil) -> ".genesis-prime"
  }
}

/// The home folder, from the environment.
pub fn home() -> String {
  home_from(
    genesis_home: envoy.get("GENESIS_HOME"),
    user_home: envoy.get("HOME"),
  )
}

/// The folder a variable names, when it is set, else the folder of that name under `home`.
pub fn named_from(
  variable variable: Result(String, Nil),
  else_under home: String,
  name name: String,
) -> String {
  case variable {
    Ok(folder) -> folder
    Error(Nil) -> home <> "/" <> name
  }
}

/// The folder the environment variable names, else the folder of that name under the home
/// folder.
pub fn named(
  variable variable: String,
  else_under_home name: String,
) -> String {
  named_from(variable: envoy.get(variable), else_under: home(), name:)
}

/// The folder of the client's extracted files, among them `en-US.bin`.
pub fn client_files_path() -> String {
  named(variable: "GENESIS_CLIENT_FILES_DIR", else_under_home: "client-files")
}

/// The client's text file `en-US.bin`.
pub fn language_path() -> String {
  client_files_path() <> "/en-US.bin"
}
