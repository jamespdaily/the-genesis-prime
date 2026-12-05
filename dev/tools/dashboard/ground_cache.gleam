//// The cache of the ground pictures: one named process that makes an asset's
//// picture once and keeps it, so a view of the Map page does not read the
//// height files again.
////
//// ```text
//// request process ──PictureOf──►┐
////                               ├─► cache (named, one fill for each listed asset) ──► reply
//// Map page runtime ──About─────►┘        │ make: the height files ─► picture ─► PNG
//// ```
////
//// - An asset's picture is made when it is first asked for, whichever message
////   asks, and kept: the next ask is answered from memory. A failure is kept the
////   same way and answered like a picture, so a folder that cannot be read is
////   read once, not at every view.
//// - An asset outside the zone list the cache started with is refused with
////   `NotServed` and never made, so no ask names a folder of the disk.
//// - Asking is done by name, in the asker's own process: a name no process holds
////   is `CacheUnavailable`, and a cache that does not answer within the asker's
////   deadline is `NoAnswer`. A name that is resolved and then ends loses the
////   message, which the deadline reports, and never crashes the asker.
//// - A restarted cache answers by the same name with an empty memory, and the
////   supervisor that holds it also rebuilds the Map page's runtimes (`dashboard`).

import genesis_prime/platform/service/service
import genesis_prime/root/content/terrain as content_terrain
import gleam/dict.{type Dict}
import gleam/erlang/process.{type Name, type Subject}
import gleam/int
import gleam/list
import gleam/otp/actor
import gleam/otp/supervision
import gleam/result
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
pub fn from_folder(terrain_folder terrain_folder: String) -> Maker {
  let read = content_terrain.folder_reader(terrain_folder)
  fn(asset) {
    use ground <- result.try(
      read(asset, []) |> result.map_error(fn(error) { NotRead(error:) }),
    )
    use picture <- result.try(
      ground_picture.of(ground:) |> result.map_error(fn(why) { NoGround(why:) }),
    )
    png.encode(
      width: picture.width,
      height: picture.height,
      pixels: picture.pixels,
    )
    |> result.map_error(fn(why) { NotWritten(why:) })
    |> result.map(fn(file) {
      Made(
        png: file,
        figures: Figures(
          lowest: picture.lowest,
          highest: picture.highest,
          width: picture.width,
          height: picture.height,
        ),
      )
    })
  }
}

/// What the cache holds: the assets it serves, how it makes a picture, and what
/// it made, whether a picture or a failure.
type State {
  State(
    zones: List(String),
    make: Maker,
    made: Dict(String, Result(Made, Failure)),
  )
}

/// The cache as a child of a supervisor, registered under `name` so that a
/// restarted cache is reached by the same name, with an empty memory.
pub fn supervised(
  settings settings: Settings,
  name name: Name(Message),
) -> supervision.ChildSpecification(Subject(Message)) {
  supervision.worker(fn() {
    actor.new(State(
      zones: settings.zones,
      make: settings.make,
      made: dict.new(),
    ))
    |> actor.on_message(handle)
    |> actor.named(name)
    |> actor.start
  })
  |> supervision.timeout(1000)
}

fn handle(state: State, message: Message) -> actor.Next(State, Message) {
  case message {
    PictureOf(asset:, reply:) -> {
      let #(state, outcome) = fetch(state, asset)
      process.send(reply, result.map(outcome, fn(made) { made.png }))
      actor.continue(state)
    }
    About(asset:, reply:) -> {
      let #(state, outcome) = fetch(state, asset)
      process.send(reply, result.map(outcome, fn(made) { made.figures }))
      actor.continue(state)
    }
  }
}

/// What the cache has of an asset: `NotServed` for one outside its list, the
/// kept picture or failure, or, for the first ask of a listed asset, the one
/// make, kept.
fn fetch(state: State, asset: String) -> #(State, Result(Made, Failure)) {
  case list.contains(state.zones, asset), dict.get(state.made, asset) {
    False, _ -> #(state, Error(NotServed))
    True, Ok(kept) -> #(state, kept)
    True, Error(Nil) -> {
      let made = state.make(asset)
      #(State(..state, made: dict.insert(state.made, asset, made)), made)
    }
  }
}

/// The asset's PNG, or why there is none. Waits at most `deadline_ms`.
pub fn picture_of(
  cache cache: Name(Message),
  asset asset: String,
  deadline_ms deadline_ms: Int,
) -> Result(BitArray, Failure) {
  let reply = process.new_subject()
  case service.send_by_name(name: cache, message: PictureOf(asset:, reply:)) {
    Error(Nil) -> Error(CacheUnavailable)
    Ok(_pid) ->
      case process.receive(reply, within: deadline_ms) {
        Ok(answer) -> answer
        Error(Nil) -> Error(NoAnswer)
      }
  }
}

/// Asks for the asset's figures without waiting: the answer comes to `reply`,
/// at once as `Error(CacheUnavailable)` when no process holds the name.
pub fn about(
  cache cache: Name(Message),
  asset asset: String,
  reply reply: Subject(Result(Figures, Failure)),
) -> Nil {
  case service.send_by_name(name: cache, message: About(asset:, reply:)) {
    Ok(_pid) -> Nil
    Error(Nil) -> process.send(reply, Error(CacheUnavailable))
  }
}

/// The failure in words.
pub fn describe(failure failure: Failure) -> String {
  case failure {
    NotServed -> "this zone is not in the list of zones that have ground"
    NotRead(error:) -> content_terrain.describe_read(error:)
    NoGround(why: ground_picture.NoArea) ->
      "the folder of the zone holds no ground file"
    NoGround(why: ground_picture.NoHeight) ->
      "no place in the ground files of the zone has a height"
    NotWritten(why: png.NoPixels) ->
      "the picture could not be written as a PNG: it has no pixels"
    NotWritten(why: png.WrongPixelCount(expected:, found:)) ->
      "the picture could not be written as a PNG: it holds "
      <> int.to_string(found)
      <> " bytes of pixels, not the "
      <> int.to_string(expected)
      <> " its size needs"
    CacheUnavailable -> "the picture cache is not running"
    NoAnswer -> "no answer from the picture cache in time"
  }
}
