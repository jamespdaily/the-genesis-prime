//// A home owner's house: the plug list of the Landscape window (0x0525), the change of the
//// house plot's plug (0x0510) and the messages that tell the client the house. The rules are
//// pure: the character supplies itself and carries out what they give.
////
//// ```
//// 0x0525 ─▶ list_frame: 0x0508 with each listed design
//// 0x0510 ─▶ residence ▶ plot ▶ house plot ▶ operation
////            place:  listed ▶ not standing ▶ player outside ▶ price words ▶ money
////            remove: a house stands ▶ player outside
////        ─▶ a Replacement (plug, the crated decor and the money) or the refusal's code
//// ```
////
//// - `opcode.0x510`: operation 1 places or replaces, 2 removes, 4 pays into a plug. Each of
////   the five contributions starts with its cost row's price; the client leaves the rest, and
////   the 32 bits after the facing, 0. A placement names facing 4, whichever way the house
////   will face; a removal names plug 0, facing 0 and no price.
//// - `0x1404b72b0`: what the client checks before it sends a placement.
//// - A replace or a removal returns every decor of the house plot, and every one inside the
////   house, to the crate (client text 581200).
//// - The house is entered and left by its doors (genesis_prime/character/residence/house_door).
//// - No 0x053B is sent: a build state of 4 on a standing house makes the client refuse every
////   later placement.
//// - A removal gives no money back and leaves the Construction Yard, marked guesses.

import genesis_prime/character/residence/decor
import genesis_prime/character/residence/house_design.{type Design}
import genesis_prime/character/residence/residence_map
import genesis_prime/character/residence/skyplot_plots
import genesis_prime/data/gap
import genesis_prime/data/kind/currency_kind
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/housing_plot.{type HousingPlot, HousingPlot}
import genesis_prime/data/message/housing_plots.{HousingPlots}
import genesis_prime/data/message/housing_plug_update.{type HousingPlugUpdate}
import genesis_prime/data/message/housing_residence.{HousingResidence}
import genesis_prime/data/message/housing_residences.{HousingResidences}
import genesis_prime/data/message/housing_vendor_entry.{HousingVendorEntry}
import genesis_prime/data/message/housing_vendor_list.{HousingVendorList}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{type HeldResidence}
import genesis_prime/shared/creature/static_object.{type Plug}
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The client's HousingResult codes of the refusals (`opcode.0x536`).
const not_for_sale = 33

const too_little_money = 34

pub const cannot_place = 35

/// The vendor list kind of the plugs (`opcode.0x525`).
const plug_list = 0

/// The facing every placement of a house names (`opcode.0x510`).
const placed_facing = 4

/// The house plot's index.
pub const house_plot_index = 0

/// What the client can ask of a house that the server does not do, and what it takes on trust.
pub fn gaps() -> List(gap.Entry) {
  list.map(
    [
      "the change of a house's parts (Remodel) and of a residence's name (Rename): neither is served",
      "the way into and out of a house: that a door moves the player to the table's other place is inferred, since the client gives the two places and no other way in",
      "the way a player faces after a door: the WorldLocation2 row's, a marked guess",
      "a door's report within 2 units of the table's place of its column is taken: a marked guess",
      "a login inside a house where none stands, or below -1050 (bezgelor's value), arrives on the plot: marked guesses",
      "a Holocrypt on a plot goes to the plot's arrival place: a marked guess",
      "whether the client takes the inside of a house, 100 to 273 metres below the plot, for a fall (0x00FC) is not settled",
      "a payment into a plug (operation 4 of 0x0510): refused with HousingResult 35",
      "the plugs of the plots of 1 by 1 and 1 by 2: none is listed or placed",
      "the Remodel button stays grey after a change of plug until the next login: the server sends no 0x053B",
      "a removal gives no money back and leaves the Construction Yard: marked guesses",
      "a vendor list of a kind other than the plugs' is sent empty: a marked guess",
      "the frame a house's decor is reported in: read from the client's map files, and only the Construction Yard's was seen on a real client; a report within 5 units is taken, a marked guess",
    ],
    fn(missing) { gap.Entry(area: "Housing house", missing:) },
  )
}

