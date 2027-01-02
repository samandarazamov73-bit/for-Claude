# Набор ассетов для игр

66 моделей, 15 звуков и 8 текстур из проекта «New York City: The Living Metropolis».

![Каталог](catalogue.png)

## Как использовать

- **Модели:** `.glb`, открываются в Godot, Unity (с пакетом glTFast), Unreal и Blender. Размер в метрах, вверх смотрит ось Y.
- **Цвет:** у машин отдельный материал `paint`, у людей `clothes_top`, `clothes_bottom` и `skin`. Меняйте базовый цвет, и получится новая машина или человек.
- **Анимация:** `walk` и `spin` зациклены, включите повтор в своём движке.
- **`_lod`:** упрощённые версии для дальнего плана.
- **Звуки:** `.ogg`, сделаны синтезом.

## Модели из Meshy

Папка `meshy`: пять машин и четыре человека с ходьбой и бегом. Подробности в `meshy/README.md`.

## Лицензия

- Папки `models`, `sounds` и `textures` созданы для этого проекта. Чужих моделей и записей в них нет.
- `textures_from_ambientcg_cc0` и листья деревьев собраны из материалов ambientCG (CC0): можно использовать свободно, в том числе в платных играх.
- Мосты и One World Trade Center повторяют реальные размеры и положение по открытой карте. Если используете их, укажите: «© OpenStreetMap contributors». Имена и облик реальных зданий могут быть защищены товарными знаками, проверьте это перед продажей игры.

## Модели

