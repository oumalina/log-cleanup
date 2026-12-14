# log-cleanup
Shell скрипт для архивации старых файлов в случае заполнения папки на произвольное значение.

## Использование
Запуск программы:
```bash
./linux/cleanup.sh <log_directory> [threshold] [max_size_mb] [backup_directory]
```
По умолчанию задан порог в 70% от 1024 MB. Путь архива $HOME/backup. Указание пути к логам обязательно.

## Сжатие
По умолчанию скрипт использует сжатие GZIP.
Чтобы выбрать сжатие LZMA нужно задать значение 1 переменной LAB1_MAX_COMPRESSION:
```bash
LAB1_MAX_COMPRESSION=1 ./linux/cleanup.sh <log_directory> [threshold] [max_size_mb] [backup_directory]
```
Сжатие LZMA реализовано через xz --format=lzma.

## Тестирование
Предусмотрены автоматизированные тесты, которые создают временное тестовое окружение размером 512 MB.

Запуск набора тестов:
```bash
./linux/test.sh
```
