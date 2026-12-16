# Antigravity Harness Kit

> Инженерный харнес для **Google Antigravity** (порт [`TurboKach/claude-code-setup`](https://github.com/TurboKach/claude-code-setup)): 6-стадийный пайплайн разработки, тонкий нативный Оркестратор (`[ORCH]` + `task-lead`), обязательные гейты кросс-ревью (Codex + опциональный Claude Opus или встроенный fallback), боковые уведомления macOS и система проектного контекста без раздувания чатов в «Бог-сессии».

---

## Зачем этот комплект

В обычном вайбкодинге длинный чат за 20–30 сообщений забивается обрывками кода, логами и спорами, после чего агент начинает забывать требования, править код без плана и ломать рабочие места.

**Antigravity Harness Kit** решает это на уровне правил, скиллов, субагентов и хуков:

- **Пайплайн вместо хаоса:** обсуждение → план-артефакт → независимое ревью плана → кнопка `Proceed` → выполнение шагами в чистых субагентах → финальное ревью всего диффа → `git push` только по твоему «да».
- **Защита от «Бог-сессий»:** главный чат или `[ORCH]` не читает исходники и не пишет продуктовый код внутри пайплайна — всё чтение, правки и триаж ревью уходят в специализированных субагентов.
- **Тонкий Оркестратор и мгновенное восстановление:** `[ORCH]` хранит компактную табличку состояния `orch-state.md` (≤60–70 строк), ограничивает параллелизм до 2–3 `task-lead` и сигналит метёлкой ` 🧹` на 300K токенов.
- **Работает и с Codex CLI, и без него:** если у тебя есть `codex` — крутит независимое кросс-ревью; если нет — при установке автоматически настраивается на встроенные субагенты Antigravity (`plan-reviewer` / `team-reviewer`).

---

## Что внутри

### 1. Плагины (`plugins/`)

| Путь | Назначение |
|---|---|
| [`plugins/dev-pipeline/`](./plugins/dev-pipeline) | Главный рабочий плагин (`v1.2.0`): всегда активные принципы и жёсткие гейты (`rules/AGENTS.md`, `rules/todos-backlog.md`), скиллы `feature-workflow`, `agent-teams`, `orchestrator`, `stack-update`, скрипты `plan-review.sh` / `codex-challenge.sh`, хук `stack-update-check.sh` и 11 ролевых субагентов. |
| [`plugins/project-kit/`](./plugins/project-kit) | Интерактивная настройка структуры проектов (`project-init`), правила гигиены контекста (`rules/context-hygiene.md`: `00-index.md`, неизменяемые `sources/`, правило версий `.prev.md` → `trash/`, запрет `rm -rf`) и скилл `live-text` для человеческих сообщений коллегам. |
| [`plugins/claude-diff-review/`](./plugins/claude-diff-review) | Опциональное двойное ревью (`v1.1.0`): добавляет параллельный вызов встроенного в Antigravity Claude Opus к Codex для диффов (`dual-challenge.sh` + `dual-triage`) и флаг `--with-claude` на этапе ревью плана. По умолчанию выключен (`default: "disabled"`), включается по проекту через `project-toggle.sh`. |
| [`plugins/sound-notifications/`](./plugins/sound-notifications) | Уведомления macOS (`v2.2.0`): нативные боковые баннеры (`AntigravityAlerts.app` / `terminal-notifier`, клик поднимает окно Antigravity), звуки (`afplay`), дедупликация, парсинг текста вопроса из `PreToolUse` (`ask_question` / `RequestFeedback`) и `[ORCH]`-маячок ` 🧹` при достижении `300K`/`400K` токенов. |

### 2. Субагенты (12 ролей)

| Агент | Тир модели | Зачем нужен |
|---|---|---|
| `task-lead` | `inherit` | Автономный лид одной задачи/арки под `[ORCH]`: гоняет `explorer` → план → `plan-review.sh`, возвращает `DECISION NEEDED:` с `Plan file:` и ≤4 вопросами, после ответа ведёт `step-executor` → `codex-challenge.sh` → `fixer` и сдаёт `SC [DONE]`. |
| `explorer` | `flash` | Read-only поиск по коду, символам, call-site'ам и сбор фактов для планирования. |
| `step-executor` | `inherit` *(или `pro`)* | Выполняет один последовательный шаг утверждённого плана прямо в ветке сессии (и любой `one-shot` > 3 файлов). |
| `team-executor` | `inherit` *(или `pro`)* | Выполняет один независимый юнит параллельного веера в изолированном workspace (`Workspace: "share"`). |
| `fixer` | `inherit` *(или `pro`)* | Чинит находки раунда ревью (`P0`/`P1` + смежные `P2`) test-first (red → green). Эскалируется на `pro`, если механизм бага пережил прошлый раунд. |
| `plan-triage` | `flash` | Читает сырой вывод `plan-review.sh` (Codex и опционально Claude), проверяет по коду/плану и возвращает сжатую сводку ≤2500 символов. |
| `codex-triage` | `flash` | Читает сырой вывод `codex-challenge.sh` (с учётом `repo_root`), сверяет каждую находку с `git show`/`git diff` и возвращает сжатый вердикт ≤2000 символов. |
| `dual-triage` | `flash` | То же самое для двойного ревью Codex + Claude в `claude-diff-review` (теги `[both]`, `[codex]`, `[claude]`). |
| `spec-reviewer` | `flash` | На финальном гейте сверяет весь дифф ветки с утверждённым планом на пропущенные требования и scope creep. |
| `team-reviewer` | `pro` | Адверсарный ревьюер диффов для параллельных юнитов `agent-teams` и строгий fallback-ревьюер, если Codex CLI недоступен. |
| `team-merger` | `flash` | Мержит одобренные юниты обратно в ветку сессии, решает конфликты, гоняет сборку/тесты и чистит временные ветки. |
| `plan-reviewer` | `inherit` | Fallback-валидатор плана против реального кода, если и Codex, и Claude недоступны. |

### 3. Шаблоны, скрипты и гайды

- [`templates/workspace-wrapper/`](./templates/workspace-wrapper) — рекомендуемый шаблон «головная папка над 1..N git-репозиториями» (заметки, планы и `TODOS.md` не засоряют git-код).
- [`templates/single-repo/`](./templates/single-repo) — лёгкий шаблон, когда всё живёт внутри одного репозитория (`AGENTS.md`, `docs/tech-debt.md`).
- [`scripts/install-alerts-app.sh`](./scripts/install-alerts-app.sh) — macOS helper, собирающий `~/Applications/AntigravityAlerts.app` с фирменной иконкой Antigravity поверх `terminal-notifier`.
- [`SETUP_FOR_ANTIGRAVITY.md`](./SETUP_FOR_ANTIGRAVITY.md) — пошаговый интерактивный мастер установки для Antigravity-агента.
- [`GUIDE_FOR_BEGINNERS.md`](./GUIDE_FOR_BEGINNERS.md) — шпаргалка простым языком: привычки, структура контекста и готовые стартовые фразы.

---

## Как устроен процесс разработки (`dev-pipeline`)

Перед первой правкой агент в одной строке объявляет выбранный путь (`One-shot` или `Pipeline`):

1. **`One-shot`** — ясная задача без продуктовых/UI-развилок и без необратимых действий:
   - ≤3 продуктовых файлов в одном репо/ветке можно поправить инлайн;
   - **>3 файлов или >1 ветки/репо** всегда уходят в одного субагента `step-executor`;
   - всегда завершается кросс-ревью `codex-challenge.sh <pre-change-sha>..HEAD` + `codex-triage` (один раз на весь объём).
2. **`Pipeline` (`feature-workflow`, 6 стадий)** — любые фичи, выбор архитектуры/UI, планы или параллельный веер:
   - **Стадия 1 (Обсуждение):** фиксируем *зачем* и *как* без кода.
   - **Стадия 2 (План):** разведка через `explorer` (в режиме планирования мастер не читает продуктовые файлы сам) → план-артефакт с исполнителями шагов (`step-executor` / `team-executor` / `swarm`).
   - **Стадия 3 (Валидация + `Proceed`):** автоматический прогон `plan-review.sh` + `plan-triage` (до 2 раундов), затем до 4 развилок через `ask_question` и кнопка **Proceed** (`RequestFeedback: true`). *(Для ночного прогона поддерживается явное `"approve the plan yourself"`.)*
   - **Стадия 4 (Делегированное выполнение):** шаги выполняют `step-executor` (или параллельная пара `team-executor` + `team-merger`, или `swarm` для 3+ веток / мульти-репо), с проверкой через `browser`-субагента для web-UI.
   - **Стадия 5 (Финальное ревью):** `spec-reviewer` + whole-range `codex-challenge.sh` + `codex-triage` → цикл `fixer` до чистого вердикта без `P0`/`P1`; `P2` / `test-gap` фиксируются или уходят одной строкой в `TODOS.md` / `docs/tech-debt.md`.
   - **Стадия 6 (Отправка):** `git push` и мерж в `main` — только после твоего явного подтверждения в сессии.

### Жёсткие гейты (всегда активны)

- **Push только по «да»:** локальные коммиты и ветки разрешены, `git push` и разрушительные команды (`reset --hard`, `push --force`, удаление веток) — только по прямому разрешению.
- **Мастер внутри пайплайна код не пишет:** с момента появления плана все правки продуктового кода делают только субагенты.
- **Мастер не читает сырые логи ревью:** файлы `codex-*.md` / `plan-review-*.md` разбирают только `codex-triage` / `plan-triage` / `dual-triage`.
- **Никакого `AFK ≠ одобрение`:** гейты останавливают ход (`ask_question` / `RequestFeedback: true`).
- **Проверка вживую и без выдуманного соавторства:** статусы `git`/CI/Jira перечитываются вживую перед отчётом; `Co-Authored-By` и ссылки на ИИ-сессии в коммитах и PR запрещены.

---

## Тонкий Оркестратор (`[ORCH]`) и защита от «Бог-сессий»

Для ведения нескольких задач по проекту открывается один закреплённый чат **`[ORCH] <Project>`** (`dev-pipeline:orchestrator`):

- **Строгая диета контекста:** в `[ORCH]` запрещено читать продуктовые файлы, писать код, запускать `codex-challenge.sh`, Docker-пробы или `pytest`. В контексте лежат только компактные Summary Cards (`SC`, 1–5 строк) и `conversationId` активных `task-lead`.
- **Компактная табличка состояния `orch-state.md`:** хранится в `context/orch-state.md` (для wrapper-проектов) или `.agents/orch-state.md` (для single-repo, исключена через `.git/info/exclude`), жёсткий потолок **≤60–70 строк** (`Активные WAIT/RUN`, `На паузе/Очередь`, `Последние 10 DONE`). Обновляется в том же ходе, что и переходы `task-lead`, и служит точкой мгновенного восстановления после `/compact` или рестарта сервера вместо чтения 100-килобайтного `00-index.md`.
- **Параллелизм и изоляция:** максимум **2–3 одновременно работающих `task-lead`** (чтобы не упираться в квоту `429`). Для single-repo используется `Workspace: "share"`; для wrapper/multi-repo — `Workspace: "inherit"` + выделенный `git worktree` внутри целевого репо; для 3+ связанных веток — `/swarm`.
- **Единое окно решений:** любой `task-lead` на гейте присылает `DECISION NEEDED:` и `Plan file:`, а `[ORCH]` открывает `ask_question` прямо в закреплённом чате и отправляет твой ответ обратно в тот же `task-lead` через `send_message`.

---

## Тиры моделей и внешние ревьюеры

`dev-pipeline` использует встроенные тиры Antigravity, не сжигая квоту флагманской модели на рутину:

| Тир в `invoke_subagent` | Кто использует | Что даёт на практике |
|---|---|---|
| `flash` | `explorer`, `plan-triage`, `codex-triage`, `dual-triage`, `spec-reviewer`, `team-merger`, `browser` | Быстрая и дешёвая модель (Gemini 4 Hydrogen) для поиска, сверки спеки и триажа ревью. |
| `inherit` | `task-lead`, `step-executor`, `team-executor`, `fixer`, `plan-reviewer` | Наследует модель родительского чата (например, Neon / Orchestrator). |
| `pro` | `team-reviewer` + эскалация `fixer` / сложного шага | Повышенный уровень для адверсарного ревью или повторного бага. |

- **Внешний кросс-ревьюер:** `codex-challenge.sh` и `plan-review.sh` по умолчанию вызывают OpenAI Codex CLI (`CODEX_REVIEW_MODEL:-gpt-6-luna`, `CODEX_REVIEW_EFFORT:-high`).
- **Опциональный Claude Opus (`claude-diff-review`):** запускается в пару к Codex при включении проекта (`project-toggle.sh enable /path/to/project`) или с флагом `--with-claude`.
- **Если Codex CLI не установлен:** при установке мастер переводит `dev-pipeline` на встроенный fallback (`plan-reviewer` + `team-reviewer`) без лишних падений скриптов.

---

## Уведомления macOS и маячок контекста ` 🧹`

Плагин `plugins/sound-notifications/` (`v2.2.0`) отвечает за две вещи:

1. **Тихие и информативные боковые баннеры macOS:**
   - Срабатывает только на главные чаты (субагенты молчат), с 25-секундной дедупликацией между `PreToolUse` и `Stop`.
   - Показывает заголовок `<смайл> <project>` (`💬` вопрос, `📝` план ждёт `Proceed`, `⛔` ошибка, `✅` готово), подзаголовок с названием чата и 1–2 чистые строки текста. Клик по баннеру активирует окно Antigravity; при твоём ответе предыдущий баннер снимается.
   - Скрипт [`scripts/install-alerts-app.sh`](./scripts/install-alerts-app.sh) собирает `~/Applications/AntigravityAlerts.app` с фирменной иконкой Antigravity вместо стандартного значка терминала.
2. **Маячок перегрузки контекста ` 🧹` (только для `[ORCH]`):**
   - Хук `PreInvocation` (`invocationNum == 0`) читает хвост `transcript.jsonl` только в оркестраторских тредах.
   - На **`300K`** (и повторно **`400K`**) токенов хук один раз инжектит инструкцию оркестратору: актуализировать `orch-state.md`, дописать ` 🧹` в конец своего заголовка через `ConversationService/UpdateConversation` и напомнить тебе про `/compact`.
   - После `/compact` (когда объём падает `< 200K`) агент разово убирает ` 🧹` обратно. Обычные рабочие треды маячок не дёргает.

---

## Система контекста проектов (`project-kit` + `templates/`)

Рекомендуемая схема для любого рабочего проекта — **головная папка над git-репозиториями** (`templates/workspace-wrapper/`):

```text
my-project/                        ← ЭТУ папку открываешь в Antigravity
  AGENTS.md                        ← конституция проекта (стек, тесты, правила git/БД)
  TODOS.md                         ← отложенные задачи (ровно 1 строка = 1 пункт)
  context/
    00-index.md                    ← карта проекта и текущие ссылки
    orch-state.md                  ← живая табличка оркестратора (≤60–70 строк)
    sources/                       ← исходники «как есть» (ТЗ, спеки, тикеты — НЕ правятся)
    notes/                         ← разборы кода, планы (plans/), вердикты ревью (reviews/)
    decisions/                     ← журнал решений (YYYY-MM-DD-<slug>.md)
    deliverables/                  ← тексты наружу (PR/MR, ответы, QA Notes)
  my-app/                          ← чистый git-репозиторий с кодом (без лишних md/черновиков)
  trash/                           ← архив вытесненных .prev.md версий
```

Ключевые правила `project-kit`: запрет `rm -rf` по папкам, неизменяемость `sources/`, версионирование живых заметок (`<name>.prev.md` + `trash/`), разделение фактов (`путь:строка`) и гипотез, а также скилл `live-text` для чистых сообщений коллегам.

---

## Установка (интерактивный мастер)

### Шаг 1. Получи комплект

Клонируй репозиторий (или скачай и распакуй `.zip`):

```bash
git clone https://github.com/PerLoy/antigravity-harness-kit.git
```

### Шаг 2. Открой Antigravity и запусти мастера установки

Открой новый чат в Antigravity и отправь этот промпт (подставь свой абсолютный путь):

```text
Прочитай файл /ABS/PATH/TO/antigravity-harness-kit/SETUP_FOR_ANTIGRAVITY.md и выполни Part 2 шаг за шагом, адаптировав этот харнес под мой компьютер и мой стиль работы.
```

Агент проведёт короткое интервью (ОС, язык, наличие Codex CLI, выбор плагинов), проверит CLI-инструменты (`git`, `jq`, `gtimeout`, `codex`, `terminal-notifier`), скопирует плагины в `~/.gemini/config/plugins/`, зафиксирует стартовый SHA в `.upstream-state/installed`, при желании соберёт `AntigravityAlerts.app` и предложит сразу развернуть первый проект по `project-init`.

После установки загляни в [`GUIDE_FOR_BEGINNERS.md`](./GUIDE_FOR_BEGINNERS.md) — там собраны короткие стартовые команды и шпаргалка по ежедневной работе.

---

## Автообновления (`stack-update`)

Хук `SessionStart` (`stack-update-check.sh`) **раз в 24 часа** сверяет базовый SHA в `~/.gemini/config/plugins/dev-pipeline/.upstream-state/installed` с веткой `master` репозитория `PerLoy/antigravity-harness-kit` (один быстрый `curl` с таймаутом 3с, тихий при отсутствии сети).

Если вышли новые коммиты, в начале сессии появится уведомление с предложением запустить **`обнови стек`** (`dev-pipeline:stack-update`):

1. Скилл клонирует `PerLoy/antigravity-harness-kit` во временный scratchpad и покажет сводку изменений по плагинам, шаблонам и скриптам.
2. Спросит твоё подтверждение перед записью чего-либо в `~/.gemini/config/plugins/`.
3. Накатит обновления, **сохранив** твой язык в `AGENTS.md`, выбранный режим ревью (Codex или fallback), список проектов `claude-diff-review/projects.json` и звуки.

Отключить проверку обновлений можно командой:

```bash
touch ~/.gemini/config/plugins/dev-pipeline/.upstream-state/disabled
```

*(Удали этот файл, чтобы включить снова.)*

---

## Атрибуция и лицензия

Харнес портирован и адаптирован под **Google Antigravity** на основе [`TurboKach/claude-code-setup`](https://github.com/TurboKach/claude-code-setup). Лицензия — в файле [`LICENSE`](./LICENSE).
