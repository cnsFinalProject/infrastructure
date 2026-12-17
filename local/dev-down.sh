#!/usr/bin/env bash
# dev-up.sh가 띄운 서비스와 --logs 로그 창만 끈다. IntelliJ로 띄운 서비스와 Compose(DB · Valkey · Kafka)는 그대로 둔다
# Compose까지 멈추려면 이어서 docker compose stop
cd "$(dirname "$0")" || exit 1
[ -f logs/pids ] || { echo 'dev-up으로 띄운 프로세스가 없다'; exit 0; }

while read -r name pid; do
    # 그사이 같은 번호를 다른 프로그램이 받았을 수 있어 java일 때만 프로세스 그룹째 끈다
    ps -p "$pid" | grep -q java && kill -- "-$pid" && echo "$name 종료"
done < logs/pids
# 로그 창은 이 파일이 없어지면 스스로 닫힌다
rm logs/pids
