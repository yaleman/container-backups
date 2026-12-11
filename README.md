# container-backup

Backing up things in containers using other containers. Because it's containers all the way down.

## PostgreSQL backup

This'll dump a full PostgreSQL server.

Use the image tag matching the **database server major version** so the dump
can be restored to that same PostgreSQL major:

| PostgreSQL server | Image tag |
| --- | --- |
| 15 | `ghcr.io/yaleman/container-backups-postgresql:pg15` |
| 16 | `ghcr.io/yaleman/container-backups-postgresql:pg16` |

The existing `:latest` tag still uses the distribution's default client.
It is not guaranteed to produce dumps that restore to an older server.
For reproducible deployments, pin the digest of the matching tag.

Env vars:

- POSTGRESQL_SERVER - the hostname

## MySQL / MariaDB backup

Set `BACKUP_NAME`, `DB_SERVER`, `DB_USER`, and `DB_PASS`. The default is
to dump all databases. Set `DB_NAME` to dump one database with
`--single-transaction` and `--quick`. For servers that do not support TLS on
the database connection, set `DB_SKIP_SSL=true`; the default leaves the
client's normal TLS behaviour alone.

## S3 backup

- Backs up a file to S3, in a bucket and optional path. Will automagically rotate out old files.

Environment variables (all S3 settings use the `S3_BACKUP_` prefix):

- `S3_BACKUP_FILENAME` - local file to upload.
- `S3_BACKUP_BUCKET_NAME` - destination bucket.
- `S3_BACKUP_BUCKET_PATH` - optional directory within the bucket.
- `S3_BACKUP_MAX_AGE_DAYS` - expire backups strictly older than this age; default 30.
- `S3_BACKUP_MIN_FILES` - skip cleanup when fewer than this many eligible backup
  files exist remotely; default 7. This is a threshold, **not a minimum survivor
  count**: when the threshold is met, all expired files can be deleted.
- `S3_BACKUP_USE_FILE_PATH` - use the UTC timestamp in the filename when true;
  otherwise use S3 `LastModified` (default).
- `S3_BACKUP_ENDPOINT_URL` - optional S3-compatible endpoint.
- `S3_BACKUP_MULTIPART_MIB` - optional multipart threshold and part size in
  MiB (5–5120). Sends one part at a time when set. Unset uses boto3 defaults.
- `S3_BACKUP_VERIFY_UPLOAD` - check the uploaded object size using S3 HEAD
  before reporting success; default false.
- `S3_BACKUP_CLEANUP_ENABLED` - whether to rotate old backups; default true.
  Set false for an upload-only job.

When enabled, cleanup runs only after the upload succeeds, including the
size check if upload verification is enabled. A failed or unverified upload
leaves old backups untouched. If the destination is full, free space or
increase capacity before retrying; a failed run won't reclaim it automatically.

A successfully uploaded backup counts toward `MIN_FILES` when listed.
Configuration and local-file validation must succeed before either S3 operation
starts. Dump, compression, upload, and cleanup failures all produce unsuccessful
exits.

Only final filenames matching `<prefix>-<name>-YYYYMMDD-HHMM.tar.gz` with valid
UTC dates are eligible in either date mode. Temporary suffixes, unrelated files,
and malformed dates are ignored and do not count toward `MIN_FILES`. Filename
matching does not validate backup contents. Cleanup covers all listing pages
within the configured directory and checks per-object deletion errors.

Offline regression tests (no S3 access or Docker required):

```sh
uv run pytest tests/test_retention_offline.py tests/test_entrypoints.py
```
