//// Whether a guild's banner is one the client's tables allow
//// (`genesis_prime/character/guild/guild_banner`). Expected values come from these places.
//// - GuildStandardPart: a background icon is type 3 (part 4), a foreground icon type 4
////   (parts 5 and 100) and scan lines type 5 (parts 6 and 167) (`holomark.part_display`).
////   Part 16000 is no row.
//// - DyeColorRamp rows 2, 3 and 4 are colours, and 16000 is none. Colour 0 is what the
////   registrar's window sends for every channel.
//// - `GuildResult`: InvalidStandard is 2.

import genesis_prime/character/guild/guild_banner
import genesis_prime/data/message/guild_result
import genesis_prime/data/message/guild_standard.{
  type GuildStandard, GuildStandard,
}
import genesis_prime/data/message/guild_standard_part.{
  type GuildStandardPart, GuildStandardPart,
}
import genesis_prime/platform/store/store
import gleam/list
import support/character_tables
import tools/owned_test

fn part(id: Int) -> GuildStandardPart {
  GuildStandardPart(part_id: id, color_1: 2, color_2: 3, color_3: 4)
}

/// A banner of one part of each place.
fn banner() -> GuildStandard {
  GuildStandard(
    background_icon: part(4),
    foreground_icon: part(5),
    scan_lines: part(6),
  )
}

pub fn guild_banner_takes_only_parts_of_their_place_and_known_colours_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let checked = fn(standard) { guild_banner.checked(tables:, standard:) }
  let good = banner()

  list.each(
    [
      #("a part of each place", good),
      #("no part at all, and colour 0", store.no_banner),
      #(
        "scan lines with no display",
        GuildStandard(..good, scan_lines: part(167)),
      ),
      #("another foreground", GuildStandard(..good, foreground_icon: part(100))),
    ],
    fn(row) {
      let #(what, standard) = row
      assert checked(standard) == Ok(standard) as what
    },
  )

  let unknown = 16_000
  list.each(
    [
      #(
        "a foreground part as background",
        GuildStandard(..good, background_icon: part(5)),
      ),
      #(
        "a background part as foreground",
        GuildStandard(..good, foreground_icon: part(4)),
      ),
      #(
        "a foreground part as scan lines",
        GuildStandard(..good, scan_lines: part(5)),
      ),
      #(
        "a background that is not there",
        GuildStandard(..good, background_icon: part(unknown)),
      ),
      #(
        "scan lines that are not there",
        GuildStandard(..good, scan_lines: part(unknown)),
      ),
      #(
        "a first colour that is not there",
        GuildStandard(
          ..good,
          background_icon: GuildStandardPart(..part(4), color_1: unknown),
        ),
      ),
      #(
        "a second colour that is not there",
        GuildStandard(
          ..good,
          foreground_icon: GuildStandardPart(..part(5), color_2: unknown),
        ),
      ),
      #(
        "a third colour that is not there",
        GuildStandard(
          ..good,
          scan_lines: GuildStandardPart(..part(6), color_3: unknown),
        ),
      ),
    ],
    fn(row) {
      let #(what, standard) = row
      assert checked(standard) == Error(guild_result.InvalidStandard) as what
    },
  )
}
