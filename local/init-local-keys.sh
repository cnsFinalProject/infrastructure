#!/usr/bin/env sh
# 로컬 전용 RS256 JWT 키 두 쌍(회원용·관리자용, PKCS#8 개인키 · X.509 공개키)과 SERVICE_TOKEN · 모의 금융망 키를 초기화한다.
# - 이미 있으면 덮어쓰지 않고 패스하며, 없는 항목만 생성한다.
# - docker compose up -d 시 local-init 컨테이너가 자동 실행하며, 직접 실행(./init-local-keys.sh)도 가능하다.
# 사용법:
#   ./init-local-keys.sh                  # 기본 경로(~/.baroborrow/keys)에 없는 항목만 생성
#   ./init-local-keys.sh --dir <폴더>     # 지정 경로에 생성
#   ./init-local-keys.sh --force          # 기존 키 두 쌍을 새로 교체하고 .env 경로 갱신
#   ./init-local-keys.sh --mock-keys      # JWT 키 · SERVICE_TOKEN은 건드리지 않고 .env에 없는 모의 금융망 키만 생성
set -eu

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
in_docker="${BAROBORROW_IN_DOCKER:-0}"

if [ "$in_docker" = "1" ]; then
    key_dir="${BAROBORROW_KEY_DIR:-/keys}"
else
    key_dir="${BAROBORROW_KEY_DIR:-$HOME/.baroborrow/keys}"
fi
force=0
mock_only=0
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
        --mock-keys)
            mock_only=1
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
[ "$key_dir" = "-" ] && key_dir="./-"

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
    p_priv=$1
    p_pub=$2
    err_file=$(mktemp)
    if ! derived_raw=$(openssl pkey -in "$p_priv" -pubout 2>"$err_file"); then
        echo "오류: 기존 개인키 PEM을 읽지 못했다 ($p_priv)." >&2
        cat "$err_file" >&2
        rm -f "$err_file"
        return 1
    fi
    if ! existing_raw=$(openssl pkey -pubin -in "$p_pub" -pubout 2>"$err_file"); then
        echo "오류: 기존 공개키 PEM을 읽지 못했다 ($p_pub)." >&2
        cat "$err_file" >&2
        rm -f "$err_file"
        return 1
    fi
    rm -f "$err_file"
    derived=$(printf '%s' "$derived_raw" | tr -d '\r')
    existing=$(printf '%s' "$existing_raw" | tr -d '\r')
    [ -n "$derived" ] && [ "$derived" = "$existing" ]
}

ensure_key_pair() {
    label=$1
    p_priv=$2
    p_pub=$3
    if [ "$force" -eq 1 ]; then
        run_openssl openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$p_priv"
        chmod 600 "$p_priv" 2>/dev/null || true
        run_openssl openssl pkey -in "$p_priv" -pubout -out "$p_pub"
        echo "로컬 ${label} JWT 키 쌍을 새로 생성했다(--force): $key_dir"
    elif [ -f "$p_priv" ] && [ -f "$p_pub" ]; then
        if verify_key_pair "$p_priv" "$p_pub"; then
            echo "기존 로컬 ${label} JWT 키 쌍이 있어 패스한다: $key_dir"
        else
            echo "오류: 기존 ${label} 개인키와 공개키가 서로 맞지 않는다 ($key_dir)." >&2
            echo "해결: 키를 새로 만들려면 './init-local-keys.sh --force'를 실행한다." >&2
            exit 1
        fi
    elif [ -f "$p_priv" ] && [ ! -f "$p_pub" ]; then
        run_openssl openssl pkey -in "$p_priv" -pubout -out "$p_pub"
        echo "기존 ${label} 개인키에서 누락된 공개키만 생성했다: $p_pub"
    else
        run_openssl openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$p_priv"
        chmod 600 "$p_priv" 2>/dev/null || true
        run_openssl openssl pkey -in "$p_priv" -pubout -out "$p_pub"
        echo "로컬 ${label} JWT 키 쌍을 생성했다: $key_dir"
    fi
}

