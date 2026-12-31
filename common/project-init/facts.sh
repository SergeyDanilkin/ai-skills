#!/usr/bin/env bash
# Печатает факты о проекте для AGENTS.md. Только чтение файлов: сайт, базу и artisan не запускает.
#   facts.sh [папка проекта]   по умолчанию текущая
# Из .env берутся только переменные из списка ниже, dbconn.php и .settings.php не читаются.
# Код 1 — стек не определён, 2 — нет такой папки.
set -u
export LC_ALL=C.UTF-8
self=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")
templates=$(cd "$self/../../templates" && pwd)
cd "${1:-.}" 2>/dev/null || { echo "Нет папки: ${1:-.}" >&2; exit 2; }

fact() { [ -z "$2" ] || echo "- $1: $2"; }
join() { paste -sd' ' -; }
# dirs <папка> — имена вложенных папок в одну строку
dirs() { [ -d "$1" ] && find -L "$1" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null | sort | join; }
exists() { local f; for f in "$@"; do [ -e "$f" ] && echo "$f"; done | join; }

stack=
[ -d bitrix/modules/main ] && stack=bitrix
[ -f artisan ] && stack=laravel
echo "стек: ${stack:-не определён}"
[ -n "$stack" ] || exit 1
echo "шаблон: $templates/AGENTS.$stack.md"

echo; echo "## Общее"
fact 'папка' "$(basename "$PWD")"
fact 'правила уже есть' "$(exists AGENTS.md CLAUDE.md CLAUDE.local.md README.md)"
if git rev-parse --git-dir >/dev/null 2>&1; then
	# Логин и токен из адреса убираем
	fact 'origin' "$(git remote get-url origin 2>/dev/null | sed -E 's#^([a-z]+://)[^/]*@#\1#')"
	main=$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null)
	fact 'основная ветка' "${main#origin/}"
	[ -n "$main" ] || echo '- основная ветка: не определена, проверить git remote show origin'
	fact 'общие ветки' "$(git for-each-ref --format='%(refname:lstrip=3)' refs/remotes/origin | grep -xE 'main|master|dev|develop|stage|staging|test|prod|production' | join)"
fi
fact 'деплой и окружение' "$(exists .gitlab-ci.yml .github/workflows deploy.php deploy.sh Envoy.blade.php Makefile Dockerfile docker-compose.yml compose.yml)"
fact 'сборка' "$(find . -maxdepth 5 \( -name node_modules -o -name vendor -o -name upload -o -name .git -o -name '*stubs' -o -path ./bitrix/modules -o -path ./bitrix/js \) -prune -o \( -name package.json -o -name 'vite.config.*' -o -name 'webpack.config.*' -o -name gulpfile.js \) -print 2>/dev/null | sed 's#^\./##' | sort | head -15 | join)"
fact 'php локально' "$(php -n -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;' 2>/dev/null)"

# packages <composer.json> — требования проекта и установленные версии
packages() {
	[ -f "$1" ] || return 0
	php -n -r '
		$j = json_decode(file_get_contents($argv[1]), true) ?: [];
		$lock = dirname($argv[1])."/composer.lock";
		$v = [];
		if (is_file($lock)) {
			$l = json_decode(file_get_contents($lock), true) ?: [];
			foreach (["packages", "packages-dev"] as $k) foreach ($l[$k] ?? [] as $p) $v[$p["name"]] = $p["version"];
		}
		foreach (["require", "require-dev"] as $k) {
			$out = [];
			foreach ($j[$k] ?? [] as $n => $c) $out[] = $n." ".($v[$n] ?? $c);
			if ($out) echo "- $k: ", implode(", ", $out), "\n";
		}' "$1"
}

if [ "$stack" = bitrix ]; then
	echo; echo "## Битрикс"
	fact 'версия main' "$(sed -nE 's/.*"SM_VERSION", *"([^"]+)".*/\1/p' bitrix/modules/main/classes/general/version.php 2>/dev/null)"
	fact 'шаблоны local' "$(dirs local/templates)"
	fact 'шаблоны bitrix' "$(dirs bitrix/templates)"
	fact 'папки local' "$(dirs local)"
	fact 'свои модули' "$(dirs local/modules)"
	fact 'сторонние модули' "$(dirs bitrix/modules | tr ' ' '\n' | grep -F . | grep -v '^bitrix\.' | join)"
	for d in local/components bitrix/components; do
		for ns in $(dirs "$d"); do
			[ "$ns" = bitrix ] && [ "$d" = bitrix/components ] && continue
			fact "компоненты $d/$ns" "$(dirs "$d/$ns")"
		done
	done
	fact 'init.php' "$(exists local/php_interface/init.php bitrix/php_interface/init.php)"
	fact 'обработчики событий' "$(grep -rlE --include='*.php' --exclude-dir=vendor '(AddEventHandler|addEventHandler|registerEventHandler)' local bitrix/php_interface 2>/dev/null | sort | head -15 | join)"
	fact 'агенты в коде' "$(grep -rlE --include='*.php' --exclude-dir=vendor 'CAgent::' local bitrix/php_interface 2>/dev/null | sort | head -15 | join)"
	fact 'cron и cli' "$(exists local/cron local/cli cron bitrix/php_interface/cron_events.php)"
	packages local/composer.json
	packages composer.json
	echo '- действующий шаблон, активные модули и агенты хранятся в базе: по файлам не видно'
else
	echo; echo "## Laravel"
	packages composer.json
	fact 'домены' "$(for d in src/Domains app/Domains; do dirs "$d"; done | join)"
	fact 'папки app' "$(dirs app)"
	fact 'команды' "$(find app/Console/Commands src -path '*Console*' -name '*.php' -printf '%f\n' 2>/dev/null | sort -u | head -40 | join)"
	fact 'проверки' "$(exists phpunit.xml pint.json phpstan.neon phpstan.neon.dist rector.php)"
	fact 'маршруты' "$(find routes -name '*.php' 2>/dev/null | sort | join)"
	# Закомментированное пропускаем, в адресах оставляем только домен: в пути бывает токен
	schedule=$(for f in routes/console.php app/Console/Kernel.php bootstrap/app.php; do
		[ -f "$f" ] || continue
		php -n -r 'foreach (token_get_all(file_get_contents($argv[1])) as $t) echo is_array($t) ? (in_array($t[0], [T_COMMENT, T_DOC_COMMENT]) ? "" : $t[1]) : $t;' "$f"
		echo
	done | grep -E '(Schedule::|\$schedule->)' | sed -E "s/^\s+//; s#(https?://)([^/@'\"]*@)?([^/'\"]+)[^'\"]*#\1\3#g")
	[ -z "$schedule" ] || { echo '- расписание:'; sed 's/^/    /' <<<"$schedule"; }
	if [ -f .env ]; then
		echo '- локальный .env (только несекретное):'
		grep -E '^(APP_URL|APP_LOCALE|DB_CONNECTION|QUEUE_CONNECTION|CACHE_STORE|CACHE_DRIVER|SESSION_DRIVER|FILESYSTEM_DISK|SCOUT_DRIVER)=' .env | sed -E 's#://[^/@]*@#://#; s/^/    /'
	fi
	# Только имена: по ним видно интеграции
	[ ! -f .env.example ] || fact 'переменные .env.example' "$(sed -nE 's/^([A-Z][A-Z0-9_]*)=.*/\1/p' .env.example | grep -vE '^(APP|DB|LOG|MAIL|REDIS|SESSION|VITE|PUSHER|AWS|MEMCACHED|BCRYPT|CACHE|QUEUE|BROADCAST|FILESYSTEM)_' | join)"
fi
