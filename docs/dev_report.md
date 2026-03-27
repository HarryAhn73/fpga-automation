# AX7103 FPGA ICMP Ping Reply 개발 보고서

> 작성일: 2026-03-25
> 작성자: 안혁종 연구소장
> 보드: ALINX AX7103 (Xilinx Artix-7 XC7A100T)
> 도구: Vivado 2025.1

---

## 1. 개요

AX7103 FPGA 보드에서 ICMP Echo Reply(Ping Reply) 기능을 구현하였다.
PC에서 FPGA(192.168.1.10)로 ping 요청을 보내면, FPGA가 하드웨어 수준에서
ARP Reply 및 ICMP Echo Reply를 생성하여 응답한다.

**목적**: PQC(양자내성암호) FPGA 구현을 위한 Ethernet 통신 선행 과제

---

## 2. 시스템 아키텍처

```
PC (192.168.1.100)                    AX7103 FPGA (192.168.1.10)
     |                                       |
     |  --- Ethernet 1Gbps (RGMII) ---      |
     |                                       |
                                     +------------------+
                                     |    top_ping.v    |
                                     |                  |
                          RX Path:   |  rgmii_if (DDR)  |
                          ---------> |  eth_mac_rx      |
                                     |  pkt_parser      |
                                     |    |         |   |
                                     |  ARP?     ICMP?  |
                                     |    |         |   |
                          TX Path:   | arp_resp  icmp_  |
                          <--------- |           resp   |
                                     |    \       /     |
                                     |   TX MUX (pri)   |
                                     |  eth_mac_tx      |
                                     |  rgmii_if (DDR)  |
                                     +------------------+
```

### 모듈 구성 (16개 파일, 3,417줄)

| 모듈 | 줄 수 | 역할 |
|------|-------|------|
| top_ping.v | 487 | 탑 모듈 (시스템 통합, TX MUX) |
| rgmii_if.v | 232 | RGMII-GMII 변환 (DDR, IDELAY) |
| eth_mac_rx.v | 274 | MAC 수신 (프리앰블/SFD 제거, CRC 검증) |
| eth_mac_tx.v | 317 | MAC 송신 (프리앰블/SFD 삽입, CRC 자동 계산) |
| pkt_parser.v | 294 | 패킷 분류기 (ARP/ICMP 분기, CDC FIFO) |
| arp_responder.v | 249 | ARP Reply 생성 |
| icmp_responder.v | 419 | ICMP Echo Reply 생성 (BRAM 파이프라인) |
| arp_req_gen.v | 141 | ARP Request 생성 (진단용) |
| crc32.v | 87 | IEEE 802.3 CRC-32 계산기 |
| ip_checksum.v | 61 | IP 헤더 체크섬 계산기 |
| clk_gen.v | 122 | MMCM 클럭 생성 (125/200MHz) |
| mdio_init.v | 253 | PHY 초기화 (MDIO 설정) |
| reset_sync.v | 39 | 클럭 도메인 리셋 동기화 |
| tx_arbiter.v | 124 | TX 아비터 (미사용, TX MUX로 대체) |
| tx_test_gen.v | 152 | TX 테스트 패턴 생성기 (진단용) |
| tx_raw_test.v | 166 | Raw TX 테스트 (진단용) |

---

## 3. 수정한 버그 (4건)

### 버그 1: pkt_parser BRAM byte[0] 미저장

- **증상**: pkt_parser에서 ARP/ICMP responder로 데이터 전달 안 됨
- **원인**: `frame_wr_en`이 registered 출력이라, SOF 시점에 첫 바이트(byte[0])가 BRAM에 기록되지 않음
- **수정**: `frame_wr_en`을 조합논리로 변경하여 SOF 바이트부터 즉시 기록

### 버그 2: arp_responder byte 1 건너뜀

- **증상**: ARP Reply의 Dst MAC byte 1이 올바르지 않음 (0x22 → 0x11이어야)
- **원인**: `arp_responder` 출력이 registered 방식이라 `eth_mac_tx`의 ready 신호와 1사이클 불일치 발생
- **수정**: 출력을 `output wire` 조합논리로 변경하여 ready와 동일 사이클에서 데이터 제공

### 버그 3: ICMP 경로 미연결

- **증상**: ARP Reply는 동작하지만 ICMP Echo Reply 미송신
- **원인**: `tx_arbiter` 모듈이 ICMP 소스를 MUX에 연결하지 않음
- **수정**: arbiter를 제거하고 `top_ping.v`에 조합논리 TX MUX를 직접 구현 (ARP 우선순위)

### 버그 4: ICMP 체크섬 non-blocking 타이밍 버그

- **증상**: Windows ping이 "요청 시간 만료"로 실패하지만 tshark에서 Reply 패킷은 확인됨
- **원인**: `icmp_responder.v`에서 `new_icmp_checksum`을 non-blocking 할당(`<=`)으로 계산한 뒤, 같은 클럭 사이클에서 `pkt_ram[36:37]`에 기록. Non-blocking 특성상 이전 값이 BRAM에 기록되어 체크섬이 1만큼 틀림
- **수정**: ICMP 체크섬 계산을 조합논리 wire(`icmp_cs_new`)로 변경하여 같은 사이클에서 즉시 유효한 값을 BRAM에 기록

