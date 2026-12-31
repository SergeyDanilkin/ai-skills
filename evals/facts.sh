#!/usr/bin/env bash
# Проверяет common/project-init/facts.sh на временных проектах: факты найдены, секреты не напечатаны.
# Код выхода 1, если хоть одна проверка не прошла.
set -u
root=$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)
tmp=$(mktemp -d) || exit 2
trap 'rm -rf "$tmp"' EXIT
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

passed=0 failed=0
ok() { passed=$((passed + 1)); echo "  ок      $1"; }
bad() { failed=$((failed + 1)); echo "  ОШИБКА  $1"; }
has() { if grep -qF -- "$2" <<<"$out"; then ok "$1"; else bad "$1: нет «$2»"; fi; }
hasnt() { if grep -qF -- "$2" <<<"$out"; then bad "$1: напечатано «$2»"; else ok "$1"; fi; }
code() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1: код $2, ожидался $3"; fi; }

mkdir -p "$tmp/laravel/routes" "$tmp/laravel/src/Domains/Cart" "$tmp/empty"
cd "$tmp/laravel" || exit 2
touch artisan
git init -q -b main . && git remote add origin https://bob:SECRET1@gitlab.com/shop/site.git
echo '{"require":{"laravel/framework":"^13.0"}}' >composer.json
echo '{"packages":[{"name":"laravel/framework","version":"v13.8.1"}]}' >composer.lock
printf '%s\n' APP_URL=http://bob:SECRET2@shop.local APP_KEY=SECRET3 DB_CONNECTION=mysql DB_PASSWORD=SECRET4 >.env
printf '%s\n' SMS_TOKEN=SECRET5 >.env.example
cat >routes/console.php <<'PHP'
<?php
Schedule::command('feed:make')->daily()->thenPing('https://hc.example/SECRET6');
// Schedule::command('old:one')->daily();
/* Schedule::command('old:two')->daily(); */
PHP
echo 'Laravel'
out=$("$root/common/project-init/facts.sh" "$tmp/laravel" 2>&1); code 'код выхода' $? 0
has 'шаблон' "$root/templates/AGENTS.laravel.md"
has 'версия из composer.lock' 'laravel/framework v13.8.1'
has 'origin без логина' 'https://gitlab.com/shop/site.git'
has 'домены' 'домены: Cart'
has 'адрес сайта' 'APP_URL=http://shop.local'
has 'имя переменной' 'SMS_TOKEN'
has 'расписание' "feed:make"
hasnt 'строчный комментарий в расписании' 'old:one'
hasnt 'блочный комментарий в расписании' 'old:two'
hasnt 'секреты' SECRET

b=$tmp/bitrix
mkdir -p "$b"/bitrix/{modules/main/classes/general,modules/yandex.market,modules/bitrix.eshop,php_interface,js/ui} "$b"/local/{modules/my.sync,php_interface,templates/shop}
echo 'define("SM_VERSION", "26.150.0");' >"$b/bitrix/modules/main/classes/general/version.php"
echo '<?php $DBPassword = "SECRET7";' >"$b/bitrix/php_interface/dbconn.php"
echo '<?php AddEventHandler("sale", "x", "SECRET8");' >"$b/local/php_interface/init.php"
touch "$b/bitrix/js/ui/package.json" "$b/local/templates/shop/package.json"
echo 'Битрикс'
out=$("$root/common/project-init/facts.sh" "$b" 2>&1); code 'код выхода' $? 0
has 'версия' 'версия main: 26.150.0'
has 'свой модуль' 'свои модули: my.sync'
has 'сторонний модуль' 'сторонние модули: yandex.market'
has 'обработчики' 'обработчики событий: local/php_interface/init.php'
has 'сборка без ядра' 'сборка: local/templates/shop/package.json'
hasnt 'секреты' SECRET

echo 'Отказы'
out=$("$root/common/project-init/facts.sh" "$tmp/empty" 2>&1); code 'стек не определён' $? 1
out=$("$root/common/project-init/facts.sh" "$tmp/none" 2>&1); code 'нет папки' $? 2

echo "Итог: прошло $passed, ошибок $failed"
[ $failed = 0 ]
