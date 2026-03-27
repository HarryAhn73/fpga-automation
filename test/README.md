# FPGA Ping Test 자동 수집 환경

## 테스트 스크립트

| 스크립트 | 용도 | 사용법 |
|---------|------|--------|
| `full_test.sh` | **통합 테스트** (캡처+Ping+분석+리포트) | `./full_test.sh <인터페이스번호>` |
| `capture.sh` | 패킷 캡처만 실행 | `./capture.sh <인터페이스번호> [초]` |
| `ping_test.sh` | Ping만 실행 | `./ping_test.sh [횟수]` |
| `led_check.sh` | LED 상태 수동 기록 | `./led_check.sh` |
| `history.sh` | 테스트 이력 조회 | `./history.sh [최근N건]` |

## 빠른 시작

```bash
cd C:/ozlife/fpga/ax7103_ping/test

# 1. 네트워크 인터페이스 번호 확인
./full_test.sh

# 2. 통합 테스트 실행 (예: 인터페이스 5번)
./full_test.sh 5

# 3. 이력 조회
./history.sh
```

## 테스트 절차

1. Vivado에서 bitstream 생성 및 보드 프로그래밍
2. PC와 FPGA를 이더넷 케이블로 직결
3. PC IP: 192.168.1.x (FPGA: 192.168.1.10)
4. `./full_test.sh <인터페이스>` 실행
5. `results/report_YYYYMMDD_HHMMSS.md` 확인

## 출력 파일

```
results/
  report_20260321_143000.md      # 종합 리포트 (Markdown)
  capture_20260321_143000.pcapng # 패킷 캡처 (Wireshark로 열기)
  ping_20260321_143000.log       # Ping 원시 출력
  led_20260321_143500.log        # LED 상태 기록
```

## 판정 기준

| 판정 | 조건 |
|------|------|
| PASS | ARP Reply + ICMP Echo Reply 모두 수신 |
| PARTIAL | ARP Reply만 수신 (ICMP 미동작) |
| FAIL | ARP Reply 미수신 |

## 자동 진단

리포트 하단에 자동 진단 메시지가 포함됩니다:
- FPGA TX 프레임 유무 → RX/TX 경로 문제 분리
- Malformed 프레임 → CRC/프레임 구조 문제
- LED 상태 → 물리 계층 문제 판별
