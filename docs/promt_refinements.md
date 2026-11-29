# Доработки сборки по `promt.txt`

Сводка всех 13 игровых механик и исправлений, внесённых по финальному списку `promt.txt`, референсному видео и 8 скриншотам.

## 1. Еда от первого лица, анимация употребления и запрет бега
- В `gamemodes/darkrp/gamemode/modules/hungermod/sv_food.lua` на время приёма пищи с задержкой выставляется сетевая переменная `eating` (`CurTime() + delay`), очищаемая при завершении и при любом прерывании.
- В `gamemodes/darkrp/gamemode/modules/hungermod/sh_init.lua` добавлен общий `SetupMove`-хук `DarkRP.EatingNoSprint` (и очистка `IN_SPEED` в `StartCommand`), запрещающий бег на всё время проигрывания анимации еды.
- В `gamemodes/darkrp/gamemode/client/util.lua` и `gamemodes/darkrp/gamemode/client/holsterwep.lua` при активном `eating` скрывается стандартная `c_arms` viewmodel, включается отрисовка тела игрока от 1-го лица **без наклона или блокировки камеры**, а правая рука плавно поднимает модель еды (`ShowModelR`, например батон хлеба или бутылку) ко рту с анимацией жевания.

## 2. Исправление ошибки шрифта `SF3S3` и краша `MSD.TextWrap`
- В `addons/msd_ui/lua/msd/ui/assets.lua` и `gamemodes/darkrp/gamemode/modules/base/cl_fonts.lua` добавлена ранняя регистрация шрифтов `SF3S1`–`SF3S10` (`No Continue [RUS by Daymarius]`), чтобы уведомления `MQS` и `MRS` не обращались к шрифту до загрузки `gb_rp_sign_big`.
- Функции `MSD.TextWrap` и `CharWrap` в `assets.lua` защищены через `pcall(surface.SetFont, ...)` с откатом на `MSDFont.24` и проверкой числовых размеров текста (`safeTextSize`).

## 3. Радиомаркировки `92-` / `96-`, фонетический алфавит и выход на смену
- В `gamemodes/darkrp/gamemode/modules/police/sh_config.lua` фонетический код `X` приведён к `X-ray` (`Phonetic` и `PhoneticNum` от `Adam` до `Zebra`), добавлены звуковые константы `DarkRP.Police.DispatchSound` и `DarkRP.Police.WantedSound`.
- В `gamemodes/darkrp/gamemode/modules/police/sv_units.lua` префикс участка сменён с `29-` на `92-`, реализована выдача позывных по службе и рангу `MRS` с синхронизацией при повышении/понижении:
  - **NYPD:** кадет/рекрут — `92-REC`, вспомогательная полиция — `92-AUX-1`.., патрульный офицер — `92-Adam`..`92-Zebra`, детектив — `92-Squad`, сержант — `92-Sergeant-1`.., лейтенант — `92-Lieutenant-1`.., капитан и выше — `92-Captain-1`..
  - **FDNY:** парамедики (`TEAM_REF`) — `96-EMS-1`.., пожарные (`TEAM_FIREFIGHTER`) — `96-RESCUE-1`.., капитан ФД — `96-Captain-1`..
- При выходе на смену отправляется уведомление рации (тип `5` с иконкой рации и голубой полосой) и звук: `<Имя Фамилия> <Маркировка> вышел в патруль` для линейных юнитов и `<Имя Фамилия> <Маркировка> активный супервайзер` для супервайзеров.

## 4. Система розыска (`1.1`–`1.3`)
- **Длительность и смена персонажа (`1.3`):** `GM.Config.wantedtime` в `gamemodes/darkrp/gamemode/config.lua` и `sv_wanted.lua` установлен на `900` с (`15` минут). В `gamemodes/darkrp/gamemode/modules/character/sv_init.lua` при попытке сменить персонажа (`mcr_change`) в розыске выводится уведомление: *«Ваш персонаж объявлен в розыск, смена персонажа временно недоступна.»*
- **Радиооповещение, отложенное письмо и авто-розыск (`1.1`):**
  - Офицеры с включённой рацией (`rc_on`) получают HUD-оповещение типа `5` и звуковой сигнал.
  - Через `10` секунд после объявления в розыск на телефон приходит письмо (`sh_english.lua`): *«Добрый день, \<Имя Фамилия\>! Окружная полиция NYC объявила вас в розыск по причине: \<Причина\>. За дальнейшими указаниями обратитесь в полицейский участок.»*
  - Скрытая серия из **более чем 3 убийств** (`4+`) за `10` минут автоматически объявляет игрока в розыск по причине `Убийство`; серия из **более чем 3 нокаутов до потери сознания** (`4+`) за `10` минут — по причине `Нанесение увечий` (`sv_wanted.lua`, `sv_ragdoll.lua`, `keys/shared.lua`, `mlw_base/shared.lua`).
