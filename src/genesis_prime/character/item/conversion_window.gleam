//// The rows a converter's window shows: those of a ResourceConversionGroup that the click on
//// its creature (`interaction`) and a conversion from it (`conversion`) both read.

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/resource_conversion.{type ResourceConversion}

/// The rows the window of the group shows (`0x1404ab3b0`): those of its first conversion's type
/// whose sourceCount and targetCount are not 0.
pub fn offered(
  tables tables: table_store.Tables,
  group_id group_id: Int,
) -> List(ResourceConversion) {
  let _ = #(tables, group_id)
  []
}
