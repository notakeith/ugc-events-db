import os
import time
from datetime import datetime, timezone
from prometheus_client import Gauge, start_http_server
from minio import Minio

last_backup_time = Gauge('backup_last_timestamp_seconds', 'Last backup timestamp in seconds')
last_backup_size = Gauge('backup_last_size_bytes', 'Last backup size in bytes')
backup_count = Gauge('backup_total_count', 'Total number of backups in bucket')
backup_age_hours = Gauge('backup_age_hours', 'Age of last backup in hours')

def get_minio_client():
    return Minio(
        os.getenv('MINIO_ENDPOINT', 'minio:9000'),
        access_key=os.getenv('MINIO_ACCESS_KEY', 'minioadmin'),
        secret_key=os.getenv('MINIO_SECRET_KEY', 'minioadmin'),
        secure=False
    )

def get_latest_backup_info():
    client = get_minio_client()
    bucket = os.getenv('BUCKET_BACKUP_NAME', 'postgres-backups')

    try:
        objects = list(client.list_objects(bucket, prefix='backup_'))

        if not objects:
            return None, None, 0

        latest = max(objects, key=lambda obj: obj.last_modified)
        stat = client.stat_object(bucket, latest.object_name)

        return latest.last_modified, stat.size, len(objects)

    except Exception as e:
        print(f"Error getting backup info: {e}")
        return None, None, 0

def main():
    start_http_server(9500)
    print("Backup exporter started on port 9500")

    while True:
        last_modified, size, count = get_latest_backup_info()

        if last_modified:
            timestamp = last_modified.timestamp()
            now = datetime.now(timezone.utc)
            age = (now - last_modified).total_seconds() / 3600

            last_backup_time.set(timestamp)
            last_backup_size.set(size)
            backup_age_hours.set(age)

        backup_count.set(count)

        time.sleep(60)

if __name__ == '__main__':
    main()