if [ "$mock_only" -eq 0 ]; then
    mkdir -p "$key_dir"
    chmod 700 "$key_dir" 2>/dev/null || true
    key_dir=$(CDPATH= cd -- "$key_dir" && pwd)

    user_priv_file="$key_dir/jwt-private.pem"
    user_pub_file="$key_dir/jwt-public.pem"
    admin_priv_file="$key_dir/jwt-admin-private.pem"
    admin_pub_file="$key_dir/jwt-admin-public.pem"

    ensure_key_pair "회원" "$user_priv_file" "$user_pub_file"
    ensure_key_pair "관리자" "$admin_priv_file" "$admin_pub_file"

    user_pub_norm=$(openssl pkey -pubin -in "$user_pub_file" -pubout 2>/dev/null | tr -d '\r')
    admin_pub_norm=$(openssl pkey -pubin -in "$admin_pub_file" -pubout 2>/dev/null | tr -d '\r')
    if [ -n "$user_pub_norm" ] && [ "$user_pub_norm" = "$admin_pub_norm" ]; then
        echo "오류: 회원 JWT 키 쌍과 관리자 JWT 키 쌍이 동일하다 ($key_dir)." >&2
        echo "해결: 서로 다른 키 쌍을 쓰려면 './init-local-keys.sh --force'를 실행한다." >&2
        exit 1
    fi

    if [ "$in_docker" = "1" ] && [ "$custom_dir" -eq 0 ] && [ -n "${HOST_HOME:-}" ]; then
        host_base=$(printf '%s' "$HOST_HOME" | tr '\\' '/' | sed 's:/*$::')
        user_priv_uri=$(to_spring_uri "$host_base/.baroborrow/keys/jwt-private.pem")
        user_pub_uri=$(to_spring_uri "$host_base/.baroborrow/keys/jwt-public.pem")
        admin_priv_uri=$(to_spring_uri "$host_base/.baroborrow/keys/jwt-admin-private.pem")
        admin_pub_uri=$(to_spring_uri "$host_base/.baroborrow/keys/jwt-admin-public.pem")
    elif command -v cygpath >/dev/null 2>&1; then
        user_priv_uri=$(to_spring_uri "$(cygpath -m "$user_priv_file")")
        user_pub_uri=$(to_spring_uri "$(cygpath -m "$user_pub_file")")
        admin_priv_uri=$(to_spring_uri "$(cygpath -m "$admin_priv_file")")
        admin_pub_uri=$(to_spring_uri "$(cygpath -m "$admin_pub_file")")
    else
        user_priv_uri=$(to_spring_uri "$user_priv_file")
        user_pub_uri=$(to_spring_uri "$user_pub_file")
        admin_priv_uri=$(to_spring_uri "$admin_priv_file")
        admin_pub_uri=$(to_spring_uri "$admin_pub_file")
    fi
fi

env_file="$here/.env"
umask 077 # 여기부터 만드는 파일(.env · 임시 파일)은 처음부터 소유자만 읽고 쓴다. JWT 공개키 권한은 바꾸지 않게 키 생성 뒤에 둔다
if [ ! -f "$env_file" ]; then
    cp "$here/.env.example" "$env_file" || {
        echo "오류: infrastructure/local/.env를 만들지 못했다." >&2
        rm -f "$env_file"
        exit 1
    }
    # 컨테이너는 root로 실행되므로 리눅스에서도 팀원이 읽을 수 있게 폴더 소유자에게 넘긴다
    if [ "$in_docker" = "1" ]; then
        chown "$(stat -c %u:%g "$here")" "$env_file" 2>/dev/null || true
    fi
    echo ".env.example을 복사해 infrastructure/local/.env를 만들었다."
fi

# 같은 폴더의 임시 파일에 다 쓴 뒤 mv로 바꾼다. 중간에 끊겨도 기존 .env의 키가 남는다
tmp=
trap 'rm -f "$tmp"' EXIT
upsert_env_key() {
    k=$1
    v=$2
    tmp=$(mktemp "$here/.env.XXXXXX")
    cp -p "$env_file" "$tmp" # 권한 · 소유자를 그대로 잇는다
    if grep -q "^${k}=" "$env_file"; then
        awk -v key="$k" -v val="$v" '
            index($0, key "=") == 1 { print key "=" val; next }
            { print }
        ' "$env_file" > "$tmp"
    else
        printf '\n%s=%s\n' "$k" "$v" >> "$tmp"
    fi
    mv -f "$tmp" "$env_file"
}

