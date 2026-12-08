import genesis_prime/data/message/bit_stream.{
  type DecodeError, type Reader, type Writer,
}

pub type HousingPlot {
  HousingPlot(
    index: Int,
    plug_item_id: Int,
    plug_facing: Int,
    plot_info_id: Int,
    field_5: BitArray,
    field_6: BitArray,
    upkeep_charges: Int,
    upkeep_time: Int,
    build_state: Int,
    build_stage: Int,
    build_bonus: Int,
    build_start_time: Int,
  )
}

pub fn write(writer writer: Writer, record _record: HousingPlot) -> Writer {
  writer
}

pub fn read(_reader: Reader) -> Result(#(HousingPlot, Reader), DecodeError) {
  Error(bit_stream.EndOfData)
}