/// An accepted change of the house plot's plug: the residence it changes, the plug stored after
/// it (none for the Construction Yard), and the decor it crates and the money it takes.
pub type Replacement {
  Replacement(residence: HeldResidence, plug: Option(Int), change: decor.Change)
}

/// The 0x0510 of a player at `place`: the change it makes, or the code of its refusal.
pub fn judge(
  tables tables: table_store.Tables,
  at at: decor.At,
  asked asked: HousingPlugUpdate,
  place place: Place,
) -> Result(Replacement, Int) {
  use residence <- result.try(decor.on_own_plot(
    at:,
    residence_realm: asked.residence_realm,
    residence_id: asked.residence_id,
  ))
  use <- bool.guard(
    when: !list.any(skyplot_plots.plots(tables:), fn(plot) {
      plot.index == house_plot_index && plot.plot_info_id == asked.plot_info_id
    }),
    return: Error(not_for_sale),
  )
  let standing = store.house_plug(residence:)
  let inside =
    decor.inside(tables:, height: start_place.y(place) -. decor.plot_height)
  let crated =
    decor.crated(at.decor, fn(placement) {
      placement.plot_index == house_plot_index
      || decor.inside(tables:, height: placement.position.y)
    })
  let change = decor.Change(..decor.no_change, changed: crated)
  let contributions = [
    asked.contribution_0,
    asked.contribution_1,
    asked.contribution_2,
    asked.contribution_3,
    asked.contribution_4,
  ]
  case asked.operation {
    1 -> {
      use design <- result.try(
        house_design.find(tables:, plug_item_id: asked.plug_item_id)
        |> result.replace_error(not_for_sale),
      )
      use <- bool.guard(
        when: standing == Some(design.plug_item_id)
          || inside
          || asked.plug_facing != placed_facing
          || asked.unused != 0
          || contributions != list.map(design.price_words, contribution),
        return: Error(cannot_place),
      )
      use amounts <- result.map(
        decor.paid(amounts: at.currencies.amounts, price: [
          #(currency_kind.credits_type, int.sum(design.price_words)),
        ])
        |> result.replace_error(too_little_money),
      )
      let currencies =
        decor.changes(before: at.currencies.amounts, after: amounts)
      Replacement(
        residence:,
        plug: Some(design.plug_item_id),
        change: decor.Change(..change, currencies:),
      )
    }
    2 ->
      case
        standing == None
        || inside
        || asked.unused != 0
        || asked.plug_item_id != 0
        || asked.plug_facing != 0
        || contributions != list.repeat(contribution(0), 5)
      {
        True -> Error(cannot_place)
        False -> Ok(Replacement(residence:, plug: None, change:))
      }
    _ -> Error(cannot_place)
  }
}

/// A contribution as the client sends it for a cost of `price`.
fn contribution(price: Int) -> BitArray {
  <<price:size(32)-little, 0:size(128)>>
}

fn frame_of(
  message_id message_id: Int,
  message message: message,
  encode encode: fn(message) -> Result(BitArray, bit_stream.EncodeError),
) -> Frame {
  Frame(message_id:, body: bit_stream.must(message, encode))
}

/// The 0x0508 that answers a 0x0525 of this list kind: the listed designs for the plug list, of
/// which the client reads the plug id alone, and an empty list for any other, a marked guess.
pub fn list_frame(tables tables: table_store.Tables, kind kind: Int) -> Frame {
  let entries = case kind == plug_list {
    True ->
      list.map(house_design.listed(tables:), fn(design) {
        HousingVendorEntry(
          unread_1: 0,
          plug_item_id: design.plug_item_id,
          unread_3: 0,
          unread_4: 0,
        )
      })
    False -> []
  }
  frame_of(
    message_id: housing_vendor_list.message_id,
    message: HousingVendorList(entries:, kind:),
    encode: housing_vendor_list.encode,
  )
}

