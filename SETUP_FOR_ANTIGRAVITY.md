# Antigravity Harness Kit — установка и адаптация

Этот комплект превращает обычный Antigravity в структурированную инженерную среду: планирование перед сложными задачами, делегирование кода субагентам без забивания памяти главного чата, независимое ревью перед пушем, звуковые уведомления и удобная система хранения контекста проекта.

---

## Часть 1. Для человека (1 минута)

### Что лежит внутри

- `plugins/dev-pipeline/` — главный процесс разработки: инженерные принципы, правила гейтов (push только с твоего «да», проверка плана, ревью кода), режим чистого нативного Оркестратора (`orchestrator` + `task-lead`, лимит `2–3` параллельных трека, компактная табличка состояния `orch-state.md`), скиллы `feature-workflow`, `agent-teams`, `stack-update` и 11 специализированных субагентов.
- `plugins/project-kit/` — интерактивный настройщик проектов (`project-init`), правила гигиены контекста (`context/00-index.md`, неизменяемые `sources/`, защита от `rm -rf`, правило версий `.prev.md` → `trash/`) и скилл `live-text` для живых сообщений коллегам.
- `plugins/claude-diff-review/` — опциональный плагин двойного ревью (Codex + встроенный Claude Opus).
- `plugins/sound-notifications/` (`v2.2.0`) — уведомления для macOS: звук, нативные боковые баннеры с проектом и вопросом (`AntigravityAlerts.app` / `terminal-notifier`, клик открывает Antigravity) и `[ORCH]`-маячок ` 🧹` при достижении `300K`/`400K` токенов контекста.
- `scripts/install-alerts-app.sh` — опциональный helper-скрипт для macOS, который собирает `~/Applications/AntigravityAlerts.app` с фирменной иконкой Antigravity поверх `terminal-notifier`.
- `templates/` — готовые шаблоны структуры для новых и существующих проектов (`workspace-wrapper/` и `single-repo/`).
- `GUIDE_FOR_BEGINNERS.md` — шпаргалка по работе с этим харнесом простым языком (обязательно прочитай после установки).

### Что тебе нужно сделать (2 шага)

1. Клонируй репозиторий (`git clone https://github.com/PerLoy/antigravity-harness-kit.git`) или распакуй архив `antigravity-harness-kit.zip` в любую удобную папку (например, в `~/antigravity-harness-kit`).
2. Открой эту папку в Antigravity (или просто начни новый чат и вставь текст ниже, заменив путь на свой):

```text
Прочитай файл /ПОЛНЫЙ/ПУТЬ/ДО/antigravity-harness-kit/SETUP_FOR_ANTIGRAVITY.md и выполни Part 2 шаг за шагом, адаптировав этот харнес под мой компьютер и мой стиль работы.
```

Дальше агент сам задаст несколько простых вопросов с кнопками выбора и всё установит.

---

## Часть 2. Исполняемая инструкция для Antigravity-агента (Part 2)

> **Агенту:** пользователь передал тебе этот комплект, чтобы восстановить и адаптировать харнес на его машине. Действуй строго по шагам ниже. Не перезаписывай `~/.gemini/config/config.json` руками и не копируй чужие личные данные. Отвечай пользователю простым, дружелюбным языком (если он новичок — объясняй термины без снобизма).

### Шаг 1. Определи корень комплекта и проведи интервью адаптации

1. Определи абсолютный путь к папке `KIT_DIR`, в которой лежит этот файл `SETUP_FOR_ANTIGRAVITY.md`, и проверь, что внутри есть `plugins/` и `templates/`.
2. Задай пользователю **один** блок вопросов через `ask_question` (не больше 4–5 вопросов):
   - **Какая у тебя ОС?**
     - `macOS`
     - `Linux`
     - `Windows (WSL / Git Bash)`
   - **На каком языке агент должен отвечать по умолчанию?**
     - `(Recommended) Русский`
     - `English`
   - **Есть ли у тебя OpenAI Codex CLI (`codex`) с активной подпиской/ключом?**
     - `(Recommended) Проверить автоматически на компьютере`
     - `Да, Codex CLI есть и я хочу его использовать`
     - `Нет Codex — хочу работать только внутри Antigravity (бесплатный встроенный fallback)`
   - **Какие дополнительные модули поставить поверх базового `dev-pipeline`?** (`is_multi_select: true`)
     - `(Recommended) project-kit — настройка проектов, правила контекста и живые тексты`
     - `(Recommended) sound-notifications — звук, нативные боковые баннеры macOS (AntigravityAlerts.app / terminal-notifier) и [ORCH]-маячок 🧹 при переполнении контекста`
     - `claude-diff-review — подключает Claude Opus в пару к Codex для двойного ревью (расходует лимит Claude)`
   - **Стиль старта:**
     - `(Recommended) Полный харнес, но с простыми пояснениями (one-shot для мелких правок, pipeline для фич)`
     - `Максимально строгий инженерный режим без лишних пояснений`

