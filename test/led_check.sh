#!/bin/bash
#============================================================================
# led_check.sh - LED 상태 수동 기록 도구
#
# FPGA 보드의 LED 상태를 사용자 입력으로 기록.
# 자동 감지가 불가능한 하드웨어 상태를 로그에 남김.
#
# 사용법:
#   ./led_check.sh
#============================================================================

RESULTS_DIR="$(dirname "$0")/results"
TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG_FILE="${RESULTS_DIR}/led_${TIMESTAMP}.log"

mkdir -p "$RESULTS_DIR"

echo "========================================"
echo " FPGA LED 상태 기록"
echo " $(date '+%Y-%m-%d %H:%M:%S')"
echo "========================================"
echo ""
echo "보드를 보면서 각 LED 상태를 입력하세요."
echo "입력값: on, off, blink, unknown"
echo ""

read -p "LED0 (Heartbeat 1Hz 점멸): " LED0
read -p "LED1 (Link Up):            " LED1
read -p "LED2 (RX Activity):        " LED2
read -p "LED3 (TX Activity):        " LED3
echo ""
read -p "PC NIC 링크 LED 상태:      " NIC_LED
read -p "PHY 링크 LED 상태:         " PHY_LED
echo ""
read -p "비고 (자유 입력):          " NOTES

{
    echo "========================================"
    echo " FPGA LED 상태 기록"
    echo " 일시: $(date '+%Y-%m-%d %H:%M:%S')"
    echo "========================================"
    echo ""
    echo "LED0 (Heartbeat): $LED0"
    echo "LED1 (Link Up):   $LED1"
    echo "LED2 (RX):        $LED2"
    echo "LED3 (TX):        $LED3"
    echo ""
    echo "PC NIC LED:       $NIC_LED"
    echo "PHY LED:          $PHY_LED"
    echo ""
    echo "비고: $NOTES"
    echo ""
    echo "--- 진단 ---"

    # 자동 진단
    if [ "$LED0" = "off" ]; then
        echo "[CRITICAL] LED0 OFF - FPGA 미동작 (bitstream 미로드 또는 클럭 문제)"
    fi

    if [ "$LED1" = "off" ]; then
        echo "[WARN] LED1 OFF - 링크 미확인 (PHY 초기화 또는 케이블 확인)"
    fi

    if [ "$LED2" = "off" ]; then
        echo "[INFO] LED2 OFF - RX 프레임 미수신 (PHY→RGMII→MAC RX 경로 확인)"
    elif [ "$LED2" = "on" ] || [ "$LED2" = "blink" ]; then
        echo "[OK] LED2 ON - RX 프레임 수신 정상"
    fi

    if [ "$LED3" = "off" ]; then
        echo "[INFO] LED3 OFF - TX 프레임 미송신 (pkt_parser→responder→MAC TX 경로 확인)"
    elif [ "$LED3" = "on" ] || [ "$LED3" = "blink" ]; then
        echo "[OK] LED3 ON - TX 프레임 송신 시도됨"
    fi

    if [ "$LED2" = "on" ] || [ "$LED2" = "blink" ]; then
        if [ "$LED3" = "off" ]; then
            echo "[DIAG] RX 수신 O, TX 송신 X → pkt_parser CDC 또는 responder FSM 문제"
        fi
    fi

    if [ "$LED3" = "on" ] || [ "$LED3" = "blink" ]; then
        echo "[DIAG] TX 송신 O → 프레임은 전송됨. PC에서 미수신이면 CRC/프레임 포맷 문제"
    fi
} | tee "$LOG_FILE"

echo ""
echo "저장: $LOG_FILE"
