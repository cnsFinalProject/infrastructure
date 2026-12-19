#!/usr/bin/env bash
# 로컬 통합 실행: Compose(DB · Valkey · Kafka)를 띄우고 서비스 7개와 gateway를 jar로 띄운다. Windows는 Git Bash, 맥은 터미널에서 실행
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
apps="user:8089:5005 contract:8082:5006 trade:8083:5007 notification:8084:5008 admin:8085:5009 document:8086:5010 open-banking:8088:5011 gateway:8080:5012"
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

# .env가 없거나 키가 아직 준비되지 않았으면(환경 변수 오버라이드 없는 초기 상태) 없는 항목만 자동 초기화한다
if [ ! -f "$here/.env" ]; then
    sh "$here/init-local-keys.sh" || exit 1
elif [ -z "${JWT_PRIVATE_KEY_LOCATION:-}" ] && [ -z "${JWT_PUBLIC_KEY_LOCATION:-}" ]; then
    _cur_priv=$(sed -n 's/^JWT_PRIVATE_KEY_LOCATION=//p' "$here/.env" | tail -n 1 | tr -d '\r')
    _cur_pub=$(sed -n 's/^JWT_PUBLIC_KEY_LOCATION=//p' "$here/.env" | tail -n 1 | tr -d '\r')
    if [ -z "$_cur_priv" ] && [ -z "$_cur_pub" ]; then
        sh "$here/init-local-keys.sh" || exit 1
    fi
fi

local_db_pw=$(read_env_setting LOCAL_DB_PASSWORD)
local_db_port=$(read_env_setting LOCAL_DB_PORT)
jwt_priv_raw=$(read_env_setting JWT_PRIVATE_KEY_LOCATION)
jwt_pub_raw=$(read_env_setting JWT_PUBLIC_KEY_LOCATION)
service_token=$(read_env_setting SERVICE_TOKEN)
portone_secret=$(read_env_setting PORTONE_API_SECRET)
portone_store_id=$(read_env_setting PORTONE_STORE_ID)

jwt_priv_uri=
jwt_pub_uri=

# user 또는 gateway를 띄울 때는 시작 전에 JWT 키 존재 여부와 개인키·공개키 쌍 일치를 검증한다
need_jwt=0
case $skip in *",user,"*) ;; *) need_jwt=1 ;; esac
case $skip in *",gateway,"*) ;; *) need_jwt=1 ;; esac

if [ "$need_jwt" -eq 1 ]; then
    command -v openssl >/dev/null 2>&1 || {
        echo '오류: JWT 키 검증에 필요한 openssl을 찾지 못했다. Windows는 Git Bash, macOS는 기본 터미널에서 실행한다.'
        exit 1
    }

    if [ -z "$jwt_priv_raw" ]; then
        echo '오류: JWT_PRIVATE_KEY_LOCATION이 설정되지 않았다.'
        echo "해결: infrastructure/local/.env에 JWT_PRIVATE_KEY_LOCATION을 지정하거나 './init-local-keys.sh'를 실행한다."
        exit 1
    fi
    if [ -z "$jwt_pub_raw" ]; then
        echo '오류: JWT_PUBLIC_KEY_LOCATION이 설정되지 않았다.'
        echo "해결: infrastructure/local/.env에 JWT_PUBLIC_KEY_LOCATION을 지정하거나 './init-local-keys.sh'를 실행한다."
        exit 1
    fi

    jwt_priv_fs=$(uri_to_fs_path "$jwt_priv_raw")
    jwt_pub_fs=$(uri_to_fs_path "$jwt_pub_raw")

    if [ ! -f "$jwt_priv_fs" ]; then
        echo "오류: JWT 개인키 파일을 찾을 수 없다 ($jwt_priv_raw)."
        echo "해결: infrastructure/local/.env의 JWT_PRIVATE_KEY_LOCATION 경로를 확인하거나 './init-local-keys.sh'를 실행한다."
        exit 1
    fi
    if [ ! -f "$jwt_pub_fs" ]; then
        echo "오류: JWT 공개키 파일을 찾을 수 없다 ($jwt_pub_raw)."
        echo "해결: infrastructure/local/.env의 JWT_PUBLIC_KEY_LOCATION 경로를 확인하거나 './init-local-keys.sh'를 실행한다."
        exit 1
    fi

    derived_pub=$(openssl pkey -in "$jwt_priv_fs" -pubout 2>/dev/null | tr -d '\r')
    if [ -z "$derived_pub" ]; then
        echo "오류: JWT 개인키 PEM을 읽지 못했다 ($jwt_priv_raw)."
        echo "해결: PKCS#8 RSA 개인키 파일인지 확인하고, infrastructure/local/.env의 JWT_PRIVATE_KEY_LOCATION을 고치거나 './init-local-keys.sh --force'로 다시 만든다."
        exit 1
    fi

    configured_pub=$(openssl pkey -pubin -in "$jwt_pub_fs" -pubout 2>/dev/null | tr -d '\r')
    if [ -z "$configured_pub" ]; then
        echo "오류: JWT 공개키 PEM을 읽지 못했다 ($jwt_pub_raw)."
        echo "해결: X.509 RSA 공개키 파일인지 확인하고, infrastructure/local/.env의 JWT_PUBLIC_KEY_LOCATION을 고치거나 './init-local-keys.sh --force'로 다시 만든다."
        exit 1
    fi

    if [ "$derived_pub" != "$configured_pub" ]; then
        echo '오류: JWT 개인키와 공개키가 서로 다른 키 쌍이다.'
        echo "해결: infrastructure/local/.env의 JWT_PRIVATE_KEY_LOCATION과 JWT_PUBLIC_KEY_LOCATION이 같은 키 쌍을 가리키도록 고치거나 './init-local-keys.sh --force'로 재생성한다."
        exit 1
    fi

    jwt_priv_uri=$(fs_path_to_spring_uri "$jwt_priv_fs")
    jwt_pub_uri=$(fs_path_to_spring_uri "$jwt_pub_fs")
    echo '사전 검증 통과: JWT 개인키·공개키 쌍 일치 확인 완료'
