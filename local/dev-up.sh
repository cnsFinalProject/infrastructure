#!/usr/bin/env bash
# 로컬 통합 실행: Compose(DB · Valkey · Kafka)를 띄우고 서비스 7개, 모의 은행 A · B, gateway를 jar로 띄운다. Windows는 Git Bash, 맥은 터미널에서 실행
#   ./dev-up.sh                 전부 띄운다
#   ./dev-up.sh --skip user     user만 빼고 띄운다(여러 개는 쉼표). 뺀 서비스는 IntelliJ에서 '<이름> local'로 실행
#   ./dev-up.sh --logs          띄운 서비스마다 로그 창을 하나씩 연다
#   ./dev-up.sh --root <폴더>   서비스 저장소들이 infrastructure와 같은 폴더에 있지 않을 때
# 끄기는 ./dev-down.sh. 로그는 logs/<이름>.log
cd "$(dirname "$0")" || exit 1
here=$PWD

# 로그 창 안에서 도는 부분(--logs가 연다). dev-down이 logs/pids를 지우면 창도 스스로 닫힌다
if [ "$1" = --tail ]; then
    tail -f -n 50 "logs/$2.log" & t=$!
    while [ -f logs/pids ]; do sleep 2; done
    kill $t; exit
fi

root=$(cd ../.. && pwd)
skip=, logs=0
while [ $# -gt 0 ]; do
    case $1 in
        --skip) skip=",$2,"; shift 2 ;;
        --root) root=$2; shift 2 ;;
        --logs) logs=1; shift ;;
        *) echo "모르는 옵션: $1"; exit 1 ;;
    esac
done

# 이름:앱 포트:디버그 포트. 앱 포트는 그 서비스 application-local.yaml의 server.port와 같아야 한다
# bank-a · bank-b는 bank-service 하나를 프로필만 바꿔 두 번 띄운다. server.port가 없어 여기 적은 포트를 SERVER_PORT로 준다
apps="user:8089:5005 contract:8082:5006 trade:8083:5007 notification:8084:5008 admin:8085:5009 document:8086:5010 open-banking:8088:5011 gateway:8080:5012 bank-a:8091:5013 bank-b:8092:5014"
for s in ${skip//,/ }; do
    case " $apps" in *" $s:"*) ;; *) echo "모르는 이름: $s"; exit 1 ;; esac
done

# infrastructure/local/.env에서 값을 읽는다(현재 쉘 환경 변수가 있으면 우선 적용)
read_env_setting() {
    local key=$1
    local cur=${!key:-}
    if [ -n "$cur" ]; then
        printf '%s' "$cur"
        return 0
    fi
    if [ -f "$here/.env" ]; then
        sed -n "s/^${key}=//p" "$here/.env" | tail -n 1 | tr -d '\r' | sed 's/^["'\'']//;s/["'\'']$//'
    fi
}

