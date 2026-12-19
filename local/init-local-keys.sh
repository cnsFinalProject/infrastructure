#!/usr/bin/env sh
# 로컬 전용 RS256 JWT 키 쌍(PKCS#8 개인키 · X.509 공개키)과 SERVICE_TOKEN을 초기화한다.
# - 이미 있으면 덮어쓰지 않고 패스하며, 없는 항목만 생성한다.
# - docker compose up -d 시 local-init 컨테이너가 자동 실행하며, 직접 실행(./init-local-keys.sh)도 가능하다.
# 사용법:
#   ./init-local-keys.sh                  # 기본 경로(~/.baroborrow/keys)에 없는 항목만 생성
#   ./init-local-keys.sh --dir <폴더>     # 지정 경로에 생성
#   ./init-local-keys.sh --force          # 기존 키 쌍을 새로 교체하고 .env 경로 갱신
set -eu

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
in_docker="${BAROBORROW_IN_DOCKER:-0}"

if [ "$in_docker" = "1" ]; then
    key_dir="${BAROBORROW_KEY_DIR:-/keys}"
else
    key_dir="${BAROBORROW_KEY_DIR:-$HOME/.baroborrow/keys}"
fi
force=0
custom_dir=0

while [ $# -gt 0 ]; do
    case "$1" in
        --dir)
            [ $# -ge 2 ] || { echo "--dir 뒤에 폴더 경로를 지정한다"; exit 1; }
            key_dir=$2
            custom_dir=1
            shift 2
            ;;
        --force)
            force=1
            shift
            ;;
        -h|--help)
            sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            echo "모르는 옵션: $1"
            exit 1
            ;;
    esac
done

command -v openssl >/dev/null 2>&1 || {
    echo "openssl을 찾지 못했다. macOS는 기본 설치되어 있고, Windows는 Git Bash 또는 docker compose up -d를 사용한다."
    exit 1
}

case "$key_dir" in
    "~"*) key_dir="${HOME}${key_dir#\~}" ;;
esac

priv_file="$key_dir/jwt-private.pem"
pub_file="$key_dir/jwt-public.pem"