| Группа | Файл | Треугольники | Размер, м | Анимация |
|---|---|---|---|---|
| Транспорт | `vehicles/sedan.glb` | 944 | 2.2 × 1.5 × 4.8 |  |
| Транспорт | `vehicles/suv.glb` | 944 | 2.3 × 1.8 × 4.9 |  |
| Транспорт | `vehicles/van.glb` | 948 | 2.4 × 2.6 × 5.9 |  |
| Транспорт | `vehicles/taxi.glb` | 964 | 2.2 × 1.7 × 4.8 |  |
| Транспорт | `vehicles/truck.glb` | 532 | 2.5 × 3.3 × 7.7 |  |
| Транспорт | `vehicles/bus.glb` | 774 | 2.7 × 3.4 × 12.3 |  |
| Транспорт | `vehicles/ambulance.glb` | 978 | 2.5 × 3.0 × 6.0 |  |
| Транспорт | `vehicles/firetruck.glb` | 768 | 2.5 × 3.1 × 10.3 |  |
| Транспорт | `vehicles/concrete_mixer.glb` | 784 | 2.5 × 3.6 × 8.1 |  |
| Транспорт | `vehicles/dump_truck.glb` | 680 | 2.6 × 2.6 × 7.7 |  |
| Транспорт | `vehicles/cyclist.glb` | 590 | 0.6 × 1.9 × 1.7 |  |
| Транспорт | `vehicles/sedan_lod.glb` | 156 | 1.9 × 1.5 × 4.8 |  |
| Транспорт | `vehicles/suv_lod.glb` | 156 | 2.0 × 1.8 × 4.9 |  |
| Транспорт | `vehicles/van_lod.glb` | 156 | 2.1 × 2.6 × 5.9 |  |
| Транспорт | `vehicles/taxi_lod.glb` | 176 | 1.9 × 1.7 × 4.8 |  |
| Корабли и вертолёт | `boats_and_air/ferry_large.glb` | 1716 | 21.2 × 25.0 × 94.0 |  |
| Корабли и вертолёт | `boats_and_air/ferry_small.glb` | 582 | 8.2 × 11.1 × 27.0 |  |
| Корабли и вертолёт | `boats_and_air/cargo_ship.glb` | 2248 | 27.0 × 39.5 × 168.0 |  |
| Корабли и вертолёт | `boats_and_air/tugboat.glb` | 454 | 9.2 × 13.8 × 29.2 |  |
| Корабли и вертолёт | `boats_and_air/barge.glb` | 300 | 15.0 × 7.2 × 62.0 |  |
| Корабли и вертолёт | `boats_and_air/speedboat.glb` | 198 | 2.9 × 2.3 × 9.5 |  |
| Корабли и вертолёт | `boats_and_air/sailboat.glb` | 214 | 3.4 × 16.4 × 12.0 |  |
| Корабли и вертолёт | `boats_and_air/helicopter.glb` | 292 | 10.8 × 3.8 × 12.4 | spin |
| Люди и животные | `people_and_animals/person_a.glb` | 414 | 0.6 × 1.8 × 0.5 | walk |
| Люди и животные | `people_and_animals/person_b.glb` | 450 | 0.6 × 1.8 × 0.4 | walk |
| Люди и животные | `people_and_animals/person_c.glb` | 404 | 0.6 × 1.8 × 0.4 | walk |
| Люди и животные | `people_and_animals/person_d.glb` | 440 | 0.5 × 1.8 × 0.4 | walk |
| Люди и животные | `people_and_animals/construction_worker.glb` | 498 | 0.6 × 1.8 × 0.5 | walk |
| Люди и животные | `people_and_animals/person_sitting.glb` | 260 | 0.6 × 1.3 × 0.7 |  |
| Люди и животные | `people_and_animals/person_lod.glb` | 30 | 0.4 × 1.8 × 0.2 |  |
| Люди и животные | `people_and_animals/dog.glb` | 180 | 0.2 × 0.7 × 1.0 | walk |
| Люди и животные | `people_and_animals/gull.glb` | 40 | 1.5 × 0.2 × 0.4 |  |
| Природа | `nature/tree_a.glb` | 480 | 9.4 × 10.9 × 8.5 |  |
| Природа | `nature/tree_b.glb` | 480 | 9.3 × 10.6 × 8.3 |  |
| Природа | `nature/tree_a_lod.glb` | 96 | 9.0 × 9.9 × 7.8 |  |
| Природа | `nature/tree_b_lod.glb` | 96 | 8.7 × 11.0 × 8.4 |  |
| Природа | `nature/bush.glb` | 40 | 2.0 × 1.6 × 1.9 |  |
| Улица | `street/street_lamp.glb` | 88 | 0.4 × 9.1 × 2.8 |  |
| Улица | `street/traffic_signal.glb` | 220 | 4.7 × 5.9 × 0.6 |  |
| Улица | `street/fire_hydrant.glb` | 132 | 0.4 × 0.7 × 0.3 |  |
| Улица | `street/bench.glb` | 136 | 1.8 × 1.0 × 0.6 |  |
| Улица | `street/litter_bin.glb` | 72 | 0.6 × 0.8 × 0.6 |  |
| Улица | `street/mailbox.glb` | 34 | 0.5 × 1.1 × 0.5 |  |
| Улица | `street/bike_rack.glb` | 1080 | 1.8 × 1.1 × 1.7 |  |
| Улица | `street/drinking_fountain.glb` | 80 | 0.5 × 0.9 × 0.5 |  |
| Улица | `street/bus_stop.glb` | 102 | 5.3 × 3.0 × 1.7 |  |
| Улица | `street/subway_entrance.glb` | 960 | 2.7 × 3.0 × 4.8 |  |
| Улица | `street/food_cart.glb` | 224 | 3.0 × 2.8 × 3.0 |  |
| Улица | `street/flagpole.glb` | 580 | 3.2 × 9.2 × 0.2 |  |
| Улица | `street/billboard.glb` | 48 | 9.0 × 6.5 × 0.7 |  |
| Крыши | `rooftops/water_tank.glb` | 382 | 3.9 × 7.3 × 3.8 |  |
| Крыши | `rooftops/air_conditioner.glb` | 230 | 2.8 × 1.9 × 2.0 |  |
| Крыши | `rooftops/vent.glb` | 64 | 0.8 × 1.4 × 0.8 |  |
| Крыши | `rooftops/duct.glb` | 50 | 2.5 × 2.0 × 5.6 |  |
| Крыши | `rooftops/antenna.glb` | 120 | 2.5 × 16.3 × 2.8 |  |
| Крыши | `rooftops/fire_escape_floor.glb` | 286 | 3.7 × 3.4 × 1.1 |  |
| Стройка | `construction/tower_crane.glb` | 2322 | 5.0 × 71.1 × 63.0 |  |
| Стройка | `construction/excavator.glb` | 74 | 3.0 × 5.1 × 8.9 |  |
| Стройка | `construction/barrier.glb` | 40 | 2.4 × 1.0 × 0.6 |  |
| Стройка | `construction/scaffold.glb` | 82 | 3.1 × 4.2 × 2.5 |  |
| Стройка | `construction/material_stack.glb` | 124 | 5.1 × 1.1 × 4.0 |  |
| Здание и мосты | `landmarks/one_world_trade_center.glb` | 1254 | 82.9 × 541.3 × 82.9 |  |
| Здание и мосты | `landmarks/brooklyn_bridge.glb` | 5628 | 1141.5 × 86.8 × 1194.1 |  |
| Здание и мосты | `landmarks/manhattan_bridge.glb` | 8874 | 803.9 × 110.0 × 1830.3 |  |
| Здание и мосты | `landmarks/williamsburg_bridge.glb` | 6488 | 1924.9 × 110.0 × 801.4 |  |
| Здание и мосты | `landmarks/queensboro_bridge.glb` | 2076 | 1406.6 × 110.0 × 817.4 |  |

Обновить набор: `python nyc_metropolis/tools/export_assets.py <папка out конвейера> game_assets`.
