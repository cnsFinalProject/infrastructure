#!/usr/bin/env bash
# dev-up.sh가 띄운 서비스와 --logs 로그 창만 끈다. IntelliJ로 띄운 서비스와 Compose(DB · Valkey · Kafka)는 그대로 둔다
# Compose까지 멈추려면 이어서 docker compose stop
cd "$(dirname "$0")" || exit 1
[ -f logs/pids ] || { echo 'dev-up으로 띄운 프로세스가 없다'; exit 0; }

remaining=
while read -r name pid; do
    [ -n "$pid" ] || continue
    # 프로세스 존재 여부 확인: 조회 자체가 안 되고 시그널도 불가능하면 이미 종료된 PID로 본다
    ps_out=$(ps -p "$pid" 2>/dev/null || true)
    if ! printf '%s\n' "$ps_out" | grep -qw "$pid"; then
        if kill -0 "$pid" 2>/dev/null; then
            echo "경고: $name(PID $pid) 상태 조회 실패 - 수동 확인 필요" >&2
            remaining="${remaining}${name} ${pid}"$'\n'
        fi
        continue
    fi
    # 그사이 같은 번호를 다른 프로그램이 받았을 수 있어 java일 때만 프로세스 그룹째 끈다
    if printf '%s\n' "$ps_out" | grep -q java; then
        if kill -- "-$pid" 2>/dev/null; then
            echo "$name 종료"
        else
            echo "경고: $name(PID $pid) 종료 실패" >&2
            remaining="${remaining}${name} ${pid}"$'\n'
        fi
    fi
done < logs/pids
# 로그 창은 이 파일이 없어지면 스스로 닫힌다. 종료 실패한 프로세스가 있으면 재시도할 수 있게 남긴다
if [ -n "$remaining" ]; then
    printf '%s' "$remaining" > logs/pids
    exit 1
fi
rm -f logs/pids