to_spring_uri() {
    norm=$(printf '%s' "$1" | tr '\\' '/')
    case "$norm" in
        [A-Za-z]:/*) printf 'file:///%s' "$norm" ;;
        *)           printf 'file:%s' "$norm" ;;
    esac
}

run_openssl() {
    err_file=$(mktemp)
    if ! "$@" >/dev/null 2>"$err_file"; then
        echo "오류: openssl 실행에 실패했다." >&2
        cat "$err_file" >&2
        rm -f "$err_file"
        return 1
    fi
    rm -f "$err_file"
}

verify_key_pair() {
    err_file=$(mktemp)
    if ! derived=$(openssl pkey -in "$priv_file" -pubout 2>"$err_file" | tr -d '\r'); then
        echo "오류: 기존 개인키 PEM을 읽지 못했다 ($priv_file)." >&2
        cat "$err_file" >&2
        rm -f "$err_file"
        return 1
    fi
    if ! existing=$(openssl pkey -pubin -in "$pub_file" -pubout 2>"$err_file" | tr -d '\r'); then
        echo "오류: 기존 공개키 PEM을 읽지 못했다 ($pub_file)." >&2
        cat "$err_file" >&2
        rm -f "$err_file"
        return 1
    fi
    rm -f "$err_file"
    [ -n "$derived" ] && [ "$derived" = "$existing" ]
}

mkdir -p "$key_dir"
chmod 700 "$key_dir" 2>/dev/null || true

if [ "$force" -eq 1 ]; then
    run_openssl openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$priv_file"
    chmod 600 "$priv_file" 2>/dev/null || true
    run_openssl openssl pkey -in "$priv_file" -pubout -out "$pub_file"
    echo "로컬 JWT 키 쌍을 새로 생성했다(--force): $key_dir"
elif [ -f "$priv_file" ] && [ -f "$pub_file" ]; then
    if verify_key_pair; then
        echo "기존 로컬 JWT 키 쌍이 있어 패스한다: $key_dir"
    else
        echo "오류: 기존 개인키와 공개키가 서로 맞지 않는다 ($key_dir)." >&2
        echo "해결: 키를 새로 만들려면 './init-local-keys.sh --force'를 실행한다." >&2
        exit 1
    fi
elif [ -f "$priv_file" ] && [ ! -f "$pub_file" ]; then
    run_openssl openssl pkey -in "$priv_file" -pubout -out "$pub_file"
    echo "기존 개인키에서 누락된 공개키만 생성했다: $pub_file"
else
    run_openssl openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$priv_file"
    chmod 600 "$priv_file" 2>/dev/null || true
    run_openssl openssl pkey -in "$priv_file" -pubout -out "$pub_file"
    echo "로컬 JWT 키 쌍을 생성했다: $key_dir"
fi

if [ "$in_docker" = "1" ] && [ "$custom_dir" -eq 0 ] && [ -n "${HOST_HOME:-}" ]; then
    host_base=$(printf '%s' "$HOST_HOME" | tr '\\' '/' | sed 's:/*$::')
    priv_uri=$(to_spring_uri "$host_base/.baroborrow/keys/jwt-private.pem")
    pub_uri=$(to_spring_uri "$host_base/.baroborrow/keys/jwt-public.pem")
elif command -v cygpath >/dev/null 2>&1; then
    priv_uri=$(to_spring_uri "$(cygpath -m "$priv_file")")
    pub_uri=$(to_spring_uri "$(cygpath -m "$pub_file")")
else
    priv_uri=$(to_spring_uri "$priv_file")
    pub_uri=$(to_spring_uri "$pub_file")
fi

env_file="$here/.env"
if [ ! -f "$env_file" ]; then
    cp "$here/.env.example" "$env_file"
    echo ".env.example을 복사해 infrastructure/local/.env를 만들었다."
fi

upsert_env_key() {
    k=$1
    v=$2
    tmp=$(mktemp)
    if grep -q "^${k}=" "$env_file"; then
        awk -v key="$k" -v val="$v" '
            index($0, key "=") == 1 { print key "=" val; next }
            { print }
        ' "$env_file" > "$tmp"
    else
        cat "$env_file" > "$tmp"
        printf '\n%s=%s\n' "$k" "$v" >> "$tmp"
    fi
    cat "$tmp" > "$env_file"
    rm -f "$tmp"
}

get_env_val() {
    sed -n "s/^${1}=//p" "$env_file" | tail -n 1 | tr -d '\r'
}

cur_priv=$(get_env_val "JWT_PRIVATE_KEY_LOCATION")
cur_pub=$(get_env_val "JWT_USER_PUBLIC_KEY_LOCATION")
cur_svc_token=$(get_env_val "SERVICE_TOKEN")

need_priv_update=0
case "$cur_priv" in
    ""|*"<내계정>"*|*'${user.home}'*) need_priv_update=1 ;;
esac
need_pub_update=0
case "$cur_pub" in
    ""|*"<내계정>"*|*'${user.home}'*) need_pub_update=1 ;;
esac

if [ "$force" -eq 1 ] || [ "$need_priv_update" -eq 1 ]; then
    upsert_env_key "JWT_PRIVATE_KEY_LOCATION" "$priv_uri"
fi
if [ "$force" -eq 1 ] || [ "$need_pub_update" -eq 1 ]; then
    upsert_env_key "JWT_USER_PUBLIC_KEY_LOCATION" "$pub_uri"
fi
if [ -z "$cur_svc_token" ] || [ "$cur_svc_token" = "local-dev-service-token-change-me" ]; then
    new_token=$(openssl rand -hex 32)
    upsert_env_key "SERVICE_TOKEN" "$new_token"
    echo "SERVICE_TOKEN 초기값을 infrastructure/local/.env에 설정했다."
fi
if ! grep -q '^PORTONE_API_SECRET=' "$env_file"; then
    printf '\n# 포트원 V2 실연동 시크릿 (user-service 전용 · local/test 외 프로필에서 필요)\nPORTONE_API_SECRET=\nPORTONE_STORE_ID=\n' >> "$env_file"
fi

echo "완료: infrastructure/local/.env 설정 준비됨 (JWT_PRIVATE_KEY_LOCATION / JWT_USER_PUBLIC_KEY_LOCATION / SERVICE_TOKEN, 원문 미출력)"