Дождись ответов пользователя. Не устанавливай ничего до ответов!

### Шаг 2. Проверь окружение (без паники, с понятными советами)

Выполни одну read-only команду для диагностики:
- Проверь наличие `git`, `jq`, `python3`, `gtimeout` / `timeout`, `afplay` и `terminal-notifier` (на macOS).
- Проверь, есть ли уже что-то в `~/.gemini/config/plugins/`.
- Если пользователь выбрал проверку/использование Codex: проверь `command -v codex` и `codex login status`.

Правила диагностики:
- На macOS для работы bash-скриптов `dev-pipeline` нужен `gtimeout` (пакет `coreutils`) и желателен `jq`. Если `gtimeout` отсутствует, а пользователь хочет Codex CLI — подскажи команду `brew install coreutils jq` (или установи после его подтверждения).
- Если пользователь выбрал «Проверить автоматически» и `codex` не найден или не залогинен — явно сообщи об этом и переключи установку в режим **«Только Antigravity»** (см. Шаг 4).

### Шаг 3. Установи выбранные плагины

1. Создай директорию `~/.gemini/config/plugins/` если её нет.
2. Если в `~/.gemini/config/plugins/` уже есть одноимённые папки (`dev-pipeline`, `project-kit`, `claude-diff-review`, `sound-notifications`), сначала спроси у пользователя через `ask_question` или текстом: сделать резервную копию существующих плагинов в `~/.gemini/config/plugins-backup-<YYYYMMDD-HHMM>/` или обновить поверх.
3. Скопируй из `$KIT_DIR/plugins/`:
   - Обязательно: `dev-pipeline` → `~/.gemini/config/plugins/dev-pipeline/`
   - Если выбран: `project-kit` → `~/.gemini/config/plugins/project-kit/`
   - Если выбран (и ОС = macOS): `sound-notifications` → `~/.gemini/config/plugins/sound-notifications/`
     - Для боковых кликабельных баннеров на macOS нужен `terminal-notifier`: если его нет, предложи `brew install terminal-notifier`.
     - **Опционально (рекомендуется для фирменной иконки Antigravity в баннерах):** предложи пользователю собрать бандл `~/Applications/AntigravityAlerts.app` командой `bash "$KIT_DIR/scripts/install-alerts-app.sh"`.
     - **Критически важно:** НЕ запускай сам бинарник `~/Applications/AntigravityAlerts.app/Contents/MacOS/terminal-notifier` или `terminal-notifier` из агентского shell/sandbox! Иначе macOS может молча записать отказ прав до того, как пользователь разрешит уведомления вручную. Попроси пользователя выполнить один раз в своём обычном **Terminal.app** команду, которую выведет `install-alerts-app.sh` (или `terminal-notifier -title "Antigravity" -message "Уведомления включены" -activate com.google.antigravity`), чтобы подтвердить разрешение в macOS.
   - Если выбран: `claude-diff-review` → `~/.gemini/config/plugins/claude-diff-review/`
4. Проставь права на выполнение всем скриптам:
   ```bash
   find ~/.gemini/config/plugins -type f \( -name '*.sh' -o -name '*.py' \) -exec chmod +x {} +
   ```
5. Зафиксируй текущий базовый SHA для проверки обновлений (`stack-update-check.sh`):
   - Создай `~/.gemini/config/plugins/dev-pipeline/.upstream-state/`.
   - Если `$KIT_DIR/.git` существует, запиши туда `git -C "$KIT_DIR" rev-parse HEAD > ~/.gemini/config/plugins/dev-pipeline/.upstream-state/installed`.
   - Если комплект распакован из `.zip`, получи актуальный SHA ветки `master` (если есть сеть):
     `curl -sfm 3 -H 'Accept: application/vnd.github.sha' https://api.github.com/repos/PerLoy/antigravity-harness-kit/commits/master > ~/.gemini/config/plugins/dev-pipeline/.upstream-state/installed || true`
6. **Важно:** никогда не редактируй `~/.gemini/config/config.json` руками! Antigravity сам подхватит плагины из `~/.gemini/config/plugins/` (а включать/выключать их можно в интерфейсе **Customizations → Plugins**).

### Шаг 4. Адаптируй установленные плагины под ответы пользователя

Внеси точечные правки в установленные копии внутри `~/.gemini/config/plugins/` (не трогая `$KIT_DIR`):

1. **Язык общения:**
   - Если выбран `English`: в `~/.gemini/config/plugins/dev-pipeline/rules/AGENTS.md` замени правило в `## Language` на ответ на языке пользователя (или на английском) и проверь секцию `## Git` (переведи русское примечание рядом с `Co-Authored-By`).
   - Если выбран `Русский`: оставь `Always respond in Russian...` как есть.

