#!/bin/bash
set -e

install_mc() {
    if ! command -v mc &> /dev/null; then
        echo "Installing MinIO client..."
        apt-get update && apt-get install -y wget
        wget -q https://dl.min.io/client/mc/release/linux-amd64/mc -O /usr/local/bin/mc
        chmod +x /usr/local/bin/mc
    fi
}

setup_mc_alias() {
    mc alias set myminio http://${MINIO_ENDPOINT} ${MINIO_ACCESS_KEY} ${MINIO_SECRET_KEY}
}

create_backup() {
    TIMESTAMP=$(date +%Y%m%d_%H%M%S)
    BACKUP_FILE="backup_${TIMESTAMP}.dump"
    BACKUP_PATH="/tmp/backups/${BACKUP_FILE}"

    mkdir -p /tmp/backups

    echo "[$(date '+%Y-%m-%d %H:%M:%S')] Creating backup: ${BACKUP_FILE}"

    export PGPASSWORD=${POSTGRES_PASSWORD}
    pg_dump -h ${POSTGRES_HOST} -p ${POSTGRES_PORT} \
        -U ${POSTGRES_USER} -d ${POSTGRES_DB} \
        --format=custom > ${BACKUP_PATH}

    mc cp ${BACKUP_PATH} myminio/${BUCKET_BACKUP_NAME}/${BACKUP_FILE}

    rm ${BACKUP_PATH}

    echo "[$(date '+%Y-%m-%d %H:%M:%S')] Backup completed: ${BACKUP_FILE}"
}

rotate_backups() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] Rotating backups, keeping last ${BACKUP_RETENTION_COUNT}"

    BACKUPS=$(mc ls --json myminio/${BUCKET_BACKUP_NAME}/ \
        | grep '"key"' \
        | sed -n 's/.*"key":"\([^"]*\)".*/\1/p' \
        | grep '^backup_' | sort -r | tail -n +$((${BACKUP_RETENTION_COUNT} + 1)))

    if [ -n "$BACKUPS" ]; then
        echo "$BACKUPS" | while read -r BACKUP_FILE; do
            [ -n "$BACKUP_FILE" ] || continue
            echo "[$(date '+%Y-%m-%d %H:%M:%S')] Removing old backup: ${BACKUP_FILE}"
            mc rm "myminio/${BUCKET_BACKUP_NAME}/${BACKUP_FILE}"
        done
    else
        echo "No backups to rotate"
    fi
}

do_backup() {
    install_mc
    setup_mc_alias
    create_backup
    rotate_backups
}

run_cron() {
    install_mc

    cat > /scripts/backup-cron.sh << EOF
#!/bin/bash
export POSTGRES_HOST=${POSTGRES_HOST}
export POSTGRES_PORT=${POSTGRES_PORT}
export POSTGRES_DB=${POSTGRES_DB}
export POSTGRES_USER=${POSTGRES_USER}
export POSTGRES_PASSWORD=${POSTGRES_PASSWORD}
export MINIO_ENDPOINT=${MINIO_ENDPOINT}
export MINIO_ACCESS_KEY=${MINIO_ACCESS_KEY}
export MINIO_SECRET_KEY=${MINIO_SECRET_KEY}
export BUCKET_BACKUP_NAME=${BUCKET_BACKUP_NAME}
export BACKUP_RETENTION_COUNT=${BACKUP_RETENTION_COUNT}

/scripts/backup-entrypoint.sh backup >> /var/log/backup.log 2>&1
EOF
    chmod +x /scripts/backup-cron.sh

    apt-get update && apt-get install -y cron

    echo "${BACKUP_INTERVAL} root /scripts/backup-cron.sh" > /etc/crontab

    echo "Cron configured with schedule: ${BACKUP_INTERVAL}"
    echo "Backup retention: ${BACKUP_RETENTION_COUNT}"

    cron -f
}

case "${1:-cron}" in
    backup)
        do_backup
        ;;
    cron)
        run_cron
        ;;
    *)
        echo "Usage: $0 {backup|cron}"
        exit 1
        ;;
esac