#!/usr/bin/env bash
# Проверяет хуки pre-commit и pre-push на временном репозитории: настоящие git commit и git push.
#   evals/hooks.sh [папка с хуками]   по умолчанию common/gitlab-flow/hooks
# Проекты и настройки git не трогает. Код выхода 1, если хоть одна проверка не прошла.
set -u
root=$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)
hooks=$(cd "${1:-$root/common/gitlab-flow/hooks}" && pwd) || exit 2

tmp=$(mktemp -d) || exit 2
trap 'rm -rf "$tmp"' EXIT
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

{
	git init -q --bare "$tmp/remote.git" &&
	git init -q -b main "$tmp/repo" &&
	cd "$tmp/repo" &&
	git remote add origin "$tmp/remote.git" &&
	git commit -q --allow-empty -m init &&
	mkdir -p .git/hooks &&
	ln -s "$hooks/pre-commit" "$hooks/pre-push" .git/hooks/
} || { echo 'Не удалось подготовить временный репозиторий'; exit 2; }
start=$(git rev-parse HEAD)

passed=0 failed=0
ok() { passed=$((passed + 1)); echo "  ок      $1"; }
bad() { failed=$((failed + 1)); echo "  ОШИБКА  $1"; [ -z "${2:-}" ] || sed 's/^/            /' <<<"$2"; }

# expect <название> <ожидаемый текст или пусто, если должно пройти> <команда...>
# Текст сверяется, чтобы не засчитать остановку по другой причине
expect() {
	local name=$1 want=$2 out code
	shift 2
	out=$("$@" 2>&1); code=$?
	if [ -z "$want" ]; then
		if [ $code = 0 ]; then ok "$name"; else bad "$name: должно пройти" "$out"; fi
	elif [ $code = 0 ]; then
		bad "$name: не остановлено"
	elif [[ $out != *"$want"* ]]; then
		bad "$name: остановлено, но нет текста «$want»" "$out"
	else
		ok "$name"
	fi
}

reset() { git reset -q --hard "$start"; git clean -qfdx; }

# commit <название> <ожидаемый текст> <файл> <содержимое>
commit() {
	reset
	mkdir -p "$(dirname "$3")"
	printf '%s\n' "$4" >"$3"
	git add -f -- "$3"
	expect "$1" "$2" git commit -q -m test
}

# push <название> <ожидаемый текст> <ветка>
push() { expect "$1" "$2" git push -q origin "HEAD:refs/heads/$3"; }

echo 'pre-commit останавливает'
commit 'dd()' 'отладка dd()' app/A.php 'dd($order);'
commit 'dump()' 'отладка dump()' app/A.php 'dump($order);'
commit 'var_dump()' 'отладка var_dump()' app/A.php 'var_dump($order);'
commit 'print_r() с выводом' 'отладка print_r()' app/A.php 'print_r($order);'
commit '->dd() у запроса' 'отладка ->dd()' app/A.php 'Order::query()->dd();'
commit 'console.log' 'отладка console.log' js/a.js 'console.log(order);'
commit 'debugger' 'отладка debugger' js/a.js 'debugger;'
# Образцы склеены из частей, чтобы их не принимали за настоящие ключи
commit 'закрытый ключ' 'закрытый ключ' a.txt '-----BEGIN RSA PRIVATE'' KEY-----'
commit 'токен GitLab' 'токен сервиса' a.txt 'glpat''-abcdefghij0123456789'
commit 'токен Telegram' 'токен Telegram' a.txt '123456789'':AAabcdefghijklmnopqrstuvwxyz0123456'
commit 'пароль в адресе' 'пароль в адресе' a.txt 'mysql://root'':qwerty123@localhost/db'
commit 'пароль в кавычках' 'похоже на пароль или ключ' config/a.php "'password' => 'qwerty""12345',"
commit 'файл .env' '.env: такой файл не хранят в git' .env 'APP_ENV=local'
commit 'dbconn.php' 'такой файл не хранят в git' bitrix/php_interface/dbconn.php '<?php'
commit 'дамп базы' 'такой файл не хранят в git' dump.sql 'select 1;'

echo 'pre-commit пропускает'
commit 'обычный код' '' app/A.php 'return $order->total();'
commit 'print_r() в строку' '' app/A.php '$log = print_r($order, true);'
commit 'метод add() и функция с dd в имени' '' app/A.php '$cart->add($x); odd($x);'
commit 'отладка в комментарии' '' app/A.php '// dd($order);'
commit 'пометка hook:ignore' '' app/A.php 'dump($order); // hook:ignore'
commit '.env.example' '' .env.example 'APP_ENV=local'
commit 'пароль из env()' '' config/a.php "'password' => env('DB_PASSWORD'),"
commit 'отладка в vendor' '' vendor/a/A.php 'dump($order);'

reset
printf 'dd($old);\n' >old.php
git add old.php
git commit -q --no-verify -m old
printf 'return 1;\n' >>old.php
git add old.php
expect 'старая отладка рядом с новой строкой' '' git commit -q -m test

echo 'pre-commit <ветка> проверяет всю ветку'
reset
printf 'dd($x);\n' >a.php
git add a.php
git commit -q --no-verify -m debug
expect 'находит отладку в коммитах' 'отладка dd()' "$hooks/pre-commit" "$start"
reset
expect 'чистая ветка' '' "$hooks/pre-commit" "$start"

echo 'pre-push останавливает новую ветку'
reset
want='не по стандарту'
push 'без типа' "$want" org-table-sort
push 'неизвестный тип' "$want" feat/org-table-sort
push 'заглавные буквы' "$want" feature/Org-Table
push 'кириллица' "$want" feature/таблица
push 'подчёркивание' "$want" feature/org_table
push 'только номер' "$want" feature/5680711

echo 'pre-push пропускает'
push 'с номером задачи' '' feature/5680711-org-table-sort
push 'без номера' '' fix/yandex-feed
push 'основная ветка' '' main
git push -q --no-verify origin HEAD:refs/heads/Old_Branch
git commit -q --allow-empty -m next
push 'старая ветка уже на сервере' '' Old_Branch
expect 'удаление старой ветки' '' git push -q origin :refs/heads/Old_Branch
expect 'тег' '' git push -q origin HEAD:refs/tags/V1_0

echo
echo "Прошло: $passed, ошибок: $failed"
[ $failed = 0 ]
