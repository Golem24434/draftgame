# draftgame

## Автообновление тестовой игры

На обеих машинах нужны Git, Python 3 и Godot 4. Запустите из корня репозитория и оставьте терминал открытым:

**macOS (Terminal)**

```sh
python3 tools/playtest_sync.py
```

**Windows (PowerShell)**

```powershell
py -3 .\tools\playtest_sync.py
```

Скрипт каждые 10 секунд проверяет `origin/main` и обновляет отдельную временную копию. Достаточно запушить изменения в `main`, чтобы они появились у второго разработчика. Рабочая папка и окно редактора Godot остаются в вашем распоряжении.

- **Enter** или `play` запускает тестовую игру. Только это окно автоматически перезапускается при новом коммите.
- Закройте окно игры или введите `stop`, чтобы получать обновления без запуска игры.
- `quit` или **Ctrl+C** завершает скрипт и закрывает запущенную им игру.

Скрипт ищет Godot в `PATH` и в стандартной папке Steam. Если Godot установлен в другом месте, укажите путь к исполняемому файлу:

```sh
python3 tools/playtest_sync.py --godot "/Applications/Godot.app/Contents/MacOS/Godot"
```

```powershell
py -3 .\tools\playtest_sync.py --godot "C:\Apps\Godot\Godot.exe"
```
