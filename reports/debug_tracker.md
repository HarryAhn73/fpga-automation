# FPGA Ping Debug Tracker

## 확정 사실
- eth_mac_tx (CRC 사전 계산) = **PASS** (격리 테스트 10/10)
- RGMII/PHY/PC 경로 = **PASS** (tx_raw_test 10/10)
- 전체 경로 = **FAIL** (eth_mac_tx에 데이터 미도달)

## 테스트 매트릭스

| ID | 테스트 | 우회 대상 | 검증 대상 | 결과 | 날짜 | 비고 |
|----|--------|-----------|-----------|------|------|------|
| T1 | arp_req_gen → arp_responder → arbiter → MAC TX | pkt_parser, MAC RX | arp_responder + arbiter 타이밍 | - | - | 준비 완료 |
| T2 | pkt_parser rx_clk=tx_clk (CDC 제거) | 비동기 FIFO | pkt_parser 로직 | - | - | T1 PASS 후 |
| T3 | LED 카운터: MAC RX rx_sof/rx_eof | - | MAC RX 프레임 출력 | - | - | T1 FAIL 시 |
| T4 | LED: pkt_parser FIFO empty 확인 | - | CDC FIFO 동작 | - | - | T2 보조 |
| T5 | arp_responder valid_arp 조건 완화 | - | ARP 필터링 | - | - | 최후 수단 |

## 의사결정 트리

```
T1 결과?
├─ PASS → arp_responder+arbiter 정상 → pkt_parser 또는 MAC RX 문제
│         → T2 실행 (CDC 제거)
│         T2 결과?
│         ├─ PASS → CDC 비동기 FIFO 문제 확정 → 수정
│         └─ FAIL → pkt_parser 로직 또는 MAC RX 문제
│                   → T3 실행 (MAC RX LED 카운터)
│                   T3 결과?
│                   ├─ rx_sof>0 → MAC RX 정상, pkt_parser 로직 문제 → T4, T5
│                   └─ rx_sof=0 → MAC RX 미동작 → S_SFD 수정 재검토
└─ FAIL → arp_responder 또는 arbiter 타이밍 문제
          → 시뮬레이션으로 arbiter↔arp_responder 핸드셰이크 검증
```

## 변경 이력
| 날짜 | 변경 | 파일 |
|------|------|------|
| 2026-03-24 | eth_mac_tx CRC 사전 계산 방식 개조 | eth_mac_tx.v |
| 2026-03-24 | eth_mac_rx S_SFD 첫 바이트 data_pipe 추가 | eth_mac_rx.v |
| 2026-03-24 | top_ping Multiple Driver 수정 | top_ping.v |
| 2026-03-24 | arp_req_gen 테스트 모듈 작성 | arp_req_gen.v |
