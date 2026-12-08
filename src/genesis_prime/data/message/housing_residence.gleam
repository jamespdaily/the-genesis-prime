import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}

pub type HousingResidence {
  HousingResidence(
    realm: Int,
    residence_id: Int,
    neighbourhood_id: Int,
    owner_character_id: Int,
    community_owner_id: Int,
    residence_type: Int,
    tile: Int,
    name: String,
    property_info_id: Int,
    field_10: Int,
    field_11: Int,
    field_12: Int,
    field_13: Int,
    field_14: Int,
    field_15: Int,
    field_16: Int,
    field_17: Int,
    field_18: Int,
    field_19: Int,
    field_20: Int,
    field_21: BitArray,
    remove: Int,
  )
}

pub fn write(
  writer writer: Writer,
  record _record: HousingResidence,
) -> Writer {
  writer
}

pub fn read(
  _reader: Reader,
) -> Result(#(HousingResidence, Reader), DecodeError) {
  Error(bit_stream.EndOfData)
}
