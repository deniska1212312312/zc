# Шаг 15.8. Дупликатор `AdvDupe2`, серверные энтити `gtools` и связка с `FPP`

Восстановлена серверная часть аддона строительных инструментов `addons/gtools`: серверное ядро расширенного дупликатора `AdvDupe2` (с нуля по клиентскому и общему коду сборки без привлечения сторонних исходников), полная связка `AdvDupe2` с защитой `FPP` и территориями `n.y.noire`, серверные энтити кодового замка `keypad`, табличек `gb_rp_sign`, рекламных вывесок `gb_rp_sign_big`, спавнера конструкций `gmod_contr_spawner` и регистрация сетевого канала инструмента `weight`.

---

## Что сделано

### 1. Серверная часть `AdvDupe2` (`advdupe2_sv_init.lua`, `sv_clipboard.lua`, `sv_file.lua`)
- **Отправка клиентских и общих скриптов (`AddCSLuaFile`) и инициализация (`autorun/server/advdupe2_sv_init.lua`):**
  - при входе игрока сервер отправляет `autorun/client/advdupe2_cl_init.lua`, `autorun/client/smartsnap.lua`, `advdupe2/file_browser.lua`, `advdupe2/sh_codec.lua`, `advdupe2/sh_codec_legacy.lua`, `advdupe2/cl_file.lua` и `advdupe2/cl_ghost.lua`;
  - регистрируются все 18 сетевых сообщений `AdvDupe2` (`AdvDupe2Notify`, `AdvDupe2_ReceiveFile`, `AdvDupe2_SendGhosts`, `AdvDupe2_AddGhost`, `AdvDupe2_StartGhosting`, `AdvDupe2_RemoveGhosts`, `AdvDupe2_AddFile`, `AdvDupe2_InitProgressBar`, `AdvDupe2_UpdateProgressBar`, `AdvDupe2_RemoveProgressBar`, `AdvDupe2_DrawSelectBox`, `AdvDupe2_RemoveSelectBox`, `AdvDupe2_ResetOffsets`, `AdvDupe2_ReportModel`, `AdvDupe2_ReportClass`, `AdvDupe2_ResetDupeInfo`, `AdvDupe2_SetDupeInfo`, `AdvDupe2_CanAutoSave`) и серверные ConVars лимитов (`AdvDupe2_MaxEntities = 300`, `AdvDupe2_MaxConstraints = 600`, `AdvDupe2_EntitiesPerTick = 5`, `AdvDupe2_PasteInterval = 0.03`, `AdvDupe2_MaxContraptionEntities = 100`, `AdvDupe2_MaxContraptionConstraints = 200`, `AdvDupe2_MinContraptionSpawnDelay = 0.2`, `AdvDupe2_MinContraptionUndoDelay = 10`, `AdvDupe2_MaxContraptionUndoDelay = 60`).
- **Копирование и призраки предпросмотра (`advdupe2/sv_clipboard.lua`):**
  - `AdvDupe2.duplicator.IsCopyable(ent)` отсекает мир, игроков, NPC, объекты карты (`CreatedByMap`, `MapCreationID > 0`), `PermaProps`, `PermaCar`, `DoNotDuplicate` и оружие в руках;
  - `AdvDupe2.duplicator.Copy` и `AdvDupe2.duplicator.AreaCopy` снимают локальные координаты `Pos`/`Angle` и все физические кости `PhysicsObjects[0..n]` относительно опорной точки `HeadEnt.Pos`, очищают таблицы от несериализуемых ссылок `Entity`/`PhysObj` под бинарный кодек `sh_codec.lua` (формат `AD2F` ревизии 5), сохраняют `EntityMods`, `BoneMods`, `Skin`, `Material`, `ModelScale`, `ColGroup`, родительские связи `BuildDupeInfo.DupeParentID` и внутренние соединения `Constraints`, а также не позволяют обычному игроку захватить чужие приваренные пропы;
  - `AdvDupe2.SendGhosts` и `AdvDupe2.SendGhost` отправляют кэш моделей и кости призраков строго в формате `cl_ghost.lua` (`Angle` → `Vector`).
- **Файловый обмен и автосохранение (`advdupe2/sv_file.lua`):**
  - команда `AdvDupe2_SaveFile` кодирует буфер дупликатора через `AdvDupe2.Encode` и передаёт файл клиенту потоком `net.WriteStream` (`AdvDupe2_ReceiveFile`, со страховочным таймером `DownloadGuard` на случай обрыва скачивания);
  - приём `AdvDupe2_ReceiveFile` от клиента читает поток `net.ReadStream` (лимит `2 МБ`), декодирует `AD2F` ревизий 1–5 и наследуемые файлы `AdvDupe 1`, проверяет лимиты предметов/соединений и очищает координаты, масштабы (`0.1..10`) и массы (`1..50000`);
  - поддерживаются команды `AdvDupe2_SetStage`, `AdvDupe2_RemoveAutoSave` и периодическое автосохранение зоны в помещении игрока (`AdvDupe2_CanAutoSave`).