- **Маячок по телефону (`1.2`):** `WantedStatus` обновляется для полиции каждые `3` с **только если у разыскиваемого в инвентаре есть телефон** (`McPhone.HasPhone`); если телефон выброшен или убран, отправляется `WantedStatusClear`.

## 5. Оповещения вызовов `911` (`1.4`)
- В `addons/services/lua/autorun/server/sv_services.lua` сотрудникам соответствующей службы с включённой рацией (`rc_on`) отправляются HUD-оповещения типа `5` со звуком:
  - новый вызов: `Поступил новый вызов 911`;
  - принятие вызова: `<Позывной> принял вызов #<ID> <Причина>`;
  - завершение вызова: `<Позывной> завершил вызов #<ID> <Причина>`.
- Из `addons/services/lua/autorun/client/cl_services.lua` убраны отладочные `print` / `PrintTable`.

## 6. Серийные номера оружия, тяжёлое оружие и склад
- В `gamemodes/darkrp/gamemode/modules/inventory/cl_init.lua` серийный номер в подсказке инвентаря отображается только при наличии действующего `register.id` (спиленный номер `register = false` не выводится).
- В `gamemodes/darkrp/gamemode/modules/inventory/sv_init.lua` при отказе склада принять чужое оружие или тяжёлое/нелегальное оружие с неспиленным номером игроку выводится причина отказа.
- Проверены крафт серийников на оружейном верстаке (включая тяжёлое оружие, `Glock 18C`, `Beretta 93R`, `АПС`), запрет их перерегистрации на другого игрока и поиск в полицейском компьютере только по игрокам онлайн.

## 7. Прострел коробки с дробью и огнетушителя
- В `gamemodes/darkrp/entities/entities/spawned_ammo/init.lua` и `gamemodes/darkrp/gamemode/client/util.lua`:
  - попадание выстрелом/взрывом по коробке дроби (`buckshot`, `buckshot_mag`, `buckshot_row`) вызывает мгновенный взрыв на месте (`Explosion` + `util.BlastDamage`);
  - прострел огнетушителя (`fire_extinguisher.mdl` / `spawned_weapon`) создаёт шипение, тушащий импульс и густое облако белого дыма (`ExtinguisherSmoke`).

## 8. Отображение имён и рангов над головой игрока
- В `gamemodes/darkrp/gamemode/client/hud.lua` у обычных жителей и сотрудников вне смены отображается **только имя** (`Jack`), а у сотрудников PD и FD на смене (без скрытия жетона) — **фамилия** на первой строке и **ранг `MRS`** (`Кадет`, `Офицер полиции`, `Детектив`, `Сержант` и т.д.) прямо под ней независимо от флага `MSD.Config.HUD.ShowGroup`.
- В `addons/mc_ranks/lua/mc_ranks/core/sv_ranks.lua` и `sh_player.lua` активная группа и ранг дублируются в `NWString("MRS_Group")` / `NWInt("MRS_Rank")` и повторно запрашиваются в `InitPostEntity`, чтобы ранги полицейских были видны всем игрокам вне зависимости от PVS, а при выдаче профессии без сохранённого ранга выставляется минимальный ранг профессии (`job.rank[2]`).

## 9. Команды чата `/w`, `/y` и цвет рации в RP-чате
- В `gamemodes/darkrp/gamemode/server/sv_chat.lua` добавлены команды `/w` (`/whisper`) → `(Шепчет) <Имя>: <текст>` и `/y` (`/yell`) → `(Кричит) <Имя>: <текст>`.
- Если игрок с включённой рацией (`rc_on`) пишет в обычный RP-чат, слушатели его радиоканала получают сообщение с префиксом `[Рация] <Маркировка>` и более красным оттенком (`Color(235, 75, 45)`) вместо стандартного оранжевого (`Color(255, 150, 0)`).

## 10. Поза рук за спиной в наручниках
- В `gamemodes/darkrp/gamemode/client/holsterwep.lua` добавлена клиентская постановка костей рук (`CUFFS_BACK_ANGLES` / `CUFFS_FRONT_ANGLES`) под модель `models/weapons/spy/cuffs_wm.mdl` с гарантированным сбросом углов костей в `Angle(0, 0, 0)` после снятия наручников.