# Spring Resource URI(file:...) 또는 일반 파일 경로를 로컬 파일 경로로 변환한다
uri_to_fs_path() {
    local raw=$1
    local p=$raw
    p="${p//\$\{user.home\}/$HOME}"
    case "$p" in
        file:///*) p="${p#file:///}" ;;
        file://*)  p="${p#file://}" ;;
        file:*)    p="${p#file:}" ;;
    esac
    case "$p" in
        "~"*) p="${HOME}${p#\~}" ;;
    esac
    # macOS/Linux의 /Users/... 에서 file:///Users/... 였다면 앞 슬래시 복원
    if [[ "$raw" == file:///* ]] && [[ ! "$p" =~ ^[A-Za-z]:/ ]]; then
        p="/$p"
    fi
    if command -v cygpath >/dev/null 2>&1 && [[ "$p" =~ ^[A-Za-z]: ]]; then
        cygpath -u "$p"
    else
        printf '%s' "$p"
    fi
}

# 로컬 파일 경로를 Spring ResourceLoader가 읽는 file: URI로 정규화한다
fs_path_to_spring_uri() {
    local p=$1
    if command -v cygpath >/dev/null 2>&1; then
        printf 'file:///%s' "$(cygpath -m "$p")"
    else
        printf 'file:%s' "$p"
    fi
}

# init-local-keys.sh를 실행한다. 쉘 환경 변수로 JWT 키 경로를 모두 따로 지정했으면 모의 금융망 키만 확인한다.
# cp .env.example .env 직후(예시 값 <내계정> 포함)에도 없는 키·토큰을 자동 초기화하며, 이미 설정된 키와 토큰은 유지된다.
if [ -z "${JWT_PRIVATE_KEY_LOCATION:-}" ] || [ -z "${JWT_USER_PUBLIC_KEY_LOCATION:-}" ] \
    || [ -z "${JWT_ADMIN_PRIVATE_KEY_LOCATION:-}" ] || [ -z "${JWT_ADMIN_PUBLIC_KEY_LOCATION:-}" ]; then
    sh "$here/init-local-keys.sh" || exit 1
else
    sh "$here/init-local-keys.sh" --mock-keys || exit 1
fi

local_db_pw=$(read_env_setting LOCAL_DB_PASSWORD)
local_db_port=$(read_env_setting LOCAL_DB_PORT)
local_openbank_db_port=$(read_env_setting LOCAL_OPENBANK_DB_PORT)
local_bank_db_port=$(read_env_setting LOCAL_BANK_DB_PORT)
jwt_priv_raw=$(read_env_setting JWT_PRIVATE_KEY_LOCATION)
jwt_pub_raw=$(read_env_setting JWT_USER_PUBLIC_KEY_LOCATION)
jwt_admin_priv_raw=$(read_env_setting JWT_ADMIN_PRIVATE_KEY_LOCATION)
jwt_admin_pub_raw=$(read_env_setting JWT_ADMIN_PUBLIC_KEY_LOCATION)
service_token=$(read_env_setting SERVICE_TOKEN)
portone_secret=$(read_env_setting PORTONE_API_SECRET)
portone_store_id=$(read_env_setting PORTONE_STORE_ID)
openbanking_api_key=$(read_env_setting MOCK_OPENBANKING_API_KEY)
openbanking_enc_key=$(read_env_setting MOCK_OPENBANKING_ACCOUNT_ENC_KEY)
openbanking_hash_key=$(read_env_setting MOCK_OPENBANKING_ACCOUNT_HASH_KEY)
bank_api_key=$(read_env_setting MOCK_BANK_API_KEY)
# 시드 이름은 실명이라 값을 화면에 찍지 않는다. 빈 칸은 이름만 모아 아래에서 알린다
seed_env=()
seed_missing=
for n in 01 02 03 04 05 06 07 08; do
    v=$(read_env_setting "SEED_NAME_$n")
    if [ -n "$v" ]; then seed_env+=("SEED_NAME_$n=$v"); else seed_missing="$seed_missing SEED_NAME_$n"; fi
done

jwt_priv_uri=
jwt_pub_uri=
jwt_admin_priv_uri=
jwt_admin_pub_uri=
user_verified_pub=
admin_verified_pub=

validate_jwt_pair() {
    local label=$1 priv_var=$2 pub_var=$3 priv_raw=$4 pub_raw=$5
    local out_priv_uri_var=$6 out_pub_uri_var=$7 out_pub_pem_var=$8

    if [ -z "$priv_raw" ]; then
        echo "오류: ${priv_var}이 설정되지 않았다."
        echo "해결: infrastructure/local/.env에 ${priv_var}을 지정하거나 './init-local-keys.sh'를 실행한다."
        exit 1
    fi
    if [ -z "$pub_raw" ]; then
        echo "오류: ${pub_var}이 설정되지 않았다."
        echo "해결: infrastructure/local/.env에 ${pub_var}을 지정하거나 './init-local-keys.sh'를 실행한다."
        exit 1
    fi

    local priv_fs pub_fs derived_pub configured_pub
    priv_fs=$(uri_to_fs_path "$priv_raw")
    pub_fs=$(uri_to_fs_path "$pub_raw")

    if [ ! -f "$priv_fs" ]; then
        echo "오류: ${label} JWT 개인키 파일을 찾을 수 없다 ($priv_raw)."
        echo "해결: infrastructure/local/.env의 ${priv_var} 경로를 확인하거나 './init-local-keys.sh'를 실행한다."
        exit 1
    fi
    if [ ! -f "$pub_fs" ]; then
        echo "오류: ${label} JWT 공개키 파일을 찾을 수 없다 ($pub_raw)."
        echo "해결: infrastructure/local/.env의 ${pub_var} 경로를 확인하거나 './init-local-keys.sh'를 실행한다."
        exit 1
    fi

    derived_pub=$(openssl pkey -in "$priv_fs" -pubout 2>/dev/null | tr -d '\r')
    if [ -z "$derived_pub" ]; then
        echo "오류: ${label} JWT 개인키 PEM을 읽지 못했다 ($priv_raw)."
        echo "해결: PKCS#8 RSA 개인키 파일인지 확인하고, infrastructure/local/.env의 ${priv_var}을 고치거나 './init-local-keys.sh --force'로 다시 만든다."
        exit 1
    fi

    configured_pub=$(openssl pkey -pubin -in "$pub_fs" -pubout 2>/dev/null | tr -d '\r')
    if [ -z "$configured_pub" ]; then
        echo "오류: ${label} JWT 공개키 PEM을 읽지 못했다 ($pub_raw)."
        echo "해결: X.509 RSA 공개키 파일인지 확인하고, infrastructure/local/.env의 ${pub_var}을 고치거나 './init-local-keys.sh --force'로 다시 만든다."
        exit 1
    fi

    if [ "$derived_pub" != "$configured_pub" ]; then
        echo "오류: ${label} JWT 개인키와 공개키가 서로 다른 키 쌍이다."
        echo "해결: infrastructure/local/.env의 ${priv_var}과 ${pub_var}이 같은 키 쌍을 가리키도록 고치거나 './init-local-keys.sh --force'로 재생성한다."
        exit 1
    fi

    printf -v "$out_priv_uri_var" '%s' "$(fs_path_to_spring_uri "$priv_fs")"
    printf -v "$out_pub_uri_var" '%s' "$(fs_path_to_spring_uri "$pub_fs")"
    printf -v "$out_pub_pem_var" '%s' "$configured_pub"
}

# user·admin·gateway를 띄울 때는 시작 전에 해당 JWT 키 존재 여부와 개인키·공개키 쌍 일치, 회원/관리자 키 분리를 검증한다
need_user_jwt=0
need_admin_jwt=0
case $skip in *",user,"*) ;; *) need_user_jwt=1 ;; esac
case $skip in *",admin,"*) ;; *) need_admin_jwt=1 ;; esac
case $skip in *",gateway,"*) ;; *) need_user_jwt=1; need_admin_jwt=1 ;; esac

