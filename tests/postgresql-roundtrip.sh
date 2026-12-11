#!/usr/bin/env bash
set -euo pipefail

major=${1:?Pass the PostgreSQL major}
image=${2:?Pass the backup image}
work=$(mktemp -d)
name="backup-pg-${major}-${work##*.}"
network="$name"
source_db="$name-source"
target_db="$name-target"
backup="$name-backup"

cleanup() {
    docker rm -fv "$backup" "$target_db" "$source_db" >/dev/null 2>&1 || true
    docker network rm "$network" >/dev/null 2>&1 || true
    rm -rf -- "$work"
}
trap cleanup EXIT

for binary in pg_dumpall pg_dump psql; do
    version=$(docker run --rm --entrypoint "$binary" "$image" --version)
    [[ $version == *" $major."* ]]
done
docker network create "$network" >/dev/null
for pair in "$source_db:source_admin" "$target_db:restore_admin"; do
    db=${pair%:*}
    role=${pair#*:}
    # These are isolated fixtures with no published ports.
    docker run --rm --name "$db" --network "$network" \
        -e POSTGRES_USER="$role" -e POSTGRES_PASSWORD=scratch-only \
        "postgres:$major" >/dev/null &
    for ((attempt=0; attempt<60; attempt++)); do
        if docker exec "$db" pg_isready -h 127.0.0.1 -U "$role" -d postgres >/dev/null 2>&1; then
            break
        fi
        sleep 1
    done
    ((attempt < 60))
done

sql() {
    docker exec -i "$1" psql -XAt -v ON_ERROR_STOP=1 -U "$2" -d "$3"
}
sql "$source_db" source_admin postgres <<'SQL'
CREATE ROLE reader;
CREATE DATABASE fixture;
SQL
sql "$source_db" source_admin fixture <<'SQL'
CREATE TABLE example (id int PRIMARY KEY, label text NOT NULL CHECK (length(label) > 0));
CREATE INDEX example_label_idx ON example(label);
INSERT INTO example VALUES (1, 'one'), (2, 'two');
GRANT SELECT ON example TO reader;
SQL

docker run --name "$backup" --network "$network" \
    -e BACKUP_NAME=roundtrip -e POSTGRESQL_SERVER="$source_db" \
    -e POSTGRESQL_USER=source_admin -e POSTGRESQL_PASS=scratch-only "$image"
docker cp "$backup:/home/backupuser/backups/." "$work"
# Different bootstrap role avoids a duplicate source role on strict restore.
gzip -dc "$work"/*.tar.gz | sql "$target_db" restore_admin postgres

snapshot() {
    sql "$1" "$2" fixture <<'SQL'
SELECT * FROM example ORDER BY id;
SELECT indexname FROM pg_indexes WHERE tablename = 'example' ORDER BY indexname;
SELECT conname FROM pg_constraint WHERE conrelid = 'example'::regclass ORDER BY conname;
SELECT tableowner FROM pg_tables WHERE tablename = 'example';
SELECT has_table_privilege('reader', 'example', 'SELECT');
SQL
}
snapshot "$source_db" source_admin > "$work/source"
snapshot "$target_db" restore_admin > "$work/restored"
diff -u "$work/source" "$work/restored"
echo "PostgreSQL $major unmodified backup and restore passed."
