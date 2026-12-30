# linux-motd

[English](README.md) · **2.5.0**

При входе по SSH сразу видно, где заканчивается место, какие службы упали и пора ли обновлять систему. Сводку можно открыть и в локальном терминале.

- **Быстрый вход.** Фоновые службы собирают данные по таймеру. Вход по SSH читает готовую сводку без запросов к сетевым дискам и репозиториям.
- **Ресурсы.** Нагрузка CPU, память, ZRAM, подкачка, свободное место и предупреждения об исчерпании inode.
- **Задержки из-за нехватки ресурсов.** Если ядро поддерживает PSI и сбор включён, MOTD предупреждает о длительном ожидании CPU, памяти или ввода-вывода по среднему за 5 минут.
- **Обновления.** Число пакетов, исправления безопасности, время проверки, расписание и необходимость перезагрузки.
- **Сроки поддержки.** Даты для ОС и предупреждения для серверного ПО, включая PHP, PostgreSQL и .NET.

Системы с Bash и systemd · Linux Mint 21/22/27 (Ubuntu), Ubuntu 22.04+, Debian 12+, CentOS Stream 9, Rocky Linux 9, AlmaLinux 9.

## Установка

```bash
curl -fL https://raw.githubusercontent.com/Maxima-Pridex/linux-motd/main/install.sh -o install.sh
sudo bash install.sh
```

По умолчанию файлы устанавливаются в `/opt/linux-motd`. На Mint, Ubuntu и Debian при отсутствии штатного хука установщик может добавить `99linux-motd` для записи времени проверки APT. Пакеты не устанавливаются.

## Запуск, настройка, обновление и удаление

| Действие | Команда |
|---|---|
| Сводка | `/opt/linux-motd/linux-motd.sh` |
| Настройка | `sudo bash /opt/linux-motd/config.sh` |
| Обновление с сохранением настроек | `sudo bash /opt/linux-motd/install.sh` |
| Удаление с сохранением настроек | `sudo bash /opt/linux-motd/uninstall.sh` |

[Настройка](docs/configuration.ru.md) · [Мониторинг](docs/monitoring.ru.md) · [Совместимость](docs/compatibility.ru.md) · [Диагностика](docs/troubleshooting.ru.md) · [Changelog](CHANGELOG.md) · [MIT](LICENSE)