if [ "$need_user_jwt" -eq 1 ] || [ "$need_admin_jwt" -eq 1 ]; then
    command -v openssl >/dev/null 2>&1 || {
        echo '오류: JWT 키 검증에 필요한 openssl을 찾지 못했다. Windows는 Git Bash, macOS는 기본 터미널에서 실행한다.'
        exit 1
    }
fi

if [ "$need_user_jwt" -eq 1 ]; then
    validate_jwt_pair "회원" JWT_PRIVATE_KEY_LOCATION JWT_USER_PUBLIC_KEY_LOCATION \
        "$jwt_priv_raw" "$jwt_pub_raw" jwt_priv_uri jwt_pub_uri user_verified_pub
fi

if [ "$need_admin_jwt" -eq 1 ]; then
    validate_jwt_pair "관리자" JWT_ADMIN_PRIVATE_KEY_LOCATION JWT_ADMIN_PUBLIC_KEY_LOCATION \
        "$jwt_admin_priv_raw" "$jwt_admin_pub_raw" jwt_admin_priv_uri jwt_admin_pub_uri admin_verified_pub
fi

if [ "$need_user_jwt" -eq 1 ] && [ "$need_admin_jwt" -eq 1 ]; then
    if [ "$user_verified_pub" = "$admin_verified_pub" ]; then
        echo '오류: 회원 JWT 키 쌍과 관리자 JWT 키 쌍이 동일하다.'
        echo "해결: 서로 다른 키 쌍을 가리키도록 infrastructure/local/.env를 수정하거나 './init-local-keys.sh --force'로 재생성한다."
        exit 1
    fi
    echo '사전 검증 통과: 회원·관리자 JWT 키 두 쌍 일치 및 상호 분리 확인 완료'
