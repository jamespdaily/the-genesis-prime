//// The rows a converter's window shows: those of a ResourceConversionGroup that the click on
//// its creature (`interaction`) and a conversion from it (`conversion`) both read.

import genesis_prime/data/table/id.{
  ResourceConversionGroupId, ResourceConversionId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/resource_conversion.{type ResourceConversion}
import genesis_prime/data/table/resource_conversion_group
import gleam/list

/// The rows the window of the group shows (`Creature2.resourceConversionGroupId`): of those whose
/// sourceCount and targetCount are not 0, the ones of the first's type.
pub fn offered(
  tables tables: table_store.Tables,
  group_id group_id: Int,
) -> List(ResourceConversion) {
  let rows = case
    resource_conversion_group.get(
      tables:,
      id: ResourceConversionGroupId(group_id),
    )
  {
    Error(Nil) -> []
    Ok(group) ->
      list.filter_map(
        [
          group.resource_conversion_id00,
          group.resource_conversion_id01,
          group.resource_conversion_id02,
          group.resource_conversion_id03,
          group.resource_conversion_id04,
          group.resource_conversion_id05,
        ],
        fn(id) {
          resource_conversion.get(tables:, id: ResourceConversionId(id))
        },
      )
      |> list.filter(fn(row) { row.source_count != 0 && row.target_count != 0 })
  }
  case rows {
    [] -> []
    [first, ..] ->
      list.filter(rows, fn(row) {
        row.resource_conversion_type_enum == first.resource_conversion_type_enum
      })
  }
}
