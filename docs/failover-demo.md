# Демонстрация автоматического failover (отказоустойчивости)

## 1. Исходное состояние кластера

### 1.1. Статус узлов Patroni

```bash
$ curl -s http://localhost:8008/patroni | jq '.role'
"replica"

$ curl -s http://localhost:8009/patroni | jq '.role'
"primary"
```

`patroni2` — текущий мастер (primary), \
`patroni1` — реплика (replica).

### 1.2. HAProxy статистика

Открываем `http://localhost:7000/stats`:

| Сервер | Статус | Вес |
|--------|--------|-----|
| node1 | UP | 1 |
| node2 | UP (active) | 1 |

HAProxy видит оба узла, трафик идёт на мастер (node2).

### 1.3. Подключение через HAProxy

```bash
$ docker run --rm -it --network m3206_gleymnd_default \
  postgres:16 psql -h haproxy -p 5433 -U postgres -d postgres -c "SELECT inet_server_addr();"
 inet_server_addr
------------------
 192.168.107.4
```

HAProxy направляет на IP мастера (patroni2, IP 192.168.107.4).

---

## 2. Симуляция отказа мастера

Останавливаем текущего мастера:

```bash
$ docker compose stop patroni2
[+] Stopping 1/1
 ✔ Container patroni2  Stopped
```

---

## 3. Процесс переключения (failover)

### 3.1. Логи Patroni (реплика)

```bash
$ docker compose logs -f patroni1
```

**Логи в момент переключения:**

```
2026-05-01 14:00:50,791 INFO: no action. I am (node1), a secondary, and following a leader (node2)
2026-05-01 14:00:58.379 UTC [38] LOG:  replication terminated by primary server
2026-05-01 14:00:58.379 UTC [38] DETAIL:  End of WAL reached on timeline 1 at 0/40001C0.
2026-05-01 14:00:58.381 UTC [38] FATAL:  could not send end-of-streaming message to primary: server closed the connection unexpectedly
		This probably means the server terminated abnormally
		before or while processing the request.
	no COPY in progress
2026-05-01 14:00:58.382 UTC [34] LOG:  invalid record length at 0/40001C0: expected at least 24, got 0
2026-05-01 14:00:58.448 UTC [45] FATAL:  could not connect to the primary server: connection to server at "patroni2" (192.168.107.4), port 5432 failed: Connection refused
		Is the server running on that host and accepting TCP/IP connections?
2026-05-01 14:00:58.448 UTC [34] LOG:  waiting for WAL to become available at 0/40001D8
2026-05-01 14:00:59,452 WARNING: Request failed to node2: GET http://patroni2:8008/patroni (HTTPConnectionPool(host='patroni2', port=8008): Max retries exceeded with url: /patroni (Caused by NewConnectionError('<urllib3.connection.HTTPConnection object at 0xffff8f642490>: Failed to establish a new connection: [Errno 111] Connection refused')))
2026-05-01 14:00:59,461 INFO: promoted self to leader by acquiring session lock
2026-05-01 14:00:59.467 UTC [34] LOG:  received promote request
server promoting
2026-05-01 14:00:59.469 UTC [34] LOG:  redo done at 0/4000148 system usage: CPU: user: 0.05 s, system: 0.04 s, elapsed: 2101.38 s
2026-05-01 14:00:59.469 UTC [34] LOG:  last completed transaction was at log time 2026-05-01 13:24:30.315241+00
2026-05-01 14:00:59.477 UTC [34] LOG:  selected new timeline ID: 2
2026-05-01 14:00:59.596 UTC [34] LOG:  archive recovery complete
2026-05-01 14:00:59.603 UTC [32] LOG:  checkpoint starting: force
2026-05-01 14:00:59.608 UTC [30] LOG:  database system is ready to accept connections
2026-05-01 14:00:59.621 UTC [32] LOG:  checkpoint complete: wrote 2 buffers (0.0%); 0 WAL file(s) added, 0 removed, 0 recycled; write=0.002 s, sync=0.004 s, total=0.018 s; sync files=2, longest=0.003 s, average=0.002 s; distance=0 kB, estimate=14745 kB; lsn=0/4000228, redo lsn=0/40001F0
2026-05-01 14:01:00,516 INFO: no action. I am (node1), the leader with the lock
```

### 3.2. Время переключения

| Событие                                | Время         |
| -------------------------------------- | ------------- |
| Последний успешный heartbeat мастера   | 14:00:50      |
| Обнаружение разрыва репликации         | 14:00:58      |
| Patroni захватил лидерство             | 14:00:59      |
| PostgreSQL готов принимать подключения | 14:00:59      |
| **Общее время недоступности**          | **≈9 секунд** |

---

## 4. Состояние после failover

### 4.1. Статус узлов

Проверяем статусы узлов

```bash
$ curl -s http://localhost:8008/patroni | jq '.role'
"primary"

$ curl -s http://localhost:8009/patroni | jq '.role'
```

### 4.2. HAProxy статистика

Открываем `http://localhost:7000/stats`:

| Сервер | Статус | Вес |
|--------|--------|-----|
| node1 | UP (active) | 1 |
| node2 | DOWN | 1 |

HAProxy автоматически переключил трафик на node1.

### 4.3. Подключение через HAProxy

```bash
$ docker run --rm -it --network m3206_gleymnd_default \
  postgres:16 psql -h haproxy -p 5433 -U postgres -d postgres -c "SELECT inet_server_addr();"
 inet_server_addr
------------------
 192.168.107.5
```

HAProxy теперь направляет на IP нового мастера (patroni1, IP 192.168.107.5).

---

## 5. Проверка работы клиента

```bash
$ docker run --rm -it --network m3206_gleymnd_default \
  postgres:16 psql -h haproxy -p 5433 -U postgres -d ugc_platform -c "SELECT COUNT(*) FROM users;"
 count
-------
   600
```

Клиент продолжает работать с тем же хостом и портом, не зная о переключении.

---

## 6. Восстановление старого мастера

Запускаем обратно остановленный узел:


```bash
docker compose start patroni2
[+] Running 2/2
 ✔ Container etcd      Healthy
 ✔ Container patroni2  Started
```

Через несколько секунд проверяем статус:

```bash
$ curl -s http://localhost:8009/patroni | jq '.role'
"replica"
```

Бывший мастер автоматически подключается как реплика.