## 11. Гильзы на полу при приближении на `B` и упаковка в пакетик
- В `gamemodes/darkrp/gamemode/server/sv_chat.lua` команда `/look` (зажатие `B` / `IN_ZOOM`) передаёт ближайшие точки `MW_CASES` всем игрокам, подписывая их словом `Гильзы` на месте стрельбы.
- В `addons/weapons/lua/weapons/mg_base/init.lua` сбор гильз (`mw_lookupcases`) переведён на шкалу прогресса (`DrawProgressBar`), длительность которой масштабируется от количества гильз (`0.8 + 0.25 * N` с, с бонусом тату `Ловкие руки`), а собранные гильзы упаковываются в зип-пакетики (`models/meth2/meth_ziplock_small.mdl`, `Пакетик (Гильзы ...)`).

## 12. Износ оружия от ударов прикладом и шансы клина
- В `addons/weapons/lua/weapons/mg_base/modules/shared/sh_melee_behaviour.lua` и `addons/weapons/lua/weapons/mlw_base/shared.lua` состояние оружия (`gunstate`) снижается при ударах прикладом и ближнем бое.
- В `addons/weapons/lua/weapons/mg_base/modules/shared/sh_primaryattack_behaviour.lua` выставлены точные пороги заклинивания: при хорошем состоянии (`>= 0.7`) — **0 %**, при «Ранее использованном» (`0.4`–`0.7`) — **10 %**, при «Давно не обслуженном» (`0.2`–`0.4`) — **20 %**, при «Убитом» (`< 0.2`) — **30 %**.

## 13. Лечение у терапевта в больнице
- В `gamemodes/darkrp/gamemode/modules/character/sv_init.lua` татуировка `Марафонец` (`a6`) ограничивает максимальное здоровье до `90 HP` (а `a2` повышает до `110 HP`).
- В `addons/mc_simple_npcs/lua/mcs_npcs/npcs/hospital.lua`, `addons/mc_quests/lua/mqs/core/sh_init.lua` и файлах квестов `heal_all.txt` / `heal_gov.txt`:
  - лечение доступно при **`HP < 70`**;
  - восстанавливает здоровье до **`100 HP`** или до **`90 HP`** при наличии тату `Марафонец`;
  - показывает камеру с видом на госпиталь сверху ровно **`5` секунд**;
  - списывает от **\$80** (при `69 HP`) до **\$150** (при `1 HP`) пропорционально недостающему здоровью.

## 14. Устранение резких рывков оружия `mg_base` вверх/вниз/влево/вправо на хосте
- В `addons/weapons/lua/weapons/mg_base/shared.lua` отключён 100-кратный движковый свей C++ (`SWEP.SwayScale = 0` вместо `100`), исключена повторная отправка `mgbase_anim` владельцу оружия (`net.SendOmit(self:GetOwner())`), убран двойной сброс анимации `Draw` в `SinglePlayer` и изолированы векторы/углы отдачи на экземпляре оружия.
- В `addons/weapons/lua/weapons/mg_base/modules/shared/sh_aim_behaviour.lua` добавлен чисто клиентский расчёт дыхания `SWEP:GetClientBreathingAngle()`, чтобы клиент не дёргал ствол на серверных тиках хоста из квантованного `DT Angle 0` (`BreathingAngle`), а в `sh_primaryattack_behaviour.lua` исключён серверный вызов `ply:SetEyeAngles` в мультиплеере (`SVC_FixAngle`).
- В `cl_calcview.lua`, `cl_calcviewmodelview.lua`, `cl_free_aim.lua`, `cl_anim_think.lua`, `cl_viewmodel_render.lua` и `cl_worldmodel_render.lua`:
  - введён `SWEP:GetViewFrameTime()` на базе `RealFrameTime()` с ограничением `0.05` с и зажатие `rate` в `[0, 1]` внутри `SafeLerp` / `SafeLerpOther` и `CalcSwayAxis` (устранён перелёт `Lerp > 1` при просадках FPS ниже 50 на хосте);
  - вертикальное дыхание вынесено в `vars.LerpBreathZ` без перезаписи `vars.Jump.LerpZ` (`* 200`);
  - устранён конфликт диапазонов `GetPoseParameter` на хосте (`LerpSprintLoop`), добавлен `InvalidateBoneCache()` после обновления pose-параметров и защита от двойного `FrameAdvance()` за один кадр.