/// The building that stands on the residence's house plot.
pub fn building(
  tables tables: table_store.Tables,
  residence residence: HeldResidence,
) -> Plug {
  house_design.building(
    tables:,
    design: house_design.standing(tables:, residence:),
  )
}

/// The residence and its plots as the client is told them, at the entry onto the plot and after
/// a saved change of the plug: the 0x04DF, then the 0x04E1.
pub fn frames(
  tables tables: table_store.Tables,
  realm_id realm_id: Int,
  owner owner: Int,
  residence residence: HeldResidence,
) -> List(Frame) {
  [
    residence_frame(tables:, realm_id:, owner:, residence:),
    plots_frame(tables:, realm_id:, residence:),
  ]
}

/// The 0x04DF of an owner's residence: the parts of the house that stands on it, and 0 or empty
/// for what no client reader settles, marked guesses.
fn residence_frame(
  tables tables: table_store.Tables,
  realm_id realm_id: Int,
  owner owner: Int,
  residence residence: HeldResidence,
) -> Frame {
  let parts = house_design.standing(tables:, residence:).parts
  frame_of(
    message_id: housing_residences.message_id,
    message: HousingResidences(residences: [
      HousingResidence(
        realm: realm_id,
        residence_id: residence.residence_id,
        field_3: 0,
        owner_character_id: owner,
        community_owner_id: 0,
        residence_type: residence_map.own_residence_type,
        tile: 0,
        name: "",
        property_info_id: residence.housing_property_info_id,
        residence_info_id: parts.residence_info_id,
        wallpaper_info_id: parts.wallpaper_info_id,
        entryway_decor_info_id: parts.entryway_decor_info_id,
        roof_decor_info_id: parts.roof_decor_info_id,
        door_decor_info_id: parts.door_decor_info_id,
        field_15: 0,
        field_16: 0,
        field_17: 0,
        field_18: 0,
        field_19: 0,
        field_20: 0,
        field_21: <<0:size(512)>>,
        remove: 0,
      ),
    ]),
    encode: housing_residences.encode,
  )
}

/// The 0x04E1 of the residence's plots, the house plot with its standing plug at the property's
/// facing.
fn plots_frame(
  tables tables: table_store.Tables,
  realm_id realm_id: Int,
  residence residence: HeldResidence,
) -> Frame {
  let design = house_design.standing(tables:, residence:)
  let facing = house_design.facing(tables:)
  let plots =
    list.map(skyplot_plots.plots(tables:), fn(plot) {
      case plot.index == house_plot_index {
        True -> house_plot_sent(plot, design, facing)
        False -> plot_sent(plot)
      }
    })
  frame_of(
    message_id: housing_plots.message_id,
    message: HousingPlots(
      realm: realm_id,
      residence_id: residence.residence_id,
      plots:,
    ),
    encode: housing_plots.encode,
  )
}

fn house_plot_sent(
  plot: skyplot_plots.Plot,
  design: Design,
  facing: Int,
) -> HousingPlot {
  HousingPlot(
    ..plot_sent(plot),
    plug_item_id: design.plug_item_id,
    plug_facing: facing,
  )
}

/// A plot as the 0x04E1 record lists it: the tables' index, plug and build, and 0 for what no
/// client reader settles, marked guesses.
fn plot_sent(plot: skyplot_plots.Plot) -> HousingPlot {
  HousingPlot(
    index: plot.index,
    plug_item_id: plot.plug_item_id,
    plug_facing: 0,
    plot_info_id: plot.plot_info_id,
    field_5: <<0:size(160)>>,
    field_6: <<0:size(160)>>,
    upkeep_charges: 0,
    upkeep_time: 0,
    build_state: plot.build_state,
    build_stage: plot.build_stage,
    build_bonus: 0,
    build_start_time: 0,
  )
}
