#!/bin/bash
#============================================================================
# ping_test.sh - FPGA Ping 테스트 실행 및 결과 수집
#
# 사용법:
#   ./ping_test.sh            # 기본: 10회 ping
#   ./ping_test.sh 30         # 30회 ping
#   ./ping_test.sh 0          # 무한 ping (Ctrl+C로 중지)
#============================================================================

RESULTS_DIR="$(dirname "$0")/results"
FPGA_IP="192.168.1.10"
TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG_FILE="${RESULTS_DIR}/ping_${TIMESTAMP}.log"

mkdir -p "$RESULTS_DIR"

COUNT="${1:-10}"
if [ "$COUNT" = "0" ]; then
    PING_OPT="-t"
    COUNT_DESC="무한 (Ctrl+C로 중지)"
else
    PING_OPT="-n $COUNT"
    COUNT_DESC="${COUNT}회"
fi

{
    echo "========================================"
    echo " FPGA Ping Test"
    echo " 시작: $(date '+%Y-%m-%d %H:%M:%S')"
    echo " 대상: $FPGA_IP"
    echo " 횟수: $COUNT_DESC"
    echo "========================================"
    echo ""

    # ARP 테이블 초기 상태
    echo "--- ARP 테이블 (테스트 전) ---"
    arp -a 2>/dev/null | grep -i "$FPGA_IP" || echo "  (FPGA IP 항목 없음)"
    echo ""

    # ARP 캐시 삭제 (관리자 권한 필요)
    echo "--- ARP 캐시 삭제 시도 ---"
    arp -d "$FPGA_IP" 2>&1 || echo "  (관리자 권한 필요 - 수동 삭제: arp -d $FPGA_IP)"
    echo ""

    # Ping 실행
    echo "--- Ping 실행 ---"
    ping $PING_OPT -w 2000 "$FPGA_IP" 2>&1
    PING_EXIT=$?
    echo ""
    echo "Ping 종료 코드: $PING_EXIT"
    echo ""

    # ARP 테이블 최종 상태
    echo "--- ARP 테이블 (테스트 후) ---"
    arp -a 2>/dev/null | grep -i "$FPGA_IP" || echo "  (FPGA IP 항목 없음)"
    echo ""

    # 판정
    echo "========================================"
    echo " 판정"
    echo "========================================"
    if [ $PING_EXIT -eq 0 ]; then
        echo "  [PASS] Ping 응답 수신됨"
    else
        echo "  [FAIL] Ping 응답 없음 (exit=$PING_EXIT)"
    fi

    # ARP 확인
    ARP_ENTRY=$(arp -a 2>/dev/null | grep -i "$FPGA_IP")
    if [ -n "$ARP_ENTRY" ]; then
        echo "  [INFO] ARP 항목: $ARP_ENTRY"
        if echo "$ARP_ENTRY" | grep -qi "02-00-00-00-00-01"; then
            echo "  [PASS] FPGA MAC 주소 정상 (02-00-00-00-00-01)"
        else
            echo "  [WARN] MAC 주소 불일치 - FPGA MAC 확인 필요"
        fi
    else
        echo "  [FAIL] ARP 테이블에 FPGA 항목 없음 (ARP Reply 미수신)"
    fi

    echo ""
    echo " 종료: $(date '+%Y-%m-%d %H:%M:%S')"
    echo "========================================"
} 2>&1 | tee "$LOG_FILE"

echo ""
echo "결과 저장: $LOG_FILE"
