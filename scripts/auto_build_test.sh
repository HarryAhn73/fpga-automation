#!/bin/bash
#============================================================================
# auto_build_test.sh
# 원클릭: Synthesis → Implementation → Bitstream → Program → Ping 테스트
#
# 사용법: bash scripts/auto_build_test.sh
#============================================================================

set -e

PROJ_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VIVADO="/c/Xilinx/2025.1/Vivado/bin/vivado.bat"
TSHARK="/c/Program Files/Wireshark/tshark.exe"
BIT_FILE="$PROJ_DIR/vivado_proj/ax7103_ping.runs/impl_1/top_ping.bit"

# 색상 (Git Bash 지원)
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo "============================================"
echo " FPGA 자동 빌드 + 테스트"
echo " $(date '+%Y-%m-%d %H:%M:%S')"
echo "============================================"

#--------------------------------------------------------------------
# Vivado 프로세스 우선순위 낮추기 (WezTerm 행 방지)
# BelowNormal 우선순위로 실행하여 GUI 스레드 응답성 유지
#--------------------------------------------------------------------
run_vivado() {
    local tcl_script="$1"
    cd "$PROJ_DIR"
    "$VIVADO" -mode batch -nojournal -nolog -source "$tcl_script" 2>&1 | tail -5
    return ${PIPESTATUS[0]}
}

#--------------------------------------------------------------------
# 1단계: Synthesis
#--------------------------------------------------------------------
echo -e "\n${YELLOW}[1/4] Synthesis 시작...${NC}"
cd "$PROJ_DIR"
run_vivado "scripts/run_synth.tcl"
echo -e "${GREEN}[1/4] Synthesis 완료${NC}"

#--------------------------------------------------------------------
# 2단계: Implementation
#--------------------------------------------------------------------
echo -e "\n${YELLOW}[2/4] Implementation 시작...${NC}"
run_vivado "scripts/run_impl.tcl"
echo -e "${GREEN}[2/4] Implementation 완료${NC}"

#--------------------------------------------------------------------
# 3단계: Bitstream
#--------------------------------------------------------------------
echo -e "\n${YELLOW}[3/4] Bitstream 생성...${NC}"
run_vivado "scripts/gen_bitstream.tcl"

if [ -f "$BIT_FILE" ]; then
    echo -e "${GREEN}[3/4] Bitstream 생성 완료: $(ls -la "$BIT_FILE" | awk '{print $6, $7, $8, $9}')${NC}"
else
    echo -e "${RED}[3/4] Bitstream 생성 실패!${NC}"
    exit 1
fi

#--------------------------------------------------------------------
# 4단계: Program Device
#--------------------------------------------------------------------
echo -e "\n${YELLOW}[4/4] FPGA 프로그래밍...${NC}"
run_vivado "scripts/program_fpga.tcl"
echo -e "${GREEN}[4/4] 프로그래밍 완료${NC}"

#--------------------------------------------------------------------
# 5단계: 3초 대기 (PHY 초기화) + NIC 재시작
#--------------------------------------------------------------------
echo -e "\n${YELLOW}[TEST] PHY 초기화 대기 (3초)...${NC}"
sleep 3

echo -e "${YELLOW}[TEST] NIC 재시작 (100Mbps → 1Gbps 복구)...${NC}"
powershell -Command "Restart-NetAdapter -Name '이더넷'" 2>/dev/null || true
sleep 5
echo -e "${GREEN}[TEST] NIC 재시작 완료${NC}"

#--------------------------------------------------------------------
# 6단계: 이더넷 인터페이스 번호 확인
#--------------------------------------------------------------------
ETH_IF=$("$TSHARK" -D 2>&1 | grep -i "이더넷" | head -1 | awk -F. '{print $1}')
if [ -z "$ETH_IF" ]; then
    echo -e "${RED}이더넷 인터페이스를 찾을 수 없습니다${NC}"
    exit 1
fi
echo "[TEST] 이더넷 인터페이스: $ETH_IF"

#--------------------------------------------------------------------
# 7단계: ARP 캐시 삭제 + Ping 테스트
#--------------------------------------------------------------------
echo -e "\n${YELLOW}[TEST] Ping 테스트 시작...${NC}"
arp -d 192.168.1.10 2>/dev/null || true

# tshark 백그라운드 캡처
"$TSHARK" -i "$ETH_IF" -a duration:10 -f "arp or icmp" -w "$PROJ_DIR/test/results/auto_capture.pcapng" 2>/dev/null &
TSHARK_PID=$!
sleep 1

# Ping 실행
PING_RESULT=$(ping -n 4 192.168.1.10 2>&1)
wait $TSHARK_PID 2>/dev/null || true

# 결과 분석
echo ""
echo "============================================"
echo " 테스트 결과"
echo "============================================"

# tshark 요약
echo ""
echo "--- 캡처된 패킷 ---"
"$TSHARK" -r "$PROJ_DIR/test/results/auto_capture.pcapng" -Y "arp || icmp" \
    -T fields -e frame.number -e eth.src -e eth.dst -e arp.opcode \
    -e arp.src.proto_ipv4 -e arp.dst.proto_ipv4 -e icmp.type 2>/dev/null || true

echo ""
echo "--- Ping 결과 ---"
echo "$PING_RESULT" | grep -E "TTL|Reply|=|손실|loss" || echo "$PING_RESULT" | tail -3

# 성공 여부 판단
if echo "$PING_RESULT" | grep -qi "TTL="; then
    echo -e "\n${GREEN}=== PING 성공! ===${NC}"
else
    echo -e "\n${RED}=== PING 실패 ===${NC}"
fi

echo ""
echo "완료: $(date '+%Y-%m-%d %H:%M:%S')"
