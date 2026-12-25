//// The committed message schema, read once for a run.

import simplifile
import support/database_support
import tools/message_generator
import tools/message_schema.{type Schema}

/// The committed message schema.
pub fn read() -> Schema {
  database_support.once("committed_schema", fn() {
    let assert Ok(text) = simplifile.read(message_generator.schema_path)
      as "the schema file reads"
    let assert Ok(schema) = message_schema.parse(text)
      as "the schema file is a schema"
    schema
  })
}
