INSERT INTO roles (name, description)
SELECT *
FROM (
    VALUES
        ('user', 'Обычный пользователь'),
        ('moderator', 'Модератор'),
        ('administrator', 'Администратор')
) v(name, description)
ON CONFLICT DO NOTHING;

INSERT INTO cities (name, country_code)
SELECT unnest(ARRAY[
    'Москва', 'Санкт-Петербург', 'Казань', 'Новосибирск',
    'Екатеринбург', 'Нижний Новгород', 'Сочи',
    'Калининград', 'Владивосток', 'Красноярск'
]), 'RU'
ON CONFLICT DO NOTHING;

INSERT INTO equipment_types (name)
SELECT unnest(ARRAY[
    'Проектор', 'Микрофон', 'Ноутбук', 'Экран', 'Колонки',
    'Доска маркерная', 'Флипчарт', 'Стул', 'Стол',
    'Сцена', 'Освещение', 'Звуковое оборудование'
])
ON CONFLICT DO NOTHING;

INSERT INTO tags (name)
SELECT unnest(ARRAY[
    'бесплатно', 'онлайн', 'офлайн', 'для начинающих',
    'продвинутый', 'с сертификатом', 'практика', 'теория',
    'хакатон', 'конкурс', 'нетворкинг', 'выставка',
    'лекция', 'мастер-класс', 'семинар'
])
ON CONFLICT DO NOTHING;

INSERT INTO event_categories (name)
SELECT unnest(ARRAY[
    'Конференция', 'Мастер-класс', 'Лекция', 'Хакатон',
    'Воркшоп', 'Семинар', 'Митап', 'Выставка',
    'Спортивное мероприятие', 'Культурное мероприятие',
    'Бизнес-завтрак', 'Панельная дискуссия'
])
ON CONFLICT DO NOTHING;

INSERT INTO budget_categories (name)
SELECT unnest(ARRAY[
    'Маркетинг', 'Продакшн', 'Кейтеринг', 'Транспорт',
    'Оборудование', 'Печатная продукция', 'Сувениры',
    'Фото/видеосъемка', 'Страхование', 'Непредвиденные расходы'
])
ON CONFLICT DO NOTHING;