# 따옴표 처리는 dev-up.sh의 read_env_setting과 같게 둔다(KEY=""도 빈 값)
get_env_val() {
    sed -n "s/^${1}=//p" "$env_file" | tail -n 1 | tr -d '\r' | sed 's/^["'\'']//;s/["'\'']$//'
}

needs_uri_update() {
    case "$1" in
        ""|*"<내계정>"*|*'${user.home}'*) return 0 ;;
        *) return 1 ;;
    esac
}

# 모의 금융망 키. --force로도 바꾸지 않는다(암호화 · 지문 키가 바뀌면 이미 저장한 등록 계좌번호를 풀거나 찾지 못한다)
for k in MOCK_OPENBANKING_API_KEY MOCK_BANK_API_KEY MOCK_OPENBANKING_ACCOUNT_ENC_KEY MOCK_OPENBANKING_ACCOUNT_HASH_KEY; do
    [ -z "$(get_env_val "$k")" ] || continue
    case "$k" in
        *_API_KEY) new_key=$(openssl rand -hex 32) ;;
        *)         new_key=$(openssl rand -base64 32) ;;
    esac
    upsert_env_key "$k" "$new_key"
    echo "$k 초기값을 infrastructure/local/.env에 설정했다."
done
[ "$mock_only" -eq 0 ] || exit 0

cur_user_priv=$(get_env_val "JWT_PRIVATE_KEY_LOCATION")
cur_user_pub=$(get_env_val "JWT_USER_PUBLIC_KEY_LOCATION")
cur_admin_priv=$(get_env_val "JWT_ADMIN_PRIVATE_KEY_LOCATION")
cur_admin_pub=$(get_env_val "JWT_ADMIN_PUBLIC_KEY_LOCATION")
cur_svc_token=$(get_env_val "SERVICE_TOKEN")

if [ "$force" -eq 1 ] || needs_uri_update "$cur_user_priv"; then
    upsert_env_key "JWT_PRIVATE_KEY_LOCATION" "$user_priv_uri"
fi
if [ "$force" -eq 1 ] || needs_uri_update "$cur_user_pub"; then
    upsert_env_key "JWT_USER_PUBLIC_KEY_LOCATION" "$user_pub_uri"
fi
if [ "$force" -eq 1 ] || needs_uri_update "$cur_admin_priv"; then
    upsert_env_key "JWT_ADMIN_PRIVATE_KEY_LOCATION" "$admin_priv_uri"
fi
if [ "$force" -eq 1 ] || needs_uri_update "$cur_admin_pub"; then
    upsert_env_key "JWT_ADMIN_PUBLIC_KEY_LOCATION" "$admin_pub_uri"
fi
if [ -z "$cur_svc_token" ] || [ "$cur_svc_token" = "local-dev-service-token-change-me" ]; then
    new_token=$(openssl rand -hex 32)
    upsert_env_key "SERVICE_TOKEN" "$new_token"
    echo "SERVICE_TOKEN 초기값을 infrastructure/local/.env에 설정했다."
fi
if ! grep -q '^PORTONE_API_SECRET=' "$env_file"; then
    printf '\n# 포트원 V2 실연동 시크릿 (user-service 전용 · local/test 외 프로필에서 필요)\nPORTONE_API_SECRET=\nPORTONE_STORE_ID=\n' >> "$env_file"
fi

echo "완료: infrastructure/local/.env 설정 준비됨 (JWT_PRIVATE_KEY_LOCATION / JWT_USER_PUBLIC_KEY_LOCATION / JWT_ADMIN_PRIVATE_KEY_LOCATION / JWT_ADMIN_PUBLIC_KEY_LOCATION / SERVICE_TOKEN / 모의 금융망 키 4개, 원문 미출력)"