```verilog
// 수정 전 (버그)
begin : icmp_cs_update
    reg [16:0] cs_tmp;
    cs_tmp = {1'b0, ~icmp_checksum} + {1'b0, ~16'h0800};
    new_icmp_checksum <= ~(cs_tmp[15:0] + {15'b0, cs_tmp[16]});
end
pkt_ram[36] <= new_icmp_checksum[15:8];  // 이전 값 기록됨!

// 수정 후 (정상)
wire [16:0] icmp_cs_tmp = {1'b0, ~icmp_checksum} + {1'b0, ~16'h0800};
wire [15:0] icmp_cs_new = ~(icmp_cs_tmp[15:0] + {15'b0, icmp_cs_tmp[16]});
pkt_ram[36] <= icmp_cs_new[15:8];        // 즉시 유효
```

---

## 4. 핵심 설계 결정

### TX MUX vs Arbiter

초기 설계에서 `tx_arbiter` 모듈을 사용했으나, 조합 MUX 방식에서 바이트 중복, 레지스터 방식에서 이중 래치 문제가 발생하였다.
최종적으로 `top_ping.v` 내에 조합논리 우선순위 MUX를 직접 구현하여 해결하였다.

```
ARP 우선순위 > ICMP
- ARP valid → ARP 데이터 선택
- ICMP valid → ICMP 데이터 선택
- 둘 다 없음 → idle
```

### CRC 바이패스 전략

디버깅 기간 중 `eth_mac_rx.v`의 CRC 검증을 `if (1'b1)`로 바이패스하여 데이터 경로 문제와 CRC 문제를 분리하였다.
데이터 경로 검증 완료 후 CRC 검증을 복원하였으며, 복원 후에도 ping이 정상 동작함을 확인하였다.

---

## 5. 성능 측정 결과

### 테스트 환경

| 항목 | 값 |
|------|-----|
| PC | Windows 11, 이더넷 NIC (1Gbps) |
| FPGA | AX7103 (XC7A100T), RGMII 1Gbps |
| 연결 | 직결 이더넷 케이블 |
| PC IP | 192.168.1.100 |
| FPGA IP | 192.168.1.10 |

### Ping 성능

| 항목 | 결과 |
|------|------|
| 테스트 횟수 | 300회 (연속) |
| 성공 | 300회 |
| 손실 | 0회 (0%) |
| 최소 응답시간 | 0ms |
| 최대 응답시간 | 2ms |
| 평균 응답시간 | 0ms |

### 지원 프로토콜

| 프로토콜 | 상태 |
|----------|------|
| ARP Request → Reply | 정상 |
| ICMP Echo Request → Reply | 정상 |
| CRC-32 검증 | 활성 (정상 동작) |

---

## 6. 남은 과제

| # | 항목 | 우선순위 | 설명 |
|---|------|----------|------|
| 1 | ICMP 가변 페이로드 | 중 | 현재 32바이트 고정, 대형 패킷 대응 |
| 2 | IPv4 체크섬 재계산 | 하 | 현재 TTL=128 고정 전제, TTL 변경 시 필요 |
| 3 | AXI-Stream arbiter | 하 | 다중 프로토콜 확장 시 skid buffer 패턴 필요 |
| 4 | 다중 목적지 MAC | 하 | 현재 단일 PC 통신 전제 |

---

## 7. 디버깅 과정 요약

| 단계 | 기간 | 핵심 활동 |
|------|------|-----------|
| 1. 모듈 격리 테스트 | 3/24 | tx_test_gen, tx_raw_test로 MAC TX/PHY 경로 검증 |
| 2. ARP Reply 구현 | 3/24~25 | arp_req_gen 우회, arbiter 문제 발견, TX MUX 대체 |
| 3. 전체 경로 연결 | 3/25 | pkt_parser 버그 3건 수정 (BRAM, CDC, meta_wr) |
| 4. ICMP 완성 | 3/25 | TX MUX에 ICMP 경로 추가, 체크섬 버그 수정 |
| 5. CRC 복원 + 안정성 | 3/25 | CRC 바이패스 제거, 300회 연속 ping 0% 손실 |

총 빌드 횟수: 약 20회 (R1~T2b + 최종 빌드 포함)

---

## 8. 교훈

1. **Non-blocking 할당 타이밍**: `<=` 할당 결과를 같은 사이클에서 참조하면 이전 값이 사용됨. 즉시 필요한 값은 조합논리 wire로 계산해야 함.
2. **증거 기반 디버깅**: tshark/hex dump 등 실측 데이터를 먼저 확인한 후 수정 방향을 결정해야 함. 추측 기반으로 7회 빌드를 낭비한 경험이 있음.
3. **CRC 분리 전략**: CRC를 바이패스하여 데이터 경로와 CRC 문제를 독립적으로 검증하는 것이 효과적임.
4. **Agent 분리 체계**: 관리 Agent(진단/기록)와 개발 Agent(수정/빌드)를 분리하여 반복 작업을 방지함.