elif [ "$need_user_jwt" -eq 1 ]; then
    echo '사전 검증 통과: 회원 JWT 개인키·공개키 쌍 일치 확인 완료'
elif [ "$need_admin_jwt" -eq 1 ]; then
    echo '사전 검증 통과: 관리자 JWT 개인키·공개키 쌍 일치 확인 완료'
fi

if [ -z "$service_token" ] || [ "$service_token" = "local-dev-service-token-change-me" ]; then
    echo "안내: SERVICE_TOKEN이 비어 있거나 예시 값이다. 내부 API(/internal/**)를 검증하려면 infrastructure/local/.env의 SERVICE_TOKEN을 설정하거나 './init-local-keys.sh'를 실행한다."
fi

if [ -n "$seed_missing" ]; then
    echo "경고: 시드 이름이 비어 있다:$seed_missing"
    echo "      DB 표가 비어 있으면 open-banking · bank-a · bank-b가 뜨지 않는다. infrastructure/local/.env에 8칸을 모두 채운다."
fi

# jar는 Java 21로 빌드된다. JAVA_HOME이 21 미만이면 macOS(/usr/libexec/java_home · Homebrew · SDKMAN)와 IntelliJ 등이 받아 둔 JDK에서 21 이상을 찾는다
jdk=
mac_jdk21=
if [ -x /usr/libexec/java_home ]; then
    mac_jdk21=$(/usr/libexec/java_home -v 21+ 2>/dev/null || true)
fi
for h in "$JAVA_HOME" "$mac_jdk21" ~/.jdks/* ~/Library/Java/JavaVirtualMachines/*/Contents/Home /Library/Java/JavaVirtualMachines/*/Contents/Home /opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home /opt/homebrew/opt/openjdk/libexec/openjdk.jdk/Contents/Home /usr/local/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home /usr/local/opt/openjdk/libexec/openjdk.jdk/Contents/Home ~/.sdkman/candidates/java/*; do
    [ -n "$h" ] && [ -x "$h/bin/java" ] || continue
    v=$(sed -n 's/^JAVA_VERSION="\([0-9]*\).*/\1/p' "$h/release" 2>/dev/null)
    if [ -n "$v" ] && [ "$v" -ge 21 ]; then jdk=$h; break; fi
done
[ -n "$jdk" ] || { echo 'JDK 21 이상을 찾지 못했다. JAVA_HOME을 JDK 21 폴더로 맞춘다'; exit 1; }
export JAVA_HOME=$jdk

# local-init·silo-init은 1회 실행 후 종료되므로 --wait 대상에서 제외하고 상시 컨테이너만 대기한다
docker compose up -d --wait mariadb mariadb-openbank mariadb-bank postgres-ai valkey broker silo || { echo 'Compose를 띄우지 못했다. docker compose ps로 상태를 본다'; exit 1; }
# document-service 기동 전에 Silo contracts 버킷 생성 및 버전 관리 활성화를 완료한다
docker compose up --no-deps --exit-code-from silo-init silo-init || { echo 'Silo contracts 버킷 초기화에 실패했다. docker compose logs silo-init으로 확인한다'; exit 1; }
mkdir -p logs
started=
built=
# 서비스마다 프로세스 그룹을 따로 만든다. dev-down은 그룹째 끄고, 이 창을 닫아도 서비스는 꺼지지 않는다
set -m

