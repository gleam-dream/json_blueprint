//// A queue job payload whose shape is fixed at build time.
////
//// Its codec, `jobs/export_job_codec`, is generated from the typed definition
//// in `test/export_job_definition.gleam`: the codec is module functions and
//// literals, so a worker process that receives one copies almost nothing.
//// The generated module refers to these types and mappings by name.

import gleam/option.{type Option}

pub type Format {
  Csv
  Json
  Pdf
}

/// A delivery attempt from 1 to 10; `new_attempt` is the only way to build
/// one, so the generated encoder writes every attempt it is given.
pub opaque type Attempt {
  Attempt(count: Int)
}

pub fn new_attempt(count: Int) -> Result(Attempt, String) {
  case count >= 1 && count <= 10 {
    True -> Ok(Attempt(count))
    False -> Error("an attempt is from 1 to 10")
  }
}

pub fn attempt_count(attempt: Attempt) -> Int {
  attempt.count
}

pub type ExportJob {
  ExportJob(
    customer_id: String,
    format: Format,
    attempt: Attempt,
    recipients: List(String),
    note: Option(String),
  )
}

/// The generated codec decodes the properties as nested pairs, in the order
/// the definition combines them.
pub fn from_fields(
  fields: #(#(#(#(String, Format), Attempt), List(String)), Option(String)),
) -> ExportJob {
  let #(#(#(#(customer_id, format), attempt), recipients), note) = fields
  ExportJob(customer_id:, format:, attempt:, recipients:, note:)
}

pub fn to_fields(
  job: ExportJob,
) -> #(#(#(#(String, Format), Attempt), List(String)), Option(String)) {
  #(#(#(#(job.customer_id, job.format), job.attempt), job.recipients), job.note)
}
