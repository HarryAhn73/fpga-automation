#!/bin/bash
#============================================================================
# history.sh - 테스트 이력 조회
#
# 사용법:
#   ./history.sh          # 전체 이력
#   ./history.sh 5        # 최근 5건
#============================================================================

RESULTS_DIR="$(dirname "$0")/results"
LIMIT="${1:-0}"

if [ ! -d "$RESULTS_DIR" ]; then
    echo "결과 디렉토리 없음: $RESULTS_DIR"
    exit 1
fi

echo "========================================"
echo " FPGA Ping Test 이력"
echo " $(date '+%Y-%m-%d %H:%M:%S')"
echo "========================================"
echo ""

# 리포트 파일 기준 이력 (최신순)
REPORTS=$(ls -t "$RESULTS_DIR"/report_*.md 2>/dev/null)

if [ -z "$REPORTS" ]; then
    echo "(테스트 이력 없음)"
    exit 0
fi

COUNT=0
while IFS= read -r report; do
    COUNT=$((COUNT + 1))
    [ "$LIMIT" -gt 0 ] 2>/dev/null && [ "$COUNT" -gt "$LIMIT" ] && break

    # 리포트에서 핵심 정보 추출
    TIMESTAMP=$(basename "$report" | sed 's/report_\(.*\)\.md/\1/')
    VERDICT=$(grep '종합 판정' "$report" | head -1 | sed 's/.*\*\*\(.*\)\*\*.*/\1/')
    ARP_REP=$(grep 'ARP Reply' "$report" | head -1 | grep -oP '\| \K\d+' | head -1)
    ICMP_REP=$(grep 'ICMP Echo Reply' "$report" | head -1 | grep -oP '\| \K\d+' | head -1)
    MALFORMED=$(grep 'Malformed' "$report" | head -1 | grep -oP '\| \K\d+' | head -1)

    # 날짜 포맷 변환
    DATE_FMT=$(echo "$TIMESTAMP" | sed 's/\(....\)\(..\)\(..\)_\(..\)\(..\)\(..\)/\1-\2-\3 \4:\5:\6/')

    printf "  #%-3d %-19s  %-20s  ARP=%s  ICMP=%s  Malformed=%s\n" \
        "$COUNT" "$DATE_FMT" "$VERDICT" "${ARP_REP:-?}" "${ICMP_REP:-?}" "${MALFORMED:-?}"
done <<< "$REPORTS"

echo ""
echo "전체 테스트: $(echo "$REPORTS" | wc -l)건"

# 디스크 사용량
DISK=$(du -sh "$RESULTS_DIR" 2>/dev/null | cut -f1)
echo "결과 폴더 용량: $DISK"
echo ""
