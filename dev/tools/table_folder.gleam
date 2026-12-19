//// The folders of the client's extracted game tables and ground files, for the tools that
//// read them: `GENESIS_TABLE_DIR`, else `tables` under the home folder; and for the ground
//// files `GENESIS_TERRAIN_DIR`, else `terrain` under the home folder. The client's other
//// files and the home folder are `genesis_prime/data/client_folder`'s.

import genesis_prime/data/client_folder

/// The folder of the client's extracted game tables.
pub fn path() -> String {
  client_folder.named(variable: "GENESIS_TABLE_DIR", else_under_home: "tables")
}

/// The folder of the client's extracted ground files: one folder for each asset, each
/// holding that asset's `.heights` files.
pub fn terrain_path() -> String {
  client_folder.named(
    variable: "GENESIS_TERRAIN_DIR",
    else_under_home: "terrain",
  )
}
