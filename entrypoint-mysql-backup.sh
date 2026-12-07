#!/bin/bash
set -eo pipefail


if [ -z "${BACKUP_NAME}" ]; then
    echo "Please specify the BACKUP_NAME environment variable."
    exit 1
fi

if [ -z "${DB_SERVER}" ]; then
    echo "Please specify the DB_SERVER environment variable."
    exit 1
fi
if [ -z "${DB_USER}" ]; then
    echo "Please specify the DB_USER environment variable."
    exit 1
fi
if [ -z "${DB_PASS}" ]; then
    echo "Please specify the DB_PASS environment variable."
    exit 1
fi

if [ -z "${BACKUP_PREFIX}" ]; then
    BACKUP_PREFIX="backup"
fi

BACKUP_FILE="${BACKUP_PREFIX}-${BACKUP_NAME}-$(date +%Y%m%d-%H%M).tar"

echo "Dumping to ${BACKUP_FILE}..."

dump_args=()
case "${DB_SKIP_SSL:-false}" in
    true) dump_args+=(--skip-ssl) ;;
    false) ;;
    *) echo "DB_SKIP_SSL must be true or false." >&2; exit 1 ;;
esac
if [ -n "${DB_NAME}" ]; then
    if [[ "${DB_NAME}" == -* ]]; then
        echo "DB_NAME must not start with a hyphen." >&2
        exit 1
    fi
    dump_args+=(--single-transaction --quick --databases "${DB_NAME}")
else
    dump_args+=(--all-databases)
fi

backup_dir="$(mktemp -d)"
trap 'rm -rf -- "${backup_dir}"' EXIT
cd "${backup_dir}"

MYSQL_PWD="${DB_PASS}" mysqldump \
    --host="${DB_SERVER}" \
    --user="${DB_USER}" \
    --result-file="${BACKUP_FILE}" \
    "${dump_args[@]}"

if [ ! -s "${BACKUP_FILE}" ]; then
    echo "Backup file ${BACKUP_FILE} missing or empty. Exiting..."
    exit 1
fi

echo "Compressing to ${BACKUP_FILE}.gz..."
gzip -9 "${BACKUP_FILE}"

echo "Listing backup files..."
ls -lah ./
echo "Saved backup as '${BACKUP_FILE}.gz'"
if [ -n "${S3_BACKUP_BUCKET_NAME}" ]; then
    S3_BACKUP_FILENAME="${BACKUP_FILE}.gz" s3_backup
else
    echo "No S3_BACKUP_BUCKET_NAME specified, skipping upload."
fi

echo "Task complete for bucket ${S3_BACKUP_BUCKET_NAME}."
