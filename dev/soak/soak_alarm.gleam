//// The alarm rule of a soak run (`scripts/workflow/soak/run.sh`): the logs of one run in,
//// the alarms out. Not written yet: `alarms` finds none.

/// What an alarm is about.
pub type Kind {
  ErrorReport
  CrashReport
  UnhandledFrame
  ServerEnded
  BotEndedEarly
  VmCrashDump
  MemoryGrowth
}

/// One alarm: its kind and the words that say what was found.
pub type Alarm {
  Alarm(kind: Kind, text: String)
}

/// The lines of a run's three logs: the server's output, the launcher's events and the
/// resident-memory samples.
pub type Logs {
  Logs(server: List(String), events: List(String), rss: List(String))
}

/// The alarms the logs hold.
pub fn alarms(logs _logs: Logs) -> List(Alarm) {
  [Alarm(kind: ErrorReport, text: "soak_alarm is not written yet")]
}
