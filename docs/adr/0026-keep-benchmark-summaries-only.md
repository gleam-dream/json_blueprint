# Keep benchmark summaries only

<a id="adr-0026"></a>

- **Decision.** Under `docs/benchmarks/` the tree keeps only the summary of each retained capture: every median with its range. Provenance manifests, raw results, audit notes and command output are removed.
- **Supersedes.** The part of [ADR-0010](0010-retain-benchmark-observations-as-non-asserting-evidence.md#adr-0010) that keeps provenance beside the summaries. The rest stands: benchmarks are observations, never gate, and each capture keeps its dated section in [BENCHMARKS.md](../BENCHMARKS.md) with method, environment and limits.
- **Problem.** About 7,500 lines of generated data sat in every checkout and every repository search. No code, test or document reads them, and the files they fingerprint have changed since.
- **Consequences.** The removed files stay in repository history at commit `3346cd6`. A summary can no longer be checked against its raw results without that commit. A later capture adds a section to BENCHMARKS.md and, if a table does not hold every median, its summary.
