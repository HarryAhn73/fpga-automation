#!/bin/bash
#============================================================================
# full_test.sh - FPGA 통합 테스트 (패킷 캡처 + Ping 동시 실행)
#
# 사용법:
#   ./full_test.sh <인터페이스번호>
#   ./full_test.sh              # 인터페이스 목록 표시
#
# 동작:
#   1. tshark 백그라운드 캡처 시작
#   2. 3초 대기 (캡처 안정화)
#   3. Ping 10회 실행
#   4. 캡처 종료
#   5. 결과 분석 + 리포트 생성
#============================================================================

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TSHARK="/c/Program Files/Wireshark/tshark.exe"
RESULTS_DIR="${SCRIPT_DIR}/results"
FPGA_IP="192.168.1.10"
FPGA_MAC="02:00:00:00:00:01"
TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
REPORT_FILE="${RESULTS_DIR}/report_${TIMESTAMP}.md"
PCAP_FILE="${RESULTS_DIR}/capture_${TIMESTAMP}.pcapng"
PING_LOG="${RESULTS_DIR}/ping_${TIMESTAMP}.log"

mkdir -p "$RESULTS_DIR"

# 인터페이스 확인
if [ -z "$1" ]; then
    echo "=== 사용 가능한 네트워크 인터페이스 ==="
    "$TSHARK" -D 2>/dev/null
    echo ""
    echo "사용법: $0 <인터페이스번호>"
    echo "예시:   $0 5"
    exit 0
fi

IFACE="$1"
PING_COUNT="${2:-10}"

echo "========================================"
echo " FPGA 통합 테스트 시작"
echo " $(date '+%Y-%m-%d %H:%M:%S')"
echo "========================================"

# 1단계: tshark 백그라운드 캡처
echo "[1/5] 패킷 캡처 시작 (인터페이스: $IFACE)..."
"$TSHARK" \
    -i "$IFACE" \
    -a "duration:60" \
    -f "host ${FPGA_IP} or arp" \
    -w "$PCAP_FILE" \
    -q \
    2>/dev/null &
TSHARK_PID=$!
echo "  tshark PID: $TSHARK_PID"

# 2단계: 캡처 안정화 대기
echo "[2/5] 캡처 안정화 대기 (3초)..."
sleep 3

# 3단계: ARP 캐시 삭제
echo "[3/5] ARP 캐시 삭제 시도..."
arp -d "$FPGA_IP" 2>/dev/null || true

# 4단계: Ping 실행
echo "[4/5] Ping 테스트 실행 (${PING_COUNT}회)..."
ping -n "$PING_COUNT" -w 2000 "$FPGA_IP" > "$PING_LOG" 2>&1
PING_EXIT=$?
echo "  Ping 종료 코드: $PING_EXIT"

# tshark 종료 대기
echo "[5/5] 캡처 종료 대기..."
sleep 2
kill "$TSHARK_PID" 2>/dev/null
wait "$TSHARK_PID" 2>/dev/null

echo ""
echo "========================================"
echo " 결과 분석 중..."
echo "========================================"

# 분석
if [ ! -f "$PCAP_FILE" ]; then
    echo "[ERROR] 캡처 파일 없음: $PCAP_FILE"
    exit 1
fi

TOTAL=$("$TSHARK" -r "$PCAP_FILE" -T fields -e frame.number 2>/dev/null | wc -l)
ARP_REQ=$("$TSHARK" -r "$PCAP_FILE" -Y "arp.opcode==1" 2>/dev/null | wc -l)
ARP_REP=$("$TSHARK" -r "$PCAP_FILE" -Y "arp.opcode==2" 2>/dev/null | wc -l)
ICMP_REQ=$("$TSHARK" -r "$PCAP_FILE" -Y "icmp.type==8" 2>/dev/null | wc -l)
ICMP_REP=$("$TSHARK" -r "$PCAP_FILE" -Y "icmp.type==0" 2>/dev/null | wc -l)
MALFORMED=$("$TSHARK" -r "$PCAP_FILE" -Y "_ws.malformed" 2>/dev/null | wc -l)

# FPGA에서 온 패킷 (src MAC 확인)
FPGA_TX=$("$TSHARK" -r "$PCAP_FILE" -Y "eth.src==${FPGA_MAC}" 2>/dev/null | wc -l)

# ARP 테이블 확인
ARP_ENTRY=$(arp -a 2>/dev/null | grep -i "$FPGA_IP")

# Ping 결과 파싱
PING_SENT=$(grep -oP '보냄 = \K\d+' "$PING_LOG" 2>/dev/null || grep -oP 'Sent = \K\d+' "$PING_LOG" 2>/dev/null || echo "?")
PING_RECV=$(grep -oP '받음 = \K\d+' "$PING_LOG" 2>/dev/null || grep -oP 'Received = \K\d+' "$PING_LOG" 2>/dev/null || echo "?")
PING_LOST=$(grep -oP '손실 = \K\d+' "$PING_LOG" 2>/dev/null || grep -oP 'Lost = \K\d+' "$PING_LOG" 2>/dev/null || echo "?")

# 판정 로직
PASS_ARP=false
PASS_ICMP=false
WARN_MALFORMED=false

[ "$ARP_REP" -gt 0 ] 2>/dev/null && PASS_ARP=true
[ "$ICMP_REP" -gt 0 ] 2>/dev/null && PASS_ICMP=true
[ "$MALFORMED" -gt 0 ] 2>/dev/null && WARN_MALFORMED=true

if $PASS_ARP && $PASS_ICMP; then
    OVERALL="PASS"