### 2. Связка `AdvDupe2` с защитой `FPP` и территориями `n.y.noire`
- **Антиспам вставки (`FPP.AntiSpam.DuplicatorAllowed`):** каждая постановка дубликата в очередь `AdvDupe2.InitPastingQueue` (и каждый запуск `gmod_contr_spawner`) проходит общий счётчик антиспама дупликатора `FPP` (до 3 вставок подряд, спад `0,5` в секунду).
- **Проверка классов, оружия, моделей и владения (`FPP`):**
  - каждый предмет очереди создаётся через `duplicator.CreateEntityFromTable(ply, entCopy)` (обёрнутый `FPP`), поэтому автоматически применяются список `Spawning1`, запрет спавна оружия `duplicatenoweapons`, запрет размножения классов без функции создания (`spawned_money`, `register_*`, `keypad`, `gb_rp_sign`, `gb_rp_sign_big`, `env_*` доступны при вставке только суперадмину), выдача CPPI-владельца (`CPPISetOwner`) и `FPP.WithDupe` (вставляемые пропы не вызывают ложного превращения в «призраки» обычного антиспама меню Q);
  - дополнительно перед созданием проверяется `FPP.IsBlockedModel` (с отправкой `AdvDupe2_ReportModel` клиенту при отказе и `AdvDupe2_ReportClass` для запрещённых классов).
- **Границы помещений (`Territories`):** игрок без права `propspawn`/суперадмина может вставлять дубликаты только внутри арендованного помещения (`AllowedPropSpawn` и `IsInsideV(worldPos)` для каждого предмета постройки, включая режим `advdupe2_original_origin`).
- **Пошаговая очередь вставки:** создание по `5` предметов за тик с полосой прогресса `AdvDupe2_UpdateProgressBar`, поддержкой `advdupe2_paste_constraints`, `advdupe2_paste_parents`, `advdupe2_paste_disparents`, `advdupe2_paste_unfreeze`, `advdupe2_preserve_freeze`, единой записью `undo.Create("AdvDupe2")` и автоочисткой при выходе игрока.

### 3. Серверные энтити и инструменты `gtools`
- **Кодовый замок Willox (`entities/keypad/init.lua`):**
  - модель `models/props_lab/keypad.mdl`, хранение настроек `SetData` (`Password`, `Secure`, `KeyGranted`/`KeyDenied`, `Length*`, `InitDelay*`, `Delay*`, `Repeats*`, `Owner`), обновление пароля владельцем по ПКМ инструмента `keypad_willox`;
  - защищённый приём `keypad_command` (проверка дистанции `<= 120` юнитов, кулдаун `0.05 с`, блокировка ввода во время цикла срабатывания), маскировка звёздочками `*` в режиме `Secure`, сброс `ABORT` и импульсы `numpad.Activate` / `numpad.Deactivate` (в полной связке с `fading_doors.lua` и гарантированным отпусканием клавиши при удалении кейпада).
- **Таблички и рекламные панели (`entities/gb_rp_sign/init.lua`, `entities/gb_rp_sign_big/init.lua`):**
  - `gb_rp_sign` (инструмент `ledscreen.lua`) — модель `models/props_c17/frame002a.mdl` (точно под 3D2D-разметку `135×230` с отступом `0.45`), замороженная физика и инициализация NetworkVars (`Text`, `Type`, `Font`);
  - `gb_rp_sign_big` (инструмент `shopscreen.lua`) — модель `models/unioncity2/props_street/shopsign16.mdl` (совпадает с 3D2D-разметкой `820×391` автора), замороженная физика и инициализация параметров стиля, шрифтов, обводки и тени.
- **Спавнер конструкций (`entities/gmod_contr_spawner/init.lua`):** серверная энтити для `MakeContraptionSpawner` из `stools/advdupe2.lua` с привязкой клавиш `numpad`, проверкой антиспама/правил `FPP` и автоудалением пачки через `undo_delay`.
- **Инструмент веса (`weapons/gmod_tool/stools/weight.lua`):** добавлена отсутствовавшая регистрация `util.AddNetworkString("WeightSTool_1")`, устраняющая серверную ошибку Lua при попытке задать нулевую массу.

---

## Как проверено

1. Все 7 новых и 1 изменённый файл проверены `luac54 -p` (0 ошибок, UTF-8 без BOM, CRLF, табы).
2. Написан и прогнан автотест `test_step15_8.lua` на Lua 5.4 с реальным серверным стеком `FPP`, `netstream.lua`, бинарным кодеком `sh_codec.lua` (`AD2F v5`), энтити и тулами `gtools`: **94 проверки, 0 ошибок** (в ходе тестирования найдены и устранены 3 тонких крайних случая: порядок `net.ReadStream` перед отправкой `AdvDupe2_InitProgressBar`, страховочный сброс `Downloading` при таймауте потока и сохранение мировых координат после снятия временной заморозки `protectOverride == false`).
3. Повторно прогнаны регрессионные тесты `test_step15_7.lua` (**38/38 OK**), `test_step15_6.lua` (**91/91 OK**), `test_step15_5.lua` (**104/104 OK**) и `test_step15_4.lua` (**105/105 OK**).

---

## Что проверить на живом сервере

1. Арендовать квартиру, поставить несколько пропов, сварить их, скопировать ПКМ инструмента «Adv Дубликатор», сохранить в файл в браузере `AdvDupe2`, очистить пропы, открыть сохранённый файл (двойной клик / `Open`) и вставить ЛКМ — пропы появляются замороженными со сваркой и принадлежат игроку, а за пределами своей квартиры вставка блокируется.
2. Проверить 4 быстрые вставки подряд — 4-я отклоняется антиспамом `FPP`.
3. Поставить проп с `Fading Door` и рядом кодовый замок («Кейпад») на ту же клавишу с паролем и режимом скрытия: при наборе отображаются `*`, неверный пароль горит `ACCESS DENIED`, верный — `ACCESS GRANTED` и открывает `Fading Door`.
4. Проверить установку малой таблички («Таблички») и фасадной вывески («Рекламные панели») в арендованном помещении.