fi

if [ -z "$service_token" ] || [ "$service_token" = "local-dev-service-token-change-me" ]; then
    echo "안내: SERVICE_TOKEN이 비어 있거나 예시 값이다. 내부 API(/internal/**)를 검증하려면 infrastructure/local/.env의 SERVICE_TOKEN을 설정하거나 './init-local-keys.sh'를 실행한다."
fi

# jar는 Java 21로 빌드된다. JAVA_HOME이 21 미만이면 IntelliJ 등이 받아 둔 JDK에서 21 이상을 찾는다
jdk=
for h in "$JAVA_HOME" ~/.jdks/* ~/Library/Java/JavaVirtualMachines/*/Contents/Home /Library/Java/JavaVirtualMachines/*/Contents/Home; do
    v=$(sed -n 's/^JAVA_VERSION="\([0-9]*\).*/\1/p' "$h/release" 2>/dev/null)
    if [ -n "$v" ] && [ "$v" -ge 21 ]; then jdk=$h; break; fi
done
[ -n "$jdk" ] || { echo 'JDK 21 이상을 찾지 못했다. JAVA_HOME을 JDK 21 폴더로 맞춘다'; exit 1; }
export JAVA_HOME=$jdk

docker compose up -d --wait mariadb mariadb-openbank mariadb-bank postgres-ai valkey broker || { echo 'Compose를 띄우지 못했다. docker compose ps로 상태를 본다'; exit 1; }
mkdir -p logs
started=
# 서비스마다 프로세스 그룹을 따로 만든다. dev-down은 그룹째 끄고, 이 창을 닫아도 서비스는 꺼지지 않는다
set -m

for a in $apps; do
    IFS=: read -r name port debug <<< "$a"
    case $skip in *",$name,"*) echo "$name 건너뜀(--skip)"; continue ;; esac
    # IntelliJ 등에서 이미 띄운 서비스는 그대로 둔다. 응답 코드와 상관없이 연결되면 떠 있는 것
    if curl -s -o /dev/null -m 2 "http://localhost:$port"; then echo "$name 건너뜀(포트 $port 사용 중)"; continue; fi
    repo="$root/$name-service"
    [ -d "$repo" ] || { echo "$repo 없음 - 건너뜀"; continue; }

    echo "$name 빌드"
    (cd "$repo" && ./gradlew bootJar -q) || { echo "$name 빌드 실패 - 건너뜀"; continue; }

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
        gateway)
            svc_env+=("JWT_PUBLIC_KEY_LOCATION=$jwt_pub_uri")
            ;;
        contract|trade|notification|admin|document|open-banking)
            [ -n "$service_token" ] && svc_env+=("SERVICE_TOKEN=$service_token")
            ;;
    esac

    # 디버그 포트는 127.0.0.1에만 연다. JDWP는 붙은 쪽이 아무 코드나 실행할 수 있어 밖으로 열면 안 된다
    (cd "$repo" && exec nohup env \
        -u JWT_PRIVATE_KEY_LOCATION \
        -u JWT_PUBLIC_KEY_LOCATION \
        -u SERVICE_TOKEN \
        -u PORTONE_API_SECRET \
        -u PORTONE_STORE_ID \
        "${svc_env[@]}" \
        "$jdk/bin/java" "-agentlib:jdwp=transport=dt_socket,server=y,suspend=n,address=127.0.0.1:$debug" \
        -jar build/libs/app.jar --spring.profiles.active=local < /dev/null > "$here/logs/$name.log" 2> "$here/logs/$name.err.log") &
    echo "$name $!" >> logs/pids
    started="$started $name:$port:$debug:$!"

    if [ $logs = 1 ]; then
        # 새 창을 여는 방법만 OS마다 다르다(Git Bash는 mintty, 맥은 터미널 앱)
        if command -v mintty > /dev/null; then mintty -t "$name" -e bash ./dev-up.sh --tail "$name" &
        else osascript -e "tell app \"Terminal\" to do script \"'$here/dev-up.sh' --tail $name\"" > /dev/null; fi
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
