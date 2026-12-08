import genesis_prime/data/message/bit_stream.{type DecodeError, type EncodeError}
import genesis_prime/data/message/housing_plot.{type HousingPlot}

pub type HousingPlots {
  HousingPlots(realm: Int, residence_id: Int, plots: List(HousingPlot))
}

pub fn encode(_message: HousingPlots) -> Result(BitArray, EncodeError) {
  Ok(<<>>)
}

pub fn decode(_body: BitArray) -> Result(HousingPlots, DecodeError) {
  Error(bit_stream.EndOfData)
}