2. **Режим ревью (критически важно для новичка без Codex!):**
   - **Если Codex CLI есть и работает:**
     - Оставь дефолт `codex-challenge.sh` + `plan-review.sh`.
     - Проверь, какая модель Codex доступна у пользователя: по умолчанию в скриптах зашита `gpt-6-luna` (`high`). Напомни пользователю, что если его аккаунту Codex нужна другая модель (например, при ошибке 400 или «model not supported»), достаточно задать переменные окружения `CODEX_REVIEW_MODEL` и `CODEX_REVIEW_EFFORT` в shell-профиле (`~/.zshrc`) или заменить дефолт в `codex-challenge.sh` и `plan-review.sh`.
   - **Если у пользователя НЕТ Codex CLI (режим «Только Antigravity»):**
     - Без адаптации агент будет каждый раз натыкаться на ошибку `exit 67` при попытке запустить `codex-challenge.sh` / `plan-review.sh`. Чтобы всё работало плавно из коробки, отредактируй `~/.gemini/config/plugins/dev-pipeline/rules/AGENTS.md` и `~/.gemini/config/plugins/dev-pipeline/skills/feature-workflow/SKILL.md`:
       - В `rules/AGENTS.md` в блоке `The plan-review gate`: укажи, что на этой машине Codex CLI не используется, поэтому plan-review сразу запускается через встроенного `plan-reviewer` (`Model: "inherit"`, read-only) (или с Claude, если подключён `claude-diff-review`).
       - В `rules/AGENTS.md` в блоке `The review gate`: укажи, что на этой машине Codex CLI не используется, поэтому ревью кода сразу запускается через встроенного субагента `team-reviewer` (`Model: "pro"`, read-only) на том же диапазоне коммитов с сохранением вердикта в `<Artifact Directory Path>/scratch/review-round<N>.md` (а если подключён `claude-diff-review`, можно использовать его через Antigravity Claude).
       - В `skills/feature-workflow/SKILL.md` добавь короткую пометку в начале стадий 3 и 5: «На этой установке Codex CLI отсутствует: используй встроенный fallback (`plan-reviewer` для планов, `team-reviewer` для диффов) без запуска bash-скриптов `plan-review.sh` / `codex-challenge.sh`».
     - Дополнительно, если установлен `sound-notifications`, проверь в `~/.gemini/config/plugins/sound-notifications/hooks/attention-bus.py`, что звуки `/System/Library/Sounds/Funk.aiff` / `Glass.aiff` существуют на этом Mac (иначе подставь существующие из `/System/Library/Sounds/`).

3. **Если установлен `claude-diff-review`:**
   - Убедись, что `~/.gemini/config/plugins/claude-diff-review/projects.json` имеет вид `{"default": "disabled", "enabled": [], "disabled": []}` (allowlist-режим по умолчанию, чтобы не тратить квоту Claude на случайных папках).
   - Объясни пользователю, как включить двойное ревью для конкретного проекта через `project-toggle.sh enable /путь/к/проекту`.

### Шаг 5. Подскажи рекомендованные настройки в интерфейсе Antigravity

Попроси пользователя заглянуть в настройки Antigravity (Settings / Customizations) и проверить 3 вещи руками:
1. **Plugins:** открыть страницу **Customizations → Plugins** и убедиться, что `dev-pipeline` (и `project-kit` / `sound-notifications`) включены; `swarm` можно включить при необходимости параллельной работы в нескольких репозиториях.
2. **Политика запуска команд (Auto-execution):** для начинающего лучше **НЕ** ставить самый агрессивный режим автозапуска всех команд подряд — оставить режим с подтверждением опасных команд, чтобы видеть, что именно запускает агент.
3. **Модель по умолчанию:** для главного чата использовать сильную reasoning-модель, субагенты сами автоматически прикреплены к нужным уровням (`flash` для поиска и триажа, `inherit` для исполнителей, `pro` для ревью).

### Шаг 6. Самопроверка и предложение настроить первый проект

1. Выполни проверку установленных плагинов:
   - Проверь валидность всех `plugin.json` и `hooks.json` в `~/.gemini/config/plugins/`.
   - Проверь, что все `.sh` файлы имеют флаг `+x`.
   - Покажи пользователю **честную сводку** (только по реально проверенным файлам):
     - какие плагины установлены и в каком режиме работает ревью (Codex CLI / Встроенный fallback Antigravity / Dual with Claude);
     - ссылку на `GUIDE_FOR_BEGINNERS.md` внутри `$KIT_DIR`;
     - список 3 первых команд, с которых можно начать.
2. Предложи пользователю через `ask_question`:
   - `Настроить мой первый проект прямо сейчас (запустить project-init)`
   - `Завершить установку — дальше я прочитаю GUIDE_FOR_BEGINNERS.md и попробую сам`

Если пользователь выберет настройку проекта — попроси указать папку существующего проекта (или название нового проекта) и проведи его по процедуре из `~/.gemini/config/plugins/project-kit/skills/project-init/SKILL.md` (ориентируясь на шаблоны в `$KIT_DIR/templates/`).