elif $PASS_ARP; then
    OVERALL="PARTIAL (ARP OK, ICMP FAIL)"
else
    OVERALL="FAIL"
fi

# 리포트 생성
cat > "$REPORT_FILE" << REPORT_EOF
# FPGA Ping Test Report

| 항목 | 값 |
|------|---|
| 테스트 일시 | $(date '+%Y-%m-%d %H:%M:%S') |
| FPGA IP | ${FPGA_IP} |
| FPGA MAC | ${FPGA_MAC} |
| 캡처 인터페이스 | ${IFACE} |
| **종합 판정** | **${OVERALL}** |

---

## 1. Ping 결과

\`\`\`
$(cat "$PING_LOG")
\`\`\`

| 항목 | 값 |
|------|---|
| 전송 | ${PING_SENT} |
| 수신 | ${PING_RECV} |
| 손실 | ${PING_LOST} |
| 종료 코드 | ${PING_EXIT} |

---

## 2. 패킷 분석

| 항목 | 수량 | 판정 |
|------|------|------|
| 전체 프레임 | ${TOTAL} | - |
| ARP Request (PC→FPGA) | ${ARP_REQ} | - |
| ARP Reply (FPGA→PC) | ${ARP_REP} | $($PASS_ARP && echo "PASS" || echo "**FAIL**") |
| ICMP Echo Request | ${ICMP_REQ} | - |
| ICMP Echo Reply | ${ICMP_REP} | $($PASS_ICMP && echo "PASS" || echo "**FAIL**") |
| FPGA TX 프레임 | ${FPGA_TX} | $( [ "$FPGA_TX" -gt 0 ] 2>/dev/null && echo "감지됨" || echo "**없음**") |
| Malformed 프레임 | ${MALFORMED} | $($WARN_MALFORMED && echo "**WARN**" || echo "OK") |

---

## 3. ARP 테이블

\`\`\`
${ARP_ENTRY:-FPGA IP 항목 없음}
\`\`\`

---

## 4. ARP 상세

\`\`\`
$("$TSHARK" -r "$PCAP_FILE" -Y "arp" 2>/dev/null || echo "(없음)")
\`\`\`

---

## 5. ICMP 상세

\`\`\`
$("$TSHARK" -r "$PCAP_FILE" -Y "icmp" 2>/dev/null || echo "(없음)")
\`\`\`

---

## 6. 전체 패킷 덤프

\`\`\`
$("$TSHARK" -r "$PCAP_FILE" 2>/dev/null || echo "(없음)")
\`\`\`

---

## 7. 진단 (자동)

$(if ! $PASS_ARP; then
    echo "### ARP Reply 미수신"
    echo ""
    if [ "$FPGA_TX" -gt 0 ]; then
        echo "- FPGA에서 프레임이 송신되었으나 ARP Reply로 인식되지 않음"
        echo "- **CRC 오류 또는 프레임 구조 이상** 가능성 높음"
        echo "- Wireshark에서 pcapng 파일을 열어 Malformed 원인 확인 필요"
    else
        echo "- FPGA에서 어떤 프레임도 송신되지 않음"
        echo "- **RX 경로 문제**: MAC RX → pkt_parser → arp_responder 중 하나가 미동작"
        echo "- LED2(RX)와 LED3(TX) 상태 확인 필요"
        echo "  - LED2 OFF: PHY→MAC RX 경로 문제 (RGMII 타이밍, IDELAY)"
        echo "  - LED2 ON + LED3 OFF: pkt_parser 또는 arp_responder 내부 문제"
    fi
fi)

$(if $PASS_ARP && ! $PASS_ICMP; then
    echo "### ARP OK, ICMP 미동작"
    echo ""
    echo "- ARP Reply는 정상이므로 TX 경로는 동작"
    echo "- icmp_responder 또는 pkt_parser의 ICMP 분류 로직 확인 필요"
    echo "- pkt_parser에서 IP protocol 0x01 (ICMP) 필터 동작 확인"
fi)

$(if $WARN_MALFORMED; then
    echo "### Malformed 프레임 감지"
    echo ""
    echo "- ${MALFORMED}건의 비정상 프레임 감지됨"
    echo "- CRC 오류 또는 프레임 길이 불일치 가능성"
    echo "- eth_mac_tx의 FCS 계산 로직 확인 필요"
fi)

$(if $PASS_ARP && $PASS_ICMP; then
    echo "### 테스트 통과"
    echo ""
    echo "- ARP 및 ICMP 모두 정상 동작"
    echo "- CRC 바이패스가 활성화된 경우 비활성화 후 재테스트 필요"
fi)

---

*파일: ${PCAP_FILE}*
*생성: $(date '+%Y-%m-%d %H:%M:%S')*
REPORT_EOF

# 화면 출력
echo ""
echo "========================================"
echo " 테스트 결과 요약"
echo "========================================"
echo ""
echo "  종합 판정: $OVERALL"
echo ""
echo "  전체 프레임:       $TOTAL"
echo "  ARP Request:       $ARP_REQ"
echo "  ARP Reply:         $ARP_REP"
echo "  ICMP Echo Request: $ICMP_REQ"
echo "  ICMP Echo Reply:   $ICMP_REP"
echo "  FPGA TX 프레임:    $FPGA_TX"
echo "  Malformed:         $MALFORMED"
echo ""
echo "  Ping: 전송=$PING_SENT 수신=$PING_RECV 손실=$PING_LOST"
echo ""
echo "========================================"
echo " 파일 저장"
echo "========================================"
echo "  리포트:  $REPORT_FILE"
echo "  pcapng:  $PCAP_FILE"
echo "  ping 로그: $PING_LOG"
echo ""
