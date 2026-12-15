# 04 — MS SQL Performance Diagnostics & Storage Optimization

Two production-derived PowerShell utilities solving real database and storage bottlenecks:

1. **`sql_plan_probe.ps1` (Strictly Read-Only MS SQL Plan-Cache Analyzer):**
   * Queries `sys.dm_exec_query_stats` + `sys.dm_exec_query_plan` by `query_hash`.
   * Parses compiled XML parameters (`ParameterList` via namespace-agnostic XPath) so operators can safely replay the exact parameter-sniffed query with `SET STATISTICS IO, TIME ON`.
   * **Real production outcome:** Pinpointed a query scanning **28 million rows** to return **0 rows** due to RLS/join selectivity, and validated a `CROSS APPLY` rewrite running **~6,000x faster**.

2. **`parallel_image_compress.ps1` (Multi-Worker In-Place Storage Optimizer):**
   * Runs parallel low-priority Windows Scheduled Task workers (`SYSTEM`) across large network shares.
   * Respects EXIF orientation (`0x0112`), resizes down to max `1600px` (`HighQualityBicubic`), re-encodes JPEG at `q80`, and **overwrites file content in place** only when size drops by >15% — **preserving NTFS ACLs, ownership, creation/write timestamps, and exact filenames/paths** expected by ERP software.
   * **Real production outcome:** Reduced **~927,000 product images from 983 GB to 156 GB (−84%)** without breaking ERP references or NTFS permissions.

## Files

* [`sql_plan_probe.ps1`](sql_plan_probe.ps1) — Read-only plan cache & XML parameter extractor for MS SQL Server.
* [`parallel_image_compress.ps1`](parallel_image_compress.ps1) — Sharded multi-worker PowerShell image optimizer.
