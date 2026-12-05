//// The cache of the ground pictures: one named process that makes an asset's
//// picture once and keeps it, so a view of the Map page does not read the
//// height files again.

import genesis_prime/root/content/terrain as content_terrain
import gleam/erlang/process.{type Name, type Subject}
import gleam/otp/supervision
import tools/dashboard/ground_picture.{type NoPicture}
import tools/dashboard/png

/// What a person reads a picture's shades against, and the picture's size in
/// pixels.
pub type Figures {
  Figures(lowest: Float, highest: Float, width: Int, height: Int)
}

/// An asset's picture: the PNG file and its figures.
pub type Made {
  Made(png: BitArray, figures: Figures)
}

/// Why an asset has no picture, or why the asker has none.
pub type Failure {
  /// The asset is not in the zone list the cache was started with.
  NotServed
  /// The asset's height files could not be read.
  NotRead(error: content_terrain.ReadError)
  /// The asset's ground has no picture.
  NoGround(why: NoPicture)
  /// The picture could not be written as a PNG.
  NotWritten(why: png.Refusal)
  /// No process holds the cache's name (asker's side).
  CacheUnavailable
  /// The cache gave no answer within the asker's deadline (asker's side).
  NoAnswer
}

/// What the cache is asked: an asset's PNG, or its figures. The reply goes to
/// `reply`.
pub type Message {
  PictureOf(asset: String, reply: Subject(Result(BitArray, Failure)))
  About(asset: String, reply: Subject(Result(Figures, Failure)))
}

/// How an asset's picture is made.
pub type Maker =
  fn(String) -> Result(Made, Failure)

/// The assets the cache serves, and how it makes a picture.
pub type Settings {
  Settings(zones: List(String), make: Maker)
}

/// The maker of the terrain folder: reads the asset's height files, draws the
/// picture and writes the PNG.
pub fn from_folder(terrain_folder _terrain_folder: String) -> Maker {
  fn(_asset) { panic as "the maker of the terrain folder" }
}

/// The cache as a child of a supervisor, registered under `name` so that a
/// restarted cache is reached by the same name, with an empty memory.
pub fn supervised(
  settings _settings: Settings,
  name _name: Name(Message),
) -> supervision.ChildSpecification(Subject(Message)) {
  supervision.worker(fn() { panic as "the cache's start" })
  |> supervision.timeout(1000)
}

/// The asset's PNG, or why there is none. Waits at most `deadline_ms`.
pub fn picture_of(
  cache _cache: Name(Message),
  asset _asset: String,
  deadline_ms _deadline_ms: Int,
) -> Result(BitArray, Failure) {
  panic as "the ask for a picture"
}

/// Asks for the asset's figures without waiting: the answer comes to `reply`,
/// at once as `Error(CacheUnavailable)` when no process holds the name.
pub fn about(
  cache _cache: Name(Message),
  asset _asset: String,
  reply _reply: Subject(Result(Figures, Failure)),
) -> Nil {
  panic as "the ask for figures"
}

/// The failure in words.
pub fn describe(failure _failure: Failure) -> String {
  panic as "the failure in words"
}
