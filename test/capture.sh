#!/bin/bash
#============================================================================
# capture.sh - FPGA Ping Test 패킷 캡처
#
# 사용법:
#   ./capture.sh [인터페이스번호] [초]
#   ./capture.sh              # 인터페이스 목록 표시
#   ./capture.sh 5 60         # 인터페이스 5번, 60초 캡처
#
# tshark 필요: Wireshark 설치 시 포함
#============================================================================

TSHARK="/c/Program Files/Wireshark/tshark.exe"
RESULTS_DIR="$(dirname "$0")/results"
FPGA_IP="192.168.1.10"
FPGA_MAC="02:00:00:00:00:01"
TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
PCAP_FILE="${RESULTS_DIR}/capture_${TIMESTAMP}.pcapng"
LOG_FILE="${RESULTS_DIR}/capture_${TIMESTAMP}.log"

mkdir -p "$RESULTS_DIR"

# 인터페이스 목록 표시
if [ -z "$1" ]; then
    echo "=== 사용 가능한 네트워크 인터페이스 ==="
    "$TSHARK" -D 2>/dev/null
    echo ""
    echo "사용법: $0 <인터페이스번호> [캡처시간(초, 기본 120)]"
    echo "예시:   $0 5 60"
    exit 0
fi

IFACE="$1"
DURATION="${2:-120}"

echo "========================================" | tee "$LOG_FILE"
echo " FPGA Ping Test 패킷 캡처" | tee -a "$LOG_FILE"
echo " 시작: $(date '+%Y-%m-%d %H:%M:%S')" | tee -a "$LOG_FILE"
echo " 인터페이스: $IFACE" | tee -a "$LOG_FILE"
echo " 캡처 시간: ${DURATION}초" | tee -a "$LOG_FILE"
echo " FPGA IP: $FPGA_IP" | tee -a "$LOG_FILE"
echo " FPGA MAC: $FPGA_MAC" | tee -a "$LOG_FILE"
echo " 저장: $PCAP_FILE" | tee -a "$LOG_FILE"
echo "========================================" | tee -a "$LOG_FILE"
echo "" | tee -a "$LOG_FILE"

# 캡처 필터: FPGA IP 관련 또는 ARP 전체
CAPTURE_FILTER="host ${FPGA_IP} or arp"

echo "[캡처 시작] 필터: ${CAPTURE_FILTER}" | tee -a "$LOG_FILE"
echo "Ctrl+C로 중지 가능" | tee -a "$LOG_FILE"
echo "" | tee -a "$LOG_FILE"

# tshark 캡처 (pcapng 저장 + 실시간 텍스트 출력)
"$TSHARK" \
    -i "$IFACE" \
    -a "duration:${DURATION}" \
    -f "$CAPTURE_FILTER" \
    -w "$PCAP_FILE" \
    -P \
    2>&1 | tee -a "$LOG_FILE"

CAPTURE_EXIT=$?

echo "" | tee -a "$LOG_FILE"
echo "========================================" | tee -a "$LOG_FILE"
echo " 캡처 종료: $(date '+%Y-%m-%d %H:%M:%S')" | tee -a "$LOG_FILE"
echo " 종료 코드: $CAPTURE_EXIT" | tee -a "$LOG_FILE"
echo "========================================" | tee -a "$LOG_FILE"

# 캡처 후 분석 자동 실행
if [ -f "$PCAP_FILE" ]; then
    echo "" | tee -a "$LOG_FILE"
    echo "=== 캡처 파일 분석 ===" | tee -a "$LOG_FILE"

    echo "" | tee -a "$LOG_FILE"
    echo "--- ARP 패킷 ---" | tee -a "$LOG_FILE"
    "$TSHARK" -r "$PCAP_FILE" -Y "arp" -T fields \
        -e frame.number -e frame.time_relative \
        -e arp.opcode -e arp.src.hw_mac -e arp.src.proto_ipv4 \
        -e arp.dst.hw_mac -e arp.dst.proto_ipv4 \
        -E header=y -E separator='|' 2>/dev/null | tee -a "$LOG_FILE"

    echo "" | tee -a "$LOG_FILE"
    echo "--- ICMP 패킷 ---" | tee -a "$LOG_FILE"
    "$TSHARK" -r "$PCAP_FILE" -Y "icmp" -T fields \
        -e frame.number -e frame.time_relative \
        -e icmp.type -e icmp.code -e ip.src -e ip.dst \
        -E header=y -E separator='|' 2>/dev/null | tee -a "$LOG_FILE"

    echo "" | tee -a "$LOG_FILE"
    echo "--- 프레임 통계 ---" | tee -a "$LOG_FILE"
    TOTAL=$("$TSHARK" -r "$PCAP_FILE" -T fields -e frame.number 2>/dev/null | wc -l)
    ARP_REQ=$("$TSHARK" -r "$PCAP_FILE" -Y "arp.opcode==1" 2>/dev/null | wc -l)
    ARP_REP=$("$TSHARK" -r "$PCAP_FILE" -Y "arp.opcode==2" 2>/dev/null | wc -l)
    ICMP_REQ=$("$TSHARK" -r "$PCAP_FILE" -Y "icmp.type==8" 2>/dev/null | wc -l)
    ICMP_REP=$("$TSHARK" -r "$PCAP_FILE" -Y "icmp.type==0" 2>/dev/null | wc -l)
    MALFORMED=$("$TSHARK" -r "$PCAP_FILE" -Y "_ws.malformed" 2>/dev/null | wc -l)

    echo "  전체 프레임: $TOTAL" | tee -a "$LOG_FILE"
    echo "  ARP Request: $ARP_REQ" | tee -a "$LOG_FILE"
    echo "  ARP Reply:   $ARP_REP" | tee -a "$LOG_FILE"
    echo "  ICMP Echo Request: $ICMP_REQ" | tee -a "$LOG_FILE"
    echo "  ICMP Echo Reply:   $ICMP_REP" | tee -a "$LOG_FILE"
    echo "  Malformed:   $MALFORMED" | tee -a "$LOG_FILE"

    # 판정
    echo "" | tee -a "$LOG_FILE"
    echo "=== 판정 ===" | tee -a "$LOG_FILE"
    if [ "$ARP_REP" -gt 0 ]; then
        echo "  [PASS] ARP Reply 수신됨 ($ARP_REP건)" | tee -a "$LOG_FILE"
    else
        echo "  [FAIL] ARP Reply 없음" | tee -a "$LOG_FILE"
    fi
    if [ "$ICMP_REP" -gt 0 ]; then
        echo "  [PASS] ICMP Echo Reply 수신됨 ($ICMP_REP건)" | tee -a "$LOG_FILE"
    else
        echo "  [FAIL] ICMP Echo Reply 없음" | tee -a "$LOG_FILE"
    fi
    if [ "$MALFORMED" -gt 0 ]; then
        echo "  [WARN] Malformed 프레임 감지 ($MALFORMED건) - CRC/프레임 구조 확인 필요" | tee -a "$LOG_FILE"
    fi
fi

echo ""
echo "결과 저장: $LOG_FILE"
echo "pcapng 저장: $PCAP_FILE"
