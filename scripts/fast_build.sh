#!/bin/bash
#============================================================================
# fast_build.sh
# 빠른 빌드 + 프로그래밍 + NIC 재시작 + 테스트
#
# 기존 auto_build_test.sh 대비:
#   - Vivado 1회 실행 (synth+impl+bitstream+program 단일 세션)
#   - 증분 빌드 (변경분만 재빌드)
#   - NIC 재시작 포함
#
# 사용법: bash scripts/fast_build.sh
#============================================================================

set -e

PROJ_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VIVADO="/c/Xilinx/2025.1/Vivado/bin/vivado.bat"
TSHARK="/c/Program Files/Wireshark/tshark.exe"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

START_TIME=$(date +%s)

echo "============================================"
echo " FPGA 빠른 빌드 + 테스트"
echo " $(date '+%Y-%m-%d %H:%M:%S')"
echo "============================================"

#--------------------------------------------------------------------
# 1단계: 단일 Vivado 세션으로 빌드 + 프로그래밍
#--------------------------------------------------------------------
echo -e "\n${YELLOW}[BUILD] Vivado 빌드 시작 (단일 세션, 증분)...${NC}"
cd "$PROJ_DIR"
"$VIVADO" -mode batch -nojournal -nolog -source "scripts/fast_build.tcl" 2>&1 | tail -20
BUILD_STATUS=${PIPESTATUS[0]}

if [ $BUILD_STATUS -ne 0 ]; then
    echo -e "${RED}[BUILD] 빌드 실패!${NC}"
    exit 1
fi

BUILD_TIME=$(( $(date +%s) - START_TIME ))
echo -e "${GREEN}[BUILD] 빌드+프로그래밍 완료 (${BUILD_TIME}초)${NC}"

#--------------------------------------------------------------------
# 2단계: PHY 초기화 대기 + NIC 재시작
#--------------------------------------------------------------------
echo -e "\n${YELLOW}[TEST] PHY 초기화 대기 (3초)...${NC}"
sleep 3

echo -e "${YELLOW}[TEST] NIC 재시작 (100Mbps → 1Gbps 복구)...${NC}"
powershell -Command "Restart-NetAdapter -Name '이더넷'" 2>/dev/null || true
sleep 5
echo -e "${GREEN}[TEST] NIC 재시작 완료${NC}"

#--------------------------------------------------------------------
# 3단계: 이더넷 인터페이스 확인
#--------------------------------------------------------------------
ETH_IF=$("$TSHARK" -D 2>&1 | grep -i "이더넷" | head -1 | awk -F. '{print $1}')
if [ -z "$ETH_IF" ]; then
    echo -e "${RED}이더넷 인터페이스를 찾을 수 없습니다${NC}"
    exit 1
fi
echo "[TEST] 이더넷 인터페이스: $ETH_IF"

#--------------------------------------------------------------------
# 4단계: ARP 캐시 삭제 + Ping 테스트
#--------------------------------------------------------------------
echo -e "\n${YELLOW}[TEST] Ping 테스트 시작...${NC}"
arp -d 192.168.1.10 2>/dev/null || true

"$TSHARK" -i "$ETH_IF" -a duration:10 -f "arp or icmp" -w "$PROJ_DIR/test/results/auto_capture.pcapng" 2>/dev/null &
TSHARK_PID=$!
sleep 1

PING_RESULT=$(ping -n 4 192.168.1.10 2>&1)
wait $TSHARK_PID 2>/dev/null || true

#--------------------------------------------------------------------
# 결과 분석
#--------------------------------------------------------------------
TOTAL_TIME=$(( $(date +%s) - START_TIME ))

echo ""
echo "============================================"
echo " 테스트 결과 (총 ${TOTAL_TIME}초)"
echo "============================================"

echo ""
echo "--- 캡처된 패킷 ---"
"$TSHARK" -r "$PROJ_DIR/test/results/auto_capture.pcapng" -Y "arp || icmp" \
    -T fields -e frame.number -e eth.src -e eth.dst -e arp.opcode \
    -e arp.src.proto_ipv4 -e arp.dst.proto_ipv4 -e icmp.type 2>/dev/null || true

echo ""
echo "--- Ping 결과 ---"
echo "$PING_RESULT" | grep -E "TTL|Reply|=|손실|loss" || echo "$PING_RESULT" | tail -3

if echo "$PING_RESULT" | grep -qi "TTL="; then
    echo -e "\n${GREEN}=== PING 성공! ===${NC}"
else
    echo -e "\n${RED}=== PING 실패 ===${NC}"
fi

echo ""
echo "빌드: ${BUILD_TIME}초 / 전체: ${TOTAL_TIME}초"
echo "완료: $(date '+%Y-%m-%d %H:%M:%S')"