for a in $apps; do
    IFS=: read -r name port debug <<< "$a"
    case $skip in *",$name,"*) echo "$name 건너뜀(--skip)"; continue ;; esac
    # IntelliJ 등에서 이미 띄운 서비스는 그대로 둔다. 응답 코드와 상관없이 연결되면 떠 있는 것
    if curl -s -o /dev/null -m 2 "http://localhost:$port"; then echo "$name 건너뜀(포트 $port 사용 중)"; continue; fi
    repo="$root/$name-service" profiles=local
    case $name in bank-*) repo="$root/bank-service" profiles="local,$name" ;; esac
    [ -d "$repo" ] || { echo "$repo 없음 - 건너뜀"; continue; }

    # bank-a에서 빌드했으면 bank-b는 같은 jar를 쓴다
    if [ "$repo" != "$built" ]; then
        echo "$name 빌드"
        # gradlew에 실행 권한이 없는 저장소가 있어 sh로 실행한다
        (cd "$repo" && sh ./gradlew bootJar -q) || { echo "$name 빌드 실패 - 건너뜀"; continue; }
        built=$repo
    fi

    # 서비스별 최소 권한 환경 변수 구성(불필요한 키·시크릿이 다른 서비스로 전달되지 않게 차단)
    svc_env=()
    [ -n "$local_db_pw" ] && svc_env+=("LOCAL_DB_PASSWORD=$local_db_pw")
    [ -n "$local_db_port" ] && svc_env+=("LOCAL_DB_PORT=$local_db_port")
    case "$name" in
        user)
            svc_env+=("JWT_PRIVATE_KEY_LOCATION=$jwt_priv_uri")
            [ -n "$service_token" ] && svc_env+=("SERVICE_TOKEN=$service_token")
            [ -n "$portone_secret" ] && svc_env+=("PORTONE_API_SECRET=$portone_secret")
            [ -n "$portone_store_id" ] && svc_env+=("PORTONE_STORE_ID=$portone_store_id")
            ;;
        admin)
            svc_env+=("JWT_ADMIN_PRIVATE_KEY_LOCATION=$jwt_admin_priv_uri")
            [ -n "$service_token" ] && svc_env+=("SERVICE_TOKEN=$service_token")
            ;;
        gateway)
            svc_env+=("JWT_USER_PUBLIC_KEY_LOCATION=$jwt_pub_uri")
            svc_env+=("JWT_ADMIN_PUBLIC_KEY_LOCATION=$jwt_admin_pub_uri")
            ;;
        trade)
            [ -n "$service_token" ] && svc_env+=("SERVICE_TOKEN=$service_token")
            svc_env+=("OPENBANKING_BASE_URL=http://localhost:8088")
            # 보내는 쪽(trade)과 받는 쪽(open-banking)은 변수 이름만 다르고 값은 같다
            [ -n "$openbanking_api_key" ] && svc_env+=("OPENBANKING_API_KEY=$openbanking_api_key")
            ;;
        open-banking)
            [ -n "$service_token" ] && svc_env+=("SERVICE_TOKEN=$service_token")
            [ -n "$local_openbank_db_port" ] && svc_env+=("LOCAL_OPENBANK_DB_PORT=$local_openbank_db_port")
            [ -n "$openbanking_api_key" ] && svc_env+=("MOCK_OPENBANKING_API_KEY=$openbanking_api_key")
            [ -n "$openbanking_enc_key" ] && svc_env+=("MOCK_OPENBANKING_ACCOUNT_ENC_KEY=$openbanking_enc_key")
            [ -n "$openbanking_hash_key" ] && svc_env+=("MOCK_OPENBANKING_ACCOUNT_HASH_KEY=$openbanking_hash_key")
            [ -n "$bank_api_key" ] && svc_env+=("MOCK_BANK_API_KEY=$bank_api_key")
            svc_env+=("MOCK_BANK_A_URL=http://localhost:8091" "MOCK_BANK_B_URL=http://localhost:8092")
            svc_env+=("${seed_env[@]}")
            ;;
        bank-a|bank-b)
            svc_env+=("SERVER_PORT=$port")
            [ -n "$local_bank_db_port" ] && svc_env+=("LOCAL_BANK_DB_PORT=$local_bank_db_port")
            [ -n "$bank_api_key" ] && svc_env+=("MOCK_BANK_API_KEY=$bank_api_key")
            svc_env+=("${seed_env[@]}")
            ;;
        contract|notification|document)
            [ -n "$service_token" ] && svc_env+=("SERVICE_TOKEN=$service_token")
            ;;
    esac

    # 디버그 포트는 127.0.0.1에만 연다. JDWP는 붙은 쪽이 아무 코드나 실행할 수 있어 밖으로 열면 안 된다
    (cd "$repo" && exec nohup env \
        -u JWT_PRIVATE_KEY_LOCATION \
        -u JWT_PUBLIC_KEY_LOCATION \
        -u JWT_USER_PUBLIC_KEY_LOCATION \
        -u JWT_ADMIN_PRIVATE_KEY_LOCATION \
        -u JWT_ADMIN_PUBLIC_KEY_LOCATION \
        -u SERVICE_TOKEN \
        -u PORTONE_API_SECRET \
        -u PORTONE_STORE_ID \
        -u SERVER_PORT \
        -u LOCAL_OPENBANK_DB_PORT \
        -u LOCAL_BANK_DB_PORT \
        -u OPENBANKING_BASE_URL \
        -u OPENBANKING_API_KEY \
        -u MOCK_OPENBANKING_API_KEY \
        -u MOCK_OPENBANKING_ACCOUNT_ENC_KEY \
        -u MOCK_OPENBANKING_ACCOUNT_HASH_KEY \
        -u MOCK_BANK_API_KEY \
        -u MOCK_BANK_A_URL \
        -u MOCK_BANK_B_URL \
        -u SEED_NAME_01 -u SEED_NAME_02 -u SEED_NAME_03 -u SEED_NAME_04 \
        -u SEED_NAME_05 -u SEED_NAME_06 -u SEED_NAME_07 -u SEED_NAME_08 \
        "${svc_env[@]}" \
        "$jdk/bin/java" "-agentlib:jdwp=transport=dt_socket,server=y,suspend=n,address=127.0.0.1:$debug" \
        -jar build/libs/app.jar "--spring.profiles.active=$profiles" < /dev/null > "$here/logs/$name.log" 2> "$here/logs/$name.err.log") &
    echo "$name $!" >> logs/pids
    started="$started $name:$port:$debug:$!"

    if [ $logs = 1 ]; then
        # 새 창을 여는 방법만 OS마다 다르다(Git Bash는 mintty, 맥은 터미널 앱)
        if command -v mintty > /dev/null; then
            mintty -t "$name" -e bash ./dev-up.sh --tail "$name" &
        elif command -v osascript > /dev/null; then
            osascript -e 'on run argv' \
                -e 'tell app "Terminal" to do script (quoted form of (item 1 of argv)) & " --tail " & (quoted form of (item 2 of argv))' \
                -e 'end run' \
                -- "$here/dev-up.sh" "$name" > /dev/null || echo "안내: $name 로그 창을 열지 못했다(macOS 자동화 권한 확인, 로그는 logs/$name.log)"
        fi
    fi
done

# 다 뜰 때까지 기다린다(최대 3분). 먼저 꺼진 프로세스는 바로 실패로 본다
end=$((SECONDS + 180))
printf '\n%-13s %-5s %-6s %s\n' Name Port Debug State
for a in $started; do
    IFS=: read -r name port debug pid <<< "$a"
    state=실패
    while [ $SECONDS -lt $end ] && kill -0 "$pid" 2>/dev/null; do
        if curl -s -m 2 "http://localhost:$port/actuator/health" | grep -q '"UP"'; then state=UP; break; fi
        sleep 2
    done
    printf '%-13s %-5s %-6s %s\n' "$name" "$port" "$debug" "$state"
done
