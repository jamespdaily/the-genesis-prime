//// The two charts of what the dashboard has seen of the play server in the last
//// hour, drawn as inline SVG from the history.

import lustre/element.{type Element}
import tools/dashboard/history.{type History}

/// The scheduler busy chart, on a fixed 0 to 100 % scale, for the window ending
/// at `now_ms`.
pub fn busy(history history: History, now_ms now_ms: Int) -> Element(message) {
  let _ = #(history, now_ms)
  panic as "load_chart.busy is not built yet"
}

/// The memory and process-count chart, each on its own range, for the window
/// ending at `now_ms`.
pub fn size(history history: History, now_ms now_ms: Int) -> Element(message) {
  let _ = #(history, now_ms)
  panic as "load_chart.size is not built yet"
}
