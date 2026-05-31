<div align="center">
    <picture>
    <source media="(prefers-color-scheme: dark)" srcset="banner-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="banner-light.svg">
    <img alt="ITMOScript preview" src="banner-light.svg">
    </picture>
</div>

> [English version](README.md)

[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-16-4169E1?logo=postgresql&logoColor=white)](https://www.postgresql.org/)
[![Patroni](https://img.shields.io/badge/Patroni-HA-008000?logoColor=white)](https://patroni.readthedocs.io/)
[![Liquibase](https://img.shields.io/badge/Liquibase-migrations-orange?logo=liquibase&logoColor=white)](https://www.liquibase.org/)
[![Docker](https://img.shields.io/badge/Docker-Compose-2496ED?logo=docker&logoColor=white)](https://docs.docker.com/compose/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

Производственная PostgreSQL-инфраструктура для платформы управления мероприятиями, создаваемыми пользователями. Включает кластер высокой доступности, автоматический failover, версионированные миграции схемы, стек мониторинга и нагрузочное тестирование запросов.

## Обзор

Платформа охватывает полный жизненный цикл мероприятий: от подачи заявки и модерации до продажи билетов, бюджетирования и отзывов. Схема базы данных моделирует 18 сущностей в 7 функциональных доменах.

**Доменная модель:**

| Домен | Таблицы | Описание |
|-------|---------|----------|
| Пользователи и роли | `users`, `roles` | Аккаунты с разграничением доступа (Пользователь / Модератор / Администратор) |
| Площадки | `cities`, `venues`, `venue_halls` | Иерархическая структура локаций вплоть до конкретных залов |
| Оборудование | `equipment_types`, `venue_equipment`, `event_equipment_reservations` | Инвентарь площадки с резервированием без конфликтов по времени |
| Мероприятия | `events`, `event_categories`, `event_status_logs`, `event_files` | Полный жизненный цикл с иммутабельным журналом статусов |
| Контент | `tags`, `event_tags` | Теги для поиска и фильтрации (many-to-many) |
| Финансы | `budget_items`, `budget_categories` | Сметы с плановой и фактической стоимостью |
| Участие | `tickets`, `reviews` | Цифровые билеты (выдан → подтверждён → использован) и отзывы |

Схема спроектирована до 3НФ. Полная ER-модель в [`schema.dbml`](schema.dbml).

## Инфраструктура

```
                    ┌─────────┐
                    │  etcd   │  Распределённый консенсус
                    └────┬────┘
              ┌──────────┼──────────┐
         ┌────▼────┐         ┌────▼────┐
         │patroni1 │ (мастер) │patroni2 │ (реплика)
         │ :5436   │◄────────►│ :5437   │
         └────┬────┘          └────┬────┘
              └──────────┬─────────┘
                    ┌────▼────┐
                    │ HAProxy │ :5433  (чтение/запись)
                    └─────────┘        :7000  (статистика)
```

| Компонент | Назначение | Версия |
|-----------|-----------|--------|
| **PostgreSQL** | СУБД | 16 |
| **Patroni** | Оркестрация HA и автоматический failover | 2.x |
| **etcd** | Распределённый консенсус (DCS) | 3.5.9 |
| **HAProxy** | Маршрутизация соединений | 2.7 |
| **Liquibase** | Версионированные миграции схемы | latest |
| **Prometheus** | Сбор метрик | 2.50.0 |
| **Grafana** | Дашборды | 10.4.2 |
| **MinIO** | Объектное хранилище для `pg_dump` бэкапов | latest |
| **k6** | Нагрузочное тестирование | latest |

## Быстрый старт

```bash
cp .env.example .env
docker compose up -d
```

### Адреса сервисов

| Сервис | Адрес |
|--------|-------|
| PostgreSQL (через HAProxy) | `localhost:5433` |
| Статистика HAProxy | `localhost:7000` |
| Grafana | `localhost:3000` |
| Prometheus | `localhost:9090` |
| Консоль MinIO | `localhost:9001` |

Учётные данные по умолчанию — в `.env.example`.

## Миграции

```
001 — справочники (роли, города, типы оборудования, теги, категории)
002 — пользователи
003 — площадки и залы
004 — мероприятия, бронирование оборудования, файлы, жизненный цикл статусов
005 — билеты и отзывы
006 — статьи бюджета
007 — участники мероприятий
008 — ограничение максимального числа участников
009 — вычисление среднего рейтинга
010 — индексы
011 — партиционирование event_status_logs по времени
012 — материализованные представления (рейтинги, агрегаты выручки)
```

## Ключевые архитектурные решения

**Контроль конфликтов оборудования** — пересекающиеся бронирования одного предмета отклоняются на уровне БД.

**Иммутабельный журнал статусов** — `event_status_logs` фиксирует каждый переход статуса. Строки никогда не обновляются.

**Партиционирование журнала** — по месяцам для стабильной производительности запросов.

**Материализованные представления** — предвычисленные агрегаты для OLAP-запросов.

## Резервное копирование

```bash
docker compose run --rm backup-exporter
```

## Нагрузочное тестирование

```bash
docker compose run --rm k6 run /scripts/k6_script.js
```
